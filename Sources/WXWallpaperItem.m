#import "WXWallpaperItem.h"
#import "WXCommon.h"

@interface WXWallpaperItem ()
@property (nonatomic, readwrite) WXWallpaperItemKind kind;
@property (nonatomic, readwrite, nullable) UIImage *image;
@property (nonatomic, readwrite, copy) NSArray<UIColor *> *colors;
@property (nonatomic, readwrite, copy) NSString *identifier;
@end

@implementation WXWallpaperItem

+ (instancetype)imageItemWithImage:(UIImage *)image identifier:(NSString *)identifier {
    WXWallpaperItem *item = [[WXWallpaperItem alloc] init];
    item.kind = WXWallpaperItemKindImage;
    item.image = image;
    item.colors = @[];
    item.identifier = identifier ?: [NSString stringWithFormat:@"image-%p", image];
    return item;
}

+ (instancetype)colorItemWithColor:(UIColor *)color identifier:(NSString *)identifier {
    WXWallpaperItem *item = [[WXWallpaperItem alloc] init];
    item.kind = WXWallpaperItemKindColor;
    item.image = nil;
    item.colors = @[color];
    item.identifier = identifier ?: @"color";
    return item;
}

+ (instancetype)gradientItemWithColors:(NSArray<UIColor *> *)colors identifier:(NSString *)identifier {
    WXWallpaperItem *item = [[WXWallpaperItem alloc] init];
    item.kind = WXWallpaperItemKindGradient;
    item.image = nil;
    item.colors = colors.count > 0 ? colors : @[[UIColor blackColor]];
    item.identifier = identifier ?: @"gradient";
    return item;
}

- (UIImage *)renderedImageForSize:(CGSize)size {
    if (self.image != nil) {
        return self.image;
    }
    if (self.kind == WXWallpaperItemKindColor && self.colors.count == 1) {
        return WXRenderSolidImage(self.colors.firstObject, size);
    }
    return WXRenderGradientImage(self.colors, size);
}

+ (NSArray<WXWallpaperItem *> *)paletteItems {
    static NSArray<WXWallpaperItem *> *items = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSArray<NSString *> *colorHexes = @[
            @"#07C160", @"#10AEFF", @"#2E8BFF", @"#5856D6", @"#AF52DE",
            @"#FF2D55", @"#FF3B30", @"#FF9500", @"#FFCC00", @"#34C759",
            @"#00C7BE", @"#5AC8FA", @"#8E8E93", @"#1C1C1E", @"#F2F2F7",
            @"#E8DCC8", @"#3A3A3C", @"#0A84FF", @"#BF5AF2", @"#FF6482"
        ];
        NSMutableArray<WXWallpaperItem *> *result = [NSMutableArray array];
        NSInteger index = 0;
        for (NSString *hex in colorHexes) {
            [result addObject:[WXWallpaperItem colorItemWithColor:WXColorFromHex(hex)
                                                       identifier:[NSString stringWithFormat:@"color-%ld", (long)index]]];
            index++;
        }

        NSArray<NSArray<NSString *> *> *gradients = @[
            @[@"#FF9A9E", @"#FAD0C4"],
            @[@"#A18CD1", @"#FBC2EB"],
            @[@"#84FAB0", @"#8FD3F4"],
            @[@"#F6D365", @"#FDA085"],
            @[@"#5EE7DF", @"#B490CA"],
            @[@"#D4FC79", @"#96E6A1"],
            @[@"#C2E9FB", @"#A1C4FD"],
            @[@"#FBC2EB", @"#A6C1EE"],
            @[@"#FFDEE9", @"#B5FFFC"],
            @[@"#FDCBF1", @"#E6DEE9"],
        ];
        index = 0;
        for (NSArray<NSString *> *hexes in gradients) {
            NSMutableArray<UIColor *> *colors = [NSMutableArray array];
            for (NSString *hex in hexes) {
                [colors addObject:WXColorFromHex(hex)];
            }
            [result addObject:[WXWallpaperItem gradientItemWithColors:colors
                                                           identifier:[NSString stringWithFormat:@"gradient-%ld", (long)index]]];
            index++;
        }
        items = result.copy;
    });
    return items;
}

@end
