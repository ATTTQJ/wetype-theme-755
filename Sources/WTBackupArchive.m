#import "WTBackupArchive.h"
#import "WTAssetStore.h"
#import "WTThemeModel.h"
#import "WTCaptionFont.h"
#import "WTKeyLayout.h"

static NSString *const WTBackupFormat = @"WeTypeThemeConfiguration";
static NSUInteger const WTBackupSizeLimit = 128 * 1024 * 1024;

static void WTBackupError(NSError **error, NSString *message) {
    if (error) *error = [NSError errorWithDomain:@"WeTypeThemeBackup" code:1
                                       userInfo:@{NSLocalizedDescriptionKey:message}];
}

static NSArray<NSString *> *WTBackupCategoryKeys(BOOL sound) {
    return sound ? @[WTAudioAsset, WTAudioLibrary, WTAudioGroups] : @[WTFont, WTFontAsset, WTFontLibrary];
}

static NSURL *WTBackupScratchDirectory(NSError **error) {
    NSURL *directory = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString
                                                                                       isDirectory:YES];
    if (![NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:NO attributes:nil error:error])
        return nil;
    return directory;
}

static BOOL WTBackupCollect(NSMutableDictionary *assets, id asset, WTAssetKind kind) {
    if (![asset isKindOfClass:NSDictionary.class]) return NO;
    if (![asset count]) return kind != WTAssetIcon;
    if (kind == WTAssetIcon && [asset[@"hidden"] isEqual:@YES]) return YES;
    NSString *name = WTAssetFileName(asset);
    NSArray *extension = (kind == WTAssetIcon || kind == WTAssetKeycap || kind == WTAssetBackground) ? @[@"png"] :
                         kind == WTAssetFont ? @[@"ttf", @"otf"] : @[@"aif", @"wav", @"caf"];
    if (!name || ![extension containsObject:name.pathExtension]) return NO;
    if (assets[name] && [assets[name][0] integerValue] != kind) return NO;
    assets[name] = @[@(kind), asset];
    return YES;
}

NSDictionary *WTBackupAssets(NSDictionary *settings, BOOL fonts, BOOL sounds) {
    NSMutableDictionary *assets = [NSMutableDictionary new];
    for (NSString *slot in settings[WTSkinSurfaces]) {
        NSDictionary *surface = settings[WTSkinSurfaces][slot];
        WTAssetKind kind = [slot hasSuffix:@".background"] ? WTAssetBackground : WTAssetKeycap;
        if (surface[@"file"] && !WTBackupCollect(assets, surface, kind)) return nil;
    }
    for (NSString *name in WTLayerImageNames(settings))
        if (!WTBackupCollect(assets, @{@"file":name}, WTAssetKeycap)) return nil;
    for (id icon in [settings[WTIconAssets] allValues])
        if (!WTBackupCollect(assets, icon, WTAssetIcon)) return nil;
    for (NSNumber *category in @[@(WTAssetFont), @(WTAssetAudio)]) {
        BOOL audio = category.integerValue == WTAssetAudio;
        if (!(audio ? sounds : fonts)) continue;
        NSString *active = audio ? WTAudioAsset : WTFontAsset;
        NSString *library = audio ? WTAudioLibrary : WTFontLibrary;
        if (!WTBackupCollect(assets, settings[active], category.integerValue)) return nil;
        for (id entry in settings[library])
            if (![entry isKindOfClass:NSDictionary.class] || ![entry count] ||
                !WTBackupCollect(assets, entry, category.integerValue)) return nil;
    }
    if (sounds) {
        for (id asset in [settings[WTAudioGroups] allValues])
            if (!WTBackupCollect(assets, asset, WTAssetAudio)) return nil;
    }
    if (fonts) {
        for (NSString *styleKey in @[WTLogoKey, WTSpaceKey]) {
            NSString *fontFile = settings[styleKey][WTCaptionFontFile];
            if (fontFile && !assets[fontFile] &&
                !WTBackupCollect(assets, @{@"file":fontFile}, WTAssetFont)) return nil;
        }
    }
    return assets;
}

