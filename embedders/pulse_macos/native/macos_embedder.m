#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>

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
typedef struct { double dx; double dy; } Scroll;

enum { KEY_DOWN = 0, KEY_REPEAT = 1, KEY_UP = 2 };
enum { IME_COMPOSING = 0, IME_COMMIT = 1 };

#define QUEUE_CAP 256
#define IME_TEXT_CAP 64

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
    Key kqueue[QUEUE_CAP]; unsigned khead, kcount;
    Scroll squeue[QUEUE_CAP]; unsigned shead, scount;
    int ime_kind[QUEUE_CAP]; char ime_text[QUEUE_CAP][IME_TEXT_CAP]; unsigned ihead, icount;
    int width, height;
}
@end
@implementation PulseInstance
- (void)dealloc {
    if (ctx) CGContextRelease(ctx);
}
@end

static NSMutableDictionary<NSNumber*, PulseInstance*> *g_instances;
static int64_t g_next_handle = 0;

static PulseInstance *instance_for(int64_t handle) {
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
    if (inst->kcount == QUEUE_CAP) {
        // Drop the oldest key when the ring overflows (keys are not stateful).
        inst->khead = (inst->khead + 1) % QUEUE_CAP;
        inst->kcount = QUEUE_CAP - 1;
    }
    inst->kqueue[(inst->khead + inst->kcount++) % QUEUE_CAP] = k;
}

static void enqueue_scroll(PulseInstance *inst, Scroll s) {
    if (inst->scount == QUEUE_CAP) {
        inst->shead = (inst->shead + 1) % QUEUE_CAP;
        inst->scount = QUEUE_CAP - 1;
    }
    inst->squeue[(inst->shead + inst->scount++) % QUEUE_CAP] = s;
}

static void enqueue_ime(PulseInstance *inst, int kind, const char *text) {
    if (inst->icount == QUEUE_CAP) {
        inst->ihead = (inst->ihead + 1) % QUEUE_CAP;
        inst->icount = QUEUE_CAP - 1;
    }
    unsigned idx = (inst->ihead + inst->icount++) % QUEUE_CAP;
    inst->ime_kind[idx] = kind;
    size_t n = 0;
    if (text) {
        n = strlen(text);
        if (n >= IME_TEXT_CAP) n = IME_TEXT_CAP - 1;
        memcpy(inst->ime_text[idx], text, n);
    }
    inst->ime_text[idx][n] = '\0';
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
}
- (void)keyUp:(NSEvent*)e {
    enqueue_key(self.owner, (Key){e.keyCode, KEY_UP, 0, 0});
}
- (void)flagsChanged:(NSEvent*)e {
    // Modifier keys arrive as flagsChanged. Map the key code to its flag bit
    // and report a down or up; CapsLock always produces a down+up pair (the
    // embedder never observes its release).
    NSUInteger flag = 0;
    switch (e.keyCode) {
        case 0x38: flag = NSEventModifierFlagShift; break;
        case 0x3c: flag = NSEventModifierFlagShift; break;
        case 0x3b: flag = NSEventModifierFlagControl; break;
        case 0x3e: flag = NSEventModifierFlagControl; break;
        case 0x3a: flag = NSEventModifierFlagOption; break;
        case 0x3d: flag = NSEventModifierFlagOption; break;
        case 0x37: flag = NSEventModifierFlagCommand; break;
        case 0x36: flag = NSEventModifierFlagCommand; break;
        default: break;
    }
    if (e.keyCode == 0x39) { // CapsLock
        enqueue_key(self.owner, (Key){e.keyCode, KEY_DOWN, 0, 0});
        enqueue_key(self.owner, (Key){e.keyCode, KEY_UP, 0, 0});
        return;
    }
    if (flag == 0) return;
    int kind = (e.modifierFlags & flag) ? KEY_DOWN : KEY_UP;
    enqueue_key(self.owner, (Key){e.keyCode, kind, 0, 0});
}
- (void)scrollWheel:(NSEvent*)e {
    enqueue_scroll(self.owner, (Scroll){e.scrollingDeltaX, e.scrollingDeltaY});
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
        CGContextTranslateCTM(dst,0,self.bounds.size.height);
        CGContextScaleCTM(dst,1,-1);
        CGContextDrawImage(dst,self.bounds,image);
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
    NSString *text = [string isKindOfClass:[NSAttributedString class]] ? [string string] : string;
    enqueue_ime(self.owner, IME_COMMIT, text ? [text UTF8String] : "");
}
- (void)setMarkedText:(id)string selectedRange:(NSRange)selectedRange replacementRange:(NSRange)replacementRange {
    NSString *text = [string isKindOfClass:[NSAttributedString class]] ? [string string] : string;
    enqueue_ime(self.owner, IME_COMPOSING, text ? [text UTF8String] : "");
}
- (void)unmarkText {
    enqueue_ime(self.owner, IME_COMMIT, "");
}
- (BOOL)hasMarkedText { return NO; }
- (NSRange)markedRange { return NSMakeRange(NSNotFound, 0); }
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

