#import "WTTheme.h"
#import "WTTarget.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

static __weak id WTDiagnosticsSettingsManager;
static BOOL (*WTNativeSettingsBool)(id, SEL, int);
static unsigned char (*WTNativeHapticLevel)(id, SEL);

static IMP WTInstallDiagnosticHook(Class type, SEL selector, const char *encoding, IMP replacement) {
    Method method = type ? class_getInstanceMethod(type, selector) : NULL;
    if (!method || strcmp(method_getTypeEncoding(method), encoding) != 0) return NULL;
    IMP original = method_getImplementation(method);
    class_replaceMethod(type, selector, replacement, encoding);
    return original;
}

static IMP WTDiagnosticGetter(id object, SEL selector, const char *encoding) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), selector) : NULL;
    return method && strcmp(method_getTypeEncoding(method), encoding) == 0 ? method_getImplementation(method) : NULL;
}

static NSString *WTSettingsFlagName(int key) {
    switch (key) {
        case 0x28: return @"vibration";
        case 0x3a: return @"plus";
        case 0x3b: return @"smart-spelling";
        case 0x3e: return @"spelling-correction";
        default: return @"other";
    }
}

static NSString *WTNormalizeSettingsPath(NSString *path) {
    if (![path isKindOfClass:NSString.class] || !path.isAbsolutePath) return nil;
    NSString *standard = path.stringByStandardizingPath;
    return [standard hasPrefix:@"/private/var/"] ? [standard substringFromIndex:8] : standard;
}

static NSString *WTNativeFileStatus(NSString *path) {
    NSString *standard = WTNormalizeSettingsPath(path);
    if (!standard.length) return @"scope=missing-path";
    NSString *root = WTNormalizeSettingsPath(WTContainerURL().path);
    if (!root || ![standard hasPrefix:[root stringByAppendingString:@"/"]]) return @"scope=outside-shared-group";
    NSString *tag = WTDiagnosticPathTag(standard);
    NSError *error = nil;
    NSDictionary *info = [NSFileManager.defaultManager attributesOfItemAtPath:standard error:&error];
    if (!info) return [NSString stringWithFormat:@"scope=shared file=%@ stat_error=%@:%ld", tag, error.domain, (long)error.code];
    return [NSString stringWithFormat:@"scope=shared file=%@ bytes=%@ modified=%.3f", tag, info[NSFileSize],
                                      [info[NSFileModificationDate] timeIntervalSince1970]];
}

void WTTraceNativeSettings(NSString *event) {
    if (!WTDetailedDiagnosticsEnabled()) return;
    id manager = WTDiagnosticsSettingsManager;
    if (!manager) {
        WTTrace(@"native settings %@ manager=unavailable", event);
        return;
    }
    SEL pathSelector = NSSelectorFromString(@"filePath"), settingsSelector = NSSelectorFromString(@"settings");
    id (*path)(id, SEL) = (id (*)(id, SEL))WTDiagnosticGetter(manager, pathSelector, "@16@0:8");
    id (*getSettings)(id, SEL) = (id (*)(id, SEL))WTDiagnosticGetter(manager, settingsSelector, "@16@0:8");
    id settings = getSettings ? getSettings(manager, settingsSelector) : nil;
    NSString *file = WTNativeFileStatus(path ? path(manager, pathSelector) : nil);
    if (!WTNativeSettingsBool || !settings) {
        WTTrace(@"native settings %@ %@ values=unavailable", event, file);
        return;
    }
    SEL flag = NSSelectorFromString(@"boolForKey:");
    int haptic = WTNativeHapticLevel ? WTNativeHapticLevel(settings, NSSelectorFromString(@"hapticLevel")) : -1;
    WTTrace(@"native settings %@ %@ vibration=%d haptic_level=%d plus=%d smart_spelling=%d spelling_correction=%d",
            event, file, WTNativeSettingsBool(manager, flag, 0x28), haptic,
            WTNativeSettingsBool(manager, flag, 0x3a), WTNativeSettingsBool(manager, flag, 0x3b),
            WTNativeSettingsBool(manager, flag, 0x3e));
}

