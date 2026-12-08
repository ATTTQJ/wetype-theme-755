#import "WTTheme.h"
#import <math.h>

static NSURL *WTObservedAppearanceURL(void) {
    NSURL *directory = [WTContainerURL() URLByAppendingPathComponent:@"WeTypeThemeAppearance" isDirectory:YES];
    return [directory URLByAppendingPathComponent:@"defaults.plist"];
}

static NSDictionary *WTReadObservedAppearance(void) {
    static NSDictionary *appearance;
    static NSTimeInterval lastRead;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (!appearance || now - lastRead > 0.5) {
        NSURL *url = WTObservedAppearanceURL();
        appearance = url ? [NSDictionary dictionaryWithContentsOfURL:url] ?: @{} : @{};
        lastRead = now;
    }
    return appearance;
}

void WTObserveAppearance(NSString *element, NSDictionary<NSString *, NSNumber *> *metrics, NSString *title) {
    if (!element.length || (!metrics.count && !title.length)) return;
    static NSMutableDictionary *appearance;
    static BOOL pending;
    if (!appearance) appearance = [WTReadObservedAppearance() mutableCopy];
    if (!appearance[element] && appearance.count >= 128) return;
    NSDictionary *previous = appearance[element];
    NSMutableDictionary *entry = [previous mutableCopy] ?: [NSMutableDictionary new];
    [metrics enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSNumber *number, __unused BOOL *stop) {
        double value = number.doubleValue;
        if (isfinite(value) && value >= 0 && value <= 1200) entry[name] = @(round(value));
    }];
    if (title.length && title.length <= 28) entry[@"title"] = title;
    if ([entry isEqual:previous]) return;
    appearance[element] = entry;
    if (pending) return;
    pending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        pending = NO;
        NSURL *url = WTObservedAppearanceURL();
        if (url && [NSFileManager.defaultManager createDirectoryAtURL:[url URLByDeletingLastPathComponent]
                                     withIntermediateDirectories:YES attributes:nil error:NULL])
            [appearance writeToURL:url atomically:YES];
    });
}

NSArray<NSArray<NSString *> *> *WTObservedToolbarTools(void) {
    NSDictionary *appearance = WTReadObservedAppearance();
    NSMutableArray *rows = [NSMutableArray new];
    for (NSString *slot in [appearance.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (![slot hasPrefix:@"toolbar."]) continue;
        NSString *title = appearance[slot][@"title"];
        if (![title isKindOfClass:NSString.class] || !title.length)
            title = [@"工具 " stringByAppendingString:[slot substringFromIndex:@"toolbar.".length]];
        [rows addObject:@[slot, title]];
    }
    return rows;
}

NSNumber *WTDefaultMetric(NSString *element, NSString *metric) {
    if ([metric hasPrefix:@"offset"]) return @0;
    if ([metric isEqual:@"gap"]) return @4;
    if ([element isEqual:@"space"]) {
        if ([metric isEqual:@"textSize"]) return @12;
        if ([metric isEqual:@"iconSize"]) return @18;
    }
    if ([element isEqual:@"logoText"]) {
        return @{@"backgroundWidth":@92, @"backgroundHeight":@30, @"radius":@10}[metric];
    }
    if ([element isEqual:@"brand"]) {
        if ([metric isEqual:@"textSize"]) return @12;
        if ([metric isEqual:@"iconSize"]) return @18;
    }
    NSNumber *observed = WTReadObservedAppearance()[element][metric];
    if ([observed isKindOfClass:NSNumber.class]) return observed;
    if ([metric isEqual:@"iconSize"]) return [element hasPrefix:@"return."] ? @22 : @18;
    if ([element isEqual:@"toolbarAll"])
        return @{@"backgroundWidth":@34, @"backgroundHeight":@34, @"radius":@17}[metric];
    return nil;
}

NSString *WTMetricSummary(NSDictionary *settings, NSString *element, NSString *metric) {
    NSNumber *custom = WTElementMetric(settings, element, metric);
    if (!custom && [@[@"backgroundWidth", @"backgroundHeight"] containsObject:metric])
        custom = WTElementMetric(settings, element, @"size");
    NSNumber *original = WTDefaultMetric(element, metric);
    NSString *base = original ? [NSString stringWithFormat:@"默认 %@ pt", original] : @"默认 · 随布局";
    return custom ? [NSString stringWithFormat:@"%@ pt（%@）", custom, base] : base;
}
