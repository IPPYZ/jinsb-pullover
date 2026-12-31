#import "POSceneHelper.h"
#import "POPassthroughWindow.h"

static NSMutableDictionary *_poAssertions = nil;

@implementation POSceneHelper

+ (void)initialize {
    if (self == [POSceneHelper class]) {
        _poAssertions = [NSMutableDictionary new];
    }
}

+ (void)launchAppSuspended:(NSString *)bundleID {
    if (!bundleID.length) return;
    @try {
        UIApplication *app = [UIApplication sharedApplication];
        if ([app respondsToSelector:@selector(launchApplicationWithIdentifier:suspended:)]) {
            [(SpringBoard *)app launchApplicationWithIdentifier:bundleID suspended:YES];
        }
        Class svcCls = NSClassFromString(@"FBSOpenApplicationService");
        Class optsCls = NSClassFromString(@"FBSOpenApplicationOptions");
        if (svcCls && [svcCls respondsToSelector:@selector(serviceWithDefaultShellEndpoint)]) {
            id svc = [svcCls performSelector:@selector(serviceWithDefaultShellEndpoint)];
            id opts = (optsCls && [optsCls respondsToSelector:@selector(optionsWithDictionary:)])
                ? [optsCls performSelector:@selector(optionsWithDictionary:) withObject:@{ @"__ActivateSuspended": @YES }]
                : nil;
            if (svc && [svc respondsToSelector:@selector(openApplication:withOptions:completion:)]) {
                [svc openApplication:bundleID withOptions:opts completion:nil];
            }
        }
    } @catch (NSException *e) {
        PO_LOG(@"launchAppSuspended exception: %@", e);
    }
}

+ (NSArray *)_sceneManagers {
    NSMutableArray *mgrs = [NSMutableArray array];
    Class mainWS = NSClassFromString(@"SBMainWorkspace");
    if (mainWS && [mainWS respondsToSelector:@selector(sharedInstance)]) {
        id ws = [mainWS sharedInstance];
        if (ws && [ws respondsToSelector:@selector(sceneManager)]) {
            id mgr = [ws performSelector:@selector(sceneManager)];
            if (mgr) [mgrs addObject:mgr];
        }
    }
    Class fbMgr = NSClassFromString(@"FBSceneManager");
    if (fbMgr && [fbMgr respondsToSelector:@selector(sharedInstance)]) {
        id mgr = [fbMgr sharedInstance];
        if (mgr && ![mgrs containsObject:mgr]) [mgrs addObject:mgr];
    }
    return mgrs;
}

+ (FBScene *)_findScene:(NSString *)identifier inDict:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]] || !dict.count) return nil;
    id exact = dict[identifier];
    if (exact) {
        if ([exact respondsToSelector:@selector(layerManager)] || [exact respondsToSelector:@selector(identifier)]) return exact;
        if ([exact respondsToSelector:@selector(scene)]) {
            id sc = [exact scene];
            if (sc) return sc;
        }
    }
    for (id key in [dict allKeys]) {
        if (![key isKindOfClass:[NSString class]]) continue;
        if ([key containsString:identifier]) {
            id val = dict[key];
            if ([val respondsToSelector:@selector(layerManager)] || [val respondsToSelector:@selector(identifier)]) return val;
            if ([val respondsToSelector:@selector(scene)]) {
                id sc = [val scene];
                if (sc) return sc;
            }
        }
    }
    return nil;
}

