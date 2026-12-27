#import "WTTheme.h"
#import <AudioToolbox/AudioToolbox.h>
#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>
#import <errno.h>
#import <math.h>
#import <stdatomic.h>
#import <sys/mman.h>

static NSCache<NSString *, UIImage *> *WTAssetImageCache;
static NSCache<NSString *, NSNumber *> *WTMissingThemeImages;

@interface WTLoadedThemeFont : NSObject
@property(nonatomic, strong) UIFont *face;
@property(nonatomic, strong) NSCache<NSNumber *, UIFont *> *sizes;
@property(nonatomic, copy) NSString *revision;
@property(nonatomic) NSTimeInterval retryAfter;
@end

@implementation WTLoadedThemeFont
@end

static NSCache<NSString *, WTLoadedThemeFont *> *WTLoadedThemeFonts;
static atomic_ulong WTFontGeneration;

NSArray<NSArray<NSString *> *> *WTIconSlots(void) {
    return @[
        @[@"brand", @"品牌图标", @"sparkle"],
        @[@"voice", @"工具栏语音", @"mic"],
        @[@"clipboard", @"工具栏剪贴板", @"list.clipboard"],
        @[@"emoji", @"表情键", @"face.smiling"],
        @[@"delete", @"删除键", @"delete.left"],
        @[@"deletePressed", @"删除键 · 按下", @"delete.left.fill"],
        @[@"shiftOff", @"大小写 · 小写", @"shift"],
        @[@"shiftOn", @"大小写 · 单次大写", @"shift.fill"],
        @[@"capsLock", @"大小写 · 大写锁定", @"capslock.fill"],
        @[@"language", @"中英切换键", @"character.bubble"],
        @[@"globe", @"键盘内切换键", @"globe"],
        @[@"candidateExpand", @"候选栏展开键", @"chevron.down"],
        @[@"idleTools", @"空闲候选栏快捷键", @"square.grid.2x2"],
    ];
}

NSArray<NSDictionary *> *WTAssetLibrary(NSDictionary *settings, WTAssetKind kind) {
    BOOL sound = kind == WTAssetAudio;
    id saved = settings[sound ? WTAudioLibrary : WTFontLibrary];
    id active = settings[sound ? WTAudioAsset : WTFontAsset];
    NSMutableArray<NSDictionary *> *assets = [NSMutableArray new];
    NSMutableSet<NSString *> *files = [NSMutableSet new];
    NSArray *entries = [saved isKindOfClass:NSArray.class] ? saved : @[];
    if (active && WTAssetURL(active)) entries = [entries arrayByAddingObject:active];
    if (sound && [settings[WTAudioGroups] count])
        entries = [entries arrayByAddingObjectsFromArray:[settings[WTAudioGroups] allValues]];
    for (id asset in entries) {
        NSURL *url = WTAssetURL(asset);
        if (url && ![files containsObject:url.lastPathComponent]) {
            [files addObject:url.lastPathComponent];
            [assets addObject:asset];
        }
    }
    return assets;
}

static CGFontRef WTCreateGraphicsFont(NSData *data) {
    if (!data.length) return NULL;
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    if (!provider) return NULL;
    CGFontRef font = CGFontCreateWithDataProvider(provider);
    CGDataProviderRelease(provider);
    return font;
}

static NSString *WTPostScriptName(NSData *data) {
    CGFontRef font = WTCreateGraphicsFont(data);
    if (!font) return nil;
    NSString *name = CFBridgingRelease(CGFontCopyPostScriptName(font));
    CGFontRelease(font);
    return name;
}

static NSData *WTNormalizeImage(NSData *data, NSUInteger maximum) {
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return nil;
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@(maximum),
    };
    CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!thumbnail) return nil;
    NSData *png = UIImagePNGRepresentation([UIImage imageWithCGImage:thumbnail]);
    CGImageRelease(thumbnail);
    return png;
}

static void WTAssetError(NSError **error, NSString *message) {
    if (error) *error = [NSError errorWithDomain:@"WeTypeTheme" code:2
                                        userInfo:@{NSLocalizedDescriptionKey:message}];
}

static BOOL WTValidateClickFile(NSURL *url) {
    AudioFileID audio = NULL;
    if (AudioFileOpenURL((__bridge CFURLRef)url, kAudioFileReadPermission, 0, &audio) != noErr) return NO;
    AudioStreamBasicDescription format = {0};
    Float64 duration = 0;
    UInt32 formatSize = sizeof(format);
    UInt32 durationSize = sizeof(duration);
    BOOL valid = AudioFileGetProperty(audio, kAudioFilePropertyDataFormat, &formatSize, &format) == noErr &&
                 AudioFileGetProperty(audio, kAudioFilePropertyEstimatedDuration, &durationSize, &duration) == noErr &&
                 (format.mFormatID == kAudioFormatLinearPCM || format.mFormatID == kAudioFormatAppleIMA4) &&
                 format.mChannelsPerFrame >= 1 && format.mChannelsPerFrame <= 2 &&
                 duration > 0 && duration <= 1.0;
    AudioFileClose(audio);
    return valid;
}

