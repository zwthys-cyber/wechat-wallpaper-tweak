#import "WXMessageTheme.h"
#import "WXMessageTypography.h"
#import "WXWallpaperGalleryViewController.h"
#import "WXColorPickerViewController.h"
#import "WXWallpaperPreviewViewController.h"
#import "WXWallpaperConfig.h"
#import "WXWallpaperItem.h"
#import "WXCommon.h"
#import "WXMessageBubbleHook.h"
#import "WXMessageReadability.h"
#import "WXTelegramScene.h"
#import <PhotosUI/PhotosUI.h>

@interface WXWallpaperGalleryViewController () <PHPickerViewControllerDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *contentView;
@property (nonatomic, strong) UIView *currentCard;
@end

@implementation WXWallpaperGalleryViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"聊天壁纸";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationController.navigationBar.tintColor = [UIColor labelColor];
    self.navigationController.navigationBar.prefersLargeTitles = NO;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    NSArray<UIViewController *> *stack = self.navigationController.viewControllers;
    if (stack.firstObject == self) {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                                                  style:UIBarButtonItemStylePlain
                                                                                 target:self
                                                                                 action:@selector(close)];
    }
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"编辑"
                                                                               style:UIBarButtonItemStylePlain
                                                                              target:self
                                                                              action:@selector(showEditMenu)];

    [self buildLayout];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(configDidChange:)
                                                 name:WXWallpaperConfigDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)configDidChange:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self reloadCurrentCard];
    });
}

- (void)buildLayout {
    self.scrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.alwaysBounceVertical = YES;
    self.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAlways;
    [self.view addSubview:self.scrollView];

    self.contentView = [[UIView alloc] initWithFrame:CGRectZero];
    self.contentView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:self.contentView];

    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.contentView.leadingAnchor constraintEqualToAnchor:self.scrollView.leadingAnchor],
        [self.contentView.trailingAnchor constraintEqualToAnchor:self.scrollView.trailingAnchor],
        [self.contentView.topAnchor constraintEqualToAnchor:self.scrollView.topAnchor],
        [self.contentView.bottomAnchor constraintEqualToAnchor:self.scrollView.bottomAnchor],
        [self.contentView.widthAnchor constraintEqualToAnchor:self.scrollView.widthAnchor],
    ]];

    UIView *actionsCard = [[UIView alloc] initWithFrame:CGRectZero];
    actionsCard.translatesAutoresizingMaskIntoConstraints = NO;
    actionsCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    actionsCard.layer.cornerRadius = 12.0;
    [self.contentView addSubview:actionsCard];

    UIButton *colorButton = [self actionRowWithTitle:@"设置颜色" action:@selector(openColorPicker)];
    UIButton *photoButton = [self actionRowWithTitle:@"从图库中选择" action:@selector(openPhotoPicker)];

    UIView *separatorContainer = [[UIView alloc] initWithFrame:CGRectZero];
    separatorContainer.translatesAutoresizingMaskIntoConstraints = NO;
    separatorContainer.backgroundColor = [UIColor clearColor];
    UIView *separator = [[UIView alloc] initWithFrame:CGRectZero];
    separator.translatesAutoresizingMaskIntoConstraints = NO;
    separator.backgroundColor = [UIColor separatorColor];
    [separatorContainer addSubview:separator];
    [NSLayoutConstraint activateConstraints:@[
        [separatorContainer.heightAnchor constraintEqualToConstant:0.5],
        [separator.leadingAnchor constraintEqualToAnchor:separatorContainer.leadingAnchor constant:16.0],
        [separator.trailingAnchor constraintEqualToAnchor:separatorContainer.trailingAnchor],
        [separator.topAnchor constraintEqualToAnchor:separatorContainer.topAnchor],
        [separator.bottomAnchor constraintEqualToAnchor:separatorContainer.bottomAnchor],
    ]];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[colorButton, separatorContainer, photoButton]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 0.0;
    [actionsCard addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:actionsCard.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:actionsCard.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:actionsCard.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:actionsCard.bottomAnchor],
    ]];

    UILabel *footer = [[UILabel alloc] initWithFrame:CGRectZero];
    footer.translatesAutoresizingMaskIntoConstraints = NO;
    footer.text = @"你可以设置自定义背景图像并与朋友分享。";
    footer.font = [UIFont systemFontOfSize:12.5];
    footer.textColor = [UIColor secondaryLabelColor];
    footer.numberOfLines = 0;
    [self.contentView addSubview:footer];

    self.currentCard = [[UIView alloc] initWithFrame:CGRectZero];
    self.currentCard.translatesAutoresizingMaskIntoConstraints = NO;
    self.currentCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    self.currentCard.layer.cornerRadius = 12.0;
    [self.contentView addSubview:self.currentCard];

    [NSLayoutConstraint activateConstraints:@[
        [actionsCard.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:16.0],
        [actionsCard.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16.0],
        [actionsCard.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16.0],
        [colorButton.heightAnchor constraintEqualToConstant:50.0],
        [photoButton.heightAnchor constraintEqualToConstant:50.0],
        [footer.topAnchor constraintEqualToAnchor:actionsCard.bottomAnchor constant:10.0],
        [footer.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:28.0],
        [footer.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-28.0],
        [self.currentCard.topAnchor constraintEqualToAnchor:footer.bottomAnchor constant:20.0],
        [self.currentCard.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16.0],
        [self.currentCard.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16.0],
        [self.currentCard.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-32.0],
    ]];

    [self reloadCurrentCard];
}

