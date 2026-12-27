// Pulse macOS host feasibility probe (T-003).
//
// A minimal Objective-C host shim proving Blood 0.0.24 can drive every OS
// capability Milestone 1 needs. The shim is deliberately "dumb": it owns OS
// objects (NSWindow, NSView, CGBitmapContext, CTLine) and an event ring, but it
// holds NO application state. Blood polls pointer events, hit-tests, decides the
// counter value, and pushes the new label/accessibility value back with
// pulse_macos_host_set_content, which schedules the redraw.
//
// Upstream shape this mirrors (flutter/flutter @ 6655482ec06e547f90abf8ae7590466f4415978d,
// engine/src/flutter/shell/platform/darwin/macos/framework/Source/):
//   * FlutterView.mm `-isFlipped` -> YES (top-left origin, as here).
//   * FlutterViewController.mm `-mouseDown:` / `-mouseUp:` forward to
//     `-dispatchMouseEvent:` which converts to view coordinates and hands a
//     pointer packet to the engine (here: pushes into the polled ring).
//   * AccessibilityBridgeMac.mm `DispatchMacOSNotification` ->
//     `NSAccessibilityPostNotification(native_node, NSAccessibilityValueChangedNotification)`.
//
// All exported functions are C-ABI and bound in lib.blood via
// `extern service MacProbeHost`. Built by package.blood
// (macos Link: c_sources native/macos_probe.m, -fobjc-arc, Cocoa/CoreGraphics/CoreText/QuartzCore).

#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>

#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdlib.h>

// ---------------------------------------------------------------------------
// Shared ABI structs (mirrored as @repr(C) structs in lib.blood).
// ---------------------------------------------------------------------------

typedef struct {
    double width;
    double height;
} PulseTextSize;

typedef struct {
    uint64_t hash;
    uint64_t non_bg_pixels;
    int32_t status;
} PulseRenderResult;

// phase: 0 = down, 1 = up, 2 = move (drag)
typedef struct {
    double x;
    double y;
    int32_t phase;
    int32_t present; // 1 = valid event popped, 0 = queue empty
} PulsePointerEvent;

typedef struct {
    int32_t status;    // 1 ok, 0 value mismatch, -1 could not create view
    int32_t value_len; // UTF-8 byte length of the read-back value (excluding NUL)
} PulseA11yStatus;

// Status codes shared with Blood.
#define PULSE_ERR_INVALID_SIZE (-1)
#define PULSE_ERR_NO_HOST (-2)
#define PULSE_ERR_A11Y_MISMATCH (-3)
#define PULSE_ERR_A11Y_NIL (-4)
#define PULSE_ERR_WINDOW (-5)

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

static CTFontRef pulse_default_font(double size) {
    return CTFontCreateWithName(CFSTR("Helvetica"), size, NULL);
}

// Copy `s` as NUL-terminated UTF-8 into out[0..cap). Returns the FULL byte
// length of `s` (excluding NUL) so the caller can detect truncation
// (returned length >= cap means the buffer was too small). Never writes past cap.
static int32_t pulse_copy_utf8(NSString* s, uint8_t* out, size_t cap) {
    const char* c = [s UTF8String];
    if (c == NULL) {
        c = "";
    }
    size_t n = strlen(c);
    if (out != NULL && cap > 0) {
        size_t k = (n < cap - 1) ? n : cap - 1;
        memcpy(out, c, k);
        out[k] = '\0';
    }
    return (int32_t)n;
}