static id (*WTNativeSharedManager)(id, SEL);
static void (*WTNativeSettingsReload)(id, SEL, id);
static void (*WTNativeSettingsSetUserFlag)(id, SEL, BOOL, int);
static void (*WTNativeSettingsSetFlag)(id, SEL, BOOL, int);
static void (*WTNativeSettingsSetHaptic)(id, SEL, unsigned char);
static BOOL (*WTNativeSettingsSave)(id, SEL, NSString *, BOOL);
static void (*WTNativeSettingsDecode)(id, SEL, NSData *, BOOL *);

static id WTDiagnosticSharedManager(id type, SEL selector) {
    id result = WTNativeSharedManager(type, selector);
    if (result && result != WTDiagnosticsSettingsManager) {
        WTDiagnosticsSettingsManager = result;
        WTTraceNativeSettings(@"shared manager ready");
    }
    return result;
}

static void WTDiagnosticSettingsReload(id manager, SEL selector, id userInfo) {
    WTDiagnosticsSettingsManager = manager;
    WTTraceNativeSettings(@"reload begin");
    WTNativeSettingsReload(manager, selector, userInfo);
    WTTraceNativeSettings(@"reload end");
}

static void WTDiagnosticSettingsSetUserFlag(id manager, SEL selector, BOOL value, int key) {
    if (WTDetailedDiagnosticsEnabled()) WTTrace(@"native settings change source=user key=%d name=%@ value=%d",
        key, WTSettingsFlagName(key), value);
    WTNativeSettingsSetUserFlag(manager, selector, value, key);
}

static void WTDiagnosticSettingsSetFlag(id manager, SEL selector, BOOL value, int key) {
    if (WTDetailedDiagnosticsEnabled()) WTTrace(@"native settings change source=app key=%d name=%@ value=%d",
        key, WTSettingsFlagName(key), value);
    WTNativeSettingsSetFlag(manager, selector, value, key);
}

static void WTDiagnosticSettingsSetHaptic(id settings, SEL selector, unsigned char level) {
    WTTrace(@"native settings haptic_level set=%u", (unsigned int)level);
    WTNativeSettingsSetHaptic(settings, selector, level);
}

static BOOL WTDiagnosticSettingsSave(id settings, SEL selector, NSString *path, BOOL atomic) {
    BOOL trace = WTDetailedDiagnosticsEnabled();
    if (trace) WTTrace(@"native settings save begin %@", WTNativeFileStatus(path));
    BOOL result = WTNativeSettingsSave(settings, selector, path, atomic);
    if (trace) WTTrace(@"native settings save end ok=%d %@", result, WTNativeFileStatus(path));
    return result;
}

static void WTDiagnosticSettingsDecode(id object, SEL selector, NSData *data, BOOL *updated) {
    BOOL trace = WTDetailedDiagnosticsEnabled();
    if (trace) WTTrace(@"native settings decode begin input=%@ bytes=%lu", data ? @"present" : @"unavailable",
                       (unsigned long)data.length);
    WTNativeSettingsDecode(object, selector, data, updated);
    if (trace) WTTrace(@"native settings decode returned");
}

#if WT_BUILD_KEYBOARD
static void (*WTNativeCandidateExpand)(id, SEL, BOOL);
static void (*WTNativePasteboardOpen)(id, SEL, BOOL);
static void (*WTNativeToolbarOpen)(id, SEL, id, BOOL);
static void (*WTNativeToolbarClose)(id, SEL, BOOL);
static void (*WTNativeBottomOpen)(id, SEL, id, BOOL);
static void (*WTNativeBottomClose)(id, SEL, BOOL, id);
static void (*WTNativePanelSwitch)(id, SEL, id, NSInteger, NSInteger);
static void (*WTNativeCandidateCommit)(id, SEL, id, NSInteger, NSInteger, BOOL);
static void (*WTNativeMemoryWarning)(id, SEL);

static void WTDiagnosticCandidateExpand(id view, SEL selector, BOOL visible) {
    WTTrace(@"keyboard candidates expanded=%d", visible);
    WTNativeCandidateExpand(view, selector, visible);
}

static void WTDiagnosticPasteboardOpen(id view, SEL selector, BOOL animated) {
    WTTrace(@"keyboard clipboard opened");
    WTNativePasteboardOpen(view, selector, animated);
}

static void WTDiagnosticToolbarOpen(id view, SEL selector, id panel, BOOL animated) {
    WTTrace(@"keyboard toolbar opened");
    WTNativeToolbarOpen(view, selector, panel, animated);
}

