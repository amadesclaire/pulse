#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>
#import <limits.h>
#import <math.h>
#import <stdint.h>
#import <string.h>

// Device-dependent modifier bits from IOKit/hidsystem/IOLLEvent.h. Combined
// NSEventModifierFlag* masks stay set while the other side of the same
// modifier is still held, so flagsChanged: uses these bits for sided keys.
enum {
    kPulseLeftControlMask = 0x00000001,
    kPulseLeftShiftMask = 0x00000002,
    kPulseRightShiftMask = 0x00000004,
    kPulseLeftCommandMask = 0x00000008,
    kPulseRightCommandMask = 0x00000010,
    kPulseLeftOptionMask = 0x00000020,
    kPulseRightOptionMask = 0x00000040,
    kPulseRightControlMask = 0x00002000,
};

// macOS AppKit embedder host.
//
// One PulseInstance per open app. The handle returned by pulse_embedder_open
// addresses the instance; every stateful call takes that handle, so several
// apps (windows / headless surfaces) can coexist. Pointer, key, scroll and IME
// input are captured from the responder chain (or injected through the send_*
// entry points for headless use) into per-instance ring queues that Blood polls
// through the corresponding poll_* entry points.
//
// The key -> logical key / character translation is NOT performed here; it is
// ported to Blood in keys.blood (keyCodeToLogicalKey + toLower + plane minting),
// matching KeyCodeMap.g.mm and FlutterEmbedderKeyResponder.mm. The native side
// only captures the raw keyCode plus the first UTF-32 codepoint of
// `charactersIgnoringModifiers` and `characters`.

typedef struct { double x,y; int phase; } Pointer;
typedef struct { double width,height; } Metrics;
typedef struct { int code; int kind; unsigned int ignoring; unsigned int character; } Key;
typedef struct { double dx; double dy; int kind; } Scroll;

enum { KEY_DOWN = 0, KEY_REPEAT = 1, KEY_UP = 2 };
enum { IME_COMPOSING = 0, IME_COMMIT = 1 };
enum { SCROLL_EMPTY = -1, SCROLL_DELTA = 0 };

#define QUEUE_CAP 256

@class PulseInstance;

// Resolve screen coordinates lazily so moving the window needs no new frame.
@interface PulseElement : NSAccessibilityElement
@property NSRect localFrame;
@end
@implementation PulseElement
- (NSRect)accessibilityFrame {
    NSView *parent = self.accessibilityParent;
    return parent.window ? [parent.window convertRectToScreen:[parent convertRect:self.localFrame toView:nil]]
                         : self.localFrame;
}
@end

@interface PulseSurface : NSView <NSTextInputClient>
@property(nonatomic, assign) PulseInstance *owner;
@property(nonatomic, copy) NSString *markedText;
@end

// One open app: its surface, window, bitmap context, accessibility tree, and
// the input queues Blood drains.
@interface PulseInstance : NSObject {
  @public
    PulseSurface *surface;
    NSWindow *window;
    CGContextRef ctx;
    NSMutableDictionary<NSNumber*, NSAccessibilityElement*> *elements;
    NSMutableArray *children;
    uint64_t notes, painted;
    Pointer pqueue[QUEUE_CAP]; unsigned phead, pcount;
    NSMutableData *kqueue; NSUInteger khead;
    Scroll squeue[QUEUE_CAP]; unsigned shead, scount;
    NSMutableArray<NSDictionary*> *imeEvents;
    int width, height;
}
@end
@implementation PulseInstance
- (void)dealloc {
    if (ctx) CGContextRelease(ctx);
}
@end

static NSMutableDictionary<NSNumber*, PulseInstance*> *g_instances;
static int32_t g_next_handle = 0;

static PulseInstance *instance_for(int32_t handle) {
    return g_instances[@(handle)];
}

static uint32_t first_codepoint(NSString *s) {
    if (!s || s.length == 0) return 0;
    uint16_t first = [s characterAtIndex:0];
    if (first <= 0xD7FF || first >= 0xE000) return first;
    if (first <= 0xDBFF && s.length >= 2) {
        uint16_t low = [s characterAtIndex:1];
        if (low >= 0xDC00 && low <= 0xDFFF) {
            return (uint32_t)(((first - 0xD800) << 10) + (low - 0xDC00) + 0x10000);
        }
    }
    return first;
}

