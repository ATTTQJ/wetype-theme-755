#import "WTTheme.h"
#import "WTTarget.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>
#import <errno.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>
#import <notify.h>
#import "WTNativeSettingsFile.h"
#import "WTPrivateBackup.h"
#import <stdatomic.h>
#import "WTSettingsFileTrace.h"
#import <CommonCrypto/CommonDigest.h>
#import <mach/mach.h>

static __weak id WTDiagnosticsSettingsManager;
static BOOL WTIsKeyboardProcess;
static atomic_bool WTUserEditedSettings;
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
        case 0x28: return @"震动";
        case 0x3a: return @"plus";
        case 0x3b: return @"智能拼写";
        case 0x3e: return @"拼写纠错";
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
    if (!standard.length) return @"范围=路径缺失";
    NSString *root = WTNormalizeSettingsPath(WTContainerURL().path);
    if (!root || ![standard hasPrefix:[root stringByAppendingString:@"/"]]) return @"范围=共享目录之外";
    NSString *tag = WTDiagnosticPathTag(standard);
    NSError *error = nil;
    NSDictionary *info = [NSFileManager.defaultManager attributesOfItemAtPath:standard error:&error];
    if (!info) return [NSString stringWithFormat:@"范围=共享目录 文件标记=%@ 文件状态错误=%@:%ld", tag, error.domain, (long)error.code];
    return [NSString stringWithFormat:@"范围=共享目录 文件标记=%@ 字节=%@ 修改时间=%.3f", tag, info[NSFileSize],
                                      [info[NSFileModificationDate] timeIntervalSince1970]];
}

NSString *WTNativeSettingsDiagnosticSummary(void) {
    id manager = WTDiagnosticsSettingsManager;
    if (!manager) return @"管理器未就绪";
    SEL pathSelector = NSSelectorFromString(@"filePath"), settingsSelector = NSSelectorFromString(@"settings");
    id (*path)(id, SEL) = (id (*)(id, SEL))WTDiagnosticGetter(manager, pathSelector, "@16@0:8");
    id (*getSettings)(id, SEL) = (id (*)(id, SEL))WTDiagnosticGetter(manager, settingsSelector, "@16@0:8");
    id settings = getSettings ? getSettings(manager, settingsSelector) : nil;
    NSString *file = WTNativeFileStatus(path ? path(manager, pathSelector) : nil);
    if (!WTNativeSettingsBool || !settings) return [file stringByAppendingString:@" 设置值不可读"];
    SEL flag = NSSelectorFromString(@"boolForKey:");
    int haptic = WTNativeHapticLevel ? WTNativeHapticLevel(settings, NSSelectorFromString(@"hapticLevel")) : -1;
    return [NSString stringWithFormat:@"%@ 震动=%d 触感档位=%d Plus=%d 智能拼写=%d 拼写纠错=%d",
            file, WTNativeSettingsBool(manager, flag, 0x28), haptic,
            WTNativeSettingsBool(manager, flag, 0x3a), WTNativeSettingsBool(manager, flag, 0x3b),
            WTNativeSettingsBool(manager, flag, 0x3e)];
}

void WTTraceNativeSettings(NSString *event) {
    if (WTDetailedDiagnosticsEnabled()) WTTrace(@"原生设置 %@ %@", event, WTNativeSettingsDiagnosticSummary());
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
        WTTraceNativeSettings(@"共享设置管理器就绪");
    }
    return result;
}

static NSString *WTNativeSettingsPath(id manager) {
    SEL selector = NSSelectorFromString(@"filePath");
    id (*get)(id, SEL) = (id (*)(id, SEL))WTDiagnosticGetter(manager, selector, "@16@0:8");
    return get ? WTNormalizeSettingsPath(get(manager, selector)) : nil;
}

static BOOL WTIsSharedSettingsFile(NSString *path) {
    NSString *root = WTNormalizeSettingsPath(WTContainerURL().path);
    return root && [path hasPrefix:[root stringByAppendingString:@"/"]];
}

static BOOL WTNativeFileTemporarilyMissing(NSString *path) {
    if (![path.lastPathComponent isEqual:@"settings"] || !WTIsSharedSettingsFile(path)) return NO;
    // A successful stat can still describe a file that this process cannot open.
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return errno == ENOENT || errno == ENOTDIR || errno == EACCES || errno == EPERM;
    struct stat info;
    BOOL unavailable = fstat(fd, &info) != 0 || !S_ISREG(info.st_mode) || info.st_size == 0;
    close(fd);
    return unavailable;
}

