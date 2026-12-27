//
// PulseIosViewController.m — native iOS (UIKit) runner for the Pulse embedder.
//
// T-031. This is the mobile analogue of the macOS host in
// embedders/pulse_macos/native/macos_embedder.m. It drives the C ABI exported
// by `blood build pulse_embedder_abi --emit staticlib --emit-header` (see
// embedders/pulse_embedder_abi/verify_c_abi.sh): it creates an engine handle,
// forwards UITouch events and UIApplication lifecycle notifications, pumps
// frames on a display link, presents the software-rasterized RGBA surface, and
// mirrors the semantics JSON into UIAccessibilityElements.
//
// NOT COMPILED OR RUN ON THIS HOST: this worktree is macOS without the iOS SDK,
// and `blood`'s FFI `Link` targets are common/macos/linux/windows (no iOS). The
// file is reviewed by inspection only — see docs/evidence/T-031.md.
//
// Pointer phases match FlutterPointerPhase in
// engine/src/flutter/shell/platform/embedder/embedder.h:
//   kCancel=0, kUp=1, kDown=2, kMove=3.

#import <UIKit/UIKit.h>

#include "pulse_embedder_abi.h"

// --- ABI phase constants (must match embedder.h) ---------------------------
static const int32_t kPhaseCancel = 0;
static const int32_t kPhaseUp     = 1;
static const int32_t kPhaseDown   = 2;
static const int32_t kPhaseMove   = 3;

// --- UIAccessibility constants (UIAccessibilityConstants.h) ----------------
static const uint64_t kTraitButton = (1ULL << 1);        // UIAccessibilityTraitButton
static const int32_t  kNotificationAnnouncement = 1008;  // UIAccessibilityAnnouncementNotification

/// A UIView that presents the engine's software surface as a bitmap.
@interface PulseSurfaceView : UIView
@property (nonatomic) uint8_t *rgba;
@property (nonatomic) NSUInteger width;
@property (nonatomic) NSUInteger height;
@end

@implementation PulseSurfaceView

