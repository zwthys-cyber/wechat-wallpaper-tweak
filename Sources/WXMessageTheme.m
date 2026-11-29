#import "WXMessageTheme.h"
#import "WXCommon.h"
#import "WXMessageBubbleHook.h"
static NSString *WXThemeKey(BOOL dark) { return dark ? @"WXChatWallpaper.messageTheme.dark" : @"WXChatWallpaper.messageTheme.light"; }
static UIColor *WXThemeColor(NSDictionary *custom, NSString *role, NSString *fallback) {
    NSString *value=custom[role];
    return WXColorFromHex([value isKindOfClass:NSString.class] ? value : fallback);
}
@implementation WXMessageTheme
+ (instancetype)themeForOutgoing:(BOOL)outgoing traits:(UITraitCollection *)traits {
    BOOL dark=traits.userInterfaceStyle==UIUserInterfaceStyleDark;
    NSDictionary *custom=[[NSUserDefaults standardUserDefaults] dictionaryForKey:WXThemeKey(dark)] ?: @{};
    WXMessageTheme *t=[self new];
    t.fill=WXThemeColor(custom,outgoing?@"outgoing":@"incoming",dark?(outgoing?@"#274B3D":@"#252A30"):(outgoing?@"#E3FFC8":@"#FFFFFF"));
    t.text=WXThemeColor(custom,@"text",dark?@"#F2F4F5":@"#17191B");
    t.link=WXThemeColor(custom,@"link",dark?@"#8CC5FF":@"#3D6AA8");
    t.metadata=WXThemeColor(custom,@"metadata",dark?(outgoing?@"#A6D4AD":@"#AFB7C2"):(outgoing?@"#57834B":@"#858C96"));
    return t;
}
@end
void WXSetMessageThemeColor(NSString *hex, NSString *role, BOOL dark) {
    if (![@[@"outgoing",@"incoming",@"text",@"link",@"metadata"] containsObject:role]) { return; }
    NSRegularExpression *pattern=[NSRegularExpression regularExpressionWithPattern:@"^#[0-9A-Fa-f]{6}$" options:0 error:NULL];
    if ([pattern numberOfMatchesInString:hex options:0 range:NSMakeRange(0,hex.length)]!=1) { return; }
    NSMutableDictionary *values=[[[NSUserDefaults standardUserDefaults] dictionaryForKey:WXThemeKey(dark)] mutableCopy] ?: [NSMutableDictionary dictionary];
    values[role]=hex; [[NSUserDefaults standardUserDefaults] setObject:values forKey:WXThemeKey(dark)];
    [[NSNotificationCenter defaultCenter] postNotificationName:WXMessageBubbleSettingsDidChangeNotification object:nil];
}
void WXResetMessageTheme(BOOL dark) {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:WXThemeKey(dark)];
    [[NSNotificationCenter defaultCenter] postNotificationName:WXMessageBubbleSettingsDidChangeNotification object:nil];
}
