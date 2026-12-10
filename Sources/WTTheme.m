#import "WTTheme.h"
#import "WTAppGroupResolver.h"
#import "WTTarget.h"
#import "WTKeyLayout.h"
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <math.h>
#import <notify.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <uuid/uuid.h>

NSString *const WTVersion = @"0.3.12";
NSString *const WTEnabled = @"enabled";
NSString *const WTPalette = @"palette";
NSString *const WTRadius = @"radius";
NSString *const WTGap = @"gap";
NSString *const WTFont = @"font";
NSString *const WTIcons = @"icons";
NSString *const WTAutoReload = @"autoReload";
NSString *const WTCustomColors = @"customColors";
NSString *const WTFontAsset = @"fontAsset";
NSString *const WTIconAssets = @"iconAssets";
NSString *const WTAudioAsset = @"audioAsset";
NSString *const WTReturnMode = @"returnMode";
NSString *const WTReturnText = @"returnText";
NSString *const WTReturnStatesKey = @"returnStates";
NSString *const WTLogoKey = @"logoStyle";
NSString *const WTCandidateBackgroundVisible = @"candidateVisible";
NSString *const WTToolbarBackgroundVisible = @"toolbarBackgroundVisible";
NSString *const WTSpaceKey = @"spaceStyle";
NSString *const WTFontLibrary = @"fontLibrary";
NSString *const WTAudioLibrary = @"audioLibrary";
NSString *const WTRevision = @"revision";
NSString *const WTLiveApply = @"applyWhileVisible";

NSString *WTReloadNotificationName(void) {
    NSString *group = WTResolvedAppGroup();
    return group ? [@"com.wetype-theme.appearance.reload." stringByAppendingString:group] : nil;
}

NSString *WTPreviewNotificationName(void) {
    NSString *group = WTResolvedAppGroup();
    return group ? [@"com.wetype-theme.preview.open." stringByAppendingString:group] : nil;
}

NSString *WTAcknowledgementName(NSString *revision) {
    return [WTReloadNotificationName() stringByAppendingFormat:@".applied.%@", revision];
}

NSDictionary *WTDefaults(void) {
    return @{WTEnabled:@NO, WTPalette:@(WTPaletteOriginal), WTRadius:@9, WTGap:@0, WTFont:@0, WTIcons:@0,
             WTAutoReload:@YES, WTCustomColors:@{}, WTFontAsset:@{}, WTIconAssets:@{}, WTAudioAsset:@{}, WTReturnMode:@(WTReturnOriginal), WTReturnText:@"", @"elementMetrics":@{}, WTReturnStatesKey:@{}, WTLogoKey:@{}, WTCandidateBackgroundVisible:@YES, WTToolbarBackgroundVisible:@YES, WTSpaceKey:@{}, WTFontLibrary:@[], WTAudioLibrary:@[], @"colorHistory":@{}, @"favoriteColors":@[], WTKeyLayouts:@{}, WTKeyReplacementText:@{}, WTLinkedKeyLayouts:@{}, WTKeyAppearance:@{},
             WTKeySwaps:@[], WTKeyColorMode:@YES, WTKeyShadowMode:@YES, WTGlobalKeyShadow:@{}};
}

NSURL *WTContainerURL(void) {
    NSString *group = WTResolvedAppGroup();
    return group ? [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group] : nil;
}

NSURL *WTSettingsURL(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeTheme-v1.plist" isDirectory:NO];
}

uint32_t WTRequestReload(void) {
    NSString *name = WTReloadNotificationName();
    return name ? notify_post(name.UTF8String) : NOTIFY_STATUS_INVALID_NAME;
}

static NSURL *WTPreviewRequestURL(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeTheme-Preview.plist"];
}

void WTRequestKeyboardPreview(void) {
    NSURL *url = WTPreviewRequestURL();
    if (!url) return;
    NSDictionary *request = @{@"time":@(NSProcessInfo.processInfo.systemUptime), @"id":NSUUID.UUID.UUIDString,
                              @"host":NSBundle.mainBundle.bundleIdentifier ?: @""};
    if ([request writeToURL:url atomically:YES])
        notify_post(WTPreviewNotificationName().UTF8String);
}