static void enqueue_pointer(PulseInstance *inst, Pointer p) {
    if (inst->pcount == QUEUE_CAP) {
        // Never leave a recognizer pressed if input exceeds ring capacity.
        inst->phead = 0;
        inst->pcount = 1;
        inst->pqueue[0] = (Pointer){p.x, p.y, 4};
        if (p.phase != 1) return;
    }
    inst->pqueue[(inst->phead + inst->pcount++) % QUEUE_CAP] = p;
}

static void enqueue_key(PulseInstance *inst, Key k) {
    // A dropped release can leave the framework permanently pressed.
    [inst->kqueue appendBytes:&k length:sizeof(k)];
}

static void enqueue_scroll(PulseInstance *inst, Scroll s) {
    if (inst->scount == QUEUE_CAP) {
        inst->shead = (inst->shead + 1) % QUEUE_CAP;
        inst->scount = QUEUE_CAP - 1;
    }
    Scroll queued = s;
    queued.kind = SCROLL_DELTA;
    inst->squeue[(inst->shead + inst->scount++) % QUEUE_CAP] = queued;
}

static void enqueue_ime(PulseInstance *inst, int kind, NSString *text) {
    if (!inst->imeEvents) inst->imeEvents = [NSMutableArray array];
    if (inst->imeEvents.count == QUEUE_CAP) {
        [inst->imeEvents removeObjectAtIndex:0];
    }
    [inst->imeEvents addObject:@{ @"kind": @(kind), @"text": text ?: @"" }];
}

static NSString *ime_string(id string) {
    if ([string isKindOfClass:[NSAttributedString class]]) return [string string];
    if ([string isKindOfClass:[NSString class]]) return string;
    return @"";
}

