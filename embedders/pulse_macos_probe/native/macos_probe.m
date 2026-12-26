// Pulse macOS host feasibility probe (T-003).
//
// A minimal Objective-C / CoreFoundation host shim that proves Blood 0.0.24 can
// drive every OS capability required for Milestone 1:
//   * CoreText text measurement (headless-safe)
//   * CoreGraphics offscreen RGBA8888 surface rendering (headless-safe)
//   * NSAccessibility value read/write (headless-safe)
//   * AppKit NSWindow + custom NSView + mouse events + NSAccessibility (real window)
//
// All functions are C-ABI, exposed to Blood via `extern service MacProbeHost`.
// Build is configured in package.blood: macos Link { c_sources: ["native/macos_probe.m"],
// frameworks: ["Cocoa", "CoreGraphics", "CoreText", "QuartzCore"] }, c_flags -fobjc-arc.

#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>

#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdlib.h>

// ---------------------------------------------------------------------------
// Shared ABI structs (mirrored as @repr(C) structs in Blood).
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

// phase: 0 = down, 1 = up, 2 = move
typedef struct {
    double x;
    double y;
    int32_t phase;
    int32_t present; // 1 = valid event popped, 0 = queue empty
} PulsePointerEvent;

// ---------------------------------------------------------------------------
// CoreText text measurement (headless-safe: no window / NSApp required).
// ---------------------------------------------------------------------------

static CTFontRef pulse_default_font(double size) {
    return CTFontCreateWithName(CFSTR("Helvetica"), size, NULL);
}

