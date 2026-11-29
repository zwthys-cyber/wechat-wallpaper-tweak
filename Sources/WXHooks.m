#import "WXCommon.h"
#import "WXWallpaperConfig.h"
#import "WXWallpaperViews.h"
#import "WXWallpaperGalleryViewController.h"
#import "WXMessageBubbleHook.h"
#import "WXTelegramChatStyle.h"

static const NSInteger WXWallpaperBackgroundTag = 0x57585742; // 'WXWB'
static const NSInteger WXSettingsButtonTag = 0x57585753;      // 'WXWS'

typedef void (*WXVoidVoidIMP)(id, SEL);
typedef void (*WXVoidBOOLIMP)(id, SEL, BOOL);

static WXVoidVoidIMP WXOriginalChatViewDidLoad = NULL;
static WXVoidVoidIMP WXOriginalChatViewDidLayoutSubviews = NULL;
static WXVoidBOOLIMP WXOriginalChatViewDidAppear = NULL;
static WXVoidVoidIMP WXOriginalBackgroundViewDidLoad = NULL;
static WXVoidBOOLIMP WXOriginalBackgroundViewDidAppear = NULL;

#pragma mark - Native state

@interface WXNativeBackgroundState : NSObject
@property (nonatomic, strong) NSMutableArray<UIView *> *hiddenViews;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *colorStates;
@property (nonatomic, weak) UIView *table;
@property (nonatomic, strong) UIColor *tableColor;
@property (nonatomic, strong) UIView *tableBackgroundView;
@end

@implementation WXNativeBackgroundState
- (instancetype)init {
    self = [super init];
    if (self) {
        _hiddenViews = [NSMutableArray array];
        _colorStates = [NSMutableArray array];
    }
    return self;
}
@end

static const void *WXNativeStateKey = &WXNativeStateKey;

static void WXApplyChatBackground(UIViewController *controller);

static NSHashTable<UIViewController *> *WXTrackedChatControllers(void) {
    static NSHashTable<UIViewController *> *controllers = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        controllers = [NSHashTable weakObjectsHashTable];
    });
    return controllers;
}

static void WXWallpaperConfigDidChange(NSNotification *notification) {
    void (^apply)(void) = ^{
        for (UIViewController *controller in WXTrackedChatControllers().allObjects) {
            @try {
                WXApplyChatBackground(controller);
            } @catch (NSException *exception) {
                WXLogException(exception, @"refresh tracked chat controller");
            }
        }
    };
    if ([NSThread isMainThread]) {
        apply();
    } else {
        dispatch_async(dispatch_get_main_queue(), apply);
    }
}

#pragma mark - View lookup

static UIView *WXFindTableInView(UIView *root) {
    if (root == nil) {
        return nil;
    }
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSInteger depth = 0;
    while (queue.count > 0 && depth < 6) {
        NSInteger count = queue.count;
        for (NSInteger i = 0; i < count; i++) {
            UIView *view = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if ([view isKindOfClass:[UITableView class]] || [view isKindOfClass:[UICollectionView class]]) {
                return view;
            }
            [queue addObjectsFromArray:view.subviews];
        }
        depth++;
    }
    return nil;
}

static UIView *WXFindTableViaKVC(UIViewController *controller) {
    NSArray<NSString *> *keys = @[@"m_tableView", @"m_uiTableView", @"m_mainTableView", @"tableView", @"m_collectionView", @"collectionView"];
    for (NSString *key in keys) {
        @try {
            id value = [controller valueForKey:key];
            if ([value isKindOfClass:[UITableView class]] || [value isKindOfClass:[UICollectionView class]]) {
                return (UIView *)value;
            }
        } @catch (__unused NSException *exception) {
        }
    }
    return nil;
}

static void WXDumpHierarchy(UIView *view, NSInteger depth, NSMutableString *output) {
    if (depth > 3) {
        return;
    }
    NSString *indent = [@"" stringByPaddingToLength:(NSUInteger)(depth * 2) withString:@" " startingAtIndex:0];
    UIColor *background = view.backgroundColor;
    CGFloat alpha = 1.0;
    if (background != nil) {
        CGFloat white = 0.0;
        CGFloat a = 0.0;
        if ([background getWhite:&white alpha:&a]) {
            alpha = a;
        } else {
            alpha = CGColorGetAlpha(background.CGColor);
        }
    }
    [output appendFormat:@"%@%@ %@ bgAlpha=%.2f hidden=%d\n", indent, NSStringFromClass(view.class), WXGeometryDescription(view.frame), alpha, view.hidden];
    for (UIView *subview in view.subviews) {
        WXDumpHierarchy(subview, depth + 1, output);
    }
}

