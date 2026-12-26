#import "WTKeyLayout.h"
#import "WTPreviewHintPolicy.h"
#import "WTAppGroupResolver.h"
#import "WTPreviewCatalogStore.h"
#import "WTTheme.h"
#import <notify.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>
#import <CommonCrypto/CommonDigest.h>

static NSURL *WTKeyLayoutSessionURL(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeTheme-LayoutSession.plist"];
}

NSString *WTKeyLayoutNotification(void) {
    NSString *group = WTResolvedAppGroup();
    return group ? [@"com.wetype-theme.layout.edit." stringByAppendingString:group] : nil;
}

BOOL WTKeyLayoutSetEditing(BOOL editing, NSString *bundle) {
    NSURL *url = WTKeyLayoutSessionURL();
    if (!url || !bundle.length) return NO;
    NSDictionary *session = @{ @"active":@(editing), @"host":bundle, @"date":NSDate.date };
    if (![session writeToURL:url atomically:YES]) return NO;
    NSString *name = WTKeyLayoutNotification();
    if (name) notify_post(name.UTF8String);
    return YES;
}

BOOL WTKeyLayoutIsEditing(NSString *bundle) {
    if (!bundle.length) return NO;
    NSURL *url = WTKeyLayoutSessionURL();
    if (!url) return NO;
    NSDictionary *session = [NSDictionary dictionaryWithContentsOfURL:url];
    NSDate *date = session[@"date"];
    if (![session[@"host"] isEqual:bundle] || ![date isKindOfClass:NSDate.class]) return NO;
    NSTimeInterval age = -date.timeIntervalSinceNow;
    return age >= 0 && age < 30 && [session[@"active"] isEqual:@YES];
}

static NSURL *WTKeySelectionURL(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeTheme-LayoutSelection.plist"];
}

NSDictionary *WTKeyLayoutSelection(void) {
    NSURL *url = WTKeySelectionURL();
    if (!url) return nil;
    NSDictionary *selection = [NSDictionary dictionaryWithContentsOfURL:url];
    return [selection[@"panel"] isKindOfClass:NSString.class] && [selection[@"key"] isKindOfClass:NSString.class] &&
        [selection[@"caption"] isKindOfClass:NSString.class] ? selection : nil;
}

void WTKeyLayoutPublishSelection(NSString *panel, NSString *key, NSString *caption) {
    NSURL *url = WTKeySelectionURL();
    if (!url) return;
    NSDictionary *selection = panel.length && key.length && caption.length ? @{@"panel":panel, @"key":key, @"caption":caption} : @{};
    [selection writeToURL:url atomically:YES];
}

static NSURL *WTKeyLayoutCatalogURL(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeTheme-KeyCatalog.plist"];
}

NSDictionary<NSString *, NSString *> *WTKeyLayoutCatalog(void) {
    NSURL *url = WTKeyLayoutCatalogURL();
    if (!url) return @{};
    NSDictionary *contents = [NSDictionary dictionaryWithContentsOfURL:url];
    NSMutableDictionary *catalog = [NSMutableDictionary new];
    for (id key in contents) {
        if (catalog.count >= 512) break;
        id text = contents[key];
        if ([key isKindOfClass:NSString.class] && [key length] && [key length] <= 96 &&
            [text isKindOfClass:NSString.class] && [text length] && [text length] <= 64) catalog[key] = text;
    }
    return catalog;
}

void WTKeyLayoutPublishCatalog(NSDictionary<NSString *, NSString *> *keys) {
    static NSMutableDictionary *catalog;
    if (!catalog) catalog = [WTKeyLayoutCatalog() mutableCopy];
    BOOL changed = NO;
    for (NSString *key in keys) {
        if (!catalog[key] && catalog.count < 512 && key.length <= 96 && [keys[key] length] <= 64) {
            catalog[key] = keys[key];
            changed = YES;
        }
    }
    NSURL *url = changed ? WTKeyLayoutCatalogURL() : nil;
    if (url && ![catalog writeToURL:url atomically:YES]) catalog = nil;
}

