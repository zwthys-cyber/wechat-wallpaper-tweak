#import "WXMessageBubbleHook.h"
#import "WXCommon.h"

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
- (NSAttributedString *)contentText;
- (NSAttributedString *)originContentText;
- (UIFont *)contentTextFont;
- (CGFloat)labelWidth;
- (void)resetLayoutCache;
@end

static NSString * const WXMessageBubbleInfoKey = @"WXChatWallpaper.bubbleInfoEnabled";
static NSString * const WXMessageBubbleStatusModeKey = @"WXChatWallpaper.bubbleStatusMode";
static NSString * const WXMessageBubbleRoundedKey = @"WXChatWallpaper.roundedBubbles";
static const void *WXOriginalBubbleStateKey = &WXOriginalBubbleStateKey;
static NSString * const WXTextTimeAttributeName = @"WXChatWallpaperTimeSuffix";
static const void *WXAppendedTimeInfoKey = &WXAppendedTimeInfoKey;
static const BOOL WXUseTextTimeLayout = YES;

@protocol WXTextStyleShim <NSObject>
- (void)setRange:(NSRange)range;
- (void)setDisplayRange:(NSRange)range;
- (void)setNsContent:(id)content;
- (void)setOFont:(id)font;
- (void)setOTextColor:(id)color;
- (void)setBNewLine:(BOOL)newLine;
- (void)setAppendedToEnd:(BOOL)appended;
- (void)setEndOfContent:(BOOL)end;
- (void)setBUserInteractionEnabled:(BOOL)enabled;
- (void)setIsSelectable:(BOOL)selectable;
- (void)setFrame:(CGRect)frame;
- (void)setDrawFrame:(CGRect)frame;
@end

@protocol WXRichTextViewShim <NSObject>
- (NSAttributedString *)attributedText;
- (void)setAttributedText:(NSAttributedString *)attributedText;
@end

@protocol WXRichTextViewNativeShim <NSObject>
- (NSString *)getContent;
- (void)setContent:(NSString *)content;
- (void)appendStyleToEnd:(id)style;
- (void)calculateAndUpdateFrame;
- (CGRect)frameOfLastLine;
- (float)getLineHeight;
@end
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


#pragma mark - Reply map (conversation)

static NSMutableDictionary<NSString *, NSNumber *> *WXConversationIncomingMap(void) {
    static NSMutableDictionary<NSString *, NSNumber *> *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = [NSMutableDictionary dictionary];
    });
    return map;
}

static NSString *WXConversationKeyForMessage(id message, BOOL sender) {
    NSString *from = nil;
    NSString *to = nil;
    @try {
        id value = [message valueForKey:@"m_nsFromUsr"];
        if ([value isKindOfClass:[NSString class]]) {
            from = value;
        }
        value = [message valueForKey:@"m_nsToUsr"];
        if ([value isKindOfClass:[NSString class]]) {
            to = value;
        }
    } @catch (__unused NSException *exception) {
    }
    NSString *key = sender ? to : from;
    if (key.length == 0) {
        key = sender ? from : to;
    }
    return key.length > 0 ? key : @"";
}

static NSTimeInterval WXLatestIncomingForKey(NSString *key) {
    if (key.length == 0) {
        return 0.0;
    }
    @synchronized (WXConversationIncomingMap()) {
        NSNumber *value = [WXConversationIncomingMap() objectForKey:key];
        return value != nil ? value.doubleValue : 0.0;
    }
}

static void WXNoteIncomingForKey(NSString *key, NSTimeInterval timestamp) {
    if (key.length == 0 || timestamp <= 0.0) {
        return;
    }
    BOOL increased = NO;
    @synchronized (WXConversationIncomingMap()) {
        NSNumber *value = [WXConversationIncomingMap() objectForKey:key];
        if (value == nil || timestamp > value.doubleValue) {
            [WXConversationIncomingMap() setObject:@(timestamp) forKey:key];
            increased = YES;
        }
    }
    if (increased) {
        dispatch_async(dispatch_get_main_queue(), ^{
            WXRefreshMessageBubbleLabels();
        });
    }
}