static void WXLogHierarchyOnce(UIViewController *controller) {
    static NSMutableSet<NSString *> *loggedClasses = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        loggedClasses = [NSMutableSet set];
    });
    NSString *className = NSStringFromClass(controller.class);
    @synchronized (loggedClasses) {
        if ([loggedClasses containsObject:className]) {
            return;
        }
        [loggedClasses addObject:className];
    }
    NSMutableString *output = [NSMutableString string];
    [output appendFormat:@"聊天页层级 %@:\n", className];
    WXDumpHierarchy(controller.view, 0, output);
    WXLog(@"%@", output);
}

#pragma mark - Background installation

static void WXRestoreNativeState(UIViewController *controller) {
    WXNativeBackgroundState *state = objc_getAssociatedObject(controller, WXNativeStateKey);
    if (state == nil) {
        return;
    }
    for (UIView *view in state.hiddenViews) {
        view.hidden = NO;
    }
    for (NSDictionary *entry in state.colorStates) {
        UIView *view = entry[@"view"];
        UIColor *color = entry[@"color"];
        if ([view isKindOfClass:[UIView class]] && [color isKindOfClass:[UIColor class]]) {
            view.backgroundColor = color;
        }
    }
    if (state.table != nil) {
        state.table.backgroundColor = state.tableColor;
        if ([state.table isKindOfClass:[UITableView class]]) {
            ((UITableView *)state.table).backgroundView = state.tableBackgroundView;
        }
    }
    objc_setAssociatedObject(controller, WXNativeStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WXPrepareNativeViews(UIViewController *controller, UIView *table, WXNativeBackgroundState *state) {
    if (table == nil) {
        return;
    }
    if ([table isKindOfClass:[UITableView class]]) {
        UITableView *tableView = (UITableView *)table;
        state.tableBackgroundView = tableView.backgroundView;
        tableView.backgroundView = nil;
    }
    state.table = table;
    state.tableColor = table.backgroundColor;
    table.backgroundColor = [UIColor clearColor];

    UIView *current = table.superview;
    NSInteger guard = 0;
    while (current != nil && current != controller.view && guard < 6) {
        if (CGRectGetWidth(current.frame) >= CGRectGetWidth(controller.view.bounds) * 0.8 &&
            CGRectGetHeight(current.frame) >= CGRectGetHeight(controller.view.bounds) * 0.6) {
            UIColor *color = current.backgroundColor;
            if (color != nil && CGColorGetAlpha(color.CGColor) > 0.01) {
                [state.colorStates addObject:@{ @"view": current, @"color": color }];
                current.backgroundColor = [UIColor clearColor];
            }
        }
        current = current.superview;
        guard++;
    }
}

static void WXHideNativeBackgroundViews(UIViewController *controller, UIView *table, WXNativeBackgroundState *state) {
    for (UIView *view in controller.view.subviews) {
        if (view.tag == WXWallpaperBackgroundTag || view == table || view.hidden) {
            continue;
        }
        NSString *name = NSStringFromClass(view.class);
        BOOL looksLikeBackground = [name.lowercaseString containsString:@"background"] ||
                                   [name.lowercaseString containsString:@"wallpaper"] ||
                                   [name.lowercaseString containsString:@"chatbg"];
        if (!looksLikeBackground) {
            continue;
        }
        if (CGRectGetWidth(view.frame) < CGRectGetWidth(controller.view.bounds) * 0.8 ||
            CGRectGetHeight(view.frame) < CGRectGetHeight(controller.view.bounds) * 0.5) {
            continue;
        }
        if ([table isDescendantOfView:view]) {
            continue;
        }
        view.hidden = YES;
        [state.hiddenViews addObject:view];
    }
}

static void WXApplyChatBackground(UIViewController *controller) {
    if (controller == nil || controller.view == nil || !controller.isViewLoaded) {
        return;
    }
    [WXTrackedChatControllers() addObject:controller];
    WXWallpaperConfig *config = [WXWallpaperConfig sharedConfig];
    WXWallpaperBackgroundView *backgroundView = (WXWallpaperBackgroundView *)[controller.view viewWithTag:WXWallpaperBackgroundTag];

    BOOL hasWallpaper = config.enabled && config.image != nil;
    if (!hasWallpaper && !WXTelegramChatStyleEnabled()) {
        if (backgroundView != nil) {
            [backgroundView removeFromSuperview];
        }
        WXRestoreNativeState(controller);
        WXApplyTelegramChatStyle(controller);
        return;
    }

    UIView *table = WXFindTableViaKVC(controller);
    if (table == nil) {
        table = WXFindTableInView(controller.view);
    }

    WXNativeBackgroundState *state = objc_getAssociatedObject(controller, WXNativeStateKey);
    if (state == nil) {
        state = [[WXNativeBackgroundState alloc] init];
        objc_setAssociatedObject(controller, WXNativeStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        WXLogHierarchyOnce(controller);
        WXPrepareNativeViews(controller, table, state);
        WXHideNativeBackgroundViews(controller, table, state);
    } else if (state.table == nil && table != nil) {
        WXPrepareNativeViews(controller, table, state);
        WXHideNativeBackgroundViews(controller, table, state);
    }

    WXApplyTelegramChatStyle(controller);
    if (!hasWallpaper) {
        [backgroundView removeFromSuperview];
        return;
    }

    if (backgroundView == nil) {
        backgroundView = [[WXWallpaperBackgroundView alloc] initWithFrame:controller.view.bounds];
        backgroundView.tag = WXWallpaperBackgroundTag;
        backgroundView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [controller.view insertSubview:backgroundView atIndex:0];
        WXLog(@"已为 %@ 注入壁纸视图，table=%@", NSStringFromClass(controller.class), table ? NSStringFromClass(table.class) : @"nil");
    }

    UIView *anchor = table;
    while (anchor.superview != nil && anchor.superview != controller.view) {
        anchor = anchor.superview;
    }
    if (anchor != nil && anchor.superview == controller.view) {
        [controller.view insertSubview:backgroundView belowSubview:anchor];
    } else {
        [controller.view insertSubview:backgroundView atIndex:0];
    }
    backgroundView.frame = controller.view.bounds;
    [backgroundView refresh];
}

static void WXScheduleChatBackground(UIViewController *controller) {
    __weak UIViewController *weakController = controller;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            WXApplyChatBackground(weakController);
        } @catch (NSException *exception) {
            WXLogException(exception, @"WXApplyChatBackground");
        }
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try {
            WXApplyChatBackground(weakController);
        } @catch (NSException *exception) {
            WXLogException(exception, @"WXApplyChatBackground delayed");
        }
    });
}

