#import "WTTheme.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <string.h>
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
static id (*WTOriginalForeground)(id, SEL);
static CGFloat (*WTOriginalItemRadius)(id, SEL);
static void (*WTOriginalSetTitle)(id, SEL, NSString *);
static void (*WTOriginalSetUpTitle)(id, SEL, NSString *);
static id (*WTOriginalTint)(id, SEL);
static id (*WTOriginalSubTint)(id, SEL);
static void (*WTOriginalButtonLayout)(UIView *, SEL);
static void (*WTOriginalCandidateLayout)(UIView *, SEL);
static void (*WTOriginalCandidateText)(UIView *, SEL);
static void (*WTOriginalCandidateFocus)(UIView *, SEL);
static Class WTCandidateViewClass;
static Class WTCandidateCellClass;
static char WTToolbarDiskKey;
static char WTToolbarDiskBaseKey;
static char WTCandidateBarKey;
static char WTCandidateBarBaseKey;
static char WTCandidateFocusKey;
static id (*WTOriginalCandidateFont)(id, SEL);
static id (*WTOriginalIcon)(id, SEL);
static char WTMaskKey;
static char WTBaseTintKey;
static char WTPanelColorLayerKey;
static char WTKeyFontActiveKey;
static char WTLabelOriginalTextKey;
static char WTLabelStyledTextKey;
static char WTLabelFontSettingsKey;
static char WTToolbarSlotKey;
static char WTToolbarOriginalImagesKey;
static char WTToolbarReplacementsKey;
static Class WTToolBarButtonClass;
static void (*WTOriginalSetButtonImage)(UIButton *, SEL, UIImage *, UIControlState);
static UIButton *(*WTOriginalLogoFactory)(id, SEL);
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

static NSString *WTFunctionSlot(id key) {
    static NSDictionary *slots;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        slots = @{@"SHIFT":@"shift", @"123":@"numbers", @"T9_123":@"numbers",
                  @"EMOTION":@"emoji", @",":@"comma", @"，":@"comma", @"COMMA":@"comma",
                  @"AT":@"at", @"CHANGE":@"language", @"DEL":@"delete",
                  @"RETURN":@"return", @"ENTER":@"return", @"NEWLINE":@"return",
                  @"SWITCH":@"switch", @"SYMB":@"symbols", @"BACK":@"back",
                  @"ABC":@"letters", @"SPACE":@"space"};
    });
    NSString *name = WTKeyName(key);
    return name.length ? slots[name] : nil;
}

static UIColor *WTKeySpecificTint(id key) {
    return WTOn() ? WTElementColor(WTCurrent, WTDark(key), WTFunctionSlot(key), @"tint") : nil;
}

static UIColor *WTKeyFillOverride(id key) {
    if (!WTOn() || !WTKeyName(key).length) return nil;
    NSString *slot = WTFunctionSlot(key);
    BOOL mainKey = !slot || [slot isEqual:@"space"];
    BOOL pressed = WTHighlighted(key);
    BOOL dark = WTDark(key);
    UIColor *specific = WTElementColor(WTCurrent, dark, slot, pressed ? @"pressed" : @"fill");
    return specific ?: WTThemeColor(WTCurrent, dark, pressed ? @"pressed" : mainKey ? @"letter" : @"function");
}

static UIColor *WTBackground(id key, SEL selector) {
    return WTKeyFillOverride(key) ?: WTOriginalBackground(key, selector);
}

static UIImage *WTForeground(id key, SEL selector) {
    UIColor *fill = WTKeyFillOverride(key);
    if (fill && CGColorGetAlpha(fill.CGColor) < 1.0) return nil;
    return WTOriginalForeground(key, selector);
}

static CGFloat WTItemRadius(id item, SEL selector) {
    return WTOn() ? [WTCurrent[WTRadius] doubleValue] : WTOriginalItemRadius(item, selector);
}

static UIColor *WTTextTint(id key, SEL selector) {
    UIColor *original = WTOriginalTint(key, selector);
    return WTOn() && original ? (WTKeySpecificTint(key) ?: WTTintForView(key) ?: original) : original;
}

static UIColor *WTSubTextTint(id key, SEL selector) {
    return WTKeySpecificTint(key) ?: WTOriginalSubTint(key, selector);
}