NSArray<NSString *> *WTBackupAssetNames(NSDictionary *settings) {
    return WTBackupAssets(settings, YES, YES).allKeys;
}

static NSData *WTReadBackupFile(NSURL *url, NSUInteger maximum, NSError **error) {
    if (!url) { WTBackupError(error, @"无法访问共享素材目录。"); return nil; }
    NSNumber *size = nil;
    if (![url getResourceValue:&size forKey:NSURLFileSizeKey error:error]) return nil;
    if (size.unsignedLongLongValue > maximum) {
        WTBackupError(error, @"备份超过 128 MB。可以关闭字体或音效后重试。");
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:error];
    if (data.length <= maximum) return data;
    WTBackupError(error, @"备份超过 128 MB。");
    return nil;
}

// A missing image removes just its own layers. Text and stacking order survive.
static void WTRewriteLayerImages(NSMutableDictionary *settings, NSSet *missing, NSDictionary *replacement) {
    NSMutableDictionary *groups = [NSMutableDictionary new];
    for (NSString *slot in settings[WTSkinLayers]) {
        NSMutableArray *items = [NSMutableArray new];
        for (NSDictionary *layer in settings[WTSkinLayers][slot]) {
            NSString *file = layer[@"file"];
            if (file && [missing containsObject:file]) continue;
            if (file && replacement) {
                NSMutableDictionary *remapped = [layer mutableCopy];
                remapped[@"file"] = replacement[file][@"file"];
                [items addObject:[remapped copy]];
            } else [items addObject:layer];
        }
        if (items.count) groups[slot] = [items copy];
    }
    settings[WTSkinLayers] = [groups copy];
}

void WTRemapSkinImages(NSMutableDictionary *settings, NSDictionary *replacement) {
    NSMutableDictionary *surfaces = [settings[WTSkinSurfaces] mutableCopy];
    for (NSString *slot in surfaces.allKeys) {
        NSMutableDictionary *surface = [surfaces[slot] mutableCopy];
        if (!surface[@"file"]) continue;
        surface[@"file"] = replacement[surface[@"file"]][@"file"];
        surfaces[slot] = [surface copy];
    }
    settings[WTSkinSurfaces] = [surfaces copy];
    WTRewriteLayerImages(settings, nil, replacement);
}

static void WTPruneMissingBackupAssets(NSMutableDictionary *settings, NSSet<NSString *> *missing) {
    if (!missing.count) return;
    WTRewriteLayerImages(settings, missing, nil);
    NSMutableDictionary *surfaces = [settings[WTSkinSurfaces] mutableCopy];
    for (NSString *slot in surfaces.allKeys) {
        NSString *file = surfaces[slot][@"file"];
        if (file && [missing containsObject:file]) [surfaces removeObjectForKey:slot];
    }
    settings[WTSkinSurfaces] = surfaces;
    NSMutableDictionary *icons = [settings[WTIconAssets] mutableCopy];
    for (NSString *slot in icons.allKeys) {
        NSString *name = icons[slot][@"file"];
        if (name && [missing containsObject:name]) [icons removeObjectForKey:slot];
    }
    settings[WTIconAssets] = icons;
    if (settings[WTAudioGroups]) {
        NSMutableDictionary *groups = [settings[WTAudioGroups] mutableCopy];
        for (NSString *group in groups.allKeys)
            if ([missing containsObject:groups[group][@"file"]]) [groups removeObjectForKey:group];
        settings[WTAudioGroups] = [groups copy];
    }
    for (NSArray<NSString *> *keys in @[@[WTFontAsset, WTFontLibrary], @[WTAudioAsset, WTAudioLibrary]]) {
        NSString *active = keys[0], *library = keys[1];
        NSString *name = settings[active][@"file"];
        if (name && [missing containsObject:name]) settings[active] = @{};
        if (!settings[library]) continue;
        NSMutableArray *available = [NSMutableArray new];
        for (NSDictionary *asset in settings[library])
            if (![missing containsObject:asset[@"file"]]) [available addObject:asset];
        settings[library] = available;
    }
    WTRewriteCaptionFontReferences(settings, ^NSString *(__unused NSString *styleKey, NSString *filename) {
        return filename && [missing containsObject:filename] ? nil : filename;
    });
}

