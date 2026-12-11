#import "WTCaptionFont.h"

NSString *const WTLogoKey = @"logoStyle";
NSString *const WTSpaceKey = @"spaceStyle";
NSString *const WTCaptionFontFile = @"fontFile";
NSString *const WTLogoSystemFont = @"useSystemFont";

NSString *WTValidatedCaptionFontFile(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *filename = value;
    NSString *extension = filename.pathExtension;
    if (![extension isEqual:@"ttf"] && ![extension isEqual:@"otf"]) return nil;
    NSString *stem = filename.stringByDeletingPathExtension;
    if (stem.length != 36 || ![[NSUUID alloc] initWithUUIDString:stem]) return nil;
    return filename;
}

BOOL WTLogoUsesSystemFont(NSDictionary *style) {
    return [style isKindOfClass:NSDictionary.class] && [style[WTLogoSystemFont] isEqual:@YES];
}

void WTSetLogoSystemFont(NSMutableDictionary *settings, BOOL enabled) {
    NSDictionary *style = settings[WTLogoKey];
    if (![style isKindOfClass:NSDictionary.class]) style = @{};
    if (!enabled && !style[WTLogoSystemFont]) return;
    NSMutableDictionary *updated = [style mutableCopy];
    updated[WTLogoSystemFont] = enabled ? @YES : nil;
    if (enabled) [updated removeObjectForKey:WTCaptionFontFile];
    settings[WTLogoKey] = updated;
}

void WTRewriteCaptionFontReferences(NSMutableDictionary *settings,
    NSString *(^resolve)(NSString *styleKey, NSString *filename)) {
    for (NSString *styleKey in @[WTLogoKey, WTSpaceKey]) {
        NSDictionary *style = settings[styleKey];
        if (![style isKindOfClass:NSDictionary.class]) continue;
        id stored = style[WTCaptionFontFile];
        NSString *filename = WTValidatedCaptionFontFile(stored);
        NSString *replacement = WTValidatedCaptionFontFile(resolve(styleKey, filename));
        if ((!stored && !replacement) || [stored isEqual:replacement]) continue;
        NSMutableDictionary *updated = [style mutableCopy];
        updated[WTCaptionFontFile] = replacement;
        settings[styleKey] = updated;
    }
}
