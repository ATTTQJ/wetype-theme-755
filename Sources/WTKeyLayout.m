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
