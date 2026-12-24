#import "LibraryViewController.h"
#import "CanvasViewController.h"

@interface SketchCell : UICollectionViewCell
@property (nonatomic, readonly) UIImageView *preview;
@property (nonatomic, readonly) UILabel *title, *date;
@property (nonatomic, copy) NSString *identifier;
@end

@implementation SketchCell
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _preview = [UIImageView new];
        _preview.contentMode = UIViewContentModeScaleAspectFill;
        _preview.backgroundColor = UIColor.whiteColor;  // thumbnails are drawn for light mode
        _preview.layer.cornerRadius = 10;
        _preview.layer.cornerCurve = kCACornerCurveContinuous;
        _preview.layer.borderWidth = 1 / UIScreen.mainScreen.scale;
        _preview.layer.borderColor = [UIColor colorWithWhite:0.5 alpha:0.4].CGColor;
        _preview.clipsToBounds = YES;
        _title = [UILabel new];
        _title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        _date = [UILabel new];
        _date.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        _date.textColor = UIColor.secondaryLabelColor;
        _title.textAlignment = _date.textAlignment = NSTextAlignmentCenter;
        for (UIView *view in @[_preview, _title, _date]) [self.contentView addSubview:view];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width, h = w * 3 / 4;
    _preview.frame = CGRectMake(0, 0, w, h);
    _title.frame = CGRectMake(0, h + 8, w, 20);
    _date.frame = CGRectMake(0, h + 28, w, 16);
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    _preview.alpha = highlighted ? 0.6 : 1;
}
- (NSString *)accessibilityLabel { return [NSString stringWithFormat:@"%@, %@", _title.text, _date.text]; }
@end

@implementation LibraryViewController {
    NSArray<SketchInfo *> *_sketches;
    NSDateFormatter *_dates;
    UILabel *_empty;
}

- (instancetype)init {
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.sectionInset = UIEdgeInsetsMake(16, 24, 32, 24);
    layout.minimumInteritemSpacing = 20;
    layout.minimumLineSpacing = 28;
    return [super initWithCollectionViewLayout:layout];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Sketches";
    self.collectionView.backgroundColor = UIColor.systemBackgroundColor;
    self.collectionView.alwaysBounceVertical = YES;
    [self.collectionView registerClass:SketchCell.class forCellWithReuseIdentifier:@"sketch"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(add)];
    self.navigationItem.rightBarButtonItem.accessibilityLabel = @"New sketch";

    _dates = [NSDateFormatter new];
    _dates.dateStyle = NSDateFormatterMediumStyle;
    _dates.timeStyle = NSDateFormatterShortStyle;
    _dates.doesRelativeDateFormatting = YES;

    _empty = [UILabel new];
    _empty.text = @"No sketches yet\nTap + to start one";
    _empty.numberOfLines = 0;
    _empty.textAlignment = NSTextAlignmentCenter;
    _empty.textColor = UIColor.secondaryLabelColor;
    _empty.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle3];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(savedElsewhere) name:@"SketchSaved" object:nil];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }

// Autosaves arrive while a sketch covers the library; refresh only when it is on screen.
- (void)savedElsewhere {
    if (self.navigationController.topViewController == self) [self reload];
}

- (void)reload {
    [SketchStore.shared list:^(NSArray<SketchInfo *> *sketches) {
        self->_sketches = sketches;
        self.collectionView.backgroundView = sketches.count ? nil : self->_empty;
        [self.collectionView reloadData];
    }];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UICollectionViewFlowLayout *layout = (id)self.collectionViewLayout;
    CGFloat available = self.view.bounds.size.width - 48;
    NSInteger columns = MAX(2, (NSInteger)((available + 20) / 240));
    CGFloat width = floor((available - 20 * (columns - 1)) / columns);
    CGSize size = CGSizeMake(width, ceil(width * 3 / 4) + 46);
    if (!CGSizeEqualToSize(layout.itemSize, size)) layout.itemSize = size;
}

- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return _sketches.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    SketchCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"sketch" forIndexPath:path];
    SketchInfo *info = _sketches[path.item];
    cell.identifier = info.identifier;
    cell.title.text = info.title;
    cell.date.text = [_dates stringFromDate:info.modified];
    cell.preview.image = nil;
    __weak SketchCell *weakCell = cell;
    [SketchStore.shared thumbnail:info completion:^(UIImage *image) {
        if ([weakCell.identifier isEqualToString:info.identifier]) weakCell.preview.image = image;
    }];
    return cell;
}

- (void)add { [self open:[SketchStore.shared create]]; }

- (void)open:(SketchInfo *)info {
    if (self.navigationController.topViewController != self) return;
    [self.navigationController pushViewController:[[CanvasViewController alloc] initWithSketch:info] animated:YES];
}

- (void)collectionView:(UICollectionView *)view didSelectItemAtIndexPath:(NSIndexPath *)path {
    [view deselectItemAtIndexPath:path animated:NO];
    [self open:[_sketches[path.item] copy]];
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)view
    contextMenuConfigurationForItemAtIndexPath:(NSIndexPath *)path point:(CGPoint)point {
    SketchInfo *info = [_sketches[path.item] copy];
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil
        actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        UIAction *rename = [UIAction actionWithTitle:@"Rename" image:[UIImage systemImageNamed:@"pencil"] identifier:nil
            handler:^(UIAction *a) { [self renameSketch:info]; }];
        UIAction *duplicate = [UIAction actionWithTitle:@"Duplicate" image:[UIImage systemImageNamed:@"plus.square.on.square"]
            identifier:nil handler:^(UIAction *a) {
                [SketchStore.shared duplicate:info completion:^(NSError *error) { [self finished:error]; }];
            }];
        UIAction *remove = [UIAction actionWithTitle:@"Delete" image:[UIImage systemImageNamed:@"trash"] identifier:nil
            handler:^(UIAction *a) { [self confirmRemove:info]; }];
        remove.attributes = UIMenuElementAttributesDestructive;
        return [UIMenu menuWithTitle:@"" children:@[rename, duplicate, remove]];
    }];
}

- (void)finished:(NSError *)error {
    [self reload];
    if (!error) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"That didn’t work"
        message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)renameSketch:(SketchInfo *)info {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Rename Sketch" message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = info.title;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.autocapitalizationType = UITextAutocapitalizationTypeSentences;
    }];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Rename" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *title = [weakAlert.textFields.firstObject.text
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!title.length) return;
        info.title = title;
        [SketchStore.shared save:info drawing:nil thumbnail:NO completion:^(NSError *error) { [self finished:error]; }];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)confirmRemove:(SketchInfo *)info {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:[NSString stringWithFormat:@"Delete “%@”?", info.title]
        message:@"This can’t be undone." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [SketchStore.shared remove:info completion:^(NSError *error) { [self finished:error]; }];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end
