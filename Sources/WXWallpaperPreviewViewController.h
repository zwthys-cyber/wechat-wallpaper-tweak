#import <UIKit/UIKit.h>
#import "WXWallpaperItem.h"

NS_ASSUME_NONNULL_BEGIN

@interface WXWallpaperPreviewViewController : UIViewController

- (instancetype)initWithItems:(NSArray<WXWallpaperItem *> *)items
                selectedIndex:(NSInteger)selectedIndex
                         blur:(BOOL)blur
                       motion:(BOOL)motion;

@end

NS_ASSUME_NONNULL_END
