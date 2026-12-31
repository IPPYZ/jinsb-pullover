#import "POHeaders.h"

@interface POPassthroughView : UIView
@end

@interface POPassthroughWindow : UIWindow

+ (instancetype)sharedInstance;
+ (void)setSharedInstance:(POPassthroughWindow *)window;
+ (UIWindowScene *)activeWindowScene;
+ (CGRect)screenBoundsForView:(UIView *)view;
+ (NSString *)activeBundleID;
+ (NSString *)activeSceneID;
+ (void)setActiveBundleID:(NSString *)bundleID sceneID:(NSString *)sceneID;

@end
