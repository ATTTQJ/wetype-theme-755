#import "WTTheme.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <notify.h>
#import <errno.h>
#import <fcntl.h>
#import <unistd.h>

static NSDictionary *WTCurrent;
static __weak UIViewController *WTKeyboardController;
static void (*WTOriginalKeyboardAppear)(id, SEL, BOOL);
static void (*WTOriginalKeyLayout)(id, SEL);
static void (*WTOriginalReturnStyle)(id, SEL);
static NSString *(*WTOriginalReturnText)(id, SEL);
static Class WTReturnKeyClass;
static void (*WTOriginalToolbarAppearance)(id, SEL);
static void (*WTOriginalInputLayout)(id, SEL);
static char WTNativeRadiusKey;
static __weak UIView *WTInputRoot;
static dispatch_source_t WTSettingsObserver;
static __weak UIView *WTLastAppliedRoot;
static NSDictionary *WTLastAppliedSettings;
static NSUInteger WTLastAppliedKeyCount;
static void (*WTOriginalDidDisappear)(id, SEL, BOOL);
static void (*WTOriginalDidAppear)(id, SEL, BOOL);
static void WTObserveVisibleSettings(void);
static void WTReloadKeyboard(NSString *trigger, BOOL liveOnly);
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
static char WTReturnImageKey;
static char WTNativeReturnHiddenKey;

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
                        mainKey ? @"letter" : @"function") ?: original;
}

static UIColor *WTTextTint(id key, SEL selector) {
    UIColor *original = WTOriginalTint(key, selector);
    return WTOn() && original ? (WTTintForView(key) ?: original) : original;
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
    if (!rendered && symbol.length && [WTCurrent[WTIcons] boolValue]) {
        UIColor *tint = WTTintForView(key);
        if (!tint && WTOriginalTint)
            tint = WTOriginalTint(key, NSSelectorFromString(@"tintColorForCurrentState"));
        rendered = WTSymbol(symbol, original.size, tint ?: UIColor.labelColor);
    }
    return rendered ?: original;
}

static BOOL WTIsNewlineTitle(NSString *title) {
    return [title isEqual:@"换行"] || [title isEqual:@"換行"] ||
           [title isEqual:@"Return"] || [title isEqual:@"return"];
}

static NSString *WTCustomReturnText(id key, SEL selector) {
    NSString *original = WTOriginalReturnText(key, selector);
    if (!WTOn() || [WTCurrent[WTReturnMode] integerValue] != WTReturnCustomText ||
        !WTIsNewlineTitle(original)) return original;
    NSString *custom = WTCurrent[WTReturnText];
    return custom.length ? custom : original;
}

