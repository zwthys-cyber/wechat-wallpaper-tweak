#import <UIKit/UIKit.h>
#import "WXWallpaperItem.h"

NS_ASSUME_NONNULL_BEGIN

@interface WXWallpaperBackgroundView : UIView
- (void)refresh;
@end

@interface WXOptionButton : UIControl
- (instancetype)initWithTitle:(NSString *)title;
@property (nonatomic, assign, getter=isOn) BOOL on;
- (void)setOn:(BOOL)on animated:(BOOL)animated;
@end

@interface WXPreviewBubbleView : UIView
- (instancetype)initWithText:(NSString *)text time:(NSString *)time outgoing:(BOOL)outgoing;
@end

@interface WXWallpaperPageView : UIView
- (instancetype)initWithItem:(WXWallpaperItem *)item;
@property (nonatomic, strong, readonly) WXWallpaperItem *item;
- (void)setBlurEnabled:(BOOL)enabled;
- (void)setMotionEnabled:(BOOL)enabled;
- (nullable UIImage *)currentBlurredImage;
- (UIImage *)currentRenderedImage;
@end

NS_ASSUME_NONNULL_END
