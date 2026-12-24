#import "CanvasViewController.h"
#import "DotGridView.h"
#import "ShapeRecognizer.h"

static const CGFloat kCanvasSide = 20000;
static const CGFloat kMinZoom = 0.1, kMaxZoom = 4;
static NSString *const kShapesKey = @"shapesMode", *const kGridKey = @"dotGrid";

@interface CanvasViewController () <PKCanvasViewDelegate>
@end

@implementation CanvasViewController {
    SketchInfo *_info;
    PKCanvasView *_canvas;
    PKToolPicker *_picker;
    DotGridView *_grid;
    NSUndoManager *_undo;
    UIButton *_titleButton;
    UISegmentedControl *_mode;
    UIBarButtonItem *_undoItem, *_redoItem, *_gridItem;
    BOOL _loaded, _placed, _dirty, _moved, _needsThumbnail;
    NSDate *_strokeStart;   // set while a stroke may still be turned into a shape
    NSDate *_dirtySince;
}

- (instancetype)initWithSketch:(SketchInfo *)info {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _info = info;
        _undo = [NSUndoManager new];
    }
    return self;
}

// The canvas finds this through the responder chain, so each sketch has its own undo history.
- (NSUndoManager *)undoManager { return _undo; }

- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures { return UIRectEdgeAll; }

#pragma mark Setup

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    _canvas = [[PKCanvasView alloc] initWithFrame:self.view.bounds];
    _canvas.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _canvas.delegate = self;
    _canvas.drawingPolicy = PKCanvasViewDrawingPolicyAnyInput;
    _canvas.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _canvas.minimumZoomScale = kMinZoom;
    _canvas.maximumZoomScale = kMaxZoom;
    _canvas.showsHorizontalScrollIndicator = _canvas.showsVerticalScrollIndicator = NO;
    _canvas.scrollsToTop = NO;
    _canvas.userInteractionEnabled = NO;
    [self.view addSubview:_canvas];

    _picker = [PKToolPicker new];
    _picker.stateAutosaveName = @"Sketch";
    _picker.showsDrawingPolicyControls = NO;
    [_picker addObserver:_canvas];

    [self setUpBar];
    [self applyGrid];

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[NSUndoManagerDidUndoChangeNotification, NSUndoManagerDidRedoChangeNotification,
                                      NSUndoManagerDidCloseUndoGroupNotification]) {
        [center addObserver:self selector:@selector(updateUndoButtons) name:name object:_undo];
    }
    [center addObserver:self selector:@selector(enteredBackground)
                   name:UIApplicationDidEnterBackgroundNotification object:nil];

    __weak typeof(self) weakSelf = self;
    [SketchStore.shared load:_info completion:^(PKDrawing *drawing, NSError *error) {
        [weakSelf finishLoading:drawing error:error];
    }];
}

- (UIBarButtonItem *)item:(NSString *)symbol label:(NSString *)label action:(SEL)action {
    UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:symbol]
                                                             style:UIBarButtonItemStylePlain target:self action:action];
    item.accessibilityLabel = label;
    return item;
}

- (void)setUpBar {
    _titleButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _titleButton.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    _titleButton.tintColor = UIColor.labelColor;
    _titleButton.accessibilityHint = @"Renames this sketch";
    [_titleButton setTitle:_info.title forState:UIControlStateNormal];
    [_titleButton addTarget:self action:@selector(rename) forControlEvents:UIControlEventTouchUpInside];
    self.navigationItem.titleView = _titleButton;

    UIImage *freehand = [UIImage systemImageNamed:@"scribble"], *shapes = [UIImage systemImageNamed:@"square.on.circle"];
    freehand.accessibilityLabel = @"Freehand";
    shapes.accessibilityLabel = @"Shapes";
    _mode = [[UISegmentedControl alloc] initWithItems:@[freehand, shapes]];
    _mode.selectedSegmentIndex = [NSUserDefaults.standardUserDefaults boolForKey:kShapesKey];
    [_mode addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];

    _undoItem = [self item:@"arrow.uturn.backward" label:@"Undo" action:@selector(undoTapped)];
    _redoItem = [self item:@"arrow.uturn.forward" label:@"Redo" action:@selector(redoTapped)];
    _gridItem = [self item:@"circle.grid.3x3" label:@"Dot grid" action:@selector(toggleGrid)];
    UIBarButtonItem *fit = [self item:@"arrow.up.left.and.arrow.down.right" label:@"Show everything" action:@selector(fit)];
    self.navigationItem.rightBarButtonItems =
        @[[[UIBarButtonItem alloc] initWithCustomView:_mode], fit, _gridItem, _redoItem, _undoItem];
    [self updateUndoButtons];
}