- (UIButton *)actionRowWithTitle:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[UIColor systemBlueColor] forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:17.0];
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    button.contentEdgeInsets = UIEdgeInsetsMake(0.0, 16.0, 0.0, 16.0);
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)reloadCurrentCard {
    if (self.currentCard == nil) {
        return;
    }
    for (UIGestureRecognizer *gesture in self.currentCard.gestureRecognizers.copy) {
        [self.currentCard removeGestureRecognizer:gesture];
    }
    for (UIView *subview in self.currentCard.subviews.copy) {
        [subview removeFromSuperview];
    }

    WXWallpaperConfig *config = [WXWallpaperConfig sharedConfig];
    WXWallpaperItem *item = [self currentWallpaperItem];

    if (item == nil) {
        UILabel *title = [[UILabel alloc] initWithFrame:CGRectZero];
        title.translatesAutoresizingMaskIntoConstraints = NO;
        title.text = @"还没有设置聊天壁纸";
        title.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightMedium];
        title.textColor = [UIColor labelColor];
        title.textAlignment = NSTextAlignmentCenter;
        [self.currentCard addSubview:title];

        UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectZero];
        subtitle.translatesAutoresizingMaskIntoConstraints = NO;
        subtitle.text = @"选择一张照片或纯色 / 渐变背景";
        subtitle.font = [UIFont systemFontOfSize:13.0];
        subtitle.textColor = [UIColor secondaryLabelColor];
        subtitle.textAlignment = NSTextAlignmentCenter;
        [self.currentCard addSubview:subtitle];

        [NSLayoutConstraint activateConstraints:@[
            [title.topAnchor constraintEqualToAnchor:self.currentCard.topAnchor constant:56.0],
            [title.leadingAnchor constraintEqualToAnchor:self.currentCard.leadingAnchor constant:20.0],
            [title.trailingAnchor constraintEqualToAnchor:self.currentCard.trailingAnchor constant:-20.0],
            [subtitle.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:8.0],
            [subtitle.leadingAnchor constraintEqualToAnchor:self.currentCard.leadingAnchor constant:20.0],
            [subtitle.trailingAnchor constraintEqualToAnchor:self.currentCard.trailingAnchor constant:-20.0],
            [subtitle.bottomAnchor constraintEqualToAnchor:self.currentCard.bottomAnchor constant:-56.0],
        ]];
        return;
    }

    UIImageView *imageView = [[UIImageView alloc] initWithFrame:CGRectZero];
    imageView.translatesAutoresizingMaskIntoConstraints = NO;
    imageView.contentMode = UIViewContentModeScaleAspectFill;
    imageView.clipsToBounds = YES;
    imageView.layer.cornerRadius = 10.0;
    imageView.image = item.image ?: [item renderedImageForSize:CGSizeMake(600.0, 900.0)];
    [self.currentCard addSubview:imageView];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectZero];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"当前壁纸";
    title.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
    title.textColor = [UIColor labelColor];
    [self.currentCard addSubview:title];

    UILabel *detail = [[UILabel alloc] initWithFrame:CGRectZero];
    detail.translatesAutoresizingMaskIntoConstraints = NO;
    detail.text = [NSString stringWithFormat:@"模糊：%@   动态效果：%@",
                   config.blur ? @"开" : @"关", config.motion ? @"开" : @"关"];
    detail.font = [UIFont systemFontOfSize:13.0];
    detail.textColor = [UIColor secondaryLabelColor];
    [self.currentCard addSubview:detail];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(previewCurrentWallpaper)];
    [self.currentCard addGestureRecognizer:tap];

    [NSLayoutConstraint activateConstraints:@[
        [imageView.topAnchor constraintEqualToAnchor:self.currentCard.topAnchor constant:12.0],
        [imageView.leadingAnchor constraintEqualToAnchor:self.currentCard.leadingAnchor constant:12.0],
        [imageView.trailingAnchor constraintEqualToAnchor:self.currentCard.trailingAnchor constant:-12.0],
        [imageView.heightAnchor constraintEqualToConstant:210.0],
        [title.topAnchor constraintEqualToAnchor:imageView.bottomAnchor constant:12.0],
        [title.leadingAnchor constraintEqualToAnchor:self.currentCard.leadingAnchor constant:16.0],
        [title.trailingAnchor constraintEqualToAnchor:self.currentCard.trailingAnchor constant:-16.0],
        [detail.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:3.0],
        [detail.leadingAnchor constraintEqualToAnchor:self.currentCard.leadingAnchor constant:16.0],
        [detail.trailingAnchor constraintEqualToAnchor:self.currentCard.trailingAnchor constant:-16.0],
        [detail.bottomAnchor constraintEqualToAnchor:self.currentCard.bottomAnchor constant:-14.0],
    ]];
}