+ (FBScene *)getFBScene:(NSString *)identifier {
    if (!identifier.length) return nil;

    for (id manager in [self _sceneManagers]) {
        // Strategy 1: Known scene dictionaries
        for (NSString *ivarName in @[@"_scenesByID", @"_scenes"]) {
            id dict = po_getIvar(manager, [ivarName UTF8String]);
            FBScene *sc = [self _findScene:identifier inDict:dict];
            if (sc) return sc;
        }

        // Strategy 2: _workspace sub-object
        id workspace = po_getIvar(manager, "_workspace");
        if (workspace) {
            for (NSString *ivarName in @[@"_allScenesByID", @"_scenesByIdentifier", @"_scenesByID"]) {
                id dict = po_getIvar(workspace, [ivarName UTF8String]);
                FBScene *sc = [self _findScene:identifier inDict:dict];
                if (sc) return sc;
            }
        }

        // Strategy 3: iOS 26/27 scene handle maps
        for (NSString *ivarName in @[@"_persistentMapSceneIdentityToSceneHandle",
                                      @"_transientMapSceneIdentityToSceneHandle"]) {
            id map = po_getIvar(manager, [ivarName UTF8String]);
            if ([map respondsToSelector:@selector(allValues)]) {
                for (id handle in [map allValues]) {
                    NSString *sid = [handle respondsToSelector:@selector(sceneIdentifier)]
                        ? [handle performSelector:@selector(sceneIdentifier)] : nil;
                    if (sid && [sid containsString:identifier] && [handle respondsToSelector:@selector(scene)]) {
                        id sc = [handle scene];
                        if (sc) return sc;
                    }
                }
            }
        }

        // Strategy 4: allScenes
        if ([manager respondsToSelector:@selector(allScenes)]) {
            for (id sc in [manager performSelector:@selector(allScenes)]) {
                if ([sc respondsToSelector:@selector(identifier)]) {
                    NSString *sid = [sc identifier];
                    if (sid && [sid containsString:identifier]) return sc;
                }
            }
        }

        // Strategy 5: Deep ivar scan (exact MilkyWay iOS 26/27 fallback)
        unsigned int count = 0;
        Ivar *ivars = class_copyIvarList(object_getClass(manager), &count);
        for (unsigned int i = 0; i < count; i++) {
            const char *type = ivar_getTypeEncoding(ivars[i]);
            if (type && type[0] == '@') {
                id value = po_getIvar(manager, ivar_getName(ivars[i]));
                if ([value isKindOfClass:[NSDictionary class]]) {
                    FBScene *sc = [self _findScene:identifier inDict:(NSDictionary *)value];
                    if (sc) { free(ivars); return sc; }
                }
            }
        }
        if (ivars) free(ivars);
    }

    // Strategy 6: SBSceneManager class method
    Class sbSceneMgr = NSClassFromString(@"SBSceneManager");
    if (sbSceneMgr && [sbSceneMgr respondsToSelector:@selector(existingSceneHandleForSceneIdentity:)]) {
        Class identityProvider = NSClassFromString(@"SBSceneIdentityProvider");
        if (identityProvider && [identityProvider respondsToSelector:@selector(identityForIdentifier:)]) {
            id identity = [identityProvider performSelector:@selector(identityForIdentifier:) withObject:identifier];
            if (identity) {
                id handle = [sbSceneMgr performSelector:@selector(existingSceneHandleForSceneIdentity:) withObject:identity];
                if (handle && [handle respondsToSelector:@selector(scene)]) {
                    id sc = [handle scene];
                    if (sc) return sc;
                }
            }
        }
    }

    return nil;
}

+ (UIView *)createLayerHostView:(NSString *)identifier {
    FBScene *scene = [self getFBScene:identifier];
    if (!scene) return nil;

    Class containerCls = NSClassFromString(@"_UISceneLayerHostContainerView");
    if (containerCls) {
        UIView *container = nil;
        if ([containerCls instancesRespondToSelector:@selector(initWithScene:debugDescription:)]) {
            container = [[containerCls alloc] initWithScene:scene debugDescription:@"PullOver"];
        } else if ([containerCls instancesRespondToSelector:@selector(initWithScene:)]) {
            container = [[containerCls alloc] initWithScene:scene];
        }
        if (container) {
            id containerScene = [container respondsToSelector:@selector(scene)] ? [(id)container scene] : scene;
            if (containerScene && [containerScene respondsToSelector:@selector(layerManager)]) {
                id layerManager = [containerScene layerManager];
                NSArray *layers = [layerManager respondsToSelector:@selector(layers)] ? [layerManager layers] : nil;
                for (id layer in layers) {
                    if ([container respondsToSelector:@selector(_createHostViewForLayer:)]) {
                        UIView *hostView = [(id)container _createHostViewForLayer:layer];
                        if (hostView) {
                            hostView.frame = container.frame;
                            [container addSubview:hostView];
                        }
                    }
                }
            }
            container.frame = [POPassthroughWindow screenBoundsForView:[POPassthroughWindow sharedInstance]];
            return container;
        }
    }

    return nil;
}

