#pragma once
#import "WTTheme.h"

// WTReadSettings() is appropriate for rendering: it deliberately falls back to defaults.
// A write must never use those fallback values as its base after a failed read.
static inline NSDictionary *WTReadEditableSettings(NSError **error) {
    NSString *status = nil;
    NSDictionary *values = WTReadSettingsWithStatus(&status);
    if ([status isEqual:@"ok"] || [status isEqual:@"read_failed NSCocoaErrorDomain:260"]) return values;
    if (error) *error = [NSError errorWithDomain:@"WeTypeTheme.Edit" code:1 userInfo:@{
        NSLocalizedDescriptionKey: @"无法读取当前配置，未写入任何更改。请重新打开设置后重试。"}];
    return nil;
}
static inline void WTEditReadAlert(UIViewController *page) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!page.viewIfLoaded.window || page.presentedViewController) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"当前配置不可用"
            message:@"未写入任何更改。请重新打开设置后重试。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [page presentViewController:alert animated:YES completion:nil];
    });
}
