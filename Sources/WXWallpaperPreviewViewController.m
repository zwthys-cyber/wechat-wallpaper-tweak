#import "WXWallpaperPreviewViewController.h"
#import "WXWallpaperViews.h"
#import "WXWallpaperConfig.h"
#import "WXCommon.h"
#include <math.h>

@interface WXWallpaperPreviewViewController () <UIScrollViewDelegate>
@property (nonatomic, copy) NSArray<WXWallpaperItem *> *items;
@property (nonatomic, assign) NSInteger selectedIndex;
@property (nonatomic, assign) BOOL blurEnabled;
@property (nonatomic, assign) BOOL motionEnabled;
@property (nonatomic, strong) UIScrollView *pager;
@property (nonatomic, strong) NSMutableArray<WXWallpaperPageView *> *pages;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *shareButton;
@property (nonatomic, strong) WXOptionButton *blurButton;
@property (nonatomic, strong) WXOptionButton *motionButton;
@property (nonatomic, strong) UIButton *applyButton;
@property (nonatomic, strong) WXPreviewBubbleView *incomingBubble;
@property (nonatomic, strong) WXPreviewBubbleView *outgoingBubble;
@property (nonatomic, assign) BOOL didSetInitialOffset;
@end

@implementation WXWallpaperPreviewViewController

- (instancetype)initWithItems:(NSArray<WXWallpaperItem *> *)items
                selectedIndex:(NSInteger)selectedIndex
                         blur:(BOOL)blur
                       motion:(BOOL)motion {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _items = items.count > 0 ? items.copy : @[[WXWallpaperItem colorItemWithColor:[UIColor blackColor] identifier:@"fallback"]];
        _selectedIndex = MAX(0, MIN(selectedIndex, (NSInteger)_items.count - 1));
        _blurEnabled = blur;
        _motionEnabled = motion;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];

    self.pager = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    self.pager.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.pager.pagingEnabled = YES;
    self.pager.showsHorizontalScrollIndicator = NO;
    self.pager.showsVerticalScrollIndicator = NO;
    self.pager.bounces = YES;
    self.pager.alwaysBounceHorizontal = YES;
    self.pager.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.pager.delegate = self;
    [self.view addSubview:self.pager];

    self.pages = [NSMutableArray arrayWithCapacity:self.items.count];
    for (WXWallpaperItem *item in self.items) {
        WXWallpaperPageView *page = [[WXWallpaperPageView alloc] initWithItem:item];
        [self.pager addSubview:page];
        [self.pages addObject:page];
    }

    [self buildOverlay];
    [self updateControlState];
}

- (void)buildOverlay {
    self.closeButton = [self circleButtonWithSymbol:@"xmark" action:@selector(close)];
    [self.view addSubview:self.closeButton];

    self.shareButton = [self circleButtonWithSymbol:@"square.and.arrow.up" action:@selector(share)];
    [self.view addSubview:self.shareButton];

    self.incomingBubble = [[WXPreviewBubbleView alloc] initWithText:@"向左或向右滑动以预览更多壁纸"
                                                               time:@"02:20"
                                                           outgoing:NO];
    [self.view addSubview:self.incomingBubble];

    self.outgoingBubble = [[WXPreviewBubbleView alloc] initWithText:@"点击“减弱动态效果”然后试着倾斜您的设备"
                                                               time:@"02:20"
                                                           outgoing:YES];
    [self.view addSubview:self.outgoingBubble];

    self.blurButton = [[WXOptionButton alloc] initWithTitle:@"模糊"];
    [self.blurButton addTarget:self action:@selector(toggleBlur) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.blurButton];

    self.motionButton = [[WXOptionButton alloc] initWithTitle:@"动态效果"];
    [self.motionButton addTarget:self action:@selector(toggleMotion) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.motionButton];

    self.applyButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.applyButton setTitle:@"应用于所有聊天" forState:UIControlStateNormal];
    [self.applyButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.applyButton.titleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
    self.applyButton.backgroundColor = [UIColor colorWithWhite:0.22 alpha:0.55];
    self.applyButton.layer.cornerRadius = 25.0;
    self.applyButton.clipsToBounds = YES;
    [self.applyButton addTarget:self action:@selector(applyToAllChats) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.applyButton];

    self.blurButton.on = self.blurEnabled;
    self.motionButton.on = self.motionEnabled;
}

