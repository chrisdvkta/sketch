#import "SketchStore.h"

static NSString *const kRoot = @"/var/mobile/Documents/Sketch";

@implementation SketchInfo
- (id)copyWithZone:(NSZone *)zone {
    SketchInfo *copy = [SketchInfo new];
    copy.identifier = self.identifier;
    copy.title = self.title;
    copy.modified = self.modified;
    copy.zoom = self.zoom;
    copy.center = self.center;
    return copy;
}
@end

@implementation SketchStore {
    dispatch_queue_t _queue;
    dispatch_queue_t _imageQueue;
    NSCache<NSString *, UIImage *> *_thumbnails;
}

+ (SketchStore *)shared {
    static SketchStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [SketchStore new]; });
    return store;
}

- (instancetype)init {
    if ((self = [super init])) {
        // Utility priority keeps saving from competing with touch handling.
        _queue = dispatch_queue_create("sketch.store",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
        _imageQueue = dispatch_queue_create("sketch.thumbnails",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
        _thumbnails = [NSCache new];
        _thumbnails.countLimit = 60;
    }
    return self;
}

- (NSString *)path:(NSString *)identifier file:(NSString *)file {
    return [[kRoot stringByAppendingPathComponent:identifier] stringByAppendingPathComponent:file];
}

- (void)run:(dispatch_qos_class_t)qos block:(dispatch_block_t)block {
    dispatch_async(_queue, dispatch_block_create_with_qos_class(DISPATCH_BLOCK_ENFORCE_QOS_CLASS, qos, 0, block));
}

#pragma mark Metadata (store queue only)

- (BOOL)writeInfo:(SketchInfo *)info error:(NSError **)error {
    NSDictionary *json = @{
        @"title": info.title, @"modified": @(info.modified.timeIntervalSince1970),
        @"zoom": @(info.zoom), @"x": @(info.center.x), @"y": @(info.center.y),
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:json options:0 error:error];
    return data && [data writeToFile:[self path:info.identifier file:@"meta.json"] options:NSDataWritingAtomic error:error];
}

- (SketchInfo *)readInfo:(NSString *)identifier {
    SketchInfo *info = [SketchInfo new];
    info.identifier = identifier;
    info.title = @"Untitled";
    info.modified = [NSDate distantPast];
    NSData *data = [NSData dataWithContentsOfFile:[self path:identifier file:@"meta.json"]];
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![json isKindOfClass:NSDictionary.class]) return info;  // still list it, so its drawing stays reachable
    if ([json[@"title"] isKindOfClass:NSString.class]) info.title = json[@"title"];
    double (^number)(NSString *) = ^double(NSString *key) {
        return [json[key] isKindOfClass:NSNumber.class] ? [json[key] doubleValue] : 0;
    };
    info.modified = [NSDate dateWithTimeIntervalSince1970:number(@"modified")];
    info.zoom = number(@"zoom");
    info.center = CGPointMake(number(@"x"), number(@"y"));
    return info;
}

#pragma mark Sketches

- (void)list:(void (^)(NSArray<SketchInfo *> *))completion {
    [self run:QOS_CLASS_USER_INITIATED block:^{
        NSMutableArray *found = [NSMutableArray array];
        for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:kRoot error:nil]) {
            if ([[NSUUID alloc] initWithUUIDString:name]) [found addObject:[self readInfo:name]];
        }
        [found sortUsingComparator:^(SketchInfo *a, SketchInfo *b) { return [b.modified compare:a.modified]; }];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(found); });
    }];
}

- (SketchInfo *)create {
    SketchInfo *info = [SketchInfo new];
    info.identifier = NSUUID.UUID.UUIDString;
    info.title = @"Untitled";
    info.modified = [NSDate date];
    return info;
}

- (void)load:(SketchInfo *)info completion:(void (^)(PKDrawing *, NSError *))completion {
    NSString *path = [self path:info.identifier file:@"drawing.data"];
    [self run:QOS_CLASS_USER_INITIATED block:^{
        NSError *error = nil;
        PKDrawing *drawing = nil;
        if (![NSFileManager.defaultManager fileExistsAtPath:path]) {
            drawing = [PKDrawing new];
        } else {
            NSData *data = [NSData dataWithContentsOfFile:path options:0 error:&error];
            if (data) drawing = [[PKDrawing alloc] initWithData:data error:&error];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(drawing, error); });
    }];
}