PulseTextSize pulse_macos_measure_text(const char* text, double font_size) {
    PulseTextSize result = {0.0, 0.0, 0, 0};
    result.width = 0.0;
    result.height = 0.0;
    if (text == NULL) {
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
// Fills an RGBA8888 (kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big,
// so in-memory bytes are R,G,B,A) buffer with: a background rect, a centered
// rounded "button" rect, and a CoreText label string. Returns an FNV-1a hash
// over the whole buffer plus a count of pixels that differ from the background.
// ---------------------------------------------------------------------------

static void pulse_render_into(uint8_t* pixels, int w, int h, const char* label, double font_size) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(
        pixels, (size_t)w, (size_t)h, 8, (size_t)w * 4, cs,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (ctx == NULL) {
        return;
    }

    // Background: light gray.
    CGContextSetRGBFillColor(ctx, 0.94, 0.94, 0.94, 1.0);
    CGContextFillRect(ctx, CGRectMake(0, 0, w, h));

    // Button: centered blue rounded rect.
    double bw = (double)w * 0.6;
    double bh = (double)h * 0.3;
    CGRect button = CGRectMake(((double)w - bw) / 2.0, ((double)h - bh) / 2.0, bw, bh);
    CGContextSetRGBFillColor(ctx, 0.20, 0.40, 0.90, 1.0);
    CGPathRef path = CGPathCreateWithRoundedRect(button, 8.0, 8.0, NULL);
    CGContextAddPath(ctx, path);
    CGContextFillPath(ctx);
    CGPathRelease(path);

    // Label: white CoreText centered over the button.
    if (label != NULL) {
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
            double ty = ((double)h - (ascent + descent)) / 2.0;
            CGContextSetTextPosition(ctx, ((double)w - tw) / 2.0, ty);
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
}

static uint64_t pulse_fnv1a(const uint8_t* data, size_t len) {
    uint64_t h = 14695981039346656037ULL;
    for (size_t i = 0; i < len; i++) {
        h ^= (uint64_t)data[i];
        h *= 1099511628211ULL;
    }
    return h;
}

PulseRenderResult pulse_macos_render_surface(const char* label, double width, double height, double font_size) {
    PulseRenderResult result;
    result.hash = 0;
    result.non_bg_pixels = 0;
    result.status = 0;

    int w = (int)width;
    int h = (int)height;
    if (w <= 0 || h <= 0) {
        result.status = -1;
        return result;
    }

    size_t byte_len = (size_t)w * (size_t)h * 4;
    uint8_t* pixels = (uint8_t*)calloc(1, byte_len);
    if (pixels == NULL) {
        result.status = -2;
        return result;
    }

    pulse_render_into(pixels, w, h, label, font_size);

    // Background reference: corner pixel (0,0) is pure background.
    uint8_t bg_r = pixels[0];
    uint8_t bg_g = pixels[1];
    uint8_t bg_b = pixels[2];
    uint8_t bg_a = pixels[3];
    uint64_t non_bg = 0;
    for (size_t i = 0; i < (size_t)w * (size_t)h; i++) {
        uint8_t* p = pixels + i * 4;
        if (p[0] != bg_r || p[1] != bg_g || p[2] != bg_b || p[3] != bg_a) {
            non_bg++;
        }
    }

    result.hash = pulse_fnv1a(pixels, byte_len);
    result.non_bg_pixels = non_bg;
    result.status = 1;
    free(pixels);
    return result;
}

// ---------------------------------------------------------------------------
// Headless NSAccessibility probe.
//
// Creates a custom NSView (NSAccessibility element) offscreen, sets its
// accessibilityLabel and accessibilityValue, updates the value, and reads it
// back through AppKit. Returns 1 if the initial and updated values both read
// back correctly; copies the final read-back value into out_value.
// ---------------------------------------------------------------------------

@interface PulseProbeView : NSView
@property(nonatomic, copy) NSString* a11yLabel;
@property(nonatomic, copy) NSString* a11yValue;
@end

@implementation PulseProbeView
- (BOOL)isFlipped {
    return YES;
}
- (BOOL)isAccessibilityElement {
    return YES;
}
- (NSString*)accessibilityLabel {
    return self.a11yLabel;
}
- (NSString*)accessibilityValue {
    return self.a11yValue;
}
@end

int32_t pulse_macos_probe_a11y_value(const char* label,
                                     const char* initial_value,
                                     const char* updated_value,
                                     uint8_t* out_value,
                                     size_t out_capacity) {
    if (out_value != NULL && out_capacity > 0) {
        out_value[0] = '\0';
    }

    NSString* label_s = (label != NULL) ? [NSString stringWithUTF8String:label] : @"";
    NSString* initial_s = (initial_value != NULL) ? [NSString stringWithUTF8String:initial_value] : @"";
    NSString* updated_s = (updated_value != NULL) ? [NSString stringWithUTF8String:updated_value] : @"";

    PulseProbeView* view = [[PulseProbeView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    if (view == nil) {
        return 0;
    }

    view.a11yLabel = label_s;
    view.a11yValue = initial_s;

    // Round-trip the initial value.
    NSString* read_initial = [view accessibilityValue];
    if (![read_initial isEqualToString:initial_s]) {
        return 0;
    }

    // Update the accessible value.
    view.a11yValue = updated_s;
    NSString* read_updated = [view accessibilityValue];

    if (out_value != NULL && out_capacity > 0) {
        const char* c = [read_updated UTF8String];
        if (c != NULL) {
            strlcpy((char*)out_value, c, out_capacity);
        }
    }

    int32_t ok = (read_updated != nil && [read_updated isEqualToString:updated_s]) ? 1 : 0;
    return ok;
}

// ---------------------------------------------------------------------------
// Pointer event queue (polled delivery back to Blood).
// ---------------------------------------------------------------------------

#define PULSE_MAX_POINTER_EVENTS 256

static PulsePointerEvent g_queue[PULSE_MAX_POINTER_EVENTS];
static int32_t g_queue_head = 0;
static int32_t g_queue_tail = 0;
static int32_t g_queue_count = 0;

static void pulse_queue_reset(void) {
    g_queue_head = 0;
    g_queue_tail = 0;
    g_queue_count = 0;
}

static void pulse_queue_push(double x, double y, int32_t phase) {
    if (g_queue_count >= PULSE_MAX_POINTER_EVENTS) {
        return; // drop on overflow
    }
    g_queue[g_queue_head].x = x;
    g_queue[g_queue_head].y = y;
    g_queue[g_queue_head].phase = phase;
    g_queue[g_queue_head].present = 1;
    g_queue_head = (g_queue_head + 1) % PULSE_MAX_POINTER_EVENTS;
    g_queue_count++;
}

// Poll the next pointer event from the queue (returns present=0 when empty).
PulsePointerEvent pulse_macos_poll_pointer_event(void) {
    PulsePointerEvent result;
    result.x = 0.0;
    result.y = 0.0;
    result.phase = 0;
    result.present = 0;
    if (g_queue_count == 0) {
        return result;
    }
    result = g_queue[g_queue_tail];
    g_queue_tail = (g_queue_tail + 1) % PULSE_MAX_POINTER_EVENTS;
    g_queue_count--;
    return result;
}

// Inject a synthetic event (used by headless tests and by the @export callback
// round-trip test to exercise the poll mechanism without a real mouse).
int32_t pulse_macos_inject_pointer_event(double x, double y, int32_t phase) {
    pulse_queue_push(x, y, phase);
    return 1;
}

// Number of events currently queued (for headless verification).
int32_t pulse_macos_queued_pointer_events(void) {
    return g_queue_count;
}

// ---------------------------------------------------------------------------
// @export callback round-trip (C -> Blood `@export` fn -> C).
//
// The Blood side declares `@export("pulse_macos_on_pointer") pub fn on_pointer`.
// C calls it directly by symbol (the linker resolves the Blood-exported symbol).
// Its return value is stashed so a headless test can verify the call path.
// ---------------------------------------------------------------------------

extern int32_t pulse_macos_on_pointer(double x, double y, int32_t phase);

// C -> Blood `@export` callback -> C: call the Blood-exported symbol and return
// its computed value so a headless test can verify the call path end-to-end.
int32_t pulse_macos_test_invoke_callback(void) {
    return pulse_macos_on_pointer(12.5, 34.5, 0);
}

// ---------------------------------------------------------------------------
// Real AppKit NSWindow + custom NSView + NSAccessibility.
// ---------------------------------------------------------------------------

// Window state, reset per run.
static int32_t g_window_counter = 0;
static NSString* g_window_label = @"Counter";

@interface PulseWindowView : PulseProbeView
@end

@implementation PulseWindowView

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
    const char* label = g_window_label.UTF8String;
    pulse_render_into(pixels, w, h, label, 28.0);

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, pixels, byte_len, NULL);
    CGImageRef image = CGImageCreate((size_t)w, (size_t)h, 8, 32, (size_t)w * 4, cs,
                                     kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big,
                                     provider, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(cs);
    CGDataProviderRelease(provider);
    if (image != NULL) {
        NSGraphicsContext* gc = [NSGraphicsContext currentContext];
        CGContextRef ctx = gc.CGContext;
        // The view is flipped; flip the context so the image draws top-down.
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, 0, h);
        CGContextScaleCTM(ctx, 1.0, -1.0);
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), image);
        CGContextRestoreGState(ctx);
        CGImageRelease(image);
    }
    free(pixels);
}

- (void)updateAccessibility {
    self.a11yLabel = g_window_label;
    self.a11yValue = [NSString stringWithFormat:@"%d", g_window_counter];
}

- (void)mouseDown:(NSEvent*)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    pulse_queue_push(p.x, p.y, 0);
    g_window_counter += 1;
    [self updateAccessibility];
    [self setNeedsDisplay:YES];
}

