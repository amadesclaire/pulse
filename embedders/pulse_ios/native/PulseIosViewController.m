//
// PulseIosViewController.m — native iOS (UIKit) runner for the Pulse embedder.
//
// T-031. Mobile analogue of embedders/pulse_macos/native/macos_embedder.m. It
// drives the C ABI exported by
//   blood build pulse_embedder_abi --emit staticlib --target ios-sim-arm64 --emit-header ...
// (see build_ios_sim.sh): it creates an engine handle sized from the view's
// bounds, forwards UITouch events, pumps frames, presents the software-
// rasterized RGBA surface, mirrors the semantics JSON into
// UIAccessibilityElements, and gates frame production on the UIApplication
// lifecycle.
//
// PARTIAL BRIDGE (temporary, see docs/evidence/T-031.md, follow-up T-031-F1):
// the T-025 ABI is a counter-only replay log. It has no lifecycle, key,
// device-pixel-ratio, resize or multi-pointer entry points and its semantics
// JSON carries only `is_button`. Consequently this runner does NOT call the
// Blood `pulse_ios` bridge (`IosEmbedderHost`, `TouchTracker`, `traits_for`);
// those are exercised headlessly in ios_tests.blood. Here:
//   - lifecycle: notifications pause/resume the display link (no frames while
//     inactive/backgrounded); the engine-side AppLifecycleState is NOT updated.
//   - touches: only the first active UITouch is forwarded (ABI pointer id 1);
//     additional fingers are dropped explicitly rather than merged.
//   - accessibility: only UIAccessibilityTraitButton can be derived from the
//     JSON; StaticText/Header/Adjustable need ABI flags.
//   - the surface is rasterized at the engine's logical size (points, 1x) and
//     scaled into the view; UIScreen.scale cannot be passed to the ABI.
//
// Pointer phases match FlutterPointerPhase in
// engine/src/flutter/shell/platform/embedder/embedder.h:
//   kCancel=0, kUp=1, kDown=2, kMove=3.
// Touch phase mapping follows PointerDataChangeFromUITouchPhase in
// engine/src/flutter/shell/platform/darwin/ios/framework/Source/FlutterViewController.mm
// (UITouchPhaseStationary -> kMove).

#import <UIKit/UIKit.h>

#include <stdlib.h>
#include <string.h>

#include "pulse_embedder_abi.h"
#import "PulseIosViewController.h"

// --- ABI phase constants (must match embedder.h) ---------------------------
static const int32_t kPhaseCancel = 0;
static const int32_t kPhaseUp     = 1;
static const int32_t kPhaseDown   = 2;
static const int32_t kPhaseMove   = 3;

int32_t PulseIosAbiPhaseForTouchPhase(UITouchPhase phase) {
    switch (phase) {
        case UITouchPhaseBegan:      return kPhaseDown;
        case UITouchPhaseMoved:      return kPhaseMove;
        // "There is no EVENT_TYPE_POINTER_STATIONARY. So we just pass a move type"
        case UITouchPhaseStationary: return kPhaseMove;
        case UITouchPhaseEnded:      return kPhaseUp;
        case UITouchPhaseCancelled:  return kPhaseCancel;
        default:                     return -1;  // regions / unknown phases
    }
}

/// Breaks the CADisplayLink -> target retain cycle.
@interface PulseWeakTicker : NSObject
@property (nonatomic, weak) PulseIosViewController *owner;
@end

@interface PulseIosViewController ()
@property (nonatomic, assign) int32_t handle;
@property (nonatomic, assign) uint32_t engineWidth;
@property (nonatomic, assign) uint32_t engineHeight;
@property (nonatomic, strong) PulseSurfaceView *surfaceView;
@property (nonatomic, strong) CADisplayLink *displayLink;
@property (nonatomic, assign) CFTimeInterval lastTimestamp;
@property (nonatomic, assign) BOOL needsPump;
@property (nonatomic, weak) UITouch *primaryTouch;
- (void)tick:(CADisplayLink *)link;
@end

@implementation PulseWeakTicker
- (void)tick:(CADisplayLink *)link {
    PulseIosViewController *owner = self.owner;
    if (owner == nil) {
        [link invalidate];
        return;
    }
    [owner tick:link];
}
@end

