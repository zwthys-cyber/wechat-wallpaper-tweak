#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>
#import <objc/message.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const WXWallpaperConfigDidChangeNotification;
FOUNDATION_EXPORT NSString *WXWallpaperVersion(void);
FOUNDATION_EXPORT NSString *WXWallpaperLogPath(void);

FOUNDATION_EXPORT UIColor *WXColorFromHex(NSString *hex);
FOUNDATION_EXPORT BOOL WXIsDarkInterface(void);

FOUNDATION_EXPORT void WXLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
FOUNDATION_EXPORT void WXInstallCrashLogger(void);
FOUNDATION_EXPORT void WXLogException(NSException *exception, NSString *context);

FOUNDATION_EXPORT UIImage * _Nullable WXDownscaleImage(UIImage *image, CGFloat maxDimension);
FOUNDATION_EXPORT UIImage * _Nullable WXBlurImage(UIImage *image, CGFloat radius);
FOUNDATION_EXPORT CGFloat WXImageAverageLuminance(UIImage *image);
FOUNDATION_EXPORT UIImage * _Nullable WXRenderGradientImage(NSArray<UIColor *> *colors, CGSize size);
FOUNDATION_EXPORT UIImage * _Nullable WXRenderSolidImage(UIColor *color, CGSize size);

FOUNDATION_EXPORT BOOL WXSwizzleInstanceMethod(Class cls, SEL selector, IMP replacement, IMP _Nullable * _Nullable original);
FOUNDATION_EXPORT UIViewController * _Nullable WXTopViewController(void);
FOUNDATION_EXPORT NSString *WXViewClassChain(UIView *view);
FOUNDATION_EXPORT NSString *WXGeometryDescription(CGRect rect);

FOUNDATION_EXPORT UIColor *WXBubbleFillColor(BOOL outgoing, BOOL dark);
FOUNDATION_EXPORT UIBezierPath * _Nullable WXBubbleBezierPath(CGRect bodyRect, BOOL outgoing);
FOUNDATION_EXPORT UIImage * _Nullable WXCheckmarkImage(BOOL doubleCheck, UIColor *color, CGFloat pointSize);

NS_ASSUME_NONNULL_END