- (WXWallpaperItem *)currentWallpaperItem {
    WXWallpaperConfig *config = [WXWallpaperConfig sharedConfig];
    if (!config.enabled || config.image == nil) {
        return nil;
    }
    if (config.identifier.length > 0) {
        for (WXWallpaperItem *item in [WXWallpaperItem paletteItems]) {
            if ([item.identifier isEqualToString:config.identifier]) {
                return item;
            }
        }
    }
    return [WXWallpaperItem imageItemWithImage:config.image identifier:config.identifier];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self reloadCurrentCard];
}

#pragma mark - Actions

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)showMessageFontMenu {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"消息字号" message:@"14 pt 为默认小字号。修改后重新进入聊天生效。" preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSNumber *size in @[@14, @15, @16, @17, @0]) {
        NSString *title = size.doubleValue == 0 ? @"跟随微信" : [NSString stringWithFormat:@"%@ pt%@", size, size.intValue == 14 ? @"（默认）" : @""];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            WXSetMessageFontSize(size.doubleValue);
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)showMessageThemeMenu {
    BOOL dark=self.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
    UIAlertController *menu=[UIAlertController alertControllerWithTitle:(dark?@"深色消息配色":@"浅色消息配色") message:@"两种外观的配色分别保存。" preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *roles=@[@"outgoing",@"incoming",@"text",@"link",@"metadata"];
    NSArray *titles=@[@"发送气泡",@"接收气泡",@"正文",@"链接",@"时间与状态"];
    __weak typeof(self) weakSelf=self;
    for (NSUInteger index=0;index<roles.count;index++) {
        NSString *role=roles[index], *title=titles[index];
        [menu addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            UIAlertController *edit=[UIAlertController alertControllerWithTitle:title message:@"输入颜色，例如 #E3FFC8" preferredStyle:UIAlertControllerStyleAlert];
            [edit addTextFieldWithConfigurationHandler:^(UITextField *field) { field.placeholder=@"#RRGGBB"; field.autocapitalizationType=UITextAutocapitalizationTypeAllCharacters; }];
            [edit addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
            [edit addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *save) { WXSetMessageThemeColor(edit.textFields.firstObject.text ?: @"",role,dark); }]];
            [weakSelf presentViewController:edit animated:YES completion:nil];
        }]];
    }
    [menu addAction:[UIAlertAction actionWithTitle:@"恢复当前外观默认配色" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) { WXResetMessageTheme(dark); }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    menu.popoverPresentationController.barButtonItem=self.navigationItem.rightBarButtonItem;
    [self presentViewController:menu animated:YES completion:nil];
}