- (UIButton *)circleButtonWithSymbol:(NSString *)symbol action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImage *image = [UIImage systemImageNamed:symbol
                            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16.0 weight:UIImageSymbolWeightSemibold]];
    [button setImage:image forState:UIControlStateNormal];
    button.tintColor = [UIColor whiteColor];
    button.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.28];
    button.layer.cornerRadius = 19.0;
    button.clipsToBounds = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    CGRect bounds = self.view.bounds;
    CGFloat width = CGRectGetWidth(bounds);
    CGFloat height = CGRectGetHeight(bounds);
    if (width < 1.0 || height < 1.0) {
        return;
    }

    self.pager.frame = bounds;
    self.pager.contentSize = CGSizeMake(width * self.pages.count, height);
    for (NSInteger index = 0; index < self.pages.count; index++) {
        WXWallpaperPageView *page = self.pages[index];
        page.frame = CGRectMake(width * index, 0.0, width, height);
    }

    if (!self.didSetInitialOffset) {
        self.didSetInitialOffset = YES;
        self.pager.contentOffset = CGPointMake(width * self.selectedIndex, 0.0);
        [self updatePageAtIndex:self.selectedIndex blur:self.blurEnabled motion:self.motionEnabled];
    }

    UIEdgeInsets safeInsets = self.view.safeAreaInsets;
    CGFloat top = safeInsets.top + 10.0;
    self.closeButton.frame = CGRectMake(16.0, top, 38.0, 38.0);
    self.shareButton.frame = CGRectMake(width - 16.0 - 38.0, top, 38.0, 38.0);

    CGSize incomingSize = self.incomingBubble.bounds.size;
    CGSize outgoingSize = self.outgoingBubble.bounds.size;

    CGFloat applyHeight = 50.0;
    CGFloat applyY = height - safeInsets.bottom - 22.0 - applyHeight;
    self.applyButton.frame = CGRectMake(16.0, applyY, width - 32.0, applyHeight);

    CGSize blurSize = self.blurButton.intrinsicContentSize;
    CGSize motionSize = self.motionButton.intrinsicContentSize;
    CGFloat togglesGap = 10.0;
    CGFloat togglesWidth = blurSize.width + togglesGap + motionSize.width;
    CGFloat togglesY = applyY - 14.0 - 38.0;
    self.blurButton.frame = CGRectMake(floor((width - togglesWidth) / 2.0), togglesY, blurSize.width, 38.0);
    self.motionButton.frame = CGRectMake(CGRectGetMaxX(self.blurButton.frame) + togglesGap, togglesY, motionSize.width, 38.0);

    CGFloat outgoingX = width - 16.0 - outgoingSize.width;
    CGFloat outgoingY = togglesY - 10.0 - outgoingSize.height;
    self.outgoingBubble.frame = CGRectMake(outgoingX, outgoingY, outgoingSize.width, outgoingSize.height);

    CGFloat incomingY = outgoingY - 6.0 - incomingSize.height;
    self.incomingBubble.frame = CGRectMake(16.0, incomingY, incomingSize.width, incomingSize.height);
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (BOOL)prefersStatusBarHidden {
    return NO;
}

#pragma mark - Paging

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    [self updateIndexFromScrollView];
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView {
    [self updateIndexFromScrollView];
}

- (void)updateIndexFromScrollView {
    CGFloat width = CGRectGetWidth(self.pager.bounds);
    if (width <= 0.0) {
        return;
    }
    NSInteger index = (NSInteger)llround(self.pager.contentOffset.x / width);
    index = MAX(0, MIN(index, (NSInteger)self.pages.count - 1));
    if (index == self.selectedIndex) {
        return;
    }
    WXWallpaperPageView *oldPage = self.pages[self.selectedIndex];
    [oldPage setBlurEnabled:NO];
    [oldPage setMotionEnabled:NO];
    self.selectedIndex = index;
    [self updatePageAtIndex:index blur:self.blurEnabled motion:self.motionEnabled];
}

- (void)updatePageAtIndex:(NSInteger)index blur:(BOOL)blur motion:(BOOL)motion {
    if (index < 0 || index >= (NSInteger)self.pages.count) {
        return;
    }
    WXWallpaperPageView *page = self.pages[index];
    [page setBlurEnabled:blur];
    [page setMotionEnabled:motion];
}

