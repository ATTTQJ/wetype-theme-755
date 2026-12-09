#import "WTAppGroupResolver.h"
#import <libkern/OSByteOrder.h>
#import <mach/machine.h>
#import <mach-o/loader.h>
#import <mach-o/fat.h>

static NSString *const WTAppGroupsEntitlement = @"com.apple.security.application-groups";
NSString *const WTOriginalAppGroup = @"group.com.tencent.wetype";

static uint32_t WTGroupBE32(const uint8_t *bytes) {
    return OSReadBigInt32(bytes, 0);
}

static NSData *WTReadGroupFileRange(NSFileHandle *handle, uint64_t offset, NSUInteger length) {
    if (![handle seekToOffset:offset error:NULL]) return nil;
    NSData *data = [handle readDataUpToLength:length error:NULL];
    return data.length == length ? data : nil;
}

static NSData *WTReadARMGroupSignature(NSFileHandle *handle, uint64_t start, uint64_t length) {
    if (length < sizeof(struct mach_header_64)) return nil;
    NSData *headerBytes = WTReadGroupFileRange(handle, start, sizeof(struct mach_header_64));
    if (!headerBytes) return nil;
    struct mach_header_64 header;
    memcpy(&header, headerBytes.bytes, sizeof(header));
    if (header.magic != MH_MAGIC_64 || header.cputype != CPU_TYPE_ARM64 || header.filetype != MH_EXECUTE ||
        header.sizeofcmds > length - sizeof(header) || header.sizeofcmds > 1024 * 1024 ||
        header.ncmds > header.sizeofcmds / sizeof(struct load_command)) return nil;

    NSData *commands = WTReadGroupFileRange(handle, start + sizeof(header), header.sizeofcmds);
    if (!commands) return nil;
    const uint8_t *bytes = commands.bytes;
    NSUInteger offset = 0;
    for (uint32_t i = 0; i < header.ncmds; i++) {
        struct load_command command;
        if (commands.length - offset < sizeof(command)) return nil;
        memcpy(&command, bytes + offset, sizeof(command));
        if (command.cmdsize < sizeof(command) || command.cmdsize > commands.length - offset) return nil;
        if (command.cmd == LC_CODE_SIGNATURE) {
            struct linkedit_data_command signature;
            if (command.cmdsize != sizeof(signature)) return nil;
            memcpy(&signature, bytes + offset, sizeof(signature));
            if (signature.dataoff > length || signature.datasize > length - signature.dataoff ||
                signature.datasize < 12 || signature.datasize > 16 * 1024 * 1024) return nil;
            return WTReadGroupFileRange(handle, start + signature.dataoff, signature.datasize);
        }
        offset += command.cmdsize;
    }
    return nil;
}

static NSData *WTReadGroupSignature(NSFileHandle *handle, uint64_t size) {
    if (size < sizeof(struct mach_header_64)) return nil;
    NSData *prefix = WTReadGroupFileRange(handle, 0, sizeof(struct fat_header));
    if (!prefix) return nil;
    const uint8_t *bytes = prefix.bytes;
    uint32_t magic = WTGroupBE32(bytes);
    if (magic != FAT_MAGIC && magic != FAT_MAGIC_64) return WTReadARMGroupSignature(handle, 0, size);

    uint32_t count = WTGroupBE32(bytes + 4);
    BOOL wide = magic == FAT_MAGIC_64;
    NSUInteger stride = wide ? sizeof(struct fat_arch_64) : sizeof(struct fat_arch);
    if (count == 0 || count > 32 || count * stride > size - sizeof(struct fat_header)) return nil;
    NSData *architectures = WTReadGroupFileRange(handle, sizeof(struct fat_header), count * stride);
    if (!architectures) return nil;
    const uint8_t *arch = architectures.bytes;
    for (uint32_t i = 0; i < count; i++, arch += stride) {
        if (WTGroupBE32(arch) != CPU_TYPE_ARM64) continue;
        uint64_t start = wide ? OSReadBigInt64(arch, 8) : WTGroupBE32(arch + 8);
        uint64_t length = wide ? OSReadBigInt64(arch, 16) : WTGroupBE32(arch + 12);
        if (start > size || length > size - start) return nil;
        return WTReadARMGroupSignature(handle, start, length);
    }
    return nil;
}