BOOL WTConsumePreviewRequest(NSString *hostBundleID) {
    static NSString *last;
    NSURL *url = WTPreviewRequestURL();
    if (!url) return NO;
    NSDictionary *request = [NSDictionary dictionaryWithContentsOfURL:url];
    NSString *token = request[@"id"];
    NSNumber *start = request[@"time"];
    if (hostBundleID.length && ![hostBundleID isEqual:request[@"host"]]) return NO;
    if (![token isKindOfClass:NSString.class] || [last isEqual:token] || ![start isKindOfClass:NSNumber.class]) return NO;
    NSTimeInterval age = NSProcessInfo.processInfo.systemUptime - start.doubleValue;
    if (age < 0 || age > 3) return NO;
    last = [token copy];
    return YES;
}

BOOL WTStoreAvailable(void) {
    return WTSettingsURL() != nil;
}

NSDictionary *WTReadSettings(void) {
    return WTReadSettingsWithStatus(NULL);
}

NSDictionary *WTReadSettingsWithStatus(NSString **status) {
    NSURL *url = WTSettingsURL();
    if (!url) {
        if (status) *status = WTResolvedAppGroup() ? @"shared_group_unavailable" : WTAppGroupResolutionStatus();
        return WTDefaults();
    }
    NSError *error = nil;
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:&error];
    if (!data) {
        if (status) *status = [NSString stringWithFormat:@"read_failed %@:%ld",
                               error.domain, (long)error.code];
        return WTDefaults();
    }
    id saved = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable
                                                           format:NULL error:NULL];
    if (![saved isKindOfClass:NSDictionary.class]) {
        if (status) *status = @"invalid_plist";
        return WTDefaults();
    }
    if (status) *status = @"ok";
    return WTValidatedSettings(saved);
}

NSDictionary *WTValidatedSettings(NSDictionary *saved) {
    NSMutableDictionary *valid = [WTDefaults() mutableCopy];
    valid[WTKeyLayouts] = WTValidatedKeyLayouts(saved[WTKeyLayouts]);
    valid[WTKeyReplacementText] = WTValidatedKeyReplacementText(saved[WTKeyReplacementText]);
    valid[WTLinkedKeyLayouts] = WTValidatedLinkedKeyLayouts(saved[WTLinkedKeyLayouts]);
    valid[WTKeyAppearance] = WTValidatedKeyAppearance(saved[WTKeyAppearance]);
    valid[WTKeySwaps] = WTValidatedKeySwaps(saved[WTKeySwaps]);
    valid[WTGlobalKeyShadow] = WTValidatedShadow(saved[WTGlobalKeyShadow]);
    for (NSString *key in @[WTKeyColorMode, WTKeyShadowMode]) {
        if ([saved[key] isEqual:@YES] || [saved[key] isEqual:@NO]) valid[key] = saved[key];
    }
    NSDictionary *maximum = @{WTEnabled:@1, WTPalette:@(WTPaletteMatte), WTRadius:@14, WTGap:@3, WTFont:@2,
                              WTIcons:@1, WTAutoReload:@1, WTLiveApply:@1, WTReturnMode:@(WTReturnCustomImage), WTCandidateBackgroundVisible:@1, WTToolbarBackgroundVisible:@1};
    for (NSString *key in maximum) {
        NSNumber *number = saved[key];
        if ([number isKindOfClass:NSNumber.class] && isfinite(number.doubleValue) &&
            number.doubleValue >= 0 && number.doubleValue <= [maximum[key] doubleValue]) {
            valid[key] = number;
        }
    }
    for (NSString *key in @[WTCustomColors, WTFontAsset, WTIconAssets, WTAudioAsset, @"elementMetrics", WTReturnStatesKey, WTLogoKey, WTSpaceKey, @"colorHistory"]) {
        if ([saved[key] isKindOfClass:NSDictionary.class]) valid[key] = saved[key];
    }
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

BOOL WTSaveSettings(NSDictionary *settings, NSError **error) {
    NSURL *url = WTSettingsURL();
    if (!url) {
        if (error) *error = [NSError errorWithDomain:@"WeTypeTheme" code:1 userInfo:@{
            NSLocalizedDescriptionKey: @"签名未提供可用的共享容器。"
        }];
        return NO;
    }
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:settings
                          format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    return data && [data writeToURL:url options:NSDataWritingAtomic error:error];
}

static UIColor *WTColor(unsigned int rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0
                           green:((rgb >> 8) & 255) / 255.0
                            blue:(rgb & 255) / 255.0 alpha:1];
}