#pragma mark - Attributed time suffix

static void WXMeasureTextLines(NSAttributedString *text, CGFloat maxWidth, CGFloat *maxLine, CGFloat *lastLine) {
    *maxLine = 0.0;
    *lastLine = 0.0;
    if (text.length == 0 || maxWidth <= 0.0) {
        return;
    }
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:text];
    NSLayoutManager *layoutManager = [[NSLayoutManager alloc] init];
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:CGSizeMake(maxWidth, CGFLOAT_MAX)];
    container.lineFragmentPadding = 0.0;
    container.maximumNumberOfLines = 0;
    container.lineBreakMode = NSLineBreakByWordWrapping;
    [layoutManager addTextContainer:container];
    [storage addLayoutManager:layoutManager];
    [layoutManager ensureLayoutForTextContainer:container];
    NSRange glyphRange = [layoutManager glyphRangeForTextContainer:container];
    __block CGFloat maxW = 0.0;
    __block CGFloat lastW = 0.0;
    [layoutManager enumerateLineFragmentsForGlyphRange:glyphRange
                                            usingBlock:^(CGRect rect, CGRect usedRect, NSTextContainer * _Nonnull textContainer, NSRange glyphRange, BOOL * _Nonnull stop) {
        maxW = MAX(maxW, CGRectGetWidth(usedRect));
        lastW = CGRectGetWidth(usedRect);
    }];
    *maxLine = ceil(maxW);
    *lastLine = ceil(lastW);
}

static NSRange WXTimeMarkerRange(NSAttributedString *text) {
    __block NSRange result = NSMakeRange(NSNotFound, 0);
    [text enumerateAttribute:WXTextTimeAttributeName
                     inRange:NSMakeRange(0, text.length)
                     options:0
                  usingBlock:^(id _Nullable value, NSRange range, BOOL * _Nonnull stop) {
        if (value != nil) {
            result = range;
            *stop = YES;
        }
    }];
    return result;
}

