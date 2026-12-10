#import "../Sources/WTKeyLayout.h"
#import <math.h>

static void WTRequire(BOOL check, const char *message) {
    if (check) return;
    fprintf(stderr, "%s\n", message);
    exit(1);
}

int main(void) {
    @autoreleasepool {
        NSArray *rect = WTKeyLayoutRectValues(CGRectMake(.1, .2, .2, .3));
        WTRequire(CGRectEqualToRect(WTKeyLayoutRect(rect), CGRectMake(.1, .2, .2, .3)), "rectangle round trip");
        WTRequire(CGRectIsNull(WTKeyLayoutRect(@[@0.9, @0, @0.2, @0.2])), "out-of-bounds rectangle");
        WTRequire(CGRectIsNull(WTKeyLayoutRect(@[@(NAN), @0, @0.2, @0.2])), "nonfinite rectangle");
        WTRequire(CGRectIsNull(WTKeyLayoutRect(@[@0, @0, @0, @0.2])), "empty rectangle");
        WTRequire(WTValidatedKeyLayouts(nil).count == 0 && WTValidatedKeyReplacementText(nil).count == 0, "old backup defaults");
        NSDictionary *layout = WTValidatedKeyLayouts(@{@"1":@{@"12:Q":rect, @"other":@[@1]}, @"2":@[]});
        NSDictionary *text = WTValidatedKeyReplacementText(@{@"1":@{@"12:Q":@"🙂中文", @"other":@"换\n行"}});
        WTRequire([layout isEqual:@{@"1":@{@"12:Q":rect}}], "discard malformed geometry");
        WTRequire([text isEqual:@{@"1":@{@"12:Q":@"🙂中文"}}], "filter invalid replacement strings");
        for (NSNumber *includeFonts in @[@NO, @YES]) {
            for (NSNumber *includeSounds in @[@NO, @YES]) {
                NSDictionary *backup = @{@"schema":@1, @"includesFonts":includeFonts, @"includesSounds":includeSounds,
                    @"settings":@{WTKeyLayouts:layout, WTKeyReplacementText:text}};
                NSData *data = [NSPropertyListSerialization dataWithPropertyList:backup
                    format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
                WTRequire(data != nil, "serialize portable configuration");
                NSDictionary *read = [NSPropertyListSerialization propertyListWithData:data
                    options:NSPropertyListImmutable format:NULL error:NULL];
                WTRequire([WTValidatedKeyLayouts(read[@"settings"][WTKeyLayouts]) isEqual:layout], "restore key layout");
                WTRequire([WTValidatedKeyReplacementText(read[@"settings"][WTKeyReplacementText]) isEqual:text], "restore replacement text");
            }
        }
        puts("Key layout settings tests passed");
    }
    return 0;
}
