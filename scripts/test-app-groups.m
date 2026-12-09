#import "../Sources/WTAppGroupResolver.h"
#import <libkern/OSByteOrder.h>
#import <mach/machine.h>
#import <mach-o/loader.h>

static void Require(BOOL condition, NSString *message) {
    if (condition) return;
    fprintf(stderr, "%s\n", message.UTF8String);
    exit(1);
}

static void AppendBE32(NSMutableData *data, uint32_t value) {
    uint32_t encoded = OSSwapHostToBigInt32(value);
    [data appendBytes:&encoded length:sizeof(encoded)];
}

static NSData *DER(uint8_t tag, NSData *value) {
    Require(value.length < 128, @"fixture must fit a short DER length");
    uint8_t header[] = {tag, (uint8_t)value.length};
    NSMutableData *data = [NSMutableData dataWithBytes:header length:sizeof(header)];
    [data appendData:value];
    return data;
}

static NSData *DERGroups(BOOL modern) {
    NSMutableData *pair = [DER(0x0c, [@"com.apple.security.application-groups"
                                    dataUsingEncoding:NSUTF8StringEncoding]) mutableCopy];
    [pair appendData:DER(0x30, DER(0x0c, [@"group.test.keyboard" dataUsingEncoding:NSUTF8StringEncoding]))];
    NSData *entry = DER(0x30, pair);
    if (!modern) return DER(0x31, entry);
    uint8_t version[] = {0x02, 0x01, 0x01};
    NSMutableData *value = [NSMutableData dataWithBytes:version length:sizeof(version)];
    [value appendData:DER(0xb0, entry)];
    return DER(0x70, value);
}

static void AppendBlob(NSMutableData *data, uint32_t magic, NSData *payload) {
    AppendBE32(data, magic);
    AppendBE32(data, (uint32_t)payload.length + 8);
    [data appendData:payload];
}

static NSData *SignedExecutable(NSData *xml, NSData *der) {
    uint32_t offset = der ? 28 : 20;
    NSMutableData *signature = [NSMutableData new];
    AppendBE32(signature, 0xfade0cc0);
    AppendBE32(signature, offset + (uint32_t)xml.length + 8 + (der ? (uint32_t)der.length + 8 : 0));
    AppendBE32(signature, der ? 2 : 1);
    AppendBE32(signature, 5);
    AppendBE32(signature, offset);
    if (der) {
        AppendBE32(signature, 7);
        AppendBE32(signature, offset + (uint32_t)xml.length + 8);
    }
    AppendBlob(signature, 0xfade7171, xml);
    if (der) AppendBlob(signature, 0xfade7172, der);

    struct mach_header_64 header = {.magic = MH_MAGIC_64, .cputype = CPU_TYPE_ARM64, .filetype = MH_EXECUTE,
                                    .ncmds = 1, .sizeofcmds = sizeof(struct linkedit_data_command)};
    struct linkedit_data_command command = {.cmd = LC_CODE_SIGNATURE, .cmdsize = sizeof(command),
                                            .dataoff = sizeof(header) + sizeof(command),
                                            .datasize = (uint32_t)signature.length};
    NSMutableData *file = [NSMutableData dataWithBytes:&header length:sizeof(header)];
    [file appendBytes:&command length:sizeof(command)];
    [file appendData:signature];
    return file;
}

int main(void) {
    @autoreleasepool {
        NSString *group = @"group.test.keyboard";
        NSString *extra = @"group.test.other";
        NSArray *both = @[group, extra];
        NSArray *reverse = @[extra, group];
        NSArray *targets = @[both, reverse, reverse, reverse, reverse, @[group]];
        Require([WTSelectAppGroup(targets, extra) isEqual:group], @"select the group declared by all six targets");
        Require(!WTSelectAppGroup(@[both, reverse, @[]], nil), @"every extension must declare the shared group");
        Require([WTSelectAppGroup(@[both, reverse], nil) isEqual:group], @"use the host order for multiple common groups");
        Require([WTSelectAppGroup(@[reverse, both], nil) isEqual:extra], @"extension group order must not decide the result");
        Require([WTSelectAppGroup(@[both, reverse, both], extra) isEqual:extra], @"honor the host configuration when shared by all");
        NSArray *unrelated = @[@"group.com.tencent.xin", @"group.com.tencent.wetypeconnection", group];
        Require([WTSelectAppGroup(@[unrelated, unrelated], unrelated.firstObject) isEqual:group], @"ignore auxiliary groups as the destination");
        Require([WTSelectAppGroup(@[@[WTOriginalAppGroup], @[WTOriginalAppGroup]], nil)
                  isEqual:WTOriginalAppGroup], @"allow the original primary group when signed by all");
        NSArray *newTeam = @[@[@"group.newteam.wetype"], @[@"group.newteam.wetype"]];
        Require([WTSelectAppGroup(newTeam, nil) isEqual:@"group.newteam.wetype"], @"select a new signing team's group without a build input");

        NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
        NSData *xml = [NSPropertyListSerialization dataWithPropertyList:
            @{@"com.apple.security.application-groups":@[extra]}
            format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
        Require([SignedExecutable(xml, nil) writeToURL:file atomically:YES], @"write XML fixture");
        Require([WTDeclaredAppGroups(file) isEqual:@[extra]], @"read XML-only entitlements");
        for (NSNumber *modern in @[@NO, @YES]) {
            Require([SignedExecutable(xml, DERGroups(modern.boolValue)) writeToURL:file atomically:YES], @"write DER fixture");
            NSArray *readGroups = WTDeclaredAppGroups(file);
            Require([readGroups isEqual:@[group]], [NSString stringWithFormat:@"read %@ DER before XML, got %@",
                modern.boolValue ? @"modern" : @"legacy", readGroups]);
        }
        NSData *der = DERGroups(YES);
        Require([SignedExecutable(xml, [der subdataWithRange:NSMakeRange(0, der.length - 1)])
                  writeToURL:file atomically:YES], @"write malformed DER fixture");
        Require(!WTDeclaredAppGroups(file), @"malformed DER must not fall back to XML");
        [NSFileManager.defaultManager removeItemAtURL:file error:NULL];
        puts("App Group resolver tests passed");
    }
    return 0;
}
