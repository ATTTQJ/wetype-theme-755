#import "WTSettingsFileTrace.h"
#import "WTAssetStore.h"
#import "WTLog.h"
#import <CommonCrypto/CommonHMAC.h>
#import <dlfcn.h>
#import <errno.h>
#import <execinfo.h>
#import <string.h>
#import <fcntl.h>
#import <objc/runtime.h>
#import <stdatomic.h>
#import <sys/stat.h>
#import <unistd.h>

// File operation hooks must not resolve a container through NSFileManager themselves.
static NSString *WTTraceRoot;
static NSObject *WTTraceLock;
static _Thread_local BOOL WTCollectingFileTrace;
static atomic_ulong WTOperationSequence;

static NSString *WTTracePath(id item) {
    if ([item isKindOfClass:NSURL.class]) {
        NSURL *url = item;
        if (!url.isFileURL) return nil;
        item = url.path;
    }
    if (![item isKindOfClass:NSString.class] || ![item isAbsolutePath]) return nil;
    NSString *path = item;
    if ([path containsString:@"/."] || [path containsString:@"//"] || [path hasSuffix:@"/"])
        path = path.stringByStandardizingPath;
    return [path hasPrefix:@"/private/var/"] ? [path substringFromIndex:8] : path;
}

static NSString *WTRefreshTraceRoot(void) {
    NSString *root = WTTracePath(WTContainerURL());
    @synchronized (WTTraceLock) {
        // Keep the last observed root for classifying operations during an outage.
        if (root) WTTraceRoot = root;
    }
    return root;
}

static NSString *WTPathRole(NSString *path, NSString *root) {
    if (!root || !path) return nil;
    if ([root isEqual:path]) return @"共享根";
    NSString *prefix = [root stringByAppendingString:@"/"];
    if (![path hasPrefix:prefix]) return nil;
    NSString *relative = [path substringFromIndex:prefix.length];
    if ([relative isEqual:@"WeTypeThemeAssets"]) return @"素材目录";
    if ([relative isEqual:@"WeTypeThemeAppearance"]) return @"外观目录";
    if ([relative hasPrefix:@"WeTypeThemeAssets/"]) {
        if ([@[@"ttf", @"otf"] containsObject:path.pathExtension]) return @"字体文件";
        if ([@[@"aif", @"wav", @"caf"] containsObject:path.pathExtension]) return @"音效文件";
        return [path.pathExtension isEqual:@"png"] ? @"图标文件" : @"其他素材";
    }
    if (![relative hasPrefix:@"Users"]) return nil;
    NSString *users = [root stringByAppendingPathComponent:@"Users"];
    if ([users isEqual:path]) return @"Users目录";
    NSString *parent = path.stringByDeletingLastPathComponent;
    if ([parent isEqual:users]) return @"用户目录";
    if ([path.lastPathComponent isEqual:@"settings"] && [parent.stringByDeletingLastPathComponent isEqual:users])
        return @"settings";
    return nil;
}

static NSString *WTPathState(NSString *path) {
    if (!path) return @"路径不可用";
    struct stat info;
    if (stat(path.fileSystemRepresentation, &info) != 0) {
        int code = errno;
        return [NSString stringWithFormat:@"stat错误=%d", code];
    }
    return [NSString stringWithFormat:@"%@ dev=%llu ino=%llu 字节=%lld",
            S_ISDIR(info.st_mode) ? @"目录" : S_ISREG(info.st_mode) ? @"文件" : @"其他",
            (unsigned long long)info.st_dev, (unsigned long long)info.st_ino, (long long)info.st_size];
}

static NSString *WTEndpoint(NSString *path, NSString *root) {
    if (!path) return @"无";
    NSString *role = WTPathRole(path, root);
    NSString *tag = WTDiagnosticPathTag([role hasSuffix:@"文件"] ? path.lastPathComponent : path);
    if ([tag isEqual:@"—"]) {
        // No shared diagnostic session. Correlate paths only within this process.
        static uint8_t key[32];
        static dispatch_once_t once;
        dispatch_once(&once, ^{ arc4random_buf(key, sizeof(key)); });
        NSData *bytes = [path dataUsingEncoding:NSUTF8StringEncoding];
        uint8_t digest[32];
        CCHmac(kCCHmacAlgSHA256, key, sizeof(key), bytes.bytes, bytes.length, digest);
        tag = [NSString stringWithFormat:@"进程内-%02x%02x%02x%02x%02x%02x",
               digest[0], digest[1], digest[2], digest[3], digest[4], digest[5]];
    }
    return [NSString stringWithFormat:@"%@[%@] %@", role ?: @"其他路径",
            tag, WTPathState(path)];
}

