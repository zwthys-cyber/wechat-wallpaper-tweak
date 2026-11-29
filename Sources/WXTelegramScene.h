#import <UIKit/UIKit.h>

FOUNDATION_EXPORT BOOL WXTelegramSceneEnabled(void);
FOUNDATION_EXPORT void WXSetTelegramSceneEnabled(BOOL enabled);
FOUNDATION_EXPORT void WXApplyTelegramInputScene(UIViewController *controller);
FOUNDATION_EXPORT BOOL WXApplyTelegramMessageScene(id cell);
FOUNDATION_EXPORT BOOL WXRestoreTelegramMessageScene(id cell);
