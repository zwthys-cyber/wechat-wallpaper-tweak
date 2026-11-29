#import "WXMessageTypography.h"
#import "WXMessageBubbleHook.h"
#import "WXCommon.h"
#import "WXMessageReadability.h"
#import "WXTelegramScene.h"

NSNotificationName const WXMessageBubbleSettingsDidChangeNotification = @"WXMessageBubbleSettingsDidChangeNotification";

@protocol WXMessageCellViewShim <NSObject>
- (id)cellView;
- (id)getBgImageView;
- (id)getRichTextView;
- (id)messageWrap;
- (BOOL)isSender;
- (BOOL)isShowSendFailView;
- (BOOL)isShowSendingView;
- (void)setViewModel:(id)viewModel;
- (UIFont *)contentTextFont;
@end

@protocol WXRichTextViewLayoutShim <NSObject>
- (CGRect)frameOfLastLine;
- (float)getLineHeight;
@end

static NSString * const WXMessageBubbleInfoKey = @"WXChatWallpaper.bubbleInfoEnabled";
static NSString * const WXMessageBubbleStatusModeKey = @"WXChatWallpaper.bubbleStatusMode";
static NSString * const WXMessageBubbleRoundedKey = @"WXChatWallpaper.roundedBubbles";
static const void *WXOriginalBubbleStateKey = &WXOriginalBubbleStateKey;
static const NSInteger WXTimeLabelTag = 0x57585454; // 'WXTT'
static const void *WXViewModelKey = &WXViewModelKey;
static const void *WXNaturalFrameKey = &WXNaturalFrameKey;
static const void *WXNaturalImgFrameKey = &WXNaturalImgFrameKey;
static const void *WXNaturalVMKey = &WXNaturalVMKey;

static void (*WXOriginalSetViewModel)(id, SEL, id) = NULL;
static void (*WXOriginalCellLayoutSubviews)(id, SEL) = NULL;
static BOOL WXMessageBubbleHookDisabled = NO;
static NSInteger WXMessageBubbleDebugLogCount = 0;

#pragma mark - Settings

BOOL WXMessageBubbleInfoEnabled(void) {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:WXMessageBubbleInfoKey];
    return value != nil ? [value boolValue] : YES;
}

void WXSetMessageBubbleInfoEnabled(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:WXMessageBubbleInfoKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    WXLog(@"气泡时间/状态 = %d", enabled);
    [[NSNotificationCenter defaultCenter] postNotificationName:WXMessageBubbleSettingsDidChangeNotification object:nil];
}

WXMessageBubbleStatusMode WXMessageBubbleStatusModeValue(void) {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:WXMessageBubbleStatusModeKey];
    if (value == nil) {
        return WXMessageBubbleStatusModeReplied;
    }
    NSInteger mode = [value integerValue];
    if (mode < WXMessageBubbleStatusModeReal || mode > WXMessageBubbleStatusModeReplied) {
        return WXMessageBubbleStatusModeReplied;
    }
    return (WXMessageBubbleStatusMode)mode;
}

void WXSetMessageBubbleStatusMode(WXMessageBubbleStatusMode mode) {
    [[NSUserDefaults standardUserDefaults] setInteger:mode forKey:WXMessageBubbleStatusModeKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    WXLog(@"气泡状态标识 = %ld", (long)mode);
    [[NSNotificationCenter defaultCenter] postNotificationName:WXMessageBubbleSettingsDidChangeNotification object:nil];
}

BOOL WXMessageBubbleRoundedBubblesEnabled(void) {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:WXMessageBubbleRoundedKey];
    return value != nil ? [value boolValue] : YES;
}

void WXSetMessageBubbleRoundedBubblesEnabled(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:WXMessageBubbleRoundedKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    WXLog(@"圆角气泡 = %d", enabled);
    [[NSNotificationCenter defaultCenter] postNotificationName:WXMessageBubbleSettingsDidChangeNotification object:nil];
}

#pragma mark - Helpers

static UIWindow *WXKeyWindow(void) {
    UIWindow *keyWindow = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow) {
                keyWindow = window;
                break;
            }
        }
        if (keyWindow != nil) {
            break;
        }
    }
    return keyWindow;
}