NSURL *WTExportBackup(NSDictionary *source, BOOL fonts, BOOL sounds, NSUInteger *missingCount, NSError **error) {
    NSMutableDictionary *settings = [WTValidatedSettings(source) mutableCopy];
    [settings removeObjectsForKeys:@[WTRevision, WTLiveApply]];
    if (!fonts) {
        WTSetLogoSystemFont(settings, NO);
        [settings removeObjectsForKeys:WTBackupCategoryKeys(NO)];
        WTRewriteCaptionFontReferences(settings, ^NSString *(__unused NSString *styleKey, __unused NSString *filename) {
            return nil;
        });
    }
    if (!sounds) [settings removeObjectsForKeys:WTBackupCategoryKeys(YES)];

    NSDictionary *assets = WTBackupAssets(settings, fonts, sounds);
    if (!assets) {
        WTBackupError(error, @"有主题素材无法读取。");
        return nil;
    }
    NSUInteger remaining = WTBackupSizeLimit;
    NSMutableDictionary *files = [NSMutableDictionary new];
    NSMutableSet<NSString *> *missing = [NSMutableSet new];
    for (NSString *name in assets) {
        NSArray *entry = assets[name];
        NSError *readError = nil;
        NSData *data = WTReadBackupFile(WTAssetURL(entry[1]), remaining, &readError);
        if (!data) {
            if ([readError.domain isEqual:NSCocoaErrorDomain] &&
                (readError.code == NSFileNoSuchFileError || readError.code == NSFileReadNoSuchFileError)) {
                [missing addObject:name];
                continue;
            }
            if (error) *error = readError;
            return nil;
        }
        files[name] = data;
        remaining -= data.length;
    }
    BOOL hadFonts = [settings[WTFontAsset] count] || [settings[WTFontLibrary] count] ||
        settings[WTLogoKey][WTCaptionFontFile] || settings[WTSpaceKey][WTCaptionFontFile];
    BOOL hadSounds = [settings[WTAudioGroups] count] || [settings[WTAudioAsset] count] || [settings[WTAudioLibrary] count];
    WTPruneMissingBackupAssets(settings, missing);
    if (fonts && hadFonts && ![settings[WTFontAsset] count] && ![settings[WTFontLibrary] count] &&
        !settings[WTLogoKey][WTCaptionFontFile] && !settings[WTSpaceKey][WTCaptionFontFile] &&
        !WTLogoUsesSystemFont(settings[WTLogoKey])) {
        fonts = NO;
        WTSetLogoSystemFont(settings, NO);
        [settings removeObjectsForKeys:WTBackupCategoryKeys(NO)];
    }
    if (sounds && hadSounds && ![settings[WTAudioGroups] count] && ![settings[WTAudioAsset] count] && ![settings[WTAudioLibrary] count]) {
        sounds = NO;
        [settings removeObjectsForKeys:WTBackupCategoryKeys(YES)];
    }
    if (missingCount) *missingCount = missing.count;
    NSDictionary *backup = @{@"format":WTBackupFormat, @"schema":@1, @"appVersion":WTVersion,
        @"includesFonts":@(fonts), @"includesSounds":@(sounds), @"settings":settings, @"files":files};
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:backup format:NSPropertyListBinaryFormat_v1_0
                                                             options:0 error:error];
    if (!data) return nil;
    if (data.length > WTBackupSizeLimit) {
        WTBackupError(error, @"备份超过 128 MB。可以关闭字体或音效后重试。");
        return nil;
    }

    NSURL *directory = WTBackupScratchDirectory(error);
    if (!directory) return nil;
    NSDateFormatter *date = [NSDateFormatter new];
    date.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    date.dateFormat = @"yyyyMMdd-HHmmss";
    NSString *name = [NSString stringWithFormat:@"微信键盘主题-%@.wetypebackup", [date stringFromDate:NSDate.date]];
    NSURL *url = [directory URLByAppendingPathComponent:name];
    if ([data writeToURL:url options:NSDataWritingAtomic error:error]) return url;
    [NSFileManager.defaultManager removeItemAtURL:directory error:NULL];
    return nil;
}

