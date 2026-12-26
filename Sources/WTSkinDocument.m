#import "WTSkinDocument.h"
#import "WTThemeModel.h"
#import "WTAssetStore.h"
#import "WTBackupArchive.h"
#import "WTKeyLayout.h"

static BOOL WTInvalidSkin(NSError **error, NSString *message) {
    if (error) *error = [NSError errorWithDomain:@"WeTypeTheme.Skin" code:1
                                       userInfo:@{NSLocalizedDescriptionKey:message}];
    return NO;
}

NSURL *WTSkinImageDirectory(NSURL *directory) {
    return [directory URLByAppendingPathComponent:@"Images" isDirectory:YES];
}

// Visual attributes and replacement actions share the same key entry on disk.
static NSDictionary *WTSelectAttributes(NSDictionary *panels, NSArray *fields) {
    NSMutableDictionary *result = [NSMutableDictionary new];
    for (NSString *panel in panels) {
        NSMutableDictionary *keys = [NSMutableDictionary new];
        for (NSString *key in panels[panel]) {
            NSMutableDictionary *entry = [NSMutableDictionary new];
            for (NSString *field in fields) entry[field] = panels[panel][key][field];
            if (entry.count) keys[key] = [entry copy];
        }
        if (keys.count) result[panel] = [keys copy];
    }
    return [result copy];
}

NSDictionary *WTSkinStyle(NSDictionary *settings) {
    NSDictionary *valid = WTValidatedSettings(settings);
    NSMutableDictionary *style = [NSMutableDictionary new];
    for (NSString *field in @[WTPalette, WTRadius, WTGap, WTLetterKeyCapScale, WTFunctionKeyCapScale, WTSpaceKeyCapScale, WTKeyCapOverrides, WTCustomColors, WTSkinSurfaces, WTSkinMaterials, WTSkinLegends, WTSkinRegions, WTSkinAmbient, WTSkinLayers, WTSkinMotion, WTSkinGlass, WTKeyColorMode,
                              WTKeyShadowMode, WTGlobalKeyShadow]) style[field] = valid[field];
    style[WTSkinRegions] = WTVisualRegions(valid[WTSkinRegions]) ?: @{};
    style[WTSkinParts] = settings[WTSkinParts] ?: @{};
    style[WTKeyAppearance] = WTSelectAttributes(valid[WTKeyAppearance], @[@"shadow", @"radius"]);
    return [style copy];
}

BOOL WTSkinStyleIsValid(NSDictionary *style) {
    if (![style isKindOfClass:NSDictionary.class] || ![WTSkinStyle(style) isEqual:style]) return NO;
    if (!WTSkinPartAssets(style[WTSkinParts])) return NO;
    for (id code in style[WTCustomColors])
        if (![code isKindOfClass:NSString.class] || !WTValidColorComponents(style[WTCustomColors][code])) return NO;
    return YES;
}

NSDictionary *WTSkinMergedSettings(NSDictionary *current, NSDictionary *style) {
    if (!current || !WTSkinStyleIsValid(style)) return nil;
    NSMutableDictionary *next = [current mutableCopy];
    [next addEntriesFromDictionary:style];
    // Imported/draft visuals can clear visual overrides but never device-local behavior.
    next[WTSkinRegions] = WTRegionsKeepingLocalBehavior(style[WTSkinRegions], current[WTSkinRegions]);
    [next removeObjectForKey:WTKeyCapScale];
    [next removeObjectForKey:WTSkinParts];
    WTApplySkinParts(next, style[WTSkinParts]);
    NSMutableDictionary *panels = [WTSelectAttributes(current[WTKeyAppearance], @[@"action", @"caption"]) mutableCopy];
    for (NSString *panel in style[WTKeyAppearance]) {
        NSMutableDictionary *keys = [panels[panel] mutableCopy] ?: [NSMutableDictionary new];
        NSDictionary *appearance = style[WTKeyAppearance][panel];
        for (NSString *key in appearance) {
            NSMutableDictionary *entry = [keys[key] mutableCopy] ?: [NSMutableDictionary new];
            [entry addEntriesFromDictionary:appearance[key]];
            keys[key] = [entry copy];
        }
        panels[panel] = [keys copy];
    }
    if (![WTValidatedKeyAppearance(panels) isEqual:panels]) return nil;
    next[WTKeyAppearance] = [panels copy];
    next[WTEnabled] = @YES;
    return [next copy];
}

