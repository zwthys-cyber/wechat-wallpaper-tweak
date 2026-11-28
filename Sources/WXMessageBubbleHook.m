#import "WXMessageBubbleHook.h"
#import "WXCommon.h"

NSNotificationName const WXMessageBubbleSettingsDidChangeNotification = @"WXMessageBubbleSettingsDidChangeNotification";

@protocol WXMessageCellViewShim <NSObject>
- (id)cellView;
- (id)getBgImageView;
- (id)messageWrap;
- (BOOL)isSender;
- (BOOL)isShowSendFailView;
- (BOOL)isShowSendingView;
- (void)setViewModel:(id)viewModel;
@end

static NSString * const WXMessageBubbleInfoKey = @"WXChatWallpaper.bubbleInfoEnabled";
static NSString * const WXMessageBubbleStatusModeKey = @"WXChatWallpaper.bubbleStatusMode";
static NSString * const WXMessageBubbleRoundedKey = @"WXChatWallpaper.roundedBubbles";
static const void *WXOriginalBubbleStateKey = &WXOriginalBubbleStateKey;
static const NSInteger WXTimeLabelTag = 0x57585454; // 'WXTT'
static const void *WXViewModelKey = &WXViewModelKey;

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

static NSString *WXStatusText(id viewModel, BOOL sender, BOOL replied) {
    if (!sender) {
        return @"";
    }
    @try {
        if ([viewModel respondsToSelector:@selector(isShowSendFailView)] && [viewModel isShowSendFailView]) {
            return @"!";
        }
        if ([viewModel respondsToSelector:@selector(isShowSendingView)] && [viewModel isShowSendingView]) {
            return @"…";
        }
    } @catch (__unused NSException *exception) {
    }
    switch (WXMessageBubbleStatusModeValue()) {
        case WXMessageBubbleStatusModeReplied:
            return replied ? @"✓✓" : @"✓";
        case WXMessageBubbleStatusModeDoubleCheck:
            return @"✓✓";
        case WXMessageBubbleStatusModeSingleCheck:
        case WXMessageBubbleStatusModeReal:
        default:
            return @"✓";
    }
}

static void WXRemoveTimeLabel(UIView *cellView) {
    UIView *label = [cellView viewWithTag:WXTimeLabelTag];
    [label removeFromSuperview];
}

static void WXLogBubbleSkip(id cell, NSString *reason, id viewModel, id cellView, id bubble, double timestamp) {
    if (WXMessageBubbleDebugLogCount >= 10) {
        return;
    }
    WXMessageBubbleDebugLogCount++;
    WXLog(@"气泡标签跳过: reason=%@ cell=%@ vm=%@ cellView=%@ bubble=%@ time=%.0f",
          reason,
          NSStringFromClass([cell class]),
          viewModel != nil ? NSStringFromClass([viewModel class]) : @"nil",
          cellView != nil ? NSStringFromClass([cellView class]) : @"nil",
          bubble != nil ? NSStringFromClass([bubble class]) : @"nil",
          timestamp);
}



#pragma mark - Reply heuristic

static NSMapTable<UITableView *, NSNumber *> *WXLatestIncomingMap(void) {
    static NSMapTable<UITableView *, NSNumber *> *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = [NSMapTable weakToStrongObjectsMapTable];
    });
    return map;
}

static UITableView *WXTableViewForCell(id cell) {
    if (![cell isKindOfClass:[UIView class]]) {
        return nil;
    }
    UIView *view = (UIView *)cell;
    while (view != nil) {
        if ([view isKindOfClass:[UITableView class]]) {
            return (UITableView *)view;
        }
        view = view.superview;
    }
    return nil;
}

static NSTimeInterval WXLatestIncomingTimestamp(UITableView *table) {
    if (table == nil) {
        return 0.0;
    }
    NSNumber *value = [WXLatestIncomingMap() objectForKey:table];
    return value != nil ? value.doubleValue : 0.0;
}

static void WXNoteIncomingTimestamp(UITableView *table, NSTimeInterval timestamp) {
    if (table == nil || timestamp <= 0.0) {
        return;
    }
    BOOL increased = NO;
    @synchronized (WXLatestIncomingMap()) {
        NSNumber *value = [WXLatestIncomingMap() objectForKey:table];
        if (value == nil || timestamp > value.doubleValue) {
            [WXLatestIncomingMap() setObject:@(timestamp) forKey:table];
            increased = YES;
        }
    }
    if (!increased) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        for (UITableViewCell *cell in table.visibleCells) {
            [cell setNeedsLayout];
        }
    });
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
    CGFloat radius = 16.0;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        UIColor *fill = nil;
        if (outgoing) {
            fill = dark ? [UIColor colorWithRed:0.22 green:0.47 blue:0.21 alpha:1.0]
                        : [UIColor colorWithRed:0.584 green:0.925 blue:0.412 alpha:1.0];
        } else {
            fill = dark ? [UIColor colorWithRed:0.16 green:0.16 blue:0.17 alpha:1.0]
                        : [UIColor whiteColor];
        }
        CGFloat bodyX = outgoing ? 0.0 : tailWidth;
        CGFloat bodyWidth = size.width - tailWidth;
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(bodyX, 0.0, bodyWidth, size.height)
                                                       cornerRadius:radius];
        CGFloat tailY = size.height - 18.0;
        UIBezierPath *tail = [UIBezierPath bezierPath];
        if (outgoing) {
            [tail moveToPoint:CGPointMake(bodyX + bodyWidth - 1.0, tailY)];
            [tail addLineToPoint:CGPointMake(bodyX + bodyWidth + tailWidth - 1.0, tailY + 4.0)];
            [tail addLineToPoint:CGPointMake(bodyX + bodyWidth - 1.0, tailY + 11.0)];
        } else {
            [tail moveToPoint:CGPointMake(bodyX + 1.0, tailY)];
            [tail addLineToPoint:CGPointMake(bodyX - tailWidth + 1.0, tailY + 4.0)];
            [tail addLineToPoint:CGPointMake(bodyX + 1.0, tailY + 11.0)];
        }
        [tail closePath];
        [path appendPath:tail];
        [fill setFill];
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

