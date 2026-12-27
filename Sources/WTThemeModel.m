#import "WTThemeModel.h"
#import "WTCaptionFont.h"
#import "WTKeyLayout.h"
#import <math.h>

NSString *const WTEnabled = @"enabled";
NSString *const WTPalette = @"palette";
NSString *const WTRadius = @"radius";
NSString *const WTGap = @"gap";
NSString *const WTKeyCapScale = @"keyCapScale";
NSString *const WTLetterKeyCapScale = @"letterKeyCapScale";
NSString *const WTFunctionKeyCapScale = @"functionKeyCapScale";
NSString *const WTSpaceKeyCapScale = @"spaceKeyCapScale";
NSString *const WTKeyCapOverrides = @"keyCapOverrides";
NSString *const WTFont = @"font";
NSString *const WTExpandClipboard = @"expandClipboard";
NSString *const WTAutoReload = @"autoReload";
NSString *const WTSkinGlass = @"skinGlass";
NSString *const WTSkinMotion = @"skinMotion";
NSString *const WTSkinLayers = @"skinLayers";
NSString *const WTSkinLegends = @"skinLegends";
NSString *const WTSkinRegions = @"skinRegions";
NSString *const WTSkinAmbient = @"skinAmbient";
NSString *const WTAudioGroups = @"audioGroups";
NSString *const WTSkinMaterials = @"skinMaterials";
NSString *const WTSkinSurfaces = @"skinSurfaces";
NSString *const WTCustomColors = @"customColors";
NSString *const WTFontAsset = @"fontAsset";
NSString *const WTIconAssets = @"iconAssets";
NSString *const WTAudioAsset = @"audioAsset";
NSString *const WTReturnMode = @"returnMode";
NSString *const WTReturnText = @"returnText";
NSString *const WTReturnStatesKey = @"returnStates";
NSString *const WTCandidateBackgroundVisible = @"candidateVisible";
NSString *const WTToolbarBackgroundVisible = @"toolbarBackgroundVisible";
NSString *const WTIdleToolsVisible = @"idleToolsVisible";
NSString *const WTIdleToolsTapAction = @"idleToolsTapAction";
NSString *const WTIdleToolsSwipeAction = @"idleToolsSwipeAction";
NSString *const WTIdleToolsFollowIcon = @"idleToolsFollowIcon";
NSString *const WTFontLibrary = @"fontLibrary";
NSString *const WTAudioLibrary = @"audioLibrary";
NSString *const WTRevision = @"revision";
NSString *const WTLiveApply = @"applyWhileVisible";

// WBCCMainView exposes these ordinary UI item getters in builds 755 and 759.
// Availability remains the host's decision; this table never creates tools.
NSArray<NSArray<NSString *> *> *WTIdleShortcutDefinitions(void) {
    static NSArray *items;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        items = @[
            @[@"open", @"展开全部工具", @"square.grid.2x2", @""],
            @[@"toggle", @"展开/收起工具栏", @"square.grid.2x2", @""],
            @[@"close", @"收起工具栏", @"chevron.up", @""],
            @[@"none", @"无操作", @"minus.circle", @""],
            @[@"settings", @"设置", @"gearshape", @""],
            @[@"inputType", @"输入方式", @"keyboard", @"inputTypeControl"],
            @[@"clipboard", @"剪贴板", @"list.clipboard", @"pasteboardItem"],
            @[@"voice", @"语音输入", @"mic", @"voiceInputItem"],
            @[@"handbias", @"单手键盘", @"hand.point.up.left", @"handbiasItem"],
            @[@"handwriting", @"手写", @"pencil.tip", @"innerHWItem"],
            @[@"hotword", @"热词", @"flame", @"hotwordItem"],
            @[@"emoji", @"表情", @"face.smiling", @"emotionItem"],
            @[@"quicksend", @"快捷发送", @"paperplane", @"quicSendItem"],
            @[@"keyboardSize", @"键盘尺寸", @"arrow.up.left.and.arrow.down.right", @"rectSettingItem"],
            @[@"rewrite", @"改写", @"pencil.line", @"rewriteItem"],
            @[@"lab", @"实验室", @"testtube.2", @"labItem"],
            @[@"traditional", @"简繁切换", @"character", @"traditionalItem"],
            @[@"voiceSettings", @"语音设置", @"waveform", @"voiceInputSettingItem"],
            @[@"augment", @"增强功能", @"plus.circle", @"augmentItem"],
            @[@"translation", @"翻译", @"character.bubble", @"translationItem"],
            @[@"askAI", @"问 AI", @"sparkles", @"askAIItem"],
            @[@"customToolbar", @"自定义工具栏", @"slider.horizontal.3", @"customToolBarItem"],
            @[@"fontFilter", @"字体", @"textformat", @"fontFilterItem"],
            @[@"aiDrawing", @"AI 绘图", @"paintbrush", @"aiDrawingItem"],
            @[@"textPolish", @"文字润色", @"text.badge.checkmark", @"textPolishItem"],
            @[@"fileTransfer", @"文件传输", @"arrow.left.arrow.right", @"fileTransferItem"],
            @[@"voiceRecorder", @"录音", @"waveform.circle", @"voiceRecorderItem"],
        ];
    });
    return items;
}

