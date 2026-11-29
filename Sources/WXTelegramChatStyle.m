#import "WXTelegramChatStyle.h"
#import "WXCommon.h"
#import "WXMessageBubbleHook.h"

static const void *WXTelegramViewStateKey = &WXTelegramViewStateKey;
static const void *WXTelegramNavigationStateKey = &WXTelegramNavigationStateKey;
static const void *WXTelegramAppearanceKey = &WXTelegramAppearanceKey;
static const void *WXTelegramTableKey = &WXTelegramTableKey;
static NSUInteger WXTelegramHeightDepth = 0;
static NSString * const WXTelegramStyleKey = @"WXChatWallpaper.telegramChatStyle";

BOOL WXTelegramChatStyleEnabled(void) {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:WXTelegramStyleKey];
    return value == nil || [value boolValue];
}

void WXSetTelegramChatStyleEnabled(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:WXTelegramStyleKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:WXMessageBubbleSettingsDidChangeNotification object:nil];
}

// Save only properties this module changes, including nil UIKit colors.
static void WXRememberProperty(id object, NSString *key) {
    NSMutableDictionary *state = objc_getAssociatedObject(object, WXTelegramViewStateKey);
    if (state == nil) {
        state = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(object, WXTelegramViewStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (state[key] == nil) {
        state[key] = [object valueForKeyPath:key] ?: [NSNull null];
    }
}

static void WXSetProperty(id object, NSString *key, id value) {
    WXRememberProperty(object, key);
    id current = [object valueForKeyPath:key];
    if (current != value && ![current isEqual:value]) {
        [object setValue:value forKeyPath:key];
    }
}

static void WXRestoreViewTree(UIView *view) {
    NSDictionary *state = objc_getAssociatedObject(view, WXTelegramViewStateKey);
    for (NSString *key in state) {
        id value = state[key];
        [view setValue:value == [NSNull null] ? nil : value forKeyPath:key];
    }
    objc_setAssociatedObject(view, WXTelegramViewStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, WXTelegramTableKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *child in view.subviews) {
        WXRestoreViewTree(child);
    }
}

// Height hooks are installed on the actual chat delegate class and gated by
// the specific table. Other tables using that delegate keep their own height.
static void WXPrepareMessageTable(UITableView *table) {
    BOOL first = ![objc_getAssociatedObject(table, WXTelegramTableKey) boolValue];
    objc_setAssociatedObject(table, WXTelegramTableKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    id delegate = table.delegate;
    Class cls = [delegate class];
    SEL selector = @selector(tableView:heightForRowAtIndexPath:);
    Method method = class_getInstanceMethod(cls, selector);
    if (method == NULL) {
        return; // Automatic dimension / collection layouts require device evidence.
    }
    if (first) {
        __weak UITableView *weakTable = table;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakTable reloadData];
        });
    }
    static NSMutableSet<NSString *> *hookedClasses;
    if (hookedClasses == nil) {
        hookedClasses = [NSMutableSet set];
    }
    NSString *name = NSStringFromClass(cls);
    if ([hookedClasses containsObject:name]) {
        return;
    }
    // An inherited hook must not reserve the footer a second time.
    for (Class parent = class_getSuperclass(cls); parent != Nil; parent = class_getSuperclass(parent)) {
        if ([hookedClasses containsObject:NSStringFromClass(parent)] &&
            method_getImplementation(method) == class_getMethodImplementation(parent, selector)) {
            return;
        }
    }
    CGFloat (*original)(id, SEL, UITableView *, NSIndexPath *) = (void *)method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^CGFloat(id object, UITableView *messageTable, NSIndexPath *indexPath) {
        BOOL outermost = WXTelegramHeightDepth == 0;
        WXTelegramHeightDepth++;
        CGFloat height;
        @try {
            height = original(object, selector, messageTable, indexPath);
        } @finally {
            WXTelegramHeightDepth--;
        }
        if (outermost && WXTelegramChatStyleEnabled() && WXMessageBubbleInfoEnabled() &&
            [objc_getAssociatedObject(messageTable, WXTelegramTableKey) boolValue] && height >= 40.0) {
            return height + 20.0;
        }
        return height;
    });
    WXSwizzleInstanceMethod(cls, selector, replacement, NULL);
    [hookedClasses addObject:name];
    WXLog(@"Telegram message row footer installed: %@", name);
}

static void WXStyleInputTree(UIView *view, BOOL insideInput, BOOL dark) {
    NSString *name = NSStringFromClass(view.class).lowercaseString;
    BOOL isInput = [name containsString:@"inputtool"] || [name containsString:@"chatinput"];
    BOOL input = insideInput || isInput;
    UIColor *blue = WXColorFromHex(@"#007AFF");
    if ([view isKindOfClass:[UITableView class]]) {
        if (!input && CGRectGetHeight(view.bounds) > 200.0) {
            WXPrepareMessageTable((UITableView *)view);
        }
        return; // Cell styling has its own reuse-aware hook.
    }
    if (isInput) {
        WXSetProperty(view, @"backgroundColor", dark ? WXColorFromHex(@"#18222D") : WXColorFromHex(@"#F6F6F6"));
        WXSetProperty(view, @"tintColor", blue);
    }
    if (input && [view isKindOfClass:[UITextView class]]) {
        WXSetProperty(view, @"backgroundColor", dark ? WXColorFromHex(@"#253341") : [UIColor whiteColor]);
        WXSetProperty(view, @"layer.cornerRadius", @18.0);
        WXSetProperty(view, @"layer.borderWidth", @0.5);
        WXSetProperty(view, @"layer.borderColor", (__bridge id)(dark ? WXColorFromHex(@"#344454") : WXColorFromHex(@"#DCDCDC")).CGColor);
        WXSetProperty(view, @"tintColor", blue);
    }
    for (UIView *child in view.subviews) {
        WXStyleInputTree(child, input, dark);
    }
}