#pragma mark - Label update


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

    id message = nil;
    if ([viewModel respondsToSelector:@selector(messageWrap)]) {
        message = [viewModel messageWrap];
    }
    if (message == nil) {
        WXRemoveTimeLabel(cellView);
        WXLogBubbleSkip(cell, @"no messageWrap", viewModel, cellView, bubbleView, 0);
        return;
    }

    NSTimeInterval timestamp = WXMessageTimestamp(message);
    if (timestamp <= 0.0) {
        WXRemoveTimeLabel(cellView);
        WXLogBubbleSkip(cell, @"no timestamp", viewModel, cellView, bubbleView, 0);
        return;
    }

    UITableView *tableView = WXTableViewForCell(cell);
    if (!sender) {
        WXNoteIncomingTimestamp(tableView, timestamp);
    }
    NSTimeInterval latestIncoming = WXLatestIncomingTimestamp(tableView);
    BOOL replied = sender && latestIncoming > timestamp;

    NSString *timeText = WXFormatTime(timestamp);
    NSString *statusText = WXStatusText(viewModel, sender, replied);
    NSString *text = statusText.length > 0 ? [NSString stringWithFormat:@"%@ %@", timeText, statusText] : timeText;

    BOOL dark = cellView.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    CGFloat rightInset = sender ? 18.0 : 16.0;
    CGFloat bottomInset = 8.0;
    CGFloat labelHeight = 13.0;
    CGFloat maxWidth = 120.0;

    UILabel *label = (UILabel *)[cellView viewWithTag:WXTimeLabelTag];
    if (label == nil) {
        label = [[UILabel alloc] initWithFrame:CGRectZero];
        label.tag = WXTimeLabelTag;
        label.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightRegular];
        label.textAlignment = NSTextAlignmentRight;
        label.numberOfLines = 1;
        label.userInteractionEnabled = NO;
        label.isAccessibilityElement = NO;
        label.backgroundColor = [UIColor clearColor];
        [cellView addSubview:label];
    }
    label.text = text;
    if ([statusText isEqualToString:@"!"]) {
        label.textColor = [UIColor colorWithRed:0.88 green:0.24 blue:0.20 alpha:1.0];
    } else if (dark) {
        label.textColor = sender ? [UIColor colorWithWhite:0.90 alpha:0.85] : [UIColor colorWithWhite:0.75 alpha:1.0];
    } else {
        label.textColor = sender ? [UIColor colorWithWhite:0.36 alpha:1.0] : [UIColor colorWithWhite:0.62 alpha:1.0];
    }

    CGRect bubbleRect = [bubbleView convertRect:bubbleView.bounds toView:cellView];
    CGSize textSize = [label sizeThatFits:CGSizeMake(maxWidth, labelHeight)];
    CGFloat width = MIN(maxWidth, ceil(textSize.width));
    CGFloat x = CGRectGetMaxX(bubbleRect) - width - rightInset;
    CGFloat y = CGRectGetMaxY(bubbleRect) - labelHeight - bottomInset;
    if (CGRectGetWidth(bubbleRect) < width + rightInset + 8.0 || CGRectGetHeight(bubbleRect) < 22.0 ||
        x < CGRectGetMinX(bubbleRect) + 4.0 || y < CGRectGetMinY(bubbleRect) + 4.0) {
        label.hidden = YES;
        WXLogBubbleSkip(cell, @"bubble too small", viewModel, cellView, bubbleView, timestamp);
        return;
    }
    label.hidden = NO;
    label.frame = CGRectMake(x, y, width, labelHeight);
    [cellView bringSubviewToFront:label];

    if (WXMessageBubbleDebugLogCount < 6) {
        WXMessageBubbleDebugLogCount++;
        WXLog(@"气泡标签: cell=%@ cellView=%@ bubble=%@ vm=%@ msg=%@ bubbleFrame=%@ labelFrame=%@ time=%@ sender=%d text=%@",
              NSStringFromClass([cell class]),
              NSStringFromClass([cellView class]),
              NSStringFromClass([bubbleView class]),
              NSStringFromClass([viewModel class]),
              NSStringFromClass([message class]),
              WXGeometryDescription(bubbleRect),
              WXGeometryDescription(label.frame),
              timeText, sender, text);
    }
}

#pragma mark - Swizzles

static void WXCellSetViewModel(id self, SEL _cmd, id viewModel) {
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
    @try {
        if (WXOriginalCellLayoutSubviews != NULL) {
            WXOriginalCellLayoutSubviews(self, _cmd);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"ChatTableViewCell layoutSubviews original");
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
    WXLog(@"ChatTableViewCell hooks: setViewModel=%d layoutSubviews=%d infoEnabled=%d statusMode=%ld rounded=%d",
          WXOriginalSetViewModel != NULL, WXOriginalCellLayoutSubviews != NULL,
          WXMessageBubbleInfoEnabled(), (long)WXMessageBubbleStatusModeValue(), WXMessageBubbleRoundedBubblesEnabled());
}
