#import <UIKit/UIKit.h>
#import "WXCommon.h"
#import "WXTelegramScene.h"
#import "WXMessageReadability.h"
#import "WXMessageBubbleHook.h"
#import "WXWallpaperConfig.h"

NSNotificationName const WXMessageBubbleSettingsDidChangeNotification = @"WXMessageBubbleSettingsDidChangeNotification";
@implementation WXWallpaperConfig
+ (instancetype)sharedConfig { static id config; if (config == nil) config = [self new]; return config; }
- (BOOL)enabled { return YES; }
- (UIImage *)image { static UIImage *image; if (image == nil) image = [UIImage new]; return image; }
@end

// Model the native hierarchy confirmed by the user's device logs. No WeChat
// binary or message contents are needed for these UIKit interaction checks.
@interface MMHeadImageView : UIView @end
@implementation MMHeadImageView @end
@interface SceneMessage : NSObject
@property (nonatomic, copy) NSString *m_nsFromUsr;
@property (nonatomic, copy) NSString *m_nsToUsr;
@end
@implementation SceneMessage @end
@interface SceneModel : NSObject
@property (nonatomic, strong) SceneMessage *messageWrap;
@property (nonatomic) BOOL isSender;
@end
@implementation SceneModel @end
@interface TextMessageCellView : UIView
@property (nonatomic, strong) UIView *bubble;
- (UIView *)getBgImageView;
@end
@implementation TextMessageCellView
- (UIView *)getBgImageView { return self.bubble; }
@end
@interface SceneCell : NSObject
@property (nonatomic, strong) UIView *cellView;
@property (nonatomic, strong) SceneModel *viewModel;
@end
@implementation SceneCell @end
@interface SceneOpaqueCell : NSObject
@property (nonatomic, strong) UIView *cellView;
@end
@implementation SceneOpaqueCell @end
@interface InputToolContainerView : UIView @end
@implementation InputToolContainerView @end
@interface InputToolViewBar : UIView @end
@implementation InputToolViewBar @end
@interface ChatTimeCellView : UIView @end
@implementation ChatTimeCellView @end