BOOL WTBackupCaptionIsValid(id style, NSInteger maxMode) {
    if (![style isKindOfClass:NSDictionary.class]) return NO;
    id mode = style[@"mode"], text = style[@"text"], font = style[@"font"], background = style[@"background"];
    return (!mode || ([mode isKindOfClass:NSNumber.class] && [mode integerValue] >= 0 && [mode integerValue] <= maxMode)) &&
           (!text || WTValidCaption(text) || [text isEqual:@""]) &&
           (!font || ([font isKindOfClass:NSNumber.class] && [font integerValue] >= 0 && [font integerValue] <= 3)) &&
           (!background || [background isEqual:@YES] || [background isEqual:@NO]);
}

static BOOL WTBackupColorListIsValid(id list) {
    if (![list isKindOfClass:NSArray.class]) return NO;
    for (id color in list) if (!WTValidColorComponents(color)) return NO;
    return YES;
}

static BOOL WTBackupSettingsAreValid(NSDictionary *settings) {
    if (!WTBackupCaptionIsValid(settings[WTLogoKey], 3) || !WTBackupCaptionIsValid(settings[WTSpaceKey], 3)) return NO;
    for (id entry in [settings[WTReturnStatesKey] allValues])
        if (!WTBackupCaptionIsValid(entry, 2)) return NO;
    for (id color in [settings[WTCustomColors] allValues])
        if (!WTValidColorComponents(color)) return NO;
    for (id list in [settings[@"colorHistory"] allValues])
        if (!WTBackupColorListIsValid(list) || [list count] > 3) return NO;
    return WTBackupColorListIsValid(settings[@"favoriteColors"]);
}

static void WTRemoveBackupAssets(NSArray<NSURL *> *assets) {
    for (NSURL *url in assets) [NSFileManager.defaultManager removeItemAtURL:url error:NULL];
}