BOOL WTValidIdleShortcutAction(id action) {
    if (![action isKindOfClass:NSString.class] || ![action length] || [action length] > 64) return NO;
    for (NSArray *item in WTIdleShortcutDefinitions()) if ([action isEqual:item[0]]) return YES;
    // Observed, actual native toolbar IDs and exact native labels. Never use
    // a persisted string as a selector or a command.
    if ([action hasPrefix:@"toolbar."]) {
        NSString *digits = [action substringFromIndex:8];
        if (!digits.length || digits.length > 6) return NO;
        for (NSUInteger i = 0; i < digits.length; i++)
            if ([digits characterAtIndex:i] < '0' || [digits characterAtIndex:i] > '9') return NO;
        return YES;
    }
    if ([action hasPrefix:@"control."]) {
        NSString *name = [action substringFromIndex:8];
        return name.length && [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound;
    }
    return NO;
}

NSString *WTIdleShortcutAction(NSDictionary *settings, BOOL swipe) {
    id action = settings[swipe ? WTIdleToolsSwipeAction : WTIdleToolsTapAction];
    return WTValidIdleShortcutAction(action) ? action : @"open";
}

NSString *WTIdleShortcutSymbol(NSDictionary *settings) {
    if ([settings[WTIdleToolsFollowIcon] isEqual:@NO]) return @"square.grid.2x2";
    NSString *action = WTIdleShortcutAction(settings, NO);
    for (NSArray *item in WTIdleShortcutDefinitions()) if ([item[0] isEqual:action]) return item[2];
    return @"bolt.circle";
}

NSDictionary *WTDefaults(void) {
    return @{WTEnabled:@NO, WTPalette:@(WTPaletteOriginal), WTRadius:@9, WTGap:@0, WTLetterKeyCapScale:@100, WTFunctionKeyCapScale:@100, WTSpaceKeyCapScale:@100, WTKeyCapOverrides:@{}, WTFont:@0,
             WTAutoReload:@YES, WTExpandClipboard:@NO, WTCustomColors:@{}, WTSkinSurfaces:@{}, WTSkinMaterials:@{}, WTSkinLegends:@{}, WTSkinRegions:@{}, WTSkinAmbient:@{}, WTAudioGroups:@{}, WTSkinLayers:@{}, WTSkinMotion:@{}, WTSkinGlass:@{}, WTFontAsset:@{}, WTIconAssets:@{}, WTAudioAsset:@{}, WTReturnMode:@(WTReturnOriginal), WTReturnText:@"", @"elementMetrics":@{}, WTReturnStatesKey:@{}, WTLogoKey:@{}, WTCandidateBackgroundVisible:@YES, WTToolbarBackgroundVisible:@YES, WTIdleToolsVisible:@YES, WTIdleToolsTapAction:@"open", WTIdleToolsSwipeAction:@"open", WTIdleToolsFollowIcon:@YES, WTSpaceKey:@{}, WTFontLibrary:@[], WTAudioLibrary:@[], @"colorHistory":@{}, @"favoriteColors":@[], WTKeyLayouts:@{}, WTKeyHitAreas:@{}, WTKeyRemovals:@{}, WTKeyReplacementText:@{}, WTLinkedKeyLayouts:@{}, WTKeyAppearance:@{},
             WTKeySwaps:@[], WTKeyColorMode:@YES, WTKeyShadowMode:@YES, WTGlobalKeyShadow:@{}};
}

NSString *WTLayerSlot(NSString *panel, BOOL dark) {
    return [panel stringByAppendingString:dark ? @".dark" : @".light"];
}

NSSet<NSString *> *WTLayerImageNames(NSDictionary *settings) {
    NSMutableSet *files = [NSMutableSet new];
    for (NSArray *layers in [settings[WTSkinLayers] allValues])
        for (NSDictionary *item in layers)
            if (item[@"file"]) [files addObject:item[@"file"]];
    return files;
}

static BOOL WTSkinNumber(id number, double low, double high) {
    if (![number isKindOfClass:NSNumber.class]) return NO;
    double value = [number doubleValue];
    return isfinite(value) && value >= low && value <= high;
}

// [minimum, maximum, preview default]. Absent values leave native metrics alone.
NSDictionary *WTRegionMetrics(NSString *region) {
    static NSDictionary *metrics;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        metrics = @{
            @"panel":@{@"extraTopBandLimit":@[@0,@17,@17], @"extraTopBandHeight":@[@0,@48,@0], @"radius":@[@0,@52,@24], @"inset":@[@0,@18,@0], @"top":@[@0,@32,@0], @"border":@[@0,@4,@0]},
            @"return":@{},
            @"toolbar":@{@"compact":@[@0,@32,@0], @"radius":@[@0,@26,@14], @"inset":@[@0,@24,@0], @"height":@[@16,@52,@40]},
            @"candidate":@{@"radius":@[@0,@26,@8], @"inset":@[@0,@24,@0], @"height":@[@16,@52,@40],
                            @"size":@[@12,@26,@18], @"spacing":@[@0,@12,@3]}
        };
    });
    return metrics[region];
}

