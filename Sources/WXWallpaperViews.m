#import "WXWallpaperViews.h"
#import "WXWallpaperConfig.h"
#import "WXCommon.h"
#import <CoreMotion/CoreMotion.h>

#pragma mark - Background view

@interface WXWallpaperBackgroundView ()
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, assign) BOOL motionEnabled;
@property (nonatomic, assign) BOOL blurEnabled;
@property (nonatomic, assign) NSUInteger generation;
@property (nonatomic, strong, nullable) CMMotionManager *motionManager;
@property (nonatomic, assign) CGPoint motionOffset;
@property (nonatomic, strong, nullable) NSOperationQueue *motionQueue;
@property (nonatomic, assign) BOOL didLogMotionUnavailable;
@end

@implementation WXWallpaperBackgroundView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = YES;
        self.userInteractionEnabled = NO;
        _imageView = [[UIImageView alloc] initWithFrame:self.bounds];
        _imageView.contentMode = UIViewContentModeScaleAspectFill;
        _imageView.clipsToBounds = YES;
        _imageView.userInteractionEnabled = NO;
        [self addSubview:_imageView];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(configDidChange:)
                                                     name:WXWallpaperConfigDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(appDidEnterBackground:)
                                                     name:UIApplicationDidEnterBackgroundNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(appWillEnterForeground:)
                                                     name:UIApplicationWillEnterForegroundNotification
                                                   object:nil];
        [self refresh];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopMotionUpdates];
}

- (void)configDidChange:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self refresh];
    });
}

- (void)appDidEnterBackground:(NSNotification *)notification {
    [self stopMotionUpdates];
}

- (void)appWillEnterForeground:(NSNotification *)notification {
    if (self.motionEnabled && self.window != nil) {
        [self startMotionUpdates];
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window == nil) {
        [self stopMotionUpdates];
    } else if (self.motionEnabled) {
        [self startMotionUpdates];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat inset = self.motionEnabled ? -44.0 : 0.0;
    CGRect imageBounds = CGRectInset(self.bounds, inset, inset);
    self.imageView.bounds = CGRectMake(0.0, 0.0, imageBounds.size.width, imageBounds.size.height);
    self.imageView.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
}

- (void)setMotionEnabled:(BOOL)enabled {
    if (_motionEnabled == enabled) {
        return;
    }
    _motionEnabled = enabled;
    WXLog(@"聊天背景 setMotionEnabled=%d", enabled);
    if (enabled) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf != nil && strongSelf.motionEnabled && strongSelf.window != nil) {
                [strongSelf startMotionUpdates];
            }
        });
    } else {
        [self stopMotionUpdates];
        [UIView animateWithDuration:0.2 animations:^{
            self.imageView.transform = CGAffineTransformIdentity;
        }];
    }
    [self setNeedsLayout];
}

- (void)startMotionUpdates {
    if (self.motionManager.isDeviceMotionActive) {
        return;
    }
    CMMotionManager *manager = [[CMMotionManager alloc] init];
    if (!manager.isAccelerometerAvailable) {
        if (!self.didLogMotionUnavailable) {
            self.didLogMotionUnavailable = YES;
            WXLog(@"accelerometer 不可用，动态效果不会移动");
        }
        return;
    }
    manager.accelerometerUpdateInterval = 1.0 / 30.0;
    NSOperationQueue *queue = [[NSOperationQueue alloc] init];
    queue.maxConcurrentOperationCount = 1;
    queue.qualityOfService = NSQualityOfServiceUserInteractive;
    self.motionQueue = queue;
    self.motionManager = manager;
    __weak typeof(self) weakSelf = self;
    WXLog(@"聊天背景动态效果 startAccelerometerUpdates");
    @try {
        [manager startAccelerometerUpdatesToQueue:queue
                                      withHandler:^(CMAccelerometerData * _Nullable accelerometer, NSError * _Nullable error) {
            if (accelerometer == nil) {
                if (error != nil) {
                    WXLog(@"accelerometer 更新失败: %@", error);
                }
                return;
            }
            CGPoint target = CGPointMake(-accelerometer.acceleration.x * 36.0, accelerometer.acceleration.y * 36.0);
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (strongSelf != nil && strongSelf.motionEnabled) {
                    [strongSelf updateMotionOffset:target];
                }
            });
        }];
    } @catch (NSException *exception) {
        WXLogException(exception, @"startAccelerometerUpdates (background)");
        self.motionManager = nil;
        self.motionQueue = nil;
        return;
    }
    WXLog(@"聊天背景动态效果已启动");
}

