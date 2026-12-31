#import "PODrawerView.h"
#import "POPassthroughWindow.h"
#import "POSceneHelper.h"

static PODrawerView *_poDrawer = nil;

static NSString *const kPODockedRightKey = @"po.dockedRight";
static NSString *const kPOHandleYKey = @"po.handleY";
static NSString *const kPOPinnedAppsKey = @"po.pinnedApps";
static NSString *const kPODrawerWidthKey = @"po.drawerWidth";
static NSString *const kPODrawerHeightKey = @"po.drawerHeight";

@interface PODrawerView ()
@property (nonatomic, strong) UIView *handleView;
@property (nonatomic, strong) UIImageView *handleIconView;
@property (nonatomic, strong) UIVisualEffectView *drawerView;
@property (nonatomic, strong) UIView *headerView;
@property (nonatomic, strong) UIImageView *headerIconView;
@property (nonatomic, strong) UILabel *headerTitleLabel;
@property (nonatomic, strong) UIView *contentContainer;
@property (nonatomic, strong) UIView *sceneHostView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UITableView *appsTable;
@property (nonatomic, strong) UIView *resizeGrip;

@property (nonatomic, assign) BOOL dockedRight;
@property (nonatomic, assign) BOOL drawerOpen;
@property (nonatomic, assign) BOOL showingPicker;
@property (nonatomic, assign) CGFloat handleY;
@property (nonatomic, assign) CGFloat drawerWidth;
@property (nonatomic, assign) CGFloat drawerHeight;

@property (nonatomic, copy) NSString *hostedBundleID;
@property (nonatomic, copy) NSString *hostedSceneID;
@property (nonatomic, strong) NSArray<NSDictionary *> *appsList;
@property (nonatomic, strong) NSMutableSet<NSString *> *pinnedSet;
@property (nonatomic, strong) dispatch_source_t waitTimer;
@end

@implementation PODrawerView

+ (instancetype)sharedInstance {
    return _poDrawer;
}

+ (void)attachToWindow:(UIWindow *)window {
    if (!window || _poDrawer) return;
    UIView *root = window.rootViewController ? window.rootViewController.view : window;
    PODrawerView *view = [[PODrawerView alloc] initWithFrame:root.bounds];
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [root addSubview:view];
    _poDrawer = view;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        _dockedRight = ([ud objectForKey:kPODockedRightKey] != nil) ? [ud boolForKey:kPODockedRightKey] : YES;
        CGFloat defaultY = MAX(140.0, frame.size.height * 0.42);
        _handleY = ([ud objectForKey:kPOHandleYKey] != nil) ? [ud doubleForKey:kPOHandleYKey] : defaultY;
        _drawerWidth = ([ud objectForKey:kPODrawerWidthKey] != nil) ? [ud doubleForKey:kPODrawerWidthKey] : MIN(340.0, frame.size.width * 0.82);
        _drawerHeight = ([ud objectForKey:kPODrawerHeightKey] != nil) ? [ud doubleForKey:kPODrawerHeightKey] : MIN(540.0, frame.size.height * 0.62);
        NSArray *savedPinned = [ud arrayForKey:kPOPinnedAppsKey];
        _pinnedSet = savedPinned ? [NSMutableSet setWithArray:savedPinned] : [NSMutableSet set];

        [self _buildHandle];
        [self _buildDrawer];
        [self _layoutAllAnimated:NO];
    }
    return self;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    return (v == self) ? nil : v;
}

- (void)_buildHandle {
    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
    blur.frame = CGRectMake(0, 0, 40, 62);
    blur.clipsToBounds = YES;
    blur.layer.cornerRadius = 18.0;
    blur.layer.borderWidth = 0.6;
    blur.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    _handleView = blur;

    UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(6, 17, 28, 28)];
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.clipsToBounds = YES;
    iv.layer.cornerRadius = 7.0;
    iv.tintColor = [UIColor whiteColor];
    iv.image = [UIImage systemImageNamed:@"square.stack.3d.up.fill"];
    [blur.contentView addSubview:iv];
    _handleIconView = iv;

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_onHandleTap:)];
    [blur addGestureRecognizer:tap];

    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(_onHandleLongPress:)];
    lp.minimumPressDuration = 0.4;
    [blur addGestureRecognizer:lp];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(_onHandlePan:)];
    [blur addGestureRecognizer:pan];

    [self addSubview:blur];
}