- (void)save:(SketchInfo *)live drawing:(PKDrawing *)drawing thumbnail:(BOOL)thumbnail
  completion:(void (^)(NSError *))completion {
    SketchInfo *info = [live copy];
    [self run:QOS_CLASS_UTILITY block:^{
        NSError *error = nil;
        BOOL ok = [NSFileManager.defaultManager createDirectoryAtPath:[self path:info.identifier file:@""]
                                          withIntermediateDirectories:YES attributes:nil error:&error];
        if (ok && drawing) {
            ok = [drawing.dataRepresentation writeToFile:[self path:info.identifier file:@"drawing.data"]
                                                 options:NSDataWritingAtomic error:&error];
        }
        if (ok) ok = [self writeInfo:info error:&error];
        if (ok && drawing && thumbnail) [self writeThumbnail:drawing identifier:info.identifier];
        NSError *result = ok ? nil : error;
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(result); });
    }];
}

- (void)duplicate:(SketchInfo *)source completion:(void (^)(NSError *))completion {
    SketchInfo *copy = [source copy];
    copy.identifier = NSUUID.UUID.UUIDString;
    copy.title = [source.title stringByAppendingString:@" copy"];
    copy.modified = [NSDate date];
    [self run:QOS_CLASS_USER_INITIATED block:^{
        NSError *error = nil;
        BOOL ok = [NSFileManager.defaultManager copyItemAtPath:[kRoot stringByAppendingPathComponent:source.identifier]
                                                        toPath:[kRoot stringByAppendingPathComponent:copy.identifier]
                                                         error:&error] && [self writeInfo:copy error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(ok ? nil : error); });
    }];
}

- (void)remove:(SketchInfo *)info completion:(void (^)(NSError *))completion {
    [self run:QOS_CLASS_USER_INITIATED block:^{
        NSError *error = nil;
        BOOL ok = [NSFileManager.defaultManager
            removeItemAtPath:[kRoot stringByAppendingPathComponent:info.identifier] error:&error];
        [self->_thumbnails removeObjectForKey:info.identifier];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(ok ? nil : error); });
    }];
}

#pragma mark Thumbnails

- (void)writeThumbnail:(PKDrawing *)drawing identifier:(NSString *)identifier {
    NSString *path = [self path:identifier file:@"thumb.png"];
    CGRect bounds = drawing.bounds;
    if (CGRectIsEmpty(bounds) || CGRectIsNull(bounds)) {
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
        [_thumbnails removeObjectForKey:identifier];
        return;
    }
    bounds = CGRectInset(bounds, -20, -20);
    CGFloat width = MAX(MAX(bounds.size.width, bounds.size.height * 4 / 3), 400), height = width * 3 / 4;
    CGRect area = CGRectMake(CGRectGetMidX(bounds) - width / 2, CGRectGetMidY(bounds) - height / 2, width, height);
    __block UIImage *image;
    [[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight]
        performAsCurrentTraitCollection:^{ image = [drawing imageFromRect:area scale:480 / width]; }];
    NSData *png = image ? UIImagePNGRepresentation(image) : nil;
    if ([png writeToFile:path atomically:YES]) [_thumbnails removeObjectForKey:identifier];
}

- (void)thumbnail:(SketchInfo *)info completion:(void (^)(UIImage *))completion {
    UIImage *cached = [_thumbnails objectForKey:info.identifier];
    if (cached) return completion(cached);
    NSString *path = [self path:info.identifier file:@"thumb.png"];
    dispatch_async(_imageQueue, ^{
        // Decode here so scrolling the library never decodes on the main thread.
        UIImage *image = [[UIImage imageWithContentsOfFile:path] imageByPreparingForDisplay];
        if (image) [self->_thumbnails setObject:image forKey:info.identifier];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(image); });
    });
}
@end
