#import "WXWallpaperViews.h"
#import "WXWallpaperConfig.h"
#import "WXCommon.h"

#pragma mark - Background view

@interface WXWallpaperBackgroundView ()
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, assign) BOOL motionEnabled;
@property (nonatomic, assign) BOOL blurEnabled;
@property (nonatomic, assign) NSUInteger generation;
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
        [self refresh];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)configDidChange:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self refresh];
    });
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat inset = self.motionEnabled ? -44.0 : 0.0;
    self.imageView.frame = CGRectInset(self.bounds, inset, inset);
}

- (void)setMotionEnabled:(BOOL)enabled {
    if (_motionEnabled == enabled) {
        return;
    }
    _motionEnabled = enabled;
    for (UIMotionEffect *effect in self.imageView.motionEffects.copy) {
        [self.imageView removeMotionEffect:effect];
    }
    if (enabled) {
        UIInterpolatingMotionEffect *horizontal = [[UIInterpolatingMotionEffect alloc] initWithKeyPath:@"center.x"
                                                                                                  type:UIInterpolatingMotionEffectTypeTiltAlongHorizontalAxis];
        horizontal.minimumRelativeValue = @(32.0);
        horizontal.maximumRelativeValue = @(-32.0);
        UIInterpolatingMotionEffect *vertical = [[UIInterpolatingMotionEffect alloc] initWithKeyPath:@"center.y"
                                                                                                type:UIInterpolatingMotionEffectTypeTiltAlongVerticalAxis];
        vertical.minimumRelativeValue = @(32.0);
        vertical.maximumRelativeValue = @(-32.0);
        UIMotionEffectGroup *group = [[UIMotionEffectGroup alloc] init];
        group.motionEffects = @[horizontal, vertical];
        [self.imageView addMotionEffect:group];
    }
    [self setNeedsLayout];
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
    self.imageView.image = config.image;
    self.blurEnabled = config.blur;
    self.motionEnabled = config.motion;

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
        _textLabel.textColor = [UIColor colorWithWhite:0.09 alpha:1.0];
        [self addSubview:_textLabel];

        _timeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _timeLabel.text = outgoing ? [time stringByAppendingString:@" ✓"] : time;
        _timeLabel.font = [UIFont systemFontOfSize:10.0];
        _timeLabel.textColor = outgoing ? [UIColor colorWithRed:0.39 green:0.58 blue:0.30 alpha:1.0] : [UIColor colorWithWhite:0.66 alpha:1.0];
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
    _bubbleWidth = textSize.width + 24.0;
    _bubbleHeight = textSize.height + 26.0;
    self.bounds = CGRectMake(0.0, 0.0, _bubbleWidth + 8.0, _bubbleHeight + 2.0);
    [self setNeedsLayout];
    [self setNeedsDisplay];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat bodyX = self.isOutgoing ? 0.0 : 8.0;
    CGFloat bodyWidth = _bubbleWidth;
    self.textLabel.frame = CGRectMake(bodyX + 12.0, 7.0, bodyWidth - 24.0, _bubbleHeight - 24.0);
    self.timeLabel.frame = CGRectMake(bodyX + bodyWidth - 70.0, _bubbleHeight - 18.0, 58.0, 12.0);
}

- (void)drawRect:(CGRect)rect {
    CGFloat bodyX = self.isOutgoing ? 0.0 : 8.0;
    CGFloat bodyWidth = _bubbleWidth;
    CGFloat bodyHeight = _bubbleHeight;
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(bodyX, 0.0, bodyWidth, bodyHeight)
                                                   cornerRadius:6.0];
    CGFloat tailY = bodyHeight - 16.0;
    if (self.isOutgoing) {
        UIBezierPath *tail = [UIBezierPath bezierPath];
        [tail moveToPoint:CGPointMake(bodyX + bodyWidth - 1.0, tailY)];
        [tail addLineToPoint:CGPointMake(bodyX + bodyWidth + 6.0, tailY + 3.0)];
        [tail addLineToPoint:CGPointMake(bodyX + bodyWidth - 1.0, tailY + 9.0)];
        [tail closePath];
        [path appendPath:tail];
    } else {
        UIBezierPath *tail = [UIBezierPath bezierPath];
        [tail moveToPoint:CGPointMake(bodyX + 1.0, tailY)];
        [tail addLineToPoint:CGPointMake(bodyX - 6.0, tailY + 3.0)];
        [tail addLineToPoint:CGPointMake(bodyX + 1.0, tailY + 9.0)];
        [tail closePath];
        [path appendPath:tail];
    }
    UIColor *fill = self.isOutgoing ? [UIColor colorWithRed:0.584 green:0.925 blue:0.412 alpha:1.0] : [UIColor whiteColor];
    [fill setFill];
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
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat inset = self.motionEnabled ? -44.0 : 0.0;
    self.motionContainer.frame = CGRectInset(self.bounds, inset, inset);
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
    if (self.motionEnabled == enabled) {
        return;
    }
    self.motionEnabled = enabled;
    for (UIMotionEffect *effect in self.motionContainer.motionEffects.copy) {
        [self.motionContainer removeMotionEffect:effect];
    }
    if (enabled) {
        UIInterpolatingMotionEffect *horizontal = [[UIInterpolatingMotionEffect alloc] initWithKeyPath:@"center.x"
                                                                                                  type:UIInterpolatingMotionEffectTypeTiltAlongHorizontalAxis];
        horizontal.minimumRelativeValue = @(32.0);
        horizontal.maximumRelativeValue = @(-32.0);
        UIInterpolatingMotionEffect *vertical = [[UIInterpolatingMotionEffect alloc] initWithKeyPath:@"center.y"
                                                                                                type:UIInterpolatingMotionEffectTypeTiltAlongVerticalAxis];
        vertical.minimumRelativeValue = @(32.0);
        vertical.maximumRelativeValue = @(-32.0);
        UIMotionEffectGroup *group = [[UIMotionEffectGroup alloc] init];
        group.motionEffects = @[horizontal, vertical];
        [self.motionContainer addMotionEffect:group];
    }
    [UIView animateWithDuration:0.2 animations:^{
        [self setNeedsLayout];
        [self layoutIfNeeded];
    }];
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
