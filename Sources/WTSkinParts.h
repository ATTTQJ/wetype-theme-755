#import <Foundation/Foundation.h>

// Opt-in snapshots belong to the document only. No libraries or input history.
FOUNDATION_EXPORT NSString *const WTSkinParts;
FOUNDATION_EXPORT NSDictionary *WTSkinCapturePart(NSString *part, NSDictionary *live);
FOUNDATION_EXPORT NSDictionary *WTSkinPartAssets(NSDictionary *parts);
FOUNDATION_EXPORT void WTApplySkinParts(NSMutableDictionary *settings, NSDictionary *parts);
FOUNDATION_EXPORT void WTRemapSkinParts(NSMutableDictionary *style, NSDictionary *mapping);
