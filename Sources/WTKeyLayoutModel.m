#import "WTKeyLayout.h"
#import <math.h>

NSString *const WTKeyLayouts = @"keyLayouts";
NSString *const WTKeyReplacementText = @"keyReplacementText";
NSString *const WTLinkedKeyLayouts = @"linkedKeyLayouts";
NSString *const WTKeyAppearance = @"keyAppearance";
NSString *const WTKeySwaps = @"keySwaps";
NSString *const WTKeyColorMode = @"keyColorMode";
NSString *const WTKeyShadowMode = @"keyShadowMode";
NSString *const WTGlobalKeyShadow = @"globalKeyShadow";

NSString *WTLinkedKeyName(NSString *identifier) {
    NSRange separator = [identifier rangeOfString:@":"];
    if (!identifier.length || separator.location == NSNotFound) return nil;
    NSString *name = [[identifier substringFromIndex:NSMaxRange(separator)] uppercaseString];
    name = [name stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"[]"]];
    if ([name hasPrefix:@"KEY_"]) name = [name substringFromIndex:4];
    static NSDictionary *aliases;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        aliases = @{@"CHANGE":@"language", @"LANG":@"language", @"CHN_ENG":@"language", @"CHNENG":@"language",
            @"SHIFT":@"shift", @"DEL":@"delete", @"BACKSPACE":@"delete", @"SPACE":@"space",
            @"RETURN":@"return", @"ENTER":@"return", @"NEWLINE":@"return", @"EMOTION":@"emoji", @"EMOJI":@"emoji",
            @",":@"comma", @"，":@"comma", @"COMMA":@"comma", @".":@"period", @"。":@"period", @"PERIOD":@"period",
            @"123":@"numbers", @"T9_123":@"numbers", @"SYMB":@"symbols", @"SWITCH":@"switch"};
    });
    return aliases[name];
}

BOOL WTKeyOverlapAllowed(CGRect first, CGRect second, CGRect nativeFirst, CGRect nativeSecond) {
    CGRect overlap = CGRectIntersection(first, second);
    if (CGRectIsEmpty(overlap)) return YES;
    CGRect baseline = CGRectIntersection(nativeFirst, nativeSecond);
    CGFloat width = CGRectIsEmpty(baseline) ? 0 : baseline.size.width;
    CGFloat height = CGRectIsEmpty(baseline) ? 0 : baseline.size.height;
    return MIN(overlap.size.width, overlap.size.height) <= MIN(width, height) + 3 ||
           overlap.size.width * overlap.size.height <= width * height + 10;
}

NSString *WTKeySwapRole(NSString *key) {
    NSString *role = WTLinkedKeyName(key);
    if (role) return role;
    NSString *letter = [[[[key componentsSeparatedByString:@":"] lastObject] uppercaseString]
        stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"[]"]];
    if ([letter hasPrefix:@"KEY_"]) letter = [letter substringFromIndex:4];
    if (letter.length == 1 && [letter characterAtIndex:0] >= 'A' && [letter characterAtIndex:0] <= 'Z') return letter;
    return nil;
}

NSDictionary<NSString *, NSString *> *WTQWERTYKeyRoles(NSArray<NSString *> *keys) {
    NSMutableDictionary *roles = [NSMutableDictionary new];
    NSMutableSet *duplicates = [NSMutableSet new];
    for (NSString *key in keys) {
        NSString *role = WTKeySwapRole(key);
        if (!role || [duplicates containsObject:role]) continue;
        if (roles[role]) {
            [roles removeObjectForKey:role];
            [duplicates addObject:role];
        } else roles[role] = key;
    }
    if (!roles[@"language"]) return nil;
    for (unichar letter = 'A'; letter <= 'Z'; letter++)
        if (!roles[[NSString stringWithCharacters:&letter length:1]]) return nil;
    return roles;
}