static NSURL *WTKeyAppearanceCatalogURL(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeTheme-KeyAppearanceCatalog.plist"];
}

NSDictionary *WTKeyAppearanceCatalog(void) {
    NSURL *url = WTKeyAppearanceCatalogURL();
    return url ? [NSDictionary dictionaryWithContentsOfURL:url] ?: @{} : @{};
}

// The shipped 4.0.4/759 root manager tests boolForKey: 0x2A and 0x2C
// when deciding whether native up-titles are allowed. These are a freshness
// fingerprint only; panel type and key role also affect the actual decision.
// Do not infer visible hints merely from these flags or write native settings.
NSNumber *WTPreviewNativeHintFlags(void) {
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    if (![info[@"CFBundleShortVersionString"] isEqual:@"4.0.4"] ||
        ![info[@"CFBundleVersion"] isEqual:@"759"] || !NSThread.isMainThread) return nil;
    Class cls = NSClassFromString(@"WBAppSettingsMgr");
    SEL shared = NSSelectorFromString(@"sharedInstance"), flag = NSSelectorFromString(@"boolForKey:");
    Method getManager = cls ? class_getClassMethod(cls, shared) : NULL;
    Method getFlag = cls ? class_getInstanceMethod(cls, flag) : NULL;
    if (!getManager || !getFlag || strcmp(method_getTypeEncoding(getManager), "@16@0:8") ||
        strcmp(method_getTypeEncoding(getFlag), "B20@0:8i16")) return nil;
    id manager = ((id (*)(id, SEL))objc_msgSend)(cls, shared);
    if (!manager || !WTObject(manager, NSSelectorFromString(@"settings"))) return nil;
    BOOL (*readFlag)(id, SEL, int) = (BOOL (*)(id, SEL, int))objc_msgSend;
    return @((readFlag(manager, flag, 0x2A) ? 1 : 0) | (readFlag(manager, flag, 0x2C) ? 2 : 0));
}

static NSString *WTPreviewFingerprint(NSArray *values) {
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:values format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    if (!data) return @"";
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,digest);
    return [[NSData dataWithBytes:digest length:sizeof(digest)] base64EncodedStringWithOptions:0];
}

NSDictionary *WTPreviewToolbarSignature(NSDictionary *settings, NSString *slot, BOOL dark) {
    if (!settings || !slot.length) return @{};
    static NSDictionary *lastSettings;
    static NSMutableDictionary *entries;
    if (lastSettings != settings) { lastSettings=settings; entries=[NSMutableDictionary new]; }
    NSString *cacheKey=[NSString stringWithFormat:@"%@.%d",slot,dark];
    NSDictionary *cached=entries[cacheKey]; if (cached) return cached;
    BOOL logo=[slot isEqual:@"brand"];
    NSDictionary *style=logo ? settings[WTLogoKey] : @{};
    NSDictionary *asset=settings[WTIconAssets][slot], *toolbar=settings[WTSkinRegions][@"toolbar"];
    id absent=@"";
    NSString *side=dark?@"dark":@"light";
    NSMutableArray *layout=[NSMutableArray arrayWithArray:@[settings[WTEnabled] ?: absent,
        style[@"mode"] ?: absent,style[@"text"] ?: absent,style[WTCaptionFontFile] ?: absent,
        @(logo && WTLogoUsesSystemFont(style)),style[@"background"] ?: absent,
        logo ? settings[WTFont] ?: absent : absent,logo ? settings[WTFontAsset][@"file"] ?: absent : absent,
        asset[@"file"] ?: absent,asset[@"hidden"] ?: absent]];
    for (NSString *metric in @[@"iconSize",@"textSize",@"gap",@"offsetX",@"offsetY"])
        [layout addObject:WTElementMetric(settings,slot,metric) ?: absent];
    if (logo) [layout addObject:WTElementMetric(settings,@"logoText",@"backgroundWidth") ?: absent];
    NSArray *ink=@[settings[WTPalette] ?: absent,settings[WTCustomColors][[side stringByAppendingString:@".text"]] ?: absent,
        settings[WTCustomColors][WTElementColorKey(dark,slot,@"tint")] ?: absent,
        settings[WTCustomColors][WTElementColorKey(dark,slot,@"textTint")] ?: absent,
        toolbar[[side stringByAppendingString:@"Ink"]] ?: absent];
    NSMutableArray *plate=[NSMutableArray arrayWithArray:@[settings[WTToolbarBackgroundVisible] ?: absent,style[@"background"] ?: absent,
        settings[WTCustomColors][WTElementColorKey(dark,slot,@"fill")] ?: absent,
        settings[WTCustomColors][WTElementColorKey(dark,@"toolbarAll",@"fill")] ?: absent,
        settings[WTCustomColors][WTElementColorKey(dark,@"logoText",@"fill")] ?: absent]];
    for (NSString *element in @[slot,@"toolbarAll",@"logoText"]) for (NSString *metric in @[@"size",@"backgroundWidth",@"backgroundHeight",@"radius"])
        [plate addObject:WTElementMetric(settings,element,metric) ?: absent];
    NSDictionary *signature=@{@"layout":WTPreviewFingerprint(layout),@"ink":WTPreviewFingerprint(ink),
        @"plate":WTPreviewFingerprint(plate),@"asset":WTPreviewFingerprint(@[asset[@"file"] ?: absent,asset[@"hidden"] ?: absent,style[@"mode"] ?: absent])};
    if (entries.count<40) entries[cacheKey]=signature;
    return signature;
}