- (void)finishLoading:(PKDrawing *)drawing error:(NSError *)error {
    if (!drawing) {
        // Never enable editing here: saving would overwrite a file that might be recoverable.
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"This sketch couldn’t be opened"
            message:[NSString stringWithFormat:@"Its file has been left untouched.\n%@", error.localizedDescription ?: @""]
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"Back" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self.navigationController popViewControllerAnimated:YES];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    _canvas.drawing = drawing;
    _loaded = YES;
    _canvas.userInteractionEnabled = YES;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!_placed && _canvas.bounds.size.width > 0) {
        _placed = YES;
        BOOL seen = _info.zoom > 0;
        [self showCenter:seen ? _info.center : CGPointMake(kCanvasSide / 2, kCanvasSide / 2)
                    zoom:seen ? _info.zoom : 1];
        _moved = NO;
    }
    [self syncGrid];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // The edge swipe would steal strokes that start at the left of the screen.
    self.navigationController.interactivePopGestureRecognizer.enabled = NO;
    [_picker setVisible:YES forFirstResponder:_canvas];
    [_canvas becomeFirstResponder];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController) {
        self.navigationController.interactivePopGestureRecognizer.enabled = YES;
        [_picker setVisible:NO forFirstResponder:_canvas];
        [_canvas resignFirstResponder];
        [self saveWithThumbnail:YES completion:nil];
    }
}

#pragma mark View position

- (CGPoint)visibleCenter {
    CGPoint o = _canvas.contentOffset;
    CGSize s = _canvas.bounds.size;
    return CGPointMake((o.x + s.width / 2) / _canvas.zoomScale, (o.y + s.height / 2) / _canvas.zoomScale);
}

- (void)showCenter:(CGPoint)center zoom:(CGFloat)zoom {
    zoom = MAX(kMinZoom, MIN(kMaxZoom, zoom));
    _canvas.zoomScale = zoom;
    _canvas.contentSize = CGSizeMake(kCanvasSide * zoom, kCanvasSide * zoom);
    CGSize s = _canvas.bounds.size;
    CGFloat maxX = MAX(0, kCanvasSide * zoom - s.width), maxY = MAX(0, kCanvasSide * zoom - s.height);
    _canvas.contentOffset = CGPointMake(MAX(0, MIN(maxX, center.x * zoom - s.width / 2)),
                                        MAX(0, MIN(maxY, center.y * zoom - s.height / 2)));
    [self syncGrid];
}

- (void)fit {
    CGRect bounds = _canvas.drawing.bounds;
    if (CGRectIsEmpty(bounds) || CGRectIsNull(bounds)) {
        [self showCenter:CGPointMake(kCanvasSide / 2, kCanvasSide / 2) zoom:1];
        return;
    }
    CGSize s = _canvas.bounds.size;
    // Leave room for the bar above and the tool picker below.
    CGFloat zoom = MIN((s.width - 80) / bounds.size.width, (s.height - 260) / bounds.size.height);
    [self showCenter:CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds)) zoom:MIN(zoom, 1.5)];
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    CGPoint center = [self visibleCenter];
    CGFloat zoom = _canvas.zoomScale;
    [coordinator animateAlongsideTransition:^(id context) { [self showCenter:center zoom:zoom]; } completion:nil];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView { _moved = YES; [self syncGrid]; }
- (void)scrollViewDidZoom:(UIScrollView *)scrollView { _moved = YES; [self syncGrid]; }

- (void)scrollViewDidEndZooming:(UIScrollView *)scrollView withView:(UIView *)view atScale:(CGFloat)scale {
    CGFloat side = kCanvasSide * scrollView.zoomScale;
    if (fabs(scrollView.contentSize.width - side) > 1 || fabs(scrollView.contentSize.height - side) > 1) {
        scrollView.contentSize = CGSizeMake(side, side);
    }
}

#pragma mark Dot grid