- (void)stopMotionUpdates {
    if (self.motionManager != nil) {
        [self.motionManager stopAccelerometerUpdates];
        self.motionManager = nil;
        WXLog(@"聊天背景动态效果已停止");
    }
    self.motionQueue = nil;
    self.motionOffset = CGPointZero;
}

- (void)updateMotionOffset:(CGPoint)target {
    CGFloat x = self.motionOffset.x * 0.82 + target.x * 0.18;
    CGFloat y = self.motionOffset.y * 0.82 + target.y * 0.18;
    x = MAX(-36.0, MIN(36.0, x));
    y = MAX(-36.0, MIN(36.0, y));
    self.motionOffset = CGPointMake(x, y);
    self.imageView.transform = CGAffineTransformMakeTranslation(x, y);
}

- (void)refresh {
    WXWallpaperConfig *config = [WXWallpaperConfig sharedConfig];
    if (!config.enabled || config.image == nil) {
        self.hidden = YES;
        self.imageView.image = nil;
        return;
    }
    self.hidden = NO;
    self.backgroundColor = [UIColor clearColor];
    self.blurEnabled = config.blur;
    self.motionEnabled = config.motion;

    if (config.blur) {
        UIImage *cachedBlurredImage = [config cachedBlurredImage];
        if (cachedBlurredImage != nil) {
            self.imageView.image = cachedBlurredImage;
            return;
        }
    }
    self.imageView.image = config.image;

    NSUInteger generation = ++self.generation;
    if (config.blur) {
        [config requestBlurredImage:^(UIImage * _Nullable blurredImage) {
            if (generation != self.generation || !self.blurEnabled) {
                return;
            }
            if (blurredImage != nil) {
                [UIView transitionWithView:self.imageView
                                  duration:0.25
                                   options:UIViewAnimationOptionTransitionCrossDissolve
                                animations:^{
                    self.imageView.image = blurredImage;
                } completion:nil];
            }
        }];
    }
}

@end

#pragma mark - Option button

@interface WXOptionButton ()
@property (nonatomic, strong) UIVisualEffectView *effectView;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, copy) NSString *title;
@end

@implementation WXOptionButton
@synthesize on = _on;

- (instancetype)initWithTitle:(NSString *)title {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _title = title.copy;
        self.backgroundColor = [UIColor clearColor];

        UIBlurEffect *effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialLight];
        _effectView = [[UIVisualEffectView alloc] initWithEffect:effect];
        _effectView.userInteractionEnabled = NO;
        _effectView.layer.cornerRadius = 19.0;
        _effectView.clipsToBounds = YES;
        [self addSubview:_effectView];

        _iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.tintColor = [UIColor colorWithWhite:0.12 alpha:1.0];
        [self addSubview:_iconView];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.text = title;
        _titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
        _titleLabel.textColor = [UIColor colorWithWhite:0.12 alpha:1.0];
        [self addSubview:_titleLabel];

        [self updateIconAnimated:NO];
    }
    return self;
}

- (CGSize)intrinsicContentSize {
    return CGSizeMake(118.0, 38.0);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.effectView.frame = self.bounds;
    self.effectView.layer.cornerRadius = CGRectGetHeight(self.bounds) / 2.0;
    CGFloat iconSize = 18.0;
    self.iconView.frame = CGRectMake(16.0, (CGRectGetHeight(self.bounds) - iconSize) / 2.0, iconSize, iconSize);
    CGFloat textX = CGRectGetMaxX(self.iconView.frame) + 6.0;
    self.titleLabel.frame = CGRectMake(textX, 0.0, CGRectGetWidth(self.bounds) - textX - 14.0, CGRectGetHeight(self.bounds));
}

- (void)setOn:(BOOL)on {
    [self setOn:on animated:NO];
}

- (void)setOn:(BOOL)on animated:(BOOL)animated {
    if (_on == on) {
        return;
    }
    _on = on;
    [self updateIconAnimated:animated];
}

