#import <UIKit/UIKit.h>

FOUNDATION_EXPORT BOOL WXTelegramSceneEnabled(void);
FOUNDATION_EXPORT void WXSetTelegramSceneEnabled(BOOL enabled);
FOUNDATION_EXPORT void WXApplyTelegramInputScene(UIViewController *controller);
FOUNDATION_EXPORT BOOL WXApplyTelegramMessageScene(id cell, id viewModel);
FOUNDATION_EXPORT BOOL WXRestoreTelegramMessageScene(id cell);
