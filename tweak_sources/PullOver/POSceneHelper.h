#import "POHeaders.h"

@interface POSceneHelper : NSObject

+ (FBScene *)getFBScene:(NSString *)identifier;
+ (UIView *)createLayerHostView:(NSString *)identifier;
+ (void)setSceneForeground:(FBScene *)scene foreground:(BOOL)fg;
+ (void)acquireKeepAliveForBundleID:(NSString *)bundleID;
+ (void)releaseKeepAliveForBundleID:(NSString *)bundleID;
+ (NSArray<NSDictionary *> *)installedAppsWithPinned:(NSSet<NSString *> *)pinned;
+ (UIImage *)iconForBundleID:(NSString *)bundleID;

@end
