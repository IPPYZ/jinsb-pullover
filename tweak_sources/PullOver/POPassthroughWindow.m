#import "POPassthroughWindow.h"

static POPassthroughWindow *_poWindow = nil;
static NSString *_poActiveBundleID = nil;
static NSString *_poActiveSceneID = nil;

@implementation POPassthroughView

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    return (v == self) ? nil : v;
}

@end

@implementation POPassthroughWindow

+ (instancetype)sharedInstance {
    return _poWindow;
}

+ (void)setSharedInstance:(POPassthroughWindow *)window {
    _poWindow = window;
}

+ (NSString *)activeBundleID {
    return _poActiveBundleID;
}

+ (NSString *)activeSceneID {
    return _poActiveSceneID;
}

+ (void)setActiveBundleID:(NSString *)bundleID sceneID:(NSString *)sceneID {
    _poActiveBundleID = [bundleID copy];
    _poActiveSceneID = [sceneID copy];
}

+ (UIWindowScene *)activeWindowScene {
    UIApplication *app = [UIApplication sharedApplication];
    if ([app respondsToSelector:@selector(windowSceneManager)]) {
        id manager = [(id)app windowSceneManager];
        for (NSString *name in @[@"activeDisplayWindowScene", @"embeddedDisplayWindowScene"]) {
            SEL sel = NSSelectorFromString(name);
            if (![manager respondsToSelector:sel]) continue;
            id scene = [manager performSelector:sel];
            if ([scene isKindOfClass:[UIWindowScene class]]) return scene;
        }
    }
    Class sbScene = NSClassFromString(@"SBWindowScene");
    UIWindowScene *best = nil;
    NSInteger bestScore = -1;
    for (UIScene *s in app.connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        NSInteger score = (sbScene && [s isKindOfClass:sbScene] ? 2 : 0) +
                          (s.activationState == UISceneActivationStateForegroundActive ? 1 : 0);
        if (score > bestScore) { bestScore = score; best = (UIWindowScene *)s; }
    }
    return best;
}

+ (CGRect)screenBoundsForView:(UIView *)view {
    if (view.window.windowScene) return view.window.windowScene.coordinateSpace.bounds;
    UIWindowScene *ws = [self activeWindowScene];
    if (ws) return ws.coordinateSpace.bounds;
    return [UIScreen mainScreen].bounds;
}

- (instancetype)init {
    UIWindowScene *ws = [[self class] activeWindowScene];
    if (ws) {
        self = [super initWithWindowScene:ws];
    } else {
        self = [super initWithFrame:[UIScreen mainScreen].bounds];
    }
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.windowLevel = UIWindowLevelAlert;
        self.clipsToBounds = YES;
        UIViewController *vc = [[UIViewController alloc] init];
        POPassthroughView *root = [[POPassthroughView alloc] initWithFrame:self.bounds];
        root.backgroundColor = [UIColor clearColor];
        root.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        vc.view = root;
        self.rootViewController = vc;
    }
    return self;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    if (v == self || v == self.rootViewController.view) return nil;
    return v;
}

@end