#pragma mark - Chat controller hooks

static void WXChatViewDidLayoutSubviews(id self, SEL _cmd) {
    if (WXOriginalChatViewDidLayoutSubviews != NULL) {
        WXOriginalChatViewDidLayoutSubviews(self, _cmd);
    }
    @try {
        WXApplyTelegramChatStyle(self);
    } @catch (NSException *exception) {
        WXLogException(exception, @"Telegram chat layout");
    }
}

static void WXChatViewDidLoad(id self, SEL _cmd) {
    @try {
        if (WXOriginalChatViewDidLoad != NULL) {
            WXOriginalChatViewDidLoad(self, _cmd);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"BaseMsgContentViewController viewDidLoad original");
    }
    @try {
        WXScheduleChatBackground((UIViewController *)self);
    } @catch (NSException *exception) {
        WXLogException(exception, @"BaseMsgContentViewController viewDidLoad hook");
    }
}

static void WXChatViewDidAppear(id self, SEL _cmd, BOOL animated) {
    @try {
        if (WXOriginalChatViewDidAppear != NULL) {
            WXOriginalChatViewDidAppear(self, _cmd, animated);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"BaseMsgContentViewController viewDidAppear original");
    }
    @try {
        WXScheduleChatBackground((UIViewController *)self);
    } @catch (NSException *exception) {
        WXLogException(exception, @"BaseMsgContentViewController viewDidAppear hook");
    }
}

#pragma mark - Brand (official account) chat hooks

static WXVoidVoidIMP WXOriginalBrandViewDidLoad = NULL;
static WXVoidBOOLIMP WXOriginalBrandViewDidAppear = NULL;