int64_t pulse_embedder_open(int w,int h,int visible) {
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
        surface.accessibilityElement = NO;
        surface.owner = inst;
        inst->surface = surface;
        inst->elements = [NSMutableDictionary dictionary];
        inst->notes = inst->painted = 0;
        inst->phead = inst->pcount = inst->khead = inst->kcount = 0;
        inst->shead = inst->scount = inst->ihead = inst->icount = 0;
        inst->width = w;
        inst->height = h;
        if (visible) {
            NSWindow *window = [[NSWindow alloc] initWithContentRect:bounds
                styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable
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
        int64_t handle = ++g_next_handle;
        g_instances[@(handle)] = inst;
        return handle;
    }
}
void pulse_embedder_close(int64_t handle) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst) return;
        [inst->window close];
        inst->window = nil;
        inst->surface.accessibilityChildren = @[];
        inst->elements = nil;
        inst->children = nil;
        inst->surface = nil;
        if (inst->ctx) CGContextRelease(inst->ctx);
        inst->ctx = NULL;
        [g_instances removeObjectForKey:@(handle)];
    }
}
int pulse_embedder_pump(int64_t handle) {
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
Pointer pulse_embedder_poll(int64_t handle) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->pcount) return (Pointer){0};
    inst->pcount--;
    return inst->pqueue[inst->phead++ % QUEUE_CAP];
}
void pulse_embedder_send(int64_t handle, double x,double y,int phase) {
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

int pulse_embedder_begin(int64_t handle) {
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
uint64_t pulse_embedder_present(int64_t handle) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst || !inst->surface) return 0;
        inst->painted = 0;
        if (inst->window) [inst->surface display];
        else [inst->surface drawRect:inst->surface.bounds];
        return inst->painted;
    }
}
uint32_t pulse_embedder_pixel(int64_t handle, int x,int y) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->ctx || x<0 || y<0 || x>=CGBitmapContextGetWidth(inst->ctx) || y>=CGBitmapContextGetHeight(inst->ctx)) return 0;
    uint8_t *p = CGBitmapContextGetData(inst->ctx);
    return ntohl(((uint32_t*)p)[y*CGBitmapContextGetWidth(inst->ctx)+x]);
}
void pulse_embedder_state(int64_t handle, int op,double x,double y) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->ctx) return;
    if (op==0) CGContextSaveGState(inst->ctx);
    if (op==1) CGContextRestoreGState(inst->ctx);
    if (op==2) CGContextTranslateCTM(inst->ctx,x,y);
}
static CGColorRef rgba(uint32_t c) {
    return CGColorCreateSRGB(((c>>16)&255)/255.,((c>>8)&255)/255.,(c&255)/255.,(c>>24)/255.);
}
void pulse_embedder_flood(int64_t handle, uint32_t c) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->ctx) return;
    CGColorRef color = rgba(c);
    CGContextSetFillColorWithColor(inst->ctx,color);
    CGContextFillRect(inst->ctx,CGContextGetClipBoundingBox(inst->ctx));
    CGColorRelease(color);
}
typedef struct { double l,t,r,b,tx,ty,ux,uy,vx,vy,wx,wy; } Box;
void pulse_embedder_shape(int64_t handle, Box a,int mode,uint32_t c,double width,int aa) {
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
void pulse_embedder_text(int64_t handle, const char *s,double size,int weight,double kern,uint32_t color,double x,double y) {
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

void pulse_embedder_start_ax(int64_t handle) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst) return;
        inst->children = [NSMutableArray array];
    }
}
void pulse_embedder_node(int64_t handle, uint64_t key,int button,const char *label,const char *value,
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
void pulse_embedder_end_ax(int64_t handle) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst) return;
        inst->surface.accessibilityChildren = inst->children;
        for (NSNumber *key in inst->elements.allKeys)
            if (![inst->children containsObject:inst->elements[key]]) [inst->elements removeObjectForKey:key];
    }
}
uint64_t pulse_embedder_notes(int64_t handle) {
    PulseInstance *inst = instance_for(handle);
    return inst ? inst->notes : 0;
}
int pulse_embedder_matches(int64_t handle, uint64_t key,int button,const char *label,const char *value) {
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

int pulse_embedder_frame_matches(int64_t handle, uint64_t key,double x,double y,double w,double h) {
    @autoreleasepool {
        PulseInstance *inst = instance_for(handle);
        if (!inst) return 0;
        PulseElement *node = (PulseElement*)inst->elements[@(key)];
        if (!node || ![inst->surface.accessibilityChildren containsObject:node]) return 0;
        NSRect actual = node.accessibilityFrame;
        if (inst->surface.window) {
            actual = [inst->surface convertRect:[inst->surface.window convertRectFromScreen:actual] fromView:nil];
        }
        return NSEqualRects(actual, NSMakeRect(x,y,w,h));
    }
}

// ---------------------------------------------------------------------------
// Key / scroll / IME / resize (headless injection + capture)
// ---------------------------------------------------------------------------

void pulse_embedder_send_key(int64_t handle, int code,int kind,unsigned int ignoring,unsigned int character) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || code < 0) return;
    enqueue_key(inst, (Key){code, kind, ignoring, character});
}
Key pulse_embedder_poll_key(int64_t handle) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->kcount) return (Key){0, -1, 0, 0};
    inst->kcount--;
    return inst->kqueue[inst->khead++ % QUEUE_CAP];
}