- (void)showEditMenu {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil
                                                                  message:@"状态图标仅使用微信可获得的发送中、失败或发送成功状态；不推断已读。"
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"清除当前壁纸"
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
        [weakSelf confirmClear];
    }]];
    BOOL scene = WXTelegramSceneEnabled();
    [sheet addAction:[UIAlertAction actionWithTitle:(scene ? @"关闭 Telegram 消息排列与悬浮输入栏" : @"开启 Telegram 消息排列与悬浮输入栏")
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
        WXSetTelegramSceneEnabled(!scene);
    }]];
    CGFloat messageSize = WXMessageFontSize();
    NSString *sizeTitle = messageSize == 0 ? @"消息字号：跟随微信" : [NSString stringWithFormat:@"消息字号：%.0f pt", messageSize];
    [sheet addAction:[UIAlertAction actionWithTitle:sizeTitle style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf showMessageFontMenu];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"消息配色" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [weakSelf showMessageThemeMenu]; }]];
    BOOL readability = WXMessageReadabilityEnabled();
    [sheet addAction:[UIAlertAction actionWithTitle:(readability ? @"关闭壁纸文字增强" : @"开启壁纸文字增强")
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
        WXSetMessageReadabilityEnabled(!readability);
    }]];
    BOOL infoEnabled = WXMessageBubbleInfoEnabled();
    [sheet addAction:[UIAlertAction actionWithTitle:(infoEnabled ? @"关闭气泡内时间/状态" : @"开启气泡内时间/状态")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        WXSetMessageBubbleInfoEnabled(!infoEnabled);
    }]];
    BOOL roundedBubbles = WXMessageBubbleRoundedBubblesEnabled();
    [sheet addAction:[UIAlertAction actionWithTitle:(roundedBubbles ? @"关闭圆角气泡（恢复微信原生）" : @"开启 Telegram 矢量气泡")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        WXSetMessageBubbleRoundedBubblesEnabled(!roundedBubbles);
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"诊断日志"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [weakSelf shareDiagnostics];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"关于"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"聊天壁纸"
                                                                       message:[NSString stringWithFormat:@"版本 %@\n为微信 8.0.80 移植的 Regram 风格聊天壁纸（模糊 / 动态效果）", WXWallpaperVersion()]
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [weakSelf presentViewController:alert animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UIPopoverPresentationController *popover = sheet.popoverPresentationController;
    if (popover != nil) {
        popover.barButtonItem = self.navigationItem.rightBarButtonItem;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)confirmClear {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清除聊天壁纸？"
                                                                   message:@"清除后所有聊天将恢复微信默认背景。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"清除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[WXWallpaperConfig sharedConfig] clear];
        [weakSelf reloadCurrentCard];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)shareDiagnostics {
    NSString *path = WXWallpaperLogPath();
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        [[NSData data] writeToFile:path atomically:YES];
    }
    NSURL *url = [NSURL fileURLWithPath:path];
    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    UIPopoverPresentationController *popover = activity.popoverPresentationController;
    if (popover != nil) {
        popover.barButtonItem = self.navigationItem.rightBarButtonItem;
    }
    [self presentViewController:activity animated:YES completion:nil];
}

- (void)openColorPicker {
    WXColorPickerViewController *picker = [[WXColorPickerViewController alloc] init];
    __weak typeof(self) weakSelf = self;
    picker.onSelectItem = ^(WXWallpaperItem *item, NSArray<WXWallpaperItem *> *items, NSInteger index) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf == nil) {
            return;
        }
        UIViewController *presented = strongSelf.navigationController.presentedViewController;
        void (^continueBlock)(void) = ^{
            [strongSelf.navigationController popToViewController:strongSelf animated:NO];
            WXWallpaperConfig *config = [WXWallpaperConfig sharedConfig];
            [strongSelf presentPreviewWithItems:items selectedIndex:index blur:config.blur motion:config.motion];
        };
        if (presented != nil) {
            [presented dismissViewControllerAnimated:YES completion:continueBlock];
        } else {
            continueBlock();
        }
    };
    [self.navigationController pushViewController:picker animated:YES];
}