static BOOL WTValidSkinRegions(id regions) {
    if (![regions isKindOfClass:NSDictionary.class] || [regions count] > 4) return NO;
    for (NSString *name in regions) {
        NSDictionary *limits = WTRegionMetrics(name);
        NSDictionary *item = regions[name];
        if (!limits || ![item isKindOfClass:NSDictionary.class] || !item.count) return NO;
        if ([name isEqual:@"panel"] && item[@"extraTopBandHeight"] && item[@"extraTopBandLimit"]) return NO;
        NSArray *colorFields = nil;
        for (NSString *key in item) {
            id value = item[key];
            NSArray *range = limits[key];
            if (range) {
                if (!WTSkinNumber(value, [range[0] doubleValue], [range[1] doubleValue]) ||
                    CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
            } else if (([name isEqual:@"toolbar"] && ([key isEqual:@"hidden"] || [key isEqual:@"logoHidden"] || [key isEqual:@"idle"])) ||
                       ([name isEqual:@"return"] && [key isEqual:@"enabled"])) {
                if (value != (__bridge id)kCFBooleanTrue) return NO;
            } else {
                if (!colorFields) colorFields = [name isEqual:@"panel"] ? @[@"lightStroke",@"darkStroke"] :
                    [name isEqual:@"toolbar"] ? @[@"lightFill",@"darkFill",@"lightInk",@"darkInk"] :
                    [name isEqual:@"return"] ? @[@"lightEmpty",@"darkEmpty",@"lightActive",@"darkActive"] :
                    @[@"lightFill",@"darkFill",@"lightInk",@"darkInk",@"lightFocus",@"darkFocus",@"lightAccent",@"darkAccent",
                      @"lightSelected",@"darkSelected",@"lightPending",@"darkPending"];
                if (![colorFields containsObject:key] || !WTValidColorComponents(value)) return NO;
            }
        }
    }
    return YES;
}

BOOL WTValidTopGapLimit(id value) {
    return WTSkinNumber(value, 0, 17) && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID();
}

static NSDictionary *WTLocalRegionFields(void) {
    return @{@"panel":@[@"extraTopBandLimit",@"extraTopBandHeight"], @"toolbar":@[@"idle"]};
}

NSDictionary *WTVisualRegions(id regions) {
    if (!WTValidSkinRegions(regions)) return nil;
    NSMutableDictionary *visual = [regions mutableCopy];
    NSDictionary *fields = WTLocalRegionFields();
    for (NSString *region in fields) {
        NSMutableDictionary *spec = [visual[region] mutableCopy];
        [spec removeObjectsForKeys:fields[region]];
        visual[region] = spec.count ? [spec copy] : nil;
    }
    return [visual copy];
}

NSDictionary *WTRegionsKeepingLocalBehavior(NSDictionary *visual, NSDictionary *local) {
    NSDictionary *appearance = WTVisualRegions(visual);
    if (!appearance) return nil;
    NSMutableDictionary *next = [appearance mutableCopy];
    if (!WTValidSkinRegions(local)) local = @{};
    NSDictionary *fields = WTLocalRegionFields();
    for (NSString *region in fields) {
        NSMutableDictionary *spec = [next[region] mutableCopy] ?: [NSMutableDictionary new];
        for (NSString *field in fields[region]) spec[field] = local[region][field];
        next[region] = spec.count ? [spec copy] : nil;
    }
    return [next copy];
}

BOOL WTMigrateSkinRegionStyle(NSMutableDictionary *style) {
    NSDictionary *visual = WTVisualRegions(style[WTSkinRegions] ?: @{});
    if (!visual) return NO;
    style[WTSkinRegions] = visual;
    return YES;
}

static BOOL WTIdleMetricInRange(id value, double minimum, double maximum) {
    if (!value) return YES; // Older themes inherit the aligned position and default size.
    if (![value isKindOfClass:NSNumber.class]) return NO;
    double points = [value doubleValue];
    return isfinite(points) && points >= minimum && points <= maximum;
}

BOOL WTValidIdleToolsMetrics(NSDictionary *metrics) {
    return WTIdleMetricInRange(metrics[@"idleTools.iconSize"], 8, 36) &&
           WTIdleMetricInRange(metrics[@"idleTools.shiftX"], -WTIdleOffsetLimit, WTIdleOffsetLimit) &&
           WTIdleMetricInRange(metrics[@"idleTools.shiftY"], -WTIdleOffsetLimit, WTIdleOffsetLimit);
}

BOOL WTValidKeyCapScale(id value) {
    if (![value isKindOfClass:NSNumber.class]) return NO;
    double scale = [value doubleValue];
    return isfinite(scale) && scale >= 50 && scale <= 150 && floor(scale) == scale;
}

BOOL WTKeyCapSizingActive(NSDictionary *settings) {
    if ([settings[WTKeyCapOverrides] count]) return YES;
    NSString * const __unsafe_unretained fields[] = { WTLetterKeyCapScale, WTFunctionKeyCapScale, WTSpaceKeyCapScale, WTKeyCapScale };
    for (NSUInteger i = 0; i < sizeof(fields) / sizeof(*fields); i++) {
        NSNumber *value = settings[fields[i]];
        if (WTValidKeyCapScale(value) && value.integerValue != 100) return YES;
    }
    return NO;
}

BOOL WTValidKeyCapOverrides(id value) {
    if (![value isKindOfClass:NSDictionary.class] || [value count] > 48) return NO;
    for (NSString *panel in value) {
        NSDictionary *keys = value[panel];
        if (![panel isKindOfClass:NSString.class] || !panel.length || panel.length > 32 ||
            [panel rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound ||
            ![keys isKindOfClass:NSDictionary.class] || !keys.count || keys.count > 96) return NO;
        for (NSString *key in keys) {
            if (![key isKindOfClass:NSString.class] || !key.length || key.length > 96 ||
                !WTResourceKeyID(key) || !WTValidKeyCapScale(keys[key])) return NO;
        }
    }
    return YES;
}

BOOL WTMigrateKeyCapStyle(NSMutableDictionary *style) {
    id legacy = style[WTKeyCapScale];
    if (legacy && !WTValidKeyCapScale(legacy)) return NO;
    for (NSString *field in @[WTLetterKeyCapScale, WTFunctionKeyCapScale, WTSpaceKeyCapScale]) {
        if (style[field] && !WTValidKeyCapScale(style[field])) return NO;
        if (!style[field]) style[field] = legacy ?: @100;
    }
    [style removeObjectForKey:WTKeyCapScale];
    if (!style[WTKeyCapOverrides]) style[WTKeyCapOverrides] = @{};
    return WTValidKeyCapOverrides(style[WTKeyCapOverrides]);
}

NSString *WTKeyCapGroupForKey(NSString *panel, NSString *key) {
    NSString *slot = WTPanelFunctionSlot(panel, key);
    if ([slot isEqual:@"space"]) return WTSpaceKeyCapScale;
    return (!slot || [slot isEqual:@"comma"] || [slot isEqual:@"at"]) ? WTLetterKeyCapScale : WTFunctionKeyCapScale;
}

NSInteger WTKeyCapScaleForKey(NSDictionary *settings, NSString *panel, NSString *key, NSArray<NSString *> *liveKeys) {
    NSDictionary *entries = panel.length ? settings[WTKeyCapOverrides][panel] : nil;
    NSNumber *scale = key.length ? entries[key] : nil;
    if (!scale && entries.count && key.length && liveKeys.count) scale = WTLocalKeyValue(entries, key, liveKeys);
    if (WTValidKeyCapScale(scale)) return scale.integerValue;
    scale = settings[WTKeyCapGroupForKey(panel, key)];
    if (WTValidKeyCapScale(scale)) return scale.integerValue;
    scale = settings[WTKeyCapScale];
    return WTValidKeyCapScale(scale) ? scale.integerValue : 100;
}

NSDictionary *WTKeyCapOverridesEditing(NSDictionary *overrides, NSString *panel, NSArray<NSString *> *liveKeys, NSArray<NSString *> *selectedKeys, NSNumber *scale) {
    if (!panel.length || !selectedKeys.count || !liveKeys.count || (scale && !WTValidKeyCapScale(scale))) return overrides ?: @{};
    NSMutableDictionary *next = [overrides mutableCopy] ?: [NSMutableDictionary new];
    NSMutableDictionary *entries = [next[panel] mutableCopy] ?: [NSMutableDictionary new];
    NSSet *selected = [NSSet setWithArray:selectedKeys];
    for (NSString *stored in entries.allKeys) {
        NSString *local = WTLiveKey(stored, liveKeys);
        if (local && [selected containsObject:local]) [entries removeObjectForKey:stored];
    }
    if (scale) for (NSString *key in selectedKeys)
        if ([liveKeys containsObject:key]) entries[key] = @(scale.integerValue);
    next[panel] = entries.count ? [entries copy] : nil;
    return WTValidKeyCapOverrides(next) ? [next copy] : overrides ?: @{};
}

NSArray<NSString *> *WTStarterWords(void) {
    // The first ten retain their familiar order. Formerly expanded words now
    // live in the same horizontal scroll lane as the starter row.
    static NSArray *words; static dispatch_once_t once;
    dispatch_once(&once, ^{
        words = @[@"我", @"你", @"在", @"这", @"不", @"是", @"一", @"好", @"他", @"那",
                  @"的", @"了", @"有", @"吗", @"来", @"去", @"也", @"想", @"要", @"会", @"没"];
    });
    return words;
}

NSArray<NSString *> *WTClickGroups(void) {
    static NSArray *groups;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ groups = @[@"typing", @"space", @"delete", @"return", @"function"]; });
    return groups;
}

