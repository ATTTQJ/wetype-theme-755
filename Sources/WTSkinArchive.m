#import "WTSkinArchive.h"
#import "WTKeyLayout.h"
#import "WTAssetStore.h"
#import "WTBackupArchive.h"
#import "WTThemeModel.h"
#import <ImageIO/ImageIO.h>
#import <string.h>

static const NSUInteger WTMaxPackageBytes = 64 * 1024 * 1024;
static const NSUInteger WTMaxImageBytes = 12 * 1024 * 1024;

static id WTSkinError(NSError **error, NSString *message) {
    if (error) *error = [NSError errorWithDomain:@"WeTypeTheme.SkinArchive" code:1
                                       userInfo:@{NSLocalizedDescriptionKey:message}];
    return nil;
}

// The same physical key can have a different numeric tag on another device.
// Translate only unique matches. Preserve explicit ini overrides and ambiguous siblings.
static NSString *WTPortableKey(NSString *identifier) {
    NSRange colon = [identifier rangeOfString:@":"];
    if (colon.location == NSNotFound || !colon.location) return identifier;
    NSString *tag = [identifier substringToIndex:colon.location];
    if ([tag rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound)
        return identifier;
    NSString *key = WTResourceKeyID(identifier);
    return key.length && key.length <= 96 ? key : identifier;
}

static NSString *WTPortableSlot(NSString *code) {
    if (![code hasPrefix:@"key."]) return code;
    NSArray<NSString *> *parts = [code componentsSeparatedByString:@"."];
    if (parts.count < 5) return code;
    NSString *key = [[parts subarrayWithRange:NSMakeRange(2, parts.count-4)] componentsJoinedByString:@"."];
    NSString *resource = WTPortableKey(key);
    if ([resource isEqual:key]) return code;
    return [NSString stringWithFormat:@"key.%@.%@.%@.%@", parts[1], resource, parts[parts.count-2], parts.lastObject];
}

static NSDictionary *WTPortableMap(NSDictionary *entries, BOOL slots) {
    NSMutableDictionary *names = [NSMutableDictionary new];
    NSCountedSet *counts = [NSCountedSet new];
    for (NSString *name in entries) {
        NSString *canonical = slots ? WTPortableSlot(name) : WTPortableKey(name);
        names[name] = canonical;
        [counts addObject:canonical];
    }
    NSMutableDictionary *result = [NSMutableDictionary new];
    for (NSString *name in entries) {
        NSString *target = [counts countForObject:names[name]] == 1 ? names[name] : name;
        result[target] = entries[name];
    }
    return [result copy];
}

static NSDictionary *WTPortableStyle(NSDictionary *style) {
    NSMutableDictionary *result = [style mutableCopy];
    result[WTCustomColors] = WTPortableMap(style[WTCustomColors], YES);
    result[WTSkinMaterials] = WTPortableMap(style[WTSkinMaterials], YES);
    result[WTSkinSurfaces] = WTPortableMap(style[WTSkinSurfaces], YES);
    for (NSString *field in @[WTKeyAppearance, WTSkinLegends, WTKeyCapOverrides]) {
        NSMutableDictionary *panels = [NSMutableDictionary new];
        for (NSString *panel in style[field])
            panels[panel] = WTPortableMap(style[field][panel], NO);
        result[field] = [panels copy];
    }
    return [result copy];
}

// Collect only referenced skin art. Never enumerate the shared assets or the user's library.
static NSDictionary *WTSkinFileLimits(NSDictionary *style) {
    NSMutableDictionary *limits = [NSMutableDictionary new];
    NSDictionary *surfaces = style[WTSkinSurfaces];
    for (NSString *slot in surfaces) {
        NSString *file = surfaces[slot][@"file"];
        if (!file) continue;
        NSNumber *limit = [slot hasSuffix:@".background"] ? @1440 : @384;
        if (limits[file] && ![limits[file] isEqual:limit]) return nil;
        limits[file] = limit;
    }
    for (NSString *file in WTLayerImageNames(style)) {
        if ([limits[file] isEqual:@1440]) return nil;
        limits[file] = @384;
    }
    NSDictionary *assets = WTSkinPartAssets(style[WTSkinParts]);
    if (!assets) return nil;
    for (NSString *file in assets) {
        if (limits[file]) return nil;
        NSInteger kind = [assets[file][0] integerValue];
        limits[file] = kind == WTAssetFont ? @(-WTAssetFont) : kind == WTAssetAudio ? @(-WTAssetAudio) : @256;
    }
    return [limits copy];
}

static BOOL WTValidSkinImage(NSData *data, NSUInteger maxDimension) {
    if (![data isKindOfClass:NSData.class] || data.length < 33 || data.length > WTMaxImageBytes) return NO;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return NO;
    BOOL valid = NO;
    if ([(__bridge NSString *)CGImageSourceGetType(source) isEqual:@"public.png"] &&
        CGImageSourceGetCount(source) == 1 && CGImageSourceGetStatus(source) == kCGImageStatusComplete) {
        NSDictionary *info = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
        NSUInteger w = [info[(__bridge NSString *)kCGImagePropertyPixelWidth] unsignedIntegerValue];
        NSUInteger h = [info[(__bridge NSString *)kCGImagePropertyPixelHeight] unsignedIntegerValue];
        if (w && h && w <= maxDimension && h <= maxDimension) {
            NSDictionary *options = @{(__bridge NSString *)kCGImageSourceShouldCacheImmediately:@YES};
            CGImageRef decoded = CGImageSourceCreateImageAtIndex(source, 0, (__bridge CFDictionaryRef)options);
            valid = decoded && CGImageSourceGetStatusAtIndex(source, 0) == kCGImageStatusComplete;
            if (decoded) CGImageRelease(decoded);
        }
    }
    CFRelease(source);
    return valid;
}

// Positive values are PNG pixel limits. Media is decoded by the regular importer
// in the private draft directory, before any filename can enter a live theme.
static NSUInteger WTSkinSizeLimit(NSInteger limit) {
    if (limit == -WTAssetFont) return 32 * 1024 * 1024;
    if (limit == -WTAssetAudio) return 1024 * 1024;
    return WTMaxImageBytes;
}

static BOOL WTValidSkinFile(NSData *data, NSInteger limit) {
    return data.length && data.length <= WTSkinSizeLimit(limit) &&
        (limit < 0 || WTValidSkinImage(data, (NSUInteger)limit));
}

static NSData *WTReadSkinData(NSURL *url, NSUInteger maximum, NSError **error) {
    NSNumber *size = nil, *regular = nil;
    if (![url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:error] ||
        ![url getResourceValue:&size forKey:NSURLFileSizeKey error:error]) return nil;
    if (!regular.boolValue || !size.unsignedLongLongValue || size.unsignedLongLongValue > maximum)
        return WTSkinError(error, @"文件无效或超过大小限制。皮肤包最大 64 MB，单张图片最大 12 MB。");
    NSData *data = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:error];
    return data.length <= maximum ? data : WTSkinError(error, @"文件超过大小限制。");
}