- (void)_buildDrawer {
    UIVisualEffectView *drawer = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]];
    drawer.frame = CGRectMake(0, 0, _drawerWidth, _drawerHeight);
    drawer.clipsToBounds = YES;
    drawer.layer.cornerRadius = 22.0;
    drawer.layer.borderWidth = 0.8;
    drawer.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
    drawer.hidden = YES;
    drawer.alpha = 0.0;
    _drawerView = drawer;

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, _drawerWidth, 46)];
    header.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.25];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [drawer.contentView addSubview:header];
    _headerView = header;

    UIImageView *hIcon = [[UIImageView alloc] initWithFrame:CGRectMake(12, 9, 28, 28)];
    hIcon.contentMode = UIViewContentModeScaleAspectFit;
    hIcon.clipsToBounds = YES;
    hIcon.layer.cornerRadius = 7.0;
    hIcon.tintColor = [UIColor whiteColor];
    hIcon.image = [UIImage systemImageNamed:@"square.stack.3d.up.fill"];
    [header addSubview:hIcon];
    _headerIconView = hIcon;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(48, 8, _drawerWidth - 156, 30)];
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    title.textColor = [UIColor whiteColor];
    title.text = @"PullOver";
    title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:title];
    _headerTitleLabel = title;

    UIButton *switchBtn = [self _headerButtonWithSymbol:@"square.grid.2x2" action:@selector(_onSwitchTap)];
    switchBtn.frame = CGRectMake(_drawerWidth - 104, 7, 30, 32);
    switchBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [header addSubview:switchBtn];

    UIButton *fullBtn = [self _headerButtonWithSymbol:@"arrow.up.left.and.arrow.down.right" action:@selector(_onFullscreenTap)];
    fullBtn.frame = CGRectMake(_drawerWidth - 70, 7, 30, 32);
    fullBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [header addSubview:fullBtn];

    UIButton *closeBtn = [self _headerButtonWithSymbol:@"xmark.circle.fill" action:@selector(_onCloseTap)];
    closeBtn.frame = CGRectMake(_drawerWidth - 36, 7, 30, 32);
    closeBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [header addSubview:closeBtn];

    UIView *content = [[UIView alloc] initWithFrame:CGRectMake(0, 46, _drawerWidth, _drawerHeight - 64)];
    content.backgroundColor = [UIColor clearColor];
    content.clipsToBounds = YES;
    content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [drawer.contentView addSubview:content];
    _contentContainer = content;

    UILabel *status = [[UILabel alloc] initWithFrame:CGRectInset(content.bounds, 20, 20)];
    status.textAlignment = NSTextAlignmentCenter;
    status.numberOfLines = 0;
    status.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    status.textColor = [UIColor colorWithWhite:1.0 alpha:0.75];
    status.text = @"Select an app to open in PullOver";
    status.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [content addSubview:status];
    _statusLabel = status;

    UITableView *table = [[UITableView alloc] initWithFrame:content.bounds style:UITableViewStylePlain];
    table.backgroundColor = [UIColor clearColor];
    table.separatorColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    table.rowHeight = 52.0;
    table.dataSource = self;
    table.delegate = self;
    table.hidden = YES;
    table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [content addSubview:table];
    _appsTable = table;

    UIView *grip = [[UIView alloc] initWithFrame:CGRectMake(0, _drawerHeight - 18, _drawerWidth, 18)];
    grip.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.22];
    grip.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    UIView *pill = [[UIView alloc] initWithFrame:CGRectMake((_drawerWidth - 40) * 0.5, 7, 40, 4)];
    pill.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.35];
    pill.layer.cornerRadius = 2.0;
    pill.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [grip addSubview:pill];
    UIPanGestureRecognizer *resizePan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(_onResizePan:)];
    [grip addGestureRecognizer:resizePan];
    [drawer.contentView addSubview:grip];
    _resizeGrip = grip;

    [self addSubview:drawer];
}

