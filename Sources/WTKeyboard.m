#import "WTTheme.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static NSDictionary<NSString *, NSNumber *> *WTCurrent;
static void (*WTOriginalKeyboardAppear)(id, SEL, BOOL);
static void (*WTOriginalKeyLayout)(id, SEL);
static void (*WTOriginalToolbarAppearance)(id, SEL);
static void (*WTOriginalLogoLayout)(id, SEL);
static CGFloat (*WTOriginalRadius)(id, SEL);
static id (*WTOriginalBackground)(id, SEL);
static id (*WTOriginalTint)(id, SEL);
static id (*WTOriginalMainFont)(id, SEL);
static id (*WTOriginalUpFont)(id, SEL);
static id (*WTOriginalCandidateFont)(id, SEL);
static id (*WTOriginalIcon)(id, SEL);
static char WTMaskKey;
static char WTBaseTintKey;
static char WTBaseFillKey;
static char WTBaseIconKey;

static BOOL WTOn(void) { return [WTCurrent[WTEnabled] boolValue]; }

static BOOL WTDark(id object) {
    return [object isKindOfClass:UIView.class] &&
           ((UIView *)object).traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}

static UIColor *WTTintForView(id view) {
    return WTIconColor([WTCurrent[WTPalette] integerValue], WTDark(view));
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

static NSString *WTShiftSymbol(id key) {
    SEL state = NSSelectorFromString(@"keyStyleIndex");
    if (![key respondsToSelector:state]) return nil;
    Method method = class_getInstanceMethod(object_getClass(key), state);
    char type[4] = {0};
    if (!method || method_getNumberOfArguments(method) != 2) return nil;
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != 'q') return nil;
    NSInteger index = ((NSInteger (*)(id, SEL))method_getImplementation(method))(key, state);
    NSArray *symbols = @[@"shift", @"shift.fill", @"capslock.fill"];
    return index >= 0 && index < (NSInteger)symbols.count ? symbols[index] : nil;
}

static UIColor *WTBackground(id key, SEL selector) {
    UIColor *original = WTOriginalBackground(key, selector);
    NSString *name = WTKeyName(key);
    if (!WTOn() || !original || !name.length) return original;
    BOOL mainKey = name.length == 1 || [name isEqualToString:@"SPACE"];
    return WTKeyColor([WTCurrent[WTPalette] integerValue], WTDark(key), !mainKey, WTHighlighted(key));
}

static UIColor *WTTextTint(id key, SEL selector) {
    UIColor *original = WTOriginalTint(key, selector);
    return WTOn() && original ? WTTintForView(key) : original;
}

static UIFont *WTMainFont(id key, SEL selector) {
    UIFont *original = WTOriginalMainFont(key, selector);
    return WTOn() ? WTFontWithChoice(original, [WTCurrent[WTFont] integerValue]) : original;
}

static UIFont *WTUpFont(id key, SEL selector) {
    UIFont *original = WTOriginalUpFont(key, selector);
    return WTOn() ? WTFontWithChoice(original, [WTCurrent[WTFont] integerValue]) : original;
}

static UIFont *WTCandidateFont(id view, SEL selector) {
    UIFont *original = WTOriginalCandidateFont(view, selector);
    return WTOn() ? WTFontWithChoice(original, [WTCurrent[WTFont] integerValue]) : original;
}

static CGFloat WTKeyRadius(id item, SEL selector) {
    CGFloat original = WTOriginalRadius(item, selector);
    return WTOn() ? [WTCurrent[WTRadius] doubleValue] : original;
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

static UIImage *WTKeyIcon(id key, SEL selector) {
    UIImage *original = WTOriginalIcon(key, selector);
    if (!WTOn() || ![WTCurrent[WTIcons] boolValue] || ![original isKindOfClass:UIImage.class]) return original;
    NSString *name = WTKeyName(key);
    NSString *symbol = nil;
    if ([name isEqualToString:@"DEL"]) symbol = WTHighlighted(key) ? @"delete.left.fill" : @"delete.left";
    if ([name isEqualToString:@"EMOTION"]) symbol = @"face.smiling";
    if ([name isEqualToString:@"CHANGE"]) symbol = @"character.bubble";
    if ([name isEqualToString:@"SHIFT"]) symbol = WTShiftSymbol(key);
    return WTSymbol(symbol, original.size, WTTintForView(key)) ?: original;
}

static void WTKeyLayout(id key, SEL selector) {
    WTOriginalKeyLayout(key, selector);
    id candidate = WTObject(key, NSSelectorFromString(@"backgroundLayer"));
    if (![candidate isKindOfClass:CALayer.class]) return;
    CALayer *layer = candidate;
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

static void WTToolbarButton(UIView *button, NSString *symbol) {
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
    if (WTOn() && [WTCurrent[WTIcons] boolValue] && !control.selected && !control.highlighted) {
        UIImage *icon = baseIcon ?: [control imageForState:UIControlStateNormal];
        UIImage *replacement = WTSymbol(symbol, icon.size, WTTintForView(button));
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
    WTToolbarButton(WTObject(bar, NSSelectorFromString(@"voiceInputButton")), @"mic");
    WTToolbarButton(WTObject(bar, NSSelectorFromString(@"pasteboardStayButton")), @"list.clipboard");
}

static void WTLogoLayout(id view, SEL selector) {
    WTOriginalLogoLayout(view, selector);
    id inner = WTObject(view, NSSelectorFromString(@"innerLayer"));
    if (![inner isKindOfClass:CALayer.class]) return;
    CALayer *layer = inner;
    id base = objc_getAssociatedObject(layer, &WTBaseFillKey);
    if (WTOn()) {
        if (!base && layer.backgroundColor) {
            objc_setAssociatedObject(layer, &WTBaseFillKey, (__bridge id)layer.backgroundColor,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (layer.backgroundColor) layer.backgroundColor = WTTintForView(view).CGColor;
    } else if (base) {
        layer.backgroundColor = (__bridge CGColorRef)base;
        objc_setAssociatedObject(layer, &WTBaseFillKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void WTKeyboardAppear(id controller, SEL selector, BOOL animated) {
    WTCurrent = WTReadSettings();
    WTOriginalKeyboardAppear(controller, selector, animated);
}

void WTInstallKeyboardTheme(void) {
    WTOriginalKeyboardAppear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBInputViewController"), @selector(viewWillAppear:),
        (IMP)WTKeyboardAppear, 'v', 3);
    if (!WTOriginalKeyboardAppear) return;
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
    WTOriginalRadius = (CGFloat (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBKeyViewItem"),
        @selector(cornerRadius), (IMP)WTKeyRadius, 'd', 2);
    WTOriginalToolbarAppearance = (void (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBFunctionToolBar"),
        NSSelectorFromString(@"updateButtonsAppearance"), (IMP)WTToolbarAppearance, 'v', 2);
    WTOriginalLogoLayout = (void (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBLogoIconPlus"),
        @selector(layoutSubviews), (IMP)WTLogoLayout, 'v', 2);
}