static NSMutableParagraphStyle *WXParagraphStyleWithRightTab(NSParagraphStyle *base, CGFloat location) {
    NSMutableParagraphStyle *style = base != nil ? [base mutableCopy] : [[NSMutableParagraphStyle alloc] init];
    if (location > 1.0) {
        style.tabStops = @[[[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentRight location:location options:@{}]];
        style.defaultTabInterval = location;
    }
    return style;
}

static BOOL WXBuildingTimeText = NO;

static NSAttributedString *WXAttributedTextWithTime(id viewModel, NSAttributedString *original) {
    if (![original isKindOfClass:[NSAttributedString class]] || original.length == 0) {
        return original;
    }
    if (!WXMessageBubbleInfoEnabled()) {
        return original;
    }
    if (WXBuildingTimeText) {
        return original;
    }
    WXBuildingTimeText = YES;

    NSAttributedString *result = original;
    @try {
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
            WXBuildingTimeText = NO;
            return original;
        }

        NSString *key = WXConversationKeyForMessage(message, sender);
        if (!sender) {
            WXNoteIncomingForKey(key, timestamp);
        }
        NSTimeInterval latestIncoming = WXLatestIncomingForKey(key);
        BOOL replied = sender && latestIncoming > timestamp;
        NSString *status = WXStatusText(viewModel, sender, replied);
        NSString *timeText = WXFormatTime(timestamp);
        NSString *timeAndStatus = status.length > 0
            ? [NSString stringWithFormat:@"%@ %@", timeText, status]
            : timeText;

        UIFont *baseFont = nil;
        if ([viewModel respondsToSelector:@selector(contentTextFont)]) {
            baseFont = [viewModel contentTextFont];
        }
        if (![baseFont isKindOfClass:[UIFont class]]) {
            baseFont = [original attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
        }
        if (![baseFont isKindOfClass:[UIFont class]]) {
            baseFont = [UIFont systemFontOfSize:17.0];
        }
        CGFloat timePointSize = MAX(9.0, round(baseFont.pointSize * 0.66));
        UIFont *timeFont = [baseFont fontWithSize:timePointSize] ?: [UIFont systemFontOfSize:timePointSize];
        UIColor *timeColor = [UIColor colorWithWhite:0.45 alpha:1.0];
        NSDictionary<NSAttributedStringKey, id> *timeAttributes = @{
            NSFontAttributeName: timeFont,
            NSForegroundColorAttributeName: timeColor,
        };

        CGFloat maxWidth = 0.0;
        if ([viewModel respondsToSelector:@selector(labelWidth)]) {
            maxWidth = [viewModel labelWidth];
        }
        CGFloat screenWidth = [UIScreen mainScreen].bounds.size.width;
        if (!(maxWidth > 0.0)) {
            maxWidth = screenWidth * 0.72;
        }
        maxWidth = MIN(maxWidth, screenWidth * 0.80);

        CGFloat timeWidth = ceil([timeAndStatus sizeWithAttributes:timeAttributes].width);
        CGFloat gap = 4.0;

        // If an earlier getter already appended the time, restyle its range.
        NSRange markerRange = WXTimeMarkerRange(original);
        NSString *tabSuffix = [NSString stringWithFormat:@"\t%@", timeAndStatus];
        NSRange suffixRange = [original.string rangeOfString:tabSuffix options:NSBackwardsSearch];
        if (markerRange.location == NSNotFound && suffixRange.location != NSNotFound) {
            markerRange = suffixRange;
        }
        if (markerRange.location != NSNotFound) {
            NSMutableAttributedString *styled = [original mutableCopy];
            [styled addAttributes:timeAttributes range:markerRange];
            [styled addAttribute:WXTextTimeAttributeName value:@YES range:markerRange];
            NSParagraphStyle *baseStyle = [styled attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
            CGFloat tabLocation = MAX(MAX(markerRange.location > 0 ? 0.0 : 0.0, 0.0), 0.0);
            // Keep the existing paragraph tab stops; only restyle the time run.
            (void)baseStyle;
            (void)tabLocation;
            result = styled;
            WXBuildingTimeText = NO;
            return result;
        }

        CGFloat maxLine = 0.0;
        CGFloat lastLine = 0.0;
        WXMeasureTextLines(original, maxWidth, &maxLine, &lastLine);

        CGFloat tabLocation = 0.0;
        if (maxLine > 0.0) {
            if (lastLine + gap + timeWidth <= maxLine) {
                tabLocation = maxLine;
            } else if (lastLine + gap + timeWidth <= maxWidth) {
                tabLocation = lastLine + gap + timeWidth;
            } else {
                tabLocation = MAX(maxLine, timeWidth);
            }
        } else {
            tabLocation = timeWidth + gap;
        }

        NSParagraphStyle *baseStyle = [original attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
        NSMutableParagraphStyle *paragraphStyle = WXParagraphStyleWithRightTab(baseStyle, tabLocation);
        NSString *suffix = tabLocation > 1.0
            ? [NSString stringWithFormat:@"\t%@", timeAndStatus]
            : [NSString stringWithFormat:@" %@", timeAndStatus];
        NSMutableAttributedString *mutable = [original mutableCopy];
        NSRange addedRange = NSMakeRange(mutable.length, suffix.length);
        [mutable appendAttributedString:[[NSAttributedString alloc] initWithString:suffix attributes:timeAttributes]];
        [mutable addAttribute:WXTextTimeAttributeName value:@YES range:addedRange];
        [mutable addAttribute:NSParagraphStyleAttributeName value:paragraphStyle range:NSMakeRange(0, mutable.length)];

        result = mutable;

        static NSInteger logCount = 0;
        if (logCount < 6) {
            logCount++;
            WXLog(@"文本时间布局: maxWidth=%.1f maxLine=%.1f lastLine=%.1f timeWidth=%.1f tab=%.1f status=%@ font=%.1f len=%lu",
                  maxWidth, maxLine, lastLine, timeWidth, tabLocation, status, timePointSize, (unsigned long)mutable.length);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"WXAttributedTextWithTime");
    }

    WXBuildingTimeText = NO;
    return result;
}


static NSString *WXStringWithTime(id viewModel, NSString *original) {
    if (![original isKindOfClass:[NSString class]] || original.length == 0) {
        return original;
    }
    if (!WXMessageBubbleInfoEnabled()) {
        return original;
    }
    @try {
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
            return original;
        }
        NSString *key = WXConversationKeyForMessage(message, sender);
        if (!sender) {
            WXNoteIncomingForKey(key, timestamp);
        }
        BOOL replied = sender && WXLatestIncomingForKey(key) > timestamp;
        NSString *status = WXStatusText(viewModel, sender, replied);
        NSString *time = WXFormatTime(timestamp);
        NSString *timeAndStatus = status.length > 0
            ? [NSString stringWithFormat:@"%@ %@", time, status]
            : time;
        NSString *suffix = [NSString stringWithFormat:@" %@", timeAndStatus];
        if ([original hasSuffix:suffix]) {
            return original;
        }
        UIFont *baseFont = nil;
        if ([viewModel respondsToSelector:@selector(contentTextFont)]) {
            baseFont = [viewModel contentTextFont];
        }
        if (![baseFont isKindOfClass:[UIFont class]]) {
            baseFont = [UIFont systemFontOfSize:17.0];
        }
        CGFloat timePointSize = MAX(9.0, round(baseFont.pointSize * 0.66));
        UIFont *timeFont = [baseFont fontWithSize:timePointSize] ?: [UIFont systemFontOfSize:timePointSize];
        UIColor *timeColor = [UIColor secondaryLabelColor];
        NSString *result = [original stringByAppendingString:suffix];
        NSDictionary *info = @{
            @"range": [NSValue valueWithRange:NSMakeRange(original.length, suffix.length)],
            @"text": suffix,
            @"time": time,
            @"status": status ?: @"",
            @"font": timeFont,
            @"color": timeColor,
        };
        objc_setAssociatedObject(viewModel, WXAppendedTimeInfoKey, info, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        static NSInteger logCount = 0;
        if (logCount < 6) {
            logCount++;
            WXLog(@"文本时间(字符串): len=%lu sender=%d time=%@ status=%@ font=%.1f", (unsigned long)original.length, sender, time, status, timePointSize);
        }
        return result;
    } @catch (NSException *exception) {
        WXLogException(exception, @"WXStringWithTime");
    }
    return original;
}

static id (*WXOriginalContentText)(id, SEL) = NULL;
static id (*WXOriginalOriginContentText)(id, SEL) = NULL;
static id (*WXOriginalVisibleTextContent)(id, SEL) = NULL;
static NSInteger WXTextHookDebugCount = 0;

static void WXLogTextObject(id viewModel, id original, NSString *context) {
    if (WXTextHookDebugCount < 10) {
        WXTextHookDebugCount++;
        WXLog(@"%@: vm=%@ result=%@ len=%@", context,
              NSStringFromClass([viewModel class]),
              original != nil ? NSStringFromClass([original class]) : @"nil",
              [original respondsToSelector:@selector(length)] ? @([original length]) : @"-");
    }
}

static id WXApplyTimeToTextObject(id viewModel, id original, NSString *context) {
    WXLogTextObject(viewModel, original, context);
    if ([original isKindOfClass:[NSAttributedString class]]) {
        return WXAttributedTextWithTime(viewModel, original);
    }
    if ([original isKindOfClass:[NSString class]]) {
        return WXStringWithTime(viewModel, original);
    }
    return original;
}

static id WXContentTextHook(id self, SEL _cmd) {
    id original = WXOriginalContentText != NULL ? WXOriginalContentText(self, _cmd) : nil;
    @try {
        return WXApplyTimeToTextObject(self, original, @"contentText");
    } @catch (NSException *exception) {
        WXLogException(exception, @"TextMessageViewModel contentText hook");
    }
    return original;
}

static id WXOriginContentTextHook(id self, SEL _cmd) {
    id original = WXOriginalOriginContentText != NULL ? WXOriginalOriginContentText(self, _cmd) : nil;
    WXLogTextObject(self, original, @"originContentText(log only)");
    return original;
}


static id (*WXOriginalContentTextStyles)(id, SEL) = NULL;

static id WXContentTextStylesHook(id self, SEL _cmd) {
    id original = WXOriginalContentTextStyles != NULL ? WXOriginalContentTextStyles(self, _cmd) : nil;
    NSDictionary *info = objc_getAssociatedObject(self, WXAppendedTimeInfoKey);
    if (info == nil) {
        return original;
    }
    @try {
        NSRange range = [info[@"range"] rangeValue];
        NSString *text = info[@"text"];
        UIFont *font = info[@"font"];
        UIColor *color = info[@"color"];
        Class styleClass = NSClassFromString(@"TextStyle");
        if (styleClass == Nil || range.length == 0 || text.length == 0) {
            return original;
        }
        id style = [[styleClass alloc] init];
        id<WXTextStyleShim> shim = (id<WXTextStyleShim>)style;
        [shim setRange:range];
        [shim setDisplayRange:range];
        [shim setNsContent:text];
        [shim setOFont:font];
        [shim setOTextColor:color];
        [shim setBNewLine:NO];
        [shim setAppendedToEnd:YES];
        [shim setEndOfContent:YES];
        [shim setBUserInteractionEnabled:NO];
        [shim setIsSelectable:NO];

        NSMutableArray *array = [original isKindOfClass:[NSArray class]]
            ? [original mutableCopy]
            : [NSMutableArray array];
        [array addObject:style];
        static NSInteger logCount = 0;
        if (logCount < 6) {
            logCount++;
            WXLog(@"contentTextStyles: original=%@ count=%lu styleRange=%@ font=%.1f",
                  original != nil ? NSStringFromClass([original class]) : @"nil",
                  (unsigned long)[array count], NSStringFromRange(range), font.pointSize);
        }
        return array;
    } @catch (NSException *exception) {
        WXLogException(exception, @"contentTextStyles hook");
    }
    return original;
}

static id WXVisibleTextContentHook(id self, SEL _cmd) {
    id original = WXOriginalVisibleTextContent != NULL ? WXOriginalVisibleTextContent(self, _cmd) : nil;
    WXLogTextObject(self, original, @"visibleTextContent(log only)");
    return original;
}


static void WXLogCellTree(UIView *view, NSInteger depth, NSMutableString *output) {
    if (depth > 4 || view == nil) {
        return;
    }
    NSString *indent = [@"" stringByPaddingToLength:(NSUInteger)(depth * 2) withString:@" " startingAtIndex:0];
    id attributed = nil;
    if ([view respondsToSelector:@selector(attributedText)]) {
        attributed = [(id)view attributedText];
    }
    [output appendFormat:@"%@%@ %@ attr=%@\n", indent, NSStringFromClass([view class]),
        WXGeometryDescription(view.frame),
        [attributed isKindOfClass:[NSAttributedString class]] ? @([attributed length]) : @"-"];
    for (UIView *subview in view.subviews) {
        WXLogCellTree(subview, depth + 1, output);
    }
}

static id WXFindNativeRichTextView(UIView *root) {
    if (root == nil) {
        return nil;
    }
    if ([root respondsToSelector:@selector(appendStyleToEnd:)] && [root respondsToSelector:@selector(getContent)]) {
        return root;
    }
    for (UIView *subview in root.subviews) {
        id result = WXFindNativeRichTextView(subview);
        if (result != nil) {
            return result;
        }
    }
    return nil;
}

static void WXApplyRichTextTime(UIView *cellView, id viewModel) {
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
        return;
    }
    NSString *timeText = WXFormatTime(timestamp);
    NSString *key = WXConversationKeyForMessage(message, sender);
    if (!sender) {
        WXNoteIncomingForKey(key, timestamp);
    }
    BOOL replied = sender && WXLatestIncomingForKey(key) > timestamp;
    NSString *status = WXStatusText(viewModel, sender, replied);
    NSString *timeAndStatus = status.length > 0
        ? [NSString stringWithFormat:@"%@ %@", timeText, status]
        : timeText;

    UIFont *baseFont = nil;
    if ([viewModel respondsToSelector:@selector(contentTextFont)]) {
        baseFont = [viewModel contentTextFont];
    }
    if (![baseFont isKindOfClass:[UIFont class]]) {
        baseFont = [UIFont systemFontOfSize:17.0];
    }
    CGFloat timePointSize = MAX(9.0, round(baseFont.pointSize * 0.66));
    UIFont *font = [baseFont fontWithSize:timePointSize] ?: [UIFont systemFontOfSize:timePointSize];
    UIColor *color = [UIColor secondaryLabelColor];

    id rich = nil;
    if ([cellView respondsToSelector:@selector(getRichTextView)]) {
        rich = [(id)cellView getRichTextView];
    }
    if (![rich isKindOfClass:[UIView class]] || ![rich respondsToSelector:@selector(appendStyleToEnd:)] || ![rich respondsToSelector:@selector(getContent)]) {
        rich = WXFindNativeRichTextView(cellView);
    }
    static NSInteger entryLogs = 0;
    if (entryLogs < 6) {
        entryLogs++;
        WXLog(@"富文本入口: vm=%@ cellView=%@ rich=%@ time=%@ status=%@",
              NSStringFromClass([viewModel class]), NSStringFromClass([cellView class]),
              rich != nil ? NSStringFromClass([rich class]) : @"nil", timeText, status);
    }
    if (![rich isKindOfClass:[UIView class]] || ![rich respondsToSelector:@selector(appendStyleToEnd:)] || ![rich respondsToSelector:@selector(getContent)]) {
        static NSInteger skipLogs = 0;
        if (skipLogs < 3) {
            skipLogs++;
            NSMutableString *tree = [NSMutableString string];
            WXLogCellTree(cellView, 0, tree);
            WXLog(@"富文本跳过: no RichTextView. rich=%@\n%@",
                  rich != nil ? NSStringFromClass([rich class]) : @"nil", tree);
        }
        return;
    }
    @try {
        NSString *content = [(id<WXRichTextViewNativeShim>)rich getContent];
        if (![content isKindOfClass:[NSString class]] || content.length == 0) {
            return;
        }
        NSRange timeRange = [content rangeOfString:timeText options:NSBackwardsSearch];
        NSUInteger tailStart = content.length > 40 ? content.length - 40 : 0;
        static NSInteger contentLogs = 0;
        if (contentLogs < 6) {
            contentLogs++;
            WXLog(@"富文本内容: rich=%@ len=%lu timeRange=%@ content=%@",
                  NSStringFromClass([rich class]), (unsigned long)content.length,
                  NSStringFromRange(timeRange), content);
        }
        if (timeRange.location == NSNotFound || timeRange.location < tailStart) {
            return;
        }
        NSString *suffix = [content substringFromIndex:timeRange.location];
        NSRange suffixRange = NSMakeRange(timeRange.location, content.length - timeRange.location);

        NSMutableString *blanked = [content mutableCopy];
        for (NSUInteger i = suffixRange.location; i < content.length; i++) {
            [blanked replaceCharactersInRange:NSMakeRange(i, 1) withString:@" "];
        }
        [(id<WXRichTextViewNativeShim>)rich setContent:blanked];

        Class styleClass = NSClassFromString(@"TextStyle");
        if (styleClass == Nil) {
            WXLog(@"富文本跳过: TextStyle missing");
            return;
        }
        id style = [[styleClass alloc] init];
        id<WXTextStyleShim> shim = (id<WXTextStyleShim>)style;
        [shim setRange:suffixRange];
        [shim setDisplayRange:suffixRange];
        [shim setNsContent:suffix];
        [shim setOFont:font];
        [shim setOTextColor:color];
        [shim setBNewLine:NO];
        [shim setAppendedToEnd:YES];
        [shim setEndOfContent:YES];
        [shim setBUserInteractionEnabled:NO];
        [shim setIsSelectable:NO];
        [(id<WXRichTextViewNativeShim>)rich appendStyleToEnd:style];
        [(id<WXRichTextViewNativeShim>)rich calculateAndUpdateFrame];

        if ([rich respondsToSelector:@selector(frameOfLastLine)]) {
            CGRect lastLine = [(id<WXRichTextViewNativeShim>)rich frameOfLastLine];
            CGSize timeSize = [suffix sizeWithAttributes:@{ NSFontAttributeName: font }];
            CGFloat height = MAX(CGRectGetHeight(lastLine), timeSize.height);
            CGRect frame = CGRectMake(CGRectGetMaxX(lastLine) - timeSize.width,
                                      CGRectGetMinY(lastLine) + (height - timeSize.height) / 2.0,
                                      timeSize.width, timeSize.height);
            if ([style respondsToSelector:@selector(setFrame:)]) {
                [style setFrame:frame];
            }
            if ([style respondsToSelector:@selector(setDrawFrame:)]) {
                [style setDrawFrame:frame];
            }
        }
        [(UIView *)rich setNeedsDisplay];
        [(UIView *)rich setNeedsLayout];

        static NSInteger logCount = 0;
        if (logCount < 6) {
            logCount++;
            WXLog(@"富文本时间: rich=%@ contentLen=%lu suffixRange=%@ suffix=%@ font=%.1f",
                  NSStringFromClass([rich class]), (unsigned long)content.length,
                  NSStringFromRange(suffixRange), suffix, font.pointSize);
        }
    } @catch (NSException *exception) {
        WXLogException(exception, @"WXApplyRichTextTime");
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
        WXNoteIncomingForKey(WXConversationKeyForMessage(message, sender), timestamp);
    }
    WXApplyRichTextTime(cellView, viewModel);

    if (WXUseTextTimeLayout) {
        return;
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

    Class textViewModelClass = NSClassFromString(@"TextMessageViewModel");
    if (textViewModelClass != Nil) {
        Method contentMethod = class_getInstanceMethod(textViewModelClass, @selector(contentText));
        Method originMethod = class_getInstanceMethod(textViewModelClass, @selector(originContentText));
        Method visibleMethod = class_getInstanceMethod(textViewModelClass, @selector(visibleTextContent));
        WXLog(@"TextMessageViewModel methods: content=%p type=%s origin=%p visible=%p",
              contentMethod, contentMethod != NULL ? method_getTypeEncoding(contentMethod) : "",
              originMethod, visibleMethod);
        WXSwizzleInstanceMethod(textViewModelClass, @selector(contentText), (IMP)WXContentTextHook, (IMP *)&WXOriginalContentText);
        WXSwizzleInstanceMethod(textViewModelClass, @selector(originContentText), (IMP)WXOriginContentTextHook, (IMP *)&WXOriginalOriginContentText);
        WXSwizzleInstanceMethod(textViewModelClass, @selector(visibleTextContent), (IMP)WXVisibleTextContentHook, (IMP *)&WXOriginalVisibleTextContent);
    } else {
        WXLog(@"TextMessageViewModel not found");
    }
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