static void WXCollectTables(UIView *view, NSMutableArray<UITableView *> *tables) {
    if (view == nil) {
        return;
    }
    if ([view isKindOfClass:[UITableView class]]) {
        [tables addObject:(UITableView *)view];
    }
    for (UIView *subview in view.subviews) {
        WXCollectTables(subview, tables);
    }
}

static NSTimeInterval WXMessageTimestamp(id message) {
    NSArray<NSString *> *keys = @[@"m_uiCreateTime", @"m_uiSendTime"];
    for (NSString *key in keys) {
        @try {
            id value = [message valueForKey:key];
            if (value == nil) {
                continue;
            }
            double timestamp = [value doubleValue];
            if (timestamp > 100000000000.0) {
                timestamp /= 1000.0;
            }
            if (timestamp > 0.0) {
                return timestamp;
            }
        } @catch (__unused NSException *exception) {
        }
    }
    return 0.0;
}

static NSString *WXFormatTime(NSTimeInterval timestamp) {
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.dateFormat = @"HH:mm";
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone = [NSTimeZone localTimeZone];
    });
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:timestamp];
    return [formatter stringFromDate:date];
}

typedef NS_ENUM(NSInteger, WXMessageStatus) {
    WXMessageStatusNone = 0,
    WXMessageStatusSending,
    WXMessageStatusSent,
    WXMessageStatusRead,
    WXMessageStatusFailed,
};

static WXMessageStatus WXMessageStatusFor(id viewModel, id message, BOOL sender) {
    if (!sender) {
        return WXMessageStatusNone;
    }
    @try {
        if ([viewModel respondsToSelector:@selector(isShowSendFailView)] && [viewModel isShowSendFailView]) {
            return WXMessageStatusFailed;
        }
        if ([viewModel respondsToSelector:@selector(isShowSendingView)] && [viewModel isShowSendingView]) {
            return WXMessageStatusSending;
        }
    } @catch (__unused NSException *exception) {
    }
    // WeChat exposes no verified peer-read flag for 1:1 text chats, and
    // m_uiStatus == 3 is not confirmed to mean "read". Never fake a double
    // check: a successfully sent message shows a single check.
    return WXMessageStatusSent;
}

#pragma mark - Timestamp style

@interface WXTimestampStyle : NSObject
@property (nonatomic, copy) NSString *time;
@property (nonatomic, assign) WXMessageStatus status;
@property (nonatomic, strong) UIFont *font;
@property (nonatomic, strong) UIColor *color;
@end

@implementation WXTimestampStyle
@end

static WXTimestampStyle *WXMakeTimestampStyle(id viewModel, BOOL dark) {
    id message = nil;
    if ([viewModel respondsToSelector:@selector(messageWrap)]) {
        message = [viewModel messageWrap];
    }
    BOOL sender = NO;
    if ([viewModel respondsToSelector:@selector(isSender)]) {
        sender = [viewModel isSender];
    }
    NSTimeInterval timestamp = message != nil ? WXMessageTimestamp(message) : 0.0;
    if (message == nil || timestamp <= 0.0) {
        return nil;
    }

    WXMessageStatus status = WXMessageStatusFor(viewModel, message, sender);
    NSString *time = WXFormatTime(timestamp);

    UIFont *baseFont = nil;
    if ([viewModel respondsToSelector:@selector(contentTextFont)]) {
        baseFont = [viewModel contentTextFont];
    }
    if (![baseFont isKindOfClass:[UIFont class]]) {
        baseFont = [UIFont systemFontOfSize:17.0];
    }
    CGFloat size = MAX(9.0, MIN(11.0, floor(baseFont.pointSize * 10.0 / 17.0)));
    UIFont *font = [UIFont systemFontOfSize:size weight:UIFontWeightRegular];

    UIColor *color = nil;
    if (sender) {
        color = [UIColor colorWithRed:0.32 green:0.55 blue:0.24 alpha:1.0];
    } else {
        color = dark ? [UIColor colorWithRed:0.72 green:0.72 blue:0.76 alpha:1.0]
                     : [UIColor colorWithRed:0.55 green:0.55 blue:0.58 alpha:1.0];
    }

    WXTimestampStyle *style = [[WXTimestampStyle alloc] init];
    style.time = time;
    style.status = status;
    style.font = font;
    style.color = color;
    return style;
}

