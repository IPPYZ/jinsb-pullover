#import "POHeaders.h"

@interface PODrawerView : UIView <UITableViewDataSource, UITableViewDelegate>

+ (instancetype)sharedInstance;
+ (void)attachToWindow:(UIWindow *)window;
- (void)openAppInDrawer:(NSString *)bundleID;
- (void)closeHostedApp;
- (void)rebuildSceneLayers;
- (void)handleAppDidExit:(NSString *)bundleID;

@end