- (void)openPhotoPicker {
    if (@available(iOS 14.0, *)) {
        PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
        configuration.filter = [PHPickerFilter imagesFilter];
        configuration.selectionLimit = 1;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (results.count == 0) {
        return;
    }
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (![provider canLoadObjectOfClass:[UIImage class]]) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    [provider loadObjectOfClass:[UIImage class] completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
        UIImage *image = [object isKindOfClass:[UIImage class]] ? (UIImage *)object : nil;
        if (image == nil) {
            WXLog(@"从图库加载图片失败: %@", error);
            return;
        }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            UIImage *prepared = WXDownscaleImage(image, 2048.0);
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (strongSelf == nil) {
                    return;
                }
                NSString *identifier = [NSString stringWithFormat:@"photo-%.0f", [[NSDate date] timeIntervalSince1970]];
                WXWallpaperItem *item = [WXWallpaperItem imageItemWithImage:prepared identifier:identifier];
                NSMutableArray<WXWallpaperItem *> *items = [[WXWallpaperItem paletteItems] mutableCopy];
                [items insertObject:item atIndex:0];
                WXWallpaperConfig *config = [WXWallpaperConfig sharedConfig];
                [strongSelf presentPreviewWithItems:items selectedIndex:0 blur:config.blur motion:config.motion];
            });
        });
    }];
}

- (void)previewCurrentWallpaper {
    WXWallpaperItem *item = [self currentWallpaperItem];
    if (item == nil) {
        return;
    }
    NSMutableArray<WXWallpaperItem *> *items = [[WXWallpaperItem paletteItems] mutableCopy];
    [items insertObject:item atIndex:0];
    WXWallpaperConfig *config = [WXWallpaperConfig sharedConfig];
    [self presentPreviewWithItems:items selectedIndex:0 blur:config.blur motion:config.motion];
}

- (void)presentPreviewWithItems:(NSArray<WXWallpaperItem *> *)items
                  selectedIndex:(NSInteger)index
                           blur:(BOOL)blur
                         motion:(BOOL)motion {
    WXWallpaperPreviewViewController *preview = [[WXWallpaperPreviewViewController alloc] initWithItems:items
                                                                                         selectedIndex:index
                                                                                                  blur:blur
                                                                                                motion:motion];
    preview.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:preview animated:YES completion:nil];
}

@end