#pragma mark - Rich text measurement

static UIView *WXFindRichTextView(UIView *root) {
    if (root == nil) {
        return nil;
    }
    static Class richClass = Nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        richClass = NSClassFromString(@"RichTextView");
    });
    if (richClass != Nil && [root isKindOfClass:richClass]) {
        return root;
    }
    for (UIView *subview in root.subviews) {
        UIView *result = WXFindRichTextView(subview);
        if (result != nil) {
            return result;
        }
    }
    return nil;
}

static CGRect WXLastLineRect(UIView *rich) {
    if ([rich respondsToSelector:@selector(frameOfLastLine)]) {
        @try {
            CGRect rect = [(id<WXRichTextViewLayoutShim>)rich frameOfLastLine];
            if (rect.size.width > 0.5 && rect.size.height > 0.5) {
                return rect;
            }
        } @catch (__unused NSException *exception) {
        }
    }
    return rich.bounds;
}

#pragma mark - Rounded bubble

static NSCache<NSString *, UIImage *> *WXBubbleImageCache(void) {
    static NSCache<NSString *, UIImage *> *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 8;
    });
    return cache;
}

static UIImage *WXBubbleImage(BOOL outgoing, BOOL dark) {
    NSString *key = [NSString stringWithFormat:@"%d-%d", outgoing, dark];
    UIImage *cached = [WXBubbleImageCache() objectForKey:key];
    if (cached != nil) {
        return cached;
    }
    CGSize size = CGSizeMake(80.0, 80.0);
    CGFloat tailWidth = 7.0;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGFloat bodyX = outgoing ? 0.0 : tailWidth;
        CGRect body = CGRectMake(bodyX, 0.0, size.width - tailWidth, size.height);
        UIBezierPath *path = WXBubbleBezierPath(body, outgoing);
        [WXBubbleFillColor(outgoing, dark) setFill];
        [path fill];
    }];
    CGFloat leftCap = outgoing ? 20.0 : 27.0;
    CGFloat rightCap = outgoing ? 27.0 : 20.0;
    UIImage *resizable = [image resizableImageWithCapInsets:UIEdgeInsetsMake(20.0, leftCap, 20.0, rightCap)
                                              resizingMode:UIImageResizingModeStretch];
    [WXBubbleImageCache() setObject:resizable forKey:key];
    return resizable;
}

