#import <UIKit/UIKit.h>
id WXMessageModelForCell(id cell);
NSString *WXMessageIdentityForModel(id model);
void WXCaptureMessageModel(id cell, id model);
void WXRestoreMessagePresentation(id cell);
void WXScheduleMessagePresentation(id cell);
void WXInvalidateMessagePresentations(void);
// Synchronous entry used by the production coordinator and UIKit regressions.
void WXRenderMessageCells(NSArray<UITableViewCell *> *cells, UIView *host);
void WXInstallMessagePresentationHooks(void);
NSUInteger WXMessageRenderCount(UIView *host);