- (UIButton *)_headerButtonWithSymbol:(NSString *)name action:(SEL)sel {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.tintColor = [UIColor whiteColor];
    [btn setImage:[UIImage systemImageNamed:name] forState:UIControlStateNormal];
    [btn addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

#pragma mark - Layout

- (void)_layoutAllAnimated:(BOOL)animated {
    CGRect bounds = self.bounds;
    if (bounds.size.width < 100) bounds = [POPassthroughWindow screenBoundsForView:self];

    CGFloat safeTop = 58.0;
    CGFloat safeBottom = 38.0;
    CGFloat hy = MAX(safeTop, MIN(bounds.size.height - safeBottom - 62.0, _handleY));
    _handleY = hy;

    CGFloat hx = _dockedRight ? (bounds.size.width - 36.0) : -4.0;
    _handleView.layer.maskedCorners = _dockedRight
        ? (kCALayerMinXMinYCorner | kCALayerMinXMaxYCorner)
        : (kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner);

    CGFloat dw = MAX(240.0, MIN(bounds.size.width - 28.0, _drawerWidth));
    CGFloat dh = MAX(260.0, MIN(bounds.size.height - safeTop - safeBottom, _drawerHeight));
    _drawerWidth = dw;
    _drawerHeight = dh;

    CGFloat dy = MAX(safeTop, MIN(bounds.size.height - safeBottom - dh, hy - dh * 0.35));
    CGFloat dxOpen = _dockedRight ? (bounds.size.width - dw - 8.0) : 8.0;
    CGFloat dxClosed = _dockedRight ? (bounds.size.width + 12.0) : (-dw - 12.0);

    void (^apply)(void) = ^{
        self->_handleView.frame = CGRectMake(hx, hy, 40.0, 62.0);
        if (self->_drawerOpen) {
            self->_drawerView.hidden = NO;
            self->_drawerView.alpha = 1.0;
            self->_drawerView.frame = CGRectMake(dxOpen, dy, dw, dh);
        } else {
            self->_drawerView.alpha = 0.0;
            self->_drawerView.frame = CGRectMake(dxClosed, dy, dw, dh);
        }
        [self _layoutSceneHost];
    };

    if (animated) {
        if (_drawerOpen) _drawerView.hidden = NO;
        [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0.6 options:UIViewAnimationOptionBeginFromCurrentState animations:apply completion:^(BOOL finished) {
            if (!self->_drawerOpen) self->_drawerView.hidden = YES;
        }];
    } else {
        apply();
        if (!_drawerOpen) _drawerView.hidden = YES;
    }
}

- (void)_layoutSceneHost {
    if (!_sceneHostView) return;
    CGRect cb = _contentContainer.bounds;
    CGRect sb = [POPassthroughWindow screenBoundsForView:self];
    if (sb.size.width <= 0 || sb.size.height <= 0 || cb.size.width <= 0 || cb.size.height <= 0) return;

    CGFloat scale = MIN(cb.size.width / sb.size.width, cb.size.height / sb.size.height);
    _sceneHostView.transform = CGAffineTransformIdentity;
    _sceneHostView.bounds = CGRectMake(0, 0, sb.size.width, sb.size.height);
    _sceneHostView.center = CGPointMake(cb.size.width * 0.5, cb.size.height * 0.5);
    _sceneHostView.transform = CGAffineTransformMakeScale(scale, scale);
}

#pragma mark - Gestures

- (void)_onHandleTap:(UITapGestureRecognizer *)gr {
    if (!_hostedBundleID.length) {
        _drawerOpen = YES;
        [self _showPicker:YES];
    } else {
        _drawerOpen = !_drawerOpen;
        if (_drawerOpen) {
            [self _showPicker:NO];
            if (_hostedSceneID.length) {
                FBScene *sc = [POSceneHelper getFBScene:_hostedSceneID];
                [POSceneHelper setSceneForeground:sc foreground:YES];
            }
        }
    }
    [self _layoutAllAnimated:YES];
}

- (void)_onHandleLongPress:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan) return;
    _drawerOpen = YES;
    [self _showPicker:YES];
    [self _layoutAllAnimated:YES];
}

- (void)_onHandlePan:(UIPanGestureRecognizer *)gr {
    CGPoint loc = [gr locationInView:self];
    CGRect bounds = self.bounds;
    if (gr.state == UIGestureRecognizerStateChanged) {
        _handleY = MAX(58.0, MIN(bounds.size.height - 100.0, loc.y - 31.0));
        _dockedRight = (loc.x >= bounds.size.width * 0.5);
        [self _layoutAllAnimated:NO];
    } else if (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled) {
        _dockedRight = (loc.x >= bounds.size.width * 0.5);
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud setBool:_dockedRight forKey:kPODockedRightKey];
        [ud setDouble:_handleY forKey:kPOHandleYKey];
        [self _layoutAllAnimated:YES];
    }
}

- (void)_onResizePan:(UIPanGestureRecognizer *)gr {
    CGPoint tr = [gr translationInView:self];
    [gr setTranslation:CGPointZero inView:self];
    CGFloat dx = _dockedRight ? -tr.x : tr.x;
    _drawerWidth += dx;
    _drawerHeight += tr.y;
    [self _layoutAllAnimated:NO];
    if (gr.state == UIGestureRecognizerStateEnded) {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud setDouble:_drawerWidth forKey:kPODrawerWidthKey];
        [ud setDouble:_drawerHeight forKey:kPODrawerHeightKey];
    }
}