static void WXApplyRoundedBubbleStyle(UIView *cellView, UIView *bubbleView, BOOL sender) {
    if (![bubbleView isKindOfClass:[UIImageView class]]) {
        return;
    }
    UIImageView *imageView = (UIImageView *)bubbleView;
    Class textClass = NSClassFromString(@"TextMessageCellView");
    BOOL isText = textClass != Nil && [cellView isKindOfClass:textClass];
    NSDictionary *saved = objc_getAssociatedObject(imageView, WXOriginalBubbleStateKey);

    if (!isText) {
        if (saved != nil) {
            objc_setAssociatedObject(imageView, WXOriginalBubbleStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    if (!WXMessageBubbleRoundedBubblesEnabled()) {
        if (saved != nil) {
            id originalImage = saved[@"image"];
            imageView.image = [originalImage isKindOfClass:[UIImage class]] ? originalImage : nil;
            imageView.contentMode = [saved[@"mode"] integerValue];
            objc_setAssociatedObject(imageView, WXOriginalBubbleStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    if (saved == nil) {
        NSMutableDictionary *state = [NSMutableDictionary dictionary];
        state[@"image"] = imageView.image ?: [NSNull null];
        state[@"mode"] = @(imageView.contentMode);
        objc_setAssociatedObject(imageView, WXOriginalBubbleStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    BOOL dark = cellView.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    imageView.image = WXBubbleImage(sender, dark);
    imageView.contentMode = UIViewContentModeScaleToFill;
}

#pragma mark - Timestamp label

static void WXRemoveTimeLabel(UIView *cellView) {
    UIView *label = [cellView viewWithTag:WXTimeLabelTag];
    [label removeFromSuperview];
}

static void WXLogBubbleSkip(id cell, NSString *reason, id viewModel, id cellView, id bubble, double timestamp) {
    if (WXMessageBubbleDebugLogCount >= 10) {
        return;
    }
    WXMessageBubbleDebugLogCount++;
    WXLog(@"时间戳跳过: reason=%@ cell=%@ vm=%@ cellView=%@ bubble=%@ time=%.0f",
          reason,
          NSStringFromClass([cell class]),
          viewModel != nil ? NSStringFromClass([viewModel class]) : @"nil",
          cellView != nil ? NSStringFromClass([cellView class]) : @"nil",
          bubble != nil ? NSStringFromClass([bubble class]) : @"nil",
          timestamp);
}

static void WXApplyTimestampLabel(UIView *cellView, UIView *bubbleView, BOOL sender, id viewModel, WXTimestampStyle *style) {
    if (style == nil) {
        return;
    }

    // Build the full attributed string (time + status) FIRST so the measured
    // size covers the complete content, not just the time string.
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:style.time
                                                                             attributes:@{ NSFontAttributeName: style.font,
                                                                                           NSForegroundColorAttributeName: style.color }];
    if (style.status == WXMessageStatusSent || style.status == WXMessageStatusRead) {
        UIImage *check = WXCheckmarkImage(style.status == WXMessageStatusRead, style.color, style.font.pointSize);
        NSTextAttachment *attachment = [[NSTextAttachment alloc] init];
        attachment.image = check;
        attachment.bounds = CGRectMake(0.0, 0.0, check.size.width, check.size.height);
        [attr appendAttributedString:[[NSAttributedString alloc] initWithString:@" " attributes:@{ NSFontAttributeName: style.font }]];
        [attr appendAttributedString:[NSAttributedString attributedStringWithAttachment:attachment]];
    } else if (style.status == WXMessageStatusFailed || style.status == WXMessageStatusSending) {
        NSString *s = (style.status == WXMessageStatusFailed) ? @"!" : @"…";
        UIColor *sc = (style.status == WXMessageStatusFailed)
            ? [UIColor colorWithRed:0.88 green:0.24 blue:0.20 alpha:1.0]
            : [UIColor colorWithWhite:0.55 alpha:1.0];
        [attr appendAttributedString:[[NSAttributedString alloc] initWithString:[@" " stringByAppendingString:s]
                                                                     attributes:@{ NSFontAttributeName: style.font,
                                                                                   NSForegroundColorAttributeName: sc }]];
    }
    CGRect attrRect = [attr boundingRectWithSize:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)
                                         options:NSStringDrawingUsesLineFragmentOrigin
                                         context:nil];
    CGFloat tsWidth = ceil(attrRect.size.width);
    CGFloat tsHeight = ceil(attrRect.size.height);

    // The bubble body is the container holding the background image; using it
    // avoids the chat-tail asymmetry of the bg image itself.
    UIView *bubbleBody = bubbleView.superview ?: bubbleView;
    CGRect bubbleRect = [bubbleBody convertRect:bubbleBody.bounds toView:cellView];
    CGRect bubbleImgRect = [bubbleView convertRect:bubbleView.bounds toView:cellView];

    // Restore the natural (un-widened) frame for this message so repeated
    // layout passes never accumulate width.
    id naturalVM = objc_getAssociatedObject(bubbleView, WXNaturalVMKey);
    NSValue *naturalFrameVal = objc_getAssociatedObject(bubbleView, WXNaturalFrameKey);
    NSValue *naturalImgVal = objc_getAssociatedObject(bubbleView, WXNaturalImgFrameKey);
    if (naturalVM != viewModel) {
        objc_setAssociatedObject(bubbleView, WXNaturalVMKey, viewModel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(bubbleView, WXNaturalFrameKey, [NSValue valueWithCGRect:bubbleRect], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(bubbleView, WXNaturalImgFrameKey, [NSValue valueWithCGRect:bubbleImgRect], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (naturalFrameVal != nil && naturalImgVal != nil) {
        bubbleRect = [naturalFrameVal CGRectValue];
        bubbleImgRect = [naturalImgVal CGRectValue];
        @try {
            bubbleBody.frame = [cellView convertRect:bubbleRect toView:bubbleBody.superview];
            bubbleView.frame = [cellView convertRect:bubbleImgRect toView:bubbleView.superview];
        } @catch (__unused NSException *exception) {
        }
    }

    UIView *rich = nil;
    if ([cellView respondsToSelector:@selector(getRichTextView)]) {
        id value = [(id)cellView getRichTextView];
        if ([value isKindOfClass:[UIView class]]) {
            rich = value;
        }
    }
    if (rich == nil) {
        rich = WXFindRichTextView(cellView);
    }

    CGRect richRect = CGRectZero;
    CGRect lastLineRect = CGRectZero;
    if (rich != nil) {
        richRect = [rich convertRect:rich.bounds toView:cellView];
        lastLineRect = [rich convertRect:WXLastLineRect(rich) toView:cellView];
    }
    if (CGRectIsEmpty(lastLineRect)) {
        lastLineRect = richRect;
    }
    if (CGRectIsEmpty(richRect)) {
        richRect = bubbleRect;
    }

    // Layout insets (not positional hard-coding).
    CGFloat tsRightPad = 8.0;
    CGFloat tsGap = 5.0;
    CGFloat leftPad = CGRectGetMinX(richRect) - CGRectGetMinX(bubbleRect);
    if (leftPad < 2.0 || leftPad > 40.0) {
        leftPad = 12.0;
    }
    CGFloat textWidth = CGRectGetWidth(lastLineRect);
    if (textWidth < 1.0) {
        textWidth = CGRectGetWidth(richRect);
    }

    // Reserve a bottom-right gutter for the timestamp: widen inline when the
    // last line has room, otherwise drop the timestamp below the last line.
    CGFloat neededWidth = leftPad + textWidth + tsGap + tsWidth + tsRightPad;
    // Max bubble width = available message area (cell minus avatar + gap on
    // both sides and a safe margin), so no bubble can overflow the screen.
    CGFloat maxBubbleWidth = CGRectGetWidth(cellView.bounds) - 2.0 * (46.0 + 9.0) - 8.0;
    if (maxBubbleWidth < 120.0) {
        maxBubbleWidth = 120.0;
    }
    BOOL fitsInline = neededWidth <= maxBubbleWidth;

    CGFloat delta = 0.0;
    if (fitsInline) {
        delta = neededWidth - CGRectGetWidth(bubbleRect);
        if (delta < 0.0) {
            delta = 0.0;
        }
        if (CGRectGetWidth(bubbleRect) + delta > maxBubbleWidth) {
            delta = MAX(0.0, maxBubbleWidth - CGRectGetWidth(bubbleRect));
        }
    }
    if (delta > 0.0) {
        CGRect newBubble = bubbleRect;
        CGRect newImg = bubbleImgRect;
        if (sender) {
            newBubble.origin.x -= delta;
            newBubble.size.width += delta;
            newImg.origin.x -= delta;
            newImg.size.width += delta;
        } else {
            newBubble.size.width += delta;
            newImg.size.width += delta;
        }
        @try {
            bubbleBody.frame = [cellView convertRect:newBubble toView:bubbleBody.superview];
            bubbleView.frame = [cellView convertRect:newImg toView:bubbleView.superview];
        } @catch (__unused NSException *exception) {
        }
        bubbleRect = newBubble;
    }

    // Right-aligned inside the bubble; slightly below the text baseline when
    // inline, or on its own line below the last text line.
    CGFloat x = CGRectGetMaxX(bubbleRect) - tsRightPad - tsWidth;
    CGFloat y;
    if (fitsInline) {
        y = CGRectGetMinY(lastLineRect) + (CGRectGetHeight(lastLineRect) - tsHeight) * 0.5 + 2.0;
    } else {
        y = CGRectGetMaxY(lastLineRect) + 2.0;
    }

    // Keep it inside the bubble.
    CGFloat minX = CGRectGetMinX(bubbleRect) + 2.0;
    CGFloat maxX = CGRectGetMaxX(bubbleRect) - 2.0 - tsWidth;
    CGFloat minY = CGRectGetMinY(bubbleRect) + 1.0;
    CGFloat maxY = CGRectGetMaxY(bubbleRect) - 1.0 - tsHeight;
    if (maxX < minX) {
        maxX = minX;
    }
    if (maxY < minY) {
        maxY = minY;
    }
    x = MAX(minX, MIN(x, maxX));
    y = MAX(minY, MIN(y, maxY));

    UILabel *label = (UILabel *)[cellView viewWithTag:WXTimeLabelTag];
    if (label == nil) {
        label = [[UILabel alloc] initWithFrame:CGRectZero];
        label.tag = WXTimeLabelTag;
        label.textAlignment = NSTextAlignmentRight;
        label.numberOfLines = 1;
        label.userInteractionEnabled = NO;
        label.isAccessibilityElement = NO;
        label.backgroundColor = [UIColor clearColor];
        label.lineBreakMode = NSLineBreakByClipping;
        [cellView addSubview:label];
    }
    label.attributedText = attr;
    label.hidden = NO;
    label.frame = CGRectMake(x, y, tsWidth + 6.0, tsHeight + 6.0);
    [cellView bringSubviewToFront:label];

    if (WXMessageBubbleDebugLogCount < 8) {
        WXMessageBubbleDebugLogCount++;
        WXLog(@"时间戳: sender=%d time=%@ status=%ld font=%.1f delta=%.0f bubble=%@ rich=%@ lastLine=%@ size=%.0fx%.0f frame=%@",
              sender,
              style.time, (long)style.status, style.font.pointSize, delta,
              WXGeometryDescription(bubbleRect),
              WXGeometryDescription(richRect),
              WXGeometryDescription(lastLineRect),
              tsWidth, tsHeight,
              WXGeometryDescription(label.frame));
    }
}

#pragma mark - Cell update

static BOOL WXIsTextCellView(UIView *cellView) {
    static Class textClass = Nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        textClass = NSClassFromString(@"TextMessageCellView");
    });
    return textClass != Nil && [cellView isKindOfClass:textClass];
}

static void WXResetNaturalBubbleFrame(id cell) {
    id cellView = [cell respondsToSelector:@selector(cellView)] ? [cell cellView] : nil;
    id bubble = [cellView respondsToSelector:@selector(getBgImageView)] ? [cellView getBgImageView] : nil;
    if (bubble != nil) {
        objc_setAssociatedObject(bubble, WXNaturalVMKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(bubble, WXNaturalFrameKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(bubble, WXNaturalImgFrameKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static void WXRestoreMessageSceneBeforeNative(id cell) {
    @try {
        if (WXRestoreTelegramMessageScene(cell)) {
            WXResetNaturalBubbleFrame(cell);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"restore Telegram message scene");
    }
}

static void WXUpdateTimeLabelForCell(id cell) {
    if (WXMessageBubbleHookDisabled) {
        return;
    }

    id viewModel = objc_getAssociatedObject(cell, WXViewModelKey);
    if (viewModel == nil) {
        @try {
            viewModel = [cell valueForKey:@"viewModel"];
        } @catch (__unused NSException *exception) {
        }
    }
    if (viewModel == nil) {
        WXLogBubbleSkip(cell, @"no viewModel", nil, nil, nil, 0);
        return;
    }

    id cellViewObject = nil;
    if ([cell respondsToSelector:@selector(cellView)]) {
        cellViewObject = [cell cellView];
    }
    if (![cellViewObject isKindOfClass:[UIView class]]) {
        WXLogBubbleSkip(cell, @"no cellView", viewModel, nil, nil, 0);
        return;
    }
    UIView *cellView = (UIView *)cellViewObject;

    // Only restyle plain text bubbles. Cards (mini program, transfer, red
    // packet, image, voice, file, link, location, contact, sticker) must keep
    // WeChat's native size, layout and interaction.
    if (!WXIsTextCellView(cellView)) {
        WXRemoveTimeLabel(cellView);
        return;
    }

    UIView *bubbleView = nil;
    if ([cellView respondsToSelector:@selector(getBgImageView)]) {
        id value = [(id)cellView getBgImageView];
        if ([value isKindOfClass:[UIView class]]) {
            bubbleView = (UIView *)value;
        }
    }
    if (bubbleView == nil || ![bubbleView isDescendantOfView:cellView]) {
        WXRemoveTimeLabel(cellView);
        WXLogBubbleSkip(cell, @"no bubble", viewModel, cellView, bubbleView, 0);
        return;
    }

    BOOL sender = NO;
    if ([viewModel respondsToSelector:@selector(isSender)]) {
        sender = [viewModel isSender];
    }
    WXApplyRoundedBubbleStyle(cellView, bubbleView, sender);

    if (!WXMessageBubbleInfoEnabled()) {
        WXRemoveTimeLabel(cellView);
        return;
    }

    BOOL dark = cellView.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    WXTimestampStyle *style = WXMakeTimestampStyle(viewModel, dark);
    if (style == nil) {
        WXRemoveTimeLabel(cellView);
        return;
    }

    WXApplyTimestampLabel(cellView, bubbleView, sender, viewModel, style);
}

#pragma mark - Swizzles

static void WXCellSetViewModel(id self, SEL _cmd, id viewModel) {
    WXRestoreMessageSceneBeforeNative(self);
    @try {
        WXRestoreMessageReadability(self);
    } @catch (NSException *exception) {
        WXLogException(exception, @"restore message readability before reuse");
    }
    @try {
        if (WXOriginalSetViewModel != NULL) {
            WXOriginalSetViewModel(self, _cmd, viewModel);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"ChatTableViewCell setViewModel original");
    }
    @try {
        objc_setAssociatedObject(self, WXViewModelKey, viewModel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *exception) {
    }
}

static void WXCellLayoutSubviews(id self, SEL _cmd) {
    WXRestoreMessageSceneBeforeNative(self);
    @try {
        WXRestoreMessageReadability(self);
    } @catch (NSException *exception) {
        WXLogException(exception, @"restore message readability before layout");
    }
    @try {
        if (WXOriginalCellLayoutSubviews != NULL) {
            WXOriginalCellLayoutSubviews(self, _cmd);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"ChatTableViewCell layoutSubviews original");
    }
    @try {
        if (WXApplyTelegramMessageScene(self, objc_getAssociatedObject(self, WXViewModelKey))) {
            WXResetNaturalBubbleFrame(self);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"apply Telegram message scene");
    }
    @try {
        WXApplyMessageReadability(self);
    } @catch (NSException *exception) {
        WXLogException(exception, @"apply message readability");
    }
    @try {
        WXUpdateTimeLabelForCell(self);
    } @catch (NSException *exception) {
        WXMessageBubbleHookDisabled = YES;
        WXLogException(exception, @"WXUpdateTimeLabelForCell (disabled after this)");
    }
}

#pragma mark - Refresh

void WXRefreshMessageBubbleLabels(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = WXKeyWindow();
        if (window == nil) {
            return;
        }
        NSMutableArray<UITableView *> *tables = [NSMutableArray array];
        WXCollectTables(window, tables);
        for (UITableView *table in tables) {
            for (UITableViewCell *cell in table.visibleCells) {
                [cell setNeedsLayout];
                [cell layoutIfNeeded];
            }
        }
    });
}

#pragma mark - Install

void WXInstallMessageBubbleHooks(void) {
    WXInstallMessageTypography();
    static BOOL installed = NO;
    static dispatch_once_t observerOnce;
    if (installed) {
        return;
    }
    Class cellClass = NSClassFromString(@"ChatTableViewCell");
    if (cellClass == Nil) {
        return;
    }
    WXSwizzleInstanceMethod(cellClass, @selector(setViewModel:), (IMP)WXCellSetViewModel, (IMP *)&WXOriginalSetViewModel);
    WXSwizzleInstanceMethod(cellClass, @selector(layoutSubviews), (IMP)WXCellLayoutSubviews, (IMP *)&WXOriginalCellLayoutSubviews);

    installed = YES;
    dispatch_once(&observerOnce, ^{
        [[NSNotificationCenter defaultCenter] addObserverForName:WXMessageBubbleSettingsDidChangeNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(__unused NSNotification *note) {
            WXRefreshMessageBubbleLabels();
        }];
    });
    [[NSNotificationCenter defaultCenter] addObserverForName:WXWallpaperConfigDidChangeNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *note) {
        WXRefreshMessageBubbleLabels();
    }];
    WXLog(@"ChatTableViewCell hooks: setViewModel=%d layoutSubviews=%d infoEnabled=%d statusMode=%ld rounded=%d",
          WXOriginalSetViewModel != NULL, WXOriginalCellLayoutSubviews != NULL,
          WXMessageBubbleInfoEnabled(), (long)WXMessageBubbleStatusModeValue(), WXMessageBubbleRoundedBubblesEnabled());
}