NSDictionary *WTImportAssetAt(NSURL *source, WTAssetKind kind, NSURL *directory, NSError **error) {
    BOOL font = kind == WTAssetFont;
    BOOL sound = kind == WTAssetAudio;
    if (!directory) {
        WTAssetError(error, @"当前签名未提供主题共享容器。");
        return nil;
    }
    NSString *extension = source.pathExtension.lowercaseString;
    if (font && ![@[@"ttf", @"otf"] containsObject:extension]) {
        WTAssetError(error, @"请选用 TTF 或 OTF 字体。");
        return nil;
    }
    if (sound && ![@[@"aiff", @"aif", @"wav", @"caf"] containsObject:extension]) {
        WTAssetError(error, @"请选用 AIFF、WAV 或 CAF 文件。");
        return nil;
    }
    BOOL scoped = [source startAccessingSecurityScopedResource];
    NSNumber *fileSize = nil;
    BOOL hasSize = [source getResourceValue:&fileSize forKey:NSURLFileSizeKey error:error];
    NSUInteger limit = sound ? 1024 * 1024 : font ? 32 * 1024 * 1024 : 12 * 1024 * 1024;
    NSData *data = nil;
    if (hasSize && fileSize.unsignedLongLongValue > limit) {
        WTAssetError(error, sound ? @"音效文件超过 1 MB。" : font ? @"字体文件超过 32 MB。" : @"图片文件超过 12 MB。");
    } else if (hasSize) {
        if (sound && !WTValidateClickFile(source)) {
            WTAssetError(error, @"请使用 1 秒以内的 PCM 或 IMA4 短音效。");
        } else {
            data = [NSData dataWithContentsOfURL:source options:sound ? 0 : NSDataReadingMappedIfSafe error:error];
        }
    }
    if (scoped) [source stopAccessingSecurityScopedResource];
    if (!data) return nil;
    if (data.length > limit) {
        WTAssetError(error, @"文件大小超出限制。");
        return nil;
    }
    NSString *postScript = font ? WTPostScriptName(data) : nil;
    if (!font && !sound) data = WTNormalizeImage(data, kind == WTAssetBackground ? 1440 : kind == WTAssetKeycap ? 384 : 256);
    if ((font && !postScript.length) || !data.length) {
        WTAssetError(error, font ? @"无法读取这个字体。" : @"无法读取这个图片。");
        return nil;
    }
    if (![NSFileManager.defaultManager createDirectoryAtURL:directory
                                 withIntermediateDirectories:YES attributes:nil error:error]) return nil;
    if (sound && [extension isEqual:@"aiff"]) extension = @"aif";
    NSString *filename = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:
                          !font && !sound ? @"png" : extension];
    NSURL *destination = [directory URLByAppendingPathComponent:filename];
    NSDataWritingOptions options = NSDataWritingAtomic;
    if (font || sound) options |= NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication;
    if (![data writeToURL:destination options:options error:error]) return nil;
    return @{@"file":filename, @"name":source.lastPathComponent ?: filename,
             @"postScript":postScript ?: @""};
}

NSDictionary *WTImportThemeAsset(NSURL *source, WTAssetKind kind, NSError **error) {
    return WTImportAssetAt(source, kind, WTAssetDirectory(), error);
}

NSDictionary *WTImportSkinImage(NSURL *source, BOOL background, NSURL *directory, NSError **error) {
    return WTImportAssetAt(source, background ? WTAssetBackground : WTAssetKeycap, directory, error);
}

static NSData *WTMapThemeFont(NSURL *url, NSError **error) {
    NSFileHandle *file = [NSFileHandle fileHandleForReadingFromURL:url error:error];
    unsigned long long length = 0;
    const NSUInteger maximum = 32 * 1024 * 1024;
    if (!file) return nil;
    if (![file seekToEndReturningOffset:&length error:error]) {
        [file closeAndReturnError:NULL];
        return nil;
    }
    if (!length || length > maximum) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:length ? EFBIG : EAGAIN userInfo:nil];
        [file closeAndReturnError:nil];
        return nil;
    }

    // Asset files have unique names and are written atomically before being selected.
    void *bytes = mmap(NULL, (size_t)length, PROT_READ, MAP_PRIVATE, file.fileDescriptor, 0);
    int mapError = errno;
    [file closeAndReturnError:nil];
    if (bytes == MAP_FAILED) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:mapError userInfo:nil];
        return nil;
    }
    return [[NSData alloc] initWithBytesNoCopy:bytes length:(NSUInteger)length
                                 deallocator:^(void *mapped, NSUInteger size) { munmap(mapped, size); }];
}