@implementation PulseSurfaceView {
    uint8_t *_rgba;
}

- (void)dealloc {
    free(_rgba);
}

- (uint8_t *)rgba {
    return _rgba;
}

- (BOOL)resizeToWidth:(NSUInteger)width height:(NSUInteger)height {
    free(_rgba);
    _rgba = NULL;
    _pixelWidth = 0;
    _pixelHeight = 0;
    if (width == 0 || height == 0) {
        return NO;
    }
    _rgba = (uint8_t *)calloc(width * height, 4);
    if (_rgba == NULL) {
        return NO;
    }
    _pixelWidth = width;
    _pixelHeight = height;
    return YES;
}

- (void)drawRect:(CGRect)rect {
    if (_rgba == NULL) {
        [[UIColor whiteColor] setFill];
        UIRectFill(rect);
        return;
    }
    // RGBA8888 rows, top-left origin. Alpha is ignored (the rasterizer clears
    // to opaque white).
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(
        _rgba, _pixelWidth, _pixelHeight, 8, _pixelWidth * 4,
        colorSpace, kCGImageAlphaNoneSkipLast | kCGBitmapByteOrderDefault);
    CGColorSpaceRelease(colorSpace);
    if (ctx == NULL) {
        return;
    }
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (image == NULL) {
        return;
    }
    // CGContextDrawImage draws in Quartz's bottom-left-origin space, while the
    // UIKit drawing context is flipped to top-left, so drawing the image
    // directly would render it upside down. UIImage -drawInRect: applies the
    // flip for us. The engine surface is exactly engineWidth x engineHeight
    // points, so it is scaled into the bounds without cropping.
    UIImage *ui = [UIImage imageWithCGImage:image];
    CGImageRelease(image);
    [ui drawInRect:self.bounds];
}

@end

@implementation PulseIosViewController

- (void)loadView {
    PulseSurfaceView *view = [[PulseSurfaceView alloc] initWithFrame:CGRectZero];
    view.backgroundColor = [UIColor whiteColor];
    // The ABI has a single pointer; extra touches are delivered so we can drop
    // them explicitly (see touches* below) instead of merging them.
    view.multipleTouchEnabled = YES;
    view.isAccessibilityElement = NO;
    self.surfaceView = view;
    self.view = view;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(applicationDidBecomeActive:)
                   name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(applicationWillResignActive:)
                   name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(applicationDidEnterBackground:)
                   name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(applicationWillEnterForeground:)
                   name:UIApplicationWillEnterForegroundNotification object:nil];
    [center addObserver:self selector:@selector(applicationWillTerminate:)
                   name:UIApplicationWillTerminateNotification object:nil];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.handle > 0) {
        // The ABI cannot resize an engine; rotation keeps the first extent.
        return;
    }
    // bounds are in points (logical pixels), which is the coordinate space
    // the engine lays out in and UITouch -locationInView: reports.
    CGSize logical = self.view.bounds.size;
    uint32_t width = (uint32_t)floor(logical.width);
    uint32_t height = (uint32_t)floor(logical.height);
    if (width == 0 || height == 0) {
        return;  // not laid out yet
    }
    int32_t handle = pulse_embedder_create(width, height);
    if (handle <= 0) {
        NSLog(@"[pulse] pulse_embedder_create(%u, %u) failed: %d", width, height, handle);
        return;
    }
    self.handle = handle;
    self.engineWidth = width;
    self.engineHeight = height;
    if (![self.surfaceView resizeToWidth:width height:height]) {
        NSLog(@"[pulse] surface allocation failed");
        return;
    }
    NSLog(@"[pulse] engine %d created %ux%u (UIScreen.scale %.1f not forwarded: ABI has no DPR)",
          handle, width, height, (double)self.view.window.screen.scale);
    [self pumpWithDelta:0];  // first frame

    PulseWeakTicker *ticker = [[PulseWeakTicker alloc] init];
    ticker.owner = self;
    CADisplayLink *link = [CADisplayLink displayLinkWithTarget:ticker selector:@selector(tick:)];
    [link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    self.displayLink = link;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.displayLink invalidate];
    [self destroyEngine];
}

