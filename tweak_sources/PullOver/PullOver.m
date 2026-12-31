#import "POHeaders.h"
#import "POPassthroughWindow.h"
#import "PODrawerView.h"
#import "POSceneHelper.h"

static void po_setupWindowIfNeeded(void) {
    if ([POPassthroughWindow sharedInstance]) return;
    POPassthroughWindow *window = [[POPassthroughWindow alloc] init];
    window.frame = [POPassthroughWindow screenBoundsForView:window];
    [POPassthroughWindow setSharedInstance:window];
    window.hidden = NO;
    [PODrawerView attachToWindow:window];
    PO_LOG(@"PullOver handle & drawer attached");
}

#pragma mark - Hooks

static IMP orig_SB_applicationDidFinishLaunching = NULL;
static void hook_SB_applicationDidFinishLaunching(id self, SEL _cmd, id application) {
    if (orig_SB_applicationDidFinishLaunching) {
        ((void (*)(id, SEL, id))orig_SB_applicationDidFinishLaunching)(self, _cmd, application);
    }
    po_setupWindowIfNeeded();
}

static IMP orig_SBApp_didExitWithContext = NULL;
static void hook_SBApp_didExitWithContext(id self, SEL _cmd, id ctx) {
    if ([self respondsToSelector:@selector(bundleIdentifier)]) {
        NSString *bid = [(SBApplication *)self bundleIdentifier];
        if (bid.length) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [[PODrawerView sharedInstance] handleAppDidExit:bid];
            });
        }
    }
    if (orig_SBApp_didExitWithContext) {
        ((void (*)(id, SEL, id))orig_SBApp_didExitWithContext)(self, _cmd, ctx);
    }
}

static BOOL po_isHostedSceneObject(id settingsOrComponent) {
    NSString *bid = [POPassthroughWindow activeBundleID];
    NSString *sid = [POPassthroughWindow activeSceneID];
    if (!bid.length && !sid.length) return NO;

    id hostScene = [settingsOrComponent respondsToSelector:@selector(hostScene)]
        ? [settingsOrComponent performSelector:@selector(hostScene)]
        : nil;
    NSString *targetID = nil;
    if (hostScene) {
        if ([hostScene respondsToSelector:@selector(persistentIdentifier)]) {
            targetID = [hostScene performSelector:@selector(persistentIdentifier)];
        }
        if (!targetID && [hostScene respondsToSelector:@selector(identityToken)]) {
            id tok = [hostScene performSelector:@selector(identityToken)];
            if ([tok respondsToSelector:@selector(identifier)]) {
                targetID = [tok performSelector:@selector(identifier)];
            }
        }
    }
    if (!targetID.length) return NO;
    if (bid.length && [targetID containsString:bid]) return YES;
    if (sid.length && [targetID containsString:sid]) return YES;
    return NO;
}

static IMP orig_HostingState_setForeground = NULL;
static void hook_HostingState_setForeground(id self, SEL _cmd, BOOL fg) {
    if (!fg && po_isHostedSceneObject(self)) {
        if (orig_HostingState_setForeground) {
            ((void (*)(id, SEL, BOOL))orig_HostingState_setForeground)(self, _cmd, YES);
        }
        return;
    }
    if (orig_HostingState_setForeground) {
        ((void (*)(id, SEL, BOOL))orig_HostingState_setForeground)(self, _cmd, fg);
    }
}

static IMP orig_MutableSettings_setDeactivationReasons = NULL;
static void hook_MutableSettings_setDeactivationReasons(id self, SEL _cmd, NSUInteger reasons) {
    NSString *bid = [POPassthroughWindow activeBundleID];
    if (bid.length && reasons != 0) {
        if (orig_MutableSettings_setDeactivationReasons) {
            ((void (*)(id, SEL, NSUInteger))orig_MutableSettings_setDeactivationReasons)(self, _cmd, 0);
        }
        return;
    }
    if (orig_MutableSettings_setDeactivationReasons) {
        ((void (*)(id, SEL, NSUInteger))orig_MutableSettings_setDeactivationReasons)(self, _cmd, reasons);
    }
}

static IMP orig_FBSceneLayerManager_setLayers = NULL;
static void hook_FBSceneLayerManager_setLayers(id self, SEL _cmd, id layers) {
    if (orig_FBSceneLayerManager_setLayers) {
        ((void (*)(id, SEL, id))orig_FBSceneLayerManager_setLayers)(self, _cmd, layers);
    }
    if ([POPassthroughWindow activeBundleID].length) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[PODrawerView sharedInstance] rebuildSceneLayers];
        });
    }
}

#pragma mark - Constructor

__attribute__((constructor))
static void po_ctor(int argc, char **argv, char **envp) {
    (void)argc; (void)argv; (void)envp;
    @autoreleasepool {
        PO_LOG(@"Loaded PullOver for iOS 27 (iOS %@)", [[UIDevice currentDevice] systemVersion]);

        Class sbCls = NSClassFromString(@"SpringBoard");
        if (sbCls) {
            MSHookMessageEx(sbCls, @selector(applicationDidFinishLaunching:),
                            (IMP)hook_SB_applicationDidFinishLaunching, &orig_SB_applicationDidFinishLaunching);
        }

        Class sbAppCls = NSClassFromString(@"SBApplication");
        if (sbAppCls) {
            MSHookMessageEx(sbAppCls, @selector(_didExitWithContext:),
                            (IMP)hook_SBApp_didExitWithContext, &orig_SBApp_didExitWithContext);
        }

        Class hostingCls = NSClassFromString(@"_UISceneHostingActivationStateHostComponent");
        if (hostingCls) {
            MSHookMessageEx(hostingCls, @selector(setForeground:),
                            (IMP)hook_HostingState_setForeground, &orig_HostingState_setForeground);
        }

        Class mutSettingsCls = NSClassFromString(@"UIMutableApplicationSceneSettings");
        if (mutSettingsCls) {
            MSHookMessageEx(mutSettingsCls, @selector(setDeactivationReasons:),
                            (IMP)hook_MutableSettings_setDeactivationReasons, &orig_MutableSettings_setDeactivationReasons);
        }

        Class layerMgrCls = NSClassFromString(@"FBSceneLayerManager");
        if (layerMgrCls) {
            MSHookMessageEx(layerMgrCls, @selector(_setLayers:),
                            (IMP)hook_FBSceneLayerManager_setLayers, &orig_FBSceneLayerManager_setLayers);
        }

        if ([[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.springboard"]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                @try { po_setupWindowIfNeeded(); } @catch (__unused NSException *e) {}
            });
        }
    }
}
