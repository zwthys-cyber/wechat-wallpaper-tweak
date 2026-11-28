#import "WXCommon.h"
#include <stdarg.h>
#include <sys/stat.h>
#include <execinfo.h>
#include <signal.h>
#include <unistd.h>
#include <fcntl.h>
#include <limits.h>
#include <string.h>
#include <stdio.h>

NSNotificationName const WXWallpaperConfigDidChangeNotification = @"WXWallpaperConfigDidChangeNotification";

NSString *WXWallpaperVersion(void) {
    return @"0.1.8";
}

NSString *WXWallpaperLogPath(void) {
    static NSString *path = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSArray<NSString *> *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
        NSString *dir = dirs.firstObject ?: NSTemporaryDirectory();
        path = [dir stringByAppendingPathComponent:@"WXChatWallpaper.log"];
    });
    return path;
}

static NSDateFormatter *WXLogDateFormatter(void) {
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    });
    return formatter;
}

void WXLog(NSString *format, ...) {
    if (format.length == 0) {
        return;
    }
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    NSLog(@"[WXChatWallpaper] %@", message);

    NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [WXLogDateFormatter() stringFromDate:[NSDate date]], message];
    NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
    if (data.length == 0) {
        return;
    }

    @synchronized (WXWallpaperLogPath()) {
        NSString *path = WXWallpaperLogPath();
        NSFileManager *fm = [NSFileManager defaultManager];
        if (![fm fileExistsAtPath:path]) {
            [fm createFileAtPath:path contents:nil attributes:nil];
        }
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
        if (handle == nil) {
            return;
        }
        @try {
            unsigned long long size = [handle seekToEndOfFile];
            if (size > 512 * 1024) {
                [handle closeFile];
                [fm removeItemAtPath:path error:nil];
                [fm createFileAtPath:path contents:data attributes:nil];
                return;
            }
            [handle writeData:data];
            [handle closeFile];
        } @catch (__unused NSException *exception) {
        }
    }
}

void WXLogException(NSException *exception, NSString *context) {
    WXLog(@"EXCEPTION %@: %@ | reason=%@ | stack=%@", context ?: @"", exception.name ?: @"", exception.reason ?: @"", exception.callStackSymbols ?: @[]);
}

#pragma mark - Crash logger

static char WXCrashLogPathBuffer[PATH_MAX];

static void WXUncaughtExceptionHandler(NSException *exception) {
    WXLogException(exception, @"UNCAUGHT EXCEPTION");
}

static void WXSignalHandler(int signalNumber) {
    char header[160];
    snprintf(header, sizeof(header), "\n===== CRASH SIGNAL %d =====\n", signalNumber);
    int fd = open(WXCrashLogPathBuffer, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd >= 0) {
        ssize_t ignored = write(fd, header, strlen(header));
        (void)ignored;
        void *frames[128];
        int frameCount = backtrace(frames, 128);
        backtrace_symbols_fd(frames, frameCount, fd);
        close(fd);
    }
    signal(signalNumber, SIG_DFL);
    raise(signalNumber);
}

void WXInstallCrashLogger(void) {
    NSString *path = WXWallpaperLogPath();
    const char *fsPath = path.fileSystemRepresentation;
    if (fsPath != NULL) {
        strlcpy(WXCrashLogPathBuffer, fsPath, sizeof(WXCrashLogPathBuffer));
    }
    NSSetUncaughtExceptionHandler(&WXUncaughtExceptionHandler);
    int signals[] = { SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP };
    for (size_t i = 0; i < sizeof(signals) / sizeof(signals[0]); i++) {
        signal(signals[i], WXSignalHandler);
    }
}

