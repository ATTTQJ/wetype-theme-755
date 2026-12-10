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
        WTRequire([WTLinkedKeyName(@"5:KEY_CHANGE") isEqual:WTLinkedKeyName(@"38:[CHN_ENG]")], "match language key aliases by role");
        WTRequire(WTLinkedKeyName(@"12:Q") == nil, "preserve independent letter layouts");
        CGRect originalFirst = CGRectMake(0, 0, 30, 40), originalSecond = CGRectMake(32, 0, 30, 40);
        WTRequire(WTKeyOverlapAllowed(CGRectOffset(originalFirst, 4, 0), originalSecond, originalFirst, originalSecond), "allow narrow key overlap");
        WTRequire(!WTKeyOverlapAllowed(CGRectOffset(originalFirst, 10, 0), originalSecond, originalFirst, originalSecond), "reject substantial overlap");
        NSDictionary *linked = WTValidatedLinkedKeyLayouts(@{@"language":@[@-.1, @0, @.02, @0], @"invalid":@[@2, @0, @0, @0]});
        WTRequire([linked isEqual:@{@"language":@[@-.1, @0, @.02, @0]}], "validate linked key offsets");
        NSDictionary *look = WTValidatedKeyAppearance(@{@"1":@{@"1:A":@{@"action":@"9:DEL", @"caption":@"删除",
            @"shadow":@{@"opacity":@0, @"color":@[@0.1,@0.2,@0.3,@1], @"radius":@4, @"x":@-2, @"spread":@400}},
            @"2:B":@{@"action":@"9:DEL"}}});
        WTRequire([look[@"1"] count] == 2 && [look[@"1"][@"1:A"][@"action"] isEqual:look[@"1"][@"2:B"][@"action"]], "allow repeated source actions");
        WTRequire([look[@"1"][@"1:A"][@"shadow"][@"opacity"] isEqual:@0] && !look[@"1"][@"1:A"][@"shadow"][@"spread"], "allow transparent shadows and reject invalid sizes");
        WTRequire(!WTValidatedLinkedKeyLayouts(nil).count && !WTValidatedKeyAppearance(nil).count, "old backup defaults for linked frames and appearance");
        for (NSNumber *includeFonts in @[@NO, @YES]) {
            for (NSNumber *includeSounds in @[@NO, @YES]) {
                NSDictionary *backup = @{@"schema":@1, @"includesFonts":includeFonts, @"includesSounds":includeSounds,
                    @"settings":@{WTKeyLayouts:layout, WTKeyReplacementText:text, WTLinkedKeyLayouts:linked, WTKeyAppearance:look}};
                NSData *data = [NSPropertyListSerialization dataWithPropertyList:backup
                    format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
                WTRequire(data != nil, "serialize portable configuration");
                NSDictionary *read = [NSPropertyListSerialization propertyListWithData:data
                    options:NSPropertyListImmutable format:NULL error:NULL];
                WTRequire([WTValidatedKeyLayouts(read[@"settings"][WTKeyLayouts]) isEqual:layout], "restore key layout");
                WTRequire([WTValidatedKeyReplacementText(read[@"settings"][WTKeyReplacementText]) isEqual:text], "restore replacement text");
                WTRequire([WTValidatedKeyAppearance(read[@"settings"][WTKeyAppearance]) isEqual:look], "restore repeated actions and shadow settings");
                WTRequire([WTValidatedLinkedKeyLayouts(read[@"settings"][WTLinkedKeyLayouts]) isEqual:linked], "restore shared offsets");
            }
        }
        puts("Key layout settings tests passed");
    }
    return 0;
}
