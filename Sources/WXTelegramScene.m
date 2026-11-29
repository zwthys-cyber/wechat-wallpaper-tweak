#import "WXTelegramScene.h"
#import "WXCommon.h"
#import "WXMessageBubbleHook.h"

static NSString * const WXSceneKey = @"WXChatWallpaper.telegramMessageScene";
static const void *WXSceneChangesKey = &WXSceneChangesKey;
static const void *WXInputBarMarkedKey = &WXInputBarMarkedKey;
static const NSInteger WXInputBackdropTag = 0x57584942;

@interface WXSceneProperty : NSObject
@property (nonatomic, weak) id target;
@property (nonatomic, copy) NSString *key;
@property (nonatomic, strong) id value;
@end
@implementation WXSceneProperty
@end

BOOL WXTelegramSceneEnabled(void) {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:WXSceneKey];
    return value == nil || [value boolValue];
}
void WXSetTelegramSceneEnabled(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:WXSceneKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:WXMessageBubbleSettingsDidChangeNotification object:nil];
}
static void WXRememberSceneProperty(id owner, id target, NSString *key) {
    NSMutableArray<WXSceneProperty *> *changes = objc_getAssociatedObject(owner, WXSceneChangesKey);
    if (changes == nil) {
        changes = [NSMutableArray array];
        objc_setAssociatedObject(owner, WXSceneChangesKey, changes, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (WXSceneProperty *change in changes) {
        if (change.target == target && [change.key isEqualToString:key]) {
            return;
        }
    }
    WXSceneProperty *change = [[WXSceneProperty alloc] init];
    change.target = target;
    change.key = key;
    change.value = [target valueForKeyPath:key] ?: [NSNull null];
    [changes addObject:change];
}
static void WXSetSceneProperty(id owner, id target, NSString *key, id value) {
    WXRememberSceneProperty(owner, target, key);
    id current = [target valueForKeyPath:key];
    if (current != value && ![current isEqual:value]) {
        [target setValue:value forKeyPath:key];
    }
}
static BOOL WXRestoreSceneProperties(id owner) {
    NSArray<WXSceneProperty *> *changes = objc_getAssociatedObject(owner, WXSceneChangesKey);
    for (WXSceneProperty *change in changes.reverseObjectEnumerator) {
        [change.target setValue:change.value == [NSNull null] ? nil : change.value forKeyPath:change.key];
    }
    objc_setAssociatedObject(owner, WXSceneChangesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return changes.count > 0;
}
static id WXSceneObject(id object, NSString *selectorName) {
    SEL selector = NSSelectorFromString(selectorName);
    return [object respondsToSelector:selector] ? ((id (*)(id, SEL))objc_msgSend)(object, selector) : nil;
}

BOOL WXRestoreTelegramMessageScene(id cell) {
    return WXRestoreSceneProperties(WXSceneObject(cell, @"cellView"));
}
BOOL WXApplyTelegramMessageScene(id cell, id suppliedModel) {
    if (!WXTelegramSceneEnabled()) {
        return NO;
    }
    UIView *root = WXSceneObject(cell, @"cellView");
    Class textClass = NSClassFromString(@"TextMessageCellView");
    if (textClass == Nil || ![root isKindOfClass:textClass]) {
        return NO;
    }
    id model = suppliedModel ?: WXSceneObject(cell, @"viewModel");
    if (model == nil) {
        @try { model = [cell valueForKey:@"viewModel"]; } @catch (__unused NSException *exception) {}
    }
    id message = WXSceneObject(model, @"messageWrap");
    // Only change the avatar gutter for verified personal chats. Group sender
    // labels, media cards, transfers and other message containers stay native.
    BOOL personal = NO;
    @try {
        NSString *from = [message valueForKey:@"m_nsFromUsr"];
        NSString *to = [message valueForKey:@"m_nsToUsr"];
        personal = [from isKindOfClass:[NSString class]] && [to isKindOfClass:[NSString class]] &&
                   from.length > 0 && to.length > 0 &&
                   ![from hasSuffix:@"@chatroom"] && ![to hasSuffix:@"@chatroom"];
    } @catch (__unused NSException *exception) {}
    UIView *background = WXSceneObject(root, @"getBgImageView");
    if (![background isKindOfClass:[UIView class]]) {
        return NO;
    }
    UIView *body = background.superview;
    if (!personal || body == root || body.superview != root || root.bounds.size.width < 200.0) {
        static NSUInteger skipped = 0;
        if (skipped++ < 6) {
            WXLog(@"Telegram 排列跳过: model=%@ message=%@ personal=%d directBody=%d rootWidth=%.0f",
                  model ? NSStringFromClass([model class]) : @"nil", message ? NSStringFromClass([message class]) : @"nil",
                  personal, body.superview == root, root.bounds.size.width);
        }
        return NO;
    }
    SEL senderSelector = NSSelectorFromString(@"isSender");
    if (![model respondsToSelector:senderSelector]) {
        return NO;
    }
    BOOL outgoing = ((BOOL (*)(id, SEL))objc_msgSend)(model, senderSelector);
    CGRect frame = body.frame;
    frame.origin.x = outgoing ? root.bounds.size.width - 12.0 - frame.size.width : 12.0;
    // Snapshot the image as well: the existing timestamp hook can resize it
    // later in this layout pass. Restore both before native layout/reuse.
    for (UIView *child in body.subviews) {
        WXRememberSceneProperty(root, child, @"frame");
    }
    WXSetSceneProperty(root, body, @"frame", [NSValue valueWithCGRect:frame]);
    Class quoteClass = NSClassFromString(@"MMInputMsgReferView");
    for (UIView *view in root.subviews) {
        if (quoteClass != Nil && [view isKindOfClass:quoteClass] && !view.hidden) {
            CGRect quoteFrame = view.frame;
            quoteFrame.origin.x = outgoing ? CGRectGetMaxX(frame) - quoteFrame.size.width : frame.origin.x;
            if (quoteFrame.origin.x < 4.0 || CGRectGetMaxX(quoteFrame) > root.bounds.size.width - 4.0) {
                continue;
            }
            WXSetSceneProperty(root, view, @"frame", [NSValue valueWithCGRect:quoteFrame]);
            BOOL dark = root.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
            UIColor *fill = dark ? WXColorFromHex(@"#202A30") : WXColorFromHex(@"#EBF0EB");
            WXSetSceneProperty(root, view, @"backgroundColor", fill);
            WXSetSceneProperty(root, view, @"layer.cornerRadius", @8.0);
            WXSetSceneProperty(root, view, @"clipsToBounds", @YES);
            // The device logs show two full-size plain UIView background layers.
            // Clear only those decorations, leaving RichTextView and gestures.
            for (UIView *decoration in view.subviews) {
                if (decoration.class == [UIView class] && CGRectEqualToRect(decoration.frame, view.bounds)) {
                    WXSetSceneProperty(root, decoration, @"backgroundColor", [UIColor clearColor]);
                }
            }
        }
    }
    Class avatarClass = NSClassFromString(@"MMHeadImageView");
    for (UIView *view in root.subviews) {
        if (avatarClass != Nil && [view isKindOfClass:avatarClass]) {
            WXSetSceneProperty(root, view, @"hidden", @YES);
        }
    }
    static NSUInteger loggedMessages = 0;
    if (loggedMessages++ < 6) {
        WXLog(@"Telegram 私聊排列: outgoing=%d body=%@ (no message contents)", outgoing, WXGeometryDescription(body.frame));
    }
    return YES;
}

@interface WXInputSceneBackdrop : UIView
@end
@implementation WXInputSceneBackdrop
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
    }
    return self;
}
- (void)drawRect:(CGRect)rect {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    UIColor *fill = dark ? [UIColor colorWithRed:0.13 green:0.20 blue:0.24 alpha:0.96]
                         : [UIColor colorWithRed:0.96 green:1.0 blue:0.92 alpha:0.96];
    [fill setFill];
    CGFloat diameter = MIN(40.0, self.bounds.size.height - 6.0);
    CGFloat y = (self.bounds.size.height - diameter) * 0.5;
    CGFloat width = self.bounds.size.width;
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(4.0, y, diameter, diameter)] fill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(width - diameter - 4.0, y, diameter, diameter)] fill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(50.0, y, MAX(0.0, width - 100.0), diameter)
                              cornerRadius:diameter * 0.5] fill];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsDisplay];
}
@end

