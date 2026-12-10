#import "WTTheme.h"
#import <AudioToolbox/AudioToolbox.h>
#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>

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
    ];
}

static NSURL *WTAssetDirectory(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeThemeAssets" isDirectory:YES];
}

NSURL *WTAssetURL(id asset) {
    if (![asset isKindOfClass:NSDictionary.class]) return nil;
    id filename = asset[@"file"];
    if (![filename isKindOfClass:NSString.class] || [filename length] > 48) return nil;
    if (![[NSUUID alloc] initWithUUIDString:[filename stringByDeletingPathExtension]]) return nil;
    if (![@[@"png", @"otf", @"ttf", @"aif", @"wav", @"caf"] containsObject:[filename pathExtension]]) return nil;
    return [WTAssetDirectory() URLByAppendingPathComponent:filename isDirectory:NO];
}

NSArray<NSDictionary *> *WTAssetLibrary(NSDictionary *settings, WTAssetKind kind) {
    BOOL sound = kind == WTAssetAudio;
    id saved = settings[sound ? WTAudioLibrary : WTFontLibrary];
    id active = settings[sound ? WTAudioAsset : WTFontAsset];
    NSMutableArray<NSDictionary *> *assets = [NSMutableArray new];
    NSMutableSet<NSString *> *files = [NSMutableSet new];
    NSArray *entries = [saved isKindOfClass:NSArray.class] ? saved : @[];
    if (active && WTAssetURL(active)) entries = [entries arrayByAddingObject:active];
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

static NSData *WTNormalizeIcon(NSData *data) {
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return nil;
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@256,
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

NSDictionary *WTImportThemeAsset(NSURL *source, WTAssetKind kind, NSError **error) {
    BOOL font = kind == WTAssetFont;
    BOOL sound = kind == WTAssetAudio;
    NSURL *directory = WTAssetDirectory();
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
        WTAssetError(error, sound ? @"音效文件超过 1 MB。" : font ? @"字体文件超过 32 MB。" : @"图标文件超过 12 MB。");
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
    if (kind == WTAssetIcon) data = WTNormalizeIcon(data);
    if ((font && !postScript.length) || !data.length) {
        WTAssetError(error, font ? @"无法读取这个字体。" : @"无法读取这个图标。");
        return nil;
    }
    if (![NSFileManager.defaultManager createDirectoryAtURL:directory
                                 withIntermediateDirectories:YES attributes:nil error:error]) return nil;
    if (sound && [extension isEqual:@"aiff"]) extension = @"aif";
    NSString *filename = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:
                          kind == WTAssetIcon ? @"png" : extension];
    NSURL *destination = [directory URLByAppendingPathComponent:filename];
    NSDataWritingOptions options = NSDataWritingAtomic;
    if (font || sound) options |= NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication;
    if (![data writeToURL:destination options:options error:error]) return nil;
    return @{@"file":filename, @"name":source.lastPathComponent ?: filename,
             @"postScript":postScript ?: @""};
}

UIFont *WTThemeFont(NSDictionary *settings, UIFont *base) {
    if (![base isKindOfClass:UIFont.class]) return base;
    NSDictionary *asset = settings[WTFontAsset];
    NSURL *url = WTAssetURL(asset);
    UIFont *fallback = WTFontWithChoice(base, [settings[WTFont] integerValue]);
    static NSURL *attempted;
    static NSString *attemptedRevision;
    static NSString *registeredName;
    static CGFontRef registeredFont;
    static NSTimeInterval retryAfter;
    NSString *revision = settings[WTRevision] ?: @"";
    BOOL newFile = (attempted || url) && ![attempted isEqual:url];
    if (newFile && registeredFont) {
        CTFontManagerUnregisterGraphicsFont(registeredFont, NULL);
        CGFontRelease(registeredFont);
        registeredFont = NULL;
        registeredName = nil;
    }
    if (!url) {
        attempted = nil;
        if (asset.count && ![attemptedRevision isEqual:revision]) {
            WTLog(@"custom font asset metadata or shared container unavailable");
            attemptedRevision = [revision copy];
        }
        return fallback;
    }
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (newFile || (!registeredName && (![attemptedRevision isEqual:revision] || (retryAfter && now >= retryAfter)))) {
        attempted = [url copy];
        attemptedRevision = [revision copy];
        retryAfter = 0;
        NSError *readError = nil;
        const NSUInteger maximum = 32 * 1024 * 1024;
        NSFileHandle *file = [NSFileHandle fileHandleForReadingFromURL:url error:&readError];
        unsigned long long length = 0;
        BOOL bounded = [file seekToEndReturningOffset:&length error:&readError] && length > 0 && length <= maximum;
        NSData *data = bounded && [file seekToOffset:0 error:&readError] ?
            [file readDataUpToLength:(NSUInteger)length + 1 error:&readError] : nil;
        [file closeAndReturnError:nil];
        if (!data.length || data.length != length) {
            if (readError.code == NSFileReadNoPermissionError && [readError.domain isEqual:NSCocoaErrorDomain]) retryAfter = now + 15;
            WTLog(@"custom font read failed domain=%@ code=%ld", readError.domain ?: @"file-size", (long)readError.code);
            return fallback;
        }
        CGFontRef font = WTCreateGraphicsFont(data);
        NSString *name = font ? CFBridgingRelease(CGFontCopyPostScriptName(font)) : nil;
        if (!name.length) {
            if (font) CGFontRelease(font);
            WTLog(@"custom font data is invalid");
            return fallback;
        }
        CFErrorRef registrationError = NULL;
        BOOL loaded = CTFontManagerRegisterGraphicsFont(font, &registrationError);
        if (loaded) registeredFont = font;
        else CGFontRelease(font);
        BOOL canUseFont = loaded && [UIFont fontWithName:name size:base.pointSize] != nil;
        if (canUseFont) registeredName = name;
        NSError *error = CFBridgingRelease(registrationError);
        WTLog(@"custom font memory registered=%d usable=%d bytes=%lu status=%ld", loaded, canUseFont,
              (unsigned long)data.length, (long)error.code);
        if (loaded && !canUseFont) {
            CTFontManagerUnregisterGraphicsFont(registeredFont, NULL);
            CGFontRelease(registeredFont);
            registeredFont = NULL;
        }
        if (canUseFont) {
            CTFontRef face = CTFontCreateWithName((__bridge CFStringRef)name, base.pointSize, NULL);
            if (face) {
                UniChar examples[] = {'A', 'a', '0', 0x4E2D};
                CGGlyph glyphs[4] = {0};
                CTFontGetGlyphsForCharacters(face, examples, glyphs, 4);
                if (!glyphs[0] || !glyphs[1] || !glyphs[2] || !glyphs[3])
                    WTLog(@"custom font sample coverage uppercase=%d lowercase=%d number=%d Chinese=%d",
                          glyphs[0] != 0, glyphs[1] != 0, glyphs[2] != 0, glyphs[3] != 0);
                CFRelease(face);
            }
        }
    }
    return registeredName ? ([UIFont fontWithName:registeredName size:base.pointSize] ?: fallback) : fallback;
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
    NSURL *url = WTAssetURL(asset);
    if (!url) return nil;
    static NSCache<NSURL *, UIImage *> *cache;
    static dispatch_once_t token;
    dispatch_once(&token, ^{
        cache = [NSCache new];
        cache.countLimit = 24;
    });
    UIImage *image = [cache objectForKey:url];
    if (!image) {
        image = [UIImage imageWithContentsOfFile:url.path];
        if (image) [cache setObject:image forKey:url];
    }
    return image;
}