- (void)applyGrid {
    BOOL on = [NSUserDefaults.standardUserDefaults boolForKey:kGridKey];
    [_grid removeFromSuperview];
    _grid = nil;
    // Without the grid the canvas is opaque, which spares the GPU a full-screen blend.
    _canvas.opaque = !on;
    _canvas.backgroundColor = on ? UIColor.clearColor : UIColor.systemBackgroundColor;
    if (on) {
        _grid = [[DotGridView alloc] initWithFrame:self.view.bounds];
        _grid.autoresizingMask = _canvas.autoresizingMask;
        [self.view insertSubview:_grid belowSubview:_canvas];
        [self syncGrid];
    }
    _gridItem.image = [UIImage systemImageNamed:on ? @"circle.grid.3x3.fill" : @"circle.grid.3x3"];
}

- (void)syncGrid {
    if (_grid) [_grid followOffset:_canvas.contentOffset zoom:_canvas.zoomScale];
}

- (void)toggleGrid {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setBool:![defaults boolForKey:kGridKey] forKey:kGridKey];
    [self applyGrid];
}

#pragma mark Drawing

- (void)modeChanged {
    [NSUserDefaults.standardUserDefaults setBool:_mode.selectedSegmentIndex == 1 forKey:kShapesKey];
    _strokeStart = nil;
}

- (void)canvasViewDidBeginUsingTool:(PKCanvasView *)canvas {
    BOOL shapes = _mode.selectedSegmentIndex == 1 && [canvas.tool isKindOfClass:PKInkingTool.class];
    _strokeStart = shapes ? [NSDate date] : nil;
}

- (void)canvasViewDrawingDidChange:(PKCanvasView *)canvas {
    if (!_loaded) return;
    [self markDirty];
    [self updateUndoButtons];
    if (_undo.isUndoing || _undo.isRedoing) _strokeStart = nil;
    if (!_strokeStart) return;
    // Next turn of the run loop, so the rough stroke gets its own undo step.
    dispatch_async(dispatch_get_main_queue(), ^{ [self snapLastStroke]; });
}

- (void)snapLastStroke {
    NSDate *start = _strokeStart;
    UIGestureRecognizerState state = _canvas.drawingGestureRecognizer.state;
    // Replacing the drawing would interrupt a stroke that has already begun.
    if (!start || state == UIGestureRecognizerStateBegan || state == UIGestureRecognizerStateChanged) return;

    PKDrawing *before = _canvas.drawing;
    NSArray<PKStroke *> *strokes = before.strokes;
    PKStroke *rough = strokes.lastObject;
    if (!rough || [rough.path.creationDate timeIntervalSinceDate:start] < -1) return;
    _strokeStart = nil;

    PKStroke *clean = [self cleanStroke:rough];
    if (!clean) return;
    NSMutableArray *updated = [strokes mutableCopy];
    updated[updated.count - 1] = clean;
    [self replaceDrawing:[[PKDrawing alloc] initWithStrokes:updated] previous:before];
}

- (void)replaceDrawing:(PKDrawing *)drawing previous:(PKDrawing *)previous {
    [_undo registerUndoWithTarget:self handler:^(CanvasViewController *me) {
        [me replaceDrawing:previous previous:drawing];
    }];
    _canvas.drawing = drawing;
    [self markDirty];
    [self updateUndoButtons];
}

- (PKStroke *)cleanStroke:(PKStroke *)rough {
    PKStrokePath *path = rough.path;
    NSUInteger count = path.count;
    if (count < 2) return nil;
    CGAffineTransform transform = rough.transform;
    CGFloat scale = sqrt(fabs(transform.a * transform.d - transform.b * transform.c));

    SKPoint *points = malloc(count * sizeof(SKPoint));
    CGFloat width = 0, height = 0, opacity = 0, force = 0;
    for (NSUInteger i = 0; i < count; i++) {
        PKStrokePoint *p = path[i];
        CGPoint at = CGPointApplyAffineTransform(p.location, transform);
        points[i] = (SKPoint){at.x, at.y};
        width += p.size.width; height += p.size.height; opacity += p.opacity; force += p.force;
    }
    SKShape shape = SKRecognizeShape(points, count, 36 / _canvas.zoomScale);
    free(points);
    if (shape.kind == SKShapeNone) return nil;

    CGSize size = CGSizeMake(width / count * scale, height / count * scale);
    PKStrokePoint *sample = path[count / 2];
    NSMutableArray<PKStrokePoint *> *control = [NSMutableArray array];
    void (^add)(CGPoint) = ^(CGPoint at) {
        [control addObject:[[PKStrokePoint alloc] initWithLocation:at timeOffset:control.count * 0.008 size:size
            opacity:opacity / count force:force / count azimuth:sample.azimuth altitude:sample.altitude]];
    };
    BOOL smooth = shape.kind == SKShapeEllipse;
    for (size_t i = 0; i < shape.count; i++) {
        CGPoint at = CGPointMake(shape.vertices[i].x, shape.vertices[i].y);
        if (i > 0 && !smooth) {
            CGPoint from = CGPointMake(shape.vertices[i - 1].x, shape.vertices[i - 1].y);
            int steps = MAX(1, MIN(40, (int)(hypot(at.x - from.x, at.y - from.y) / 12)));
            for (int s = 1; s < steps; s++) {
                CGFloat t = (CGFloat)s / steps;
                add(CGPointMake(from.x + t * (at.x - from.x), from.y + t * (at.y - from.y)));
            }
        }
        // The path is a B-spline: repeating a point three times makes it a sharp corner.
        int repeats = smooth && i > 0 && i < shape.count - 1 ? 1 : 3;
        for (int r = 0; r < repeats; r++) add(at);
    }
    PKStrokePath *clean = [[PKStrokePath alloc] initWithControlPoints:control creationDate:path.creationDate];
    return [[PKStroke alloc] initWithInk:rough.ink strokePath:clean transform:CGAffineTransformIdentity mask:nil];
}

