#import "WXMessageTypography.h"
#import "WXMessageReadability.h"
#import "WXCommon.h"
#import "WXMessageBubbleHook.h"
#import "WXWallpaperConfig.h"
#import "WXTelegramScene.h"

static NSString * const WXReadabilityKey = @"WXChatWallpaper.messageReadability";
static const void *WXReadabilityStateKey = &WXReadabilityStateKey;
static const void *WXDateBackdropKey = &WXDateBackdropKey;
static const void *WXDateNativeAlphaKey = &WXDateNativeAlphaKey;
static const NSInteger WXDateCapsuleTag = 0x57584443;

typedef NS_ENUM(NSInteger, WXReadabilityRole) {
    WXReadabilityRoleNone,
    WXReadabilityRoleService,
    WXReadabilityRoleQuote,
};

BOOL WXMessageReadabilityEnabled(void) {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:WXReadabilityKey];
    return value == nil || [value boolValue];
}

void WXSetMessageReadabilityEnabled(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:WXReadabilityKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:WXMessageBubbleSettingsDidChangeNotification object:nil];
}

static UIView *WXReadabilityCellView(id cell) {
    SEL selector = NSSelectorFromString(@"cellView");
    if (![cell respondsToSelector:selector]) {
        return nil;
    }
    id view = ((id (*)(id, SEL))objc_msgSend)(cell, selector);
    return [view isKindOfClass:[UIView class]] ? view : nil;
}

