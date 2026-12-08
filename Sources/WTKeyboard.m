#import "WTTheme.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <notify.h>
#import <sys/stat.h>

static NSDictionary *WTCurrent;
static __weak UIViewController *WTKeyboardController;
static void (*WTOriginalKeyboardAppear)(id, SEL, BOOL);
static void (*WTOriginalKeyLayout)(id, SEL);
static void (*WTOriginalToolbarAppearance)(id, SEL);
static void (*WTOriginalInputLayout)(id, SEL);
static char WTNativeRadiusKey;
static __weak UIView *WTInputRoot;
static NSTimer *WTVisibleTimer;
static void (*WTOriginalDidAppear)(id, SEL, BOOL);
static void WTObserveVisibleSettings(void);
static void WTReloadKeyboard(void);
static id (*WTOriginalBackground)(id, SEL);
static id (*WTOriginalTint)(id, SEL);
static id (*WTOriginalMainFont)(id, SEL);
static id (*WTOriginalUpFont)(id, SEL);
static id (*WTOriginalCandidateFont)(id, SEL);
static id (*WTOriginalIcon)(id, SEL);
static char WTMaskKey;
static char WTBaseTintKey;
static char WTBaseBackgroundKey;
static char WTBaseIconKey;

static BOOL WTOn(void) { return [WTCurrent[WTEnabled] boolValue]; }

static BOOL WTDark(id object) {
    return [object isKindOfClass:UIView.class] &&
           ((UIView *)object).traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}

static UIColor *WTTintForView(id view) {
    return WTThemeColor(WTCurrent, WTDark(view), @"text");
}

static NSString *WTKeyName(id key) {
    id item = WTObject(key, NSSelectorFromString(@"item"));
    id config = WTObject(item, NSSelectorFromString(@"config"));
    id name = WTObject(config, NSSelectorFromString(@"name"));
    if (![name isKindOfClass:NSString.class]) return nil;
    NSString *value = [[name stringByTrimmingCharactersInSet:
                        [NSCharacterSet characterSetWithCharactersInString:@"[]"]] uppercaseString];
    return [value hasPrefix:@"KEY_"] ? [value substringFromIndex:4] : value;
}

static BOOL WTHighlighted(id view) {
    if ([view isKindOfClass:UIControl.class]) return [(UIControl *)view isHighlighted];
    SEL selector = NSSelectorFromString(@"isHighlighted");
    Method m = class_getInstanceMethod(object_getClass(view), selector);
    char result[4] = {0};
    if (!m || method_getNumberOfArguments(m) != 2) return NO;
    method_getReturnType(m, result, sizeof(result));
    if (result[0] != 'B' && result[0] != 'c') return NO;
    return ((BOOL (*)(id, SEL))method_getImplementation(m))(view, selector);
}

static NSInteger WTShiftIndex(id key) {
    SEL state = NSSelectorFromString(@"keyStyleIndex");
    if (![key respondsToSelector:state]) return -1;
    Method method = class_getInstanceMethod(object_getClass(key), state);
    char type[4] = {0};
    if (!method || method_getNumberOfArguments(method) != 2) return -1;
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != 'q' && type[0] != 'Q') return -1;
    return ((NSInteger (*)(id, SEL))method_getImplementation(method))(key, state);
}

static UIColor *WTBackground(id key, SEL selector) {
    UIColor *original = WTOriginalBackground(key, selector);
    NSString *name = WTKeyName(key);
    if (!WTOn() || !original || !name.length) return original;
    BOOL mainKey = name.length == 1 || [name isEqualToString:@"SPACE"];
    return WTThemeColor(WTCurrent, WTDark(key), WTHighlighted(key) ? @"pressed" :
                        mainKey ? @"letter" : @"function");
}

static UIColor *WTTextTint(id key, SEL selector) {
    UIColor *original = WTOriginalTint(key, selector);
    return WTOn() && original ? WTTintForView(key) : original;
}

static UIFont *WTMainFont(id key, SEL selector) {
    UIFont *original = WTOriginalMainFont(key, selector);
    return WTOn() ? WTThemeFont(WTCurrent, original) : original;
}

static UIFont *WTUpFont(id key, SEL selector) {
    UIFont *original = WTOriginalUpFont(key, selector);
    return WTOn() ? WTThemeFont(WTCurrent, original) : original;
}

static UIFont *WTCandidateFont(id view, SEL selector) {
    UIFont *original = WTOriginalCandidateFont(view, selector);
    return WTOn() ? WTThemeFont(WTCurrent, original) : original;
}

