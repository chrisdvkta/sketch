#import <UIKit/UIKit.h>

/// Dots that follow the canvas. Panning and zooming only change a layer transform, so nothing is redrawn.
@interface DotGridView : UIView
- (void)followOffset:(CGPoint)offset zoom:(CGFloat)zoom;
@end