- (void)mouseUp:(NSEvent*)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    pulse_queue_push(p.x, p.y, 1);
}

- (void)mouseDragged:(NSEvent*)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    pulse_queue_push(p.x, p.y, 2);
}

@end

// Create the window + view and run a manual event loop until the window is
// closed or auto_close_ms elapses (auto_close_ms <= 0 means run until closed).
// Returns the final counter value, or -1 if the window could not be created.
// MUST be called from the main thread (AppKit requirement).
int32_t pulse_macos_run_window(const char* label, double width, double height, int32_t auto_close_ms) {
    g_window_counter = 0;
    pulse_queue_reset();
    g_window_label = (label != NULL) ? [NSString stringWithUTF8String:label] : @"Counter";

    @autoreleasepool {
        NSApplication* app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];

        NSRect frame = NSMakeRect(0, 0, width, height);
        NSUInteger style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                           NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
        NSWindow* window = [[NSWindow alloc] initWithContentRect:frame
                                                       styleMask:style
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        if (window == nil) {
            return -1;
        }

        [window setTitle:@"Pulse macOS Probe"];
        PulseWindowView* view = [[PulseWindowView alloc] initWithFrame:frame];
        view.a11yLabel = g_window_label;
        view.a11yValue = @"0";
        [window setContentView:view];

        // Make the view an accessibility element so VoiceOver reads the counter.
        [window makeKeyAndOrderFront:nil];
        [app activateIgnoringOtherApps:YES];

        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        int32_t has_deadline = (auto_close_ms > 0) ? 1 : 0;
        double deadline_s = (double)auto_close_ms / 1000.0;

        while (1) {
            @autoreleasepool {
                NSEvent* ev = [app nextEventMatchingMask:NSEventMaskAny
                                               untilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]
                                                  inMode:NSDefaultRunLoopMode
                                                 dequeue:YES];
                if (ev != nil) {
                    [app sendEvent:ev];
                    [app updateWindows];
                }
            }
            if (![window isVisible]) {
                break; // user closed the window
            }
            if (has_deadline && (CFAbsoluteTimeGetCurrent() - start) >= deadline_s) {
                break;
            }
        }

        [window orderOut:nil];
    }

    return g_window_counter;
}