static BOOL WTFontNeedsLoad(WTLoadedThemeFont *entry, NSString *revision) {
    if (entry.face) return NO;
    if (!entry || ![entry.revision isEqual:revision]) return YES;
    return entry.retryAfter > 0 && NSProcessInfo.processInfo.systemUptime >= entry.retryAfter;
}

static NSURL *WTDisplayAssetURL(NSDictionary *asset, NSURL *draft) {
    if ([draft isKindOfClass:NSURL.class] && draft.isFileURL) {
        NSString *file = WTAssetFileName(asset);
        NSURL *privateURL = file ? [draft URLByAppendingPathComponent:file] : nil;
        if (privateURL && [NSFileManager.defaultManager fileExistsAtPath:privateURL.path]) return privateURL;
    }
    return WTAssetURL(asset);
}

static WTLoadedThemeFont *WTReadFontEntry(NSString *filename, NSString *revision, NSString *source, CGFloat size, NSURL *draft) {
    WTLoadedThemeFont *entry = [WTLoadedThemeFont new];
    entry.revision = revision;
    if (!WTValidatedCaptionFontFile(filename)) return entry;
    NSURL *url = WTDisplayAssetURL(@{@"file":filename}, draft);
    NSError *error = nil;
    NSData *data = url ? WTMapThemeFont(url, &error) : nil;
    NSString *tag = WTDiagnosticPathTag(filename);
    if (!data) {
        BOOL unavailable = !url || ([error.domain isEqual:NSCocoaErrorDomain] &&
            (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError ||
             error.code == NSFileReadNoPermissionError)) || ([error.domain isEqual:NSPOSIXErrorDomain] &&
            (error.code == ENOENT || error.code == EACCES || error.code == EPERM || error.code == ENOMEM || error.code == EAGAIN));
        if (unavailable) {
            entry.retryAfter = NSProcessInfo.processInfo.systemUptime + 15;
            // Let labels with an unchanged appearance stamp retry on their next layout.
            // The timer only invalidates the stamp. A hidden keyboard performs no file I/O.
            __weak WTLoadedThemeFont *failed = entry;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                WTLoadedThemeFont *pending = failed;
                WTLoadedThemeFont *current = [WTLoadedThemeFonts objectForKey:filename];
                if (!current || current == pending)
                    atomic_fetch_add_explicit(&WTFontGeneration, 1, memory_order_relaxed);
            });
        }
        WTLog(@"自定义字体读取失败 来源=%@ 素材标记=%@ 版本=%@ 错误域=%@ 错误码=%ld",
              source, tag, revision, error.domain ?: (url ? @"file-size" : @"container"), (long)error.code);
        return entry;
    }
    CGFontRef graphics = WTCreateGraphicsFont(data);
    if (graphics) {
        entry.face = CFBridgingRelease(CTFontCreateWithGraphicsFont(graphics, size, NULL, NULL));
        CGFontRelease(graphics);
    }
    if (entry.face) {
        entry.sizes = [NSCache new];
        entry.sizes.countLimit = 8;
    }
    WTLog(@"自定义字体读取 %lu 字节，创建字体%@ 来源=%@ 素材标记=%@ 版本=%@",
          (unsigned long)data.length, entry.face ? @"成功" : @"失败", source, tag, revision);
    return entry;
}

