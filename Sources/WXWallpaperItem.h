#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, WXWallpaperItemKind) {
    WXWallpaperItemKindImage = 0,
    WXWallpaperItemKindColor,
    WXWallpaperItemKindGradient,
};

@interface WXWallpaperItem : NSObject

@property (nonatomic, readonly) WXWallpaperItemKind kind;
@property (nonatomic, readonly, nullable) UIImage *image;
@property (nonatomic, readonly, copy) NSArray<UIColor *> *colors;
@property (nonatomic, readonly, copy) NSString *identifier;

+ (instancetype)imageItemWithImage:(UIImage *)image identifier:(NSString *)identifier;
+ (instancetype)colorItemWithColor:(UIColor *)color identifier:(NSString *)identifier;
+ (instancetype)gradientItemWithColors:(NSArray<UIColor *> *)colors identifier:(NSString *)identifier;

- (UIImage *)renderedImageForSize:(CGSize)size;

+ (NSArray<WXWallpaperItem *> *)paletteItems;

@end

NS_ASSUME_NONNULL_END
