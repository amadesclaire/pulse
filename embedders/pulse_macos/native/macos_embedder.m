#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>

// Single main-thread surface. The bitmap is owned by its context.
typedef struct { double x,y; int phase; } Pointer;
typedef struct { double width,height; } Metrics;
static CGContextRef ctx;
static NSWindow *window;
static NSMutableDictionary<NSNumber*, NSAccessibilityElement*> *elements;
static NSMutableArray *children;
static uint64_t notes, painted;
static Pointer queue[256];
static unsigned head, count;

static void enqueue(Pointer p) {
    // Never leave a recognizer pressed if input exceeds ring capacity.
    if (count == 256) {
        head = 0;
        count = 1;
        queue[0] = (Pointer){p.x,p.y,4};
        if (p.phase != 1) return;
    }
    queue[(head+count++)%256] = p;
}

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

@interface PulseSurface : NSView
@end
static PulseSurface *surface;
@implementation PulseSurface
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent*)e { return YES; }
- (void)record:(NSEvent*)e phase:(int)phase {
    NSPoint p = e.locationInWindow;
    if (self.window) p = [self convertPoint:p fromView:nil];
    else p.y = self.bounds.size.height-p.y;
    enqueue((Pointer){p.x,p.y,phase});
}
- (void)mouseDown:(NSEvent*)e { [self record:e phase:1]; }
- (void)mouseDragged:(NSEvent*)e { [self record:e phase:2]; }
- (void)mouseUp:(NSEvent*)e { [self record:e phase:3]; }
- (void)drawRect:(NSRect)dirty {
    if (!ctx) return;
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
    painted = h;
}
@end

int pulse_embedder_open(int w,int h,int visible) {
    @autoreleasepool {
        if (surface || w<=0 || h<=0 || w>8192 || h>8192 || !NSThread.isMainThread) return 0;
        if (visible) {
            [NSApplication sharedApplication];
            [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
            [NSApp finishLaunching];
        }
        NSRect bounds = NSMakeRect(0,0,w,h);
        surface = [[PulseSurface alloc] initWithFrame:bounds];
        surface.accessibilityElement = NO;
        elements = [NSMutableDictionary dictionary];
        notes = painted = head = count = 0;
        if (visible) {
            window = [[NSWindow alloc] initWithContentRect:bounds
                styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable
                backing:NSBackingStoreBuffered defer:NO];
            window.releasedWhenClosed = NO;
            window.title = @"Pulse";
            window.contentView = surface;
            [window center];
            [window makeKeyAndOrderFront:nil];
            [NSApp activateIgnoringOtherApps:YES];
        }
        return surface && (!visible || window);
    }
}
void pulse_embedder_close(void) {
    @autoreleasepool {
        [window close];
        window = nil;
        surface.accessibilityChildren = @[];
        elements = nil;
        children = nil;
        surface = nil;
        if (ctx) CGContextRelease(ctx);
        ctx = NULL;
    }
}
int pulse_embedder_pump(void) {
    @autoreleasepool {
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:0.016];
        for (int i=0;i<128;i++) {
            NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:deadline
                inMode:NSDefaultRunLoopMode dequeue:YES];
            if (!e) break;
            [NSApp sendEvent:e];
            deadline = NSDate.distantPast;
        }
        [NSApp updateWindows];
        return window.visible || window.miniaturized;
    }
}
double pulse_embedder_time(void) { return CACurrentMediaTime(); }
Pointer pulse_embedder_poll(void) {
    if (!count) return (Pointer){0};
    count--;
    return queue[head++%256];
}
void pulse_embedder_send(double x,double y,int phase) {
    @autoreleasepool {
        NSPoint p = NSMakePoint(x,y);
        if (window) p = [surface convertPoint:p toView:nil];
        else p.y = surface.bounds.size.height-y;
        NSEvent *e = [NSEvent mouseEventWithType:phase==1?NSEventTypeLeftMouseDown:
            phase==2?NSEventTypeLeftMouseDragged:NSEventTypeLeftMouseUp location:p modifierFlags:0
            timestamp:CACurrentMediaTime() windowNumber:window.windowNumber context:nil
            eventNumber:0 clickCount:1 pressure:phase==3?0:1];
        if (window) [NSApp postEvent:e atStart:NO];
        else if (phase==1) [surface mouseDown:e];
        else if (phase==2) [surface mouseDragged:e];
        else [surface mouseUp:e];
    }
}