static WTPreviewCatalogStore *WTPreviewWriter;

void WTFlushPreviewCatalogOnHide(void) {
    if (WTPreviewWriter && ![WTPreviewWriter flushOnHide])
        WTTrace(@"预览目录暂不可写，将在下次布局或收起时重试");
}

void WTTrimPreviewCatalogCache(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ WTTrimPreviewCatalogCache(); });
        return;
    }
    [WTPreviewWriter discardComparisonCache];
}

void WTKeyPublishAppearanceCatalog(NSString *panel, NSDictionary *keys, NSDictionary *colors,
                                   NSDictionary *frames, CGFloat aspect, NSDictionary *native, CGSize size,
                                   NSDictionary<NSString *, NSNumber *> *hintVisibility, NSDictionary *chrome) {
    if (!panel.length || !keys.count || keys.count > 96) return;
    if (!WTPreviewWriter) WTPreviewWriter = [[WTPreviewCatalogStore alloc] initWithURLProvider:^NSURL *{
        return WTKeyAppearanceCatalogURL();
    }];
    // Callers build keys/frames in mutable dictionaries. Freeze containers
    // before handing them to a non-UI queue; their strings/rect arrays are immutable.
    NSDictionary *frozenFrames = [frames copy];
    NSMutableDictionary *entry = [@{@"keys":[keys copy], @"colors":[colors copy] ?: @{},
        @"frames":frozenFrames, @"aspect":@(aspect), @"native":native == frames ? frozenFrames : [native copy],
        @"size":@[@(size.width), @(size.height)],
         @"hintVisibilityVersion":@(WTPreviewHintSchemaVersion), @"hintVisibility":[hintVisibility copy] ?: @{}} mutableCopy];
    NSDictionary *host = NSBundle.mainBundle.infoDictionary;
    NSString *hostBuild = host[@"CFBundleVersion"], *hostVersion = host[@"CFBundleShortVersionString"];
    if ([hostBuild isKindOfClass:NSString.class] && [hostVersion isKindOfClass:NSString.class])
        entry[@"hintHost"] = @[hostVersion, hostBuild];
    if (chrome.count) entry[@"chrome"] = [chrome copy];
    NSNumber *stamp = WTPreviewNativeHintFlags();
    if (stamp) entry[@"hintSettingsStamp"] = stamp;
    [WTPreviewWriter publish:[entry copy] forPanel:panel];
}