static NSString *WTSkinFilename(NSString *name) {
    NSMutableCharacterSet *unsafe = [NSCharacterSet.controlCharacterSet mutableCopy];
    [unsafe addCharactersInString:@"/\\:*?\"<>|"];
    NSString *stem = [[name componentsSeparatedByCharactersInSet:unsafe] componentsJoinedByString:@"_"];
    stem = [stem stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ."]];
    return [(stem.length ? stem : @"WeTypeTheme") stringByAppendingPathExtension:@"wttskin"];
}

NSURL *WTExportSkin(WTSkinDocument *document, NSError **error) {
    NSDictionary *style = document.style;
    if (!WTValidCaption(document.name) || !WTSkinStyleIsValid(style) || [style[WTCustomColors] count] > 16384)
        return WTSkinError(error, @"草稿外观无效，未导出。");
    NSDictionary *limits = WTSkinFileLimits(style);
    if (!limits || limits.count > 256) return WTSkinError(error, @"皮肤素材引用冲突或超过 256 个。");
    NSMutableDictionary *files = [NSMutableDictionary new];
    NSUInteger remaining = WTMaxPackageBytes;
    for (NSString *file in limits) {
        // Never write an autoreleasing caller-owned NSError ** inside this pool.
        // The call-site ARC writeback occurs after the pool has been drained.
        NSError *__strong readError = nil;
        BOOL didRead = NO, acceptable = NO;
        @autoreleasepool {
            NSURL *url = [document.imageDirectory URLByAppendingPathComponent:file];
            NSData *data = WTReadSkinData(url, MIN(remaining, WTSkinSizeLimit([limits[file] integerValue])), &readError);
            didRead = data != nil;
            acceptable = didRead && WTValidSkinFile(data, [limits[file] integerValue]);
            if (acceptable) {
                files[file] = data;
                remaining -= data.length;
            }
        }
        if (!didRead) {
            if (!readError) return WTSkinError(error, @"皮肤素材无法读取。");
            if (error) *error = readError;
            return nil;
        }
        if (!acceptable) return WTSkinError(error, @"素材损坏或尺寸过大，请替换后再导出。");
    }
    // Keep a plain skin readable by the original, strict schema-1 importer.
    NSMutableDictionary *portable = [style mutableCopy];
    for (NSString *key in @[WTSkinMotion, WTSkinGlass, WTSkinMaterials, WTSkinLegends, WTSkinRegions, WTSkinAmbient, WTSkinParts]) if (![portable[key] count]) [portable removeObjectForKey:key];
    for (NSString *field in @[WTLetterKeyCapScale, WTFunctionKeyCapScale, WTSpaceKeyCapScale])
        if ([portable[field] isEqual:@100]) [portable removeObjectForKey:field];
    if (![portable[WTKeyCapOverrides] count]) [portable removeObjectForKey:WTKeyCapOverrides];
    NSDictionary *archive = @{@"format":@"WeTypeThemeSkin", @"schema":@1, @"name":document.name,
                              @"style":portable, @"files":files};
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:archive format:NSPropertyListBinaryFormat_v1_0
                                                            options:0 error:error];
    if (!data) return nil;
    if (data.length > WTMaxPackageBytes) return WTSkinError(error, @"皮肤包超过 64 MB，请减少素材。");
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *folder = [fm.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    if (![fm createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:error]) return nil;
    NSURL *url = [folder URLByAppendingPathComponent:WTSkinFilename(document.name)];
    if ([data writeToURL:url options:NSDataWritingAtomic error:error]) return url;
    [fm removeItemAtURL:folder error:NULL];
    return nil;
}

static NSString *WTUniqueDraftName(NSString *name, NSURL *library, NSError **error) {
    NSArray *existing = [WTSkinDocument documentsAt:library error:error];
    if (!existing) return nil;
    NSMutableSet *used = [NSMutableSet new];
    for (WTSkinDocument *doc in existing) [used addObject:doc.name];
    if (![used containsObject:name]) return name;
    for (NSUInteger number = 2; ; number++) {
        NSString *suffix = [NSString stringWithFormat:@" (%lu)", (unsigned long)number];
        NSString *base = name;
        if (base.length + suffix.length > 64) {
            NSRange cut = [base rangeOfComposedCharacterSequenceAtIndex:64-suffix.length];
            base = [base substringToIndex:cut.location];
        }
        NSString *candidate = [base stringByAppendingString:suffix];
        if (![used containsObject:candidate]) return candidate;
    }
}

WTSkinDocument *WTImportSkin(NSURL *source, NSURL *library, NSError **error) {
    if (!source.isFileURL || !library.isFileURL || ![source.pathExtension.lowercaseString isEqual:@"wttskin"])
        return WTSkinError(error, @"请选择 .wttskin 皮肤文件。");
    BOOL scoped = [source startAccessingSecurityScopedResource];
    NSData *data = WTReadSkinData(source, WTMaxPackageBytes, error);
    if (scoped) [source stopAccessingSecurityScopedResource];
    if (!data) return nil;
    if (data.length < 8 || memcmp(data.bytes, "bplist00", 8))
        return WTSkinError(error, @"这不是可用的 .wttskin 皮肤文件。");
    NSPropertyListFormat format = 0;
    NSDictionary *archive = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable
                                                                       format:&format error:NULL];
    if (format != NSPropertyListBinaryFormat_v1_0 || ![archive isKindOfClass:NSDictionary.class] ||
        archive.count != 5 || ![archive[@"format"] isEqual:@"WeTypeThemeSkin"] || ![archive[@"schema"] isEqual:@1] ||
        !WTValidCaption(archive[@"name"]) || ![archive[@"files"] isKindOfClass:NSDictionary.class])
        return WTSkinError(error, @"文件损坏或皮肤格式版本不受支持。");
    NSString *name = [archive[@"name"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (![archive[@"style"] isKindOfClass:NSDictionary.class]) return WTSkinError(error, @"皮肤外观无效。");
    NSMutableDictionary *style = [archive[@"style"] mutableCopy];
    for (NSString *key in @[WTSkinMotion, WTSkinGlass, WTSkinMaterials, WTSkinLegends, WTSkinRegions, WTSkinAmbient, WTSkinParts]) if (!style[key]) style[key] = @{};
    if (!WTMigrateKeyCapStyle(style)) return WTSkinError(error, @"键帽尺寸设置无效。");
    if (!WTMigrateSkinRegionStyle(style)) return WTSkinError(error, @"区域样式数据无效。");
    if (!name.length ||
        ![[NSSet setWithArray:style.allKeys] isEqualToSet:[NSSet setWithArray:WTSkinStyle(WTDefaults()).allKeys]] ||
        ![style[WTCustomColors] isKindOfClass:NSDictionary.class] || [style[WTCustomColors] count] > 16384 ||
        !WTSkinStyleIsValid(style))
        return WTSkinError(error, @"皮肤名称、外观或图层数据无效。");

    NSDictionary *files = archive[@"files"];
    NSDictionary *limits = WTSkinFileLimits(style);
    if (!limits || limits.count > 256 || limits.count != files.count)
        return WTSkinError(error, @"素材清单与皮肤引用不一致。");
    NSUInteger remaining = WTMaxPackageBytes;
    for (NSString *file in limits) {
        BOOL acceptable = NO;
        @autoreleasepool {
            NSData *image = files[file];
            acceptable = [image isKindOfClass:NSData.class] && image.length <= remaining &&
                         WTValidSkinFile(image, [limits[file] integerValue]);
            if (acceptable) remaining -= image.length;
        }
        // Construct the caller's error only after the temporary pool is gone.
        if (!acceptable) return WTSkinError(error, @"皮肤素材缺失、损坏或尺寸不受支持。");
    }

    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *directory = WTSkinImageDirectory(library);
    if (![fm createDirectoryAtURL:library withIntermediateDirectories:YES attributes:nil error:error]) return nil;
    name = WTUniqueDraftName(name, library, error);
    if (!name) return nil;
    NSMutableDictionary *next = [WTPortableStyle(style) mutableCopy];
    if (!WTSkinStyleIsValid(next)) return WTSkinError(error, @"无法匹配皮肤按键。");
    if (files.count && ![fm createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:error])
        return nil;

    // Never use an archive entry as a destination path. Only create private draft images.
    NSMutableArray *created = [NSMutableArray new];
    NSMutableDictionary *mapping = [NSMutableDictionary new];
    for (NSString *file in files) {
        NSInteger limit = [limits[file] integerValue];
        if (limit < 0) {
            NSString *tmp = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:file.pathExtension];
            NSURL *sourceURL = [fm.temporaryDirectory URLByAppendingPathComponent:tmp];
            if (![files[file] writeToURL:sourceURL options:NSDataWritingWithoutOverwriting error:error]) break;
            NSDictionary *asset = WTImportAssetAt(sourceURL, (WTAssetKind)-limit, directory, error);
            [fm removeItemAtURL:sourceURL error:NULL];
            if (!asset) break;
            mapping[file] = asset;
            [created addObject:[directory URLByAppendingPathComponent:asset[@"file"]]];
            continue;
        }
        NSString *identifier = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"png"];
        NSURL *url = [directory URLByAppendingPathComponent:identifier];
        if (![(NSData *)files[file] writeToURL:url options:NSDataWritingWithoutOverwriting error:error]) break;
        mapping[file] = @{@"file":identifier};
        [created addObject:url];
    }
    WTSkinDocument *doc = nil;
    if (mapping.count == files.count) {
        WTRemapSkinImages(next, mapping);
        WTRemapSkinParts(next, mapping);
        doc = [WTSkinDocument createAt:library name:name settings:next error:error];
    }
    if (!doc) for (NSURL *url in created) [fm removeItemAtURL:url error:NULL];
    return doc;
}