static void WXBrandViewDidLoad(id self, SEL _cmd) {
    @try {
        if (WXOriginalBrandViewDidLoad != NULL) {
            WXOriginalBrandViewDidLoad(self, _cmd);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"BrandSessionViewController viewDidLoad original");
    }
    @try {
        WXScheduleChatBackground((UIViewController *)self);
    } @catch (NSException *exception) {
        WXLogException(exception, @"BrandSessionViewController viewDidLoad hook");
    }
}

static void WXBrandViewDidAppear(id self, SEL _cmd, BOOL animated) {
    @try {
        if (WXOriginalBrandViewDidAppear != NULL) {
            WXOriginalBrandViewDidAppear(self, _cmd, animated);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"BrandSessionViewController viewDidAppear original");
    }
    @try {
        WXScheduleChatBackground((UIViewController *)self);
    } @catch (NSException *exception) {
        WXLogException(exception, @"BrandSessionViewController viewDidAppear hook");
    }
}

#pragma mark - Settings entry

static void WXPresentGallery(UIViewController *presenter) {
    if (presenter == nil) {
        return;
    }
    WXWallpaperGalleryViewController *gallery = [[WXWallpaperGalleryViewController alloc] init];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:gallery];
    navigation.modalPresentationStyle = UIModalPresentationFullScreen;
    [presenter presentViewController:navigation animated:YES completion:nil];
}

static void WXInstallSettingsButton(UIViewController *controller) {
    if (controller == nil || controller.view == nil || !controller.isViewLoaded) {
        return;
    }
    if ([controller.view viewWithTag:WXSettingsButtonTag] != nil) {
        return;
    }
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tag = WXSettingsButtonTag;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button setTitle:@"聊天壁纸" forState:UIControlStateNormal];
    [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
    button.backgroundColor = [UIColor colorWithRed:0.027 green:0.757 blue:0.376 alpha:1.0];
    button.layer.cornerRadius = 22.0;
    button.clipsToBounds = YES;
    button.layer.shadowColor = [UIColor blackColor].CGColor;
    button.layer.shadowOpacity = 0.0;

    __weak UIViewController *weakController = controller;
    UIAction *action = [UIAction actionWithHandler:^(__unused UIAction *uiAction) {
        WXPresentGallery(weakController);
    }];
    [button addAction:action forControlEvents:UIControlEventTouchUpInside];
    [controller.view addSubview:button];

    UILayoutGuide *safeArea = controller.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [button.centerXAnchor constraintEqualToAnchor:controller.view.centerXAnchor],
        [button.bottomAnchor constraintEqualToAnchor:safeArea.bottomAnchor constant:-18.0],
        [button.widthAnchor constraintEqualToConstant:180.0],
        [button.heightAnchor constraintEqualToConstant:44.0],
    ]];
    [controller.view bringSubviewToFront:button];
    WXLog(@"已在 %@ 安装聊天壁纸按钮", NSStringFromClass(controller.class));
}

static void WXBackgroundViewDidLoad(id self, SEL _cmd) {
    @try {
        if (WXOriginalBackgroundViewDidLoad != NULL) {
            WXOriginalBackgroundViewDidLoad(self, _cmd);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"MMChatBackgroundSettingViewController viewDidLoad original");
    }
    @try {
        dispatch_async(dispatch_get_main_queue(), ^{
            WXInstallSettingsButton((UIViewController *)self);
        });
    } @catch (NSException *exception) {
        WXLogException(exception, @"MMChatBackgroundSettingViewController viewDidLoad hook");
    }
}

static void WXBackgroundViewDidAppear(id self, SEL _cmd, BOOL animated) {
    @try {
        if (WXOriginalBackgroundViewDidAppear != NULL) {
            WXOriginalBackgroundViewDidAppear(self, _cmd, animated);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"MMChatBackgroundSettingViewController viewDidAppear original");
    }
    @try {
        WXInstallSettingsButton((UIViewController *)self);
    } @catch (NSException *exception) {
        WXLogException(exception, @"MMChatBackgroundSettingViewController viewDidAppear hook");
    }
}

static WXVoidVoidIMP WXOriginalWCBackgroundViewDidLoad = NULL;
static WXVoidBOOLIMP WXOriginalWCBackgroundViewDidAppear = NULL;

