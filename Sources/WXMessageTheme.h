#import <UIKit/UIKit.h>
@interface WXMessageTheme : NSObject
@property (nonatomic, strong) UIColor *fill;
@property (nonatomic, strong) UIColor *text;
@property (nonatomic, strong) UIColor *link;
@property (nonatomic, strong) UIColor *metadata;
+ (instancetype)themeForOutgoing:(BOOL)outgoing traits:(UITraitCollection *)traits;
@end
// Values are hex strings, persisted independently for light and dark mode.
// Supported roles: outgoing, incoming, text, link, metadata.
void WXSetMessageThemeColor(NSString *hex, NSString *role, BOOL dark);
void WXResetMessageTheme(BOOL dark);