UIColor *WTColorFromComponents(id value) {
    if ([value isKindOfClass:NSArray.class] && [value count] == 4) {
        NSArray *rgba = value;
        BOOL valid = YES;
        for (id component in rgba) {
            if (![component isKindOfClass:NSNumber.class] || [component doubleValue] < 0 ||
                [component doubleValue] > 1 || !isfinite([component doubleValue])) valid = NO;
        }
        if (valid) return [UIColor colorWithRed:[rgba[0] doubleValue] green:[rgba[1] doubleValue]
                                          blue:[rgba[2] doubleValue] alpha:[rgba[3] doubleValue]];
    }
    return nil;
}

NSString *WTElementColorKey(BOOL dark, NSString *element, NSString *role) {
    return [NSString stringWithFormat:@"%@.element.%@.%@", dark ? @"dark" : @"light", element, role];
}

UIColor *WTElementColor(NSDictionary *settings, BOOL dark, NSString *element, NSString *role) {
    return element ? WTColorFromComponents(settings[WTCustomColors][WTElementColorKey(dark, element, role)]) : nil;
}

NSInteger WTMetricMinimum(NSString *metric) {
    if ([metric isEqual:@"offsetX"]) return -180;
    if ([metric isEqual:@"offsetY"]) return -30;
    if ([metric isEqual:@"size"]) return 16;
    if ([metric isEqual:@"iconSize"] || [metric isEqual:@"textSize"]) return 8;
    if ([metric isEqual:@"width"]) return 100;
    if ([metric isEqual:@"height"]) return 20;
    if ([metric hasPrefix:@"background"]) return 12;
    return 0;
}

NSInteger WTMetricMaximum(NSString *metric) {
    if ([metric isEqual:@"offsetX"]) return 180;
    if ([metric isEqual:@"offsetY"] || [metric isEqual:@"gap"]) return 30;
    if ([metric isEqual:@"size"]) return 44;
    if ([metric isEqual:@"iconSize"]) return 36;
    if ([metric isEqual:@"textSize"]) return 34;
    if ([metric isEqual:@"width"]) return 700;
    if ([metric isEqual:@"height"] || [metric isEqual:@"backgroundHeight"]) return 64;
    if ([metric isEqual:@"backgroundWidth"]) return 320;
    return 32;
}

NSNumber *WTElementMetric(NSDictionary *settings, NSString *element, NSString *metric) {
    NSString *key = [NSString stringWithFormat:@"%@.%@", element, metric];
    id number = settings[@"elementMetrics"][key];
    if (![number isKindOfClass:NSNumber.class]) return nil;
    double value = [number doubleValue];
    return isfinite(value) && value >= WTMetricMinimum(metric) && value <= WTMetricMaximum(metric) ? number : nil;
}