static void WTUpdateReturnIcon(UIView *key) {
    UIImageView *overlay = objc_getAssociatedObject(key, &WTReturnImageKey);
    BOOL imageMode = WTOn() && [WTCurrent[WTReturnMode] integerValue] == WTReturnCustomImage;
    UIImage *custom = imageMode ? WTThemeImage(WTCurrent, @"return") : nil;
    if (!overlay && !custom) return;
    UILabel *label = WTObject(key, NSSelectorFromString(@"label"));
    if (![label isKindOfClass:UILabel.class]) return;

    NSString *title = WTObject(key, NSSelectorFromString(@"mainTextForCurrentState"));
    BOOL newline = WTIsNewlineTitle(title);
    CGFloat width = CGRectGetWidth(key.bounds) - 10;
    CGFloat height = MIN(22, CGRectGetHeight(key.bounds) * 0.55);
    if (!custom || !newline || width < 10 || height < 8) {
        if (overlay) {
            NSNumber *wasHidden = objc_getAssociatedObject(key, &WTNativeReturnHiddenKey);
            if (wasHidden) label.hidden = wasHidden.boolValue;
            [overlay removeFromSuperview];
            objc_setAssociatedObject(key, &WTReturnImageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(key, &WTNativeReturnHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    if (!overlay) {
        overlay = [UIImageView new];
        overlay.contentMode = UIViewContentModeScaleAspectFit;
        overlay.userInteractionEnabled = NO;
        overlay.accessibilityElementsHidden = YES;
        [key addSubview:overlay];
        objc_setAssociatedObject(key, &WTReturnImageKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(key, &WTNativeReturnHiddenKey, @(label.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    overlay.frame = CGRectMake(CGRectGetMidX(key.bounds) - width / 2,
                               CGRectGetMidY(key.bounds) - height / 2, width, height);
    overlay.image = custom;
    overlay.alpha = label.alpha;
    label.hidden = YES;
}

static void WTReturnStyleChanged(UIView *key, SEL selector) {
    WTOriginalReturnStyle(key, selector);
    if (objc_getAssociatedObject(key, &WTReturnImageKey) ||
        (WTOn() && [WTCurrent[WTReturnMode] integerValue] == WTReturnCustomImage))
        [key setNeedsLayout];
}

static void WTKeyLayout(id key, SEL selector) {
    WTOriginalKeyLayout(key, selector);
    if (WTReturnKeyClass && [key isKindOfClass:WTReturnKeyClass]) WTUpdateReturnIcon(key);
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
    UIColor *themeTint = WTOn() ? WTTintForView(button) : nil;
    if (themeTint) {
        if (!baseTint) objc_setAssociatedObject(button, &WTBaseTintKey, button.tintColor,
                                               OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        button.tintColor = themeTint;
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
        if (!replacement && usePreset) replacement = WTSymbol(symbol, icon.size, button.tintColor ?: UIColor.labelColor);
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
        dispatch_async(dispatch_get_main_queue(), ^{ WTReloadKeyboard(@"input-layout", NO); });
    }
    WTToolbarButton(WTObject(view, NSSelectorFromString(@"logoButton")), @"brand", nil);
    id base = objc_getAssociatedObject(view, &WTBaseBackgroundKey);
    UIColor *background = WTOn() ? WTThemeColor(WTCurrent, WTDark(view), @"background") : nil;
    if (background) {
        if (!base) objc_setAssociatedObject(view, &WTBaseBackgroundKey, view.backgroundColor ?: NSNull.null,
                                               OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.backgroundColor = background;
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
        if (WTReturnKeyClass && [view isKindOfClass:WTReturnKeyClass])
            WTUpdateAppearance(view, @"setNeedsUpdateMainTitle");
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

static UIView *WTVisibleKeyboardRoot(void) {
    UIView *controllerView = WTKeyboardController.viewIfLoaded;
    return controllerView.window ? controllerView : (WTInputRoot.window ? WTInputRoot : nil);
}

static void WTReloadKeyboard(NSString *trigger, BOOL liveOnly) {
    NSString *readStatus = nil;
    NSDictionary *snapshot = WTReadSettingsWithStatus(&readStatus);
    NSString *revision = snapshot[WTRevision];
    if (liveOnly && ![snapshot[WTLiveApply] boolValue]) {
        if ([trigger isEqual:@"notification"]) {
            WTLog(@"%@ ignored read=%@ revision=%@", trigger, readStatus, revision ?: @"none");
        }
        return;
    }

    WTCurrent = snapshot;
    UIView *root = WTVisibleKeyboardRoot();
    if (!root) {
        WTLog(@"%@ read=%@ revision=%@ keyboard_visible=0", trigger, readStatus, revision ?: @"none");
        return;
    }

    UIViewController *controller = WTKeyboardController;
    BOOL fullAccess = [controller isKindOfClass:UIInputViewController.class] &&
                      ((UIInputViewController *)controller).hasFullAccess;
    WTPrepareClickSound(fullAccess ? snapshot[WTAudioAsset] : nil);
    BOOL reused = WTLastAppliedRoot == root && [WTLastAppliedSettings isEqual:snapshot];
    NSUInteger keys = WTLastAppliedKeyCount;
    if (!reused) {
        [root layoutIfNeeded];
        keys = WTRefreshView(root);
        [root layoutIfNeeded];
        if (keys) {
            WTLastAppliedRoot = root;
            WTLastAppliedSettings = snapshot;
            WTLastAppliedKeyCount = keys;
        }
    }
    uint32_t acknowledgement = keys && revision ? notify_post(WTAcknowledgementName(revision).UTF8String) : 0;
    if (!reused || acknowledgement != NOTIFY_STATUS_OK) {
        WTLog(@"%@ read=%@ visible=1 full_access=%d keys=%lu enabled=%d radius=%@ gap=%@ revision=%@ ack=%@",
              trigger, readStatus, fullAccess, (unsigned long)keys, WTOn(), snapshot[WTRadius],
              snapshot[WTGap], revision ?: @"none",
              keys && revision ? @(acknowledgement).description : @"skipped");
    }
}

static void WTStopObservingSettings(void) {
    if (!WTSettingsObserver) return;
    dispatch_source_cancel(WTSettingsObserver);
    WTSettingsObserver = nil;
}

// Atomic writes replace the plist, so watch its containing directory while the keyboard is open.
static void WTObserveVisibleSettings(void) {
    if (WTSettingsObserver) return;
    NSURL *directory = WTContainerURL();
    if (!directory) return;
    int fd = open(directory.fileSystemRepresentation, O_EVTONLY | O_CLOEXEC);
    if (fd < 0) {
        WTLog(@"settings watcher open failed errno=%d", errno);
        return;
    }
    WTSettingsObserver = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, (uintptr_t)fd,
                                                DISPATCH_VNODE_WRITE, dispatch_get_main_queue());
    if (!WTSettingsObserver) {
        close(fd);
        return;
    }
    dispatch_source_set_cancel_handler(WTSettingsObserver, ^{ close(fd); });
    dispatch_source_set_event_handler(WTSettingsObserver, ^{
        if (WTVisibleKeyboardRoot()) WTReloadKeyboard(@"settings-file", YES);
        else WTStopObservingSettings();
    });
    dispatch_resume(WTSettingsObserver);
}

static void WTKeyboardAppear(id controller, SEL selector, BOOL animated) {
    WTKeyboardController = controller;
    WTCurrent = WTReadSettings();
    WTOriginalKeyboardAppear(controller, selector, animated);
}

static void WTKeyboardDidAppear(id controller, SEL selector, BOOL animated) {
    WTOriginalDidAppear(controller, selector, animated);
    WTKeyboardController = controller;
    WTLastAppliedRoot = nil;
    WTLog(@"keyboard appeared");
    WTObserveVisibleSettings();
    WTReloadKeyboard(@"appear", NO);
}

static void WTKeyboardDidDisappear(id controller, SEL selector, BOOL animated) {
    WTOriginalDidDisappear(controller, selector, animated);
    if (WTKeyboardController != controller) return;
    WTStopObservingSettings();
    WTPrepareClickSound(nil);
    WTLastAppliedRoot = nil;
    WTInputRoot = nil;
    WTLog(@"keyboard disappeared");
}

void WTInstallKeyboardTheme(void) {
    WTOriginalKeyboardAppear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBInputViewController"), @selector(viewWillAppear:),
        (IMP)WTKeyboardAppear, 'v', 3);
    WTOriginalDidAppear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBInputViewController"), @selector(viewDidAppear:),
        (IMP)WTKeyboardDidAppear, 'v', 3);
    WTOriginalDidDisappear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBInputViewController"), @selector(viewDidDisappear:),
        (IMP)WTKeyboardDidDisappear, 'v', 3);
    WTCurrent = WTReadSettings();
    Class key = NSClassFromString(@"WBKeyView");
    WTReturnKeyClass = NSClassFromString(@"WBReturnKeyView");
    WTOriginalReturnText = (NSString *(*)(id, SEL))WTReplaceMethod(WTReturnKeyClass,
        NSSelectorFromString(@"mainTextForCurrentState"), (IMP)WTCustomReturnText, '@', 2);
    WTOriginalReturnStyle = (void (*)(id, SEL))WTReplaceMethod(WTReturnKeyClass,
        NSSelectorFromString(@"updateReturnStyle"), (IMP)WTReturnStyleChanged, 'v', 2);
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
    WTInstallClickSound();
    static int reloadToken;
    NSString *notification = (__bridge NSString *)WTReloadNotification;
    uint32_t status = notify_register_dispatch(notification.UTF8String, &reloadToken, dispatch_get_main_queue(),
        ^(__unused int token) { WTReloadKeyboard(@"notification", YES); });
    WTLog(@"hooks appear=%d/%d disappear=%d layout=%d key=%d color=%d font=%d icon=%d return=%d toolbar=%d notify=%u",
          WTOriginalKeyboardAppear != NULL, WTOriginalDidAppear != NULL, WTOriginalDidDisappear != NULL,
          WTOriginalInputLayout != NULL, WTOriginalKeyLayout != NULL, WTOriginalBackground != NULL,
          WTOriginalMainFont != NULL, WTOriginalIcon != NULL, WTOriginalReturnStyle != NULL,
          WTOriginalToolbarAppearance != NULL, status);
}
