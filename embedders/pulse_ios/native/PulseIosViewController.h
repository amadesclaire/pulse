//
// PulseIosViewController.h — native iOS (UIKit) runner for the Pulse embedder
// (T-031). See PulseIosViewController.m for the partial-bridge status.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// UITouchPhase -> FlutterPointerPhase (kCancel=0, kUp=1, kDown=2, kMove=3),
/// following FlutterViewController.mm PointerDataChangeFromUITouchPhase
/// (UITouchPhaseStationary -> kMove). Returns -1 for phases with no packet.
int32_t PulseIosAbiPhaseForTouchPhase(UITouchPhase phase);

/// A UIView that presents the engine's software RGBA surface.
@interface PulseSurfaceView : UIView
@property (nonatomic, readonly) NSUInteger pixelWidth;
@property (nonatomic, readonly) NSUInteger pixelHeight;
@property (nonatomic, readonly, nullable) uint8_t *rgba;
/// Reallocate the backing buffer (zeroed). Returns NO for an empty extent.
- (BOOL)resizeToWidth:(NSUInteger)width height:(NSUInteger)height;
@end

/// Hosts one `pulse_embedder_abi` engine handle in a UIKit view hierarchy.
@interface PulseIosViewController : UIViewController
/// The ABI engine handle (> 0 once the view has been laid out).
@property (nonatomic, readonly) int32_t engineHandle;
/// The engine's logical extent in points (also the raster size).
@property (nonatomic, readonly) CGSize engineSize;
/// The UIAccessibilityElements mirrored from the last painted frame.
@property (nonatomic, readonly, nullable) NSArray *currentAccessibilityElements;
/// Send a down/up pair at `point` (engine points) and schedule a pump. Returns
/// 0 on success or a negative ABI error.
- (int32_t)injectTapAtPoint:(CGPoint)point;
/// Post UIAccessibilityAnnouncementNotification.
- (void)announce:(NSString *)message;
@end

NS_ASSUME_NONNULL_END
