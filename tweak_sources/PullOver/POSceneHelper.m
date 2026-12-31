#import "POSceneHelper.h"

static NSMutableDictionary *_poAssertions = nil;

@implementation POSceneHelper

+ (void)initialize {
    if (self == [POSceneHelper class]) {
        _poAssertions = [NSMutableDictionary new];
    }
}

+ (id)_sceneManager {
    Class mainWS = NSClassFromString(@"SBMainWorkspace");
    if (mainWS && [mainWS respondsToSelector:@selector(sharedInstance)]) {
        id ws = [mainWS sharedInstance];
        if (ws && [ws respondsToSelector:@selector(sceneManager)]) {
            id mgr = [ws performSelector:@selector(sceneManager)];
            if (mgr) return mgr;
        }
    }
    Class fbMgr = NSClassFromString(@"FBSceneManager");
    if (fbMgr && [fbMgr respondsToSelector:@selector(sharedInstance)]) {
        return [fbMgr sharedInstance];
    }
    return nil;
}

+ (FBScene *)_findScene:(NSString *)identifier inDict:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    for (id key in dict) {
        if (![key isKindOfClass:[NSString class]]) continue;
        if ([key containsString:identifier]) {
            id val = dict[key];
            if ([val respondsToSelector:@selector(layerManager)] || [val respondsToSelector:@selector(identifier)]) {
                return val;
            }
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
    id manager = [self _sceneManager];
    if (!manager) return nil;

    for (NSString *ivarName in @[@"_scenesByID", @"_scenes"]) {
        id dict = po_getIvar(manager, [ivarName UTF8String]);
        FBScene *sc = [self _findScene:identifier inDict:dict];
        if (sc) return sc;
    }

    for (NSString *ivarName in @[@"_persistentMapSceneIdentityToSceneHandle",
                                  @"_transientMapSceneIdentityToSceneHandle"]) {
        id map = po_getIvar(manager, [ivarName UTF8String]);
        if ([map respondsToSelector:@selector(allValues)]) {
            for (id handle in [map allValues]) {
                NSString *sid = [handle respondsToSelector:@selector(sceneIdentifier)] ? [handle performSelector:@selector(sceneIdentifier)] : nil;
                if (sid && [sid containsString:identifier] && [handle respondsToSelector:@selector(scene)]) {
                    id sc = [handle scene];
                    if (sc) return sc;
                }
            }
        }
    }

    if ([manager respondsToSelector:@selector(allScenes)]) {
        for (id sc in [manager performSelector:@selector(allScenes)]) {
            if ([sc respondsToSelector:@selector(identifier)]) {
                NSString *sid = [sc identifier];
                if (sid && [sid containsString:identifier]) return sc;
            }
        }
    }
    return nil;
}

+ (UIView *)createLayerHostView:(NSString *)identifier {
    FBScene *scene = [self getFBScene:identifier];
    if (!scene) return nil;

    if ([scene respondsToSelector:@selector(uiPresentationManager)]) {
        id pm = [scene performSelector:@selector(uiPresentationManager)];
        if (pm && [pm respondsToSelector:@selector(createPresenterWithIdentifier:priority:)]) {
            NSString *presID = [NSString stringWithFormat:@"com.ippyz.pullover.%@", identifier];
            id presenter = [pm createPresenterWithIdentifier:presID priority:100];
            if (presenter) {
                if ([presenter respondsToSelector:@selector(modifyPresentationContext:)]) {
                    [presenter modifyPresentationContext:^(id ctx) {
                        if ([ctx respondsToSelector:@selector(setAppearanceStyle:)]) {
                            [ctx setAppearanceStyle:2];
                        }
                    }];
                }
                if ([presenter respondsToSelector:@selector(activate)]) {
                    [presenter activate];
                }
                if ([presenter respondsToSelector:@selector(presentationView)]) {
                    UIView *pv = [presenter presentationView];
                    if (pv) return pv;
                }
            }
        }
    }

    Class containerCls = NSClassFromString(@"_UISceneLayerHostContainerView");
    if (containerCls && [containerCls instancesRespondToSelector:@selector(initWithScene:)]) {
        UIView *container = [[containerCls alloc] initWithScene:scene];
        if (container) return container;
    }

    return nil;
}

+ (void)setSceneForeground:(FBScene *)scene foreground:(BOOL)fg {
    if (!scene || ![scene respondsToSelector:@selector(updateSettingsWithBlock:)]) return;
    @try {
        [scene updateSettingsWithBlock:^(id settings) {
            if ([settings respondsToSelector:@selector(setForeground:)]) {
                [settings setForeground:fg];
            }
            if (fg && [settings respondsToSelector:@selector(setDeactivationReasons:)]) {
                [settings setDeactivationReasons:0];
            }
        }];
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
        for (SBApplication *app in apps) {
            NSString *bid = [app respondsToSelector:@selector(bundleIdentifier)] ? [app bundleIdentifier] : nil;
            NSString *name = [app respondsToSelector:@selector(displayName)] ? [app displayName] : nil;
            if (!bid.length || !name.length) continue;
            if ([bid isEqualToString:@"com.apple.springboard"]) continue;
            if ([app respondsToSelector:@selector(isInternalApplication)] && [app isInternalApplication]) continue;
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