NSDictionary *WTSkinEdit(NSDictionary *style, NSString *panel, NSArray<NSString *> *keys,
                         NSDictionary *sources, BOOL dark, NSString *property, id value) {
    NSMutableDictionary *next = [style mutableCopy];
    // Legends follow the physical key, independent of a swap's color source.
    if ([property isEqual:@"legends"]) {
        if (!panel.length || !keys.count) return style;
        NSMutableDictionary *panels = [style[WTSkinLegends] mutableCopy];
        NSMutableDictionary *entries = [panels[panel] mutableCopy] ?: [NSMutableDictionary new];
        for (NSString *key in keys) {
            NSString *storage = WTLegendStorageKey(entries, key);
            if (storage.length) entries[storage] = value;
        }
        panels[panel] = entries.count ? [entries copy] : nil;
        next[WTSkinLegends] = [panels copy];
        return [next copy];
    }
    BOOL material = [property hasPrefix:@"material."];
    if (material || [property hasPrefix:@"surface."]) {
        NSString *field = material ? WTSkinMaterials : WTSkinSurfaces;
        NSString *role = [property substringFromIndex:material ? @"material.".length : @"surface.".length];
        NSMutableDictionary *items = [style[field] mutableCopy];
        if ([role isEqual:@"background"]) items[dark ? @"dark.background" : @"light.background"] = value;
        else if ([role isEqual:@"fill"] || [role isEqual:@"pressed"]) {
            for (NSString *key in keys) {
                NSString *slot = WTIndividualKeyColorStorageKey(items, panel, sources[key] ?: key, dark, role);
                if (slot) items[slot] = value;
            }
        }
        next[field] = [items copy];
        return [next copy];
    }
    BOOL background = [property isEqual:@"background"];
    if (background || [@[@"fill", @"pressed", @"tint"] containsObject:property]) {
        if (value && !WTValidColorComponents(value)) return style;
        NSMutableDictionary *colors = [style[WTCustomColors] mutableCopy];
        if (background) colors[dark ? @"dark.background" : @"light.background"] = value;
        else {
            if (!keys.count) return style;
            if (value) next[WTKeyColorMode] = @YES;
            for (NSString *key in keys) {
                NSString *source = sources[key] ?: key;
                NSString *code = WTIndividualKeyColorStorageKey(colors, panel, source, dark, property);
                if (code) colors[code] = value;
            }
        }
        next[WTCustomColors] = [colors copy];
    } else if ([property isEqual:@"shadow"] || [property isEqual:@"radius"]) {
        if (!keys.count) return style;
        BOOL shadow = [property isEqual:@"shadow"];
        if (shadow && value) next[WTKeyShadowMode] = @YES;
        NSMutableDictionary *panels = [style[WTKeyAppearance] mutableCopy];
        NSMutableDictionary *entries = [panels[panel] mutableCopy] ?: [NSMutableDictionary new];
        for (NSString *key in keys) {
            NSString *resource = WTResourceKeyID(key);
            NSString *storage = !entries[key][property] && resource && entries[resource][property] ? resource : key;
            NSMutableDictionary *entry = [entries[storage] mutableCopy] ?: [NSMutableDictionary new];
            entry[property] = value;
            entries[storage] = entry.count ? [entry copy] : nil;
        }
        panels[panel] = entries.count ? [entries copy] : nil;
        next[WTKeyAppearance] = [panels copy];
    }
    return [next copy];
}

@interface WTSkinDocument ()
@property(nonatomic, copy) NSString *name;
@property(nonatomic, copy) NSDictionary *style;
@property(nonatomic, strong) NSURL *url;
@property(nonatomic, strong) NSDate *date;
@property(nonatomic, strong) NSMutableArray *past;
@property(nonatomic, strong) NSMutableArray *future;
@end

@implementation WTSkinDocument
- (instancetype)init {
    if ((self = [super init])) {
        _past = [NSMutableArray new];
        _future = [NSMutableArray new];
    }
    return self;
}