static NSArray<NSString *> *WTValidGroupArray(id value) {
    if (![value isKindOfClass:NSArray.class]) return nil;
    static NSCharacterSet *invalid;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        invalid = [[NSCharacterSet characterSetWithCharactersInString:
                    @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"] invertedSet];
    });
    NSMutableOrderedSet<NSString *> *groups = [NSMutableOrderedSet orderedSet];
    for (id item in value) {
        if (![item isKindOfClass:NSString.class]) return nil;
        NSString *name = item;
        if (![name hasPrefix:@"group."] || name.length < 7 || name.length > 180 ||
            [name rangeOfCharacterFromSet:invalid].location != NSNotFound) continue;
        [groups addObject:name];
    }
    return groups.array;
}

typedef struct {
    const uint8_t *bytes;
    NSUInteger length;
} WTDERBytes;

static BOOL WTNextDEREntry(WTDERBytes *entries, uint8_t *tag, WTDERBytes *value) {
    if (entries->length < 2) return NO;
    const uint8_t *bytes = entries->bytes;
    *tag = bytes[0];
    NSUInteger header = 2, length = bytes[1];
    if (length & 0x80) {
        NSUInteger count = length & 0x7f;
        if (count == 0 || count > sizeof(length) || count > entries->length - header) return NO;
        length = 0;
        for (NSUInteger i = 0; i < count; i++) length = (length << 8) | bytes[header++];
    }
    if (length > entries->length - header) return NO;
    *value = (WTDERBytes){bytes + header, length};
    entries->bytes += header + length;
    entries->length -= header + length;
    return YES;
}

static NSString *WTDERString(uint8_t tag, WTDERBytes value) {
    if ((tag != 0x0c && tag != 0x16 && tag != 0x13) || value.length > 512) return nil;
    return [[NSString alloc] initWithBytes:value.bytes length:value.length encoding:NSUTF8StringEncoding];
}

static NSArray<NSString *> *WTGroupsFromDER(NSData *data) {
    WTDERBytes remaining = {data.bytes, data.length}, entries, value;
    uint8_t tag = 0;
    if (!WTNextDEREntry(&remaining, &tag, &entries) || remaining.length) return nil;
    if (tag == 0x70) {
        if (!WTNextDEREntry(&entries, &tag, &value) || tag != 0x02) return nil;
        if (!WTNextDEREntry(&entries, &tag, &value) || tag != 0xb0 || entries.length) return nil;
        entries = value;
    } else if (tag != 0x31) {
        return nil;
    }

    NSArray *groups = nil;
    while (entries.length) {
        WTDERBytes pair;
        if (!WTNextDEREntry(&entries, &tag, &pair) || tag != 0x30) return nil;
        if (!WTNextDEREntry(&pair, &tag, &value)) return nil;
        if (![WTDERString(tag, value) isEqual:WTAppGroupsEntitlement]) continue;
        if (groups || !WTNextDEREntry(&pair, &tag, &value) || tag != 0x30 || pair.length) return nil;
        NSMutableArray *names = [NSMutableArray new];
        WTDERBytes namesBytes = value;
        while (namesBytes.length) {
            if (!WTNextDEREntry(&namesBytes, &tag, &value)) return nil;
            NSString *name = WTDERString(tag, value);
            if (!name) return nil;
            [names addObject:name];
        }
        groups = WTValidGroupArray(names);
    }
    return groups ?: @[];
}

static NSArray<NSString *> *WTGroupsFromSignature(NSData *signature) {
    if (signature.length < 12) return nil;
    const uint8_t *bytes = signature.bytes;
    NSUInteger size = WTGroupBE32(bytes + 4);
    NSUInteger count = WTGroupBE32(bytes + 8);
    if (WTGroupBE32(bytes) != 0xfade0cc0 || size < 12 || size > signature.length ||
        count > (size - 12) / 8) return nil;

    NSData *xml = nil;
    NSData *der = nil;
    for (NSUInteger i = 0; i < count; i++) {
        uint32_t slot = WTGroupBE32(bytes + 12 + i * 8);
        if (slot != 5 && slot != 7) continue;
        NSUInteger offset = WTGroupBE32(bytes + 16 + i * 8);
        if (offset < 12 + count * 8 || offset > size - 8) return nil;
        NSUInteger length = WTGroupBE32(bytes + offset + 4);
        uint32_t magic = WTGroupBE32(bytes + offset);
        if (length < 8 || length > size - offset || magic != (slot == 5 ? 0xfade7171 : 0xfade7172)) return nil;
        NSData *payload = [signature subdataWithRange:NSMakeRange(offset + 8, length - 8)];
        if (slot == 7) {
            if (der) return nil;
            der = payload;
        } else {
            if (xml) return nil;
            xml = payload;
        }
    }
    if (der) return WTGroupsFromDER(der);
    if (!xml) return @[];
    id entitlements = [NSPropertyListSerialization propertyListWithData:xml options:NSPropertyListImmutable
                                                                 format:NULL error:NULL];
    if (![entitlements isKindOfClass:NSDictionary.class]) return nil;
    return WTValidGroupArray(entitlements[WTAppGroupsEntitlement] ?: @[]);
}

