#import "WTKeyLayout.h"
#import "WTAppGroupResolver.h"
#import "WTTheme.h"
#import <notify.h>

static NSURL *WTKeyLayoutSessionURL(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeTheme-LayoutSession.plist"];
}

NSString *WTKeyLayoutNotification(void) {
    NSString *group = WTResolvedAppGroup();
    return group ? [@"com.wetype-theme.layout.edit." stringByAppendingString:group] : nil;
}

BOOL WTKeyLayoutSetEditing(BOOL editing, NSString *bundle) {
    NSURL *url = WTKeyLayoutSessionURL();
    if (!url || !bundle.length) return NO;
    NSDictionary *session = @{ @"active":@(editing), @"host":bundle, @"date":NSDate.date };
    if (![session writeToURL:url atomically:YES]) return NO;
    NSString *name = WTKeyLayoutNotification();
    if (name) notify_post(name.UTF8String);
    return YES;
}

BOOL WTKeyLayoutIsEditing(NSString *bundle) {
    if (!bundle.length) return NO;
    NSURL *url = WTKeyLayoutSessionURL();
    if (!url) return NO;
    NSDictionary *session = [NSDictionary dictionaryWithContentsOfURL:url];
    NSDate *date = session[@"date"];
    if (![session[@"host"] isEqual:bundle] || ![date isKindOfClass:NSDate.class]) return NO;
    NSTimeInterval age = -date.timeIntervalSinceNow;
    return age >= 0 && age < 30 && [session[@"active"] isEqual:@YES];
}

static NSURL *WTKeySelectionURL(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeTheme-LayoutSelection.plist"];
}

NSDictionary *WTKeyLayoutSelection(void) {
    NSURL *url = WTKeySelectionURL();
    if (!url) return nil;
    NSDictionary *selection = [NSDictionary dictionaryWithContentsOfURL:url];
    return [selection[@"panel"] isKindOfClass:NSString.class] && [selection[@"key"] isKindOfClass:NSString.class] &&
        [selection[@"caption"] isKindOfClass:NSString.class] ? selection : nil;
}

void WTKeyLayoutPublishSelection(NSString *panel, NSString *key, NSString *caption) {
    NSURL *url = WTKeySelectionURL();
    if (!url) return;
    NSDictionary *selection = panel.length && key.length && caption.length ? @{@"panel":panel, @"key":key, @"caption":caption} : @{};
    [selection writeToURL:url atomically:YES];
}

static NSURL *WTKeyLayoutCatalogURL(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeTheme-KeyCatalog.plist"];
}

NSDictionary<NSString *, NSString *> *WTKeyLayoutCatalog(void) {
    NSURL *url = WTKeyLayoutCatalogURL();
    if (!url) return @{};
    NSDictionary *contents = [NSDictionary dictionaryWithContentsOfURL:url];
    NSMutableDictionary *catalog = [NSMutableDictionary new];
    for (id key in contents) {
        if (catalog.count >= 512) break;
        id text = contents[key];
        if ([key isKindOfClass:NSString.class] && [key length] && [key length] <= 96 &&
            [text isKindOfClass:NSString.class] && [text length] && [text length] <= 64) catalog[key] = text;
    }
    return catalog;
}

void WTKeyLayoutPublishCatalog(NSDictionary<NSString *, NSString *> *keys) {
    static NSMutableDictionary *catalog;
    if (!catalog) catalog = [WTKeyLayoutCatalog() mutableCopy];
    BOOL changed = NO;
    for (NSString *key in keys) {
        if (!catalog[key] && catalog.count < 512 && key.length <= 96 && [keys[key] length] <= 64) {
            catalog[key] = keys[key];
            changed = YES;
        }
    }
    NSURL *url = changed ? WTKeyLayoutCatalogURL() : nil;
    if (url && ![catalog writeToURL:url atomically:YES]) catalog = nil;
}

static NSURL *WTKeyAppearanceCatalogURL(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeTheme-KeyAppearanceCatalog.plist"];
}

NSDictionary *WTKeyAppearanceCatalog(void) {
    NSURL *url = WTKeyAppearanceCatalogURL();
    return url ? [NSDictionary dictionaryWithContentsOfURL:url] ?: @{} : @{};
}

void WTKeyPublishAppearanceCatalog(NSString *panel, NSDictionary *keys, NSDictionary *colors,
                                   NSDictionary *frames, CGFloat aspect) {
    if (!panel.length || !keys.count || keys.count > 96) return;
    static NSMutableDictionary *catalog;
    if (!catalog) catalog = [WTKeyAppearanceCatalog() mutableCopy];
    if (!catalog[panel] && catalog.count >= 48) return;
    NSDictionary *entry = @{@"keys":keys, @"colors":colors ?: @{}, @"frames":frames, @"aspect":@(aspect)};
    if ([catalog[panel] isEqual:entry]) return;
    NSURL *url = WTKeyAppearanceCatalogURL();
    if (!url) return;
    catalog[panel] = entry;
    if (![catalog writeToURL:url atomically:YES]) catalog = nil;
}
