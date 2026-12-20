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
        NSString *zh = WTIndividualKeyColorKey(@"5", @"17:[KEY_CHANGE]", NO, @"tint");
        NSString *en = WTIndividualKeyColorKey(@"4", @"ini:CHANGE", NO, @"tint");
        NSDictionary *onePanel = @{zh:@[@1,@0,@0,@1]};
        WTRequire([WTResolvedKeyColorKey(onePanel, @"4", @"38:[CHN_ENG]", NO, @"tint") isEqual:zh],
                  "English state inherits Chinese ink despite numeric tag and alias");
        WTRequire([WTResolvedKeyColorKey(@{zh:@1, en:@2}, @"4", @"11:CHANGE", NO, @"tint") isEqual:en],
                  "explicit English override wins");
        WTRequire([WTResolvedKeyColorKey(@{en:@1}, @"5", @"17:KEY_CHANGE", NO, @"tint") isEqual:en],
                  "inherit English ink on Chinese panel");
        WTRequire(![WTResolvedKeyColorKey(onePanel, @"4", @"ini:CHANGE", YES, @"tint") isEqual:zh] &&
                  ![WTResolvedKeyColorKey(onePanel, @"4", @"ini:CHANGE", NO, @"fill") isEqual:zh] &&
                  ![WTResolvedKeyColorKey(onePanel, @"1", @"ini:CHANGE", NO, @"tint") isEqual:zh],
                  "do not mix appearances, roles, or unrelated panels");
        WTRequire([WTPanelFunctionSlot(@"1", @"ini:ABC") isEqual:@"language"] &&
                  [WTPanelFunctionSlot(@"6", @"ini:ABC") isEqual:@"language"] &&
                  [WTPanelFunctionSlot(@"2", @"ini:ABC") isEqual:@"letters"], "panel-dependent ABC key");
        WTRequire([WTResolvedKeyColorKey(@{en:@1}, @"1", @"8:KEY_ABC", NO, @"tint") isEqual:en],
                  "T9 language key shares the English state's tint");
        WTRequire([WTKeyFunctionSlot(@"12:[KEY_BACK]") isEqual:@"back"], "recognize symbol page arrow");
        NSMutableArray *english = [NSMutableArray arrayWithObject:@"38:[CHN_ENG]"];
        for (unichar letter = 'a'; letter <= 'z'; letter++)
            [english addObject:[NSString stringWithFormat:@"%u:%C", letter - 'a' + 70, letter]];
        NSDictionary *roles = WTQWERTYKeyRoles(english);
        NSDictionary *swap = @{@"panel":@"7", @"keys":@[@"5:KEY_CHANGE", @"12:A"], @"linked":@YES, @"keepColors":@YES};
        NSArray *swaps = WTValidatedKeySwaps(@[swap]);
        WTRequire([swaps isEqual:@[swap]], "validate linked swap and persistent color behavior");
        WTRequire([WTKeySwapPair(swap, @"8", english, roles) isEqual:@[@"38:[CHN_ENG]", @"70:a"]], "move both keys across language panels");
        WTRequire([WTKeySwapPair(swap, @"7", @[@"5:KEY_CHANGE", @"12:A"], nil) isEqual:swap[@"keys"]], "honor exact keys on the source panel");
        NSMutableDictionary *local = [swap mutableCopy];
        local[@"linked"] = @NO;
        WTRequire(WTKeySwapPair(local, @"8", english, roles) == nil, "keep a local swap on its own panel");
        [english removeLastObject];
        WTRequire(!WTQWERTYKeyRoles(english), "ignore incomplete or non-QWERTY destination panel");
        WTRequire(!WTValidatedKeySwaps(@[ @{@"panel":@"7", @"keys":@[@"12:A", @"12:A"], @"linked":@YES, @"keepColors":@NO} ]).count,
                  "reject a swap with two identical keys");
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
        NSDictionary *shadow = WTValidatedShadow(@{@"followCorner":@NO, @"corner":@8, @"spread":@4, @"opacity":@0});
        WTRequire([shadow[@"followCorner"] isEqual:@NO] && [shadow[@"corner"] isEqual:@8] && [shadow[@"opacity"] isEqual:@0],
                  "preserve manual corner and fully transparent shadow");
        WTRequire(!WTValidatedShadow(@{@"corner":@90, @"followCorner":@2}).count && !WTValidatedShadow(nil).count && !WTValidatedKeySwaps(nil).count,
                  "reject invalid shadow values and default legacy backup fields");
        NSString *colorKey = WTIndividualKeyColorKey(@"8", @"70:a", YES, @"pressed");
        NSDictionary *colors = @{colorKey:@[@1, @0, @0, @0]};
        WTRequire([WTResourceKeyID(@"70:[KEY_a]") isEqual:@"ini:A"] && [WTResourceKeyID(@"[KEY_:]") isEqual:@"ini::"],
                  "match native key aliases without dropping punctuation");
        NSString *previewColor = WTIndividualKeyColorKey(@"8", @"ini:A", YES, @"pressed");
        NSDictionary *offlineColors = @{previewColor:@[@1, @0, @0, @0]};
        WTRequire([WTIndividualKeyColorStorageKey(offlineColors, @"8", @"70:a", YES, @"pressed") isEqual:previewColor],
                  "apply a style set before the native panel was opened");
        WTRequire([WTIndividualKeyColorStorageKey(colors, @"8", @"70:a", YES, @"pressed") isEqual:colorKey],
                  "preserve an existing exact key style");
        WTRequire([WTKeyShadowStorageKey(@{@"ini:A":@{@"shadow":shadow}}, @"70:a") isEqual:@"ini:A"],
                  "resolve a preview shadow on the native key");
        for (NSNumber *includeFonts in @[@NO, @YES]) {
            for (NSNumber *includeSounds in @[@NO, @YES]) {
                NSDictionary *backup = @{@"schema":@1, @"includesFonts":includeFonts, @"includesSounds":includeSounds,
                    @"settings":@{WTKeyLayouts:layout, WTKeyReplacementText:text, WTLinkedKeyLayouts:linked, WTKeyAppearance:look,
                                  WTKeySwaps:swaps, WTGlobalKeyShadow:shadow, WTKeyColorMode:@NO, WTKeyShadowMode:@YES, @"customColors":colors}};
                NSData *data = [NSPropertyListSerialization dataWithPropertyList:backup
                    format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
                WTRequire(data != nil, "serialize portable configuration");
                NSDictionary *read = [NSPropertyListSerialization propertyListWithData:data
                    options:NSPropertyListImmutable format:NULL error:NULL];
                WTRequire([WTValidatedKeyLayouts(read[@"settings"][WTKeyLayouts]) isEqual:layout], "restore key layout");
                WTRequire([WTValidatedKeyReplacementText(read[@"settings"][WTKeyReplacementText]) isEqual:text], "restore replacement text");
                WTRequire([WTValidatedKeyAppearance(read[@"settings"][WTKeyAppearance]) isEqual:look], "restore repeated actions and shadow settings");
                WTRequire([WTValidatedLinkedKeyLayouts(read[@"settings"][WTLinkedKeyLayouts]) isEqual:linked], "restore shared offsets");
                WTRequire([WTValidatedKeySwaps(read[@"settings"][WTKeySwaps]) isEqual:swaps], "restore paired swaps and color options");
                WTRequire([WTValidatedShadow(read[@"settings"][WTGlobalKeyShadow]) isEqual:shadow], "restore overall shadow");
                WTRequire([read[@"settings"][@"customColors"] isEqual:colors] && [read[@"settings"][WTKeyColorMode] isEqual:@NO] &&
                    [read[@"settings"][WTKeyShadowMode] isEqual:@YES], "restore both modes and individual transparent colors");
            }
        }
        puts("Key layout settings tests passed");
    }
    return 0;
}