NSArray<NSString *> *WTDeclaredAppGroups(NSURL *executable) {
    if (!executable) return nil;
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:executable error:NULL];
    if (!handle) return nil;
    unsigned long long size = 0;
    NSData *signature = [handle seekToEndReturningOffset:&size error:NULL] ? WTReadGroupSignature(handle, size) : nil;
    [handle closeAndReturnError:NULL];
    return signature ? WTGroupsFromSignature(signature) : nil;
}

static BOOL WTPrimaryGroupCandidate(NSString *group) {
    return ![group hasPrefix:@"group.com.tencent."] || [group isEqualToString:WTOriginalAppGroup];
}

NSString *WTSelectAppGroup(NSArray<NSArray<NSString *> *> *targetGroups, NSString *hostConfiguredGroup) {
    NSArray<NSString *> *hostGroups = targetGroups.firstObject;
    if (!hostGroups.count) return nil;
    NSMutableSet<NSString *> *common = [NSMutableSet setWithArray:hostGroups];
    for (NSArray<NSString *> *groups in targetGroups) {
        [common intersectSet:[NSSet setWithArray:groups]];
        if (!common.count) return nil;
    }
    if ([hostConfiguredGroup isKindOfClass:NSString.class] && WTPrimaryGroupCandidate(hostConfiguredGroup) &&
        [common containsObject:hostConfiguredGroup])
        return hostConfiguredGroup;
    for (NSString *group in hostGroups) {
        if (WTPrimaryGroupCandidate(group) && [common containsObject:group]) return group;
    }
    return nil;
}

static NSString *WTGroupDiscoveryStatus;

NSString *WTResolvedAppGroup(void) {
    static NSString *resolved;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSBundle *running = NSBundle.mainBundle;
        NSURL *bundle = running.bundleURL;
        const BOOL extensionProcess = [bundle.pathExtension isEqual:@"appex"];
        NSURL *plugins = extensionProcess ? [bundle URLByDeletingLastPathComponent] : [bundle URLByAppendingPathComponent:@"PlugIns" isDirectory:YES];
        NSURL *hostURL = extensionProcess ? [plugins URLByDeletingLastPathComponent] : bundle;
        if (![hostURL.pathExtension isEqual:@"app"] || ![plugins.lastPathComponent isEqual:@"PlugIns"]) {
            WTGroupDiscoveryStatus = @"unsupported_bundle_layout";
            return;
        }
        NSBundle *host = extensionProcess ? [NSBundle bundleWithURL:hostURL] : running;
        NSArray *main = WTDeclaredAppGroups(host.executableURL);
        NSArray<NSURL *> *entries = [NSFileManager.defaultManager contentsOfDirectoryAtURL:plugins
            includingPropertiesForKeys:nil options:0 error:NULL];
        if (!main || !entries) {
            WTGroupDiscoveryStatus = @"signed_groups_unreadable";
            return;
        }
        NSMutableArray<NSArray<NSString *> *> *targets = [NSMutableArray arrayWithObject:main];
        for (NSURL *entry in entries) {
            if (![entry.pathExtension isEqual:@"appex"]) continue;
            NSArray *groups = WTDeclaredAppGroups([NSBundle bundleWithURL:entry].executableURL);
            if (!groups) {
                WTGroupDiscoveryStatus = [@"signed_groups_unreadable:" stringByAppendingString:entry.lastPathComponent];
                return;
            }
            [targets addObject:groups];
        }
        if (targets.count < 2) {
            WTGroupDiscoveryStatus = @"no_app_extensions";
            return;
        }
        resolved = WTSelectAppGroup(targets, host.infoDictionary[@"WXKBAppGroupIdentifier"]);
        WTGroupDiscoveryStatus = resolved ? @"shared_signed_group" : @"no_common_signed_group";
    });
    return resolved;
}

NSString *WTAppGroupResolutionStatus(void) {
    WTResolvedAppGroup();
    return WTGroupDiscoveryStatus;
}