+ (void)setSceneForeground:(FBScene *)scene foreground:(BOOL)fg {
    if (!scene) return;
    @try {
        if ([scene respondsToSelector:@selector(settings)]) {
            id settings = [scene settings];
            if ([settings respondsToSelector:@selector(mutableCopy)]) {
                id mutableSettings = [settings mutableCopy];
                if ([mutableSettings respondsToSelector:@selector(setForeground:)]) {
                    [mutableSettings setForeground:fg];
                    if (fg && [mutableSettings respondsToSelector:@selector(setDeactivationReasons:)]) {
                        [mutableSettings setDeactivationReasons:0];
                    }
                    if ([scene respondsToSelector:@selector(updateSettings:withTransitionContext:)]) {
                        [(id)scene updateSettings:mutableSettings withTransitionContext:nil];
                        return;
                    } else if ([scene respondsToSelector:@selector(updateSettings:withTransitionContext:completion:)]) {
                        [(id)scene updateSettings:mutableSettings withTransitionContext:nil completion:nil];
                        return;
                    }
                }
            }
        }
        if ([scene respondsToSelector:@selector(updateSettingsWithBlock:)]) {
            [scene updateSettingsWithBlock:^(id settings) {
                if ([settings respondsToSelector:@selector(setForeground:)]) [settings setForeground:fg];
                if (fg && [settings respondsToSelector:@selector(setDeactivationReasons:)]) [settings setDeactivationReasons:0];
            }];
        }
    } @catch (NSException *e) {
        PO_LOG(@"setSceneForeground exception: %@", e);
    }
}

+ (void)acquireKeepAliveForBundleID:(NSString *)bundleID {
    if (!bundleID.length) return;
    @try {
        Class sbAppCtrl = NSClassFromString(@"SBApplicationController");
        SBApplication *app = [[sbAppCtrl sharedInstance] applicationWithBundleIdentifier:bundleID];
        if (!app) return;

        pid_t pid = 0;
        id ps = [app respondsToSelector:@selector(processState)] ? [app processState] : nil;
        if (ps && [ps respondsToSelector:@selector(pid)]) {
            NSMethodSignature *sig = [ps methodSignatureForSelector:@selector(pid)];
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
            [inv setSelector:@selector(pid)];
            [inv setTarget:ps];
            [inv invoke];
            [inv getReturnValue:&pid];
        }
        if (pid <= 0) return;

        Class rbsTargetClass = NSClassFromString(@"RBSTarget");
        Class rbsLegacyAttrClass = NSClassFromString(@"RBSLegacyAttribute");
        Class rbsAssertionClass = NSClassFromString(@"RBSAssertion");
        if (!rbsTargetClass || !rbsLegacyAttrClass || !rbsAssertionClass) return;

        [self releaseKeepAliveForBundleID:bundleID];
        RBSTarget *target = [rbsTargetClass targetWithPid:pid];
        NSUInteger flags = BKSProcessAssertionPreventTaskSuspend |
                           BKSProcessAssertionPreventTaskThrottleDown |
                           BKSProcessAssertionWantsForegroundResourcePriority |
                           BKSProcessAssertionPreventThrottleDownUI;
        RBSLegacyAttribute *attr = [rbsLegacyAttrClass attributeWithReason:BKSProcessAssertionReasonBackgroundUI flags:flags];
        RBSAssertion *assertion = [[rbsAssertionClass alloc] initWithExplanation:@"PullOver keeping app alive"
                                                                         target:target
                                                                     attributes:@[attr]];
        NSError *err = nil;
        if ([assertion acquireWithError:&err]) {
            _poAssertions[bundleID] = assertion;
            mach_port_t task = MACH_PORT_NULL;
            if (task_for_pid(mach_task_self(), pid, &task) == KERN_SUCCESS && task != MACH_PORT_NULL) {
                task_resume(task);
                mach_port_deallocate(mach_task_self(), task);
            } else {
                kill(pid, SIGCONT);
            }
        }
    } @catch (NSException *e) {
        PO_LOG(@"Keep-alive exception: %@", e);
    }
}