static void WXClearInputBackgrounds(UIView *owner, UIView *view, NSUInteger depth) {
    if (depth > 3 || [view isKindOfClass:[WXInputSceneBackdrop class]]) {
        return;
    }
    if ([view isKindOfClass:[UIVisualEffectView class]]) {
        WXSetSceneProperty(owner, view, @"alpha", @0.0);
        return;
    }
    if (view != owner && view.bounds.size.height <= 1.0 && view.bounds.size.width > 200.0) {
        WXSetSceneProperty(owner, view, @"alpha", @0.0);
        return;
    }
    for (UIView *child in view.subviews) {
        WXClearInputBackgrounds(owner, child, depth + 1);
    }
}
static UIView *WXFindInputField(UIView *view, UIView *bar) {
    // Choose the outer field wrapper, never an internal UITextView or a
    // recording button. Keep native editing and all targets in place.
    CGRect rect = [view convertRect:view.bounds toView:bar];
    if (view != bar && !view.hidden && ![view isKindOfClass:[UIImageView class]] &&
        ![view isKindOfClass:[UIControl class]] && ![view isKindOfClass:[UITextView class]] &&
        rect.size.width > bar.bounds.size.width * 0.4 && rect.size.width < bar.bounds.size.width - 60.0 &&
        rect.size.height >= 30.0 && rect.size.height <= 52.0 && CGRectContainsRect(bar.bounds, rect)) {
        return view;
    }
    for (UIView *child in view.subviews) {
        UIView *field = WXFindInputField(child, bar);
        if (field != nil) {
            return field;
        }
    }
    return nil;
}
static void WXClearFieldDecoration(UIView *owner, UIView *view, UIView *field, NSUInteger depth) {
    if (depth > 5 || view.hidden) {
        return;
    }
    CGRect rect = [view convertRect:view.bounds toView:field];
    if ([view isKindOfClass:[UIImageView class]] && rect.size.width >= field.bounds.size.width * 0.9 &&
        rect.size.height >= field.bounds.size.height * 0.8) {
        WXSetSceneProperty(owner, view, @"alpha", @0.0);
        return;
    }
    if (view.bounds.size.width >= field.bounds.size.width * 0.8) {
        WXSetSceneProperty(owner, view, @"backgroundColor", [UIColor clearColor]);
    }
    if ([view isKindOfClass:[UITextView class]]) {
        return; // Preserve any user-provided attachment content in the editor.
    }
    for (UIView *child in view.subviews) {
        WXClearFieldDecoration(owner, child, field, depth + 1);
    }
}

