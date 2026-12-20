#import "WTAppGroupResolver.h"
#import "WTTheme.h"
#import <objc/runtime.h>
#import <stdatomic.h>
#import <sys/stat.h>

static NSURL *(*WTOriginalContainerURL)(NSFileManager *, SEL, NSString *);
static NSString *WTReplacementAppGroup;
static BOOL WTRoutesTransferGroup;

// The system still resolves the actual signed group on each request. Never
// substitute another group's root if access is temporarily unavailable.
static NSURL *WTStorageURL(NSFileManager *manager, SEL selector, BOOL transfer) {
    if (!WTOriginalContainerURL || !WTReplacementAppGroup) return nil;
    NSURL *raw = WTOriginalContainerURL(manager, selector, WTReplacementAppGroup);
    if (!raw) return nil;
    static NSURL *cached[2], *containers[2];
    NSUInteger slot = transfer ? 1 : 0;
    @synchronized (WTReplacementAppGroup) {
        NSURL *url = cached[slot];
        struct stat info;
        if (url && [containers[slot] isEqual:raw] &&
            lstat(url.fileSystemRepresentation, &info) == 0 && S_ISDIR(info.st_mode)) return url;
    }
    NSError *error = nil;
    NSURL *url = WTSharedDirectory(raw, transfer, &error);
    if (url) {
        @synchronized (WTReplacementAppGroup) {
            containers[slot] = raw;
            cached[slot] = url;
        }
    } else {
        // WTLog writes into this same storage, so do not re-enter it here.
        NSLog(@"[WeTypeTheme %@] %@ unavailable %@:%ld", WTVersion, transfer ? @"Transfer" : @"Primary", error.domain, (long)error.code);
    }
    return url;
}

NSURL *WTContainerURL(void) {
    return WTStorageURL(NSFileManager.defaultManager, @selector(containerURLForSecurityApplicationGroupIdentifier:), NO);
}

static NSURL *WTNativeContainerURL(NSFileManager *manager, SEL selector, NSString *identifier) {
    BOOL transfer = WTRoutesTransferGroup && [identifier isEqualToString:@"group.com.tencent.xin"];
    if (transfer || [identifier isEqualToString:WTOriginalAppGroup] || [identifier isEqualToString:WTReplacementAppGroup]) {
        NSURL *url = WTStorageURL(manager, selector, transfer);
        if (url) {
            static atomic_bool recordedPrimary, recordedTransfer;
            atomic_bool *recorded = transfer ? &recordedTransfer : &recordedPrimary;
            if (!atomic_exchange_explicit(recorded, true, memory_order_relaxed))
                WTLog(@"原生 %@ 已使用 Library 独立目录 共享组=%@", transfer ? @"transfer" : @"primary", WTReplacementAppGroup);
        }
        return url;
    }
    return WTOriginalContainerURL(manager, selector, identifier);
}

BOOL WTInstallAppGroupCompatibility(BOOL usesTransferContainer) {
    NSString *group = WTResolvedAppGroup();
    if (!group) return NO;

    Class type = NSFileManager.class;
    SEL selector = @selector(containerURLForSecurityApplicationGroupIdentifier:);
    Method method = class_getInstanceMethod(type, selector);
    if (!method || method_getNumberOfArguments(method) != 3) return NO;
    char returnType[8] = {0}, argumentType[8] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    method_getArgumentType(method, 2, argumentType, sizeof(argumentType));
    if (returnType[0] != '@' || argumentType[0] != '@') return NO;

    WTReplacementAppGroup = group;
    WTRoutesTransferGroup = usesTransferContainer;
    WTOriginalContainerURL = (NSURL *(*)(NSFileManager *, SEL, NSString *))method_getImplementation(method);
    class_replaceMethod(type, selector, (IMP)WTNativeContainerURL, method_getTypeEncoding(method));
    return YES;
}