static UIImage *WTSymbol(NSString *name, CGSize size, UIColor *color) {
    if (!name.length || size.width < 4 || size.height < 4) return nil;
    CGFloat pointSize = MIN(size.width, size.height);
    UIImageSymbolConfiguration *configuration =
        [UIImageSymbolConfiguration configurationWithPointSize:pointSize weight:UIImageSymbolWeightMedium];
    UIImage *symbol = [UIImage systemImageNamed:name withConfiguration:configuration];
    if (!symbol) return nil;
    return [symbol imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
}

static UIImage *WTFitIcon(UIImage *image, CGSize size) {
    if (!image || size.width < 4 || size.height < 4 || size.width > 120 || size.height > 120) return nil;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        CGFloat scale = MIN(size.width / image.size.width, size.height / image.size.height);
        CGSize fit = CGSizeMake(image.size.width * scale, image.size.height * scale);
        [image drawInRect:CGRectMake((size.width - fit.width) / 2, (size.height - fit.height) / 2,
                                     fit.width, fit.height)];
    }];
}

static UIImage *WTKeyIcon(id key, SEL selector) {
    UIImage *original = WTOriginalIcon(key, selector);
    if (!WTOn() || ![original isKindOfClass:UIImage.class]) return original;
    NSString *name = WTKeyName(key);
    NSString *slot = nil;
    NSString *symbol = nil;
    if ([name isEqualToString:@"DEL"]) {
        slot = WTHighlighted(key) ? @"deletePressed" : @"delete";
        symbol = WTHighlighted(key) ? @"delete.left.fill" : @"delete.left";
    } else if ([name isEqualToString:@"EMOTION"]) {
        slot = @"emoji";
        symbol = @"face.smiling";
    } else if ([name isEqualToString:@"CHANGE"]) {
        slot = @"language";
        symbol = @"character.bubble";
    } else if ([name isEqualToString:@"SWITCH"]) {
        slot = @"globe";
        symbol = @"globe";
    } else if ([name isEqualToString:@"SHIFT"]) {
        NSInteger index = WTShiftIndex(key);
        if (index >= 0 && index < 3) {
            slot = @[@"shiftOff", @"shiftOn", @"capsLock"][index];
            symbol = @[@"shift", @"shift.fill", @"capslock.fill"][index];
        }
    }
    UIImage *custom = WTThemeImage(WTCurrent, slot);
    if (!custom && [slot isEqualToString:@"deletePressed"]) custom = WTThemeImage(WTCurrent, @"delete");
    UIImage *rendered = WTFitIcon(custom, original.size);
    if (!rendered && [WTCurrent[WTIcons] boolValue]) rendered = WTSymbol(symbol, original.size, WTTintForView(key));
    return rendered ?: original;
}