- (void)updateIconAnimated:(BOOL)animated {
    NSString *symbol = self.on ? @"checkmark.circle.fill" : @"circle";
    UIImage *image = [UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17.0 weight:UIImageSymbolWeightMedium]];
    if (animated) {
        [UIView transitionWithView:self.iconView
                          duration:0.15
                           options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:^{
            self.iconView.image = image;
        } completion:nil];
    } else {
        self.iconView.image = image;
    }
    self.accessibilityValue = self.on ? @"打开" : @"关闭";
}

@end

#pragma mark - Preview bubble

@interface WXPreviewBubbleView ()
@property (nonatomic, strong) UILabel *textLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, assign, getter=isOutgoing) BOOL outgoing;
@end

@implementation WXPreviewBubbleView {
    CGFloat _bubbleWidth;
    CGFloat _bubbleHeight;
    CGSize _previewTextSize;
    CGSize _previewTimeSize;
    BOOL _previewInlineTime;
}

- (instancetype)initWithText:(NSString *)text time:(NSString *)time outgoing:(BOOL)outgoing {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _outgoing = outgoing;
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.userInteractionEnabled = NO;

        _textLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _textLabel.text = text;
        _textLabel.numberOfLines = 0;
        _textLabel.font = [UIFont systemFontOfSize:13.0];
        _textLabel.textColor = [UIColor labelColor];
        [self addSubview:_textLabel];

        _timeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _timeLabel.text = outgoing ? [time stringByAppendingString:@" ✓"] : time;
        _timeLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightRegular];
        _timeLabel.textColor = outgoing ? [UIColor colorWithRed:0.32 green:0.55 blue:0.24 alpha:1.0] : [UIColor colorWithWhite:0.55 alpha:1.0];
        _timeLabel.textAlignment = NSTextAlignmentRight;
        [self addSubview:_timeLabel];

        [self calculateSize];
    }
    return self;
}

- (void)calculateSize {
    CGFloat maxTextWidth = 246.0;
    CGSize textSize = [self.textLabel sizeThatFits:CGSizeMake(maxTextWidth, CGFLOAT_MAX)];
    textSize.width = ceil(MIN(maxTextWidth, textSize.width));
    textSize.height = ceil(textSize.height);
    _previewTextSize = textSize;
    _previewTimeSize = [self.timeLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    _previewTimeSize.width = ceil(_previewTimeSize.width);
    _previewTimeSize.height = ceil(_previewTimeSize.height);
    _previewInlineTime = textSize.height < self.textLabel.font.lineHeight * 1.5 &&
                         textSize.width + _previewTimeSize.width + 5.0 <= maxTextWidth;
    _bubbleWidth = MAX(textSize.width, _previewTimeSize.width) + 26.0;
    if (_previewInlineTime) {
        _bubbleWidth = textSize.width + _previewTimeSize.width + 31.0;
    }
    _bubbleHeight = textSize.height + 16.0 + (_previewInlineTime ? 0.0 : _previewTimeSize.height + 3.0);
    self.bounds = CGRectMake(0.0, 0.0, _bubbleWidth + 8.0, _bubbleHeight + 2.0);
    [self setNeedsLayout];
    [self setNeedsDisplay];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat bodyX = self.isOutgoing ? 0.0 : 8.0;
    self.textLabel.frame = CGRectMake(bodyX + 12.0, 7.0, _previewTextSize.width, _previewTextSize.height);
    CGFloat timeY = _previewInlineTime ? 7.0 + MAX(0.0, _previewTextSize.height - _previewTimeSize.height + 2.0)
                                       : CGRectGetMaxY(self.textLabel.frame) + 3.0;
    self.timeLabel.frame = CGRectMake(bodyX + _bubbleWidth - 14.0 - _previewTimeSize.width,
                                     timeY, _previewTimeSize.width, _previewTimeSize.height);
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    self.timeLabel.textColor = self.isOutgoing ? WXColorFromHex(dark ? @"#7DA8D3" : @"#70A15B")
                                              : [UIColor secondaryLabelColor];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self setNeedsLayout];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGFloat bodyX = self.isOutgoing ? 0.0 : 8.0;
    CGRect body = CGRectMake(bodyX, 0.0, _bubbleWidth, _bubbleHeight);
    UIBezierPath *path = WXBubbleBezierPath(body, self.isOutgoing);
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    [WXBubbleFillColor(self.isOutgoing, dark) setFill];
    [path fill];
}