NSString *WTClickGroupForKey(NSString *key) {
    if (!key.length) return nil;
    NSString *slot = WTKeyFunctionSlot(key);
    if (!slot || [slot isEqual:@"comma"] || [slot isEqual:@"at"]) return @"typing";
    if ([slot isEqual:@"space"] || [slot isEqual:@"delete"] || [slot isEqual:@"return"]) return slot;
    return @"function";
}

static BOOL WTValidClickGroups(NSDictionary *groups) {
    if (![groups isKindOfClass:NSDictionary.class] || groups.count > WTClickGroups().count) return NO;
    for (NSString *group in groups) {
        NSDictionary *asset = groups[group];
        if (![WTClickGroups() containsObject:group] || ![asset isKindOfClass:NSDictionary.class]) return NO;
        NSString *file = asset[@"file"];
        if (![file isKindOfClass:NSString.class] || file.length != 40 ||
            ![@[@"aif", @"wav", @"caf"] containsObject:file.pathExtension] ||
            ![[NSUUID alloc] initWithUUIDString:file.stringByDeletingPathExtension]) return NO;
        for (NSString *field in asset)
            if (![@[@"name",@"file",@"postScript"] containsObject:field] || ![asset[field] isKindOfClass:NSString.class] ||
                [asset[field] length] > 512) return NO;
    }
    return YES;
}

