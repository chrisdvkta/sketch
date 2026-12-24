#import "LibraryViewController.h"

/// Lets the canvas defer system edge gestures, so strokes near the edge aren't taken by the Dock.
@interface RootNavigationController : UINavigationController
@end
@implementation RootNavigationController
- (UIViewController *)childViewControllerForScreenEdgesDeferringSystemGestures { return self.topViewController; }
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    RootNavigationController *root = [[RootNavigationController alloc] initWithRootViewController:[LibraryViewController new]];
    root.navigationBar.prefersLargeTitles = YES;
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class)); }
}