UIColor *WXColorFromHex(NSString *hex) {
    if (hex.length == 0) {
        return [UIColor colorWithWhite:0.5 alpha:1.0];
    }
    NSString *string = [hex stringByReplacingOccurrencesOfString:@"#" withString:@""];
    if ([string hasPrefix:@"0x"] || [string hasPrefix:@"0X"]) {
        string = [string substringFromIndex:2];
    }
    unsigned int value = 0;
    NSScanner *scanner = [NSScanner scannerWithString:string];
    if (![scanner scanHexInt:&value]) {
        return [UIColor colorWithWhite:0.5 alpha:1.0];
    }
    CGFloat a = 1.0;
    if (string.length == 8) {
        a = ((value >> 24) & 0xFF) / 255.0;
        value &= 0xFFFFFF;
        return [UIColor colorWithRed:((value >> 16) & 0xFF) / 255.0
                               green:((value >> 8) & 0xFF) / 255.0
                                blue:(value & 0xFF) / 255.0
                               alpha:a];
    }
    return [UIColor colorWithRed:((value >> 16) & 0xFF) / 255.0
                           green:((value >> 8) & 0xFF) / 255.0
                            blue:(value & 0xFF) / 255.0
                           alpha:1.0];
}

BOOL WXIsDarkInterface(void) {
    if (@available(iOS 13.0, *)) {
        return [UITraitCollection currentTraitCollection].userInterfaceStyle == UIUserInterfaceStyleDark;
    }
    return NO;
}

UIImage *WXDownscaleImage(UIImage *image, CGFloat maxDimension) {
    if (image == nil || maxDimension <= 0.0) {
        return image;
    }
    CGSize size = image.size;
    CGFloat largest = MAX(size.width, size.height);
    if (largest <= maxDimension) {
        return image;
    }
    CGFloat scale = maxDimension / largest;
    CGSize target = CGSizeMake(MAX(1.0, floor(size.width * scale)), MAX(1.0, floor(size.height * scale)));

    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0;
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:target format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [image drawInRect:CGRectMake(0.0, 0.0, target.width, target.height)];
    }];
}

UIImage *WXBlurImage(UIImage *image, CGFloat radius) {
    if (image == nil || radius <= 0.0) {
        return image;
    }
    UIImage *source = WXDownscaleImage(image, 1100.0);
    CGImageRef cgImage = source.CGImage;
    if (cgImage == NULL) {
        return image;
    }
    CIImage *input = [CIImage imageWithCGImage:cgImage];
    if (input == nil) {
        return image;
    }
    CIImage *clamped = [input imageByClampingToExtent];
    CIFilter *filter = [CIFilter filterWithName:@"CIGaussianBlur"];
    [filter setValue:clamped forKey:kCIInputImageKey];
    [filter setValue:@(radius) forKey:kCIInputRadiusKey];
    CIImage *output = filter.outputImage;
    if (output == nil) {
        return image;
    }
    CIImage *cropped = [output imageByCroppingToRect:input.extent];

    static CIContext *context = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        context = [CIContext contextWithOptions:@{ kCIContextUseSoftwareRenderer: @NO }];
    });
    CGImageRef result = [context createCGImage:cropped fromRect:input.extent];
    if (result == NULL) {
        return image;
    }
    UIImage *blurred = [UIImage imageWithCGImage:result scale:1.0 orientation:image.imageOrientation];
    CGImageRelease(result);
    return blurred;
}

CGFloat WXImageAverageLuminance(UIImage *image) {
    if (image == nil) {
        return 0.0;
    }
    CGImageRef cgImage = image.CGImage;
    if (cgImage == NULL) {
        return 0.0;
    }
    CIImage *input = [CIImage imageWithCGImage:cgImage];
    CIFilter *filter = [CIFilter filterWithName:@"CIAreaAverage"];
    [filter setValue:input forKey:kCIInputImageKey];
    [filter setValue:[CIVector vectorWithCGRect:input.extent] forKey:kCIInputExtentKey];
    CIImage *output = filter.outputImage;
    if (output == nil) {
        return 0.0;
    }
    uint8_t bitmap[4] = {0, 0, 0, 0};
    static CIContext *context = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        context = [CIContext contextWithOptions:@{ kCIContextUseSoftwareRenderer: @YES }];
    });
    [context render:output toBitmap:bitmap rowBytes:4 bounds:CGRectMake(0.0, 0.0, 1.0, 1.0) format:kCIFormatRGBA8 colorSpace:nil];
    CGFloat r = bitmap[0] / 255.0;
    CGFloat g = bitmap[1] / 255.0;
    CGFloat b = bitmap[2] / 255.0;
    return 0.299 * r + 0.587 * g + 0.114 * b;
}