void WXApplyTelegramChatStyle(UIViewController *controller) {
    if (controller == nil || !controller.isViewLoaded) {
        return;
    }
    UINavigationItem *item = controller.navigationItem;
    NSDictionary *saved = objc_getAssociatedObject(controller, WXTelegramNavigationStateKey);
    if (!WXTelegramChatStyleEnabled()) {
        WXRestoreViewTree(controller.view);
        if (saved != nil) {
            item.standardAppearance = saved[@"standard"] == [NSNull null] ? nil : saved[@"standard"];
            item.scrollEdgeAppearance = saved[@"scroll"] == [NSNull null] ? nil : saved[@"scroll"];
            item.compactAppearance = saved[@"compact"] == [NSNull null] ? nil : saved[@"compact"];
            item.compactScrollEdgeAppearance = saved[@"compactScroll"] == [NSNull null] ? nil : saved[@"compactScroll"];
            objc_setAssociatedObject(controller, WXTelegramNavigationStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(controller, WXTelegramAppearanceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    BOOL dark = controller.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    WXSetProperty(controller.view, @"backgroundColor", dark ? WXColorFromHex(@"#0E1621") : WXColorFromHex(@"#D6E2D5"));
    if (saved == nil) {
        objc_setAssociatedObject(controller, WXTelegramNavigationStateKey,
                                 @{ @"standard": item.standardAppearance ?: [NSNull null],
                                    @"scroll": item.scrollEdgeAppearance ?: [NSNull null],
                                    @"compact": item.compactAppearance ?: [NSNull null],
                                    @"compactScroll": item.compactScrollEdgeAppearance ?: [NSNull null] },
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSNumber *appliedDark = objc_getAssociatedObject(controller, WXTelegramAppearanceKey);
    if (appliedDark != nil && appliedDark.boolValue == dark) {
        WXStyleInputTree(controller.view, NO, dark);
        return;
    }
    objc_setAssociatedObject(controller, WXTelegramAppearanceKey, @(dark), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithDefaultBackground];
    appearance.backgroundColor = dark ? WXColorFromHex(@"#18222D") : [UIColor colorWithWhite:1.0 alpha:0.94];
    appearance.titleTextAttributes = @{NSForegroundColorAttributeName: dark ? [UIColor whiteColor] : [UIColor blackColor],
                                       NSFontAttributeName: [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold]};
    UIBarButtonItemAppearance *buttons = [[UIBarButtonItemAppearance alloc] init];
    buttons.normal.titleTextAttributes = @{NSForegroundColorAttributeName: WXColorFromHex(@"#007AFF")};
    appearance.buttonAppearance = buttons;
    appearance.backButtonAppearance = buttons;
    item.standardAppearance = appearance;
    item.scrollEdgeAppearance = appearance;
    item.compactAppearance = appearance;
    item.compactScrollEdgeAppearance = appearance;
    WXStyleInputTree(controller.view, NO, dark);
}

void WXApplyTelegramCellStyle(UIView *cellView, BOOL sender) {
    if (!WXTelegramChatStyleEnabled()) {
        WXRestoreViewTree(cellView);
        return;
    }
    // Preserve avatar hit targets and message menus. Only round native avatars.
    for (UIView *view in cellView.subviews) {
        NSString *name = NSStringFromClass(view.class).lowercaseString;
        if ([name containsString:@"avatar"] || [name containsString:@"headimage"]) {
            WXSetProperty(view, @"layer.cornerRadius", @(MIN(view.bounds.size.width, view.bounds.size.height) * 0.5));
            WXSetProperty(view, @"clipsToBounds", @YES);
        }
    }
    NSString *name = NSStringFromClass(cellView.class).lowercaseString;
    if ([name containsString:@"timemessage"] || [name containsString:@"datemessage"] ||
        [name containsString:@"messagetime"] || [name containsString:@"chattime"]) {
        BOOL dark = cellView.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
        for (UIView *view in cellView.subviews) {
            if ([view isKindOfClass:[UILabel class]]) {
                WXSetProperty(view, @"backgroundColor", [UIColor colorWithWhite:dark ? 0.0 : 0.25 alpha:0.25]);
                WXSetProperty(view, @"textColor", [UIColor whiteColor]);
                WXSetProperty(view, @"layer.cornerRadius", @10.0);
                WXSetProperty(view, @"clipsToBounds", @YES);
            }
        }
    }
}