NSArray<NSString *> *WTKeySwapPair(NSDictionary *swap, NSString *panel, NSArray<NSString *> *keys,
                                   NSDictionary<NSString *, NSString *> *roles) {
    NSArray *pair = swap[@"keys"];
    if ([swap[@"panel"] isEqual:panel] && [keys containsObject:pair.firstObject] && [keys containsObject:pair.lastObject])
        return pair;
    if (![swap[@"linked"] boolValue]) return nil;
    NSString *first = WTKeySwapRole(pair.firstObject), *second = WTKeySwapRole(pair.lastObject);
    NSString *left = first ? roles[first] : nil, *right = second ? roles[second] : nil;
    return left && right ? @[left, right] : nil;
}

NSArray<NSDictionary *> *WTValidatedKeySwaps(id value) {
    if (![value isKindOfClass:NSArray.class]) return @[];
    NSMutableArray *swaps = [NSMutableArray new];
    for (id entry in value) {
        if (swaps.count >= 120) break;
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        id panel = entry[@"panel"], pair = entry[@"keys"], linked = entry[@"linked"], keepColors = entry[@"keepColors"];
        if (![panel isKindOfClass:NSString.class] || ![panel length] || [panel length] > 32 ||
            ![pair isKindOfClass:NSArray.class] || [pair count] != 2 ||
            !([linked isEqual:@NO] || [linked isEqual:@YES]) || !([keepColors isEqual:@NO] || [keepColors isEqual:@YES])) continue;
        id first = [pair firstObject], second = [pair lastObject];
        if (![first isKindOfClass:NSString.class] || ![second isKindOfClass:NSString.class] ||
            ![first length] || ![second length] || [first length] > 96 || [second length] > 96 || [first isEqual:second]) continue;
        NSString *firstRole = WTKeySwapRole(first), *secondRole = WTKeySwapRole(second);
        if ([linked boolValue] && (!firstRole || !secondRole || [firstRole isEqual:secondRole])) continue;
        [swaps addObject:@{@"panel":panel, @"keys":[pair copy], @"linked":linked, @"keepColors":keepColors}];
    }
    return [swaps copy];
}

NSString *WTIndividualKeyColorKey(NSString *panel, NSString *key, BOOL dark, NSString *role) {
    return panel.length && key.length ? [NSString stringWithFormat:@"key.%@.%@.%@.%@", panel,
        key, dark ? @"dark" : @"light", role] : nil;
}

NSString *WTResourceKeyID(NSString *key) {
    NSRange separator = [key rangeOfString:@":"];
    NSString *raw = key;
    if (key.length && separator.location != NSNotFound && separator.location > 0) {
        NSString *prefix = [key substringToIndex:separator.location];
        if ([prefix isEqual:@"ini"] || [prefix rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound)
            raw = [key substringFromIndex:NSMaxRange(separator)];
    }
    NSString *name = [[raw stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"[]"]] uppercaseString];
    if ([name hasPrefix:@"KEY_"]) name = [name substringFromIndex:4];
    return name.length ? [@"ini:" stringByAppendingString:name] : nil;
}

NSString *WTIndividualKeyColorStorageKey(NSDictionary *colors, NSString *panel, NSString *key, BOOL dark, NSString *role) {
    NSString *exact = WTIndividualKeyColorKey(panel, key, dark, role);
    if (!exact || colors[exact]) return exact;
    NSString *resource = WTIndividualKeyColorKey(panel, WTResourceKeyID(key), dark, role);
    return resource && colors[resource] ? resource : exact;
}

NSString *WTPanelFunctionSlot(NSString *panel, NSString *key) {
    NSString *slot = WTKeyFunctionSlot(key);
    // The same ABC key on numeric pages is a plain return-to-letters control.
    if ([slot isEqual:@"letters"] && ([panel isEqual:@"1"] || [panel isEqual:@"6"])) return @"language";
    return slot;
}

