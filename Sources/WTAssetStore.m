#import "WTAssetStore.h"

NSURL *WTAssetDirectory(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeThemeAssets" isDirectory:YES];
}

NSString *WTAssetFileName(id asset) {
    if (![asset isKindOfClass:NSDictionary.class]) return nil;
    id filename = asset[@"file"];
    if (![filename isKindOfClass:NSString.class] || [filename length] > 48) return nil;
    if (![[NSUUID alloc] initWithUUIDString:[filename stringByDeletingPathExtension]]) return nil;
    if (![@[@"png", @"otf", @"ttf", @"aif", @"wav", @"caf"] containsObject:[filename pathExtension]]) return nil;
    return filename;
}

NSURL *WTAssetURL(id asset) {
    NSString *filename = WTAssetFileName(asset);
    return filename ? [WTAssetDirectory() URLByAppendingPathComponent:filename isDirectory:NO] : nil;
}
