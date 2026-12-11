#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString *const WTLogoKey;
FOUNDATION_EXPORT NSString *const WTSpaceKey;
FOUNDATION_EXPORT NSString *const WTCaptionFontFile;
FOUNDATION_EXPORT NSString *const WTLogoSystemFont;

FOUNDATION_EXPORT NSString *WTValidatedCaptionFontFile(id value);
FOUNDATION_EXPORT BOOL WTLogoUsesSystemFont(NSDictionary *style);
FOUNDATION_EXPORT void WTSetLogoSystemFont(NSMutableDictionary *settings, BOOL enabled);
FOUNDATION_EXPORT void WTRewriteCaptionFontReferences(NSMutableDictionary *settings,
    NSString *(^resolve)(NSString *styleKey, NSString *filename));
