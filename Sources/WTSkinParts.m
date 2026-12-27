#import "WTSkinParts.h"
#import "WTAssetStore.h"
#import "WTBackupArchive.h"
#import "WTCaptionFont.h"
#import "WTKeyLayout.h"
#import "WTThemeModel.h"
#import <math.h>

NSString *const WTSkinParts = @"skinParts";

static NSDictionary *WTFields(NSDictionary *values, NSArray *fields) {
    NSMutableDictionary *result = [NSMutableDictionary new];
    for (NSString *key in fields) result[key] = values[key];
    return [result copy];
}

static BOOL WTValidPartAsset(NSDictionary *asset, BOOL icon) {
    if (![asset isKindOfClass:NSDictionary.class]) return NO;
    if (!asset.count) return !icon;
    if (icon && [asset isEqual:@{@"hidden":@YES}]) return YES;
    if (!WTAssetFileName(asset)) return NO;
    for (NSString *key in asset)
        if (![@[@"file", @"postScript", @"name"] containsObject:key] ||
            ![asset[key] isKindOfClass:NSString.class] || [asset[key] length] > 512) return NO;
    return YES;
}

static BOOL WTValidPartCaption(NSDictionary *value, NSInteger maxMode) {
    return WTBackupCaptionIsValid(value, maxMode) &&
        [WTFields(value, @[@"mode", @"text", @"font", @"background"]) isEqual:value];
}

