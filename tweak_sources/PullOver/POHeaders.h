#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <mach/mach.h>
#import <signal.h>
#import "substrate.h"

#define PO_LOG(fmt, ...) NSLog(@"[PullOver] " fmt, ##__VA_ARGS__)

static inline id po_getIvar(id obj, const char *name) {
    if (!obj || !name) return nil;
    Ivar ivar = class_getInstanceVariable(object_getClass(obj), name);
    if (!ivar) return nil;
    return object_getIvar(obj, ivar);
}

@interface SBApplication : NSObject
- (NSString *)bundleIdentifier;
- (NSString *)displayName;
- (id)processState;
- (BOOL)isInternalApplication;
- (BOOL)isSystemApplication;
@end

@interface SBApplicationController : NSObject
+ (instancetype)sharedInstance;
- (SBApplication *)applicationWithBundleIdentifier:(NSString *)bundleID;
- (NSArray<SBApplication *> *)allApplications;
@end

@interface SpringBoard : UIApplication
- (void)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;
- (NSInteger)activeInterfaceOrientation;
- (id)windowSceneManager;
@end

@interface FBScene : NSObject
- (NSString *)identifier;
- (id)layerManager;
- (id)settings;
- (void)updateSettingsWithBlock:(void (^)(id settings))block;
- (id)uiPresentationManager;
@end

@interface POPrivateSelectors : NSObject
- (id)createPresenterWithIdentifier:(NSString *)identifier priority:(NSInteger)priority;
- (void)modifyPresentationContext:(void (^)(id ctx))block;
- (void)activate;
- (UIView *)presentationView;
- (void)setAppearanceStyle:(NSInteger)style;
- (id)initWithScene:(id)scene;
- (id)initWithScene:(id)scene debugDescription:(NSString *)desc;
- (UIView *)_createHostViewForLayer:(id)layer;
- (NSArray *)layers;
- (void)setForeground:(BOOL)fg;
- (void)setDeactivationReasons:(NSUInteger)reasons;
- (void)updateSettings:(id)settings withTransitionContext:(id)ctx;
- (void)updateSettings:(id)settings withTransitionContext:(id)ctx completion:(id)comp;
- (id)scene;
- (id)model;
- (id)leafIconForIdentifier:(NSString *)bid;
- (id)existingSceneHandleForSceneIdentity:(id)identity;
- (id)identityForIdentifier:(NSString *)identifier;
- (id)serviceWithDefaultShellEndpoint;
- (void)openApplication:(NSString *)bundleID withOptions:(id)options completion:(id)completion;
- (id)optionsWithDictionary:(NSDictionary *)dict;
@end

@interface RBSTarget : NSObject
+ (instancetype)targetWithPid:(pid_t)pid;
@end

@interface RBSLegacyAttribute : NSObject
+ (instancetype)attributeWithReason:(NSUInteger)reason flags:(NSUInteger)flags;
@end

@interface RBSAssertion : NSObject
- (instancetype)initWithExplanation:(NSString *)explanation target:(id)target attributes:(NSArray *)attributes;
- (BOOL)acquireWithError:(NSError **)error;
- (void)invalidate;
@end

#ifndef BKSProcessAssertionReasonBackgroundUI
#define BKSProcessAssertionReasonBackgroundUI 10000
#endif
#ifndef BKSProcessAssertionPreventTaskSuspend
#define BKSProcessAssertionPreventTaskSuspend (1 << 0)
#define BKSProcessAssertionPreventTaskThrottleDown (1 << 1)
#define BKSProcessAssertionWantsForegroundResourcePriority (1 << 2)
#define BKSProcessAssertionPreventThrottleDownUI (1 << 3)
#endif