+ (NSArray<WTSkinDocument *> *)documentsAt:(NSURL *)directory error:(NSError **)error {
    if (!directory.isFileURL) return nil;
    NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtURL:directory includingPropertiesForKeys:nil
                                                                  options:NSDirectoryEnumerationSkipsHiddenFiles error:error];
    if (!files) return nil;
    NSMutableArray *list = [NSMutableArray new];
    for (NSURL *url in files) {
        if (![url.pathExtension isEqual:@"plist"] || ![[NSUUID alloc] initWithUUIDString:url.lastPathComponent.stringByDeletingPathExtension]) continue;
        NSDictionary *record = [NSDictionary dictionaryWithContentsOfURL:url error:NULL];
        if (![record[@"style"] isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *style = [record[@"style"] mutableCopy];
        for (NSString *key in @[WTSkinMotion, WTSkinGlass, WTSkinMaterials, WTSkinLegends, WTSkinRegions, WTSkinAmbient, WTSkinParts]) if (!style[key]) style[key] = @{};
        if (!WTMigrateKeyCapStyle(style) || !WTMigrateSkinRegionStyle(style)) continue;
        if (!style[WTSkinLayers]) style[WTSkinLayers] = @{};
        if (!style[WTSkinSurfaces]) style[WTSkinSurfaces] = @{};
        if (![record[@"format"] isEqual:@1] || !WTValidCaption(record[@"name"]) ||
            ![record[@"date"] isKindOfClass:NSDate.class] || !WTSkinStyleIsValid(style)) continue;
        WTSkinDocument *doc = [self new];
        doc.url = url;
        doc.name = record[@"name"];
        doc.date = record[@"date"];
        doc.style = [style copy];
        [list addObject:doc];
    }
    return [list sortedArrayUsingComparator:^NSComparisonResult(WTSkinDocument *a, WTSkinDocument *b) {
        return [b.date compare:a.date];
    }];
}

- (NSURL *)imageDirectory {
    return WTSkinImageDirectory(self.url.URLByDeletingLastPathComponent);
}

// Drafts and their undo histories can share immutable UUIDs. Only publish on Apply.
- (BOOL)copyAssets:(NSDictionary *)style toShared:(BOOL)publish created:(NSMutableArray *)created error:(NSError **)error {
    NSMutableSet *names = [WTLayerImageNames(style) mutableCopy];
    for (NSDictionary *surface in [style[WTSkinSurfaces] allValues]) {
        NSString *file = WTAssetFileName(surface);
        if (file) [names addObject:file];
    }
    NSDictionary *assets = WTSkinPartAssets(style[WTSkinParts]);
    for (NSString *file in assets) {
        if ([names containsObject:file]) return WTInvalidSkin(error, @"图片和组件使用了同一个素材标识。");
        [names addObject:file];
    }
    if (!names.count) return YES;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *target = publish ? WTAssetDirectory() : self.imageDirectory;
    if (!publish && ![fm fileExistsAtPath:self.url.URLByDeletingLastPathComponent.path])
        return WTInvalidSkin(error, @"皮肤库暂时不可用。");
    if (!target) return WTInvalidSkin(error, @"无法访问键盘共享目录。");
    if (![fm createDirectoryAtURL:target withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    for (NSString *name in names) {
        NSInteger kind = [assets[name][0] integerValue];
        NSUInteger limit = (kind == WTAssetFont ? 32 : kind == WTAssetAudio ? 1 : 12) * 1024 * 1024;
        NSURL *destination = [target URLByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:destination.path]) {
            NSDictionary *attrs = [fm attributesOfItemAtPath:destination.path error:error];
            if (!attrs) return NO;
            if (![attrs.fileType isEqual:NSFileTypeRegular] || !attrs.fileSize || attrs.fileSize > limit)
                return WTInvalidSkin(error, @"皮肤素材文件无效。");
            continue;
        }
        NSURL *source = [(publish ? self.imageDirectory : WTAssetDirectory()) URLByAppendingPathComponent:name];
        if (!source) return WTInvalidSkin(error, @"皮肤素材无法读取。");
        NSData *data = [NSData dataWithContentsOfURL:source options:NSDataReadingMappedIfSafe error:error];
        if (!data) return NO;
        if (!data.length || data.length > limit) return WTInvalidSkin(error, @"皮肤素材大小无效。");
        NSDataWritingOptions options = NSDataWritingAtomic;
        if (kind == WTAssetFont || kind == WTAssetAudio) options |= NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication;
        if (![data writeToURL:destination options:options error:error]) return NO;
        [created addObject:destination];
    }
    return YES;
}

- (BOOL)applyToSettings:(NSDictionary *)live save:(BOOL (^)(NSDictionary *))save error:(NSError **)error {
    NSDictionary *values = WTSkinMergedSettings(live, self.style);
    if (!values || !save) return WTInvalidSkin(error, @"无法读取当前配置。草稿仍在「我的皮肤」中。");
    NSMutableArray *created = [NSMutableArray new];
    BOOL prepared = [self copyAssets:self.style toShared:YES created:created error:error];
    if (prepared && save(values)) return YES;
    // A failed apply may still have repaired an image referenced by the live skin.
    NSArray *active = WTBackupAssetNames(WTValidatedSettings(live));
    for (NSURL *url in created)
        if (active && ![active containsObject:url.lastPathComponent])
            [NSFileManager.defaultManager removeItemAtURL:url error:NULL];
    return prepared ? WTInvalidSkin(error, @"无法保存当前配置。草稿仍在「我的皮肤」中。") : NO;
}

- (BOOL)writeStyle:(NSDictionary *)style name:(NSString *)name error:(NSError **)error {
    name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!WTValidCaption(name)) return WTInvalidSkin(error, @"请输入 1 到 64 个字符的皮肤名称。");
    if (!WTSkinStyleIsValid(style)) return WTInvalidSkin(error, @"皮肤包含无效的配色或按键样式。");
    if ((![style[WTSkinParts] isEqual:self.style[WTSkinParts]] ||
         ![style[WTSkinSurfaces] isEqual:self.style[WTSkinSurfaces]] ||
         ![WTLayerImageNames(style) isEqual:WTLayerImageNames(self.style)]) &&
        ![self copyAssets:style toShared:NO created:nil error:error]) return NO;
    NSDate *now = NSDate.date;
    NSDictionary *record = @{@"format":@1, @"name":name, @"style":style, @"date":now};
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:record format:NSPropertyListBinaryFormat_v1_0
                                                            options:0 error:error];
    if (!data || ![data writeToURL:self.url options:NSDataWritingAtomic error:error]) return NO;
    self.name = name;
    self.style = style;
    self.date = now;
    return YES;
}