#pragma mark - Header Actions

- (void)_onSwitchTap {
    [self _showPicker:!_showingPicker];
}

- (void)_onFullscreenTap {
    if (!_hostedBundleID.length) return;
    NSString *bid = [_hostedBundleID copy];
    _drawerOpen = NO;
    [self _layoutAllAnimated:YES];
    dispatch_async(dispatch_get_main_queue(), ^{
        [(SpringBoard *)[UIApplication sharedApplication] launchApplicationWithIdentifier:bid suspended:NO];
    });
}

- (void)_onCloseTap {
    [self closeHostedApp];
    _drawerOpen = NO;
    [self _layoutAllAnimated:YES];
}

#pragma mark - App Hosting

- (void)_showPicker:(BOOL)show {
    _showingPicker = show;
    if (show) {
        _appsList = [POSceneHelper installedAppsWithPinned:_pinnedSet];
        [_appsTable reloadData];
        _appsTable.hidden = NO;
        _sceneHostView.hidden = YES;
        _statusLabel.hidden = YES;
        _headerTitleLabel.text = _hostedBundleID.length ? @"Switch App" : @"PullOver Apps";
    } else {
        _appsTable.hidden = YES;
        _sceneHostView.hidden = (_sceneHostView == nil);
        _statusLabel.hidden = (_sceneHostView != nil);
        if (_hostedBundleID.length) {
            Class sbAppCtrl = NSClassFromString(@"SBApplicationController");
            SBApplication *app = [[sbAppCtrl sharedInstance] applicationWithBundleIdentifier:_hostedBundleID];
            _headerTitleLabel.text = [app displayName] ?: _hostedBundleID;
        } else {
            _headerTitleLabel.text = @"PullOver";
        }
    }
}

- (void)openAppInDrawer:(NSString *)bundleID {
    if (!bundleID.length) return;
    if (_waitTimer) {
        dispatch_source_cancel(_waitTimer);
        _waitTimer = nil;
    }

    if (_hostedBundleID.length && ![_hostedBundleID isEqualToString:bundleID]) {
        [self closeHostedApp];
    }

    _hostedBundleID = [bundleID copy];
    [POPassthroughWindow setActiveBundleID:bundleID sceneID:nil];

    Class sbAppCtrl = NSClassFromString(@"SBApplicationController");
    SBApplication *app = [[sbAppCtrl sharedInstance] applicationWithBundleIdentifier:bundleID];
    _headerTitleLabel.text = [app displayName] ?: bundleID;

    UIImage *icon = [POSceneHelper iconForBundleID:bundleID];
    if (icon) {
        _handleIconView.image = icon;
        _headerIconView.image = icon;
    }

    [self _showPicker:NO];
    _statusLabel.hidden = NO;
    _statusLabel.text = @"Launching in PullOver...";
    _drawerOpen = YES;
    [self _layoutAllAnimated:YES];

    [POSceneHelper launchAppSuspended:bundleID];

    __weak typeof(self) weakSelf = self;
    __block int attempts = 0;
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(timer, dispatch_walltime(NULL, 0), (uint64_t)(0.3 * NSEC_PER_SEC), 0);
    dispatch_source_set_event_handler(timer, ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) { dispatch_source_cancel(timer); return; }
        attempts++;
        if (attempts > 25) {
            dispatch_source_cancel(timer);
            strongSelf.waitTimer = nil;
            strongSelf.statusLabel.text = @"Could not attach app scene.\nTap grid icon to try another app.";
            return;
        }
        FBScene *sc = [POSceneHelper getFBScene:bundleID];
        if (!sc) return;
        NSString *sid = [sc respondsToSelector:@selector(identifier)] ? [sc identifier] : nil;
        if (!sid.length) return;

        dispatch_source_cancel(timer);
        strongSelf.waitTimer = nil;
        strongSelf.hostedSceneID = sid;
        [POPassthroughWindow setActiveBundleID:bundleID sceneID:sid];
        [POSceneHelper setSceneForeground:sc foreground:YES];
        [POSceneHelper acquireKeepAliveForBundleID:bundleID];

        [strongSelf.sceneHostView removeFromSuperview];
        UIView *host = [POSceneHelper createLayerHostView:sid];
        if (host) {
            strongSelf.sceneHostView = host;
            [strongSelf.contentContainer addSubview:host];
            [strongSelf _layoutSceneHost];
            [strongSelf rebuildSceneLayers];
            strongSelf.statusLabel.hidden = YES;
            host.hidden = strongSelf.showingPicker;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(250 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                FBScene *s2 = [POSceneHelper getFBScene:sid];
                [POSceneHelper setSceneForeground:s2 foreground:YES];
                [strongSelf rebuildSceneLayers];
                [strongSelf _layoutSceneHost];
            });
        } else {
            strongSelf.statusLabel.text = @"Scene host view unavailable.";
        }
    });
    _waitTimer = timer;
    dispatch_resume(timer);
}

