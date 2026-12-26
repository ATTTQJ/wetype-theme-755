#import "WTPreviewCatalogStore.h"
#import "WTRuntimeWorkPolicy.h"
#import <fcntl.h>
#import <sys/file.h>
#import <unistd.h>

@implementation WTPreviewCatalogStore {
    NSURL *(^_url)(void);
    dispatch_queue_t _writer;
    NSMutableDictionary *_pending, *_latest;
    BOOL _queued;
}
- (instancetype)initWithURLProvider:(NSURL *(^)(void))provider {
    if ((self = [super init])) {
        _url = [provider copy];
        _writer = dispatch_queue_create("com.wetype-theme.preview-catalog", DISPATCH_QUEUE_SERIAL);
        _pending = [NSMutableDictionary new];
        _latest = [NSMutableDictionary new];
    }
    return self;
}

// Only one keyboard process usually writes. A stable sidecar also prevents
// lost panels when two extension processes overlap around a host switch. Do
// not block waiting for another process that iOS may already have suspended.
- (BOOL)merge:(NSDictionary *)batch {
    NSURL *url = _url();
    if (!url.isFileURL) return NO;
    NSURL *lockURL = [url URLByAppendingPathExtension:@"lock"];
    int fd = open(lockURL.fileSystemRepresentation, O_CREAT | O_RDWR | O_CLOEXEC, 0600);
    if (fd < 0) return NO;
    if (flock(fd, LOCK_EX | LOCK_NB) != 0) { close(fd); return NO; }
    BOOL ok = NO;
    @try {
        NSDictionary *file = [NSDictionary dictionaryWithContentsOfURL:url];
        if (!file && [NSFileManager.defaultManager fileExistsAtPath:url.path]) return NO;
        NSMutableDictionary *merged = [file mutableCopy] ?: [NSMutableDictionary new];
        BOOL changed = NO;
        for (NSString *panel in batch) {
            NSDictionary *old = merged[panel], *entry = batch[panel];
            if ((!old && merged.count >= WTPreviewPanelLimit) || [old isEqual:entry]) continue;
            merged[panel] = entry;
            changed = YES;
        }
        ok = !changed || [merged writeToURL:url atomically:YES];
    } @finally {
        close(fd); // releases flock, including on an early return
    }
    return ok;
}

- (BOOL)drainScheduled:(BOOL)scheduled {
    NSDictionary *batch;
    @synchronized (self) {
        if (scheduled) _queued = NO;
        if (!_pending.count) return YES;
        batch = _pending;
        _pending = [NSMutableDictionary new];
    }
    if ([self merge:batch]) return YES;
    @synchronized (self) {
        // An older failed write may not overwrite a newer submission.
        for (NSString *panel in batch)
            if (!_pending[panel] && _pending.count < WTPreviewPanelLimit) _pending[panel] = batch[panel];
    }
    return NO;
}

- (void)publish:(NSDictionary *)entry forPanel:(NSString *)panel {
    if (!panel.length || !entry.count) return;
    @synchronized (self) {
        NSDictionary *last = _latest[panel];
        WTPreviewOffer offer = WTPlanPreviewOffer([last isEqual:entry], last != nil, _latest.count,
                                                  _pending[panel] != nil, _pending.count, _queued);
        if (offer == WTPreviewIgnore) return;
        _latest[panel] = entry;
        _pending[panel] = entry;
        if (offer == WTPreviewReplacePending) return;
        _queued = YES;
        dispatch_async(_writer, ^{ @autoreleasepool { [self drainScheduled:YES]; } });
    }
}

- (void)discardComparisonCache {
    @synchronized (self) { [_latest removeAllObjects]; }
}

- (BOOL)flushOnHide {
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    __block BOOL ok = NO;
    dispatch_async(_writer, ^{ @autoreleasepool {
        ok = [self drainScheduled:NO];
        dispatch_semaphore_signal(finished);
    } });
    // Never stall the host indefinitely while it is hiding its keyboard. A
    // slow write continues on the serial queue if this deadline expires.
    BOOL completed = dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC)) == 0;
    [self discardComparisonCache];
    return completed && ok;
}
@end