static NSString *WTCallSite(void) {
    void *frames[18];
    int count = backtrace(frames, 18);
    NSMutableArray *sites = [NSMutableArray array];
    for (int i = 1; i < count; i++) {
        Dl_info info;
        if (!dladdr(frames[i], &info) || !info.dli_fname || !info.dli_fbase) continue;
        const char *name = strrchr(info.dli_fname, '/');
        [sites addObject:[NSString stringWithFormat:@"%s+0x%lx", name ? name + 1 : info.dli_fname,
                          (unsigned long)((uintptr_t)frames[i] - (uintptr_t)info.dli_fbase)]];
    }
    return [sites componentsJoinedByString:@" "];
}

static BOOL WTObserveOperation(SEL selector, id first, id second, NSError *__autoreleasing *error,
                               BOOL (^perform)(void)) {
    if (WTCollectingFileTrace) return perform();
    const int entryErrno = errno;
    NSString *root = nil, *src = nil, *dst = nil;
    unsigned long sequence = 0;
    WTCollectingFileTrace = YES;
    @try {
        @synchronized (WTTraceLock) { root = WTTraceRoot; }
        src = WTTracePath(first);
        dst = WTTracePath(second);
        if (WTPathRole(src, root) || WTPathRole(dst, root)) {
            sequence = atomic_fetch_add_explicit(&WTOperationSequence, 1, memory_order_relaxed) + 1;
            WTLog(@"settings 操作开始 #%lu 进程=%@ PID=%d API=%@ 参数1=%@ 参数2=%@ 栈=%@",
                  sequence, NSProcessInfo.processInfo.processName, getpid(), NSStringFromSelector(selector),
                  WTEndpoint(src, root), WTEndpoint(dst, root), WTCallSite());
        }
    } @catch (__unused NSException *diagnosticFailure) {
        sequence = 0;
    } @finally { WTCollectingFileTrace = NO; }
    errno = entryErrno;
    BOOL ok = perform();
    const int nativeErrno = errno;
    if (sequence) {
        WTCollectingFileTrace = YES;
        @try {
            NSError *failure = !ok && error ? *error : nil;
            WTLog(@"settings 操作结束 #%lu PID=%d 成功=%d 错误=%@ 参数1=%@ 参数2=%@", sequence, getpid(), ok,
                  failure ? [NSString stringWithFormat:@"%@:%ld", failure.domain, (long)failure.code] :
                            (ok ? @"无" : @"调用未提供错误"),
                  WTEndpoint(src, root), WTEndpoint(dst, root));
        } @catch (__unused NSException *diagnosticFailure) {
            // Logging must not change a completed Foundation operation.
        } @finally { WTCollectingFileTrace = NO; }
    }
    errno = nativeErrno;
    return ok;
}

typedef BOOL (*WTRemove)(id, SEL, id, NSError *__autoreleasing *);
typedef BOOL (*WTMove)(id, SEL, id, id, NSError *__autoreleasing *);
typedef BOOL (*WTReplace)(id, SEL, id, id, NSString *, NSFileManagerItemReplacementOptions,
                          NSURL *__autoreleasing *, NSError *__autoreleasing *);

static void WTTraceFileMethod(Method method, SEL selector) {
    IMP original = method_getImplementation(method);
    id wrapper;
    if (selector == @selector(removeItemAtPath:error:) || selector == @selector(removeItemAtURL:error:)) {
        wrapper = ^BOOL(id fm, id item, NSError *__autoreleasing *error) {
            return WTObserveOperation(selector, item, nil, error, ^{ return ((WTRemove)original)(fm, selector, item, error); });
        };
    } else if (selector == @selector(moveItemAtPath:toPath:error:) || selector == @selector(moveItemAtURL:toURL:error:)) {
        wrapper = ^BOOL(id fm, id src, id dst, NSError *__autoreleasing *error) {
            return WTObserveOperation(selector, src, dst, error, ^{ return ((WTMove)original)(fm, selector, src, dst, error); });
        };
    } else {
        wrapper = ^BOOL(id fm, NSURL *old, NSURL *newURL, NSString *backup, NSFileManagerItemReplacementOptions opts,
                        NSURL *__autoreleasing *result, NSError *__autoreleasing *error) {
            return WTObserveOperation(selector, old, newURL, error, ^{
                return ((WTReplace)original)(fm, selector, old, newURL, backup, opts, result, error);
            });
        };
    }
    method_setImplementation(method, imp_implementationWithBlock(wrapper));
}