- (void)undoTapped { _strokeStart = nil; [_undo undo]; }
- (void)redoTapped { _strokeStart = nil; [_undo redo]; }

- (void)updateUndoButtons {
    _undoItem.enabled = _undo.canUndo;
    _redoItem.enabled = _undo.canRedo;
}

#pragma mark Saving

- (void)markDirty {
    _dirty = _needsThumbnail = YES;
    if (!_dirtySince) _dirtySince = [NSDate date];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(autosave) object:nil];
    // One second after the last change, but never more than ten seconds behind.
    NSTimeInterval wait = MAX(0, MIN(1, 10 + _dirtySince.timeIntervalSinceNow));
    [self performSelector:@selector(autosave) withObject:nil afterDelay:wait];
}

- (void)autosave { [self saveWithThumbnail:NO completion:nil]; }

- (void)saveWithThumbnail:(BOOL)thumbnail completion:(void (^)(void))completion {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(autosave) object:nil];
    BOOL wantsThumbnail = thumbnail && _needsThumbnail;
    if (!_loaded || !(_dirty || _moved || wantsThumbnail)) {
        if (completion) completion();
        return;
    }
    if (_dirty) _info.modified = [NSDate date];
    _info.zoom = _canvas.zoomScale;
    _info.center = [self visibleCenter];
    PKDrawing *drawing = _dirty || wantsThumbnail ? _canvas.drawing : nil;
    _dirty = _moved = NO;
    _dirtySince = nil;
    if (wantsThumbnail) _needsThumbnail = NO;
    [SketchStore.shared save:_info drawing:drawing thumbnail:wantsThumbnail completion:^(NSError *error) {
        if (error) {
            self->_dirty = self->_needsThumbnail = YES;
            [self showSaveError:error];
        }
        [NSNotificationCenter.defaultCenter postNotificationName:@"SketchSaved" object:nil];
        if (completion) completion();
    }];
}

- (void)showSaveError:(NSError *)error {
    UIViewController *host = self.view.window.rootViewController ?: ((id<UIApplicationDelegate>)UIApplication.sharedApplication.delegate).window.rootViewController;
    if (host.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Your last changes weren’t saved"
        message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [host presentViewController:alert animated:YES completion:nil];
}

- (void)enteredBackground {
    UIApplication *app = UIApplication.sharedApplication;
    __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
    void (^end)(void) = ^{
        if (task != UIBackgroundTaskInvalid) [app endBackgroundTask:task];
        task = UIBackgroundTaskInvalid;
    };
    task = [app beginBackgroundTaskWithExpirationHandler:end];
    [self saveWithThumbnail:YES completion:end];
}

- (void)rename {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Rename Sketch" message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = self->_info.title;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.autocapitalizationType = UITextAutocapitalizationTypeSentences;
    }];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        [self->_canvas becomeFirstResponder];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Rename" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *title = [weakAlert.textFields.firstObject.text
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (title.length) {
            self->_info.title = title;
            [self->_titleButton setTitle:title forState:UIControlStateNormal];
            [self->_titleButton sizeToFit];
            [self markDirty];
        }
        [self->_canvas becomeFirstResponder];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end