int pulse_embedder_begin(void) {
    if (!surface) return 0;
    if (ctx) CGContextRelease(ctx);
    CGSize s = surface.bounds.size;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    ctx = CGBitmapContextCreate(NULL,s.width,s.height,8,s.width*4,space,
        kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return 0;
    CGContextTranslateCTM(ctx,0,s.height);
    CGContextScaleCTM(ctx,1,-1);
    return 1;
}
uint64_t pulse_embedder_present(void) {
    @autoreleasepool {
        painted = 0;
        if (window) [surface display];
        else [surface drawRect:surface.bounds];
        return painted;
    }
}
uint32_t pulse_embedder_pixel(int x,int y) {
    if (!ctx || x<0 || y<0 || x>=CGBitmapContextGetWidth(ctx) || y>=CGBitmapContextGetHeight(ctx)) return 0;
    uint8_t *p = CGBitmapContextGetData(ctx);
    return ntohl(((uint32_t*)p)[y*CGBitmapContextGetWidth(ctx)+x]);
}
void pulse_embedder_state(int op,double x,double y) {
    if (op==0) CGContextSaveGState(ctx);
    if (op==1) CGContextRestoreGState(ctx);
    if (op==2) CGContextTranslateCTM(ctx,x,y);
}
static CGColorRef rgba(uint32_t c) {
    return CGColorCreateSRGB(((c>>16)&255)/255.,((c>>8)&255)/255.,(c&255)/255.,(c>>24)/255.);
}
void pulse_embedder_flood(uint32_t c) {
    CGColorRef color = rgba(c);
    CGContextSetFillColorWithColor(ctx,color);
    CGContextFillRect(ctx,CGContextGetClipBoundingBox(ctx));
    CGColorRelease(color);
}
typedef struct { double l,t,r,b,tx,ty,ux,uy,vx,vy,wx,wy; } Box;
void pulse_embedder_shape(Box a,int mode,uint32_t c,double width,int aa) {
    // Cubic quarter ellipses, clockwise from top left.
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

static Metrics line(const char *s,double size,int weight,double kern,uint32_t color,
                    double x,double y,BOOL draw) {
    @autoreleasepool {
        if (!(size>0)) return (Metrics){0};
        NSFont *font = [NSFont systemFontOfSize:size weight:(weight-400)/600.0];
        CGColorRef ink = rgba(color);
        NSDictionary *attrs = @{NSFontAttributeName:font, NSKernAttributeName:@(kern),
            (__bridge NSString*)kCTForegroundColorAttributeName:(__bridge id)ink};
        CGColorRelease(ink);
        NSAttributedString *str = [[NSAttributedString alloc]
            initWithString:[NSString stringWithUTF8String:s] attributes:attrs];
        CTLineRef run = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)str);
        CGFloat ascent, descent, leading;
        double advance = CTLineGetTypographicBounds(run,&ascent,&descent,&leading);
        if (draw) {
            CGContextSaveGState(ctx);
            CGContextSetShouldAntialias(ctx,true);
            CGContextTranslateCTM(ctx,x,y+ascent);
            CGContextScaleCTM(ctx,1,-1);
            CGContextSetTextMatrix(ctx,CGAffineTransformIdentity);
            CGContextSetTextPosition(ctx,0,0);
            CTLineDraw(run,ctx);
            CGContextRestoreGState(ctx);
        }
        CFRelease(run);
        return (Metrics){advance,ascent+descent+leading};
    }
}
Metrics pulse_embedder_measure_text(const char *s,double size,int weight,double kern) {
    return line(s,size,weight,kern,0,0,0,NO);
}
void pulse_embedder_text(const char *s,double size,int weight,double kern,uint32_t color,double x,double y) {
    line(s,size,weight,kern,color,x,y,YES);
}

void pulse_embedder_start_ax(void) { @autoreleasepool { children = [NSMutableArray array]; } }
void pulse_embedder_node(uint64_t key,int button,const char *label,const char *value,
                         double x,double y,double w,double h) {
    @autoreleasepool {
        PulseElement *node = (PulseElement*)elements[@(key)];
        NSString *v = [NSString stringWithUTF8String:value];
        BOOL changed = node && ![node.accessibilityValue isEqual:v];
        if (!node) {
            node = [[PulseElement alloc] init];
            elements[@(key)] = node;
            node.accessibilityParent = surface;
            node.accessibilityElement = YES;
        }
        node.accessibilityRole = button ? NSAccessibilityButtonRole : NSAccessibilityStaticTextRole;
        node.accessibilityLabel = [NSString stringWithUTF8String:label];
        node.accessibilityValue = v;
        NSRect rect = NSMakeRect(x,y,w,h);
        node.localFrame = rect;
        [children addObject:node];
        if (changed) {
            NSAccessibilityPostNotification(node,NSAccessibilityValueChangedNotification);
            notes++;
        }
    }
}
void pulse_embedder_end_ax(void) {
    @autoreleasepool {
        surface.accessibilityChildren = children;
        for (NSNumber *key in elements.allKeys)
            if (![children containsObject:elements[key]]) [elements removeObjectForKey:key];
    }
}
uint64_t pulse_embedder_notes(void) { return notes; }
int pulse_embedder_matches(uint64_t key,int button,const char *label,const char *value) {
    @autoreleasepool {
        PulseElement *node = (PulseElement*)elements[@(key)];
        return [surface.accessibilityChildren containsObject:node] && node.isAccessibilityElement &&
            [node.accessibilityRole isEqual:button?NSAccessibilityButtonRole:NSAccessibilityStaticTextRole] &&
            [node.accessibilityLabel isEqual:[NSString stringWithUTF8String:label]] &&
            [node.accessibilityValue isEqual:[NSString stringWithUTF8String:value]] &&
            !NSIsEmptyRect(node.accessibilityFrame);
    }
}

int pulse_embedder_frame_matches(uint64_t key,double x,double y,double w,double h) {
    @autoreleasepool {
        PulseElement *node = (PulseElement*)elements[@(key)];
        if (!node || ![surface.accessibilityChildren containsObject:node]) return 0;
        NSRect actual = node.accessibilityFrame;
        if (surface.window) {
            actual = [surface convertRect:[surface.window convertRectFromScreen:actual] fromView:nil];
        }
        return NSEqualRects(actual, NSMakeRect(x,y,w,h));
    }
}