static void WTStyleLabel(id label) {
    SEL setText = @selector(setAttributedText:);
    if (![label respondsToSelector:setText]) return;
    NSAttributedString *displayed = WTObject(label, @selector(attributedText));
    if (![displayed isKindOfClass:NSAttributedString.class] || !displayed.length) return;

    NSAttributedString *previous = objc_getAssociatedObject(label, &WTLabelStyledTextKey);
    BOOL previouslyStyled = [previous isEqualToAttributedString:displayed];
    BOOL enabled = WTOn() && ([WTCurrent[WTFont] integerValue] != 0 || [WTCurrent[WTFontAsset] count] > 0);
    NSArray *fontSettings = enabled ? @[WTCurrent[WTFont] ?: @0, WTCurrent[WTFontAsset] ?: @{}] : nil;
    if (previouslyStyled && [fontSettings isEqual:objc_getAssociatedObject(label, &WTLabelFontSettingsKey)])
        return;
    NSAttributedString *original = previouslyStyled ? objc_getAssociatedObject(label, &WTLabelOriginalTextKey) : displayed;
    original = original ?: displayed;
    NSMutableAttributedString *styled = enabled ? [original mutableCopy] : nil;
    NSRange all = NSMakeRange(0, original.length);
    if (styled) [original enumerateAttribute:NSFontAttributeName inRange:all options:0
                    usingBlock:^(id value, NSRange range, __unused BOOL *stop) {
        if (![value isKindOfClass:UIFont.class]) return;
        UIFont *font = WTThemeFont(WTCurrent, value);
        if (font && ![font isEqual:value]) [styled addAttribute:NSFontAttributeName value:font range:range];
    }];
    NSAttributedString *result = styled ?: original;
    if (![result isEqualToAttributedString:displayed])
        ((void (*)(id, SEL, NSAttributedString *))objc_msgSend)(label, setText, result);

    BOOL changed = styled && ![styled isEqualToAttributedString:original];
    objc_setAssociatedObject(label, &WTLabelOriginalTextKey, changed ? original : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(label, &WTLabelStyledTextKey, changed ? result : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(label, &WTLabelFontSettingsKey, changed ? fontSettings : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WTStyleKeyLabels(id key) {
    BOOL enabled = WTOn() && ([WTCurrent[WTFont] integerValue] != 0 || [WTCurrent[WTFontAsset] count] > 0);
    if (!enabled && !objc_getAssociatedObject(key, &WTKeyFontActiveKey)) return;
    WTStyleLabel(WTObject(key, NSSelectorFromString(@"label")));
    WTStyleLabel(WTObject(key, NSSelectorFromString(@"subLabel")));
    objc_setAssociatedObject(key, &WTKeyFontActiveKey, enabled ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WTSetTitle(id key, SEL selector, NSString *title) {
    WTOriginalSetTitle(key, selector, title);
    WTStyleKeyLabels(key);
}

static void WTSetUpTitle(id key, SEL selector, NSString *title) {
    WTOriginalSetUpTitle(key, selector, title);
    WTStyleKeyLabels(key);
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

static UIImage *WTFitIcon(UIImage *image, CGSize size, CGFloat fraction, CGFloat limit) {
    if (!image || size.width < 4 || size.height < 4 || size.width > 120 || size.height > 120) return nil;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        CGFloat width = MIN(size.width * fraction, limit);
        CGFloat height = MIN(size.height * fraction, limit);
        CGFloat scale = MIN(width / image.size.width, height / image.size.height);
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
    UIImage *rendered = WTFitIcon(custom, original.size, 0.82, 18);
    if (!rendered && symbol.length && [WTCurrent[WTIcons] boolValue]) {
        UIColor *tint = WTTintForView(key);
        if (!tint && WTOriginalTint)
            tint = WTOriginalTint(key, NSSelectorFromString(@"tintColorForCurrentState"));
        CGSize cap = CGSizeMake(MIN(original.size.width, 18), MIN(original.size.height, 18));
        rendered = WTSymbol(symbol, cap, tint ?: UIColor.labelColor);
    }
    UIImage *result = rendered ?: original;
    UIColor *specific = WTKeySpecificTint(key);
    return specific ? [result imageWithTintColor:specific renderingMode:UIImageRenderingModeAlwaysOriginal] : result;
}

static BOOL WTIsNewlineTitle(NSString *title) {
    return [title isEqual:@"换行"] || [title isEqual:@"換行"] ||
           [title isEqual:@"Return"] || [title isEqual:@"return"] ||
           [title isEqual:@"完成"] || [title isEqual:@"Done"] || [title isEqual:@"done"];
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
    UIView *label = WTObject(key, NSSelectorFromString(@"label"));
    if (![label isKindOfClass:UIView.class]) return;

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
    UIColor *tint = WTKeySpecificTint(key);
    overlay.image = tint ? [custom imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal] : custom;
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
    WTStyleKeyLabels(key);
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

static NSString *WTToolbarSlot(UIButton *button) {
    NSString *slot = objc_getAssociatedObject(button, &WTToolbarSlotKey);
    if (slot) return slot;
    if (!WTToolBarButtonClass || ![button isKindOfClass:WTToolBarButtonClass]) return nil;
    SEL selector = NSSelectorFromString(@"func");
    Method method = class_getInstanceMethod(object_getClass(button), selector);
    if (!method || strcmp(method_getTypeEncoding(method), "Q16@0:8") != 0) return nil;
    // Build 755 maps function 23 to icon_keybar_clipboard_24.
    NSUInteger function = ((NSUInteger (*)(id, SEL))objc_msgSend)(button, selector);
    return function == 23 ? @"clipboard" : nil;
}

static BOOL WTToolbarState(NSString *slot, UIControlState state) {
    if ([slot isEqual:@"clipboard"])
        return (state & ~(UIControlStateHighlighted | UIControlStateSelected)) == 0;
    return slot && (state == UIControlStateNormal || state == UIControlStateHighlighted);
}

static UIImage *WTToolbarReplacement(UIButton *control, NSString *slot, UIImage *base) {
    if (!WTOn() || !base) return nil;
    UIImage *custom = WTThemeImage(WTCurrent, slot);
    NSString *symbol = nil;
    UIColor *tint = nil;
    if (!custom && [WTCurrent[WTIcons] boolValue]) {
        symbol = [slot isEqual:@"clipboard"] ? @"list.clipboard" : [slot isEqual:@"voice"] ? @"mic" : nil;
        if (symbol) tint = WTTintForView(control) ?: control.tintColor ?: UIColor.labelColor;
    }
    if (!custom && !symbol) return nil;

    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 24; });
    NSArray *dimensions = @[@(base.size.width), @(base.size.height)];
    NSArray *key = custom ? @[custom, dimensions] : @[symbol, tint, dimensions];
    UIImage *image = [cache objectForKey:key];
    if (!image) {
        CGSize cap = CGSizeMake(MIN(base.size.width, 18), MIN(base.size.height, 18));
        image = custom ? WTFitIcon(custom, base.size, 0.81, 18) : WTSymbol(symbol, cap, tint);
        if (image) [cache setObject:image forKey:key];
    }
    return image;
}

static void WTApplyToolbarImage(UIButton *button, SEL selector, UIImage *base, UIControlState state) {
    NSString *slot = WTToolbarSlot(button);
    NSMutableDictionary *originals = objc_getAssociatedObject(button, &WTToolbarOriginalImagesKey);
    NSMutableDictionary *replacements = objc_getAssociatedObject(button, &WTToolbarReplacementsKey);
    NSNumber *stateKey = @(state);
    UIImage *replacement = WTToolbarState(slot, state) ? WTToolbarReplacement(button, slot, base) : nil;
    if (replacement && !replacements) {
        originals = [NSMutableDictionary new];
        replacements = [NSMutableDictionary new];
        objc_setAssociatedObject(button, &WTToolbarOriginalImagesKey, originals, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(button, &WTToolbarReplacementsKey, replacements, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    originals[stateKey] = replacement ? base : nil;
    replacements[stateKey] = replacement;
    WTOriginalSetButtonImage(button, selector, replacement ?: base, state);
}

static void WTSetButtonImage(UIButton *control, SEL selector, UIImage *image, UIControlState state) {
    if (WTToolbarSlot(control)) WTApplyToolbarImage(control, selector, image, state);
    else WTOriginalSetButtonImage(control, selector, image, state);
}

static void WTRoundedBackdrop(UIView *view, const void *key, UIColor *color, CGRect rect, CGFloat radius) {
    CALayer *layer = objc_getAssociatedObject(view, key);
    if (!color) {
        if (layer) {
            [layer removeFromSuperlayer];
            objc_setAssociatedObject(view, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!layer) {
        layer = [CALayer layer];
        layer.cornerCurve = kCACornerCurveContinuous;
        [view.layer insertSublayer:layer atIndex:0];
        objc_setAssociatedObject(view, key, layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.frame = rect;
    layer.cornerRadius = MIN(MAX(0, radius), MIN(CGRectGetWidth(rect), CGRectGetHeight(rect)) / 2);
    layer.backgroundColor = color.CGColor;
    [CATransaction commit];
}

static void WTToolbarDisk(UIButton *button, NSString *slot) {
    BOOL supported = [slot isEqual:@"brand"] || [slot isEqual:@"voice"] || [slot isEqual:@"clipboard"];
    if (!supported) return;
    UIColor *color = WTOn() ? WTElementColor(WTCurrent, WTDark(button), slot, @"fill") : nil;
    NSNumber *size = WTOn() ? WTElementMetric(WTCurrent, slot, @"size") : nil;
    NSNumber *roundness = WTOn() ? WTElementMetric(WTCurrent, slot, @"radius") : nil;
    id base = objc_getAssociatedObject(button, &WTToolbarDiskBaseKey);
    if (!color && !size && !roundness) {
        if (base) {
            button.backgroundColor = base == NSNull.null ? nil : base;
            objc_setAssociatedObject(button, &WTToolbarDiskBaseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        WTRoundedBackdrop(button, &WTToolbarDiskKey, nil, CGRectZero, 0);
        return;
    }
    UIColor *native = button.backgroundColor;
    if (!base || (native && CGColorGetAlpha(native.CGColor) > 0)) {
        base = native ?: NSNull.null;
        objc_setAssociatedObject(button, &WTToolbarDiskBaseKey, base, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![native isEqual:UIColor.clearColor]) button.backgroundColor = UIColor.clearColor;
    CGFloat fit = MIN(CGRectGetWidth(button.bounds), CGRectGetHeight(button.bounds));
    CGFloat diameter = size ? MIN(fit, size.doubleValue) : MIN(fit, 34);
    CGRect rect = CGRectMake(CGRectGetMidX(button.bounds) - diameter / 2, CGRectGetMidY(button.bounds) - diameter / 2,
                             diameter, diameter);
    UIColor *nativeFill = base == NSNull.null ? nil : base;
    WTRoundedBackdrop(button, &WTToolbarDiskKey, color ?: nativeFill ?: UIColor.tertiarySystemFillColor,
                      rect, roundness ? roundness.doubleValue : diameter / 2);
}

static void WTButtonLayout(UIView *button, SEL selector) {
    WTOriginalButtonLayout(button, selector);
    if ([button isKindOfClass:UIButton.class])
        WTToolbarDisk((UIButton *)button, WTToolbarSlot((UIButton *)button));
}

static void WTToolbarButton(id view, NSString *slot) {
    Class buttonClass = NSClassFromString(@"WBButton");
    if (!buttonClass || ![view isKindOfClass:buttonClass] || !WTOriginalSetButtonImage) return;
    UIButton *control = view;
    slot = slot ?: WTToolbarSlot(control);
    if (!slot) return;
    if (!objc_getAssociatedObject(control, &WTToolbarSlotKey))
        objc_setAssociatedObject(control, &WTToolbarSlotKey, slot, OBJC_ASSOCIATION_COPY_NONATOMIC);
    WTToolbarDisk(control, slot);

    UIColor *baseTint = objc_getAssociatedObject(control, &WTBaseTintKey);
    UIColor *themeTint = WTOn() ? WTTintForView(control) : nil;
    if (themeTint) {
        if (!baseTint) objc_setAssociatedObject(control, &WTBaseTintKey, control.tintColor,
                                               OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (![control.tintColor isEqual:themeTint]) control.tintColor = themeTint;
    } else if (baseTint) {
        control.tintColor = baseTint;
        objc_setAssociatedObject(control, &WTBaseTintKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    NSDictionary *originals = objc_getAssociatedObject(control, &WTToolbarOriginalImagesKey);
    NSDictionary *replacements = objc_getAssociatedObject(control, &WTToolbarReplacementsKey);
    const UIControlState states[] = { UIControlStateNormal, UIControlStateSelected };
    for (NSUInteger i = 0; i < sizeof(states) / sizeof(states[0]); i++) {
        UIControlState state = states[i];
        if (!WTToolbarState(slot, state)) continue;
        UIImage *current = [control imageForState:state];
        UIImage *oldReplacement = replacements[@(state)];
        UIImage *base = oldReplacement && current == oldReplacement ? originals[@(state)] : current;
        UIImage *replacement = WTToolbarReplacement(control, slot, base);
        if (current != (replacement ?: base))
            WTApplyToolbarImage(control, @selector(setImage:forState:), base, state);
    }

    // Native code also sets these two states on some toolbar buttons.
    for (NSNumber *number in [originals.allKeys copy]) {
        UIControlState state = number.unsignedIntegerValue;
        if (!(state & UIControlStateHighlighted)) continue;
        UIImage *base = originals[number];
        UIImage *replacement = WTToolbarReplacement(control, slot, base);
        if (replacements[number] != replacement)
            WTApplyToolbarImage(control, @selector(setImage:forState:), base, state);
    }
}

static UIButton *WTLogoFactory(id factory, SEL selector) {
    UIButton *button = WTOriginalLogoFactory(factory, selector);
    WTToolbarButton(button, @"brand");
    return button;
}

static void WTToolbarAppearance(id bar, SEL selector) {
    WTOriginalToolbarAppearance(bar, selector);
    WTToolbarButton(WTObject(bar, NSSelectorFromString(@"voiceInputButton")), @"voice");
    WTToolbarButton(WTObject(bar, NSSelectorFromString(@"pasteboardStayButton")), @"clipboard");
}

static void WTUpdatePanelColor(UIView *view) {
    UIColor *background = WTOn() ? WTThemeColor(WTCurrent, WTDark(view), @"background") : nil;
    WTRoundedBackdrop(view, &WTPanelColorLayerKey, background, view.bounds, 24);
}

static void WTInputLayout(UIView *view, SEL selector) {
    WTOriginalInputLayout(view, selector);
    if (view.window && WTInputRoot != view) {
        WTInputRoot = view;
        WTObserveVisibleSettings();
        dispatch_async(dispatch_get_main_queue(), ^{ WTReloadKeyboard(@"input-layout", NO); });
    }
    WTToolbarButton(WTObject(view, NSSelectorFromString(@"logoButton")), @"brand");
    WTUpdatePanelColor(view);
}

static void WTUpdateAppearance(UIView *view, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if ([view respondsToSelector:selector]) {
        ((void (*)(id, SEL))[view methodForSelector:selector])(view, selector);
    }
}

static BOOL WTCandidateIsFocused(UIView *cell) {
    SEL selector = NSSelectorFromString(@"focusedStyle");
    Method method = class_getInstanceMethod(object_getClass(cell), selector);
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char type[4] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != 'B' && type[0] != 'c') return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(cell, selector);
}

static void WTCandidateText(UIView *cell, SEL selector) {
    WTOriginalCandidateText(cell, selector);
    if (!WTOn() || !WTCandidateIsFocused(cell)) return;
    UIColor *color = WTElementColor(WTCurrent, WTDark(cell), @"candidateFocus", @"tint");
    if (!color) return;
    id label = WTObject(cell, NSSelectorFromString(@"textLabel"));
    NSAttributedString *title = WTObject(label, @selector(attributedText));
    if (![title isKindOfClass:NSAttributedString.class] || !title.length ||
        ![label respondsToSelector:@selector(setAttributedText:)]) return;
    NSMutableAttributedString *updated = [title mutableCopy];
    [updated addAttribute:NSForegroundColorAttributeName value:color range:NSMakeRange(0, updated.length)];
    ((void (*)(id, SEL, NSAttributedString *))objc_msgSend)(label, @selector(setAttributedText:), updated);
}

static void WTCandidateFocus(UIView *cell, SEL selector) {
    WTOriginalCandidateFocus(cell, selector);
    BOOL focused = WTOn() && WTCandidateIsFocused(cell);
    UIColor *color = focused ? WTElementColor(WTCurrent, WTDark(cell), @"candidateFocus", @"fill") : nil;
    NSNumber *radius = focused ? WTElementMetric(WTCurrent, @"candidateFocus", @"radius") : nil;
    CALayer *native = WTObject(cell, NSSelectorFromString(@"backgroundLayer"));
    BOOL validLayer = [native isKindOfClass:CALayer.class];
    if (validLayer && (color || radius)) {
        native.hidden = YES;
        if (!color && native.backgroundColor) color = [UIColor colorWithCGColor:native.backgroundColor];
    }
    if (!color && radius) color = UIColor.tertiarySystemFillColor;
    CGFloat corner = radius ? radius.doubleValue : validLayer ? native.cornerRadius : 8;
    WTRoundedBackdrop(cell, &WTCandidateFocusKey, color, cell.bounds, corner);
}

static void WTCandidateLayout(UIView *view, SEL selector) {
    WTOriginalCandidateLayout(view, selector);
    UIColor *color = WTOn() ? WTElementColor(WTCurrent, WTDark(view), @"candidateBar", @"fill") : nil;
    NSNumber *radius = WTOn() ? WTElementMetric(WTCurrent, @"candidateBar", @"radius") : nil;
    id base = objc_getAssociatedObject(view, &WTCandidateBarBaseKey);
    if (color || radius) {
        UIColor *native = view.backgroundColor;
        if (!base || (native && CGColorGetAlpha(native.CGColor) > 0)) {
            base = native ?: NSNull.null;
            objc_setAssociatedObject(view, &WTCandidateBarBaseKey, base, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (![native isEqual:UIColor.clearColor]) view.backgroundColor = UIColor.clearColor;
        if (!color) color = base == NSNull.null ? UIColor.tertiarySystemFillColor : base;
    } else if (base) {
        view.backgroundColor = base == NSNull.null ? nil : base;
        objc_setAssociatedObject(view, &WTCandidateBarBaseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    WTRoundedBackdrop(view, &WTCandidateBarKey, color, view.bounds, radius ? radius.doubleValue : 8);
    WTToolbarButton(WTObject(view, NSSelectorFromString(@"expandButton")), @"candidateExpand");
}

static NSUInteger WTRefreshView(UIView *view) {
    BOOL key = [view isKindOfClass:NSClassFromString(@"WBKeyView")];
    if (key) {
        WTUpdateAppearance(view, @"setNeedsUpdateAppearance");
        if (WTReturnKeyClass && [view isKindOfClass:WTReturnKeyClass])
            WTUpdateAppearance(view, @"setNeedsUpdateMainTitle");
        WTUpdateAppearance(view, @"setNeedsUpdateTitleFont");
        WTUpdateAppearance(view, @"setNeedsUpdateImage");
        WTStyleKeyLabels(view);
    } else if (WTCandidateCellClass && [view isKindOfClass:WTCandidateCellClass]) {
        WTUpdateAppearance(view, @"applyLabelAttributedText");
        WTUpdateAppearance(view, @"updateHighlightedBg");
    } else if ([view isKindOfClass:NSClassFromString(@"WBFunctionToolBar")]) {
        WTUpdateAppearance(view, @"updateButtonsAppearance");
    } else if (WTToolBarButtonClass && [view isKindOfClass:WTToolBarButtonClass]) {
        WTToolbarButton(view, nil);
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
    WTOriginalSubTint = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"subTintColorForCurrentState"),
                                                       (IMP)WTSubTextTint, '@', 2);
    WTOriginalForeground = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"foregroundImageForCurrentState"),
                                                           (IMP)WTForeground, '@', 2);
    WTOriginalItemRadius = (CGFloat (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBKeyViewItem"),
        @selector(cornerRadius), (IMP)WTItemRadius, 'd', 2);
    SEL titleSetter = NSSelectorFromString(@"setTitle:");
    SEL upTitleSetter = NSSelectorFromString(@"setUpTitle:");
    Method title = key ? class_getInstanceMethod(key, titleSetter) : NULL;
    Method upTitle = key ? class_getInstanceMethod(key, upTitleSetter) : NULL;
    if (title && strcmp(method_getTypeEncoding(title), "v24@0:8@16") == 0)
        WTOriginalSetTitle = (void (*)(id, SEL, NSString *))method_setImplementation(title, (IMP)WTSetTitle);
    if (upTitle && strcmp(method_getTypeEncoding(upTitle), "v24@0:8@16") == 0)
        WTOriginalSetUpTitle = (void (*)(id, SEL, NSString *))method_setImplementation(upTitle, (IMP)WTSetUpTitle);
    WTOriginalIcon = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"imageForCurrentState"),
                                                     (IMP)WTKeyIcon, '@', 2);
    WTOriginalCandidateFont = (id (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBSplitCandidateView"),
        NSSelectorFromString(@"syllablesViewItemFont"), (IMP)WTCandidateFont, '@', 2);

    WTToolBarButtonClass = NSClassFromString(@"WBToolBarButton");
    Class button = NSClassFromString(@"WBButton");
    Method buttonImage = button ? class_getInstanceMethod(button, @selector(setImage:forState:)) : NULL;
    if (buttonImage && strcmp(method_getTypeEncoding(buttonImage), "v32@0:8@16Q24") == 0)
        WTOriginalSetButtonImage = (void (*)(UIButton *, SEL, UIImage *, UIControlState))WTReplaceMethod(
            button, @selector(setImage:forState:), (IMP)WTSetButtonImage, 'v', 4);
    WTOriginalButtonLayout = (void (*)(UIView *, SEL))WTReplaceMethod(button, @selector(layoutSubviews),
                                                      (IMP)WTButtonLayout, 'v', 2);
    WTCandidateViewClass = NSClassFromString(@"WBCandidateView");
    WTCandidateCellClass = NSClassFromString(@"WBCandidateCell");
    WTOriginalCandidateLayout = (void (*)(UIView *, SEL))WTReplaceMethod(WTCandidateViewClass,
        @selector(layoutSubviews), (IMP)WTCandidateLayout, 'v', 2);
    WTOriginalCandidateText = (void (*)(UIView *, SEL))WTReplaceMethod(WTCandidateCellClass,
        NSSelectorFromString(@"applyLabelAttributedText"), (IMP)WTCandidateText, 'v', 2);
    WTOriginalCandidateFocus = (void (*)(UIView *, SEL))WTReplaceMethod(WTCandidateCellClass,
        NSSelectorFromString(@"updateHighlightedBg"), (IMP)WTCandidateFocus, 'v', 2);
    Class factory = NSClassFromString(@"WBUIFactory");
    WTOriginalLogoFactory = (UIButton *(*)(id, SEL))WTReplaceMethod(factory ? object_getClass(factory) : Nil,
        NSSelectorFromString(@"logoButton"), (IMP)WTLogoFactory, '@', 2);
    WTOriginalToolbarAppearance = (void (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBFunctionToolBar"),
        NSSelectorFromString(@"updateButtonsAppearance"), (IMP)WTToolbarAppearance, 'v', 2);
    WTOriginalInputLayout = (void (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBMainInputView"),
        @selector(layoutSubviews), (IMP)WTInputLayout, 'v', 2);
    WTInstallClickSound();
    static int reloadToken;
    NSString *notification = (__bridge NSString *)WTReloadNotification;
    uint32_t status = notify_register_dispatch(notification.UTF8String, &reloadToken, dispatch_get_main_queue(),
        ^(__unused int token) { WTReloadKeyboard(@"notification", YES); });
    WTLog(@"hooks appear=%d/%d disappear=%d layout=%d key=%d fill=%d edge=%d font=%d/%d icon=%d return=%d toolbar=%d/%d logo=%d candidate=%d/%d/%d notify=%u",
          WTOriginalKeyboardAppear != NULL, WTOriginalDidAppear != NULL, WTOriginalDidDisappear != NULL,
          WTOriginalInputLayout != NULL, WTOriginalKeyLayout != NULL, WTOriginalBackground != NULL,
          WTOriginalForeground != NULL, WTOriginalSetTitle != NULL, WTOriginalSetUpTitle != NULL,
          WTOriginalIcon != NULL, WTOriginalReturnStyle != NULL, WTOriginalToolbarAppearance != NULL,
          WTOriginalSetButtonImage != NULL, WTOriginalLogoFactory != NULL, WTOriginalCandidateLayout != NULL,
          WTOriginalCandidateText != NULL, WTOriginalCandidateFocus != NULL, status);
}
