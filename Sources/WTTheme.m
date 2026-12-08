#import "WTTheme.h"
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <math.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <uuid/uuid.h>

#ifndef WT_APP_GROUP
#define WT_APP_GROUP ""
#endif

NSString *const WTEnabled = @"enabled";
NSString *const WTPalette = @"palette";
NSString *const WTRadius = @"radius";
NSString *const WTGap = @"gap";
NSString *const WTFont = @"font";
NSString *const WTIcons = @"icons";

NSDictionary<NSString *, NSNumber *> *WTDefaults(void) {
    return @{WTEnabled:@NO, WTPalette:@1, WTRadius:@9, WTGap:@0, WTFont:@0, WTIcons:@0};
}

static NSURL *WTSettingsURL(void) {
    NSString *group = [NSString stringWithUTF8String:WT_APP_GROUP];
    if (group.length == 0) return nil;
    NSURL *container = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group];
    return [container URLByAppendingPathComponent:@"WeTypeTheme-v1.plist" isDirectory:NO];
}

BOOL WTStoreAvailable(void) {
    return WTSettingsURL() != nil;
}

NSDictionary<NSString *, NSNumber *> *WTReadSettings(void) {
    NSURL *url = WTSettingsURL();
    NSDictionary *saved = url ? [NSDictionary dictionaryWithContentsOfURL:url] : nil;
    if (![saved isKindOfClass:NSDictionary.class]) return WTDefaults();
    NSMutableDictionary *valid = [WTDefaults() mutableCopy];
    NSDictionary *maximum = @{WTEnabled:@1, WTPalette:@2, WTRadius:@14, WTGap:@3, WTFont:@2, WTIcons:@1};
    for (NSString *key in valid.allKeys) {
        NSNumber *number = saved[key];
        if ([number isKindOfClass:NSNumber.class] && isfinite(number.doubleValue) &&
            number.doubleValue >= 0 && number.doubleValue <= [maximum[key] doubleValue]) {
            valid[key] = number;
        }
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

__attribute__((constructor))
static void WTInitialize(void) {
    @autoreleasepool {
        NSString *identifier = WTExecutableUUID();
        if ([identifier isEqualToString:@"62ec1123-d4e8-3bb1-8492-d6401f7cb849"]) {
            NSLog(@"[WeTypeTheme 0.1.1] loaded in wxkb");
            WTInstallAppEntry();
        } else if ([identifier isEqualToString:@"ad7af39b-5998-3eb3-895e-0cc0d79fa87e"]) {
            NSLog(@"[WeTypeTheme 0.1.1] loaded in wxkb_plugin");
            WTInstallKeyboardTheme();
        } else {
            NSLog(@"[WeTypeTheme 0.1.1] unsupported executable UUID: %@", identifier ?: @"unavailable");
        }
    }
}