NSDictionary *WTStageBackup(NSURL *url, NSDictionary *current, NSMutableArray<NSURL *> *created, WTBackupKinds *includedKinds, NSError **error) {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSData *data = WTReadBackupFile(url, WTBackupSizeLimit, error);
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!data) return nil;
    id archive = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:error];
    if (![archive isKindOfClass:NSDictionary.class] || ![archive[@"format"] isEqual:WTBackupFormat] ||
        ![archive[@"schema"] isEqual:@1] || ![archive[@"settings"] isKindOfClass:NSDictionary.class] ||
        ![archive[@"files"] isKindOfClass:NSDictionary.class]) {
        WTBackupError(error, @"无法读取这个主题备份，或备份格式版本较新。");
        return nil;
    }
    BOOL fonts = [archive[@"includesFonts"] isEqual:@YES];
    BOOL sounds = [archive[@"includesSounds"] isEqual:@YES];
    for (NSString *key in @[@"includesFonts", @"includesSounds"]) {
        id flag = archive[key];
        if (flag && ![flag isEqual:@YES] && ![flag isEqual:@NO]) {
            WTBackupError(error, @"备份中的素材选项无效。");
            return nil;
        }
    }
    NSDictionary *stored = archive[@"settings"];
    for (NSString *key in @[WTFontAsset, WTAudioAsset, WTIconAssets, WTLogoKey, WTSpaceKey, WTReturnStatesKey,
                            WTCustomColors, @"colorHistory", @"elementMetrics", WTKeyLayouts, WTLinkedKeyLayouts, WTKeyReplacementText, WTKeyAppearance]) {
        if (stored[key] && ![stored[key] isKindOfClass:NSDictionary.class]) {
            WTBackupError(error, @"备份中的设置格式无效。");
            return nil;
        }
    }
    for (NSString *key in @[WTFontLibrary, WTAudioLibrary, @"favoriteColors"]) {
        if (stored[key] && ![stored[key] isKindOfClass:NSArray.class]) {
            WTBackupError(error, @"备份中的素材库或收藏格式无效。");
            return nil;
        }
    }
    if (stored[WTKeyCapScale] && !WTValidKeyCapScale(stored[WTKeyCapScale])) {
        WTBackupError(error, @"备份中的旧版键帽尺寸无效。");
        return nil;
    }
    if (!WTValidIdleToolsMetrics(stored[@"elementMetrics"])) {
        WTBackupError(error, @"备份中的四格键图标大小或位置无效。");
        return nil;
    }
    NSMutableDictionary *settings = [WTValidatedSettings(stored) mutableCopy];
    for (NSString *styleKey in @[WTLogoKey, WTSpaceKey]) {
        id style = stored[styleKey];
        id reference = [style isKindOfClass:NSDictionary.class] ? style[WTCaptionFontFile] : nil;
        id systemFont = [style isKindOfClass:NSDictionary.class] ? style[WTLogoSystemFont] : nil;
        if ((reference && (!fonts || !WTValidatedCaptionFontFile(reference))) ||
            (systemFont && (![styleKey isEqual:WTLogoKey] || !fonts || ![systemFont isEqual:@YES] || reference))) {
            WTBackupError(error, @"备份中的文字字体引用无效。");
            return nil;
        }
    }
    for (NSString *key in @[WTKeyRemovals, WTKeyHitAreas, WTKeySwaps, WTLetterKeyCapScale, WTFunctionKeyCapScale, WTSpaceKeyCapScale, WTKeyCapOverrides, WTGlobalKeyShadow, WTKeyColorMode, WTKeyShadowMode, WTExpandClipboard, WTIdleToolsVisible, WTIdleToolsTapAction, WTIdleToolsSwipeAction, WTIdleToolsFollowIcon, WTSkinSurfaces, WTSkinLayers, WTSkinMotion, WTSkinGlass, WTSkinMaterials, WTSkinLegends, WTSkinRegions, WTSkinAmbient, WTAudioGroups]) {
        if (stored[key] && ![stored[key] isEqual:settings[key]]) {
            WTBackupError(error, @"备份中的换位、配色、贴图、材质、字符、图层、动效、分类音效、阴影、候选栏或剪贴板设置无效。");
            return nil;
        }
    }
    // Older archives lack per-key radii and continue to use the global value.
    for (id panel in stored[WTKeyAppearance]) {
        id keys = stored[WTKeyAppearance][panel];
        if (![keys isKindOfClass:NSDictionary.class]) continue;
        for (id key in keys) {
            id entry = keys[key];
            if ([entry isKindOfClass:NSDictionary.class] && entry[@"radius"] &&
                ![entry[@"radius"] isEqual:settings[WTKeyAppearance][panel][key][@"radius"]]) {
                WTBackupError(error, @"备份中的键帽圆角无效。");
                return nil;
            }
        }
    }
    if (!WTBackupSettingsAreValid(settings)) {
        WTBackupError(error, @"备份中的外观设置无法读取。");
        return nil;
    }
    NSDictionary *references = WTBackupAssets(settings, fonts, sounds);
    NSDictionary *files = archive[@"files"];
    if (!references || references.count != files.count) {
        WTBackupError(error, @"备份中的素材清单不完整。");
        return nil;
    }
    NSURL *staging = WTBackupScratchDirectory(error);
    if (!staging) return nil;
    BOOL valid = YES;
    NSMutableDictionary *replacement = [NSMutableDictionary new];
    for (NSString *name in references) {
        id file = files[name];
        if (![file isKindOfClass:NSData.class]) {
            WTBackupError(error, @"备份缺少需要的素材。");
            valid = NO;
            break;
        }
        NSArray *entry = references[name];
        NSURL *download = [staging URLByAppendingPathComponent:name];
        if (![(NSData *)file writeToURL:download options:NSDataWritingAtomic error:error]) {
            valid = NO;
            break;
        }
        NSDictionary *asset = WTImportThemeAsset(download, [entry[0] integerValue], error);
        if (!asset) {
            valid = NO;
            break;
        }
        [created addObject:WTAssetURL(asset)];
        NSMutableDictionary *item = [asset mutableCopy];
        id oldName = entry[1][@"name"];
        if ([oldName isKindOfClass:NSString.class] && [oldName length] <= 255) item[@"name"] = oldName;
        replacement[name] = item;
    }
    [NSFileManager.defaultManager removeItemAtURL:staging error:NULL];
    if (!valid) return nil;

    WTRemapSkinImages(settings, replacement);
    NSMutableDictionary *icons = [settings[WTIconAssets] mutableCopy];
    for (NSString *slot in icons.allKeys) {
        id asset = icons[slot];
        icons[slot] = [asset[@"hidden"] isEqual:@YES] ? @{@"hidden":@YES} : replacement[asset[@"file"]];
    }
    settings[WTIconAssets] = icons;
    for (NSNumber *option in @[@NO, @YES]) {
        BOOL audio = option.boolValue;
        if (!(audio ? sounds : fonts)) continue;
        NSString *active = audio ? WTAudioAsset : WTFontAsset;
        NSString *library = audio ? WTAudioLibrary : WTFontLibrary;
        NSString *activeFile = settings[active][@"file"];
        settings[active] = activeFile ? replacement[activeFile] : @{};
        NSMutableArray *entries = [NSMutableArray new];
        for (NSDictionary *asset in settings[library]) [entries addObject:replacement[asset[@"file"]]];
        settings[library] = entries;
    }
    WTRewriteCaptionFontReferences(settings, ^NSString *(__unused NSString *styleKey, NSString *filename) {
        if (!fonts || !filename) return nil;
        return replacement[filename][@"file"];
    });
    if (fonts) {
        NSMutableArray *library = [settings[WTFontLibrary] mutableCopy];
        for (NSString *key in @[WTLogoKey, WTSpaceKey]) {
            NSString *filename = stored[key][WTCaptionFontFile];
            if (!filename) continue;
            NSDictionary *asset = replacement[filename];
            if (asset && ![library containsObject:asset]) [library addObject:asset];
        }
        settings[WTFontLibrary] = library;
    }
    if (sounds) {
        NSMutableDictionary *groups = [NSMutableDictionary new];
        for (NSString *group in settings[WTAudioGroups])
            groups[group] = replacement[settings[WTAudioGroups][group][@"file"]];
        settings[WTAudioGroups] = [groups copy];
    }
    WTBackupKinds kinds = (fonts ? WTBackupFonts : 0) | (sounds ? WTBackupSounds : 0);
    if (includedKinds) *includedKinds = kinds;
    WTPreserveOmittedBackupAssets(settings, current, kinds);
    [settings removeObjectsForKeys:@[WTRevision, WTLiveApply]];
    return settings;
}


void WTPreserveOmittedBackupAssets(NSMutableDictionary *settings, NSDictionary *local, WTBackupKinds kinds) {
    if (!(kinds & WTBackupFonts)) {
        for (NSString *key in WTBackupCategoryKeys(NO)) settings[key] = local[key];
        WTRewriteCaptionFontReferences(settings, ^NSString *(NSString *styleKey, __unused NSString *file) {
            return local[styleKey][WTCaptionFontFile];
        });
        WTSetLogoSystemFont(settings, WTLogoUsesSystemFont(local[WTLogoKey]));
    }
    if (!(kinds & WTBackupSounds))
        for (NSString *key in WTBackupCategoryKeys(YES)) settings[key] = local[key];
}

BOOL WTCommitBackupRestore(NSDictionary *settings, NSArray<NSURL *> *created, BOOL (^save)(NSDictionary *)) {
    if (settings && save && save(settings)) return YES;
    WTRemoveBackupAssets(created);
    return NO;
}