+ (void)releaseKeepAliveForBundleID:(NSString *)bundleID {
    if (!bundleID.length) return;
    id assertion = _poAssertions[bundleID];
    if (assertion && [assertion respondsToSelector:@selector(invalidate)]) {
        @try { [assertion invalidate]; } @catch (NSException *e) {}
    }
    [_poAssertions removeObjectForKey:bundleID];
}

+ (NSArray<NSDictionary *> *)installedAppsWithPinned:(NSSet<NSString *> *)pinned {
    NSMutableArray *list = [NSMutableArray array];
    @try {
        Class sbAppCtrl = NSClassFromString(@"SBApplicationController");
        id ctrl = [sbAppCtrl sharedInstance];
        NSArray *apps = [ctrl respondsToSelector:@selector(allApplications)] ? [ctrl allApplications] : @[];

        Class iconCtrlCls = NSClassFromString(@"SBIconController");
        id iconCtrl = (iconCtrlCls && [iconCtrlCls respondsToSelector:@selector(sharedInstance)]) ? [iconCtrlCls sharedInstance] : nil;
        id iconModel = (iconCtrl && [iconCtrl respondsToSelector:@selector(model)]) ? [iconCtrl model] : nil;

        for (SBApplication *app in apps) {
            NSString *bid = [app respondsToSelector:@selector(bundleIdentifier)] ? [app bundleIdentifier] : nil;
            NSString *name = [app respondsToSelector:@selector(displayName)] ? [app displayName] : nil;
            if (!bid.length) continue;
            name = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (!name.length) continue;
            if ([bid isEqualToString:@"com.apple.springboard"]) continue;
            if ([app respondsToSelector:@selector(isInternalApplication)] && [app isInternalApplication]) continue;
            if (iconModel && [iconModel respondsToSelector:@selector(leafIconForIdentifier:)]) {
                if (![iconModel leafIconForIdentifier:bid]) continue;
            }
            BOOL isPinned = [pinned containsObject:bid];
            [list addObject:@{ @"bundleID": bid, @"name": name, @"pinned": @(isPinned) }];
        }
        [list sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            BOOL pa = [a[@"pinned"] boolValue];
            BOOL pb = [b[@"pinned"] boolValue];
            if (pa != pb) return pa ? NSOrderedAscending : NSOrderedDescending;
            return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
        }];
    } @catch (NSException *e) {
        PO_LOG(@"installedApps error: %@", e);
    }
    return list;
}

+ (UIImage *)iconForBundleID:(NSString *)bundleID {
    if (!bundleID.length) return nil;
    @try {
        SEL sel = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
        if ([UIImage respondsToSelector:sel]) {
            CGFloat scale = [UIScreen mainScreen].scale;
            int format = 2;
            NSMethodSignature *sig = [UIImage methodSignatureForSelector:sel];
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
            [inv setSelector:sel];
            [inv setTarget:[UIImage class]];
            [inv setArgument:&bundleID atIndex:2];
            [inv setArgument:&format atIndex:3];
            [inv setArgument:&scale atIndex:4];
            [inv invoke];
            __unsafe_unretained UIImage *img = nil;
            [inv getReturnValue:&img];
            return img;
        }
    } @catch (NSException *e) {}
    return nil;
}

@end
