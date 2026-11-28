#import "WXColorPickerViewController.h"
#import "WXCommon.h"

@interface WXColorSwatchCell : UICollectionViewCell
@property (nonatomic, strong) UIView *swatchView;
@property (nonatomic, strong) CAGradientLayer *gradientLayer;
- (void)configureWithItem:(WXWallpaperItem *)item;
@end

@implementation WXColorSwatchCell

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _swatchView = [[UIView alloc] initWithFrame:self.contentView.bounds];
        _swatchView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _swatchView.layer.cornerRadius = 24.0;
        _swatchView.clipsToBounds = YES;
        _swatchView.layer.borderWidth = 1.0;
        _swatchView.layer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.08].CGColor;
        [self.contentView addSubview:_swatchView];

        _gradientLayer = [CAGradientLayer layer];
        _gradientLayer.startPoint = CGPointMake(0.0, 0.0);
        _gradientLayer.endPoint = CGPointMake(1.0, 1.0);
        [_swatchView.layer addSublayer:_gradientLayer];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.swatchView.frame = self.contentView.bounds;
    self.swatchView.layer.cornerRadius = CGRectGetWidth(self.contentView.bounds) / 2.0;
    self.gradientLayer.frame = self.swatchView.bounds;
    self.gradientLayer.cornerRadius = self.swatchView.layer.cornerRadius;
}

- (void)configureWithItem:(WXWallpaperItem *)item {
    if (item.kind == WXWallpaperItemKindImage) {
        self.swatchView.backgroundColor = [UIColor lightGrayColor];
        self.gradientLayer.hidden = YES;
    } else if (item.kind == WXWallpaperItemKindColor) {
        self.swatchView.backgroundColor = item.colors.firstObject;
        self.gradientLayer.hidden = YES;
    } else {
        NSMutableArray *colors = [NSMutableArray array];
        for (UIColor *color in item.colors) {
            [colors addObject:(__bridge id)color.CGColor];
        }
        self.gradientLayer.colors = colors;
        self.gradientLayer.hidden = NO;
    }
}

@end

@interface WXColorPickerViewController () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UIColorPickerViewControllerDelegate>
@property (nonatomic, strong) NSArray<WXWallpaperItem *> *items;
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic, assign) NSInteger colorCount;
@end

@implementation WXColorPickerViewController

- (instancetype)init {
    self = [super init];
    if (self) {
        _items = [WXWallpaperItem paletteItems];
        NSInteger count = 0;
        for (WXWallpaperItem *item in _items) {
            if (item.kind == WXWallpaperItemKindColor) {
                count++;
            }
        }
        _colorCount = count;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"设置颜色";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"自定义"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(openCustomColor)];

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.minimumInteritemSpacing = 14.0;
    layout.minimumLineSpacing = 16.0;
    layout.sectionInset = UIEdgeInsetsMake(16.0, 20.0, 24.0, 20.0);
    layout.headerReferenceSize = CGSizeMake(0.0, 36.0);

    _collectionView = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:layout];
    _collectionView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _collectionView.backgroundColor = [UIColor clearColor];
    _collectionView.dataSource = self;
    _collectionView.delegate = self;
    [_collectionView registerClass:[WXColorSwatchCell class] forCellWithReuseIdentifier:@"swatch"];
    [_collectionView registerClass:[UICollectionReusableView class]
        forSupplementaryViewOfKind:UICollectionElementKindSectionHeader
               withReuseIdentifier:@"header"];
    [self.view addSubview:_collectionView];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.collectionView.contentInset = UIEdgeInsetsMake(0.0, 0.0, self.view.safeAreaInsets.bottom, 0.0);
}

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView {
    return 2;
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    if (section == 0) {
        return self.colorCount;
    }
    return self.items.count - self.colorCount;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)collectionView
           viewForSupplementaryElementOfKind:(NSString *)kind
                                 atIndexPath:(NSIndexPath *)indexPath {
    UICollectionReusableView *header = [collectionView dequeueReusableSupplementaryViewOfKind:kind
                                                                           withReuseIdentifier:@"header"
                                                                                  forIndexPath:indexPath];
    UILabel *label = [header viewWithTag:9001];
    if (label == nil) {
        label = [[UILabel alloc] initWithFrame:CGRectMake(4.0, 6.0, header.bounds.size.width - 8.0, 22.0)];
        label.tag = 9001;
        label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        label.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
        label.textColor = [UIColor secondaryLabelColor];
        [header addSubview:label];
    }
    label.text = indexPath.section == 0 ? @"纯色" : @"渐变";
    return header;
}

- (CGSize)collectionView:(UICollectionView *)collectionView
                    layout:(UICollectionViewLayout *)collectionViewLayout
    sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    CGFloat available = CGRectGetWidth(collectionView.bounds) - 40.0;
    CGFloat width = floor((available - 4.0 * 14.0) / 5.0);
    return CGSizeMake(width, width);
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView
                  cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    WXColorSwatchCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"swatch" forIndexPath:indexPath];
    NSInteger index = indexPath.section == 0 ? indexPath.item : self.colorCount + indexPath.item;
    [cell configureWithItem:self.items[index]];
    return cell;
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    NSInteger index = indexPath.section == 0 ? indexPath.item : self.colorCount + indexPath.item;
    WXWallpaperItem *item = self.items[index];
    if (self.onSelectItem != nil) {
        self.onSelectItem(item, self.items, index);
    }
}

- (void)openCustomColor {
    UIColorPickerViewController *picker = [[UIColorPickerViewController alloc] init];
    picker.delegate = self;
    picker.supportsAlpha = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController {
    UIColor *color = viewController.selectedColor ?: [UIColor systemGreenColor];
    WXWallpaperItem *item = [WXWallpaperItem colorItemWithColor:color
                                                      identifier:[NSString stringWithFormat:@"custom-%@", color.description]];
    NSMutableArray<WXWallpaperItem *> *items = [self.items mutableCopy];
    [items insertObject:item atIndex:0];
    if (self.onSelectItem != nil) {
        self.onSelectItem(item, items, 0);
    }
}

@end
