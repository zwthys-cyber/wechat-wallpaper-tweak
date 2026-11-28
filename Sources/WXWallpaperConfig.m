#import "WXWallpaperConfig.h"
#import "WXCommon.h"

static NSString * const WXConfigEnabledKey = @"WXChatWallpaper.enabled";
static NSString * const WXConfigBlurKey = @"WXChatWallpaper.blur";
static NSString * const WXConfigMotionKey = @"WXChatWallpaper.motion";
static NSString * const WXConfigIdentifierKey = @"WXChatWallpaper.identifier";

@interface WXWallpaperConfig ()
@property (nonatomic, readwrite) BOOL enabled;
@property (nonatomic, readwrite) BOOL blur;
@property (nonatomic, readwrite) BOOL motion;
@property (nonatomic, readwrite, nullable) UIImage *image;
@property (nonatomic, readwrite, copy) NSString *identifier;
@end

@implementation WXWallpaperConfig {
    UIImage *_cachedBlurredImage;
    dispatch_queue_t _blurQueue;
    BOOL _didLoad;
}

+ (instancetype)sharedConfig {
    static WXWallpaperConfig *config = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        config = [[WXWallpaperConfig alloc] init];
    });
    return config;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _blurQueue = dispatch_queue_create("com.zwthys.wxchatwallpaper.blur", DISPATCH_QUEUE_SERIAL);
        _identifier = @"";
        [self reload];
    }
    return self;
}

- (NSString *)storageDirectory {
    NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = paths.firstObject ?: NSTemporaryDirectory();
    return [base stringByAppendingPathComponent:@"WXChatWallpaper"];
}

- (NSString *)imagePath {
    return [[self storageDirectory] stringByAppendingPathComponent:@"wallpaper.jpg"];
}

- (NSString *)blurredPath {
    return [[self storageDirectory] stringByAppendingPathComponent:@"wallpaper-blurred.jpg"];
}

- (void)ensureStorageDirectory {
    NSString *directory = [self storageDirectory];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:directory]) {
        [fm createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
    }
}

- (void)reload {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    _enabled = [defaults boolForKey:WXConfigEnabledKey];
    _blur = [defaults boolForKey:WXConfigBlurKey];
    _motion = [defaults boolForKey:WXConfigMotionKey];
    _identifier = [defaults stringForKey:WXConfigIdentifierKey] ?: @"";
    _cachedBlurredImage = nil;

    NSString *path = [self imagePath];
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
        _image = data.length > 0 ? [UIImage imageWithData:data] : nil;
    } else {
        _image = nil;
    }
    if (_image == nil) {
        _enabled = NO;
    }
    _didLoad = YES;
}

- (BOOL)applyImage:(UIImage *)image
        identifier:(NSString *)identifier
              blur:(BOOL)blur
            motion:(BOOL)motion
      blurredImage:(UIImage *)preparedBlurredImage
             error:(NSError **)error {
    if (image == nil) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:@"WXChatWallpaper" code:1 userInfo:@{ NSLocalizedDescriptionKey: @"图片为空" }];
        }
        return NO;
    }
    UIImage *prepared = WXDownscaleImage(image, 2048.0);
    NSData *data = UIImageJPEGRepresentation(prepared, 0.92);
    if (data.length == 0) {
        // Fall back to PNG for images without an alpha-less JPEG representation.
        data = UIImagePNGRepresentation(prepared);
    }
    if (data.length == 0) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:@"WXChatWallpaper" code:2 userInfo:@{ NSLocalizedDescriptionKey: @"图片编码失败" }];
        }
        return NO;
    }

    [self ensureStorageDirectory];
    NSString *path = [self imagePath];
    NSError *writeError = nil;
    if (![data writeToFile:path options:NSDataWritingAtomic error:&writeError]) {
        if (error != NULL) {
            *error = writeError;
        }
        WXLog(@"保存壁纸失败: %@", writeError);
        return NO;
    }

    [[NSFileManager defaultManager] removeItemAtPath:[self blurredPath] error:nil];
    _cachedBlurredImage = nil;

    if (blur) {
        UIImage *blurred = preparedBlurredImage;
        if (blurred == nil) {
            CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
            blurred = WXBlurImage(prepared, 30.0);
            WXLog(@"应用时生成模糊图耗时 %.3fs", CFAbsoluteTimeGetCurrent() - start);
        }
        if (blurred != nil) {
            @synchronized (self) {
                _cachedBlurredImage = blurred;
            }
            NSData *blurredData = UIImageJPEGRepresentation(blurred, 0.85);
            if (blurredData.length > 0) {
                [blurredData writeToFile:[self blurredPath] options:NSDataWritingAtomic error:nil];
            }
            WXLog(@"已缓存模糊壁纸 %.0fx%.0f", blurred.size.width, blurred.size.height);
        }
    }

    _image = prepared;
    _identifier = identifier ?: @"";
    _enabled = YES;
    _blur = blur;
    _motion = motion;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:YES forKey:WXConfigEnabledKey];
    [defaults setBool:blur forKey:WXConfigBlurKey];
    [defaults setBool:motion forKey:WXConfigMotionKey];
    [defaults setObject:_identifier forKey:WXConfigIdentifierKey];
    [defaults synchronize];

    WXLog(@"已保存壁纸 %@ (%lux%lu, blur=%d, motion=%d)", _identifier,
          (unsigned long)CGImageGetWidth(prepared.CGImage), (unsigned long)CGImageGetHeight(prepared.CGImage), blur, motion);

    [[NSNotificationCenter defaultCenter] postNotificationName:WXWallpaperConfigDidChangeNotification object:self];
    return YES;
}

