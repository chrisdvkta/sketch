#import <PencilKit/PencilKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SketchInfo : NSObject <NSCopying>
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, strong) NSDate *modified;
@property (nonatomic) double zoom;       // 0 until the sketch has been opened once
@property (nonatomic) CGPoint center;    // canvas point in the middle of the screen
@end

/// All disk work runs in order on one background queue; completions arrive on the main queue.
@interface SketchStore : NSObject
@property (class, readonly) SketchStore *shared;
- (void)list:(void (^)(NSArray<SketchInfo *> *sketches))completion;
- (SketchInfo *)create;
- (void)load:(SketchInfo *)info completion:(void (^)(PKDrawing *_Nullable drawing, NSError *_Nullable error))completion;
/// A nil drawing saves only the title and view position.
- (void)save:(SketchInfo *)info drawing:(nullable PKDrawing *)drawing thumbnail:(BOOL)thumbnail
  completion:(nullable void (^)(NSError *_Nullable error))completion;
- (void)duplicate:(SketchInfo *)info completion:(void (^)(NSError *_Nullable error))completion;
- (void)remove:(SketchInfo *)info completion:(void (^)(NSError *_Nullable error))completion;
- (void)thumbnail:(SketchInfo *)info completion:(void (^)(UIImage *_Nullable image))completion;
@end

NS_ASSUME_NONNULL_END
