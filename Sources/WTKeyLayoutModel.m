#import "WTKeyLayout.h"
#import <math.h>

NSString *const WTKeyLayouts = @"keyLayouts";
NSString *const WTKeyReplacementText = @"keyReplacementText";
NSString *const WTLinkedKeyLayouts = @"linkedKeyLayouts";
NSString *const WTKeyAppearance = @"keyAppearance";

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
            id shadow = entry[@"shadow"];
            if ([shadow isKindOfClass:NSDictionary.class]) {
                NSMutableDictionary *style = [NSMutableDictionary new];
                NSDictionary *limits = @{@"opacity":@[@0, @1], @"radius":@[@0, @20], @"spread":@[@0, @12],
                                         @"x":@[@-15, @15], @"y":@[@-15, @15]};
                for (NSString *metric in limits) {
                    id number = shadow[metric];
                    if (![number isKindOfClass:NSNumber.class]) continue;
                    double n = [number doubleValue];
                    if (isfinite(n) && n >= [limits[metric][0] doubleValue] && n <= [limits[metric][1] doubleValue]) style[metric] = number;
                }
                id color = shadow[@"color"];
                if ([color isKindOfClass:NSArray.class] && [color count] == 4) {
                    BOOL acceptable = YES;
                    for (id number in color) {
                        if (![number isKindOfClass:NSNumber.class] || !isfinite([number doubleValue]) ||
                            [number doubleValue] < 0 || [number doubleValue] > 1) { acceptable = NO; break; }
                    }
                    if (acceptable) style[@"color"] = [color copy];
                }
                if (style.count) valid[@"shadow"] = style;
            }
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