@implementation PulseSurface
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent*)e { return YES; }
- (void)record:(NSEvent*)e phase:(int)phase {
    NSPoint p = e.locationInWindow;
    if (self.window) p = [self convertPoint:p fromView:nil];
    else p.y = self.bounds.size.height-p.y;
    enqueue_pointer(self.owner, (Pointer){p.x,p.y,phase});
}
- (void)mouseDown:(NSEvent*)e { [self record:e phase:1]; }
- (void)mouseDragged:(NSEvent*)e { [self record:e phase:2]; }
- (void)mouseUp:(NSEvent*)e { [self record:e phase:3]; }
- (void)keyDown:(NSEvent*)e {
    int kind = e.isARepeat ? KEY_REPEAT : KEY_DOWN;
    enqueue_key(self.owner, (Key){e.keyCode, kind,
        first_codepoint(e.charactersIgnoringModifiers), first_codepoint(e.characters)});
    // FlutterTextInputPlugin.mm:658 forwards key-down to NSTextInputContext so
    // AppKit can call insertText: / setMarkedText: on this client.
    NSTextInputContext *ctx = self.inputContext;
    if (ctx) [ctx handleEvent:e];
    else [self interpretKeyEvents:@[e]];
}
- (void)keyUp:(NSEvent*)e {
    enqueue_key(self.owner, (Key){e.keyCode, KEY_UP, 0, 0});
}
- (void)flagsChanged:(NSEvent*)e {
    // Modifier keys arrive as flagsChanged. Prefer the sided device bit so
    // releasing one Shift while the other is held is a key-up. Fall back to
    // the combined mask when the event carries no device bits.
    NSUInteger combined = 0;
    NSUInteger device = 0;
    NSUInteger family = 0;
    switch (e.keyCode) {
        case 0x38:
            combined = NSEventModifierFlagShift;
            device = kPulseLeftShiftMask;
            family = kPulseLeftShiftMask | kPulseRightShiftMask;
            break;
        case 0x3c:
            combined = NSEventModifierFlagShift;
            device = kPulseRightShiftMask;
            family = kPulseLeftShiftMask | kPulseRightShiftMask;
            break;
        case 0x3b:
            combined = NSEventModifierFlagControl;
            device = kPulseLeftControlMask;
            family = kPulseLeftControlMask | kPulseRightControlMask;
            break;
        case 0x3e:
            combined = NSEventModifierFlagControl;
            device = kPulseRightControlMask;
            family = kPulseLeftControlMask | kPulseRightControlMask;
            break;
        case 0x3a:
            combined = NSEventModifierFlagOption;
            device = kPulseLeftOptionMask;
            family = kPulseLeftOptionMask | kPulseRightOptionMask;
            break;
        case 0x3d:
            combined = NSEventModifierFlagOption;
            device = kPulseRightOptionMask;
            family = kPulseLeftOptionMask | kPulseRightOptionMask;
            break;
        case 0x37:
            combined = NSEventModifierFlagCommand;
            device = kPulseLeftCommandMask;
            family = kPulseLeftCommandMask | kPulseRightCommandMask;
            break;
        case 0x36:
            combined = NSEventModifierFlagCommand;
            device = kPulseRightCommandMask;
            family = kPulseLeftCommandMask | kPulseRightCommandMask;
            break;
        default: break;
    }
    if (e.keyCode == 0x39) { // CapsLock
        enqueue_key(self.owner, (Key){e.keyCode, KEY_DOWN, 0, 0});
        enqueue_key(self.owner, (Key){e.keyCode, KEY_UP, 0, 0});
        return;
    }
    if (combined == 0) return;
    BOOL down = (e.modifierFlags & family) ? ((e.modifierFlags & device) != 0)
                                          : ((e.modifierFlags & combined) != 0);
    enqueue_key(self.owner, (Key){e.keyCode, down ? KEY_DOWN : KEY_UP, 0, 0});
}
- (void)scrollWheel:(NSEvent*)e {
    enqueue_scroll(self.owner, (Scroll){e.scrollingDeltaX, e.scrollingDeltaY, SCROLL_DELTA});
}
- (void)setFrameSize:(NSSize)newSize {
    [super setFrameSize:newSize];
    if (self.owner) {
        self.owner->width = (int)newSize.width;
        self.owner->height = (int)newSize.height;
    }
}
- (void)drawRect:(NSRect)dirty {
    if (!self.owner || !self.owner->ctx) return;
    CGContextRef ctx = self.owner->ctx;
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    if (!image) return;
    if (self.window) {
        CGContextRef dst = NSGraphicsContext.currentContext.CGContext;
        CGContextSaveGState(dst);
        // Keep the retained frame in flipped view points until the next raster.
        CGRect frame = CGRectMake(0, 0, CGImageGetWidth(image), CGImageGetHeight(image));
        CGContextTranslateCTM(dst,0,frame.size.height);
        CGContextScaleCTM(dst,1,-1);
        CGContextDrawImage(dst,frame,image);
        CGContextRestoreGState(dst);
    }
    CGImageRelease(image);
    uint8_t *bytes = CGBitmapContextGetData(ctx);
    size_t n = CGBitmapContextGetBytesPerRow(ctx)*CGBitmapContextGetHeight(ctx);
    uint64_t h = 14695981039346656037ULL;
    for (size_t i=0;i<n;i++) h = (h^bytes[i])*1099511628211ULL;
    self.owner->painted = h;
}

#pragma mark NSTextInputClient (minimal IME capture)

- (void)insertText:(id)string replacementRange:(NSRange)range {
    NSString *text = ime_string(string);
    self.markedText = nil;
    enqueue_ime(self.owner, IME_COMMIT, text);
}
- (void)setMarkedText:(id)string selectedRange:(NSRange)selectedRange replacementRange:(NSRange)replacementRange {
    NSString *text = ime_string(string);
    self.markedText = text;
    enqueue_ime(self.owner, IME_COMPOSING, text);
}
- (void)unmarkText {
    // FlutterTextInputPlugin.mm:933 commits the current composing text.
    NSString *text = self.markedText ?: @"";
    self.markedText = nil;
    enqueue_ime(self.owner, IME_COMMIT, text);
}
- (BOOL)hasMarkedText { return self.markedText.length > 0; }
- (NSRange)markedRange {
    return self.markedText.length > 0 ? NSMakeRange(0, self.markedText.length)
                                      : NSMakeRange(NSNotFound, 0);
}
- (NSRange)selectedRange { return NSMakeRange(NSNotFound, 0); }
- (void)doCommandBySelector:(SEL)selector {}
- (NSArray<NSString*>*)validAttributesForMarkedText { return @[]; }
- (NSAttributedString*)attributedSubstringForProposedRange:(NSRange)range actualRange:(NSRangePointer)actualRange {
    return nil;
}
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actualRange {
    return NSZeroRect;
}
- (NSUInteger)characterIndexForPoint:(NSPoint)point { return 0; }
@end