@end

#pragma mark - Wallpaper page

@interface WXWallpaperPageView ()
@property (nonatomic, strong, readwrite) WXWallpaperItem *item;
@property (nonatomic, strong) UIView *motionContainer;
@property (nonatomic, strong) UIImageView *baseImageView;
@property (nonatomic, strong) UIImageView *blurredImageView;
@property (nonatomic, strong) CAGradientLayer *gradientLayer;
@property (nonatomic, assign) BOOL blurEnabled;
@property (nonatomic, assign) BOOL motionEnabled;
@property (nonatomic, strong, nullable) UIImage *blurredImage;
@property (nonatomic, assign) BOOL blurRequested;
@property (nonatomic, strong, nullable) CMMotionManager *motionManager;
@property (nonatomic, assign) CGPoint motionOffset;
@property (nonatomic, strong, nullable) NSOperationQueue *motionQueue;
@property (nonatomic, assign) BOOL didLogMotionUnavailable;
@end

@implementation WXWallpaperPageView

- (instancetype)initWithItem:(WXWallpaperItem *)item {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _item = item;
        self.clipsToBounds = YES;
        self.backgroundColor = [UIColor blackColor];

        _motionContainer = [[UIView alloc] initWithFrame:self.bounds];
        _motionContainer.backgroundColor = [UIColor clearColor];
        _motionContainer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_motionContainer];

        _baseImageView = [[UIImageView alloc] initWithFrame:_motionContainer.bounds];
        _baseImageView.contentMode = UIViewContentModeScaleAspectFill;
        _baseImageView.clipsToBounds = YES;
        _baseImageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_motionContainer addSubview:_baseImageView];

        _blurredImageView = [[UIImageView alloc] initWithFrame:_motionContainer.bounds];
        _blurredImageView.contentMode = UIViewContentModeScaleAspectFill;
        _blurredImageView.clipsToBounds = YES;
        _blurredImageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _blurredImageView.alpha = 0.0;
        [_motionContainer addSubview:_blurredImageView];

        _gradientLayer = [CAGradientLayer layer];
        _gradientLayer.startPoint = CGPointMake(0.0, 0.0);
        _gradientLayer.endPoint = CGPointMake(1.0, 1.0);
        [_motionContainer.layer insertSublayer:_gradientLayer atIndex:0];

        if (item.kind == WXWallpaperItemKindImage) {
            _baseImageView.image = item.image;
            _gradientLayer.hidden = YES;
        } else {
            _baseImageView.hidden = YES;
            _blurredImageView.hidden = YES;
            NSMutableArray *colors = [NSMutableArray array];
            for (UIColor *color in item.colors) {
                [colors addObject:(__bridge id)color.CGColor];
            }
            _gradientLayer.colors = colors;
        }

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(appDidEnterBackground:)
                                                     name:UIApplicationDidEnterBackgroundNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(appWillEnterForeground:)
                                                     name:UIApplicationWillEnterForegroundNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopMotionUpdates];
}

- (void)appDidEnterBackground:(NSNotification *)notification {
    [self stopMotionUpdates];
}

- (void)appWillEnterForeground:(NSNotification *)notification {
    if (self.motionEnabled && self.window != nil) {
        [self startMotionUpdates];
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window == nil) {
        [self stopMotionUpdates];
    } else if (self.motionEnabled) {
        [self startMotionUpdates];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat inset = self.motionEnabled ? -44.0 : 0.0;
    CGRect containerBounds = CGRectInset(self.bounds, inset, inset);
    self.motionContainer.bounds = CGRectMake(0.0, 0.0, containerBounds.size.width, containerBounds.size.height);
    self.motionContainer.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    self.baseImageView.frame = self.motionContainer.bounds;
    self.blurredImageView.frame = self.motionContainer.bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.gradientLayer.frame = self.motionContainer.bounds;
    [CATransaction commit];
}

- (void)setBlurEnabled:(BOOL)enabled {
    _blurEnabled = enabled;
    if (self.item.kind != WXWallpaperItemKindImage) {
        return;
    }
    if (!enabled) {
        [UIView animateWithDuration:0.2 animations:^{
            self.blurredImageView.alpha = 0.0;
        }];
        return;
    }
    if (self.blurredImage != nil) {
        self.blurredImageView.image = self.blurredImage;
        [UIView animateWithDuration:0.2 animations:^{
            self.blurredImageView.alpha = 1.0;
        }];
        return;
    }
    if (self.blurRequested) {
        return;
    }
    self.blurRequested = YES;
    UIImage *source = self.item.image;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *blurred = WXBlurImage(source, 30.0);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.blurRequested = NO;
            if (blurred == nil) {
                return;
            }
            self.blurredImage = blurred;
            self.blurredImageView.image = blurred;
            if (self.blurEnabled) {
                [UIView animateWithDuration:0.25 animations:^{
                    self.blurredImageView.alpha = 1.0;
                }];
            }
        });
    });
}