static void WXStyleInputContainer(UIView *container) {
    if (!WXTelegramSceneEnabled()) {
        return;
    }
    // Logs confirm MMInputToolView is full screen. Only the actual 87pt
    // bottom container may be styled; reject larger or unrecognized layouts.
    if (container.bounds.size.height > 220.0 || container.bounds.size.width < 200.0) {
        return;
    }
    Class barClass = NSClassFromString(@"InputToolViewBar");
    UIView *bar = nil;
    for (UIView *view in container.subviews) {
        if (barClass != Nil && [view isKindOfClass:barClass]) {
            bar = view;
            break;
        }
    }
    if (bar == nil || bar.bounds.size.height > 100.0 || bar.bounds.size.height < 35.0) {
        return;
    }
    static BOOL loggedInput = NO;
    if (!loggedInput) {
        loggedInput = YES;
        WXLog(@"Telegram 悬浮输入栏: container=%@ bar=%@; full-screen parent unchanged", WXGeometryDescription(container.frame), WXGeometryDescription(bar.frame));
    }
    WXSetSceneProperty(container, container, @"backgroundColor", [UIColor clearColor]);
    WXSetSceneProperty(container, bar, @"backgroundColor", [UIColor clearColor]);
    WXClearInputBackgrounds(container, container, 0);
    WXInputSceneBackdrop *backdrop = (id)[bar viewWithTag:WXInputBackdropTag];
    if (backdrop == nil) {
        backdrop = [[WXInputSceneBackdrop alloc] initWithFrame:bar.bounds];
        backdrop.tag = WXInputBackdropTag;
        [bar insertSubview:backdrop atIndex:0];
    }
    backdrop.frame = bar.bounds;
    backdrop.hidden = NO;
    [backdrop setNeedsDisplay];
    UIView *field = WXFindInputField(bar, bar);
    if (field != nil) {
        WXClearFieldDecoration(container, field, field, 0);
        WXSetSceneProperty(container, field, @"backgroundColor", [UIColor clearColor]);
        WXSetSceneProperty(container, field, @"layer.cornerRadius", @(MIN(22.0, field.bounds.size.height * 0.5)));
        WXSetSceneProperty(container, field, @"clipsToBounds", @YES);
    }
}
static void WXInstallInputContainerLayout(void) {
    static BOOL installed = NO;
    Class cls = NSClassFromString(@"InputToolContainerView");
    if (installed || cls == Nil) {
        return;
    }
    SEL selector = @selector(layoutSubviews);
    Method method = class_getInstanceMethod(cls, selector);
    if (method == NULL) {
        return;
    }
    void (*original)(id, SEL) = (void *)method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(UIView *view) {
        BOOL marked = [objc_getAssociatedObject(view, WXInputBarMarkedKey) boolValue];
        if (marked) {
            @try { WXRestoreSceneProperties(view); } @catch (NSException *exception) { WXLogException(exception, @"restore input scene"); }
        }
        original(view, selector);
        if (marked) {
            @try {
                UIView *backdrop = [view viewWithTag:WXInputBackdropTag];
                backdrop.hidden = YES;
                WXStyleInputContainer(view);
            } @catch (NSException *exception) { WXLogException(exception, @"input scene layout"); }
        }
    });
    installed = WXSwizzleInstanceMethod(cls, selector, replacement, NULL);
}
static void WXFindAndStyleInput(UIView *view, NSUInteger depth) {
    if (depth > 5) {
        return;
    }
    if ([view isKindOfClass:[UITableView class]] || [view isKindOfClass:[UICollectionView class]]) {
        return;
    }
    Class cls = NSClassFromString(@"InputToolContainerView");
    if (cls != Nil && [view isKindOfClass:cls]) {
        objc_setAssociatedObject(view, WXInputBarMarkedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        WXRestoreSceneProperties(view);
        UIView *backdrop = [view viewWithTag:WXInputBackdropTag];
        backdrop.hidden = YES;
        WXStyleInputContainer(view);
        [view setNeedsLayout];
        return;
    }
    for (UIView *child in view.subviews) {
        WXFindAndStyleInput(child, depth + 1);
    }
}
void WXApplyTelegramInputScene(UIViewController *controller) {
    if (!controller.isViewLoaded) {
        return;
    }
    WXInstallInputContainerLayout();
    WXFindAndStyleInput(controller.view, 0);
}
