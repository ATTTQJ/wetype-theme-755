#import "../Sources/WTKeyLayout.h"
#import <math.h>
#import <TargetConditionals.h>
#if TARGET_OS_OSX
#define CGRectValue rectValue
#define valueWithCGRect valueWithRect
#else
#import <UIKit/UIKit.h>
#endif

static void WTRequire(BOOL check, const char *message) {
    if (check) return;
    fprintf(stderr, "%s\n", message);
    exit(1);
}

static void WTTestGeometry(void) {
    CGRect bounds = CGRectMake(10, 20, 200, 100);
    CGRect first = CGRectMake(10, 20, 40, 40), second = CGRectMake(60, 20, 40, 40);
    NSDictionary *base = @{@"1:A":[NSValue valueWithCGRect:first], @"2:B":[NSValue valueWithCGRect:second]};
    NSArray *keys = base.allKeys;
    NSMutableDictionary *mutable = [base mutableCopy];
    NSDictionary *unchanged = WTResolveKeyGeometry(bounds, @"5", mutable, @{}, @{}, @[], nil, nil, nil);
    [mutable removeAllObjects];
    WTRequire([unchanged isEqual:base] && !WTResolveKeyGeometry(CGRectZero, @"5", base, @{}, @{}, @[], nil, nil, nil),
              "no-custom-layout fast path returns an independent result and retains invalid-board guard");
    WTRequire([WTLiveKey(@"ini:A", keys) isEqual:@"1:A"] && [WTLiveKey(@"87:KEY_B", keys) isEqual:@"2:B"],
              "resolve unique imported keys");
    WTRequire(!WTLiveKey(@"ini:X", @[@"1:X", @"2:X"]) &&
              !WTLocalKeyMap(@{@"1:X":@1, @"2:X":@2}, @[@"3:X"]).count, "reject ambiguous geometry");
    NSArray *wide = @[@0, @.5, @.75, @.5];
    NSDictionary *layout = @{@"ini:A":wide};
    NSMutableDictionary *sources = [NSMutableDictionary new], *colors = [NSMutableDictionary new];
    NSDictionary *swap = @{@"panel":@"5", @"keys":@[@"ini:A", @"ini:B"], @"linked":@NO, @"keepColors":@YES};
    NSDictionary<NSString *, NSValue *> *frames = WTResolveKeyGeometry(bounds, @"5", base, layout, @{},
        @[swap], swap, sources, colors);
    WTRequire(frames && CGRectEqualToRect(frames[@"1:A"].CGRectValue, second) &&
              CGRectEqualToRect(frames[@"2:B"].CGRectValue, CGRectMake(10, 70, 150, 50)) &&
              [sources[@"2:B"] isEqual:@"1:A"] && [colors isEqual:sources],
              "span empty columns before applying a swap, including non-zero origins");
    WTRequire(!WTResolveKeyGeometry(bounds, @"5", base, @{@"1:A":@[@0,@0,@.6,@.4]}, @{}, @[], nil, nil, nil),
              "reject overlapping keys");
    WTRequire(!WTResolveKeyGeometry(bounds, @"5", base, @{@"1:A":@[@0,@0,@.08,@.4]}, @{}, @[], nil, nil, nil),
              "reject tiny keys");
    WTRequire(CGRectEqualToRect(WTLayoutScale(WTLayoutNormalize(first, bounds), bounds), first), "scale round trip");
    {
        // Actual preview: normalized EDGES round to four decimals independently.
        // Include nonzero bounds and an explicit small but real user edit.
        CGRect board = CGRectMake(10, 5, 393, 179);
        CGRect raw = CGRectMake(33.8, 59.2, 35.9, 38.5), norm = WTLayoutNormalize(raw, board);
        CGFloat l = round(CGRectGetMinX(norm)*10000)/10000, t = round(CGRectGetMinY(norm)*10000)/10000;
        CGFloat r = round(CGRectGetMaxX(norm)*10000)/10000, b = round(CGRectGetMaxY(norm)*10000)/10000;
        CGRect saved = CGRectMake(l,t,r-l,b-t), decoded = WTLayoutScale(saved, board);
        WTRequire(!CGRectEqualToRect(raw, decoded) && CGRectEqualToRect(raw, WTCanonicalCatalogFrame(decoded, raw, board)),
                  "catalog capture does not create a custom hit region on an unchanged key");
        frames = WTResolveKeyGeometry(board, @"5", @{@"1:A":[NSValue valueWithCGRect:raw]},
            @{@"1:A":WTKeyLayoutRectValues(saved)}, @{}, @[], nil, nil, nil);
        WTRequire(frames && CGRectEqualToRect(frames[@"1:A"].CGRectValue, raw),
                  "stored editor snapshot follows the native fuzzy hit-test path");
        CGRect adjusted = CGRectOffset(decoded,.001,0);
        WTRequire(CGRectEqualToRect(adjusted,WTCanonicalCatalogFrame(adjusted,raw,board)) &&
                  CGRectEqualToRect(CGRectOffset(raw,1,0),WTCanonicalCatalogFrame(CGRectOffset(raw,1,0),raw,board)),
                  "keep intentional fractional and one-point edits");
    }
    CGRect compact = WTKeyCapRect(first, 2, 75);
    WTRequire(CGRectEqualToRect(WTKeyCapRect(first, 2, 100), CGRectInset(first, 2, 2)) &&
              CGRectEqualToRect(compact, CGRectMake(16.5, 26.5, 27, 27)) &&
              CGRectGetMidX(compact) == CGRectGetMidX(first) && CGRectGetMidY(compact) == CGRectGetMidY(first),
              "centered cap size preserves spacing and original key geometry");
    CGRect wideCap = WTKeyCapRect(CGRectMake(15, 80, 160, 30), 3, 75);
    WTRequire(CGRectContainsRect(CGRectMake(15, 80, 160, 30), wideCap) &&
              CGRectGetWidth(wideCap) > CGRectGetHeight(wideCap) &&
              CGRectEqualToRect(WTKeyCapRect(first, 2, 0), WTKeyCapRect(first, 2, 100)),
              "wide keys shrink within their own footprint and unvalidated settings keep full size");
    CGRect a = CGRectMake(20, 20, 30, 30), b = CGRectMake(60, 20, 30, 30);
    NSDictionary<NSString *, NSValue *> *cells = WTKeyCapCells(@{@"A":[NSValue valueWithCGRect:a], @"B":[NSValue valueWithCGRect:b]}, CGRectMake(0,0,120,80));
    CGRect largerA = WTKeyCapRectInCell(a, 0, 150, cells[@"A"].CGRectValue);
    CGRect largerB = WTKeyCapRectInCell(b, 0, 150, cells[@"B"].CGRectValue);
    WTRequire(CGRectGetWidth(largerA) == 40 && CGRectGetHeight(largerA) == 45 &&
              CGRectGetMidX(largerA) == CGRectGetMidX(a) && CGRectGetMidY(largerA) == CGRectGetMidY(a) &&
              CGRectGetMaxX(largerA) <= CGRectGetMinX(largerB), "genuine larger caps split free space and keep both centers");
    CGRect filled = WTKeyCapRectInCell(a, 0, 150, a);
    WTRequire(CGRectEqualToRect(filled, a) && CGRectGetWidth(WTKeyCapRect(a,2,50)) == 13 &&
              CGRectEqualToRect(a, WTKeyTouchFrame(a,nil)), "occupied cells cap enlargement; 50 percent preserves the unchanged touch frame");
    CGRect diagonal = CGRectMake(60,60,30,30);
    cells = WTKeyCapCells(@{@"A":[NSValue valueWithCGRect:a], @"C":[NSValue valueWithCGRect:diagonal]}, CGRectMake(0,0,120,120));
    CGRect largerC = WTKeyCapRectInCell(diagonal,0,150,cells[@"C"].CGRectValue);
    largerA = WTKeyCapRectInCell(a,0,150,cells[@"A"].CGRectValue);
    WTRequire(CGRectIsEmpty(CGRectIntersection(largerA,largerC)), "diagonal caps share a divider rather than overlapping corners");
    // A large board exercises the spill buffer. Gaps split at the midpoint;
    // an empty native key must not shrink a neighboring cell.
    NSMutableDictionary *grid = [NSMutableDictionary new];
    for (NSUInteger y = 0; y < 10; y++) for (NSUInteger x = 0; x < 10; x++) {
        NSString *name = [NSString stringWithFormat:@"%lu:%lu", (unsigned long)y, (unsigned long)x];
        grid[name] = [NSValue valueWithCGRect:CGRectMake(x*20+2, y*20+2, 16, 16)];
    }
    grid[@"empty"] = [NSValue valueWithCGRect:CGRectZero];
    cells = WTKeyCapCells(grid, CGRectMake(0,0,200,200));
    WTRequire(cells.count == 100 && !cells[@"empty"] && !WTKeyCapCells(grid, CGRectZero).count,
              "empty frames and board are excluded");
    for (NSUInteger y = 0; y < 10; y++) for (NSUInteger x = 0; x < 10; x++) {
        NSString *name = [NSString stringWithFormat:@"%lu:%lu", (unsigned long)y, (unsigned long)x];
        WTRequire(CGRectEqualToRect(cells[name].CGRectValue, CGRectMake(x*20,y*20,20,20)),
                  "unpacked large-board geometry is identical");
    }
    NSDictionary *board = @{@"1:SPACE":[NSValue valueWithCGRect:first], @"2:CHANGE":[NSValue valueWithCGRect:second]};
    NSDictionary *rules = @{@"5":@{@"ini:CHANGE":@"space"}, @"1":@{@"ini:ABC":@"space"}};
    WTRequire([WTValidatedRemovals(rules) isEqual:rules] &&
              !WTValidatedRemovals(@{@"3":@{@"ini:ABC":@"space"}}).count, "distinguish language and numeric back keys");
    NSDictionary *removed = WTLocalRemovals(rules[@"5"], board.allKeys);
    NSDictionary<NSString *, NSValue *> *expanded = WTVisibleKeyGeometry(bounds, @"5", board, @{}, @{}, @[], nil, nil, nil, removed);
    WTRequire(CGRectEqualToRect(expanded[@"1:SPACE"].CGRectValue, CGRectUnion(first,second)) &&
              CGRectEqualToRect(expanded[@"2:CHANGE"].CGRectValue,second), "reclaim language key while retaining its native frame");
    NSDictionary<NSString *, NSValue *> *gap = WTVisibleKeyGeometry(bounds, @"5", board, @{}, @{}, @[], nil, nil, nil,
        @{@"2:CHANGE":@"gap"});
    WTRequire([gap isEqual:board] && !WTLocalRemovals(@{@"ini:A":@"gap"}, @[@"1:A"]).count &&
              !WTLocalRemovals(@{@"ini:A":@"gap"}, @[@"1:A",@"2:A"]).count, "blank spot, whole panel and duplicate safeguards");
    WTRequire(WTVisibleKeyGeometry(bounds, @"5", base, @{@"1:A":@[@0,@0,@.6,@.4]}, @{}, @[], nil, nil, nil,
        @{@"2:B":@"gap"}) != nil, "a visible key may extend into a removed neighbor");
    NSArray *touch = @[@.25,@.25,@.5,@.5];
    NSDictionary *areas = WTValidatedHitAreas(@{@"5":@{@"1:A":touch, @"2:B":@[@0,@0,@.49,@1]}});
    WTRequire([areas isEqual:@{@"5":@{@"1:A":touch}}], "filter excessively small touch regions");
    // Compare the optimized one-pass validator against the old two-pass
    // behavior, including limits where rejected hit regions consume a slot.
    NSMutableDictionary *many = [NSMutableDictionary new];
    for (NSUInteger p = 0; p < 52; p++) {
        NSMutableDictionary *entries = [NSMutableDictionary new];
        for (NSUInteger k = 0; k < 100; k++)
            entries[[NSString stringWithFormat:@"key%lu", (unsigned long)k]] = p % 2 && k % 2 ? touch : @[@0,@0,@.49,@1];
        many[[NSString stringWithFormat:@"panel%lu", (unsigned long)p]] = [entries copy];
    }
    NSDictionary *layouts = WTValidatedKeyLayouts(many);
    NSMutableDictionary *filtered = [NSMutableDictionary new];
    for (NSString *panel in layouts) {
        NSMutableDictionary *hits = [NSMutableDictionary new];
        for (NSString *name in layouts[panel]) {
            NSArray *item = layouts[panel][name];
            CGRect rect = WTKeyLayoutRect(item);
            if (rect.size.width >= .5 && rect.size.height >= .5) hits[name] = item;
        }
        if (hits.count) filtered[panel] = hits;
    }
    WTRequire([WTValidatedHitAreas(many) isEqual:filtered], "preserve panel and key quotas before filtering hit areas");
    CGRect hit = WTKeyTouchFrame(first, touch);
    WTRequire(CGRectContainsRect(first, hit) && hit.size.height == 22 && hit.size.width == 20 &&
              CGRectGetMidX(hit) == CGRectGetMidX(first) && CGRectGetMidY(hit) == CGRectGetMidY(first),
              "center and constrain the independent touch region");
    WTRequire(CGRectEqualToRect(first, WTKeyTouchFrame(first, nil)) &&
              CGRectEqualToRect(first, WTKeyTouchFrame(first, @[@.5,@.5,@.9,@.9])), "default and invalid touch areas");
}

