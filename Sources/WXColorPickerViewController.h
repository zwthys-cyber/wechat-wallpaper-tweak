#import <UIKit/UIKit.h>
#import "WXWallpaperItem.h"

NS_ASSUME_NONNULL_BEGIN

@interface WXColorPickerViewController : UIViewController

@property (nonatomic, copy, nullable) void (^onSelectItem)(WXWallpaperItem *item, NSArray<WXWallpaperItem *> *items, NSInteger index);

@end

NS_ASSUME_NONNULL_END