- (void)destroyEngine {
    if (self.handle > 0) {
        pulse_embedder_destroy(self.handle);
        self.handle = 0;
    }
}

- (int32_t)engineHandle {
    return self.handle;
}

- (CGSize)engineSize {
    return CGSizeMake(self.engineWidth, self.engineHeight);
}

// --- Frames ----------------------------------------------------------------

- (void)tick:(CADisplayLink *)link {
    if (self.handle <= 0) {
        return;
    }
    if (self.lastTimestamp == 0) {
        self.lastTimestamp = link.timestamp;
        return;
    }
    int64_t dtUs = (int64_t)((link.timestamp - self.lastTimestamp) * 1e6);
    self.lastTimestamp = link.timestamp;
    // The T-025 ABI replays its whole op log on every pump, so pumping on every
    // vsync would grow the log without bound. Pump only after input until the
    // ABI keeps a live engine (T-031-F1).
    if (!self.needsPump) {
        return;
    }
    self.needsPump = NO;
    [self pumpWithDelta:dtUs];
}

- (void)pumpWithDelta:(int64_t)dtUs {
    int32_t painted = pulse_embedder_pump_frame(self.handle, dtUs);
    if (painted < 0) {
        NSLog(@"[pulse] pump_frame failed: %d (trap %d)", painted, blood_last_trap_code());
        return;
    }
    if (painted > 0) {
        [self presentSurface];
        [self refreshAccessibility];
    }
}

/// Copy the current RGBA surface out of the ABI and into the view.
- (void)presentSurface {
    int32_t need = pulse_embedder_copy_rgba(self.handle, NULL, 0);
    size_t expected = (size_t)self.engineWidth * self.engineHeight * 4;
    if (need <= 0 || (size_t)need != expected || self.surfaceView.rgba == NULL) {
        NSLog(@"[pulse] unexpected surface size %d (expected %zu)", need, expected);
        return;
    }
    pulse_embedder_copy_rgba(self.handle, self.surfaceView.rgba, (size_t)need);
    [self.surfaceView setNeedsDisplay];
}

// --- UITouch -> ABI pointer --------------------------------------------------

- (void)sendTouch:(UITouch *)touch {
    if (self.handle <= 0) {
        return;
    }
    if (touch.phase == UITouchPhaseBegan) {
        if (self.primaryTouch != nil) {
            return;  // second finger: the ABI has only pointer id 1
        }
        self.primaryTouch = touch;
    } else if (touch != self.primaryTouch) {
        return;
    }
    int32_t phase = PulseIosAbiPhaseForTouchPhase(touch.phase);
    if (phase < 0) {
        return;
    }
    CGPoint p = [touch locationInView:self.surfaceView];
    // Scale view points into engine points (identity unless bounds changed).
    CGSize b = self.surfaceView.bounds.size;
    double x = b.width > 0 ? p.x * self.engineWidth / b.width : p.x;
    double y = b.height > 0 ? p.y * self.engineHeight / b.height : p.y;
    int64_t ts = (int64_t)(touch.timestamp * 1e6);
    pulse_embedder_send_pointer(self.handle, phase, x, y, ts);
    if (phase == kPhaseUp || phase == kPhaseCancel) {
        self.primaryTouch = nil;
    }
    self.needsPump = YES;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) {
        [self sendTouch:touch];
    }
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) {
        [self sendTouch:touch];
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) {
        [self sendTouch:touch];
    }
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) {
        [self sendTouch:touch];
    }
}

// --- Programmatic input (used by the simulator smoke test) -----------------

- (int32_t)injectTapAtPoint:(CGPoint)point {
    if (self.handle <= 0) {
        return -1;
    }
    int32_t down = pulse_embedder_send_pointer(self.handle, kPhaseDown, point.x, point.y, 0);
    int32_t up = pulse_embedder_send_pointer(self.handle, kPhaseUp, point.x, point.y, 1000);
    if (down < 0 || up < 0) {
        return down < 0 ? down : up;
    }
    self.needsPump = YES;
    return 0;
}