static void WTDiagnosticToolbarClose(id view, SEL selector, BOOL animated) {
    WTTrace(@"keyboard toolbar closed");
    WTNativeToolbarClose(view, selector, animated);
}

static void WTDiagnosticBottomOpen(id view, SEL selector, id panel, BOOL animated) {
    WTTrace(@"keyboard auxiliary panel opened");
    WTNativeBottomOpen(view, selector, panel, animated);
}

static void WTDiagnosticBottomClose(id view, SEL selector, BOOL animated, id completion) {
    WTTrace(@"keyboard auxiliary panel closed");
    WTNativeBottomClose(view, selector, animated, completion);
}

static void WTDiagnosticPanelSwitch(id manager, SEL selector, id keyboard, NSInteger root, NSInteger top) {
    WTTrace(@"keyboard panel switching root=%ld top=%ld", (long)root, (long)top);
    WTNativePanelSwitch(manager, selector, keyboard, root, top);
}

static void WTDiagnosticCandidateCommit(id manager, SEL selector, id candidate, NSInteger source, NSInteger index, BOOL firstScreen) {
    WTTrace(@"keyboard candidate selected");
    WTNativeCandidateCommit(manager, selector, candidate, source, index, firstScreen);
}

static void WTDiagnosticMemoryWarning(id controller, SEL selector) {
    WTLog(@"keyboard memory warning");
    WTNativeMemoryWarning(controller, selector);
}

static void WTInstallKeyboardDiagnosticHooks(void) {
    Class mainInput = NSClassFromString(@"WBMainInputView"), root = NSClassFromString(@"WBRootInputView");
    Class manager = NSClassFromString(@"WBRootViewManager"), controller = NSClassFromString(@"WBInputViewController");
    WTNativeCandidateExpand = (void (*)(id, SEL, BOOL))WTInstallDiagnosticHook(mainInput,
        NSSelectorFromString(@"setCandidateExpandViewVisible:"), "v20@0:8B16", (IMP)WTDiagnosticCandidateExpand);
    WTNativePasteboardOpen = (void (*)(id, SEL, BOOL))WTInstallDiagnosticHook(mainInput,
        NSSelectorFromString(@"showPasteboardListView:"), "v20@0:8B16", (IMP)WTDiagnosticPasteboardOpen);
    WTNativeToolbarOpen = (void (*)(id, SEL, id, BOOL))WTInstallDiagnosticHook(root,
        NSSelectorFromString(@"showControlCenterWithView:animated:"), "v28@0:8@16B24", (IMP)WTDiagnosticToolbarOpen);
    WTNativeToolbarClose = (void (*)(id, SEL, BOOL))WTInstallDiagnosticHook(root,
        NSSelectorFromString(@"hideControlCenterWithAnimated:"), "v20@0:8B16", (IMP)WTDiagnosticToolbarClose);
    WTNativeBottomOpen = (void (*)(id, SEL, id, BOOL))WTInstallDiagnosticHook(mainInput,
        NSSelectorFromString(@"showBottomPanel:animated:"), "v28@0:8@16B24", (IMP)WTDiagnosticBottomOpen);
    WTNativeBottomClose = (void (*)(id, SEL, BOOL, id))WTInstallDiagnosticHook(mainInput,
        NSSelectorFromString(@"hideBottomPanelWithAnimated:completion:"), "v28@0:8B16@?20", (IMP)WTDiagnosticBottomClose);
    WTNativePanelSwitch = (void (*)(id, SEL, id, NSInteger, NSInteger))WTInstallDiagnosticHook(manager,
        NSSelectorFromString(@"keyboardView:willChangeToRootPaneType:topPanelType:"), "v40@0:8@16q24q32", (IMP)WTDiagnosticPanelSwitch);
    WTNativeCandidateCommit = (void (*)(id, SEL, id, NSInteger, NSInteger, BOOL))WTInstallDiagnosticHook(manager,
        NSSelectorFromString(@"didSelectCandidateWord:source:index:isFirstScreen:"), "v44@0:8@16q24q32B40", (IMP)WTDiagnosticCandidateCommit);
    WTNativeMemoryWarning = (void (*)(id, SEL))WTInstallDiagnosticHook(controller,
        @selector(didReceiveMemoryWarning), "v16@0:8", (IMP)WTDiagnosticMemoryWarning);
    WTLog(@"keyboard diagnostic hooks panel=%d toolbar=%d/%d auxiliary=%d/%d candidates=%d/%d clipboard=%d memory=%d",
          WTNativePanelSwitch != NULL, WTNativeToolbarOpen != NULL, WTNativeToolbarClose != NULL,
          WTNativeBottomOpen != NULL, WTNativeBottomClose != NULL, WTNativeCandidateExpand != NULL,
          WTNativeCandidateCommit != NULL, WTNativePasteboardOpen != NULL, WTNativeMemoryWarning != NULL);
}
#endif