static void Check(BOOL condition, const char *message) {
    if (!condition) { fprintf(stderr, "FAIL: %s\n", message); exit(1); }
}
static void RunSceneChecks(void) {
    WXSetTelegramSceneEnabled(YES);
    TextMessageCellView *root = [[TextMessageCellView alloc] initWithFrame:CGRectMake(0, 0, 430, 57)];
    UIView *body = [[UIView alloc] initWithFrame:CGRectMake(64, 5, 117, 40)];
    root.bubble = [[UIImageView alloc] initWithFrame:CGRectMake(-5, 0, 122, 40)];
    [body addSubview:root.bubble];
    [root addSubview:body];
    MMHeadImageView *avatar = [[MMHeadImageView alloc] initWithFrame:CGRectMake(9, 2, 46, 46)];
    [root addSubview:avatar];
    UIButton *messageAction = [[UIButton alloc] initWithFrame:CGRectMake(12, 10, 93, 20)];
    [body addSubview:messageAction];
    SceneCell *cell = [SceneCell new]; cell.cellView = root;
    SceneModel *model = [SceneModel new]; cell.viewModel = model;
    model.messageWrap = [SceneMessage new];
    model.messageWrap.m_nsFromUsr = @"peer"; model.messageWrap.m_nsToUsr = @"self";
    CGRect originalBody = body.frame, originalImage = root.bubble.frame;
    Check(WXApplyTelegramMessageScene(cell, model), "personal text scene applies");
    Check(avatar.hidden && body.frame.origin.x == 12, "incoming message reaches left gutter");
    Check(messageAction.superview == body && messageAction.userInteractionEnabled, "native action remains attached");
    // Simulate the timestamp hook widening the background after alignment.
    root.bubble.frame = CGRectMake(-5, 0, 160, 40);
    Check(WXRestoreTelegramMessageScene(cell), "scene state restores before reuse");
    Check(CGRectEqualToRect(body.frame, originalBody) && CGRectEqualToRect(root.bubble.frame, originalImage), "native geometry restores");
    Check(!avatar.hidden, "avatar restores");
    model.isSender = YES;
    Check(WXApplyTelegramMessageScene(cell, model) && CGRectGetMaxX(body.frame) == 418, "outgoing edge stays anchored");
    WXRestoreTelegramMessageScene(cell);
    model.messageWrap.m_nsToUsr = @"group@chatroom";
    Check(!WXApplyTelegramMessageScene(cell, model) && !avatar.hidden, "group avatars remain native");
    model.messageWrap.m_nsToUsr = @"self";
    WXSetTelegramSceneEnabled(NO);
    Check(!WXApplyTelegramMessageScene(cell, model), "disabled scene does not change messages");

    WXSetTelegramSceneEnabled(YES);
    SceneOpaqueCell *opaqueCell = [SceneOpaqueCell new]; opaqueCell.cellView = root;
    Check(WXApplyTelegramMessageScene(opaqueCell, model) && avatar.hidden, "captured model works without a native getter");
    WXRestoreTelegramMessageScene(opaqueCell);
    UIViewController *controller = [UIViewController new];
    controller.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 430, 932)];
    // The full-screen MMInputToolView wrapper caused the 0.5.0 blank screen.
    UIView *fullScreenInput = [[UIView alloc] initWithFrame:controller.view.bounds];
    fullScreenInput.backgroundColor = [UIColor clearColor];
    [controller.view addSubview:fullScreenInput];
    InputToolContainerView *input = [[InputToolContainerView alloc] initWithFrame:CGRectMake(0, 845, 430, 87)];
    input.backgroundColor = [UIColor whiteColor];
    [fullScreenInput addSubview:input];
    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleLight]];
    blur.frame = input.bounds; [input addSubview:blur];
    InputToolViewBar *bar = [[InputToolViewBar alloc] initWithFrame:CGRectMake(0, 0, 430, 53)];
    [input addSubview:bar];
    UIView *field = [[UIView alloc] initWithFrame:CGRectMake(54, 6, 280, 40)];
    field.layer.cornerRadius = 8; [bar addSubview:field];
    UIImageView *fieldSkin = [[UIImageView alloc] initWithFrame:field.bounds];
    [field addSubview:fieldSkin];
    UIButton *nativeButton = [[UIButton alloc] initWithFrame:CGRectMake(390, 6, 36, 40)];
    [bar addSubview:nativeButton];
    WXApplyTelegramInputScene(controller); [input layoutIfNeeded];
    Check(CGColorGetAlpha(fullScreenInput.backgroundColor.CGColor) == 0, "full-screen input remains transparent");
    Check(!fullScreenInput.hidden && !input.hidden && !bar.hidden, "native input containers remain visible");
    Check(fieldSkin.alpha == 0, "native field decoration does not double the new pill");
    Check(blur.alpha == 0 && field.layer.cornerRadius == 20, "only bottom input styling applies");
    Check(nativeButton.superview == bar && nativeButton.userInteractionEnabled, "input button action stays native");
    for (int i = 0; i < 3; i++) { [input setNeedsLayout]; [input layoutIfNeeded]; }
    WXSetTelegramSceneEnabled(NO); WXApplyTelegramInputScene(controller); [input layoutIfNeeded];
    Check(fieldSkin.alpha == 1, "native field decoration restores");
    Check(blur.alpha == 1 && field.layer.cornerRadius == 8, "input properties restore on disable");
    Check([input.backgroundColor isEqual:[UIColor whiteColor]], "native bottom color restores");

    WXSetTelegramSceneEnabled(YES); WXSetMessageReadabilityEnabled(YES);
    ChatTimeCellView *dateRoot = [[ChatTimeCellView alloc] initWithFrame:CGRectMake(0, 0, 430, 43)];
    UILabel *date = [[UILabel alloc] initWithFrame:CGRectMake(10, 10, 410, 20)];
    date.text = @"2025年2月6日"; date.textAlignment = NSTextAlignmentCenter;
    date.textColor = [UIColor darkGrayColor]; [dateRoot addSubview:date];
    SceneCell *dateCell = [SceneCell new]; dateCell.cellView = dateRoot;
    WXApplyMessageReadability(dateCell);
    Check(dateRoot.subviews.count == 2, "date backdrop is added without changing native label frame");
    UILabel *capsule = (UILabel *)dateRoot.subviews.lastObject;
    Check(capsule != date && !capsule.userInteractionEnabled && capsule.bounds.size.width < 410, "date capsule follows measured text");
    Check(fabs(capsule.center.y - CGRectGetMidY(dateRoot.bounds)) < 0.1, "date text and background share the same centered label");
    [dateRoot setNeedsLayout]; [dateRoot layoutIfNeeded];
    Check(!capsule.hidden && date.alpha == 0, "native date layout does not detach capsule from its text");
    WXRestoreMessageReadability(dateCell);
    Check(capsule.hidden && date.alpha == 1 && [date.textColor isEqual:[UIColor darkGrayColor]], "date appearance restores");
    NSAttributedString *originalDate = [[NSAttributedString alloc] initWithString:@"2025年2月6日" attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:14], NSForegroundColorAttributeName: [UIColor darkGrayColor]}];
    date.attributedText = originalDate;
    WXApplyMessageReadability(dateCell);
    WXRestoreMessageReadability(dateCell);
    Check([date.attributedText isEqualToAttributedString:originalDate], "attributed date runs restore exactly");
    Check([WXBubbleFillColor(YES, YES) isEqual:WXBubbleFillColor(YES, NO)], "outgoing native black text keeps a light fill in dark mode");
    NSString *marker = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/scene-checks-passed.txt"];
    [@"scene smoke checks passed" writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    NSLog(@"Scene smoke checks passed");
}
@interface SceneCheckApp : UIResponder <UIApplicationDelegate> @end
@implementation SceneCheckApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ RunSceneChecks(); exit(0); });
    return YES;
}
@end
int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([SceneCheckApp class])); }
}