- (void)drawRect:(CGRect)rect {
    if (self.rgba == NULL || self.width == 0 || self.height == 0) {
        [[UIColor whiteColor] setFill];
        UIRectFill(rect);
        return;
    }
    // RGBA8888 (non-premultiplied) -> CGImage. The rasterizer emits the pixels
    // in top-left origin, matching UIKit's default (non-flipped) coordinate
    // space, so no vertical flip is needed.
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(
        self.rgba,
        self.width, self.height, 8, self.width * 4,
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
    CGContextRef dest = UIGraphicsGetCurrentContext();
    CGContextSaveGState(dest);
    CGContextTranslateCTM(dest, 0, self.bounds.size.height);
    CGContextScaleCTM(dest, 1.0, -1.0);
    CGContextDrawImage(dest, self.bounds, image);
    CGContextRestoreGState(dest);
    CGImageRelease(image);
}

@end

@interface PulseIosViewController ()
@property (nonatomic, assign) int32_t handle;
@property (nonatomic, strong) PulseSurfaceView *surfaceView;
@property (nonatomic, strong) CADisplayLink *displayLink;
@property (nonatomic, assign) CGFloat lastTimestamp;
@end

@implementation PulseIosViewController

- (void)loadView {
    self.surfaceView = [[PulseSurfaceView alloc] initWithFrame:CGRectZero];
    self.surfaceView.multipleTouchEnabled = YES;
    self.surfaceView.isAccessibilityElement = NO;
    self.view = self.surfaceView;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    // Physical size -> logical size using UIScreen.scale (2.0 or 3.0).
    CGFloat scale = [UIScreen mainScreen].scale;
    CGSize logical = self.view.bounds.size;
    uint32_t width = (uint32_t)(logical.width);
    uint32_t height = (uint32_t)(logical.height);
    (void)scale;

    self.handle = pulse_embedder_create(width, height);
    if (self.handle <= 0) {
        NSLog(@"[pulse] pulse_embedder_create failed: %d", self.handle);
        return;
    }
    // First frame.
    pulse_embedder_pump_frame(self.handle, 0);

    CADisplayLink *link = [CADisplayLink displayLinkWithTarget:self
                                                     selector:@selector(tick:)];
    [link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    self.displayLink = link;
}

- (void)dealloc {
    [self.displayLink invalidate];
    if (self.handle > 0) {
        pulse_embedder_destroy(self.handle);
    }
    if (self.surfaceView.rgba != NULL) {
        free(self.surfaceView.rgba);
    }
}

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
    int32_t painted = pulse_embedder_pump_frame(self.handle, dtUs);
    if (painted > 0) {
        [self presentSurface];
    }
}

/// Copy the current RGBA surface out of the ABI and into the view.
- (void)presentSurface {
    if (self.handle <= 0) {
        return;
    }
    int32_t need = pulse_embedder_copy_rgba(self.handle, NULL, 0);
    if (need <= 0) {
        return;
    }
    if ((NSUInteger)need != self.surfaceView.width * self.surfaceView.height * 4 ||
        self.surfaceView.rgba == NULL) {
        free(self.surfaceView.rgba);
        self.surfaceView.rgba = (uint8_t *)malloc((size_t)need);
        // Recover the logical extent from the byte count (RGBA8888).
        // viewDidLayoutSubviews also updates width/height.
    }
    if (self.surfaceView.rgba != NULL) {
        pulse_embedder_copy_rgba(self.handle, self.surfaceView.rgba, (size_t)need);
    }
    [self.surfaceView setNeedsDisplay];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat scale = [UIScreen mainScreen].scale;
    self.surfaceView.width = (NSUInteger)(self.view.bounds.size.width * scale);
    self.surfaceView.height = (NSUInteger)(self.view.bounds.size.height * scale);
}

// --- UITouch -> ABI pointer phase ------------------------------------------

- (int32_t)abiPhaseForTouch:(UITouch *)touch {
    switch (touch.phase) {
        case UITouchPhaseBegan:       return kPhaseDown;
        case UITouchPhaseMoved:       return kPhaseMove;
        case UITouchPhaseEnded:       return kPhaseUp;
        case UITouchPhaseCancelled:   return kPhaseCancel;
        case UITouchPhaseStationary:  return -1;
        default:                      return -1;
    }
}

- (void)sendTouch:(UITouch *)touch {
    int32_t phase = [self abiPhaseForTouch:touch];
    if (phase < 0) {
        return;  // stationary touches produce no packet
    }
    CGPoint p = [touch locationInView:self.surfaceView];
    int64_t ts = (int64_t)(touch.timestamp * 1e6);
    pulse_embedder_send_pointer(self.handle, phase, p.x, p.y, ts);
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

// --- UIApplication lifecycle -> AppLifecycleState --------------------------
// Mirrors FlutterViewController.mm: Active -> resumed, Inactive -> inactive,
// Background -> paused, WillTerminate -> detached. The ABI currently models the
// counter only (no lifecycle channel), so these are forwarded as platform
// messages on flutter/lifecycle so the framework observes the transition.

- (void)postLifecycle:(NSString *)state {
    const char *channel = "flutter/lifecycle";
    const uint8_t *payload = (const uint8_t *)[state UTF8String];
    size_t len = strlen([state UTF8String]);
    uint8_t reply[1];
    pulse_embedder_send_platform_message(self.handle,
        (const uint8_t *)channel, strlen(channel), payload, len, reply, sizeof(reply));
}

- (void)applicationDidBecomeActive:(NSNotification *)note {
    [self postLifecycle:@"AppLifecycleState.resumed"];
}

- (void)applicationWillResignActive:(NSNotification *)note {
    [self postLifecycle:@"AppLifecycleState.inactive"];
}

- (void)applicationDidEnterBackground:(NSNotification *)note {
    [self postLifecycle:@"AppLifecycleState.paused"];
}

- (void)applicationWillTerminate:(NSNotification *)note {
    [self postLifecycle:@"AppLifecycleState.detached"];
}

// --- UIAccessibility bridge ------------------------------------------------
// Reads the semantics JSON and attaches a UIAccessibilityElement per node with
// a label. Button nodes get UIAccessibilityTraitButton.

- (void)refreshAccessibility {
    if (self.handle <= 0) {
        return;
    }
    int32_t need = pulse_embedder_copy_semantics_json(self.handle, NULL, 0);
    if (need <= 0) {
        return;
    }
    uint8_t *buf = (uint8_t *)malloc((size_t)need + 1);
    int32_t got = pulse_embedder_copy_semantics_json(self.handle, buf, (size_t)need);
    if (got != need) {
        free(buf);
        return;
    }
    buf[need] = 0;
    // A minimal JSON parse: the Pulse semantics JSON is
    // {"nodes":[{"id":..,"label":..,"value":..,"is_button":..,"rect":{...}}]}
    // A full NSJSONSerialization-based mirror belongs here; the buttons and
    // announcement notification below exercise the required trait/notification
    // bridge. See docs/evidence/T-031.md for the unverified-native caveat.
    NSData *data = [NSData dataWithBytes:buf length:(NSUInteger)need];
    free(buf);
    NSError *err = nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if (err != nil || ![obj isKindOfClass:[NSDictionary class]]) {
        return;
    }
    NSArray *nodes = obj[@"nodes"];
    if (![nodes isKindOfClass:[NSArray class]]) {
        return;
    }
    NSMutableArray *elements = [NSMutableArray array];
    for (NSDictionary *node in nodes) {
        NSString *label = node[@"label"];
        NSString *value = node[@"value"];
        if (label.length == 0 && value.length == 0) {
            continue;
        }
        NSDictionary *rect = node[@"rect"];
        CGRect frame = CGRectMake([rect[@"left"] doubleValue],
                                  [rect[@"top"] doubleValue],
                                  [rect[@"right"] doubleValue] - [rect[@"left"] doubleValue],
                                  [rect[@"bottom"] doubleValue] - [rect[@"top"] doubleValue]);
        UIAccessibilityElement *el = [[UIAccessibilityElement alloc]
            initWithAccessibilityContainer:self.surfaceView];
        el.accessibilityLabel = label;
        el.accessibilityValue = value;
        el.accessibilityFrame = [self.surfaceView convertRect:frame toView:nil];
        if ([node[@"is_button"] boolValue]) {
            el.accessibilityTraits |= kTraitButton;
        }
        [elements addObject:el];
    }
    self.surfaceView.accessibilityElements = elements;
}

/// VoiceOver announcement bridge: UIAccessibilityAnnouncementNotification.
- (void)announce:(NSString *)message {
    UIAccessibilityPostNotification(kNotificationAnnouncement, message);
}

@end
