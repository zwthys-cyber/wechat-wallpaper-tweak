#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface WXWallpaperConfig : NSObject

@property (nonatomic, readonly) BOOL enabled;
@property (nonatomic, readonly) BOOL blur;
@property (nonatomic, readonly) BOOL motion;
@property (nonatomic, readonly, nullable) UIImage *image;
@property (nonatomic, readonly, copy) NSString *identifier;

+ (instancetype)sharedConfig;

- (void)reload;

- (BOOL)applyImage:(UIImage *)image
        identifier:(NSString *)identifier
              blur:(BOOL)blur
            motion:(BOOL)motion
      blurredImage:(nullable UIImage *)blurredImage
             error:(NSError * _Nullable * _Nullable)error;

- (nullable UIImage *)cachedBlurredImage;

- (void)clear;

- (void)setBlurEnabled:(BOOL)blur;
- (void)setMotionEnabled:(BOOL)motion;

- (void)requestBlurredImage:(void (^)(UIImage * _Nullable blurredImage))completion;

@end

NS_ASSUME_NONNULL_END
