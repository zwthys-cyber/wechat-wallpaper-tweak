#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const WXMessageBubbleSettingsDidChangeNotification;

FOUNDATION_EXPORT BOOL WXMessageBubbleInfoEnabled(void);
FOUNDATION_EXPORT void WXSetMessageBubbleInfoEnabled(BOOL enabled);

FOUNDATION_EXPORT BOOL WXMessageBubbleAlwaysCheckEnabled(void);
FOUNDATION_EXPORT void WXSetMessageBubbleAlwaysCheckEnabled(BOOL enabled);

FOUNDATION_EXPORT void WXInstallMessageBubbleHooks(void);
FOUNDATION_EXPORT void WXRefreshMessageBubbleLabels(void);

NS_ASSUME_NONNULL_END