// Read-only fallback. Editing a panel still creates its own override.
NSString *WTResolvedKeyColorKey(NSDictionary *colors, NSString *panel, NSString *key, BOOL dark, NSString *role) {
    NSString *local = WTIndividualKeyColorStorageKey(colors, panel, key, dark, role);
    if (!local || colors[local] || ![WTPanelFunctionSlot(panel, key) isEqual:@"language"]) return local;
    NSArray *panels = @[panel];
    if ([panel isEqual:@"4"]) panels = @[panel, @"5", @"1", @"6"];
    else if ([panel isEqual:@"5"] || [panel isEqual:@"1"] || [panel isEqual:@"6"]) panels = @[panel, @"4"];
    // A runtime key has a numeric tag which can differ between the two panels.
    NSString *suffix = [NSString stringWithFormat:@".%@.%@", dark ? @"dark" : @"light", role];
    for (NSString *candidate in panels) {
        NSString *prefix = [NSString stringWithFormat:@"key.%@.", candidate];
        NSString *match = nil;
        for (NSString *code in colors) {
            if (![code hasPrefix:prefix] || ![code hasSuffix:suffix] || code.length <= prefix.length + suffix.length) continue;
            NSString *identifier = [code substringWithRange:NSMakeRange(prefix.length, code.length - prefix.length - suffix.length)];
            if (![WTPanelFunctionSlot(candidate, identifier) isEqual:@"language"]) continue;
            if ([identifier hasPrefix:@"ini:"]) return code;
            if (!match || [code compare:match] == NSOrderedAscending) match = code;
        }
        if (match) return match;
    }
    return local;
}

NSString *WTKeyShadowStorageKey(NSDictionary *keys, NSString *key) {
    if (!key || keys[key][@"shadow"]) return key;
    NSString *resource = WTResourceKeyID(key);
    return resource && keys[resource][@"shadow"] ? resource : key;
}

NSString *WTKeyFunctionSlot(NSString *key) {
    static NSDictionary *slots;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        slots = @{@"SHIFT":@"shift", @"123":@"numbers", @"T9_123":@"numbers", @"EMOTION":@"emoji",
                  @",":@"comma", @"，":@"comma", @"COMMA":@"comma", @"AT":@"at", @"CHANGE":@"language", @"DEL":@"delete",
                  @"LANG":@"language", @"CHN_ENG":@"language", @"CHNENG":@"language",
                  @"RETURN":@"return", @"ENTER":@"return", @"NEWLINE":@"return", @"SWITCH":@"switch", @"SYMB":@"symbols",
                  @"BACK":@"back", @"ABC":@"letters", @"SPACE":@"space"};
    });
    NSString *resource = WTResourceKeyID(key);
    return resource ? slots[[resource substringFromIndex:4]] : nil;
}

NSDictionary *WTValidatedShadow(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *style = [NSMutableDictionary new];
    NSDictionary *limits = @{@"opacity":@[@0, @1], @"radius":@[@0, @20], @"spread":@[@0, @12],
                             @"x":@[@-15, @15], @"y":@[@-15, @15], @"corner":@[@0, @32]};
    for (NSString *metric in limits) {
        id number = value[metric];
        if (![number isKindOfClass:NSNumber.class]) continue;
        double n = [number doubleValue];
        if (isfinite(n) && n >= [limits[metric][0] doubleValue] && n <= [limits[metric][1] doubleValue]) style[metric] = number;
    }
    id follow = value[@"followCorner"];
    if ([follow isEqual:@YES] || [follow isEqual:@NO]) style[@"followCorner"] = follow;
    id color = value[@"color"];
    if ([color isKindOfClass:NSArray.class] && [color count] == 4) {
        BOOL acceptable = YES;
        for (id number in color) {
            if (![number isKindOfClass:NSNumber.class] || !isfinite([number doubleValue]) ||
                [number doubleValue] < 0 || [number doubleValue] > 1) { acceptable = NO; break; }
        }
        if (acceptable) style[@"color"] = [color copy];
    }
    return [style copy];
}

NSDictionary *WTValidatedLinkedKeyLayouts(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *valid = [NSMutableDictionary new];
    for (id key in value) {
        if (valid.count >= 32) break;
        if (![key isKindOfClass:NSString.class] || ![key length] || [key length] > 24) continue;
        id values = value[key];
        if (![values isKindOfClass:NSArray.class] || [values count] != 4) continue;
        BOOL acceptable = YES;
        for (id part in values) {
            if (![part isKindOfClass:NSNumber.class] || !isfinite([part doubleValue]) || fabs([part doubleValue]) > 1) {
                acceptable = NO;
                break;
            }
        }
        if (acceptable) valid[key] = [values copy];
    }
    return [valid copy];
}