#pragma mark - Controls

- (void)updateControlState {
    self.blurButton.on = self.blurEnabled;
    self.motionButton.on = self.motionEnabled;
}

- (void)toggleBlur {
    self.blurEnabled = !self.blurEnabled;
    [self updateControlState];
    WXWallpaperPageView *page = self.pages[self.selectedIndex];
    [page setBlurEnabled:self.blurEnabled];
    UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [haptic impactOccurred];
}

- (void)toggleMotion {
    WXLog(@"toggleMotion begin, current=%d", self.motionEnabled);
    @try {
        self.motionEnabled = !self.motionEnabled;
        [self updateControlState];
        WXLog(@"toggleMotion control state done, enabled=%d", self.motionEnabled);
        WXWallpaperPageView *page = self.pages[self.selectedIndex];
        WXLog(@"toggleMotion page=%@", NSStringFromClass(page.class));
        [page setMotionEnabled:self.motionEnabled];
        WXLog(@"toggleMotion page setMotionEnabled done");
        UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [haptic impactOccurred];
        WXLog(@"toggleMotion haptic done");

        if (self.motionEnabled && UIAccessibilityIsReduceMotionEnabled()) {
            [self showToast:@"系统已开启“减弱动态效果”，倾斜效果可能无效"];
        }
        WXLog(@"toggleMotion end");
    } @catch (NSException *exception) {
        WXLogException(exception, @"toggleMotion");
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"动态效果出错"
                                                                       message:exception.reason ?: @"未知错误"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}

#pragma mark - Actions

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)share {
    WXWallpaperPageView *page = self.pages[self.selectedIndex];
    UIImage *image = [page currentRenderedImage];
    if (image == nil) {
        [self showToast:@"无法生成图片"];
        return;
    }
    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[image] applicationActivities:nil];
    UIPopoverPresentationController *popover = activity.popoverPresentationController;
    if (popover != nil) {
        popover.sourceView = self.shareButton;
        popover.sourceRect = self.shareButton.bounds;
    }
    [self presentViewController:activity animated:YES completion:nil];
}

- (void)applyToAllChats {
    WXWallpaperItem *item = self.items[self.selectedIndex];
    CGSize renderSize = CGSizeMake(1290.0, 2796.0);
    UIImage *image = [item renderedImageForSize:renderSize];
    if (image == nil) {
        [self showToast:@"无法生成壁纸"];
        return;
    }
    WXWallpaperPageView *currentPage = self.pages[self.selectedIndex];
    UIImage *blurredImage = [currentPage currentBlurredImage];
    NSError *error = nil;
    BOOL success = [[WXWallpaperConfig sharedConfig] applyImage:image
                                                     identifier:item.identifier
                                                           blur:self.blurEnabled
                                                         motion:self.motionEnabled
                                                   blurredImage:blurredImage
                                                          error:&error];
    if (!success) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"应用失败"
                                                                       message:error.localizedDescription ?: @"请重试"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    [self showToast:@"已应用于所有聊天"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self dismissViewControllerAnimated:YES completion:nil];
    });
}

- (void)showToast:(NSString *)text {
    UILabel *toast = [[UILabel alloc] initWithFrame:CGRectZero];
    toast.text = text;
    toast.font = [UIFont systemFontOfSize:14.0];
    toast.textColor = [UIColor whiteColor];
    toast.textAlignment = NSTextAlignmentCenter;
    toast.numberOfLines = 0;
    toast.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.72];
    toast.layer.cornerRadius = 18.0;
    toast.clipsToBounds = YES;
    CGSize size = [toast sizeThatFits:CGSizeMake(CGRectGetWidth(self.view.bounds) - 80.0, CGFLOAT_MAX)];
    toast.frame = CGRectMake((CGRectGetWidth(self.view.bounds) - size.width - 40.0) / 2.0,
                             CGRectGetHeight(self.view.bounds) / 2.0 - 20.0,
                             size.width + 40.0,
                             size.height + 24.0);
    toast.alpha = 0.0;
    [self.view addSubview:toast];
    [UIView animateWithDuration:0.2 animations:^{
        toast.alpha = 1.0;
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.25 delay:1.4 options:0 animations:^{
            toast.alpha = 0.0;
        } completion:^(BOOL finished2) {
            [toast removeFromSuperview];
        }];
    }];
}

@end