static void WTKeyLayout(id key, SEL selector) {
    WTOriginalKeyLayout(key, selector);
    id candidate = WTObject(key, NSSelectorFromString(@"backgroundLayer"));
    if (![candidate isKindOfClass:CALayer.class]) return;
    CALayer *layer = candidate;
    NSNumber *nativeRadius = objc_getAssociatedObject(layer, &WTNativeRadiusKey);
    if (WTOn()) {
        if (!nativeRadius) objc_setAssociatedObject(layer, &WTNativeRadiusKey, @(layer.cornerRadius),
                                                    OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        layer.cornerRadius = [WTCurrent[WTRadius] doubleValue];
    } else if (nativeRadius) {
        layer.cornerRadius = nativeRadius.doubleValue;
        objc_setAssociatedObject(layer, &WTNativeRadiusKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CAShapeLayer *mask = objc_getAssociatedObject(layer, &WTMaskKey);
    CGFloat gap = WTOn() ? [WTCurrent[WTGap] doubleValue] : 0;
    if (gap == 0) {
        if (mask && layer.mask == mask) layer.mask = nil;
        return;
    }
    if ((layer.mask && layer.mask != mask) || CGRectGetWidth(layer.bounds) < 12 ||
        CGRectGetHeight(layer.bounds) < 12) return;
    if (!mask) {
        mask = [CAShapeLayer layer];
        objc_setAssociatedObject(layer, &WTMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGRect visible = CGRectInset((CGRect){CGPointZero, layer.bounds.size}, gap, gap);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    mask.frame = layer.bounds;
    mask.path = [UIBezierPath bezierPathWithRoundedRect:visible
                           cornerRadius:[WTCurrent[WTRadius] doubleValue]].CGPath;
    layer.mask = mask;
    [CATransaction commit];
}

static void WTToolbarButton(UIView *button, NSString *slot, NSString *symbol) {
    if (![button isKindOfClass:UIView.class]) return;
    UIColor *baseTint = objc_getAssociatedObject(button, &WTBaseTintKey);
    if (WTOn()) {
        if (!baseTint) objc_setAssociatedObject(button, &WTBaseTintKey, button.tintColor,
                                               OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        button.tintColor = WTTintForView(button);
    } else if (baseTint) {
        button.tintColor = baseTint;
        objc_setAssociatedObject(button, &WTBaseTintKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![button isKindOfClass:UIButton.class]) return;
    UIButton *control = (UIButton *)button;
    UIImage *baseIcon = objc_getAssociatedObject(control, &WTBaseIconKey);
    UIImage *custom = WTOn() ? WTThemeImage(WTCurrent, slot) : nil;
    BOOL usePreset = WTOn() && [WTCurrent[WTIcons] boolValue] && symbol.length;
    if ((custom || usePreset) && !control.selected && !control.highlighted) {
        UIImage *icon = baseIcon ?: [control imageForState:UIControlStateNormal];
        UIImage *replacement = WTFitIcon(custom, icon.size);
        if (!replacement && usePreset) replacement = WTSymbol(symbol, icon.size, WTTintForView(button));
        if (replacement) {
            if (!baseIcon) objc_setAssociatedObject(control, &WTBaseIconKey, icon,
                                                   OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [control setImage:replacement forState:UIControlStateNormal];
        }
    } else if (baseIcon) {
        [control setImage:baseIcon forState:UIControlStateNormal];
        objc_setAssociatedObject(control, &WTBaseIconKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void WTToolbarAppearance(id bar, SEL selector) {
    WTOriginalToolbarAppearance(bar, selector);
    WTToolbarButton(WTObject(bar, NSSelectorFromString(@"voiceInputButton")), @"voice", @"mic");
    WTToolbarButton(WTObject(bar, NSSelectorFromString(@"pasteboardStayButton")), @"clipboard", @"list.clipboard");
}

static void WTInputLayout(UIView *view, SEL selector) {
    WTOriginalInputLayout(view, selector);
    if (view.window && WTInputRoot != view) {
        WTInputRoot = view;
        WTObserveVisibleSettings();
        dispatch_async(dispatch_get_main_queue(), ^{ WTReloadKeyboard(); });
    }
    WTToolbarButton(WTObject(view, NSSelectorFromString(@"logoButton")), @"brand", nil);
    id base = objc_getAssociatedObject(view, &WTBaseBackgroundKey);
    NSString *background = WTDark(view) ? @"dark.background" : @"light.background";
    if (WTOn() && WTCurrent[WTCustomColors][background]) {
        if (!base) objc_setAssociatedObject(view, &WTBaseBackgroundKey, view.backgroundColor ?: NSNull.null,
                                               OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.backgroundColor = WTThemeColor(WTCurrent, WTDark(view), @"background");
    } else if (base) {
        view.backgroundColor = base == NSNull.null ? nil : base;
        objc_setAssociatedObject(view, &WTBaseBackgroundKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void WTUpdateAppearance(UIView *view, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if ([view respondsToSelector:selector]) {
        ((void (*)(id, SEL))[view methodForSelector:selector])(view, selector);
    }
}

static NSUInteger WTRefreshView(UIView *view) {
    BOOL key = [view isKindOfClass:NSClassFromString(@"WBKeyView")];
    if (key) {
        WTUpdateAppearance(view, @"setNeedsUpdateAppearance");
        WTUpdateAppearance(view, @"setNeedsUpdateTitleFont");
        WTUpdateAppearance(view, @"setNeedsUpdateImage");
    } else if ([view isKindOfClass:NSClassFromString(@"WBFunctionToolBar")]) {
        WTUpdateAppearance(view, @"updateButtonsAppearance");
    }
    [view setNeedsLayout];
    NSUInteger keys = key ? 1 : 0;
    for (UIView *child in view.subviews) keys += WTRefreshView(child);
    return keys;
}

static void WTApplyKeyboard(NSDictionary *snapshot) {
    WTCurrent = snapshot;
    UIView *root = WTInputRoot.window ? WTInputRoot : WTKeyboardController.viewIfLoaded;
    if (!root.window) return;
    [root layoutIfNeeded];
    NSUInteger keys = WTRefreshView(root);
    [root layoutIfNeeded];
    NSString *revision = WTCurrent[WTRevision];
    NSLog(@"[WeTypeTheme 0.2.1] keyboard refresh: group=%d enabled=%d keys=%lu revision=%@",
          WTStoreAvailable(), WTOn(), (unsigned long)keys, revision);
    if (keys && revision) notify_post(WTAcknowledgementName(revision).UTF8String);
}

static void WTReloadKeyboard(void) {
    WTApplyKeyboard(WTReadSettings());
}

// A visible extension can also notice an atomic settings replacement after a missed notification.
static void WTObserveVisibleSettings(void) {
    if (WTVisibleTimer) return;
    NSURL *url = WTSettingsURL();
    if (!url) return;
    __block ino_t previousFile = 0;
    __block struct timespec previousTime = {0};
    WTVisibleTimer = [NSTimer scheduledTimerWithTimeInterval:0.75 repeats:YES block:^(NSTimer *timer) {
        if (!WTInputRoot.window && !WTKeyboardController.viewIfLoaded.window) {
            [timer invalidate];
            WTVisibleTimer = nil;
            return;
        }
        struct stat info;
        if (stat(url.fileSystemRepresentation, &info)) return;
        if (info.st_ino == previousFile && info.st_mtimespec.tv_sec == previousTime.tv_sec &&
            info.st_mtimespec.tv_nsec == previousTime.tv_nsec) return;
        previousFile = info.st_ino;
        previousTime = info.st_mtimespec;
        NSDictionary *saved = WTReadSettings();
        if ([saved[WTLiveApply] boolValue] && ![saved[WTRevision] isEqual:WTCurrent[WTRevision]])
            WTApplyKeyboard(saved);
    }];
    WTVisibleTimer.tolerance = 0.15;
}

static void WTOnReload(CFNotificationCenterRef center, void *observer, CFStringRef name,
                       const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSDictionary *saved = WTReadSettings();
        if ([saved[WTLiveApply] boolValue]) WTApplyKeyboard(saved);
    });
}

static void WTKeyboardAppear(id controller, SEL selector, BOOL animated) {
    WTKeyboardController = controller;
    WTCurrent = WTReadSettings();
    WTOriginalKeyboardAppear(controller, selector, animated);
}

static void WTKeyboardDidAppear(id controller, SEL selector, BOOL animated) {
    WTOriginalDidAppear(controller, selector, animated);
    WTKeyboardController = controller;
    WTObserveVisibleSettings();
    WTReloadKeyboard();
}

void WTInstallKeyboardTheme(void) {
    WTOriginalKeyboardAppear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBInputViewController"), @selector(viewWillAppear:),
        (IMP)WTKeyboardAppear, 'v', 3);
    WTOriginalDidAppear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBInputViewController"), @selector(viewDidAppear:),
        (IMP)WTKeyboardDidAppear, 'v', 3);
    WTCurrent = WTReadSettings();
    Class key = NSClassFromString(@"WBKeyView");
    WTOriginalKeyLayout = (void (*)(id, SEL))WTReplaceMethod(key, @selector(layoutSubviews),
                                                            (IMP)WTKeyLayout, 'v', 2);
    WTOriginalBackground = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"backgroundColorForCurrentState"),
                                                           (IMP)WTBackground, '@', 2);
    WTOriginalTint = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"tintColorForCurrentState"),
                                                     (IMP)WTTextTint, '@', 2);
    WTOriginalMainFont = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"mainTextFontForCurrentState"),
                                                         (IMP)WTMainFont, '@', 2);
    WTOriginalUpFont = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"upTextFontForCurrentState"),
                                                       (IMP)WTUpFont, '@', 2);
    WTOriginalIcon = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"imageForCurrentState"),
                                                     (IMP)WTKeyIcon, '@', 2);
    WTOriginalCandidateFont = (id (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBSplitCandidateView"),
        NSSelectorFromString(@"syllablesViewItemFont"), (IMP)WTCandidateFont, '@', 2);

    WTOriginalToolbarAppearance = (void (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBFunctionToolBar"),
        NSSelectorFromString(@"updateButtonsAppearance"), (IMP)WTToolbarAppearance, 'v', 2);
    WTOriginalInputLayout = (void (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBMainInputView"),
        @selector(layoutSubviews), (IMP)WTInputLayout, 'v', 2);
    static char reloadObserver;
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), &reloadObserver,
                                    WTOnReload, WTReloadNotification, NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);
}