// --- UIApplication lifecycle -----------------------------------------------
// FlutterViewController.mm maps Active -> resumed, Inactive -> inactive,
// Background -> paused, WillTerminate -> detached; the Blood side of that
// mapping is UiLifecycleEvent.to_lifecycle_state. The ABI has no lifecycle
// entry point, so natively we only stop/restart frame production (the engine
// does not produce frames when not resumed) and release the engine on
// termination. Forwarding the AppLifecycleState itself is T-031-F1.

- (void)setFramesPaused:(BOOL)paused {
    self.displayLink.paused = paused;
    if (!paused) {
        self.lastTimestamp = 0;
    }
}

- (void)applicationDidBecomeActive:(NSNotification *)note {
    [self setFramesPaused:NO];
}

- (void)applicationWillResignActive:(NSNotification *)note {
    [self setFramesPaused:YES];
}

- (void)applicationDidEnterBackground:(NSNotification *)note {
    [self setFramesPaused:YES];
}

- (void)applicationWillEnterForeground:(NSNotification *)note {
    // Still inactive until DidBecomeActive.
}

- (void)applicationWillTerminate:(NSNotification *)note {
    [self.displayLink invalidate];
    self.displayLink = nil;
    [self destroyEngine];
}

// --- UIAccessibility bridge ------------------------------------------------
// Mirrors the semantics JSON into UIAccessibilityElements after every painted
// frame. The ABI JSON carries {id,label,value,hint,is_button,rect}; of the
// FlutterSemanticsObject.accessibilityTraits rules only isButton ->
// UIAccessibilityTraitButton can be derived from it (no children, text-field,
// heading or action data), so no StaticText fallback is applied here.

- (void)refreshAccessibility {
    int32_t need = pulse_embedder_copy_semantics_json(self.handle, NULL, 0);
    if (need <= 0) {
        return;
    }
    uint8_t *buf = (uint8_t *)malloc((size_t)need);
    if (buf == NULL) {
        return;
    }
    int32_t got = pulse_embedder_copy_semantics_json(self.handle, buf, (size_t)need);
    if (got != need) {
        free(buf);
        return;
    }
    NSData *data = [NSData dataWithBytesNoCopy:buf length:(NSUInteger)need freeWhenDone:YES];
    NSError *err = nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if (err != nil || ![obj isKindOfClass:[NSDictionary class]]) {
        return;
    }
    NSArray *nodes = obj[@"nodes"];
    if (![nodes isKindOfClass:[NSArray class]]) {
        return;
    }
    CGSize b = self.surfaceView.bounds.size;
    CGFloat sx = self.engineWidth > 0 ? b.width / self.engineWidth : 1.0;
    CGFloat sy = self.engineHeight > 0 ? b.height / self.engineHeight : 1.0;
    NSMutableArray *elements = [NSMutableArray array];
    for (NSDictionary *node in nodes) {
        if (![node isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        NSString *label = node[@"label"];
        NSString *value = node[@"value"];
        if (label.length == 0 && value.length == 0) {
            continue;
        }
        NSDictionary *rect = node[@"rect"];
        double l = [rect[@"left"] doubleValue], t = [rect[@"top"] doubleValue];
        double r = [rect[@"right"] doubleValue], bt = [rect[@"bottom"] doubleValue];
        CGRect frame = CGRectMake(l * sx, t * sy, (r - l) * sx, (bt - t) * sy);
        UIAccessibilityElement *el =
            [[UIAccessibilityElement alloc] initWithAccessibilityContainer:self.surfaceView];
        el.accessibilityLabel = label;
        el.accessibilityValue = value;
        NSString *hint = node[@"hint"];
        if (hint.length > 0) {
            el.accessibilityHint = hint;
        }
        el.accessibilityFrameInContainerSpace = frame;
        el.accessibilityTraits = [node[@"is_button"] boolValue] ? UIAccessibilityTraitButton
                                                                : UIAccessibilityTraitNone;
        [elements addObject:el];
    }
    self.surfaceView.accessibilityElements = elements;
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, nil);
}

- (NSArray *)currentAccessibilityElements {
    return self.surfaceView.accessibilityElements;
}

/// VoiceOver announcement bridge: UIAccessibilityAnnouncementNotification.
/// Not yet fed by the ABI (no announcement channel).
- (void)announce:(NSString *)message {
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, message);
}

@end