static uint64_t pulse_fnv1a(const uint8_t* data, size_t len) {
    uint64_t h = 14695981039346656037ULL;
    for (size_t i = 0; i < len; i++) {
        h ^= (uint64_t)data[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static PulseRenderResult pulse_summarize(const uint8_t* pixels, int w, int h) {
    PulseRenderResult r;
    // Background reference: corner pixel (0,0) is pure background.
    uint8_t bg_r = pixels[0], bg_g = pixels[1], bg_b = pixels[2], bg_a = pixels[3];
    uint64_t non_bg = 0;
    for (size_t i = 0; i < (size_t)w * (size_t)h; i++) {
        const uint8_t* p = pixels + i * 4;
        if (p[0] != bg_r || p[1] != bg_g || p[2] != bg_b || p[3] != bg_a) {
            non_bg++;
        }
    }
    r.hash = pulse_fnv1a(pixels, (size_t)w * (size_t)h * 4);
    r.non_bg_pixels = non_bg;
    r.status = 1;
    return r;
}

// ---------------------------------------------------------------------------
// CoreText text measurement (headless-safe: no window / NSApp required).
// ---------------------------------------------------------------------------

PulseTextSize pulse_macos_measure_text(const char* text, double font_size) {
    PulseTextSize result = {0.0, 0.0};
    if (text == NULL || font_size <= 0.0) {
        return result;
    }
    CFStringRef str = CFStringCreateWithCString(NULL, text, kCFStringEncodingUTF8);
    if (str == NULL) {
        return result;
    }
    CTFontRef font = pulse_default_font(font_size);
    if (font == NULL) {
        CFRelease(str);
        return result;
    }
    CFStringRef keys[] = { kCTFontAttributeName };
    CFTypeRef values[] = { font };
    CFDictionaryRef attrs = CFDictionaryCreate(
        NULL, (const void**)keys, (const void**)values, 1,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef attr_str = CFAttributedStringCreate(NULL, str, attrs);
    CTLineRef line = CTLineCreateWithAttributedString(attr_str);

    CGFloat ascent = 0.0, descent = 0.0, leading = 0.0;
    double width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
    result.width = width;
    result.height = (double)(ascent + descent + leading);

    CFRelease(line);
    CFRelease(attr_str);
    CFRelease(attrs);
    CFRelease(font);
    CFRelease(str);
    return result;
}

// ---------------------------------------------------------------------------
// CoreGraphics offscreen rendering (headless-safe).
//
// RGBA8888 (kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big, so the
// in-memory bytes are R,G,B,A, row 0 = top). Draws: background, rounded
// "button" rect at (bx, by, bw, bh) in TOP-LEFT (flipped) coordinates, and a
// CoreText label centered in the button.
// ---------------------------------------------------------------------------

static int pulse_render_into(uint8_t* pixels, int w, int h, const char* label, double font_size,
                             double bx, double by, double bw, double bh) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(
        pixels, (size_t)w, (size_t)h, 8, (size_t)w * 4, cs,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (ctx == NULL) {
        return 0;
    }

    // Background: light gray.
    CGContextSetRGBFillColor(ctx, 0.94, 0.94, 0.94, 1.0);
    CGContextFillRect(ctx, CGRectMake(0, 0, w, h));

    // Button: blue rounded rect. CG user space is bottom-left; convert from top-left.
    double cg_by = (double)h - by - bh;
    CGRect button = CGRectMake(bx, cg_by, bw, bh);
    CGContextSetRGBFillColor(ctx, 0.20, 0.40, 0.90, 1.0);
    CGPathRef path = CGPathCreateWithRoundedRect(button, 8.0, 8.0, NULL);
    CGContextAddPath(ctx, path);
    CGContextFillPath(ctx);
    CGPathRelease(path);

    // Label: white CoreText centered in the button.
    if (label != NULL && font_size > 0.0) {
        CFStringRef str = CFStringCreateWithCString(NULL, label, kCFStringEncodingUTF8);
        if (str != NULL) {
            CTFontRef font = pulse_default_font(font_size);
            CGColorRef white = CGColorCreateGenericRGB(1.0, 1.0, 1.0, 1.0);
            CFStringRef keys[] = { kCTFontAttributeName, kCTForegroundColorAttributeName };
            CFTypeRef values[] = { font, white };
            CFDictionaryRef attrs = CFDictionaryCreate(
                NULL, (const void**)keys, (const void**)values, 2,
                &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
            CFAttributedStringRef attr_str = CFAttributedStringCreate(NULL, str, attrs);
            CTLineRef line = CTLineCreateWithAttributedString(attr_str);
            CGFloat ascent = 0.0, descent = 0.0, leading = 0.0;
            double tw = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
            double tx = bx + (bw - tw) / 2.0;
            double ty = cg_by + (bh - (ascent + descent)) / 2.0 + descent;
            CGContextSetTextPosition(ctx, tx, ty);
            CTLineDraw(line, ctx);

            CFRelease(line);
            CFRelease(attr_str);
            CFRelease(attrs);
            CGColorRelease(white);
            CFRelease(font);
            CFRelease(str);
        }
    }

    CGContextRelease(ctx);
    return 1;
}

// Default probe layout: button centered, 60% x 30% of the surface. lib.blood's
// `counter_button_rect` computes the same rect; the host test asserts the
// window view's painted hash equals this function's hash for the same label.
PulseRenderResult pulse_macos_render_surface(const char* label, double width, double height, double font_size) {
    PulseRenderResult result = {0, 0, 0};
    int w = (int)width;
    int h = (int)height;
    if (w <= 0 || h <= 0 || w > 16384 || h > 16384) {
        result.status = PULSE_ERR_INVALID_SIZE;
        return result;
    }
    size_t byte_len = (size_t)w * (size_t)h * 4;
    uint8_t* pixels = (uint8_t*)calloc(1, byte_len);
    if (pixels == NULL) {
        result.status = -2;
        return result;
    }
    double bw = (double)w * 0.6;
    double bh = (double)h * 0.3;
    if (!pulse_render_into(pixels, w, h, label, font_size, ((double)w - bw) / 2.0,
                           ((double)h - bh) / 2.0, bw, bh)) {
        free(pixels);
        result.status = -2;
        return result;
    }
    result = pulse_summarize(pixels, w, h);
    free(pixels);
    return result;
}

// ---------------------------------------------------------------------------
// Accessibility element view. Uses the NSAccessibility *property setters*
// (setAccessibilityElement:/Role:/Label:/Value:) that NSView implements since
// macOS 10.10; it does NOT override the getters, so reads go through AppKit's
// own storage. Value changes post NSAccessibilityValueChangedNotification.
// ---------------------------------------------------------------------------

static int32_t g_a11y_notifications = 0;

static void pulse_a11y_apply(NSView* view, NSString* label, NSString* value) {
    BOOL changed = ![[view accessibilityValue] isEqual:value];
    [view setAccessibilityElement:YES];
    [view setAccessibilityRole:NSAccessibilityButtonRole];
    [view setAccessibilityLabel:label];
    [view setAccessibilityValue:value];
    if (changed) {
        NSAccessibilityPostNotification(view, NSAccessibilityValueChangedNotification);
        g_a11y_notifications += 1;
    }
}

// Read an accessibility attribute back through AppKit. The view does NOT
// override the getters, so this returns what NSView's own NSAccessibility
// implementation stored from the setter. We additionally require that AppKit
// reports the element as exposed (isAccessibilityElement) and that the getter
// is "allowed" (-isAccessibilitySelectorAllowed:, which AppKit's AX bridge
// consults before calling a property getter on behalf of an AX client).
//
// NOTE (verified, see docs/evidence/T-003.md): the deprecated attribute API
// (-accessibilityAttributeValue:NSAccessibilityValueAttribute) returns nil for
// values stored via the modern setters on NSView, so it is NOT a valid
// cross-check. A true out-of-process AX client read (AXUIElementCopyAttributeValue)
// requires AXIsProcessTrusted(), which is false in this environment.
static NSString* pulse_a11y_read(NSView* view, int32_t which, int32_t* err) {
    id v = nil;
    SEL sel = NULL;
    switch (which) {
        case 0: v = [view accessibilityValue]; sel = @selector(accessibilityValue); break;
        case 1: v = [view accessibilityLabel]; sel = @selector(accessibilityLabel); break;
        case 2: v = [view accessibilityRole]; sel = @selector(accessibilityRole); break;
        default: break;
    }
    if (v == nil || ![v isKindOfClass:[NSString class]]) {
        *err = PULSE_ERR_A11Y_NIL;
        return nil;
    }
    if (![view isAccessibilityElement] || ![view isAccessibilitySelectorAllowed:sel]) {
        *err = PULSE_ERR_A11Y_MISMATCH;
        return nil;
    }
    *err = 0;
    return (NSString*)v;
}

// Headless NSAccessibility value round-trip: create a view offscreen, set
// label/value via the real setters, update the value, read back via AppKit.
PulseA11yStatus pulse_macos_probe_a11y_value(const char* label,
                                             const char* initial_value,
                                             const char* updated_value,
                                             uint8_t* out_value,
                                             size_t out_capacity) {
    PulseA11yStatus st = {0, 0};
    if (out_value != NULL && out_capacity > 0) {
        out_value[0] = '\0';
    }
    @autoreleasepool {
        NSString* label_s = label ? [NSString stringWithUTF8String:label] : @"";
        NSString* initial_s = initial_value ? [NSString stringWithUTF8String:initial_value] : @"";
        NSString* updated_s = updated_value ? [NSString stringWithUTF8String:updated_value] : @"";

        NSView* view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        if (view == nil) {
            st.status = -1;
            return st;
        }
        pulse_a11y_apply(view, label_s, initial_s);
        int32_t err = 0;
        NSString* read_initial = pulse_a11y_read(view, 0, &err);
        if (read_initial == nil || ![read_initial isEqualToString:initial_s]) {
            return st;
        }
        pulse_a11y_apply(view, label_s, updated_s);
        NSString* read_updated = pulse_a11y_read(view, 0, &err);
        NSString* read_label = pulse_a11y_read(view, 1, &err);
        if (read_updated == nil || read_label == nil) {
            return st;
        }
        st.value_len = pulse_copy_utf8(read_updated, out_value, out_capacity);
        st.status = ([read_updated isEqualToString:updated_s] && [read_label isEqualToString:label_s]) ? 1 : 0;
    }
    return st;
}

// ---------------------------------------------------------------------------
// Pointer event ring (polled delivery back to Blood). Main-thread only.
// ---------------------------------------------------------------------------

#define PULSE_MAX_POINTER_EVENTS 256

static PulsePointerEvent g_queue[PULSE_MAX_POINTER_EVENTS];
static int32_t g_queue_head = 0;
static int32_t g_queue_tail = 0;
static int32_t g_queue_count = 0;
static int32_t g_queue_dropped = 0;

static void pulse_queue_reset(void) {
    g_queue_head = 0;
    g_queue_tail = 0;
    g_queue_count = 0;
    g_queue_dropped = 0;
}

static void pulse_queue_push(double x, double y, int32_t phase) {
    if (g_queue_count >= PULSE_MAX_POINTER_EVENTS) {
        g_queue_dropped++;
        return;
    }
    g_queue[g_queue_head].x = x;
    g_queue[g_queue_head].y = y;
    g_queue[g_queue_head].phase = phase;
    g_queue[g_queue_head].present = 1;
    g_queue_head = (g_queue_head + 1) % PULSE_MAX_POINTER_EVENTS;
    g_queue_count++;
}

PulsePointerEvent pulse_macos_poll_pointer_event(void) {
    PulsePointerEvent result = {0.0, 0.0, 0, 0};
    if (g_queue_count == 0) {
        return result;
    }
    result = g_queue[g_queue_tail];
    g_queue_tail = (g_queue_tail + 1) % PULSE_MAX_POINTER_EVENTS;
    g_queue_count--;
    return result;
}

int32_t pulse_macos_inject_pointer_event(double x, double y, int32_t phase) {
    pulse_queue_push(x, y, phase);
    return 1;
}

int32_t pulse_macos_queued_pointer_events(void) {
    return g_queue_count;
}

int32_t pulse_macos_dropped_pointer_events(void) {
    return g_queue_dropped;
}

int32_t pulse_macos_reset_pointer_events(void) {
    pulse_queue_reset();
    return 1;
}

// ---------------------------------------------------------------------------
// @export callback round-trip (C -> Blood `@export` fn -> C).
// lib.blood declares `@export("pulse_macos_on_pointer") pub fn on_pointer`.
// ---------------------------------------------------------------------------

extern int32_t pulse_macos_on_pointer(double x, double y, int32_t phase);

int32_t pulse_macos_test_invoke_callback(void) {
    return pulse_macos_on_pointer(12.5, 34.5, 0);
}

// ---------------------------------------------------------------------------
// Host view: paints the Blood-provided content, forwards mouse events.
// ---------------------------------------------------------------------------

@interface PulseHostView : NSView
@property(nonatomic, copy) NSString* text;
@property(nonatomic) double fontSize;
@property(nonatomic) NSRect button; // top-left coordinates
@property(nonatomic) int32_t drawCount;
@property(nonatomic) PulseRenderResult lastPaint;
// Windowless views do not track -needsDisplay (verified: it stays NO after
// -setNeedsDisplay:YES), so the headless path keeps its own dirty bit.
@property(nonatomic) BOOL pulseDirty;
@end

static void pulse_free_pixels(void* info, const void* data, size_t size) {
    (void)info;
    (void)size;
    free((void*)data);
}

@implementation PulseHostView

- (BOOL)isFlipped {
    return YES;
}

- (BOOL)acceptsFirstMouse:(NSEvent*)event {
    (void)event;
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    int w = (int)self.bounds.size.width;
    int h = (int)self.bounds.size.height;
    if (w <= 0 || h <= 0) {
        return;
    }
    size_t byte_len = (size_t)w * (size_t)h * 4;
    uint8_t* pixels = (uint8_t*)calloc(1, byte_len);
    if (pixels == NULL) {
        return;
    }
    NSRect b = self.button;
    pulse_render_into(pixels, w, h, self.text.UTF8String, self.fontSize, b.origin.x, b.origin.y,
                      b.size.width, b.size.height);
    PulseRenderResult r = pulse_summarize(pixels, w, h);
    self.drawCount = self.drawCount + 1;
    r.status = self.drawCount;
    self.lastPaint = r;

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    // The provider owns `pixels` and frees them when the last CGImage reference
    // goes away (CG may defer the actual draw, so we must not free eagerly).
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, pixels, byte_len, pulse_free_pixels);
    if (provider == NULL) {
        free(pixels);
        CGColorSpaceRelease(cs);
        return;
    }
    CGImageRef image = CGImageCreate((size_t)w, (size_t)h, 8, 32, (size_t)w * 4, cs,
                                     kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big,
                                     provider, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(cs);
    CGDataProviderRelease(provider);
    if (image != NULL) {
        CGContextRef ctx = [NSGraphicsContext currentContext].CGContext;
        // The view is flipped; flip back so the image (row 0 = top) draws upright.
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, 0, h);
        CGContextScaleCTM(ctx, 1.0, -1.0);
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), image);
        CGContextRestoreGState(ctx);
        CGImageRelease(image);
    }
}

// Window coords (bottom-left) -> view coords (top-left). Windowless (headless)
// views have no window to convert through, so treat the event location as
// window coordinates of a window whose content view is this view.
- (NSPoint)pulsePointFor:(NSEvent*)event {
    if (self.window != nil) {
        return [self convertPoint:event.locationInWindow fromView:nil];
    }
    NSPoint p = event.locationInWindow;
    return NSMakePoint(p.x, self.bounds.size.height - p.y);
}

- (void)mouseDown:(NSEvent*)event {
    NSPoint p = [self pulsePointFor:event];
    pulse_queue_push(p.x, p.y, 0);
}

- (void)mouseUp:(NSEvent*)event {
    NSPoint p = [self pulsePointFor:event];
    pulse_queue_push(p.x, p.y, 1);
}

- (void)mouseDragged:(NSEvent*)event {
    NSPoint p = [self pulsePointFor:event];
    pulse_queue_push(p.x, p.y, 2);
}

@end

// ---------------------------------------------------------------------------
// Host lifecycle: create -> (set_content, pump, poll)* -> destroy.
// One host per process (probe scope). AppKit: MAIN THREAD ONLY.
// ---------------------------------------------------------------------------

static PulseHostView* g_view = nil;
static NSWindow* g_window = nil;
static CFAbsoluteTime g_deadline = 0;
static int32_t g_event_number = 0;

int32_t pulse_macos_host_destroy(void) {
    @autoreleasepool {
        if (g_window != nil) {
            [g_window orderOut:nil];
            [g_window close];
        }
        g_window = nil;
        g_view = nil;
    }
    pulse_queue_reset();
    return 1;
}

// windowed = 0 creates the view offscreen (no NSApplication / WindowServer use
// beyond AppKit object creation); windowed = 1 creates a real titled NSWindow.
// auto_close_ms > 0 makes pump() report closed after that many ms.
int32_t pulse_macos_host_create(double width, double height, int32_t windowed, int32_t auto_close_ms) {
    if (width < 1.0 || height < 1.0 || width > 16384.0 || height > 16384.0) {
        return PULSE_ERR_INVALID_SIZE;
    }
    pulse_macos_host_destroy();
    g_a11y_notifications = 0;
    g_deadline = (auto_close_ms > 0) ? CFAbsoluteTimeGetCurrent() + (double)auto_close_ms / 1000.0 : 0;
    @autoreleasepool {
        NSRect frame = NSMakeRect(0, 0, width, height);
        g_view = [[PulseHostView alloc] initWithFrame:frame];
        g_view.text = @"";
        g_view.fontSize = 24.0;
        g_view.button = NSZeroRect;
        if (windowed) {
            NSApplication* app = [NSApplication sharedApplication];
            [app setActivationPolicy:NSApplicationActivationPolicyRegular];
            [app finishLaunching];
            NSUInteger style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                               NSWindowStyleMaskMiniaturizable;
            g_window = [[NSWindow alloc] initWithContentRect:frame
                                                   styleMask:style
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
            if (g_window == nil) {
                g_view = nil;
                return PULSE_ERR_WINDOW;
            }
            // ARC owns the window; AppKit must not also release it on close.
            g_window.releasedWhenClosed = NO;
            [g_window setTitle:@"Pulse macOS Probe"];
            [g_window setContentView:g_view];
            [g_window center];
            [g_window makeKeyAndOrderFront:nil];
            [app activateIgnoringOtherApps:YES];
        }
    }
    return 1;
}

int32_t pulse_macos_host_is_windowed(void) {
    return (g_window != nil) ? 1 : 0;
}

// Blood pushes what to show: label text, button rect (top-left coords), font,
// and the accessibility label/value. Schedules a redraw (setNeedsDisplay:).
int32_t pulse_macos_host_set_content(const char* text, double font_size,
                                     double bx, double by, double bw, double bh,
                                     const char* a11y_label, const char* a11y_value) {
    if (g_view == nil) {
        return PULSE_ERR_NO_HOST;
    }
    @autoreleasepool {
        g_view.text = text ? [NSString stringWithUTF8String:text] : @"";
        g_view.fontSize = font_size;
        g_view.button = NSMakeRect(bx, by, bw, bh);
        pulse_a11y_apply(g_view, a11y_label ? [NSString stringWithUTF8String:a11y_label] : @"",
                         a11y_value ? [NSString stringWithUTF8String:a11y_value] : @"");
        g_view.pulseDirty = YES;
        [g_view setNeedsDisplay:YES];
    }
    return 1;
}

// Windowed: wait up to timeout_ms for the first event, drain the rest, then
// flush pending redraws. Returns 1 while the window is open and the
// auto-close deadline has not passed, 0 otherwise. Headless: returns 1 unless
// the deadline passed (no OS events to pump).
int32_t pulse_macos_host_pump(int32_t timeout_ms) {
    if (g_view == nil) {
        return PULSE_ERR_NO_HOST;
    }
    if (g_window != nil) {
        @autoreleasepool {
            NSApplication* app = NSApp;
            NSDate* until = [NSDate dateWithTimeIntervalSinceNow:(timeout_ms > 0 ? timeout_ms : 0) / 1000.0];
            while (1) {
                NSEvent* ev = [app nextEventMatchingMask:NSEventMaskAny
                                               untilDate:until
                                                  inMode:NSDefaultRunLoopMode
                                                 dequeue:YES];
                if (ev == nil) {
                    break;
                }
                [app sendEvent:ev];
                until = [NSDate distantPast]; // drain remaining without waiting
            }
            [app updateWindows];
            [g_window displayIfNeeded];
        }
        if (![g_window isVisible]) {
            return 0;
        }
    }
    if (g_deadline > 0 && CFAbsoluteTimeGetCurrent() >= g_deadline) {
        return 0;
    }
    return 1;
}

// Synthesize a left-mouse event at view point (x, y) (top-left coords).
// Windowed: posted to NSApp's event queue, so it travels the real AppKit path
// (nextEventMatchingMask -> NSApp sendEvent -> NSWindow sendEvent -> hitTest ->
// view mouseDown:/mouseUp:). Headless: dispatched straight to the view's
// responder methods (no window to route through).
int32_t pulse_macos_host_inject_mouse(double x, double y, int32_t phase) {
    if (g_view == nil) {
        return PULSE_ERR_NO_HOST;
    }
    NSEventType type;
    switch (phase) {
        case 0: type = NSEventTypeLeftMouseDown; break;
        case 1: type = NSEventTypeLeftMouseUp; break;
        case 2: type = NSEventTypeLeftMouseDragged; break;
        default: return PULSE_ERR_INVALID_SIZE;
    }
    @autoreleasepool {
        NSPoint loc;
        NSInteger window_number = 0;
        if (g_window != nil) {
            loc = [g_view convertPoint:NSMakePoint(x, y) toView:nil];
            window_number = g_window.windowNumber;
        } else {
            loc = NSMakePoint(x, g_view.bounds.size.height - y);
        }
        g_event_number += 1;
        NSEvent* ev = [NSEvent mouseEventWithType:type
                                         location:loc
                                    modifierFlags:0
                                        timestamp:[NSProcessInfo processInfo].systemUptime
                                     windowNumber:window_number
                                          context:nil
                                      eventNumber:g_event_number
                                       clickCount:1
                                         pressure:(phase == 1 ? 0.0f : 1.0f)];
        if (ev == nil) {
            return 0;
        }
        if (g_window != nil) {
            [NSApp postEvent:ev atStart:NO];
        } else if (phase == 0) {
            [g_view mouseDown:ev];
        } else if (phase == 1) {
            [g_view mouseUp:ev];
        } else {
            [g_view mouseDragged:ev];
        }
    }
    return 1;
}

// Force pending drawing now. Windowed: -[NSView displayIfNeeded] in the window.
// Headless: render the view hierarchy into an offscreen bitmap context via
// -displayRectIgnoringOpacity:inContext:, which invokes the view's drawRect:.
// Returns the view's total drawRect: count.
int32_t pulse_macos_host_display(void) {
    if (g_view == nil) {
        return PULSE_ERR_NO_HOST;
    }
    @autoreleasepool {
        if (g_window != nil) {
            [g_window displayIfNeeded];
        } else if (g_view.pulseDirty) {
            int w = (int)g_view.bounds.size.width;
            int h = (int)g_view.bounds.size.height;
            CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
            CGContextRef ctx = CGBitmapContextCreate(NULL, (size_t)w, (size_t)h, 8, 0, cs,
                                                     kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
            CGColorSpaceRelease(cs);
            if (ctx == NULL) {
                return PULSE_ERR_INVALID_SIZE;
            }
            NSGraphicsContext* gc = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
            [g_view displayRectIgnoringOpacity:g_view.bounds inContext:gc];
            g_view.pulseDirty = NO;
            CGContextRelease(ctx);
        }
    }
    return g_view.drawCount;
}

// Hash / ink of the surface the view's drawRect: last painted; status = drawRect: count.
PulseRenderResult pulse_macos_host_last_paint(void) {
    PulseRenderResult r = {0, 0, PULSE_ERR_NO_HOST};
    if (g_view == nil) {
        return r;
    }
    return g_view.lastPaint;
}

// which: 0 = value, 1 = label, 2 = role. Returns the full UTF-8 byte length
// (>= cap means truncated), or a negative PULSE_ERR_* code.
int32_t pulse_macos_host_a11y_read(int32_t which, uint8_t* out, size_t cap) {
    if (out != NULL && cap > 0) {
        out[0] = '\0';
    }
    if (g_view == nil) {
        return PULSE_ERR_NO_HOST;
    }
    int32_t n = 0;
    @autoreleasepool {
        int32_t err = 0;
        NSString* s = pulse_a11y_read(g_view, which, &err);
        if (s == nil) {
            return err;
        }
        n = pulse_copy_utf8(s, out, cap);
    }
    return n;
}

int32_t pulse_macos_host_a11y_notifications(void) {
    return g_a11y_notifications;
}