void pulse_embedder_send_scroll(int64_t handle, double dx,double dy) {
    PulseInstance *inst = instance_for(handle);
    if (!inst) return;
    if (dx == 0 && dy == 0) return; // zero-delta is reserved as the empty sentinel
    enqueue_scroll(inst, (Scroll){dx, dy});
}
Scroll pulse_embedder_poll_scroll(int64_t handle) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->scount) return (Scroll){0, 0};
    inst->scount--;
    return inst->squeue[inst->shead++ % QUEUE_CAP];
}

void pulse_embedder_send_ime(int64_t handle, int kind,const char *text) {
    PulseInstance *inst = instance_for(handle);
    if (!inst) return;
    enqueue_ime(inst, kind, text);
}
int pulse_embedder_poll_ime(int64_t handle, uint8_t *out, size_t out_len) {
    PulseInstance *inst = instance_for(handle);
    if (!inst || !inst->icount) return -1;
    unsigned idx = inst->ihead++ % QUEUE_CAP;
    inst->icount--;
    int kind = inst->ime_kind[idx];
    if (out && out_len > 0) {
        size_t n = strlen(inst->ime_text[idx]);
        if (n >= out_len) n = out_len - 1;
        memcpy(out, inst->ime_text[idx], n);
        out[n] = '\0';
    }
    return kind;
}

int pulse_embedder_resize(int64_t handle, int w,int h) {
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
int pulse_embedder_surface_width(int64_t handle) {
    PulseInstance *inst = instance_for(handle);
    return inst ? inst->width : 0;
}
int pulse_embedder_surface_height(int64_t handle) {
    PulseInstance *inst = instance_for(handle);
    return inst ? inst->height : 0;
}
