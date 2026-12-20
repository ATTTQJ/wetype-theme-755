#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSURL *WTContainerURL(void);
FOUNDATION_EXPORT NSURL *WTAssetDirectory(void);
typedef NS_ENUM(NSInteger, WTAssetKind) { WTAssetIcon, WTAssetFont, WTAssetAudio };
FOUNDATION_EXPORT NSDictionary *WTImportThemeAsset(NSURL *source, WTAssetKind kind, NSError **error);
FOUNDATION_EXPORT NSString *WTAssetFileName(id asset);
FOUNDATION_EXPORT NSURL *WTAssetURL(id asset);