static UIFont *WTCustomThemeFont(NSString *filename, NSString *revision, NSString *source, UIFont *base, NSURL *draft) {
    if (![filename isKindOfClass:NSString.class] || !filename.length || filename.length > 48) return nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        WTLoadedThemeFonts = [NSCache new];
        WTLoadedThemeFonts.countLimit = 3;
    });
    // Imports and restores assign fresh UUIDs. A cache hit needs neither a URL
    // nor a lookup of the shared container in the keyboard drawing path.
    WTLoadedThemeFont *loaded = [WTLoadedThemeFonts objectForKey:filename];
    if (WTFontNeedsLoad(loaded, revision)) {
        @synchronized (WTLoadedThemeFonts) {
            loaded = [WTLoadedThemeFonts objectForKey:filename];
            if (WTFontNeedsLoad(loaded, revision)) {
                BOOL retrying = loaded != nil;
                loaded = WTReadFontEntry(filename, revision, source, base.pointSize, draft);
                [WTLoadedThemeFonts setObject:loaded forKey:filename];
                if (retrying && loaded.face) atomic_fetch_add_explicit(&WTFontGeneration, 1, memory_order_relaxed);
            }
        }
    }
    if (!loaded.face) return nil;
    if (loaded.face.pointSize == base.pointSize) return loaded.face;
    NSNumber *pointSize = @(base.pointSize);
    UIFont *font = [loaded.sizes objectForKey:pointSize];
    if (font) return font;
    CTFontRef sized = CTFontCreateCopyWithAttributes((__bridge CTFontRef)loaded.face, base.pointSize, NULL, NULL);
    font = CFBridgingRelease(sized);
    if (font) [loaded.sizes setObject:font forKey:pointSize];
    return font;
}

NSUInteger WTThemeFontGeneration(void) {
    return atomic_load_explicit(&WTFontGeneration, memory_order_relaxed);
}

UIFont *WTThemeFont(NSDictionary *settings, UIFont *base) {
    if (![base isKindOfClass:UIFont.class]) return base;
    return WTCustomThemeFont(settings[WTFontAsset][@"file"], settings[WTRevision] ?: @"", @"全局", base, settings[@"WTPreviewAssetDirectory"]) ?:
           WTFontWithChoice(base, [settings[WTFont] integerValue]);
}

UIFont *WTThemeCaptionFont(NSDictionary *settings, NSString *styleKey, UIFont *base) {
    NSDictionary *style = settings[styleKey];
    if ([styleKey isEqual:WTLogoKey] && WTLogoUsesSystemFont(style)) return base;
    NSString *filename = style[WTCaptionFontFile];
    UIFont *local = WTCustomThemeFont(filename, settings[WTRevision] ?: @"", [styleKey isEqual:WTLogoKey] ? @"Logo" : @"空格", base, settings[@"WTPreviewAssetDirectory"]);
    return local ?: WTThemeFont(settings, base);
}

NSUInteger WTImageByteCost(UIImage *image) {
    if (!image) return 0;
    CGImageRef pixels = image.CGImage;
    if (pixels) return CGImageGetBytesPerRow(pixels) * CGImageGetHeight(pixels);
    return (NSUInteger)ceil(image.size.width * image.scale) * (NSUInteger)ceil(image.size.height * image.scale) * 4;
}

void WTPurgeAssetCaches(void) {
    [WTAssetImageCache removeAllObjects];
    [WTMissingThemeImages removeAllObjects];
    @synchronized (WTLoadedThemeFonts) { [WTLoadedThemeFonts removeAllObjects]; }
    atomic_fetch_add_explicit(&WTFontGeneration, 1, memory_order_relaxed);
}

UIImage *WTThemeImage(NSDictionary *settings, NSString *slot) {
    if (!slot.length) return nil;
    NSDictionary *asset = settings[WTIconAssets][slot];
    if ([slot isEqualToString:@"brand"] && [asset isKindOfClass:NSDictionary.class] &&
        [asset[@"hidden"] isEqual:@YES]) {
        static UIImage *blank;
        static dispatch_once_t blankToken;
        dispatch_once(&blankToken, ^{
            UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 1)];
            blank = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {}];
        });
        return blank;
    }
    NSString *filename = [asset isKindOfClass:NSDictionary.class] ? asset[@"file"] : nil;
    if (![filename isKindOfClass:NSString.class] || !filename.length || filename.length > 48) return nil;
    static dispatch_once_t token;
    dispatch_once(&token, ^{
        WTAssetImageCache = [NSCache new];
        WTAssetImageCache.countLimit = 24;
        WTAssetImageCache.totalCostLimit = 3 * 1024 * 1024;
        WTMissingThemeImages = [NSCache new];
        WTMissingThemeImages.countLimit = 24;
    });
    UIImage *image = [WTAssetImageCache objectForKey:filename];
    if (image) return image;
    NSNumber *retryAfter = [WTMissingThemeImages objectForKey:filename];
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (retryAfter && now < retryAfter.doubleValue) return nil;
    NSURL *url = WTDisplayAssetURL(asset, settings[@"WTPreviewAssetDirectory"]);
    image = url ? [UIImage imageWithContentsOfFile:url.path] : nil;
    if (image) {
        [WTMissingThemeImages removeObjectForKey:filename];
        [WTAssetImageCache setObject:image forKey:filename cost:WTImageByteCost(image)];
    } else {
        [WTMissingThemeImages setObject:@(now + 15) forKey:filename];
    }
    return image;
}