int32_t pulse_embedder_open(int w,int h,int visible) {
    @autoreleasepool {
        if (w<=0 || h<=0 || w>8192 || h>8192 || !NSThread.isMainThread) return 0;
        if (!g_instances) g_instances = [NSMutableDictionary dictionary];
        if (visible) {
            [NSApplication sharedApplication];
            [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
            [NSApp finishLaunching];
        }
        PulseInstance *inst = [[PulseInstance alloc] init];
        NSRect bounds = NSMakeRect(0,0,w,h);
        PulseSurface *surface = [[PulseSurface alloc] initWithFrame:bounds];
        surface.layerContentsRedrawPolicy = NSViewLayerContentsRedrawDuringViewResize;
        surface.accessibilityElement = NO;
        surface.owner = inst;
        inst->surface = surface;
        inst->elements = [NSMutableDictionary dictionary];
        inst->notes = inst->painted = 0;
        inst->kqueue = [NSMutableData data];
        inst->shead = inst->scount = 0;
        inst->imeEvents = [NSMutableArray array];
        inst->width = w;
        inst->height = h;
        if (visible) {
            NSWindow *window = [[NSWindow alloc] initWithContentRect:bounds
                styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable
                backing:NSBackingStoreBuffered defer:NO];
            window.releasedWhenClosed = NO;
            window.title = @"Pulse";
            window.contentView = surface;
            [window makeFirstResponder:surface];
            [window center];
            [window makeKeyAndOrderFront:nil];
            [NSApp activateIgnoringOtherApps:YES];
            inst->window = window;
        }
        if (!surface || (visible && !inst->window)) return 0;
        int32_t handle = ++g_next_handle;
        g_instances[@(handle)] = inst;
        return handle;
    }
}
void pulse_embedder_close(int32_t handle) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst) return;
        [inst->window close];
        inst->window = nil;
        inst->surface.accessibilityChildren = @[];
        inst->elements = nil;
        inst->children = nil;
        inst->imeEvents = nil;
        inst->surface = nil;
        if (inst->ctx) CGContextRelease(inst->ctx);
        inst->ctx = NULL;
        [g_instances removeObjectForKey:@(handle)];
    }
}
int pulse_embedder_pump(int32_t handle) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || !inst->window) return 0;
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:0.016];
        for (int i=0;i<128;i++) {
            NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:deadline
                inMode:NSDefaultRunLoopMode dequeue:YES];
            if (!e) break;
            [NSApp sendEvent:e];
            deadline = NSDate.distantPast;
        }
        [NSApp updateWindows];
        return inst->window.visible || inst->window.miniaturized;
    }
}
double pulse_embedder_time(void) { return CACurrentMediaTime(); }
Pointer pulse_embedder_poll(int32_t handle) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->pcount) return (Pointer){0};
    inst->pcount--;
    return inst->pqueue[inst->phead++ % QUEUE_CAP];
}
void pulse_embedder_send(int32_t handle, double x,double y,int phase) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || !inst->surface) return;
        NSPoint p = NSMakePoint(x,y);
        if (inst->window) p = [inst->surface convertPoint:p toView:nil];
        else p.y = inst->surface.bounds.size.height-y;
        NSEvent *e = [NSEvent mouseEventWithType:phase==1?NSEventTypeLeftMouseDown:
            phase==2?NSEventTypeLeftMouseDragged:NSEventTypeLeftMouseUp location:p modifierFlags:0
            timestamp:CACurrentMediaTime() windowNumber:inst->window.windowNumber context:nil
            eventNumber:0 clickCount:1 pressure:phase==3?0:1];
        if (inst->window) [NSApp postEvent:e atStart:NO];
        else if (phase==1) [inst->surface mouseDown:e];
        else if (phase==2) [inst->surface mouseDragged:e];
        else [inst->surface mouseUp:e];
    }
}