NSDictionary *WTValidatedKeyAppearance(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *panels = [NSMutableDictionary new];
    for (id panel in value) {
        if (panels.count >= 48) break;
        if (![panel isKindOfClass:NSString.class] || ![panel length] || [panel length] > 32) continue;
        id source = value[panel];
        if (![source isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *keys = [NSMutableDictionary new];
        for (id key in source) {
            if (keys.count >= 96) break;
            if (![key isKindOfClass:NSString.class] || ![key length] || [key length] > 96) continue;
            id entry = source[key];
            if (![entry isKindOfClass:NSDictionary.class]) continue;
            NSMutableDictionary *valid = [NSMutableDictionary new];
            id action = entry[@"action"];
            if ([action isKindOfClass:NSString.class] && [action length] && [action length] <= 96) valid[@"action"] = action;
            id caption = entry[@"caption"];
            if (valid[@"action"] && [caption isKindOfClass:NSString.class] && [caption length] && [caption length] <= 64)
                valid[@"caption"] = caption;
            NSDictionary *shadow = WTValidatedShadow(entry[@"shadow"]);
            if (shadow.count) valid[@"shadow"] = shadow;
            if (valid.count) keys[key] = valid;
        }
        if (keys.count) panels[panel] = keys;
    }
    return panels;
}

CGRect WTKeyLayoutRect(id value) {
    if (![value isKindOfClass:NSArray.class] || [value count] != 4) return CGRectNull;
    CGFloat number[4];
    for (NSUInteger index = 0; index < 4; index++) {
        id part = value[index];
        if (![part isKindOfClass:NSNumber.class] || !isfinite([part doubleValue])) return CGRectNull;
        number[index] = [part doubleValue];
    }
    if (number[0] < 0 || number[1] < 0 || number[2] < .01 || number[3] < .01 ||
        number[0] + number[2] > 1.00001 || number[1] + number[3] > 1.00001) return CGRectNull;
    return CGRectMake(number[0], number[1], number[2], number[3]);
}

NSArray<NSNumber *> *WTKeyLayoutRectValues(CGRect rect) {
    return @[@(rect.origin.x), @(rect.origin.y), @(rect.size.width), @(rect.size.height)];
}

NSDictionary *WTValidatedKeyLayouts(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *panels = [NSMutableDictionary new];
    for (id panel in value) {
        if (panels.count >= 48) break;
        if (![panel isKindOfClass:NSString.class] || ![panel length] || [panel length] > 32) continue;
        id contents = value[panel];
        if (![contents isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *keys = [NSMutableDictionary new];
        for (id key in contents) {
            if (keys.count >= 96) break;
            if (![key isKindOfClass:NSString.class] || ![key length] || [key length] > 96) continue;
            CGRect rect = WTKeyLayoutRect(contents[key]);
            if (!CGRectIsNull(rect)) keys[key] = WTKeyLayoutRectValues(rect);
        }
        if (keys.count) panels[panel] = [keys copy];
    }
    return [panels copy];
}
NSDictionary *WTValidatedKeyReplacementText(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *panels = [NSMutableDictionary new];
    for (id panel in value) {
        if (panels.count >= 48) break;
        if (![panel isKindOfClass:NSString.class] || ![panel length] || [panel length] > 32) continue;
        id contents = value[panel];
        if (![contents isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *keys = [NSMutableDictionary new];
        for (id key in contents) {
            if (keys.count >= 96) break;
            if (![key isKindOfClass:NSString.class] || ![key length] || [key length] > 96) continue;
            id text = contents[key];
            if ([text isKindOfClass:NSString.class] && [text length] && [text length] <= 64 &&
                [text rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound) keys[key] = text;
        }
        if (keys.count) panels[panel] = [keys copy];
    }
    return [panels copy];
}
