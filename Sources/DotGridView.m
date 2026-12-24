#import "DotGridView.h"

static const CGFloat kSpacing = 24;

@implementation DotGridView {
    UIView *_dots;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.clipsToBounds = YES;
        _dots = [UIView new];
        _dots.layer.anchorPoint = CGPointZero;
        [self addSubview:_dots];
        [self updatePattern];
    }
    return self;
}

- (void)updatePattern {
    UIColor *color = [UIColor.systemGray3Color resolvedColorWithTraitCollection:self.traitCollection];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(kSpacing, kSpacing)];
    UIImage *tile = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        CGContextFillEllipseInRect(context.CGContext, CGRectMake(kSpacing / 2 - 1, kSpacing / 2 - 1, 2, 2));
    }];
    _dots.backgroundColor = [UIColor colorWithPatternImage:tile];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previous]) [self updatePattern];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _dots.bounds = CGRectMake(0, 0, self.bounds.size.width + 2 * kSpacing, self.bounds.size.height + 2 * kSpacing);
}

- (void)followOffset:(CGPoint)offset zoom:(CGFloat)zoom {
    // Scale stays within 1-2x; beyond that the grid moves to the next doubling of its spacing.
    CGFloat scale = zoom / pow(2, floor(log2(zoom))), step = kSpacing * scale;
    CGFloat x = -fmod(offset.x, step), y = -fmod(offset.y, step);
    if (x > 0) x -= step;
    if (y > 0) y -= step;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _dots.layer.position = CGPointZero;
    _dots.layer.affineTransform = CGAffineTransformMake(scale, 0, 0, scale, x, y);
    [CATransaction commit];
}
@end
