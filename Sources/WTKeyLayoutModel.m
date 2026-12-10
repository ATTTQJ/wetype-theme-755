#import "WTKeyLayout.h"
#import <math.h>

NSString *const WTKeyLayouts = @"keyLayouts";
NSString *const WTKeyReplacementText = @"keyReplacementText";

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
