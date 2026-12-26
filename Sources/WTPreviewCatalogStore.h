#import <Foundation/Foundation.h>

// The caller supplies immutable property-list snapshots. No file or container
// lookup is performed on the submitter's thread. Reads keep the 0.5.4 format.
@interface WTPreviewCatalogStore : NSObject
- (instancetype)initWithURLProvider:(NSURL *(^)(void))provider;
- (void)publish:(NSDictionary *)entry forPanel:(NSString *)panel;
// A lifecycle-only barrier, never part of a touch/layout path. Returns NO if
// storage is unavailable; the most recent failed updates remain retryable.
- (BOOL)flushOnHide;
- (void)discardComparisonCache;
@end
