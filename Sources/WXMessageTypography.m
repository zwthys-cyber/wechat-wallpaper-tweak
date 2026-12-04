#import "WXMessageTypography.h"
#import <math.h>
#import "WXCommon.h"
#import "WXTelegramScene.h"
#import "WXMessageBubbleHook.h"

static NSString * const WXFontSizeKey = @"WXChatWallpaper.messageFontSize";
CGFloat WXMessageFontSize(void) {
    NSNumber *value = [[NSUserDefaults standardUserDefaults] objectForKey:WXFontSizeKey];
    CGFloat size = value == nil ? 14.0 : value.doubleValue;
    return size == 0.0 ? 0.0 : MIN(20.0, MAX(12.0, size));
}
void WXSetMessageFontSize(CGFloat size) {
    if (!isfinite(size)) { return; }
    [[NSUserDefaults standardUserDefaults] setDouble:(size == 0.0 ? 0.0 : MIN(20.0, MAX(12.0, size))) forKey:WXFontSizeKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:WXMessageBubbleSettingsDidChangeNotification object:nil];
}
void WXInstallMessageTypography(void) {
    static BOOL installed = NO;
    Class cls = NSClassFromString(@"TextMessageViewModel");
    SEL selector = NSSelectorFromString(@"contentTextFont");
    Method method = class_getInstanceMethod(cls, selector);
    if (installed || method == NULL || method_getNumberOfArguments(method) != 2) { return; }
    char returnType[32] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    if (returnType[0] != '@') { return; }
    UIFont *(*original)(id, SEL) = (void *)method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^UIFont *(id model) {
        UIFont *font = original(model, selector);
        CGFloat size = WXMessageFontSize();
        if (!WXTelegramSceneEnabled() || size == 0.0 || ![font isKindOfClass:[UIFont class]]) { return font; }
        // The model supplies this font during native text measurement. Keep
        // its descriptor (face, weight, traits) rather than scaling cell views.
        return [UIFont fontWithDescriptor:font.fontDescriptor size:size];
    });
    installed = WXSwizzleInstanceMethod(cls, selector, replacement, NULL);
    if (installed) { WXLog(@"消息字号入口已安装，size=%.1f（0=跟随微信）", WXMessageFontSize()); }
}
