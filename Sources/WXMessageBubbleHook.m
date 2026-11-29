#import "WXMessageBubbleHook.h"
#import "WXMessageTypography.h"
#import "WXMessagePresentation.h"
#import "WXMessageReadability.h"
#import "WXTelegramScene.h"
#import "WXCommon.h"

NSNotificationName const WXMessageBubbleSettingsDidChangeNotification = @"WXMessageBubbleSettingsDidChangeNotification";

static NSString * const WXMessageBubbleInfoKey = @"WXChatWallpaper.bubbleInfoEnabled";
static NSString * const WXMessageBubbleStatusModeKey = @"WXChatWallpaper.bubbleStatusMode";
static NSString * const WXMessageBubbleRoundedKey = @"WXChatWallpaper.roundedBubbles";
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

WXMessageBubbleStatusMode WXMessageBubbleStatusModeValue(void) { return WXMessageBubbleStatusModeReal; }
void WXSetMessageBubbleStatusMode(__unused WXMessageBubbleStatusMode mode) {
    // Migrate legacy fake-read preferences to real native status only.
    [[NSUserDefaults standardUserDefaults] setInteger:WXMessageBubbleStatusModeReal forKey:WXMessageBubbleStatusModeKey];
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


static void (*WXNativeSetModel)(id,SEL,id);
static void (*WXNativeLayout)(id,SEL);
static const void *WXLayoutDepthKey=&WXLayoutDepthKey;
static void WXRestoreCell(id cell) {
    WXRestoreMessagePresentation(cell);
    WXRestoreMessageReadability(cell);
    WXRestoreTelegramMessageScene(cell);
}
static void WXCellSetModel(id cell,SEL selector,id model) {
    @try { WXRestoreCell(cell); } @catch (NSException *e) { WXLogException(e,@"restore message before reuse"); }
    WXCaptureMessageModel(cell,nil);
    // Native exceptions retain native semantics; do not hide model failures.
    WXNativeSetModel(cell,selector,model);
    WXCaptureMessageModel(cell,model);
    [cell setNeedsLayout];
    WXScheduleMessagePresentation(cell);
}
static void WXCellLayout(id cell,SEL selector) {
    NSUInteger depth=[objc_getAssociatedObject(cell,WXLayoutDepthKey) unsignedIntegerValue];
    objc_setAssociatedObject(cell,WXLayoutDepthKey,@(depth+1),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        if (!depth) { WXRestoreCell(cell); }
        WXNativeLayout(cell,selector);
        if (!depth) {
            @try {
                if (![cell isKindOfClass:UITableViewCell.class] || ![(UITableViewCell *)cell isEditing]) { WXApplyTelegramMessageScene(cell,WXMessageModelForCell(cell)); }
                WXApplyMessageReadability(cell);
                // Coalesced at the table boundary after native child layouts.
                WXScheduleMessagePresentation(cell);
            } @catch (NSException *e) {
                WXRestoreCell(cell); WXLogException(e,@"message cell presentation");
            }
        }
    } @finally { objc_setAssociatedObject(cell,WXLayoutDepthKey,@(depth),OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}
void WXRefreshMessageBubbleLabels(void) {
    dispatch_async(dispatch_get_main_queue(),^{
        WXInvalidateMessagePresentations();
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) { continue; }
            for (UIWindow *window in ((UIWindowScene *)scene).windows) { [window setNeedsLayout]; }
        }
    });
}
void WXInstallMessageBubbleHooks(void) {
    WXInstallMessageTypography();
    static BOOL installed=NO;
    Class cls=NSClassFromString(@"ChatTableViewCell");
    if (installed || !cls) { return; }
    // A single pair of cell hooks owns the lifecycle. The obsolete image
    // stretching, per-cell labels and natural-frame caches are gone.
    BOOL model=WXNativeSetModel!=NULL || WXSwizzleInstanceMethod(cls,NSSelectorFromString(@"setViewModel:"),(IMP)WXCellSetModel,(IMP *)&WXNativeSetModel);
    BOOL layout=WXNativeLayout!=NULL || WXSwizzleInstanceMethod(cls,@selector(layoutSubviews),(IMP)WXCellLayout,(IMP *)&WXNativeLayout);
    installed=model && layout;
    if (!installed) { WXLog(@"统一消息挂钩安装失败: model=%d layout=%d",model,layout); return; }
    WXInstallMessagePresentationHooks();
    WXSetMessageBubbleStatusMode(WXMessageBubbleStatusModeReal);
    for (NSNotificationName notification in @[WXMessageBubbleSettingsDidChangeNotification,WXWallpaperConfigDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:notification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { WXRefreshMessageBubbleLabels(); }];
    }
    WXLog(@"消息实体布局引擎已安装：单一生命周期挂钩，真实状态，无拉伸背景");
}