void WTInstallNativeDiagnostics(BOOL keyboard) {
    Class manager = NSClassFromString(@"WBAppSettingsMgr"), settings = NSClassFromString(@"WBAppSettingsObject");
    SEL flag = NSSelectorFromString(@"boolForKey:"), haptic = NSSelectorFromString(@"hapticLevel");
    Method flagMethod = manager ? class_getInstanceMethod(manager, flag) : NULL;
    Method hapticMethod = settings ? class_getInstanceMethod(settings, haptic) : NULL;
    if (flagMethod && strcmp(method_getTypeEncoding(flagMethod), "B20@0:8i16") == 0)
        WTNativeSettingsBool = (BOOL (*)(id, SEL, int))method_getImplementation(flagMethod);
    if (hapticMethod && strcmp(method_getTypeEncoding(hapticMethod), "C16@0:8") == 0)
        WTNativeHapticLevel = (unsigned char (*)(id, SEL))method_getImplementation(hapticMethod);
    WTNativeSharedManager = (id (*)(id, SEL))WTInstallDiagnosticHook(manager ? object_getClass(manager) : Nil,
        NSSelectorFromString(@"sharedInstance"), "@16@0:8", (IMP)WTDiagnosticSharedManager);
    WTNativeSettingsReload = (void (*)(id, SEL, id))WTInstallDiagnosticHook(manager,
        NSSelectorFromString(@"reloadWithUserInfo:"), "v24@0:8@16", (IMP)WTDiagnosticSettingsReload);
    WTNativeSettingsSetUserFlag = (void (*)(id, SEL, BOOL, int))WTInstallDiagnosticHook(manager,
        NSSelectorFromString(@"setBoolByUser:forKey:"), "v24@0:8B16i20", (IMP)WTDiagnosticSettingsSetUserFlag);
    WTNativeSettingsSetFlag = (void (*)(id, SEL, BOOL, int))WTInstallDiagnosticHook(manager,
        NSSelectorFromString(@"setBool:forKey:"), "v24@0:8B16i20", (IMP)WTDiagnosticSettingsSetFlag);
    WTNativeSettingsSetHaptic = (void (*)(id, SEL, unsigned char))WTInstallDiagnosticHook(settings,
        NSSelectorFromString(@"setHapticLevel:"), "v20@0:8C16", (IMP)WTDiagnosticSettingsSetHaptic);
    WTNativeSettingsSave = (BOOL (*)(id, SEL, NSString *, BOOL))WTInstallDiagnosticHook(settings,
        NSSelectorFromString(@"writeToFile:atomically:"), "B28@0:8@16B24", (IMP)WTDiagnosticSettingsSave);
    WTNativeSettingsDecode = (void (*)(id, SEL, NSData *, BOOL *))WTInstallDiagnosticHook(settings,
        NSSelectorFromString(@"decodeWithData:dataUpdated:"), "v32@0:8@16^B24", (IMP)WTDiagnosticSettingsDecode);
    WTLog(@"native settings diagnostic hooks manager=%d reload=%d decode=%d save=%d flags=%d/%d haptic=%d",
          WTNativeSharedManager != NULL, WTNativeSettingsReload != NULL, WTNativeSettingsDecode != NULL,
          WTNativeSettingsSave != NULL, WTNativeSettingsSetUserFlag != NULL, WTNativeSettingsSetFlag != NULL,
          WTNativeSettingsSetHaptic != NULL);
#if WT_BUILD_KEYBOARD
    if (keyboard) WTInstallKeyboardDiagnosticHooks();
#else
    (void)keyboard;
#endif
}