static void WXRestoreLabel(UILabel *label) {
    UIView *dateBackdrop = objc_getAssociatedObject(label, WXDateBackdropKey);
    dateBackdrop.hidden = YES;
    NSDictionary *state = objc_getAssociatedObject(label, WXReadabilityStateKey);
    if (state == nil) {
        return;
    }
    NSAttributedString *applied = state[@"applied"];
    // Native content may have changed during reuse. Restore attributed runs
    // only when the label still contains the exact output we applied.
    BOOL restoreAttributed = applied != nil && [label.attributedText isEqualToAttributedString:applied];
    id original = state[@"attributed"];
    label.textColor = state[@"color"];
    label.font = state[@"font"];
    id shadow = state[@"shadow"];
    label.shadowColor = shadow == [NSNull null] ? nil : shadow;
    label.shadowOffset = [state[@"offset"] CGSizeValue];
    // UIKit's font/color setters can rewrite attributed runs. Restore those
    // runs last so mixed fonts, original shadows and links remain exact.
    if (restoreAttributed) {
        label.attributedText = original == [NSNull null] ? nil : original;
    }
    objc_setAssociatedObject(label, WXReadabilityStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL WXIsServiceView(UIView *view) {
    NSArray *names = @[@"TimeMessageCellView", @"ChatTimeCellView", @"TimeCellView",
                       @"MessageTimeCellView", @"SysMessageCellView", @"SystemMessageCellView",
                       @"SysMsgCellView", @"ChatSysMessageCellView", @"PatMessageCellView",
                       @"AppPatMessageCellView"];
    for (NSString *name in names) {
        Class cls = NSClassFromString(name);
        if (cls != Nil && [view isKindOfClass:cls]) {
            return YES;
        }
    }
    return NO;
}

static BOOL WXIsQuoteView(UIView *view) {
    NSString *name = NSStringFromClass(view.class).lowercaseString;
    NSArray *parts = @[@"refermessageview", @"refermsgview", @"refercontentview",
                       @"quotemessageview", @"quotecontentview", @"quotedmessageview",
                       @"replycontentview", @"mminputmsgreferview"];
    for (NSString *part in parts) {
        if ([name containsString:part]) {
            return YES;
        }
    }
    return NO;
}

static BOOL WXIsDateRoot(UIView *root) {
    Class cls = NSClassFromString(@"ChatTimeCellView");
    return cls != Nil && [root isKindOfClass:cls];
}
static void WXCollectDateLabels(UIView *view, NSMutableArray<UILabel *> *labels, NSUInteger depth) {
    if (depth > 7 || view.tag == WXDateCapsuleTag) {
        return;
    }
    if ([view isKindOfClass:[UILabel class]]) {
        [labels addObject:(UILabel *)view];
    }
    for (UIView *child in view.subviews) {
        WXCollectDateLabels(child, labels, depth + 1);
    }
}
static void WXRestoreDateOverlay(UIView *root) {
    UILabel *capsule = objc_getAssociatedObject(root, WXDateBackdropKey);
    capsule.hidden = YES;
    NSMutableArray *labels = [NSMutableArray array];
    WXCollectDateLabels(root, labels, 0);
    for (UILabel *label in labels) {
        NSNumber *alpha = objc_getAssociatedObject(label, WXDateNativeAlphaKey);
        if (alpha != nil) {
            label.alpha = alpha.doubleValue;
            objc_setAssociatedObject(label, WXDateNativeAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}
static BOOL WXUpdateDateOverlay(UIView *root) {
    WXRestoreDateOverlay(root);
    if (!WXTelegramSceneEnabled() || !WXMessageReadabilityEnabled()) {
        return NO;
    }
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    WXCollectDateLabels(root, labels, 0);
    NSString *text = nil;
    for (UILabel *label in labels) {
        if (!label.hidden && label.alpha > 0.01 && label.text.length > text.length) {
            text = label.text;
        }
    }
    if (text.length == 0 || root.bounds.size.width < 60.0 || root.bounds.size.height < 16.0) {
        return NO;
    }
    UILabel *capsule = objc_getAssociatedObject(root, WXDateBackdropKey);
    if (capsule == nil) {
        capsule = [[UILabel alloc] initWithFrame:CGRectZero];
        capsule.tag = WXDateCapsuleTag;
        capsule.userInteractionEnabled = NO;
        capsule.isAccessibilityElement = YES; // The native labels are visually suppressed.
        capsule.numberOfLines = 1;
        capsule.textAlignment = NSTextAlignmentCenter;
        capsule.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
        capsule.textColor = [UIColor whiteColor];
        capsule.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.55];
        capsule.clipsToBounds = YES;
        capsule.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                                   UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
        objc_setAssociatedObject(root, WXDateBackdropKey, capsule, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [root addSubview:capsule];
    }
    // Native time rows repeat the hour already shown inside each bubble.
    // Strip only a trailing clock, retaining localized calendar/day wording.
    NSRegularExpression *clock = [NSRegularExpression regularExpressionWithPattern:@"\\s+\\d{1,2}:\\d{2}(?::\\d{2})?$" options:0 error:NULL];
    NSString *dateText = [clock stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@""];
    capsule.text = dateText.length > 0 ? dateText : text;
    CGSize size = [capsule sizeThatFits:CGSizeMake(root.bounds.size.width - 24.0, CGFLOAT_MAX)];
    size.width = MIN(root.bounds.size.width - 16.0, ceil(size.width) + 16.0);
    size.height = MIN(root.bounds.size.height, ceil(capsule.font.lineHeight) + 8.0);
    capsule.frame = CGRectMake(CGRectGetMidX(root.bounds) - size.width * 0.5,
                               CGRectGetMidY(root.bounds) - size.height * 0.5, size.width, size.height);
    capsule.layer.cornerRadius = size.height * 0.5;
    capsule.hidden = NO;
    for (UILabel *label in labels) {
        objc_setAssociatedObject(label, WXDateNativeAlphaKey, @(label.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        label.alpha = 0.0;
    }
    [root bringSubviewToFront:capsule];
    return YES;
}
static void WXInstallDateLayoutHook(void) {
    static BOOL installed = NO;
    Class cls = NSClassFromString(@"ChatTimeCellView");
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
        @try { WXRestoreDateOverlay(view); } @catch (NSException *exception) { WXLogException(exception, @"restore date overlay"); }
        original(view, selector);
        @try { WXUpdateDateOverlay(view); } @catch (NSException *exception) { WXLogException(exception, @"layout date overlay"); }
    });
    installed = WXSwizzleInstanceMethod(cls, selector, replacement, NULL);
}

static void WXStyleReadableLabel(UILabel *label, WXReadabilityRole role) {
    if (label.hidden || label.alpha < 0.01 || label.text.length == 0) {
        return;
    }
    NSMutableDictionary *state = [@{ @"font": label.font, @"color": label.textColor ?: [UIColor blackColor],
                                     @"shadow": label.shadowColor ?: [NSNull null],
                                     @"offset": [NSValue valueWithCGSize:label.shadowOffset],
                                     @"attributed": label.attributedText ?: [NSNull null] } mutableCopy];
    BOOL dateLabel = NO;
    Class dateClass = NSClassFromString(@"ChatTimeCellView");
    for (UIView *parent = label.superview; parent != nil; parent = parent.superview) {
        if (dateClass != Nil && [parent isKindOfClass:dateClass]) {
            dateLabel = WXTelegramSceneEnabled();
            break;
        }
        if ([parent isKindOfClass:[UITableViewCell class]]) {
            break;
        }
    }
    UIColor *foreground = role == WXReadabilityRoleQuote ? [UIColor labelColor] : [UIColor whiteColor];
    BOOL quote = role == WXReadabilityRoleQuote;
    UIColor *shadowColor = quote ? [UIColor clearColor] : [UIColor colorWithWhite:0.0 alpha:0.85];
    CGFloat quoteSize = WXMessageFontSize() == 0.0 ? label.font.pointSize : MAX(12.0, WXMessageFontSize() - 2.0);
    if (quote) { label.font = [UIFont fontWithDescriptor:label.font.fontDescriptor size:MIN(label.font.pointSize, quoteSize)]; }
    NSAttributedString *original = label.attributedText;
    if (original.length > 0) {
        NSMutableAttributedString *styled = [original mutableCopy];
        if (dateLabel) {
            UIFont *font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
            label.font = font;
            [styled addAttribute:NSFontAttributeName value:font range:NSMakeRange(0, styled.length)];
        }
        NSShadow *shadow = [[NSShadow alloc] init];
        shadow.shadowColor = shadowColor;
        shadow.shadowOffset = CGSizeMake(0.0, 1.0);
        shadow.shadowBlurRadius = 2.0;
        [styled addAttribute:NSShadowAttributeName value:shadow range:NSMakeRange(0, styled.length)];
        // Preserve explicit link colors and all non-color attributes in
        // system and quote messages, including fonts and attachments.
        [original enumerateAttributesInRange:NSMakeRange(0, original.length) options:0 usingBlock:^(NSDictionary *attributes, NSRange range, BOOL *stop) {
            UIFont *runFont = attributes[NSFontAttributeName];
            if (quote && [runFont isKindOfClass:[UIFont class]]) {
                [styled addAttribute:NSFontAttributeName value:[UIFont fontWithDescriptor:runFont.fontDescriptor size:MIN(runFont.pointSize, quoteSize)] range:range];
            }
            if (attributes[NSLinkAttributeName] == nil) {
                [styled addAttribute:NSForegroundColorAttributeName value:foreground range:range];
            }
        }];
        state[@"applied"] = [styled copy];
        label.attributedText = styled;
    } else {
        if (dateLabel) {
            label.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
        }
        label.textColor = foreground;
        label.shadowColor = shadowColor;
        label.shadowOffset = CGSizeMake(0.0, 1.0);
    }
    objc_setAssociatedObject(label, WXReadabilityStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

}

static NSUInteger WXVisitReadability(UIView *view, UIView *root, WXReadabilityRole inheritedRole, BOOL enabled, BOOL applyQuotes, NSUInteger depth) {
    if (view == nil || depth > 12 || view.tag == WXDateCapsuleTag) {
        return 0;
    }
    NSUInteger matchedLabels = 0;
    WXReadabilityRole role = inheritedRole;
    if (WXIsServiceView(view)) {
        role = WXReadabilityRoleService;
    } else if (view != root && WXIsQuoteView(view)) {
        role = WXReadabilityRoleQuote;
    }
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *label = (UILabel *)view;
        WXRestoreLabel(label);
        BOOL quoteEnabled = applyQuotes && role == WXReadabilityRoleQuote && WXMessageReadabilityEnabled() && WXTelegramSceneEnabled();
        if ((enabled && role != WXReadabilityRoleNone) || quoteEnabled) {
            WXStyleReadableLabel(label, role);
            matchedLabels++;
        }
    }
    for (UIView *child in view.subviews) {
        matchedLabels += WXVisitReadability(child, root, role, enabled, applyQuotes, depth + 1);
    }
    return matchedLabels;
}

static void WXAppendReadabilityTree(UIView *view, NSUInteger depth, NSUInteger *remaining,
                                    NSMutableString *shape, NSMutableString *details) {
    if (depth > 7 || *remaining == 0) {
        return;
    }
    (*remaining)--;
    NSString *name = NSStringFromClass(view.class);
    [shape appendFormat:@"%lu:%@;", (unsigned long)depth, name];
    NSString *indent = [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0];
    [details appendFormat:@"%@%@ %@ hidden=%d alpha=%.2f UILabel=%d textColorProperty=%d\n",
        indent, name, WXGeometryDescription(view.frame), view.hidden, view.alpha,
        [view isKindOfClass:[UILabel class]],
        [view respondsToSelector:@selector(textColor)] && [view respondsToSelector:@selector(setTextColor:)]];
    for (UIView *child in view.subviews) {
        WXAppendReadabilityTree(child, depth + 1, remaining, shape, details);
    }
}

static void WXLogReadabilityTree(UIView *root) {
    static NSMutableSet<NSString *> *loggedShapes;
    if (loggedShapes == nil) {
        loggedShapes = [NSMutableSet set];
    }
    // Different quote and service layouts may share the same root class.
    // Capture up to 12 distinct class trees per process, not just the first
    // TextMessageCellView. Only class names and display metrics are logged.
    if (loggedShapes.count >= 12) {
        return;
    }
    NSMutableString *shape = [NSMutableString string];
    NSMutableString *details = [NSMutableString string];
    NSUInteger remaining = 64;
    WXAppendReadabilityTree(root, 0, &remaining, shape, details);
    if (![loggedShapes containsObject:shape]) {
        [loggedShapes addObject:[shape copy]];
        WXLog(@"壁纸文字视图结构（不含消息内容）:\n%@", details);
    }
}

void WXApplyMessageReadability(id cell) {
    UIView *root = WXReadabilityCellView(cell);
    WXWallpaperConfig *config = [WXWallpaperConfig sharedConfig];
    BOOL enabled = WXMessageReadabilityEnabled() && config.enabled && config.image != nil;
    if (WXIsDateRoot(root)) {
        WXInstallDateLayoutHook();
        if (WXUpdateDateOverlay(root)) {
            return;
        }
    }
    NSUInteger matched = WXVisitReadability(root, root, WXReadabilityRoleNone, enabled, YES, 0);
    if (enabled && root != nil) {
        WXLogReadabilityTree(root);
        static NSMutableSet<NSString *> *loggedClasses;
        if (loggedClasses == nil) {
            loggedClasses = [NSMutableSet set];
        }
        NSString *name = NSStringFromClass(root.class);
        if (loggedClasses.count < 40 && ![loggedClasses containsObject:name]) {
            [loggedClasses addObject:name];
            WXLog(@"壁纸文字增强: cellView=%@ matchedLabels=%lu (class/metrics only)", name, (unsigned long)matched);
        }
    }
}

void WXRestoreMessageReadability(id cell) {
    UIView *root = WXReadabilityCellView(cell);
    if (WXIsDateRoot(root)) {
        WXRestoreDateOverlay(root);
    }
    WXVisitReadability(root, root, WXReadabilityRoleNone, NO, NO, 0);
}
