#import "WTAppGroupResolver.h"
#import "WTTheme.h"
#import <objc/runtime.h>
#import <stdatomic.h>

static NSURL *(*WTOriginalContainerURL)(NSFileManager *, SEL, NSString *);
static NSString *WTReplacementAppGroup;

static NSURL *WTNativeContainerURL(NSFileManager *manager, SEL selector, NSString *identifier) {
    if ([identifier isEqualToString:WTOriginalAppGroup]) {
        NSURL *authorized = WTOriginalContainerURL(manager, selector, WTReplacementAppGroup);
        if (authorized) {
            static atomic_bool recorded;
            if (!atomic_exchange_explicit(&recorded, true, memory_order_relaxed))
                WTLog(@"native shared container resolved via %@", WTReplacementAppGroup);
            return authorized;
        }
    }
    return WTOriginalContainerURL(manager, selector, identifier);
}

BOOL WTInstallAppGroupCompatibility(void) {
    NSString *group = WTResolvedAppGroup();
    if (!group || [group isEqualToString:WTOriginalAppGroup]) return NO;

    Class type = NSFileManager.class;
    SEL selector = @selector(containerURLForSecurityApplicationGroupIdentifier:);
    Method method = class_getInstanceMethod(type, selector);
    if (!method || method_getNumberOfArguments(method) != 3) return NO;
    char returnType[8] = {0}, argumentType[8] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    method_getArgumentType(method, 2, argumentType, sizeof(argumentType));
    if (returnType[0] != '@' || argumentType[0] != '@') return NO;

    WTReplacementAppGroup = group;
    WTOriginalContainerURL = (NSURL *(*)(NSFileManager *, SEL, NSString *))method_getImplementation(method);
    class_replaceMethod(type, selector, (IMP)WTNativeContainerURL, method_getTypeEncoding(method));
    return YES;
}
