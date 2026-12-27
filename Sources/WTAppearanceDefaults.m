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

static NSURL *WTIdleShortcutCatalogURL(void) {
    return [[WTObservedAppearanceURL() URLByDeletingLastPathComponent] URLByAppendingPathComponent:@"idle-shortcuts.plist"];
}

void WTObserveIdleShortcutTools(NSDictionary<NSString *, NSString *> *titles) {
    if (!NSThread.isMainThread || !titles.count || titles.count > 128) return;
    NSURL *url = WTIdleShortcutCatalogURL();
    if (!url) return;
    static NSDictionary *last;
    static NSURL *lastURL;
    static dispatch_queue_t writer;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ writer = dispatch_queue_create("WeTypeTheme.idle-shortcuts", DISPATCH_QUEUE_SERIAL); });
    if ([lastURL isEqual:url] && [last isEqual:titles]) return;
    NSDictionary *snapshot = [titles copy];
    lastURL = url;
    last = snapshot;
    dispatch_async(writer, ^{
        @autoreleasepool {
            BOOL ok = [NSFileManager.defaultManager createDirectoryAtURL:[url URLByDeletingLastPathComponent]
                withIntermediateDirectories:YES attributes:nil error:NULL] && [snapshot writeToURL:url atomically:YES];
            if (!ok) dispatch_async(dispatch_get_main_queue(), ^{
                if (last == snapshot) last = nil; // Retry when the native menu is next observed.
            });
        }
    });
}

static NSDictionary *WTReadShortcutTitles(void) {
    NSURL *url = WTIdleShortcutCatalogURL();
    static NSURL *lastURL;
    static NSDictionary *cached;
    static NSTimeInterval lastRead;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (cached && [lastURL isEqual:url] && now - lastRead < .5) return cached;
    lastURL = url; lastRead = now;
    NSDictionary *file = url ? [NSDictionary dictionaryWithContentsOfURL:url] : nil;
    if (![file isKindOfClass:NSDictionary.class] || file.count > 128) return cached = @{};
    NSMutableDictionary *valid = [NSMutableDictionary new];
    for (id key in file) {
        id title = file[key];
        if (!WTValidIdleShortcutAction(key) || ![title isKindOfClass:NSString.class] ||
            ![title length] || [title length] > 64 ||
            [title rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) continue;
        valid[key] = title;
    }
    return cached = [valid copy];
}

NSArray<NSArray<NSString *> *> *WTIdleShortcutChoices(void) {
    NSDictionary *observed = WTReadShortcutTitles();
    NSMutableArray *choices = [NSMutableArray new];
    NSMutableSet *added = [NSMutableSet new];
    for (NSArray *item in WTIdleShortcutDefinitions()) {
        [choices addObject:@[item[0], observed[item[0]] ?: item[1], item[2]]];
        [added addObject:item[0]];
    }
    for (NSString *key in [observed.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if ([added containsObject:key]) continue;
        [choices addObject:@[key, observed[key], @"bolt.circle"]];
    }
    return choices;
}

NSString *WTIdleShortcutTitle(NSString *action) {
    for (NSArray *item in WTIdleShortcutChoices()) if ([item[0] isEqual:action]) return item[1];
    if ([action hasPrefix:@"control."]) return [action substringFromIndex:8];
    if ([action hasPrefix:@"toolbar."]) return [@"工具 " stringByAppendingString:[action substringFromIndex:8]];
    return @"展开全部工具";
}

NSNumber *WTDefaultMetric(NSString *element, NSString *metric) {
    if ([metric hasPrefix:@"offset"] || [metric isEqual:@"shiftX"] || [metric isEqual:@"shiftY"]) return @0;
    if ([metric isEqual:@"gap"]) return @4;
    if ([element isEqual:@"idleTools"] && [metric isEqual:@"iconSize"]) return @19;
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