int pulse_embedder_begin(int32_t handle) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->surface) return 0;
    if (inst->ctx) CGContextRelease(inst->ctx);
    CGSize s = inst->surface.bounds.size;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    inst->ctx = CGBitmapContextCreate(NULL,s.width,s.height,8,s.width*4,space,
        kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!inst->ctx) return 0;
    CGContextTranslateCTM(inst->ctx,0,s.height);
    CGContextScaleCTM(inst->ctx,1,-1);
    return 1;
}
uint64_t pulse_embedder_present(int32_t handle) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || !inst->surface) return 0;
        inst->painted = 0;
        if (inst->window) [inst->surface display];
        else [inst->surface drawRect:inst->surface.bounds];
        if (!inst->painted && inst->ctx) {
            uint8_t *bytes = CGBitmapContextGetData(inst->ctx);
            size_t n = CGBitmapContextGetBytesPerRow(inst->ctx) * CGBitmapContextGetHeight(inst->ctx);
            uint64_t h = 14695981039346656037ULL;
            for (size_t i = 0; i < n; i++) h = (h ^ bytes[i]) * 1099511628211ULL;
            inst->painted = h;
        }
        return inst->painted;
    }
}
uint32_t pulse_embedder_pixel(int32_t handle, int x,int y) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->ctx || x<0 || y<0 || x>=CGBitmapContextGetWidth(inst->ctx) || y>=CGBitmapContextGetHeight(inst->ctx)) return 0;
    uint8_t *p = CGBitmapContextGetData(inst->ctx);
    return ntohl(((uint32_t*)p)[y*CGBitmapContextGetWidth(inst->ctx)+x]);
}
void pulse_embedder_state(int32_t handle, int op,double x,double y) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->ctx) return;
    if (op==0) CGContextSaveGState(inst->ctx);
    if (op==1) CGContextRestoreGState(inst->ctx);
    if (op==2) CGContextTranslateCTM(inst->ctx,x,y);
}
static CGColorRef rgba(uint32_t c) {
    return CGColorCreateSRGB(((c>>16)&255)/255.,((c>>8)&255)/255.,(c&255)/255.,(c>>24)/255.);
}
void pulse_embedder_flood(int32_t handle, uint32_t c) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->ctx) return;
    CGColorRef color = rgba(c);
    CGContextSetFillColorWithColor(inst->ctx,color);
    CGContextFillRect(inst->ctx,CGContextGetClipBoundingBox(inst->ctx));
    CGColorRelease(color);
}
typedef struct { double l,t,r,b,tx,ty,ux,uy,vx,vy,wx,wy; } Box;
void pulse_embedder_shape(int32_t handle, Box a,int mode,uint32_t c,double width,int aa) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->ctx) return;
    CGContextRef ctx = inst->ctx;
    const double k = 1-0.5522847498307936;
    double l=a.l,t=a.t,r=a.r,b=a.b;
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx,l+a.tx,t);
    CGContextAddLineToPoint(ctx,r-a.ux,t);
    CGContextAddCurveToPoint(ctx,r-k*a.ux,t,r,t+k*a.uy,r,t+a.uy);
    CGContextAddLineToPoint(ctx,r,b-a.vy);
    CGContextAddCurveToPoint(ctx,r,b-k*a.vy,r-k*a.vx,b,r-a.vx,b);
    CGContextAddLineToPoint(ctx,l+a.wx,b);
    CGContextAddCurveToPoint(ctx,l+k*a.wx,b,l,b-k*a.wy,l,b-a.wy);
    CGContextAddLineToPoint(ctx,l,t+a.ty);
    CGContextAddCurveToPoint(ctx,l,t+k*a.ty,l+k*a.tx,t,l+a.tx,t);
    CGContextClosePath(ctx);
    CGContextSetShouldAntialias(ctx,aa);
    if (!mode) { CGContextClip(ctx); return; }
    CGColorRef color=rgba(c);
    if (mode==1) {
        CGContextSetFillColorWithColor(ctx,color);
        CGContextFillPath(ctx);
    } else {
        CGContextSetStrokeColorWithColor(ctx,color);
        CGContextSetLineWidth(ctx,width>0?width:1);
        CGContextStrokePath(ctx);
    }
    CGColorRelease(color);
}