- (void)rebuildSceneLayers {
    if (!_sceneHostView || !_hostedSceneID.length) return;
    FBScene *scene = [POSceneHelper getFBScene:_hostedSceneID];
    if (!scene || ![scene respondsToSelector:@selector(layerManager)]) return;
    id layerManager = [scene layerManager];
    NSArray *layers = [layerManager respondsToSelector:@selector(layers)] ? [layerManager layers] : nil;
    if (!layers.count) return;
    if (![_sceneHostView respondsToSelector:@selector(_createHostViewForLayer:)]) return;

    for (UIView *sub in [_sceneHostView.subviews copy]) {
        [sub removeFromSuperview];
    }
    for (id layer in layers) {
        UIView *hostView = [(id)_sceneHostView _createHostViewForLayer:layer];
        if (!hostView) continue;
        hostView.frame = _sceneHostView.bounds;
        hostView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_sceneHostView addSubview:hostView];
    }
    [self _layoutSceneHost];
}

- (void)closeHostedApp {
    if (_waitTimer) {
        dispatch_source_cancel(_waitTimer);
        _waitTimer = nil;
    }
    if (_hostedBundleID.length) {
        [POSceneHelper releaseKeepAliveForBundleID:_hostedBundleID];
    }
    [_sceneHostView removeFromSuperview];
    _sceneHostView = nil;
    _hostedBundleID = nil;
    _hostedSceneID = nil;
    [POPassthroughWindow setActiveBundleID:nil sceneID:nil];
    _handleIconView.image = [UIImage systemImageNamed:@"square.stack.3d.up.fill"];
    _headerIconView.image = [UIImage systemImageNamed:@"square.stack.3d.up.fill"];
    _headerTitleLabel.text = @"PullOver";
    _statusLabel.text = @"Select an app to open in PullOver";
    _statusLabel.hidden = _showingPicker;
}

- (void)handleAppDidExit:(NSString *)bundleID {
    if (_hostedBundleID.length && [_hostedBundleID isEqualToString:bundleID]) {
        [self closeHostedApp];
    }
}

#pragma mark - UITableViewDataSource / Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_appsList.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"POAppCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.textColor = [UIColor whiteColor];
        cell.textLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        UIButton *pinBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        pinBtn.frame = CGRectMake(0, 0, 34, 34);
        [pinBtn addTarget:self action:@selector(_onPinCellTap:) forControlEvents:UIControlEventTouchUpInside];
        cell.accessoryView = pinBtn;
    }
    NSDictionary *item = _appsList[indexPath.row];
    NSString *bid = item[@"bundleID"];
    BOOL pinned = [item[@"pinned"] boolValue];
    cell.textLabel.text = item[@"name"];
    cell.imageView.image = [POSceneHelper iconForBundleID:bid];
    cell.imageView.layer.cornerRadius = 8.0;
    cell.imageView.clipsToBounds = YES;

    UIButton *pinBtn = (UIButton *)cell.accessoryView;
    pinBtn.tag = indexPath.row;
    pinBtn.tintColor = pinned ? [UIColor systemYellowColor] : [UIColor colorWithWhite:1.0 alpha:0.35];
    [pinBtn setImage:[UIImage systemImageNamed:(pinned ? @"star.fill" : @"star")] forState:UIControlStateNormal];
    return cell;
}

- (void)_onPinCellTap:(UIButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)_appsList.count) return;
    NSString *bid = _appsList[idx][@"bundleID"];
    if ([_pinnedSet containsObject:bid]) [_pinnedSet removeObject:bid];
    else [_pinnedSet addObject:bid];
    [[NSUserDefaults standardUserDefaults] setObject:[_pinnedSet allObjects] forKey:kPOPinnedAppsKey];
    _appsList = [POSceneHelper installedAppsWithPinned:_pinnedSet];
    [_appsTable reloadData];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *item = _appsList[indexPath.row];
    [self openAppInDrawer:item[@"bundleID"]];
}

@end