- (void)setMotionEnabled:(BOOL)enabled {
    if (_motionEnabled == enabled) {
        return;
    }
    _motionEnabled = enabled;
    WXLog(@"预览页 setMotionEnabled=%d", enabled);
    if (enabled) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf != nil && strongSelf.motionEnabled && strongSelf.window != nil) {
                [strongSelf startMotionUpdates];
            }
        });
    } else {
        [self stopMotionUpdates];
    }
    if (!self.motionEnabled) {
        [UIView animateWithDuration:0.2 animations:^{
            self.motionContainer.transform = CGAffineTransformIdentity;
        }];
    }
    [self setNeedsLayout];
}

- (void)startMotionUpdates {
    if (self.motionManager.isDeviceMotionActive) {
        return;
    }
    CMMotionManager *manager = [[CMMotionManager alloc] init];
    if (!manager.isAccelerometerAvailable) {
        if (!self.didLogMotionUnavailable) {
            self.didLogMotionUnavailable = YES;
            WXLog(@"accelerometer 不可用，预览动态效果不会移动");
        }
        return;
    }
    manager.accelerometerUpdateInterval = 1.0 / 30.0;
    NSOperationQueue *queue = [[NSOperationQueue alloc] init];
    queue.maxConcurrentOperationCount = 1;
    queue.qualityOfService = NSQualityOfServiceUserInteractive;
    self.motionQueue = queue;
    self.motionManager = manager;
    __weak typeof(self) weakSelf = self;
    WXLog(@"预览动态效果 startAccelerometerUpdates");
    @try {
        [manager startAccelerometerUpdatesToQueue:queue
                                      withHandler:^(CMAccelerometerData * _Nullable accelerometer, NSError * _Nullable error) {
            if (accelerometer == nil) {
                if (error != nil) {
                    WXLog(@"预览 accelerometer 更新失败: %@", error);
                }
                return;
            }
            CGPoint target = CGPointMake(-accelerometer.acceleration.x * 36.0, accelerometer.acceleration.y * 36.0);
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (strongSelf != nil && strongSelf.motionEnabled) {
                    [strongSelf updateMotionOffset:target];
                }
            });
        }];
    } @catch (NSException *exception) {
        WXLogException(exception, @"startAccelerometerUpdates (preview)");
        self.motionManager = nil;
        self.motionQueue = nil;
        return;
    }
    WXLog(@"预览动态效果已启动");
}

- (void)stopMotionUpdates {
    if (self.motionManager != nil) {
        [self.motionManager stopAccelerometerUpdates];
        self.motionManager = nil;
        WXLog(@"预览动态效果已停止");
    }
    self.motionQueue = nil;
    self.motionOffset = CGPointZero;
}

- (void)updateMotionOffset:(CGPoint)target {
    CGFloat x = self.motionOffset.x * 0.82 + target.x * 0.18;
    CGFloat y = self.motionOffset.y * 0.82 + target.y * 0.18;
    x = MAX(-36.0, MIN(36.0, x));
    y = MAX(-36.0, MIN(36.0, y));
    self.motionOffset = CGPointMake(x, y);
    self.motionContainer.transform = CGAffineTransformMakeTranslation(x, y);
}

- (UIImage *)currentBlurredImage {
    return self.blurredImage;
}

- (UIImage *)currentRenderedImage {
    if (self.item.kind == WXWallpaperItemKindImage) {
        if (self.blurEnabled && self.blurredImage != nil) {
            return self.blurredImage;
        }
        return self.item.image;
    }
    CGSize size = CGSizeMake(1170.0, 2532.0);
    return [self.item renderedImageForSize:size];
}

@end