BOOL WTValidCaption(id text) {
    return [text isKindOfClass:NSString.class] && [text length] > 0 && [text length] <= 64 &&
           [(NSString *)text rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location == NSNotFound;
}

NSArray<NSArray<NSString *> *> *WTReturnStates(void) {
    return @[@[@"newline", @"换行", @"換行", @"Return", @"↵"],
             @[@"done", @"完成", @"Done"], @[@"confirm", @"确定", @"確定", @"确认", @"確認", @"OK", @"Confirm"],
             @[@"send", @"发送", @"發送", @"Send"], @[@"search", @"搜索", @"搜尋", @"Search"],
             @[@"go", @"前往", @"Go"], @[@"next", @"下一项", @"下一項", @"Next"],
             @[@"join", @"加入", @"Join"], @[@"continue", @"继续", @"繼續", @"Continue"],
             @[@"route", @"路线", @"路線", @"Route"], @[@"emergency", @"紧急电话", @"緊急電話", @"Emergency Call"]];
}

NSString *WTReturnStateForTitle(NSString *title) {
    if (![title isKindOfClass:NSString.class]) return nil;
    for (NSArray<NSString *> *entry in WTReturnStates())
        for (NSUInteger i = 1; i < entry.count; i++)
            if ([entry[i] caseInsensitiveCompare:title] == NSOrderedSame) return entry[0];
    return nil;
}

NSDictionary *WTReturnPreferences(NSDictionary *settings, NSString *state) {
    if (!state.length) return @{};
    id entry = settings[WTReturnStatesKey][state];
    if ([entry isKindOfClass:NSDictionary.class]) return entry;
    if ([state isEqual:@"newline"] || [state isEqual:@"done"]) {
        return @{@"mode":settings[WTReturnMode] ?: @(WTReturnOriginal),
                 @"text":settings[WTReturnText] ?: @""};
    }
    return @{};
}

NSString *WTReturnIconSlot(NSDictionary *settings, NSString *state) {
    if (!state.length) return nil;
    NSString *slot = [@"return." stringByAppendingString:state];
    if (settings[WTIconAssets][slot]) return slot;
    return [state isEqual:@"newline"] || [state isEqual:@"done"] ? @"return" : slot;
}

UIColor *WTThemeColor(NSDictionary *settings, BOOL dark, NSString *role) {
    NSString *key = [NSString stringWithFormat:@"%@.%@", dark ? @"dark" : @"light", role];
    UIColor *custom = WTColorFromComponents(settings[WTCustomColors][key]);
    if (custom) return custom;
    NSInteger palette = [settings[WTPalette] integerValue];
    if (palette == WTPaletteMatte) {
        if ([role isEqualToString:@"background"]) return WTColor(dark ? 0x182430 : 0xdce7ed);
        if ([role isEqualToString:@"text"]) return WTColor(dark ? 0xe7f0f6 : 0x1e3745);
        if ([role isEqualToString:@"function"])
            return [WTColor(dark ? 0x9abbce : 0x54788b) colorWithAlphaComponent:dark ? 0.23 : 0.14];
        if ([role isEqualToString:@"pressed"])
            return WTColor(dark ? 0x557589 : 0xa9c6d4);
        return [WTColor(dark ? 0x89a6b8 : 0xffffff) colorWithAlphaComponent:dark ? 0.49 : 0.76];
    }
    if (palette == WTPaletteOriginal || [role isEqualToString:@"background"]) return nil;
    if ([role isEqualToString:@"text"]) return WTIconColor(palette, dark);
    return WTKeyColor(palette, dark, [role isEqualToString:@"function"], [role isEqualToString:@"pressed"]);
}

UIColor *WTKeyColor(NSInteger palette, BOOL dark, BOOL functionKey, BOOL pressed) {
    static const unsigned int colors[3][2][3] = {
        {{0xffffff, 0xe7ebf0, 0xcbd5e1}, {0x4a4d54, 0x383c44, 0x646973}},
        {{0xf4f8ff, 0xdce8f7, 0xc2d7f0}, {0x3b475a, 0x303b4b, 0x54677e}},
        {{0xf3f8f4, 0xdde9e0, 0xc4dacb}, {0x3c4d43, 0x303f36, 0x506957}},
    };
    NSInteger index = (palette >= 0 && palette <= 2) ? palette : 0;
    return WTColor(colors[index][dark][pressed ? 2 : functionKey ? 1 : 0]);
}

UIColor *WTIconColor(NSInteger palette, BOOL dark) {
    static const unsigned int colors[3][2] = {{0x333b48, 0xf4f5f6}, {0x203b60, 0xeaf4ff},
                                              {0x254736, 0xeaf8ed}};
    NSInteger index = (palette >= 0 && palette <= 2) ? palette : 0;
    return WTColor(colors[index][dark]);
}

UIFont *WTFontWithChoice(UIFont *font, NSInteger choice) {
    if (![font isKindOfClass:UIFont.class] || choice == 0) return font;
    UIFont *system = [UIFont systemFontOfSize:font.pointSize weight:UIFontWeightMedium];
    if (choice != 2) return system;
    UIFontDescriptor *rounded = [system.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    return rounded ? [UIFont fontWithDescriptor:rounded size:font.pointSize] : system;
}

IMP WTReplaceMethod(Class type, SEL selector, IMP replacement, char returnType, unsigned int arguments) {
    if (!type) return NULL;
    Method method = class_getInstanceMethod(type, selector);
    if (!method || method_getNumberOfArguments(method) != arguments) return NULL;
    char actual[8] = {0};
    method_getReturnType(method, actual, sizeof(actual));
    if (actual[0] != returnType) return NULL;
    if (arguments == 3) {
        char argument[8] = {0};
        method_getArgumentType(method, 2, argument, sizeof(argument));
        if (argument[0] != 'B' && argument[0] != 'c') return NULL;
    }
    IMP original = method_getImplementation(method);
    class_replaceMethod(type, selector, replacement, method_getTypeEncoding(method));
    return original;
}

id WTObject(id object, SEL selector) {
    if (![object respondsToSelector:selector]) return nil;
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method || method_getNumberOfArguments(method) != 2) return nil;
    char result[4] = {0};
    method_getReturnType(method, result, sizeof(result));
    return result[0] == '@' ? ((id (*)(id, SEL))objc_msgSend)(object, selector) : nil;
}

static NSString *WTExecutableUUID(void) {
    const struct mach_header *image = _dyld_get_image_header(0);
    if (!image || image->magic != MH_MAGIC_64 || image->filetype != MH_EXECUTE) return nil;

    const struct mach_header_64 *header = (const struct mach_header_64 *)image;
    const uint8_t *cursor = (const uint8_t *)(header + 1);
    size_t remaining = header->sizeofcmds;
    for (uint32_t index = 0; index < header->ncmds; index++) {
        if (remaining < sizeof(struct load_command)) break;
        const struct load_command *command = (const struct load_command *)cursor;
        if (command->cmdsize < sizeof(*command) || command->cmdsize > remaining) break;
        if (command->cmd == LC_UUID && command->cmdsize >= sizeof(struct uuid_command)) {
            const struct uuid_command *identifier = (const struct uuid_command *)command;
            uuid_string_t value;
            uuid_unparse_lower(identifier->uuid, value);
            return [NSString stringWithUTF8String:value];
        }
        cursor += command->cmdsize;
        remaining -= command->cmdsize;
    }
    return nil;
}

static int WTExecutableTarget(NSString *identifier) {
    if ([identifier isEqualToString:@"62ec1123-d4e8-3bb1-8492-d6401f7cb849"]) return WT_TARGET_APP;
    if ([identifier isEqualToString:@"ad7af39b-5998-3eb3-895e-0cc0d79fa87e"]) return WT_TARGET_KEYBOARD;
    if ([identifier isEqualToString:@"8f2ecea4-0504-3b85-a39e-b36d8c28d3f5"]) return WT_TARGET_SHARE;
    if ([identifier isEqualToString:@"e6f4c836-4647-34ae-990a-9571597fa862"]) return WT_TARGET_ACTION;
    if ([identifier isEqualToString:@"3b90ef0a-6eb0-3f8f-9bb9-c865b9dcd90e"]) return WT_TARGET_WIDGET;
    if ([identifier isEqualToString:@"7bc8a189-aad3-3277-bb9a-7bad2e94ddac"]) return WT_TARGET_VOICE_WIDGET;
    return -1;
}

__attribute__((constructor))
static void WTInitialize(void) {
    @autoreleasepool {
        NSString *identifier = WTExecutableUUID();
        int target = WTExecutableTarget(identifier);
        if (target < 0) {
            NSLog(@"[WeTypeTheme %@] unsupported executable UUID: %@", WTVersion, identifier ?: @"unavailable");
            return;
        }
#if WT_TARGET != WT_TARGET_UNIVERSAL
        if (target != WT_TARGET) return;
#endif

        BOOL host = target == WT_TARGET_APP;
        BOOL keyboard = target == WT_TARGET_KEYBOARD;
        BOOL transfer = target == WT_TARGET_SHARE || target == WT_TARGET_ACTION;
        BOOL installed = WTInstallAppGroupCompatibility(host || transfer);
        if (host || keyboard) WTStartDiagnostics(keyboard);
        WTLog(@"%@ shared group=%@ selection=%@ native adapter=%d", NSBundle.mainBundle.executableURL.lastPathComponent,
              WTResolvedAppGroup() ?: @"none", WTAppGroupResolutionStatus(), installed);
#if WT_BUILD_APP
        if (host) {
            WTInstallNativeDiagnostics(NO);
            WTInstallAppEntry();
        }
#endif
#if WT_BUILD_KEYBOARD
        if (keyboard) {
            WTInstallNativeDiagnostics(YES);
            WTInstallKeyboardTheme();
        }
#endif
    }
}
