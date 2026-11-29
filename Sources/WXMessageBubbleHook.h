#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const WXMessageBubbleSettingsDidChangeNotification;

FOUNDATION_EXPORT BOOL WXMessageBubbleInfoEnabled(void);
FOUNDATION_EXPORT void WXSetMessageBubbleInfoEnabled(BOOL enabled);

// Legacy enum values remain ABI-compatible; all preferences now resolve to Real.
typedef NS_ENUM(NSInteger, WXMessageBubbleStatusMode) {
    WXMessageBubbleStatusModeReal = 0,
    WXMessageBubbleStatusModeDoubleCheck = 1,
    WXMessageBubbleStatusModeSingleCheck = 2,
    WXMessageBubbleStatusModeReplied = 3,
};

FOUNDATION_EXPORT WXMessageBubbleStatusMode WXMessageBubbleStatusModeValue(void);
FOUNDATION_EXPORT void WXSetMessageBubbleStatusMode(WXMessageBubbleStatusMode mode);

FOUNDATION_EXPORT BOOL WXMessageBubbleRoundedBubblesEnabled(void);
FOUNDATION_EXPORT void WXSetMessageBubbleRoundedBubblesEnabled(BOOL enabled);

FOUNDATION_EXPORT void WXInstallMessageBubbleHooks(void);
FOUNDATION_EXPORT void WXRefreshMessageBubbleLabels(void);

NS_ASSUME_NONNULL_END