NSDictionary *WTSkinCapturePart(NSString *part, NSDictionary *live) {
    if (![live isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *values = WTValidatedSettings(live);
    if ([part isEqual:@"layout"]) {
        NSArray *fields = @[WTKeyLayouts, WTLinkedKeyLayouts, WTKeySwaps];
        if ([values[WTKeyRemovals] count]) fields = [fields arrayByAddingObject:WTKeyRemovals];
        if ([values[WTKeyHitAreas] count]) fields = [fields arrayByAddingObject:WTKeyHitAreas];
        return WTFields(values, fields);
    }
    if ([part isEqual:@"icons"]) {
        NSDictionary *icons = values[WTIconAssets];
        if (icons.count > 256) return nil;
        for (NSString *slot in icons)
            if (!WTValidCaption(slot) || !WTValidPartAsset(icons[slot], YES)) return nil;
        return @{WTIconAssets:icons};
    }
    if ([part isEqual:@"sound"]) {
        if (!WTValidPartAsset(values[WTAudioAsset], NO)) return nil;
        if ([values[WTAudioGroups] count]) return WTFields(values, @[WTAudioAsset, WTAudioGroups]);
        return @{WTAudioAsset:values[WTAudioAsset]};
    }
    if ([part isEqual:@"font"]) {
        if (!WTValidPartAsset(values[WTFontAsset], NO)) return nil;
        return @{WTFont:values[WTFont], WTFontAsset:values[WTFontAsset],
                 WTLogoKey:WTFields(values[WTLogoKey], @[WTCaptionFontFile, WTLogoSystemFont]),
                 WTSpaceKey:WTFields(values[WTSpaceKey], @[WTCaptionFontFile])};
    }
    if ([part isEqual:@"bars"]) {
        NSDictionary *metrics = values[@"elementMetrics"];
        if (![metrics isKindOfClass:NSDictionary.class] || metrics.count > 1024 ||
            !WTValidIdleToolsMetrics(metrics)) return nil;
        for (NSString *key in metrics) {
            NSNumber *n = metrics[key];
            if (!WTValidCaption(key) || ![n isKindOfClass:NSNumber.class] ||
                !isfinite(n.doubleValue) || fabs(n.doubleValue) > 1024) return nil;
        }
        // Older bars parts are checked by exact dictionary equality.
        NSArray *fields = @[@"elementMetrics", WTCandidateBackgroundVisible, WTToolbarBackgroundVisible];
        for (NSString *key in @[WTIdleToolsVisible, WTIdleToolsTapAction, WTIdleToolsSwipeAction, WTIdleToolsFollowIcon])
            if (live[key]) fields = [fields arrayByAddingObject:key];
        return WTFields(values, fields);
    }
    if ([part isEqual:@"labels"]) {
        NSMutableDictionary *text = [WTFields(values, @[WTReturnMode, WTReturnText, WTReturnStatesKey,
                                                        WTLogoKey, WTSpaceKey]) mutableCopy];
        WTRewriteCaptionFontReferences(text, ^NSString *(__unused NSString *key, __unused NSString *file) { return nil; });
        WTSetLogoSystemFont(text, NO);
        if (!WTValidPartCaption(text[WTLogoKey], 3) || !WTValidPartCaption(text[WTSpaceKey], 3) ||
            [text[WTReturnStatesKey] count] > 64) return nil;
        for (NSString *key in text[WTReturnStatesKey])
            if (!WTValidCaption(key) || !WTValidPartCaption(text[WTReturnStatesKey][key], 2)) return nil;
        return [text copy];
    }
    return nil;
}

static void WTMergeParts(NSMutableDictionary *settings, NSDictionary *parts) {
    if (parts[@"sound"]) settings[WTAudioGroups] = @{};
    if (parts[@"bars"]) {
        NSDictionary *defaults = WTDefaults();
        for (NSString *key in @[WTIdleToolsVisible, WTIdleToolsTapAction, WTIdleToolsSwipeAction, WTIdleToolsFollowIcon])
            if (!parts[@"bars"][key]) settings[key] = defaults[key];
    }
    if (parts[@"layout"]) {
        settings[WTKeyHitAreas] = @{};
        settings[WTKeyRemovals] = @{};
    }
    for (NSString *name in @[@"layout", @"icons", @"sound", @"bars"])
        if (parts[name]) [settings addEntriesFromDictionary:parts[name]];
    if (!parts[@"font"] && !parts[@"labels"]) return;
    NSDictionary *font = parts[@"font"] ?: [settings copy];
    if (parts[@"labels"]) [settings addEntriesFromDictionary:parts[@"labels"]];
    settings[WTFont] = font[WTFont];
    settings[WTFontAsset] = font[WTFontAsset];
    WTRewriteCaptionFontReferences(settings, ^NSString *(NSString *key, __unused NSString *file) {
        return font[key][WTCaptionFontFile];
    });
    WTSetLogoSystemFont(settings, WTLogoUsesSystemFont(font[WTLogoKey]));
}

// Validate the whole snapshot before any key is merged into live settings.
NSDictionary *WTSkinPartAssets(NSDictionary *parts) {
    if (![parts isKindOfClass:NSDictionary.class] || parts.count > 6) return nil;
    if (!parts.count) return @{};
    for (NSString *part in parts)
        if (![WTSkinCapturePart(part, parts[part]) isEqual:parts[part]]) return nil;
    NSMutableDictionary *values = [WTDefaults() mutableCopy];
    WTMergeParts(values, parts);
    return WTBackupAssets(values, YES, YES);
}

void WTApplySkinParts(NSMutableDictionary *settings, NSDictionary *parts) {
    if (!parts.count) return;
    WTMergeParts(settings, parts);
    NSDictionary *assets = WTSkinPartAssets(parts);
    for (NSString *file in assets) {
        WTAssetKind kind = [assets[file][0] integerValue];
        if (kind != WTAssetFont && kind != WTAssetAudio) continue;
        NSString *key = kind == WTAssetFont ? WTFontLibrary : WTAudioLibrary;
        NSArray *library = settings[key] ?: @[];
        BOOL exists = NO;
        for (id item in library) if ([WTAssetFileName(item) isEqual:file]) { exists = YES; break; }
        if (!exists) {
            NSDictionary *item = assets[file][1];
            if (![item[@"name"] length]) {
                NSMutableDictionary *named = [item mutableCopy];
                named[@"name"] = kind == WTAssetFont ? @"皮肤字体" : @"皮肤按键音";
                item = [named copy];
            }
            settings[key] = [library arrayByAddingObject:item];
        }
    }
}

static NSDictionary *WTRemappedAsset(NSDictionary *asset, NSDictionary *mapping) {
    NSString *file = WTAssetFileName(asset);
    if (!file) return asset;
    NSMutableDictionary *result = [asset mutableCopy];
    result[@"file"] = mapping[file][@"file"];
    if (mapping[file][@"postScript"]) result[@"postScript"] = mapping[file][@"postScript"];
    return [result copy];
}

void WTRemapSkinParts(NSMutableDictionary *style, NSDictionary *mapping) {
    NSMutableDictionary *parts = [style[WTSkinParts] mutableCopy];
    for (NSString *part in @[@"icons", @"sound", @"font"]) {
        NSMutableDictionary *values = [parts[part] mutableCopy];
        if (!values) continue;
        if (values[WTIconAssets]) {
            NSMutableDictionary *icons = [values[WTIconAssets] mutableCopy];
            for (NSString *slot in values[WTIconAssets]) icons[slot] = WTRemappedAsset(icons[slot], mapping);
            values[WTIconAssets] = [icons copy];
        }
        if (values[WTAudioGroups]) {
            NSMutableDictionary *groups = [NSMutableDictionary new];
            for (NSString *group in values[WTAudioGroups])
                groups[group] = WTRemappedAsset(values[WTAudioGroups][group], mapping);
            values[WTAudioGroups] = [groups copy];
        }
        for (NSString *key in @[WTFontAsset, WTAudioAsset])
            if (values[key]) values[key] = WTRemappedAsset(values[key], mapping);
        WTRewriteCaptionFontReferences(values, ^NSString *(__unused NSString *key, NSString *file) {
            return file ? mapping[file][@"file"] : nil;
        });
        parts[part] = [values copy];
    }
    style[WTSkinParts] = [parts copy];
}
