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
static NSString * const WXMessageBubbleAlwaysCheckKey = @"WXChatWallpaper.bubbleAlwaysCheckEnabled";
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

BOOL WXMessageBubbleAlwaysCheckEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:WXMessageBubbleAlwaysCheckKey];
}

void WXSetMessageBubbleAlwaysCheckEnabled(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:WXMessageBubbleAlwaysCheckKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    WXLog(@"气泡状态显示模式 = %@", enabled ? @"始终 ✓" : @"真实发送状态");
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

static NSString *WXStatusText(id viewModel, BOOL sender) {
    if (!sender) {
        return @"";
    }
    if (WXMessageBubbleAlwaysCheckEnabled()) {
        return @"✓";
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
    return @"✓";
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

#pragma mark - Label update

static void WXUpdateTimeLabelForCell(id cell) {
    if (WXMessageBubbleHookDisabled) {
        return;
    }
    if (!WXMessageBubbleInfoEnabled()) {
        @try {
            id cellView = [cell respondsToSelector:@selector(cellView)] ? [cell cellView] : nil;
            if ([cellView isKindOfClass:[UIView class]]) {
                WXRemoveTimeLabel((UIView *)cellView);
            }
        } @catch (__unused NSException *exception) {
        }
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

    BOOL sender = NO;
    if ([viewModel respondsToSelector:@selector(isSender)]) {
        sender = [viewModel isSender];
    }

    NSString *timeText = WXFormatTime(timestamp);
    NSString *statusText = WXStatusText(viewModel, sender);
    NSString *text = statusText.length > 0 ? [NSString stringWithFormat:@"%@ %@", timeText, statusText] : timeText;

    CGFloat rightInset = sender ? 12.0 : 9.0;
    CGFloat bottomInset = 4.0;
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
    WXLog(@"ChatTableViewCell hooks: setViewModel=%d layoutSubviews=%d infoEnabled=%d alwaysCheck=%d",
          WXOriginalSetViewModel != NULL, WXOriginalCellLayoutSubviews != NULL,
          WXMessageBubbleInfoEnabled(), WXMessageBubbleAlwaysCheckEnabled());
}