Metrics pulse_embedder_measure_text(const char *s,double size,int weight,double kern) {
    @autoreleasepool {
        if (!(size>0)) return (Metrics){0};
        NSFont *font = [NSFont systemFontOfSize:size weight:(weight-400)/600.0];
        NSDictionary *attrs = @{NSFontAttributeName:font, NSKernAttributeName:@(kern)};
        NSAttributedString *str = [[NSAttributedString alloc]
            initWithString:[NSString stringWithUTF8String:s] attributes:attrs];
        CTLineRef run = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)str);
        CGFloat ascent, descent, leading;
        double advance = CTLineGetTypographicBounds(run,&ascent,&descent,&leading);
        CFRelease(run);
        return (Metrics){advance,ascent+descent+leading};
    }
}
void pulse_embedder_text(int32_t handle, const char *s,double size,int weight,double kern,uint32_t color,double x,double y) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || !inst->ctx || !(size>0)) return;
        CGContextRef ctx = inst->ctx;
        NSFont *font = [NSFont systemFontOfSize:size weight:(weight-400)/600.0];
        CGColorRef ink = rgba(color);
        NSDictionary *attrs = @{NSFontAttributeName:font, NSKernAttributeName:@(kern),
            (__bridge NSString*)kCTForegroundColorAttributeName:(__bridge id)ink};
        CGColorRelease(ink);
        NSAttributedString *str = [[NSAttributedString alloc]
            initWithString:[NSString stringWithUTF8String:s] attributes:attrs];
        CTLineRef run = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)str);
        CGFloat ascent, descent, leading;
        CTLineGetTypographicBounds(run,&ascent,&descent,&leading);
        CGContextSaveGState(ctx);
        CGContextSetShouldAntialias(ctx,true);
        CGContextTranslateCTM(ctx,x,y+ascent);
        CGContextScaleCTM(ctx,1,-1);
        CGContextSetTextMatrix(ctx,CGAffineTransformIdentity);
        CGContextSetTextPosition(ctx,0,0);
        CTLineDraw(run,ctx);
        CGContextRestoreGState(ctx);
        CFRelease(run);
    }
}

void pulse_embedder_start_ax(int32_t handle) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst) return;
        inst->children = [NSMutableArray array];
    }
}
void pulse_embedder_node(int32_t handle, uint64_t key,int button,const char *label,const char *value,
                         double x,double y,double w,double h) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst) return;
        PulseElement *node = (PulseElement*)inst->elements[@(key)];
        NSString *v = [NSString stringWithUTF8String:value];
        BOOL changed = node && ![node.accessibilityValue isEqual:v];
        if (!node) {
            node = [[PulseElement alloc] init];
            inst->elements[@(key)] = node;
            node.accessibilityParent = inst->surface;
            node.accessibilityElement = YES;
        }
        node.accessibilityRole = button ? NSAccessibilityButtonRole : NSAccessibilityStaticTextRole;
        node.accessibilityLabel = [NSString stringWithUTF8String:label];
        node.accessibilityValue = v;
        NSRect rect = NSMakeRect(x,y,w,h);
        node.localFrame = rect;
        [inst->children addObject:node];
        if (changed) {
            NSAccessibilityPostNotification(node,NSAccessibilityValueChangedNotification);
            inst->notes++;
        }
    }
}
void pulse_embedder_end_ax(int32_t handle) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst) return;
        inst->surface.accessibilityChildren = inst->children;
        for (NSNumber *key in inst->elements.allKeys)
            if (![inst->children containsObject:inst->elements[key]]) [inst->elements removeObjectForKey:key];
    }
}
uint64_t pulse_embedder_notes(int32_t handle) {
    PulseInstance *inst = instance_for(handle);
    return inst ? inst->notes : 0;
}
int pulse_embedder_matches(int32_t handle, uint64_t key,int button,const char *label,const char *value) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst) return 0;
        PulseElement *node = (PulseElement*)inst->elements[@(key)];
        return [inst->surface.accessibilityChildren containsObject:node] && node.isAccessibilityElement &&
            [node.accessibilityRole isEqual:button?NSAccessibilityButtonRole:NSAccessibilityStaticTextRole] &&
            [node.accessibilityLabel isEqual:[NSString stringWithUTF8String:label]] &&
            [node.accessibilityValue isEqual:[NSString stringWithUTF8String:value]] &&
            !NSIsEmptyRect(node.accessibilityFrame);
    }
}