int main(void) {
    @autoreleasepool {
        WTTestGeometry();
        // A one-key lookup must exactly match a full-map lookup for native
        // keys, missing entries, alias conflicts and duplicate live resources.
        NSArray *boards = @[@[@"1:A", @"2:B", @"3:SPACE"], @[@"1:A", @"2:A", @"3:B"],
                            @[@"1:A", @"1:A", @"2:B"], @[@"ini:KEY_B", @"6:[SPACE]"], @[]];
        NSArray *stores = @[@{}, @{@"ini:A":@125}, @{@"1:A":@100, @"ini:A":@125},
            @{@"7:A":@110, @"ini:A":@125, @"ini:B":@80}, @{@"ini:SPACE":@150, @"3:SPACE":@50},
            @{@"ini:B":@100, @"6:B":@80, @"2:A":@90}, @{@"ini:KEY_B":@110}];
        for (NSArray *live in boards) for (NSDictionary *saved in stores) {
            NSDictionary *mapped = WTLocalKeyMap(saved, live);
            for (NSString *key in [live arrayByAddingObject:@"missing"]) {
                id expected = mapped[key], actual = WTLocalKeyValue(saved, key, live);
                WTRequire((!actual && !expected) || [actual isEqual:expected], "single-key mapping parity");
            }
        }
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