- (void)clear {
    [[NSFileManager defaultManager] removeItemAtPath:[self imagePath] error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:[self blurredPath] error:nil];
    _cachedBlurredImage = nil;
    _image = nil;
    _identifier = @"";
    _enabled = NO;
    _blur = NO;
    _motion = NO;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults removeObjectForKey:WXConfigEnabledKey];
    [defaults removeObjectForKey:WXConfigBlurKey];
    [defaults removeObjectForKey:WXConfigMotionKey];
    [defaults removeObjectForKey:WXConfigIdentifierKey];
    [defaults synchronize];

    WXLog(@"已清除壁纸");
    [[NSNotificationCenter defaultCenter] postNotificationName:WXWallpaperConfigDidChangeNotification object:self];
}

- (void)setBlurEnabled:(BOOL)blur {
    _blur = blur;
    [[NSUserDefaults standardUserDefaults] setBool:blur forKey:WXConfigBlurKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:WXWallpaperConfigDidChangeNotification object:self];
}

- (void)setMotionEnabled:(BOOL)motion {
    _motion = motion;
    [[NSUserDefaults standardUserDefaults] setBool:motion forKey:WXConfigMotionKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:WXWallpaperConfigDidChangeNotification object:self];
}

- (UIImage *)cachedBlurredImage {
    @synchronized (self) {
        if (_cachedBlurredImage != nil) {
            return _cachedBlurredImage;
        }
    }
    NSString *cachePath = [self blurredPath];
    if (![[NSFileManager defaultManager] fileExistsAtPath:cachePath]) {
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfFile:cachePath options:NSDataReadingMappedIfSafe error:nil];
    UIImage *image = data.length > 0 ? [UIImage imageWithData:data] : nil;
    if (image != nil) {
        @synchronized (self) {
            _cachedBlurredImage = image;
        }
    }
    return image;
}

- (void)requestBlurredImage:(void (^)(UIImage * _Nullable))completion {
    if (completion == nil) {
        return;
    }
    UIImage *source = _image;
    if (source == nil) {
        completion(nil);
        return;
    }
    @synchronized (self) {
        if (_cachedBlurredImage != nil) {
            UIImage *cached = _cachedBlurredImage;
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(cached);
            });
            return;
        }
    }

    NSString *cachePath = [self blurredPath];
    if ([[NSFileManager defaultManager] fileExistsAtPath:cachePath]) {
        NSData *data = [NSData dataWithContentsOfFile:cachePath options:NSDataReadingMappedIfSafe error:nil];
        UIImage *cached = data.length > 0 ? [UIImage imageWithData:data] : nil;
        if (cached != nil) {
            @synchronized (self) {
                _cachedBlurredImage = cached;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(cached);
            });
            return;
        }
    }

    dispatch_async(_blurQueue, ^{
        UIImage *blurred = WXBlurImage(source, 30.0);
        if (blurred != nil) {
            @synchronized (self) {
                self->_cachedBlurredImage = blurred;
            }
            [self ensureStorageDirectory];
            NSData *blurredData = UIImageJPEGRepresentation(blurred, 0.85);
            if (blurredData.length > 0) {
                [blurredData writeToFile:cachePath options:NSDataWritingAtomic error:nil];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(blurred);
        });
    });
}

@end