int pulse_embedder_frame_matches(int32_t handle, uint64_t key,double x,double y,double w,double h) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst) return 0;
        PulseElement *node = (PulseElement*)inst->elements[@(key)];
        if (!node || ![inst->surface.accessibilityChildren containsObject:node]) return 0;
        NSRect actual = node.accessibilityFrame;
        if (inst->surface.window) {
            actual = [inst->surface convertRect:[inst->surface.window convertRectFromScreen:actual] fromView:nil];
        }
        NSRect want = NSMakeRect(x,y,w,h);
        return fabs(actual.origin.x - want.origin.x) < 0.01 &&
            fabs(actual.origin.y - want.origin.y) < 0.01 &&
            fabs(actual.size.width - want.size.width) < 0.01 &&
            fabs(actual.size.height - want.size.height) < 0.01;
    }
}

// ---------------------------------------------------------------------------
// Key / scroll / IME / resize (headless injection + capture)
// ---------------------------------------------------------------------------

void pulse_embedder_send_key(int32_t handle, int code,int kind,unsigned int ignoring,unsigned int character) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || code < 0) return;
    enqueue_key(inst, (Key){code, kind, ignoring, character});
}
Key pulse_embedder_poll_key(int32_t handle) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->kqueue.length) return (Key){0, -1, 0, 0};
    Key key;
    [inst->kqueue getBytes:&key range:NSMakeRange(inst->khead, sizeof(key))];
    inst->khead += sizeof(key);
    if (inst->khead == inst->kqueue.length) {
        inst->kqueue.length = 0;
        inst->khead = 0;
    } else if (inst->khead >= QUEUE_CAP * sizeof(key) && inst->khead >= inst->kqueue.length / 2) {
        // Bound consumed storage even for clients that only partially drain.
        [inst->kqueue replaceBytesInRange:NSMakeRange(0, inst->khead) withBytes:NULL length:0];
        inst->khead = 0;
    }
    return key;
}

void pulse_embedder_send_scroll(int32_t handle, double dx,double dy) {
    PulseInstance *inst = instance_for(handle);
    if (!inst) return;
    enqueue_scroll(inst, (Scroll){dx, dy, SCROLL_DELTA});
}
Scroll pulse_embedder_poll_scroll(int32_t handle) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->scount) return (Scroll){0, 0, SCROLL_EMPTY};
    inst->scount--;
    return inst->squeue[inst->shead++ % QUEUE_CAP];
}

void pulse_embedder_send_ime(int32_t handle, int kind,const char *text) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst) return;
        NSString *s = text ? [NSString stringWithUTF8String:text] : @"";
        enqueue_ime(inst, kind, s ?: @"");
    }
}
int pulse_embedder_ime_text_len(int32_t handle) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || inst->imeEvents.count == 0) return -1;
        NSString *text = inst->imeEvents[0][@"text"] ?: @"";
        const char *utf8 = text.UTF8String ?: "";
        size_t n = strlen(utf8);
        return n > (size_t)INT32_MAX ? INT32_MAX : (int)n;
    }
}
int pulse_embedder_poll_ime(int32_t handle, uint8_t *out, size_t out_len) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || inst->imeEvents.count == 0) return -1;
        NSDictionary *event = inst->imeEvents[0];
        NSString *text = event[@"text"] ?: @"";
        const char *utf8 = text.UTF8String ?: "";
        size_t n = strlen(utf8);
        if (out && out_len > 0 && n >= out_len) {
            // Keep the event queued so the caller can retry with a larger buffer.
            return -2;
        }
        [inst->imeEvents removeObjectAtIndex:0];
        int kind = [event[@"kind"] intValue];
        if (out && out_len > 0) {
            memcpy(out, utf8, n);
            out[n] = '\0';
        }
        return kind;
    }
}

int pulse_embedder_resize(int32_t handle, int w,int h) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || !inst->surface) return 0;
        if (w<=0 || h<=0 || w>8192 || h>8192) return 0;
        NSRect bounds = NSMakeRect(0,0,w,h);
        inst->surface.frame = bounds;
        if (inst->window) [inst->window setContentSize:NSMakeSize(w,h)];
        inst->width = w;
        inst->height = h;
        return 1;
    }
}
int pulse_embedder_surface_width(int32_t handle) {
    PulseInstance *inst = instance_for(handle);
    return inst ? inst->width : 0;
}
int pulse_embedder_surface_height(int32_t handle) {
    PulseInstance *inst = instance_for(handle);
    return inst ? inst->height : 0;
}