// Match the saved account without sharing the path in the Darwin notification.
static uint64_t WTListAccount(NSString *path) {
    if (![path.lastPathComponent isEqual:@"settings"] || !WTIsSharedSettingsFile(path)) return 0;
    NSData *data = [path dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    uint64_t account;
    memcpy(&account, digest, sizeof(account));
    return account;
}

static NSString *WTKeyboardListNotification(void) {
    return [WTReloadNotificationName() stringByAppendingString:@".secondary-keyboards.v2"];
}

#if WT_BUILD_APP
static int WTListPublisher = NOTIFY_TOKEN_INVALID;

static void WTPublishKeyboardList(id settings, NSString *path) {
    if (WTListPublisher == NOTIFY_TOKEN_INVALID) return;
    id operations = WTObject(settings, NSSelectorFromString(@"appOperations"));
    id list = [operations isKindOfClass:NSDictionary.class] ? operations[@"secKeyboards"] : nil;
    NSString *standard = WTNormalizeSettingsPath(path);
    static NSString *lastPath;
    static id lastList;
    @synchronized (NSClassFromString(@"WBAppSettingsObject")) {
        if (!list) {
            if ([standard isEqual:lastPath]) lastList = nil;
            return;
        }
        if ([standard isEqual:lastPath] && [lastList isEqual:list]) return;
        uint64_t account = WTListAccount(standard);
        if (account && notify_set_state(WTListPublisher, account) == NOTIFY_STATUS_OK &&
            notify_post(WTKeyboardListNotification().UTF8String) == NOTIFY_STATUS_OK) {
            lastPath = standard;
            lastList = [list copy];
            WTTrace(@"键盘列表已保存，通知扩展同步列表");
        }
    }
}
#endif

#if WT_BUILD_KEYBOARD
static void WTSyncKeyboardList(int token) {
    id manager = WTDiagnosticsSettingsManager;
    NSString *path = WTNativeSettingsPath(manager);
    uint64_t account = 0;
    if (notify_get_state(token, &account) != NOTIFY_STATUS_OK || !account || WTListAccount(path) != account) return;

    // Decode a detached object; an unavailable file cannot reset the active manager.
    if (!WTNativeSettingsDecode) return;
    id list = WTReadNativeKeyboardList(path, ^id(NSData *bytes) {
        id snapshot = [NSClassFromString(@"WBAppSettingsObject") new];
        if (!snapshot) return nil;
        BOOL updated = NO;
        WTNativeSettingsDecode(snapshot, NSSelectorFromString(@"decodeWithData:dataUpdated:"), bytes, &updated);
        id operations = WTObject(snapshot, NSSelectorFromString(@"appOperations"));
        return [operations isKindOfClass:NSDictionary.class] ? operations[@"secKeyboards"] : nil;
    });
    if (!list || manager != WTDiagnosticsSettingsManager || ![path isEqual:WTNativeSettingsPath(manager)]) return;

    id plugin = WTObject(NSClassFromString(@"WBPluginSettingsMgr"), NSSelectorFromString(@"sharedInstance"));
    SEL setter = NSSelectorFromString(@"setSecKeyboards:");
    void (*setList)(id, SEL, id) = (void (*)(id, SEL, id))WTDiagnosticGetter(plugin, setter, "v24@0:8@16");
    id current = WTObject(plugin, NSSelectorFromString(@"secKeyboards"));
    id next = list == NSNull.null ? nil : list;
    if (setList && current != next && ![current isEqual:next]) {
        setList(plugin, setter, next);
        WTTrace(@"已同步原生键盘切换列表");
    }
}
#endif

static char WTReloadTicketKey;

static void WTCancelPendingNativeReload(id manager) {
    if (manager && objc_getAssociatedObject(manager, &WTReloadTicketKey))
        objc_setAssociatedObject(manager, &WTReloadTicketKey, nil, OBJC_ASSOCIATION_RETAIN);
}

static void WTReloadNativeSettings(id manager, SEL selector, id userInfo, BOOL delayed) {
    WTTraceNativeSettings(delayed ? @"共享配置恢复，开始重读" : @"开始重读");
    WTNativeSettingsReload(manager, selector, userInfo);
    WTTraceNativeSettings(@"重读结束");
}

static void WTRetryNativeSettingsReload(id manager, SEL selector, id userInfo, NSString *path,
                                       NSObject *ticket, NSUInteger remaining) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (manager != WTDiagnosticsSettingsManager || objc_getAssociatedObject(manager, &WTReloadTicketKey) != ticket ||
            ![WTNativeSettingsPath(manager) isEqual:path]) return;
        if (WTNativeFileTemporarilyMissing(path)) {
            if (remaining > 1) {
                WTRetryNativeSettingsReload(manager, selector, userInfo, path, ticket, remaining - 1);
            } else {
                WTTraceNativeSettings(@"共享配置仍缺失或为空，保留当前设置");
            }
            return;
        }
        objc_setAssociatedObject(manager, &WTReloadTicketKey, nil, OBJC_ASSOCIATION_RETAIN);
        WTReloadNativeSettings(manager, selector, userInfo, YES);
    });
}

