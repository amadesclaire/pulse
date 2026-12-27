//
// PulseIosSmokeApp.m — minimal UIApplication shell for PulseIosViewController
// (T-031 simulator smoke test). Not part of the embedder API.
//
// With the launch argument `-PulseSmokeTest`, after the first painted frame it
// reads the mirrored accessibility elements, injects a tap at the centre of the
// first button element through the ABI, waits for the repaint, and logs
//   PULSE_SMOKE before=<value> after=<value> traits=<traits> size=<w>x<h> result=PASS|FAIL
// to stdout (visible through `xcrun simctl launch --console-pty`).
//

#import <UIKit/UIKit.h>
#import "PulseIosViewController.h"

@interface PulseSmokeAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) PulseIosViewController *pulse;
@end

static UIAccessibilityElement *FirstButton(NSArray *elements) {
    for (UIAccessibilityElement *el in elements) {
        if ((el.accessibilityTraits & UIAccessibilityTraitButton) != 0) {
            return el;
        }
    }
    return nil;
}

@implementation PulseSmokeAppDelegate

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.pulse = [[PulseIosViewController alloc] init];
    self.window.rootViewController = self.pulse;
    [self.window makeKeyAndVisible];
    if ([[NSProcessInfo processInfo].arguments containsObject:@"-PulseSmokeTest"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [self runSmokeStep1]; });
    }
    return YES;
}

- (void)runSmokeStep1 {
    UIAccessibilityElement *button = FirstButton(self.pulse.currentAccessibilityElements);
    if (button == nil) {
        printf("PULSE_SMOKE handle=%d result=FAIL reason=no-button-element\n", self.pulse.engineHandle);
        fflush(stdout);
        return;
    }
    NSString *before = [button.accessibilityValue copy];
    CGRect f = button.accessibilityFrameInContainerSpace;
    CGSize view = self.pulse.view.bounds.size;
    CGSize eng = self.pulse.engineSize;
    CGPoint centre = CGPointMake(CGRectGetMidX(f) * eng.width / view.width,
                                 CGRectGetMidY(f) * eng.height / view.height);
    int32_t rc = [self.pulse injectTapAtPoint:centre];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIAccessibilityElement *after = FirstButton(self.pulse.currentAccessibilityElements);
        NSString *afterValue = after.accessibilityValue ?: @"<none>";
        BOOL pass = rc == 0 && [before isEqualToString:@"0"] && [afterValue isEqualToString:@"1"];
        printf("PULSE_SMOKE before=%s after=%s traits=%llu tap=(%.1f,%.1f) size=%.0fx%.0f result=%s\n",
               before.UTF8String, afterValue.UTF8String,
               (unsigned long long)after.accessibilityTraits, centre.x, centre.y,
               eng.width, eng.height, pass ? "PASS" : "FAIL");
        fflush(stdout);
    });
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([PulseSmokeAppDelegate class]));
    }
}