static void WXWCBackgroundViewDidLoad(id self, SEL _cmd) {
    @try {
        if (WXOriginalWCBackgroundViewDidLoad != NULL) {
            WXOriginalWCBackgroundViewDidLoad(self, _cmd);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"WCSetBackgroundViewController viewDidLoad original");
    }
    @try {
        dispatch_async(dispatch_get_main_queue(), ^{
            WXInstallSettingsButton((UIViewController *)self);
        });
    } @catch (NSException *exception) {
        WXLogException(exception, @"WCSetBackgroundViewController viewDidLoad hook");
    }
}

static void WXWCBackgroundViewDidAppear(id self, SEL _cmd, BOOL animated) {
    @try {
        if (WXOriginalWCBackgroundViewDidAppear != NULL) {
            WXOriginalWCBackgroundViewDidAppear(self, _cmd, animated);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"WCSetBackgroundViewController viewDidAppear original");
    }
    @try {
        WXInstallSettingsButton((UIViewController *)self);
    } @catch (NSException *exception) {
        WXLogException(exception, @"WCSetBackgroundViewController viewDidAppear hook");
    }
}

#pragma mark - Fallback gesture

@interface WXFallbackGestureTarget : NSObject
+ (instancetype)sharedTarget;
- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture;
@end

static void WXInstallFallbackGesture(void) {
    UIWindow *window = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        for (UIWindow *candidate in ((UIWindowScene *)scene).windows) {
            if (candidate.isKeyWindow) {
                window = candidate;
                break;
            }
        }
        if (window != nil) {
            break;
        }
    }
    if (window == nil) {
        return;
    }
    UILongPressGestureRecognizer *gesture = [[UILongPressGestureRecognizer alloc] initWithTarget:[WXFallbackGestureTarget sharedTarget]
                                                                                         action:@selector(handleLongPress:)];
    gesture.numberOfTouchesRequired = 3;
    gesture.minimumPressDuration = 1.0;
    [window addGestureRecognizer:gesture];
    WXLog(@"已安装三指长按备用入口");
}

@implementation WXFallbackGestureTarget
+ (instancetype)sharedTarget {
    static WXFallbackGestureTarget *target = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        target = [[WXFallbackGestureTarget alloc] init];
    });
    return target;
}
- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) {
        return;
    }
    WXPresentGallery(WXTopViewController());
}
@end

#pragma mark - Hook installation

static NSInteger WXHookAttempt = 0;