static void WTDiagnosticSettingsReload(id manager, SEL selector, id userInfo) {
    WTDiagnosticsSettingsManager = manager;
    // An empty read would replace the active native settings object with defaults.
    NSString *path = WTNativeSettingsPath(manager);
    if (WTNativeFileTemporarilyMissing(path)) {
        NSObject *ticket = [NSObject new];
        objc_setAssociatedObject(manager, &WTReloadTicketKey, ticket, OBJC_ASSOCIATION_RETAIN);
        WTTraceNativeSettings(@"共享配置暂缺失或为空，延后重读");
        WTRetryNativeSettingsReload(manager, selector, userInfo, path, ticket, 5);
        return;
    }
    objc_setAssociatedObject(manager, &WTReloadTicketKey, nil, OBJC_ASSOCIATION_RETAIN);
    WTReloadNativeSettings(manager, selector, userInfo, NO);
}

static void WTDiagnosticSettingsSetUserFlag(id manager, SEL selector, BOOL value, int key) {
    WTCancelPendingNativeReload(manager);
    if (WTDetailedDiagnosticsEnabled()) WTTrace(@"用户修改原生设置 编号=%d 名称=%@ 值=%d",
        key, WTSettingsFlagName(key), value);
    atomic_store(&WTUserEditedSettings, true);
    WTNativeSettingsSetUserFlag(manager, selector, value, key);
}

static void WTDiagnosticSettingsSetFlag(id manager, SEL selector, BOOL value, int key) {
    WTCancelPendingNativeReload(manager);
    if (WTDetailedDiagnosticsEnabled()) WTTrace(@"输入法修改原生设置 编号=%d 名称=%@ 值=%d",
        key, WTSettingsFlagName(key), value);
    WTNativeSettingsSetFlag(manager, selector, value, key);
}

static void WTDiagnosticSettingsSetHaptic(id settings, SEL selector, unsigned char level) {
    WTTrace(@"原生触感强度设为 %u", (unsigned int)level);
    WTNativeSettingsSetHaptic(settings, selector, level);
}

static BOOL WTDiagnosticSettingsSave(id settings, SEL selector, NSString *path, BOOL atomic) {
    BOOL trace = WTDetailedDiagnosticsEnabled();
    if (trace) WTTrace(@"原生设置开始保存 %@", WTNativeFileStatus(path));
    NSString *standard = WTNormalizeSettingsPath(path);
    BOOL shared = [standard.lastPathComponent isEqual:@"settings"] && WTIsSharedSettingsFile(standard);
    struct stat st;
    BOOL first = shared && WTIsKeyboardProcess && !atomic_load(&WTUserEditedSettings) &&
        lstat(standard.fileSystemRepresentation, &st) && errno == ENOENT;
    if (first) {
        NSURL *theme = WTSettingsURL();
        first = theme && lstat(theme.fileSystemRepresentation, &st) && errno == ENOENT;
    }
    BOOL result = WTNativeSettingsSave(settings, selector, path, atomic);
    if (result && shared) {
        if (first && !atomic_load(&WTUserEditedSettings)) {
            WTMarkKeyboardBootstrap([NSURL fileURLWithPath:standard]);
            WTLog(@"键盘在原生设置和主题均缺失后首次保存，已记录文件标记");
        }
        WTBackupAfterSave();
    }
#if WT_BUILD_APP
    if (result) WTPublishKeyboardList(settings, path);
#endif
    if (trace) WTTrace(@"原生设置保存结束 成功=%d %@", result, WTNativeFileStatus(path));
    return result;
}

static void WTDiagnosticSettingsDecode(id object, SEL selector, NSData *data, BOOL *updated) {
    BOOL trace = WTDetailedDiagnosticsEnabled();
    if (trace) WTTrace(@"原生设置开始解码 输入=%@ 字节=%lu", data ? @"有数据" : @"不可用",
                       (unsigned long)data.length);
    WTNativeSettingsDecode(object, selector, data, updated);
    if (trace) WTTrace(@"原生设置解码结束");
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
    WTTrace(@"候选栏展开=%d", visible);
    WTNativeCandidateExpand(view, selector, visible);
}