+ (instancetype)createAt:(NSURL *)directory name:(NSString *)name settings:(NSDictionary *)settings error:(NSError **)error {
    if (!directory.isFileURL || !settings) return nil;
    WTSkinDocument *doc = [self new];
    doc.url = [directory URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"plist"]];
    return [doc writeStyle:WTSkinStyle(settings) name:name error:error] ? doc : nil;
}

- (BOOL)setLayers:(NSArray *)layers forSlot:(NSString *)slot error:(NSError **)error {
    if (!slot.length) return WTInvalidSkin(error, @"请选择键盘面板。");
    NSMutableDictionary *next = [self.style mutableCopy];
    NSMutableDictionary *groups = [next[WTSkinLayers] mutableCopy];
    groups[slot] = layers.count ? [layers copy] : nil;
    next[WTSkinLayers] = [groups copy];
    return [self edit:[next copy] error:error];
}

- (BOOL)rename:(NSString *)name error:(NSError **)error {
    return [self writeStyle:self.style name:name error:error];
}

- (BOOL)edit:(NSDictionary *)style error:(NSError **)error {
    if ([style isEqual:self.style]) return YES;
    NSDictionary *old = self.style;
    if (![self writeStyle:style name:self.name error:error]) return NO;
    [self.past addObject:old];
    if (self.past.count > 50) [self.past removeObjectAtIndex:0];
    [self.future removeAllObjects];
    return YES;
}

- (BOOL)moveFrom:(NSMutableArray *)from to:(NSMutableArray *)to error:(NSError **)error {
    NSDictionary *old = self.style;
    if (!from.count || ![self writeStyle:from.lastObject name:self.name error:error]) return NO;
    [to addObject:old];
    [from removeLastObject];
    return YES;
}

- (BOOL)canUndo { return self.past.count > 0; }
- (BOOL)canRedo { return self.future.count > 0; }
- (BOOL)undo:(NSError **)error { return [self moveFrom:self.past to:self.future error:error]; }
- (BOOL)redo:(NSError **)error { return [self moveFrom:self.future to:self.past error:error]; }
- (BOOL)remove:(NSError **)error { return [NSFileManager.defaultManager removeItemAtURL:self.url error:error]; }
@end