static BOOL WTValidAmbient(NSDictionary *modes) {
    if (![modes isKindOfClass:NSDictionary.class] || modes.count > 2) return NO;
    for (NSString *mode in modes) {
        NSDictionary *item = modes[mode];
        if (![@[@"light",@"dark"] containsObject:mode] || ![item isKindOfClass:NSDictionary.class] ||
            item.count != 6 || ![@[@"none",@"drift",@"pulse"] containsObject:item[@"flow"]] ||
            ![@[@"none",@"snow",@"stars",@"dust"] containsObject:item[@"particles"]] ||
            ([item[@"flow"] isEqual:@"none"] && [item[@"particles"] isEqual:@"none"]) ||
            !WTValidColorComponents(item[@"color"])) return NO;
        for (NSString *field in @[@"speed",@"strength",@"density"]) {
            id value = item[field];
            if (!WTSkinNumber(value, [field isEqual:@"speed"] ? .25 : .05, [field isEqual:@"speed"] ? 2 : 1) ||
                CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
        }
    }
    return YES;
}

static BOOL WTValidSkinGlass(id glass) {
    if (![glass isKindOfClass:NSDictionary.class] || [glass count] > 3) return NO;
    for (NSString *key in glass) {
        if (![@[@"panel", @"keys", @"function"] containsObject:key] ||
            !([glass[key] isEqual:@1] || [glass[key] isEqual:@2])) return NO;
    }
    return YES;
}

BOOL WTValidSkinMotion(id motion) {
    if (![motion isKindOfClass:NSDictionary.class]) return NO;
    if (![motion count]) return YES;
    return [motion count] == 5 &&
           [@[@"none", @"shrink", @"spring", @"lift"] containsObject:motion[@"press"]] &&
           [@[@"none", @"ripple", @"flash", @"rays"] containsObject:motion[@"effect"]] &&
           (![motion[@"press"] isEqual:@"none"] || ![motion[@"effect"] isEqual:@"none"]) &&
           WTSkinNumber(motion[@"strength"], .1, 1) && WTSkinNumber(motion[@"duration"], 100, 500) &&
           WTValidColorComponents(motion[@"color"]);
}

static BOOL WTValidSkinPNG(NSString *file) {
    return [file isKindOfClass:NSString.class] && file.length == 40 && [file hasSuffix:@".png"] &&
           [[NSUUID alloc] initWithUUIDString:file.stringByDeletingPathExtension] != nil;
}

// Bottom to top. Positions are fractions of the panel, independent of screen resolution.
static BOOL WTValidLayerGroup(NSString *slot, NSArray *layers) {
    if (![slot isKindOfClass:NSString.class] || slot.length > 24 ||
        ![layers isKindOfClass:NSArray.class] || !layers.count || layers.count > WTSkinLayerLimit) return NO;
    NSArray<NSString *> *parts = [slot componentsSeparatedByString:@"."];
    if (parts.count != 2 || !parts.firstObject.length ||
        [parts.firstObject rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound ||
        ![@[@"light", @"dark"] containsObject:parts.lastObject]) return NO;
    for (NSDictionary *item in layers) {
        if (![item isKindOfClass:NSDictionary.class] || !WTSkinNumber(item[@"x"], 0, 1) ||
            !WTSkinNumber(item[@"y"], 0, 1) || !WTSkinNumber(item[@"size"], .04, 1.5) ||
            !WTSkinNumber(item[@"angle"], -180, 180) || !WTSkinNumber(item[@"opacity"], 0, 1)) return NO;
        if (item[@"file"]) {
            if (item.count != 6 || !WTValidSkinPNG(item[@"file"])) return NO;
        } else if (item.count != 7 || !WTValidCaption(item[@"text"]) ||
                   ![item[@"text"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length ||
                   !WTValidColorComponents(item[@"color"])) return NO;
    }
    return YES;
}

static BOOL WTValidSurfaceSlot(NSString *slot) {
    if (![slot isKindOfClass:NSString.class] || slot.length > 256) return NO;
    if (![slot isEqual:@"light.background"] && ![slot isEqual:@"dark.background"]) {
        NSArray *parts = [slot componentsSeparatedByString:@"."];
        if (parts.count < 5 || ![parts[0] isEqual:@"key"] || ![parts[1] length] ||
            [parts[1] rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound ||
            (parts.count == 5 && ![parts[2] length]) ||
            ![@[@"dark", @"light"] containsObject:parts[parts.count-2]] ||
            ![@[@"fill", @"pressed"] containsObject:parts.lastObject]) return NO;
    }
    return YES;
}

BOOL WTValidLegendText(id value) {
    if (!WTValidCaption(value) ||
        ![[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length]) return NO;
    NSString *text = value;
    NSUInteger count = 0;
    for (NSUInteger offset = 0; offset < text.length; ) {
        if (++count > 16) return NO;
        NSRange range = [text rangeOfComposedCharacterSequenceAtIndex:offset];
        if ([NSCharacterSet.controlCharacterSet characterIsMember:[text characterAtIndex:offset]]) return NO;
        offset = NSMaxRange(range);
    }
    return YES;
}

static BOOL WTValidLegend(NSDictionary *legend) {
    if (![legend isKindOfClass:NSDictionary.class] || !legend.count || legend.count > 3) return NO;
    for (NSString *role in legend) {
        if (![@[@"main", @"hint", @"extra"] containsObject:role]) return NO;
        NSDictionary *part = legend[role];
        if (![part isKindOfClass:NSDictionary.class] || !part.count || part.count > 9) return NO;
        for (NSString *field in part) {
            id value = part[field];
            if ([field isEqual:@"text"]) { if (!WTValidLegendText(value)) return NO; }
            else if ([field isEqual:@"hidden"]) { if (![value isEqual:@YES]) return NO; }
            else if ([field isEqual:@"x"] || [field isEqual:@"y"]) { if (!WTSkinNumber(value, 0, 100)) return NO; }
            else if ([field isEqual:@"size"]) { if (!WTSkinNumber(value, 5, 36)) return NO; }
            else if ([field isEqual:@"light"] || [field isEqual:@"dark"]) { if (!WTValidColorComponents(value)) return NO; }
            else if ([field isEqual:@"font"]) {
                if (![@[@"system", @"rounded", @"mono", @"bold", @"heavy"] containsObject:value]) return NO;
            } else if ([field isEqual:@"case"]) {
                if (![@[@"upper", @"lower"] containsObject:value]) return NO;
            } else return NO;
        }
    }
    return YES;
}

static NSDictionary *WTValidatedLegends(NSDictionary *panels) {
    if (![panels isKindOfClass:NSDictionary.class] || panels.count > 48) return @{};
    NSMutableDictionary *result = [NSMutableDictionary new];
    for (NSString *panel in panels) {
        NSDictionary *entries = panels[panel];
        if (![panel isKindOfClass:NSString.class] || !panel.length || panel.length > 32 ||
            [panel rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound ||
            ![entries isKindOfClass:NSDictionary.class] || entries.count > 96) continue;
        NSMutableDictionary *valid = [NSMutableDictionary new];
        for (NSString *key in entries) {
            if (![key isKindOfClass:NSString.class] || !key.length || key.length > 96 || !WTResourceKeyID(key)) continue;
            if (WTValidLegend(entries[key])) valid[key] = entries[key];
        }
        if (valid.count) result[panel] = [valid copy];
    }
    return [result copy];
}

static BOOL WTValidMaterial(NSString *slot, NSDictionary *item) {
    if (!WTValidSurfaceSlot(slot) || ![item isKindOfClass:NSDictionary.class] || !item.count || item.count > 4) return NO;
    for (NSString *name in item) {
        NSDictionary *part = item[name];
        if (![part isKindOfClass:NSDictionary.class] || !WTValidColorComponents(part[@"color"])) return NO;
        if ([name isEqual:@"shade"]) {
            if (part.count != 3 || !WTSkinNumber(part[@"size"], .5, 12) || !WTSkinNumber(part[@"y"], -8, 8)) return NO;
        } else {
            if (part.count != 2) return NO;
            if ([name isEqual:@"stroke"]) { if (!WTSkinNumber(part[@"size"], .25, 4)) return NO; }
            else if ([name isEqual:@"light"]) { if (!WTSkinNumber(part[@"size"], 5, 100)) return NO; }
            else if ([name isEqual:@"lines"]) { if (!WTSkinNumber(part[@"size"], 2, 24)) return NO; }
            else return NO;
        }
    }
    return YES;
}

static BOOL WTValidSurface(NSString *slot, NSDictionary *item) {
    if (!WTValidSurfaceSlot(slot) || ![item isKindOfClass:NSDictionary.class]) return NO;
    if ([item[@"mode"] isEqual:@"tile"]) {
        if (item.count != 5 || !item[@"file"] || !WTSkinNumber(item[@"tileWidth"], 4, 128)) return NO;
    } else if (item.count != 4) return NO;
    NSNumber *opacity = item[@"opacity"];
    if (![opacity isKindOfClass:NSNumber.class] || !isfinite(opacity.doubleValue) ||
        opacity.doubleValue < 0 || opacity.doubleValue > 1) return NO;
    NSString *file = item[@"file"];
    if (file) {
        NSNumber *inset = item[@"inset"];
        return WTValidSkinPNG(file) &&
               [@[@"cover", @"fit", @"stretch", @"slice", @"tile"] containsObject:item[@"mode"]] &&
               [inset isKindOfClass:NSNumber.class] && isfinite(inset.doubleValue) &&
               inset.doubleValue >= 0 && inset.doubleValue <= 49;
    }
    return WTValidColorComponents(item[@"from"]) && WTValidColorComponents(item[@"to"]) &&
           [@[@0, @45, @90, @135, @180, @225, @270, @315] containsObject:item[@"angle"]];
}

NSDictionary *WTValidatedSettings(NSDictionary *saved) {
    NSMutableDictionary *valid = [WTDefaults() mutableCopy];
    if (WTValidSkinGlass(saved[WTSkinGlass])) valid[WTSkinGlass] = [saved[WTSkinGlass] copy];
    if (WTValidSkinMotion(saved[WTSkinMotion])) valid[WTSkinMotion] = [saved[WTSkinMotion] copy];
    NSDictionary *groups = saved[WTSkinLayers];
    if ([groups isKindOfClass:NSDictionary.class] && groups.count <= 64) {
        NSMutableDictionary *checked = [NSMutableDictionary new];
        for (NSString *slot in groups)
            if (WTValidLayerGroup(slot, groups[slot])) checked[slot] = groups[slot];
        valid[WTSkinLayers] = [checked copy];
    }
    if (WTValidAmbient(saved[WTSkinAmbient])) valid[WTSkinAmbient] = [saved[WTSkinAmbient] copy];
    if (WTValidClickGroups(saved[WTAudioGroups])) valid[WTAudioGroups] = [saved[WTAudioGroups] copy];
    valid[WTSkinRegions] = WTValidSkinRegions(saved[WTSkinRegions]) ? [saved[WTSkinRegions] copy] : @{};
    valid[WTSkinLegends] = WTValidatedLegends(saved[WTSkinLegends]);
    NSDictionary *materials = saved[WTSkinMaterials];
    if ([materials isKindOfClass:NSDictionary.class] && materials.count <= 4096) {
        NSMutableDictionary *checked = [NSMutableDictionary new];
        for (NSString *slot in materials)
            if (WTValidMaterial(slot, materials[slot])) checked[slot] = materials[slot];
        valid[WTSkinMaterials] = [checked copy];
    }
    NSDictionary *surfaces = saved[WTSkinSurfaces];
    if ([surfaces isKindOfClass:NSDictionary.class] && surfaces.count <= 4096) {
        NSMutableDictionary *items = [NSMutableDictionary new];
        for (NSString *slot in surfaces)
            if (WTValidSurface(slot, surfaces[slot])) items[slot] = surfaces[slot];
        valid[WTSkinSurfaces] = [items copy];
    }
    valid[WTKeyRemovals] = WTValidatedRemovals(saved[WTKeyRemovals]);
    valid[WTKeyHitAreas] = WTValidatedHitAreas(saved[WTKeyHitAreas]);
    valid[WTKeyLayouts] = WTValidatedKeyLayouts(saved[WTKeyLayouts]);
    valid[WTKeyReplacementText] = WTValidatedKeyReplacementText(saved[WTKeyReplacementText]);
    valid[WTLinkedKeyLayouts] = WTValidatedLinkedKeyLayouts(saved[WTLinkedKeyLayouts]);
    valid[WTKeyAppearance] = WTValidatedKeyAppearance(saved[WTKeyAppearance]);
    valid[WTKeySwaps] = WTValidatedKeySwaps(saved[WTKeySwaps]);
    valid[WTGlobalKeyShadow] = WTValidatedShadow(saved[WTGlobalKeyShadow]);
    for (NSString *key in @[WTKeyColorMode, WTKeyShadowMode, WTExpandClipboard, WTIdleToolsVisible, WTIdleToolsFollowIcon]) {
        if ([saved[key] isEqual:@YES] || [saved[key] isEqual:@NO]) valid[key] = saved[key];
    }
    for (NSString *key in @[WTIdleToolsTapAction, WTIdleToolsSwipeAction]) {
        if (WTValidIdleShortcutAction(saved[key])) valid[key] = saved[key];
    }
    NSDictionary *maximum = @{WTEnabled:@1, WTPalette:@(WTPaletteMatte), WTRadius:@14, WTGap:@3, WTFont:@2,
                              WTAutoReload:@1, WTLiveApply:@1, WTReturnMode:@(WTReturnCustomImage), WTCandidateBackgroundVisible:@1, WTToolbarBackgroundVisible:@1};
    for (NSString *key in maximum) {
        NSNumber *number = saved[key];
        if ([number isKindOfClass:NSNumber.class] && isfinite(number.doubleValue) &&
            number.doubleValue >= 0 && number.doubleValue <= [maximum[key] doubleValue]) {
            valid[key] = number;
        }
    }
    NSNumber *legacyScale = WTValidKeyCapScale(saved[WTKeyCapScale]) ? saved[WTKeyCapScale] : @100;
    for (NSString *field in @[WTLetterKeyCapScale, WTFunctionKeyCapScale, WTSpaceKeyCapScale]) {
        NSNumber *scale = WTValidKeyCapScale(saved[field]) ? saved[field] : legacyScale;
        valid[field] = @(scale.integerValue);
    }
    if (WTValidKeyCapOverrides(saved[WTKeyCapOverrides])) valid[WTKeyCapOverrides] = [saved[WTKeyCapOverrides] copy];
    for (NSString *key in @[WTCustomColors, WTFontAsset, WTIconAssets, WTAudioAsset, @"elementMetrics", WTReturnStatesKey, WTLogoKey, WTSpaceKey, @"colorHistory"]) {
        if ([saved[key] isKindOfClass:NSDictionary.class]) valid[key] = saved[key];
    }
    if (!WTValidIdleToolsMetrics(valid[@"elementMetrics"])) {
        NSMutableDictionary *metrics = [valid[@"elementMetrics"] mutableCopy];
        for (NSString *key in @[@"idleTools.iconSize", @"idleTools.shiftX", @"idleTools.shiftY"])
            if (metrics[key] && !WTValidIdleToolsMetrics(@{key:metrics[key]})) [metrics removeObjectForKey:key];
        valid[@"elementMetrics"] = [metrics copy];
    }
    WTRewriteCaptionFontReferences(valid, ^NSString *(__unused NSString *styleKey, NSString *filename) {
        return filename;
    });
    WTSetLogoSystemFont(valid, WTLogoUsesSystemFont(valid[WTLogoKey]));
    for (NSString *key in @[@"favoriteColors", WTFontLibrary, WTAudioLibrary]) {
        if ([saved[key] isKindOfClass:NSArray.class]) valid[key] = saved[key];
    }
    NSString *returnText = saved[WTReturnText];
    if (WTValidCaption(returnText)) {
        valid[WTReturnText] = returnText;
    }
    NSString *revision = saved[WTRevision];
    if ([revision isKindOfClass:NSString.class] && [[NSUUID alloc] initWithUUIDString:revision]) {
        valid[WTRevision] = revision;
    }
    return [valid copy];
}

BOOL WTValidCaption(id text) {
    return [text isKindOfClass:NSString.class] && [text length] > 0 && [text length] <= 64 &&
           [(NSString *)text rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location == NSNotFound;
}

BOOL WTValidColorComponents(id value) {
    if (![value isKindOfClass:NSArray.class] || [value count] != 4) return NO;
    for (id component in value) {
        if (![component isKindOfClass:NSNumber.class]) return NO;
        double number = [component doubleValue];
        if (!isfinite(number) || number < 0 || number > 1) return NO;
    }
    return YES;
}