static void WTDiagnosticPasteboardOpen(id view, SEL selector, BOOL animated) {
    WTTrace(@"已打开剪贴板");
    WTNativePasteboardOpen(view, selector, animated);
}

static void WTDiagnosticToolbarOpen(id view, SEL selector, id panel, BOOL animated) {
    WTTrace(@"工具栏已打开");
    WTNativeToolbarOpen(view, selector, panel, animated);
}

static void WTDiagnosticToolbarClose(id view, SEL selector, BOOL animated) {
    WTTrace(@"工具栏已关闭");
    WTNativeToolbarClose(view, selector, animated);
}

static void WTDiagnosticBottomOpen(id view, SEL selector, id panel, BOOL animated) {
    WTTrace(@"辅助面板已打开");
    WTNativeBottomOpen(view, selector, panel, animated);
}

static void WTDiagnosticBottomClose(id view, SEL selector, BOOL animated, id completion) {
    WTTrace(@"辅助面板已关闭");
    WTNativeBottomClose(view, selector, animated, completion);
}

static void WTDiagnosticPanelSwitch(id manager, SEL selector, id keyboard, NSInteger root, NSInteger top) {
    WTTrace(@"键盘切换面板 根面板=%ld 顶层面板=%ld", (long)root, (long)top);
    WTNativePanelSwitch(manager, selector, keyboard, root, top);
}

static void WTDiagnosticCandidateCommit(id manager, SEL selector, id candidate, NSInteger source, NSInteger index, BOOL firstScreen) {
    WTTrace(@"已选择候选项");
    WTNativeCandidateCommit(manager, selector, candidate, source, index, firstScreen);
}

static NSString *WTKeyboardMemoryFootprint(void) {
    task_vm_info_data_t info = {0};
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    kern_return_t result = task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count);
    if (result != KERN_SUCCESS || count < TASK_VM_INFO_REV1_COUNT) return @"不可读";
    return [NSString stringWithFormat:@"%.1f MiB", (double)info.phys_footprint / (1024 * 1024)];
}

static void WTDiagnosticMemoryWarning(id controller, SEL selector) {
    NSString *before = WTKeyboardMemoryFootprint();
    WTPurgeKeyboardThemeCaches();
    WTNativeMemoryWarning(controller, selector);
    WTLog(@"键盘收到内存警告，已清理图标及字号缓存 进程占用=%@ → %@", before, WTKeyboardMemoryFootprint());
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
    WTLog(@"键盘监听 面板=%d 工具栏=%d/%d 辅助面板=%d/%d 候选栏=%d/%d 剪贴板=%d 内存=%d",
          WTNativePanelSwitch != NULL, WTNativeToolbarOpen != NULL, WTNativeToolbarClose != NULL,
          WTNativeBottomOpen != NULL, WTNativeBottomClose != NULL, WTNativeCandidateExpand != NULL,
          WTNativeCandidateCommit != NULL, WTNativePasteboardOpen != NULL, WTNativeMemoryWarning != NULL);
}
#endif

void WTInstallNativeDiagnostics(BOOL keyboard) {
    WTIsKeyboardProcess = keyboard;
    WTInstallSettingsFileTrace(keyboard);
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
    WTLog(@"原生设置监听 管理器=%d 重读=%d 解码=%d 保存=%d 开关=%d/%d 触感=%d",
          WTNativeSharedManager != NULL, WTNativeSettingsReload != NULL, WTNativeSettingsDecode != NULL,
          WTNativeSettingsSave != NULL, WTNativeSettingsSetUserFlag != NULL, WTNativeSettingsSetFlag != NULL,
          WTNativeSettingsSetHaptic != NULL);
    NSString *name = WTKeyboardListNotification();
#if WT_BUILD_APP
    if (!keyboard && name) {
        int token;
        if (notify_register_check(name.UTF8String, &token) == NOTIFY_STATUS_OK) WTListPublisher = token;
    }
#endif
#if WT_BUILD_KEYBOARD
    if (keyboard) {
        WTInstallKeyboardDiagnosticHooks();
        static int listToken;
        if (name && WTNativeSettingsDecode) notify_register_dispatch(name.UTF8String, &listToken,
            dispatch_get_main_queue(), ^(int token) { WTSyncKeyboardList(token); });
    }
#endif
}