// Headless drivers for the live responder / NSTextInputClient path. These
// synthesize AppKit events and call the same view methods a real window uses.
void pulse_embedder_live_key(int32_t handle, int code, int kind, const char *chars,
                             const char *ignoring, unsigned long modifiers) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || !inst->surface || code < 0) return;
        NSEventType type = kind == KEY_UP ? NSEventTypeKeyUp : NSEventTypeKeyDown;
        NSString *c = chars ? [NSString stringWithUTF8String:chars] : @"";
        NSString *im = ignoring ? [NSString stringWithUTF8String:ignoring] : @"";
        NSEvent *e = [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:modifiers
            timestamp:CACurrentMediaTime() windowNumber:inst->window.windowNumber context:nil
            characters:c charactersIgnoringModifiers:im isARepeat:kind == KEY_REPEAT keyCode:(unsigned short)code];
        if (!e) return;
        if (kind == KEY_UP) [inst->surface keyUp:e];
        else [inst->surface keyDown:e];
    }
}
void pulse_embedder_live_flags(int32_t handle, int code, unsigned long modifiers) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || !inst->surface || code < 0) return;
        NSEvent *e = [NSEvent keyEventWithType:NSEventTypeFlagsChanged location:NSZeroPoint
            modifierFlags:modifiers timestamp:CACurrentMediaTime() windowNumber:inst->window.windowNumber
            context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:(unsigned short)code];
        if (e) [inst->surface flagsChanged:e];
    }
}
void pulse_embedder_live_scroll(int32_t handle, double dx, double dy) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || !inst->surface) return;
        CGEventRef cg = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 2, (int32_t)dy, (int32_t)dx);
        if (!cg) return;
        NSEvent *e = [NSEvent eventWithCGEvent:cg];
        CFRelease(cg);
        if (e) [inst->surface scrollWheel:e];
    }
}
void pulse_embedder_ime_insert(int32_t handle, const char *text) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || !inst->surface) return;
        NSString *s = text ? [NSString stringWithUTF8String:text] : @"";
        [inst->surface insertText:s replacementRange:NSMakeRange(NSNotFound, 0)];
    }
}
void pulse_embedder_ime_mark(int32_t handle, const char *text) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || !inst->surface) return;
        NSString *s = text ? [NSString stringWithUTF8String:text] : @"";
        [inst->surface setMarkedText:s selectedRange:NSMakeRange(s.length, 0)
            replacementRange:NSMakeRange(NSNotFound, 0)];
    }
}
void pulse_embedder_ime_unmark(int32_t handle) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || !inst->surface) return;
        [inst->surface unmarkText];
    }
}
int pulse_embedder_ime_has_marked(int32_t handle) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->surface) return 0;
    return inst->surface.hasMarkedText ? 1 : 0;
}

// Copy a top-left RGBA8888 Metal/software surface into the current bitmap.
// Flutter macOS presents GPU frames through FlutterSurfaceManager onto the
// FlutterView layer; Pulse's Metal kernels write a CPU-readable RGBA buffer
// (T-043), so the embedder blits that buffer into the AppKit surface that
// drawRect: and pulse_embedder_pixel already read.
int pulse_embedder_blit(int32_t handle, const uint8_t *pixels, size_t pixels_len,
                        int width, int height) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->ctx || !pixels || width <= 0 || height <= 0) return 0;
    size_t need = (size_t)width * (size_t)height * 4;
    if (pixels_len < need) return 0;
    if ((int)CGBitmapContextGetWidth(inst->ctx) != width ||
        (int)CGBitmapContextGetHeight(inst->ctx) != height) return 0;
    uint8_t *dst = CGBitmapContextGetData(inst->ctx);
    if (!dst) return 0;
    size_t stride = CGBitmapContextGetBytesPerRow(inst->ctx);
    for (int y = 0; y < height; y++) {
        memcpy(dst + (size_t)y * stride, pixels + (size_t)y * (size_t)width * 4,
               (size_t)width * 4);
    }
    return 1;
}

int pulse_embedder_has_window(int32_t handle) {
    PulseInstance *inst = instance_for(handle);
    return inst && inst->window ? 1 : 0;
}