static void WXInstallHooks(void) {
    WXHookAttempt++;
    WXInstallCrashLogger();
    BOOL allReady = YES;

    static dispatch_once_t observerOnce;
    dispatch_once(&observerOnce, ^{
        [[NSNotificationCenter defaultCenter] addObserverForName:WXWallpaperConfigDidChangeNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            WXWallpaperConfigDidChange(note);
        }];
    });

    static dispatch_once_t styleObserver;
    dispatch_once(&styleObserver, ^{
        [[NSNotificationCenter defaultCenter] addObserverForName:WXMessageBubbleSettingsDidChangeNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *note) {
            for (UIViewController *controller in WXTrackedChatControllers().allObjects) {
                WXApplyChatBackground(controller);
                UITableView *table = (UITableView *)(WXFindTableViaKVC(controller) ?: WXFindTableInView(controller.view));
                if ([table isKindOfClass:[UITableView class]]) {
                    [table reloadData];
                }
            }
        }];
    });

    Class chatClass = NSClassFromString(@"BaseMsgContentViewController");
    if (chatClass != Nil) {
        if (WXOriginalChatViewDidLoad == NULL) {
            WXSwizzleInstanceMethod(chatClass, @selector(viewDidLoad), (IMP)WXChatViewDidLoad, (IMP *)&WXOriginalChatViewDidLoad);
        }
        if (WXOriginalChatViewDidLayoutSubviews == NULL) {
            WXSwizzleInstanceMethod(chatClass, @selector(viewDidLayoutSubviews), (IMP)WXChatViewDidLayoutSubviews, (IMP *)&WXOriginalChatViewDidLayoutSubviews);
        }
        if (WXOriginalChatViewDidAppear == NULL) {
            WXSwizzleInstanceMethod(chatClass, @selector(viewDidAppear:), (IMP)WXChatViewDidAppear, (IMP *)&WXOriginalChatViewDidAppear);
        }
        WXLog(@"BaseMsgContentViewController hooks: viewDidLoad=%d viewDidAppear=%d",
              WXOriginalChatViewDidLoad != NULL, WXOriginalChatViewDidAppear != NULL);
    } else {
        allReady = NO;
        WXLog(@"未找到 BaseMsgContentViewController（第 %ld 次）", (long)WXHookAttempt);
    }

    Class brandClass = NSClassFromString(@"BrandSessionViewController");
    if (brandClass != Nil) {
        if (WXOriginalBrandViewDidLoad == NULL) {
            WXSwizzleInstanceMethod(brandClass, @selector(viewDidLoad), (IMP)WXBrandViewDidLoad, (IMP *)&WXOriginalBrandViewDidLoad);
        }
        if (WXOriginalBrandViewDidAppear == NULL) {
            WXSwizzleInstanceMethod(brandClass, @selector(viewDidAppear:), (IMP)WXBrandViewDidAppear, (IMP *)&WXOriginalBrandViewDidAppear);
        }
        WXLog(@"BrandSessionViewController hooks: viewDidLoad=%d viewDidAppear=%d",
              WXOriginalBrandViewDidLoad != NULL, WXOriginalBrandViewDidAppear != NULL);
    } else {
        WXLog(@"未找到 BrandSessionViewController（第 %ld 次）", (long)WXHookAttempt);
    }

    Class backgroundClass = NSClassFromString(@"MMChatBackgroundSettingViewController");
    if (backgroundClass != Nil) {
        if (WXOriginalBackgroundViewDidLoad == NULL) {
            WXSwizzleInstanceMethod(backgroundClass, @selector(viewDidLoad), (IMP)WXBackgroundViewDidLoad, (IMP *)&WXOriginalBackgroundViewDidLoad);
        }
        if (WXOriginalBackgroundViewDidAppear == NULL) {
            WXSwizzleInstanceMethod(backgroundClass, @selector(viewDidAppear:), (IMP)WXBackgroundViewDidAppear, (IMP *)&WXOriginalBackgroundViewDidAppear);
        }
        WXLog(@"MMChatBackgroundSettingViewController hooks: viewDidLoad=%d viewDidAppear=%d",
              WXOriginalBackgroundViewDidLoad != NULL, WXOriginalBackgroundViewDidAppear != NULL);
    } else {
        allReady = NO;
        WXLog(@"未找到 MMChatBackgroundSettingViewController（第 %ld 次）", (long)WXHookAttempt);
    }

    Class wcBackgroundClass = NSClassFromString(@"WCSetBackgroundViewController");
    if (wcBackgroundClass != Nil) {
        if (WXOriginalWCBackgroundViewDidLoad == NULL) {
            WXSwizzleInstanceMethod(wcBackgroundClass, @selector(viewDidLoad), (IMP)WXWCBackgroundViewDidLoad, (IMP *)&WXOriginalWCBackgroundViewDidLoad);
        }
        if (WXOriginalWCBackgroundViewDidAppear == NULL) {
            WXSwizzleInstanceMethod(wcBackgroundClass, @selector(viewDidAppear:), (IMP)WXWCBackgroundViewDidAppear, (IMP *)&WXOriginalWCBackgroundViewDidAppear);
        }
        WXLog(@"WCSetBackgroundViewController hooks: viewDidLoad=%d viewDidAppear=%d",
              WXOriginalWCBackgroundViewDidLoad != NULL, WXOriginalWCBackgroundViewDidAppear != NULL);
    } else {
        WXLog(@"未找到 WCSetBackgroundViewController（第 %ld 次）", (long)WXHookAttempt);
    }

    WXInstallMessageBubbleHooks();

    if (!allReady && WXHookAttempt < 10) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            WXInstallHooks();
        });
    } else {
        WXInstallFallbackGesture();
        WXLog(@"挂钩安装结束（第 %ld 次，allReady=%d）", (long)WXHookAttempt, allReady);
    }
}

__attribute__((constructor)) static void WXChatWallpaperLoad(void) {
    @autoreleasepool {
        NSString *bundleIdentifier = [NSBundle mainBundle].bundleIdentifier;
        if (![bundleIdentifier isEqualToString:@"com.tencent.xin"]) {
            NSLog(@"[WXChatWallpaper] skipped in %@", bundleIdentifier);
            return;
        }
        WXInstallCrashLogger();
        WXLog(@"===== WXChatWallpaper %@ loaded =====", WXWallpaperVersion());
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            WXInstallHooks();
        });
    }
}