static void WTStartupSnapshot(NSString *phase, NSString *file, BOOL probeOpen) {
    NSString *root = WTRefreshTraceRoot();
    NSString *path = WTTracePath(file);
    NSString *parent = path.stringByDeletingLastPathComponent;
    NSString *probe = @"未探测";
    if (probeOpen && path) {
        int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (fd >= 0) { close(fd); probe = @"成功"; }
        else { int code = errno; probe = [NSString stringWithFormat:@"POSIX:%d", code]; }
    }
    WTLog(@"settings 冷启动 %@ PID=%d 共享根=%@ Users=%@ 原生用户目录=%@ 原生设置=%@ 范围=%@ 只读打开=%@ 素材目录=%@ 主题配置=%@",
          phase, getpid(), WTEndpoint(root, root), WTPathState([root stringByAppendingPathComponent:@"Users"]),
          WTEndpoint(parent, root), WTEndpoint(path, root), WTPathRole(path, root) ?: @"未知或共享目录外", probe,
          WTPathState([root stringByAppendingPathComponent:@"WeTypeThemeAssets"]),
          WTPathState([root stringByAppendingPathComponent:@"WeTypeTheme-v1.plist"]));
}

// Preserve init-family ownership across the IMP boundary, including init returning another object.
typedef id (*WTInitSettings)(id __attribute__((ns_consumed)), SEL, NSString *, BOOL *) __attribute__((ns_returns_retained));
static WTInitSettings WTOriginalInitSettings;
static id WTTraceInitSettings(id self __attribute__((ns_consumed)), SEL cmd, NSString *path, BOOL *updated)
    __attribute__((ns_returns_retained));
static id WTTraceInitSettings(id self __attribute__((ns_consumed)), SEL cmd, NSString *path, BOOL *updated) {
    static atomic_bool seen;
    int saved = errno;
    if (!atomic_exchange(&seen, true)) {
        @try { WTStartupSnapshot(@"首次原生读取前", path, YES); }
        @catch (__unused NSException *diagnosticFailure) { /* Continue native initialization. */ }
    }
    errno = saved;
    return WTOriginalInitSettings(self, cmd, path, updated);
}

void WTInstallSettingsFileTrace(BOOL keyboard) {
    WTTraceLock = [NSObject new];
    WTRefreshTraceRoot();
    Class base = NSFileManager.class, concrete = object_getClass(NSFileManager.defaultManager);
    SEL selectors[] = { @selector(removeItemAtPath:error:), @selector(removeItemAtURL:error:),
        @selector(moveItemAtPath:toPath:error:), @selector(moveItemAtURL:toURL:error:),
        @selector(replaceItemAtURL:withItemAtURL:backupItemName:options:resultingItemURL:error:) };
    for (size_t i = 0; i < sizeof(selectors) / sizeof(*selectors); i++) {
        Method method = class_getInstanceMethod(base, selectors[i]);
        Method actual = class_getInstanceMethod(concrete, selectors[i]);
        if (method) WTTraceFileMethod(method, selectors[i]);
        if (actual && actual != method) WTTraceFileMethod(actual, selectors[i]);
    }
    SEL group = NSSelectorFromString(@"wbUserGroup");
    Method resolver = class_getClassMethod(NSClassFromString(@"WBPath"), group);
    BOOL hasResolver = resolver && !strcmp(method_getTypeEncoding(resolver), "@16@0:8");
    if (hasResolver) {
        id (*original)(id, SEL) = (void *)method_getImplementation(resolver);
        method_setImplementation(resolver, imp_implementationWithBlock(^id(id cls) {
            id directory = original(cls, group);
            int saved = errno;
            static atomic_bool seen;
            BOOL first = !atomic_exchange(&seen, true);
            BOOL needsRoot;
            @synchronized (WTTraceLock) { needsRoot = WTTraceRoot == nil; }
            @try {
                if (first) {
                    NSString *path = WTTracePath(directory);
                    WTStartupSnapshot(@"首次原生用户目录解析后", [path stringByAppendingPathComponent:@"settings"], NO);
                } else if (needsRoot) {
                    WTRefreshTraceRoot();
                }
            } @catch (__unused NSException *diagnosticFailure) { /* Return the native path. */ }
            errno = saved;
            return directory;
        }));
    }
    // Both processes can be first to observe a missing file.
    Method init = class_getInstanceMethod(NSClassFromString(@"WBAppSettingsObject"),
                                          NSSelectorFromString(@"initWithContentsOfFile:dataUpdated:"));
    if (init && !strcmp(method_getTypeEncoding(init), "@32@0:8@16^B24")) {
        WTOriginalInitSettings = (WTInitSettings)method_getImplementation(init);
        method_setImplementation(init, (IMP)WTTraceInitSettings);
    }
    WTLog(@"settings 冷启动诊断安装 键盘=%d 用户目录=%d 首次读取=%d", keyboard, hasResolver, WTOriginalInitSettings != NULL);
}