UIImage *WXRenderGradientImage(NSArray<UIColor *> *colors, CGSize size) {
    if (size.width < 1.0 || size.height < 1.0) {
        return nil;
    }
    NSArray<UIColor *> *safeColors = colors.count > 0 ? colors : @[[UIColor colorWithWhite:0.2 alpha:1.0]];
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef c = context.CGContext;
        if (safeColors.count == 1) {
            [safeColors.firstObject setFill];
            CGContextFillRect(c, CGRectMake(0.0, 0.0, size.width, size.height));
            return;
        }
        NSMutableArray *cgColors = [NSMutableArray arrayWithCapacity:safeColors.count];
        for (UIColor *color in safeColors) {
            [cgColors addObject:(__bridge id)color.CGColor];
        }
        CGGradientRef gradient = CGGradientCreateWithColors(CGColorSpaceCreateDeviceRGB(), (__bridge CFArrayRef)cgColors, NULL);
        if (gradient != NULL) {
            CGContextDrawLinearGradient(c, gradient,
                                        CGPointMake(0.0, 0.0),
                                        CGPointMake(size.width, size.height),
                                        kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
            CGGradientRelease(gradient);
        } else {
            [safeColors.firstObject setFill];
            CGContextFillRect(c, CGRectMake(0.0, 0.0, size.width, size.height));
        }
    }];
}

UIImage *WXRenderSolidImage(UIColor *color, CGSize size) {
    if (size.width < 1.0 || size.height < 1.0) {
        return nil;
    }
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        CGContextFillRect(context.CGContext, CGRectMake(0.0, 0.0, size.width, size.height));
    }];
}

BOOL WXSwizzleInstanceMethod(Class cls, SEL selector, IMP replacement, IMP _Nullable *original) {
    if (cls == Nil || selector == NULL || replacement == NULL) {
        return NO;
    }
    Method method = class_getInstanceMethod(cls, selector);
    if (method == NULL) {
        return NO;
    }
    IMP previous = method_getImplementation(method);
    const char *types = method_getTypeEncoding(method);
    if (class_addMethod(cls, selector, replacement, types)) {
        // The method was inherited; the original implementation still lives on the superclass.
    } else {
        method_setImplementation(method, replacement);
    }
    if (original != NULL) {
        *original = previous;
    }
    return YES;
}

UIViewController *WXTopViewController(void) {
    UIWindow *keyWindow = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        for (UIWindow *window in windowScene.windows) {
            if (window.isKeyWindow) {
                keyWindow = window;
                break;
            }
        }
        if (keyWindow != nil) {
            break;
        }
    }
    UIViewController *controller = keyWindow.rootViewController;
    while (controller != nil) {
        UIViewController *next = controller.presentedViewController;
        if (next != nil) {
            controller = next;
            continue;
        }
        if ([controller isKindOfClass:[UINavigationController class]]) {
            controller = ((UINavigationController *)controller).visibleViewController;
            continue;
        }
        if ([controller isKindOfClass:[UITabBarController class]]) {
            controller = ((UITabBarController *)controller).selectedViewController;
            continue;
        }
        break;
    }
    return controller;
}

NSString *WXViewClassChain(UIView *view) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    UIView *current = view;
    NSInteger depth = 0;
    while (current != nil && depth < 4) {
        [parts addObject:NSStringFromClass(current.class)];
        current = current.superview;
        depth++;
    }
    return [parts componentsJoinedByString:@" < "];
}

NSString *WXGeometryDescription(CGRect rect) {
    return [NSString stringWithFormat:@"{%.1f,%.1f %.1fx%.1f}", rect.origin.x, rect.origin.y, rect.size.width, rect.size.height];
}
