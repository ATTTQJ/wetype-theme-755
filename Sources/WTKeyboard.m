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
static void (*WTOriginalToolLayout)(UIView *, SEL);
static void (*WTOriginalButtonBackground)(UIButton *, SEL, UIColor *);
static void (*WTOriginalCandidateLayout)(UIView *, SEL);
static void (*WTOriginalCandidateText)(UIView *, SEL);
static void (*WTOriginalCandidateFocus)(UIView *, SEL);
static void (*WTOriginalCandidateCellLayout)(UIView *, SEL);
static void (*WTOriginalCandidateHidden)(UIView *, SEL, BOOL);
static CGFloat (*WTOriginalCandidateWidth)(id, SEL, id, NSDictionary *, CGFloat, CGFloat);
static Class WTCandidateViewClass;
static Class WTCandidateCellClass;
static char WTToolbarDiskKey;
static char WTToolbarDiskBaseKey;
static char WTNativeLogoImageKey;
static char WTLogoOverlayKey;
static char WTLogoImageOpacityKey;
static char WTCandidateBarKey;
static char WTCandidateBarBaseKey;
static char WTCandidateVisibilityKey;
static char WTCandidateNativeFocusKey;
static char WTCandidateFontStampKey;
static char WTLabelSizeFrameKey;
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

static NSString *WTNativeReturnState(id key) {
    SEL title = NSSelectorFromString(@"mainTextForCurrentState");
    return WTReturnKeyClass && [key isKindOfClass:WTReturnKeyClass] && WTOriginalReturnText ?
        WTReturnStateForTitle(WTOriginalReturnText(key, title)) : nil;
}

static void WTStyleLabel(id label, NSDictionary *fontPrefs, NSNumber *pointSize, UIColor *tint) {
    SEL setText = @selector(setAttributedText:);
    if (![label respondsToSelector:setText]) return;
    NSAttributedString *displayed = WTObject(label, @selector(attributedText));
    if (![displayed isKindOfClass:NSAttributedString.class] || !displayed.length) return;

    NSAttributedString *previous = objc_getAssociatedObject(label, &WTLabelStyledTextKey);
    BOOL previouslyStyled = [previous isEqualToAttributedString:displayed];
    BOOL fontActive = WTOn() && ([fontPrefs[WTFont] integerValue] != 0 || [fontPrefs[WTFontAsset] count] > 0);
    BOOL enabled = fontActive || pointSize || tint;
    NSArray *options = enabled ? @[fontPrefs[WTFont] ?: @0, fontPrefs[WTFontAsset] ?: @{},
                                   pointSize ?: @0, tint ?: NSNull.null] : nil;
    if (previouslyStyled && [options isEqual:objc_getAssociatedObject(label, &WTLabelFontSettingsKey)]) return;
    if (!enabled && !previouslyStyled) return;
    NSAttributedString *original = previouslyStyled ? objc_getAssociatedObject(label, &WTLabelOriginalTextKey) : displayed;
    original = original ?: displayed;
    NSMutableAttributedString *styled = enabled ? [original mutableCopy] : nil;
    NSRange all = NSMakeRange(0, original.length);
    if (fontActive || pointSize) {
        UIFont *labelFont = WTObject(label, @selector(font));
        [original enumerateAttribute:NSFontAttributeName inRange:all options:0
                         usingBlock:^(id value, NSRange range, __unused BOOL *stop) {
            UIFont *base = [value isKindOfClass:UIFont.class] ? value : labelFont;
            if (![base isKindOfClass:UIFont.class]) return;
            UIFont *font = fontActive ? WTThemeFont(fontPrefs, base) : base;
            if (pointSize) font = [font fontWithSize:pointSize.doubleValue];
            if (font && ![font isEqual:value]) [styled addAttribute:NSFontAttributeName value:font range:range];
        }];
    }
    if (tint) [styled addAttribute:NSForegroundColorAttributeName value:tint range:all];
    NSAttributedString *result = styled ?: original;
    if (![result isEqualToAttributedString:displayed])
        ((void (*)(id, SEL, NSAttributedString *))objc_msgSend)(label, setText, result);

    BOOL changed = styled && ![styled isEqualToAttributedString:original];
    objc_setAssociatedObject(label, &WTLabelOriginalTextKey, changed ? original : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(label, &WTLabelStyledTextKey, changed ? result : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(label, &WTLabelFontSettingsKey, changed ? options : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WTSizeLabel(UIView *label, UIView *key, NSNumber *pointSize, BOOL hint) {
    if (![label isKindOfClass:UIView.class] || !label.superview) return;
    NSArray<NSValue *> *frames = objc_getAssociatedObject(label, &WTLabelSizeFrameKey);
    CGRect current = label.frame;
    CGRect native = frames && CGRectEqualToRect(current, frames[1].CGRectValue) ? frames[0].CGRectValue : current;
    if (!pointSize) {
        if (frames) label.frame = native;
        objc_setAssociatedObject(label, &WTLabelSizeFrameKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    NSAttributedString *text = WTObject(label, @selector(attributedText));
    if (![text isKindOfClass:NSAttributedString.class] || !text.length) return;
    CGSize fit = text.size;
    CGFloat maximum = MAX(0, CGRectGetWidth(key.bounds) - 4);
    CGFloat width = MIN(maximum, MAX(CGRectGetWidth(native), ceil(fit.width) + 2));
    CGFloat height = MIN(CGRectGetHeight(key.bounds), MAX(CGRectGetHeight(native), ceil(fit.height) + 2));
    CGPoint center = CGPointMake(CGRectGetMidX(native), CGRectGetMidY(native));
    if (!hint && !CGRectGetWidth(native)) center = [key convertPoint:CGPointMake(
        CGRectGetMidX(key.bounds), CGRectGetMidY(key.bounds)) toView:label.superview];
    CGRect drawn = CGRectMake(center.x - width / 2, center.y - height / 2, width, height);
    label.frame = drawn;
    objc_setAssociatedObject(label, &WTLabelSizeFrameKey,
                             @[[NSValue valueWithCGRect:native], [NSValue valueWithCGRect:drawn]],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WTObserveLabelFont(id label, NSString *slot) {
    if (!slot) return;
    NSAttributedString *native = objc_getAssociatedObject(label, &WTLabelOriginalTextKey) ?:
        WTObject(label, @selector(attributedText));
    UIFont *font = native.length ? [native attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] : nil;
    if (![font isKindOfClass:UIFont.class]) font = WTObject(label, @selector(font));
    if ([font isKindOfClass:UIFont.class]) WTObserveAppearance(slot, @{@"textSize":@(font.pointSize)}, nil);
}

static void WTStyleKeyLabels(UIView *key) {
    BOOL enabled = WTOn();
    BOOL wasStyled = objc_getAssociatedObject(key, &WTKeyFontActiveKey) != nil;
    NSString *state = WTNativeReturnState(key);
    NSString *name = WTKeyName(key);
    NSString *returnSlot = state.length ? [@"return." stringByAppendingString:state] : nil;
    if (returnSlot) {
        WTObserveLabelFont(WTObject(key, NSSelectorFromString(@"label")), returnSlot);
    } else if ([name isEqual:@"A"]) {
        WTObserveLabelFont(WTObject(key, NSSelectorFromString(@"label")), @"glyph.letter");
        WTObserveLabelFont(WTObject(key, NSSelectorFromString(@"subLabel")), @"glyph.hint");
    } else if ([name isEqual:@"1"]) {
        WTObserveLabelFont(WTObject(key, NSSelectorFromString(@"label")), @"glyph.symbol");
    }
    if (!enabled && !wasStyled) return;

    NSDictionary *fontPrefs = WTCurrent;
    if (enabled && state.length) {
        NSInteger font = [WTReturnPreferences(WTCurrent, state)[@"font"] integerValue];
        if (font >= 1 && font <= 3) fontPrefs = @{WTFont:@(font - 1)};
    }
    NSNumber *mainSize = nil;
    NSNumber *hintSize = nil;
    if (enabled) {
        NSString *slot = WTFunctionSlot(key);
        if (state.length) {
            mainSize = WTElementMetric(WTCurrent, returnSlot, @"textSize");
        } else if (!slot || [slot isEqual:@"comma"]) {
            BOOL letter = name.length == 1 && [name characterAtIndex:0] >= 'A' && [name characterAtIndex:0] <= 'Z';
            mainSize = WTElementMetric(WTCurrent, letter ? @"glyph.letter" : @"glyph.symbol", @"textSize");
        }
        hintSize = WTElementMetric(WTCurrent, @"glyph.hint", @"textSize");
    }
    BOOL style = enabled && (mainSize || hintSize || [fontPrefs[WTFont] integerValue] ||
                             [fontPrefs[WTFontAsset] count] || [WTCurrent[WTFont] integerValue] ||
                             [WTCurrent[WTFontAsset] count]);
    if (!style && !wasStyled) return;
    UIView *main = WTObject(key, NSSelectorFromString(@"label"));
    UIView *hint = WTObject(key, NSSelectorFromString(@"subLabel"));
    WTStyleLabel(main, fontPrefs, mainSize, nil);
    WTStyleLabel(hint, WTCurrent, hintSize, nil);
    WTSizeLabel(main, key, mainSize, NO);
    WTSizeLabel(hint, key, hintSize, YES);
    objc_setAssociatedObject(key, &WTKeyFontActiveKey, style ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
    NSNumber *size = slot ? WTElementMetric(WTCurrent, slot, @"iconSize") : nil;
    CGFloat limit = size ? MIN(size.doubleValue, MIN(CGRectGetWidth([key bounds]), CGRectGetHeight([key bounds])) - 2) : 18;
    BOOL explicitSize = limit >= 4 && size != nil;
    CGSize canvas = explicitSize ? CGSizeMake(limit, limit) : original.size;
    UIImage *rendered = WTFitIcon(custom, canvas, explicitSize ? 1 : 0.82, limit);
    if (!rendered && symbol.length && [WTCurrent[WTIcons] boolValue]) {
        UIColor *tint = WTTintForView(key);
        if (!tint && WTOriginalTint)
            tint = WTOriginalTint(key, NSSelectorFromString(@"tintColorForCurrentState"));
        CGSize cap = CGSizeMake(MIN(canvas.width, limit), MIN(canvas.height, limit));
        rendered = WTSymbol(symbol, cap, tint ?: UIColor.labelColor);
    }
    UIImage *result = rendered ?: (explicitSize ?
        [WTFitIcon(original, canvas, 1, limit) imageWithRenderingMode:original.renderingMode] : original) ?: original;
    UIColor *specific = WTKeySpecificTint(key);
    return specific ? [result imageWithTintColor:specific renderingMode:UIImageRenderingModeAlwaysOriginal] : result;
}

static NSString *WTCustomReturnText(id key, SEL selector) {
    NSString *original = WTOriginalReturnText(key, selector);
    if (!WTOn()) return original;
    NSDictionary *prefs = WTReturnPreferences(WTCurrent, WTReturnStateForTitle(original));
    NSString *text = prefs[@"text"];
    return [prefs[@"mode"] integerValue] == WTReturnCustomText && WTValidCaption(text) ? text : original;
}

static void WTUpdateReturnIcon(UIView *key) {
    UIImageView *overlay = objc_getAssociatedObject(key, &WTReturnImageKey);
    NSString *state = WTOn() ? WTNativeReturnState(key) : nil;
    BOOL imageMode = [WTReturnPreferences(WTCurrent, state)[@"mode"] integerValue] == WTReturnCustomImage;
    UIImage *custom = imageMode ? WTThemeImage(WTCurrent, WTReturnIconSlot(WTCurrent, state)) : nil;
    if (!overlay && !custom) return;
    UIView *label = WTObject(key, NSSelectorFromString(@"label"));
    if (![label isKindOfClass:UIView.class]) return;

    NSNumber *size = state.length ? WTElementMetric(WTCurrent, [@"return." stringByAppendingString:state], @"iconSize") : nil;
    CGFloat width = CGRectGetWidth(key.bounds) - 10;
    CGFloat height = MIN(size ? size.doubleValue : 22, CGRectGetHeight(key.bounds) - 4);
    if (!custom || width < 10 || height < 8) {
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
    if (objc_getAssociatedObject(key, &WTReturnImageKey) || WTOn())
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
    return function == 23 ? @"clipboard" : [NSString stringWithFormat:@"toolbar.%lu", (unsigned long)function];
}

static BOOL WTToolbarState(NSString *slot, UIControlState state) {
    if ([slot isEqual:@"clipboard"])
        return (state & ~(UIControlStateHighlighted | UIControlStateSelected)) == 0;
    return slot && (state == UIControlStateNormal || state == UIControlStateHighlighted);
}

static UIImage *WTToolbarReplacement(UIButton *control, NSString *slot, UIImage *base) {
    if (!WTOn() || !base) return nil;
    NSNumber *size = WTElementMetric(WTCurrent, slot, @"iconSize");
    UIImage *custom = WTThemeImage(WTCurrent, slot);
    UIColor *tint = nil;
    if ([slot isEqual:@"brand"]) {
        if ([WTCurrent[WTIconAssets][@"brand"][@"hidden"] boolValue]) custom = nil;
        tint = WTElementColor(WTCurrent, WTDark(control), slot, @"tint");
    }
    NSString *symbol = nil;
    if (!custom && [WTCurrent[WTIcons] boolValue]) {
        symbol = [slot isEqual:@"clipboard"] ? @"list.clipboard" : [slot isEqual:@"voice"] ? @"mic" : nil;
        if (symbol) tint = WTTintForView(control) ?: control.tintColor ?: UIColor.labelColor;
    }
    if (!custom && !symbol && !size && !tint) return nil;

    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 32; });
    CGFloat limit = size ? MIN(size.doubleValue, CGRectGetWidth(control.bounds) > 4 ?
                                            CGRectGetWidth(control.bounds) : 36) : 18;
    CGSize canvas = size ? CGSizeMake(limit, limit) : base.size;
    NSArray *dimensions = @[@(canvas.width), @(canvas.height), size ?: @0];
    NSArray *key = symbol ? @[symbol, tint, dimensions] : @[custom ?: base, dimensions, tint ?: NSNull.null];
    UIImage *image = [cache objectForKey:key];
    if (!image) {
        if (symbol) {
            CGSize cap = CGSizeMake(MIN(canvas.width, limit), MIN(canvas.height, limit));
            image = WTSymbol(symbol, cap, tint);
        } else {
            image = tint && !custom && !size ? base : WTFitIcon(custom ?: base, canvas, size ? 1 : 0.81, limit);
            if (tint) image = [image imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal];
            else if (!custom) image = [image imageWithRenderingMode:base.renderingMode];
        }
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

static NSNumber *WTToolbarMetric(NSString *slot, NSString *metric) {
    NSNumber *specific = WTElementMetric(WTCurrent, slot, metric);
    if (!specific && [@[@"backgroundWidth", @"backgroundHeight"] containsObject:metric])
        specific = WTElementMetric(WTCurrent, slot, @"size");
    return specific ?: WTElementMetric(WTCurrent, @"toolbarAll", metric);
}

static UIColor *WTToolbarFill(UIButton *button, NSString *slot) {
    BOOL dark = WTDark(button);
    return WTElementColor(WTCurrent, dark, slot, @"fill") ?: WTElementColor(WTCurrent, dark, @"toolbarAll", @"fill");
}

static BOOL WTToolbarUsesBackdrop(UIButton *button, NSString *slot) {
    return WTOn() && slot && ![slot isEqual:@"candidateExpand"] &&
           (WTToolbarFill(button, slot) || WTToolbarMetric(slot, @"size") ||
            WTToolbarMetric(slot, @"backgroundWidth") || WTToolbarMetric(slot, @"backgroundHeight") ||
            WTToolbarMetric(slot, @"radius") || objc_getAssociatedObject(button.imageView, &WTLogoImageOpacityKey));
}

static void WTSetToolbarBackground(UIButton *button, SEL selector, UIColor *color) {
    if (WTToolbarUsesBackdrop(button, WTToolbarSlot(button))) {
        id baseline = color ?: NSNull.null;
        if (![objc_getAssociatedObject(button, &WTToolbarDiskBaseKey) isEqual:baseline]) {
            objc_setAssociatedObject(button, &WTToolbarDiskBaseKey, baseline, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [button setNeedsLayout];
        }
        if (![button.backgroundColor isEqual:UIColor.clearColor])
            WTOriginalButtonBackground(button, selector, UIColor.clearColor);
        return;
    }
    objc_setAssociatedObject(button, &WTToolbarDiskBaseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTOriginalButtonBackground(button, selector, color);
}

static void WTToolbarDisk(UIButton *button, NSString *slot) {
    if (!slot || [slot isEqual:@"candidateExpand"] || !WTOriginalButtonBackground) return;
    CGRect bounds = button.bounds;
    if (CGRectIsEmpty(bounds)) return;
    CGFloat baseDiameter = MIN(CGRectGetWidth(bounds), CGRectGetHeight(bounds));
    UIImage *nativeImage = objc_getAssociatedObject(button, &WTToolbarOriginalImagesKey)[@(UIControlStateNormal)] ?:
        [button imageForState:UIControlStateNormal];
    NSMutableDictionary *metrics = [@{@"backgroundWidth":@(baseDiameter), @"backgroundHeight":@(baseDiameter),
        @"radius":@(button.layer.cornerRadius > 0 ? button.layer.cornerRadius : baseDiameter / 2)} mutableCopy];
    if (nativeImage && nativeImage.size.width > 0)
        metrics[@"iconSize"] = @(MAX(nativeImage.size.width, nativeImage.size.height));
    NSString *name = [slot hasPrefix:@"toolbar."] ? WTObject(button, NSSelectorFromString(@"desc")) : nil;
    WTObserveAppearance(slot, metrics, [name isKindOfClass:NSString.class] ? name : nil);

    SEL setter = @selector(setBackgroundColor:);
    id base = objc_getAssociatedObject(button, &WTToolbarDiskBaseKey);
    if (!WTToolbarUsesBackdrop(button, slot)) {
        if (base) {
            WTOriginalButtonBackground(button, setter, base == NSNull.null ? nil : base);
            objc_setAssociatedObject(button, &WTToolbarDiskBaseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        WTRoundedBackdrop(button, &WTToolbarDiskKey, nil, CGRectZero, 0);
        return;
    }
    UIColor *incoming = button.backgroundColor;
    if (!base || (incoming && ![incoming isEqual:UIColor.clearColor])) {
        base = incoming ?: NSNull.null;
        objc_setAssociatedObject(button, &WTToolbarDiskBaseKey, base, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![incoming isEqual:UIColor.clearColor]) WTOriginalButtonBackground(button, setter, UIColor.clearColor);
    if (objc_getAssociatedObject(button.imageView, &WTLogoImageOpacityKey)) {
        WTRoundedBackdrop(button, &WTToolbarDiskKey, nil, CGRectZero, 0);
        return;
    }

    NSNumber *legacy = WTToolbarMetric(slot, @"size");
    NSNumber *width = WTToolbarMetric(slot, @"backgroundWidth") ?: legacy;
    NSNumber *height = WTToolbarMetric(slot, @"backgroundHeight") ?: legacy;
    NSNumber *radius = WTToolbarMetric(slot, @"radius");
    CGFloat w = width ? MIN(CGRectGetWidth(bounds), width.doubleValue) : baseDiameter;
    CGFloat h = height ? MIN(CGRectGetHeight(bounds), height.doubleValue) : baseDiameter;
    CGRect rect = CGRectMake(CGRectGetMidX(bounds) - w / 2, CGRectGetMidY(bounds) - h / 2, w, h);
    UIColor *nativeFill = base == NSNull.null ? nil : base;
    if (!CGColorGetAlpha((nativeFill ?: UIColor.clearColor).CGColor)) nativeFill = nil;
    UIColor *fill = WTToolbarFill(button, slot) ?: nativeFill ?: UIColor.tertiarySystemFillColor;
    WTRoundedBackdrop(button, &WTToolbarDiskKey, fill, rect, radius ? radius.doubleValue : MIN(w, h) / 2);
}

static void WTButtonLayout(UIView *view, SEL selector) {
    WTOriginalButtonLayout(view, selector);
    if ([view isKindOfClass:UIButton.class] && ![view isKindOfClass:WTToolBarButtonClass])
        WTToolbarDisk((UIButton *)view, WTToolbarSlot((UIButton *)view));
}

static void WTToolLayout(UIView *view, SEL selector) {
    WTOriginalToolLayout(view, selector);
    WTToolbarDisk((UIButton *)view, WTToolbarSlot((UIButton *)view));
}

static CGFloat WTNextToolbarButtonX(UIView *view, UIView *host, UIButton *logo, CGRect logoFrame, CGFloat limit) {
    for (UIView *child in view.subviews) {
        if (child.hidden || child.alpha < 0.01 || child == logo) continue;
        if ([child isKindOfClass:UIButton.class]) {
            CGRect rect = [host convertRect:child.bounds fromView:child];
            CGFloat x = CGRectGetMinX(rect);
            if (CGRectGetWidth(rect) >= 10 && x > CGRectGetMaxX(logoFrame) - 2 &&
                fabs(CGRectGetMidY(rect) - CGRectGetMidY(logoFrame)) <= CGRectGetHeight(logoFrame) * 0.5)
                limit = MIN(limit, x - 5);
        } else if (child.subviews.count) {
            limit = WTNextToolbarButtonX(child, host, logo, logoFrame, limit);
        }
    }
    return limit;
}

static void WTShowNativeLogoImage(UIButton *button, BOOL visible) {
    UIImageView *imageView = button.imageView;
    if (!imageView) return;
    NSNumber *saved = objc_getAssociatedObject(imageView, &WTLogoImageOpacityKey);
    if (!visible) {
        if (!saved)
            objc_setAssociatedObject(imageView, &WTLogoImageOpacityKey, @(imageView.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        imageView.alpha = 0;
    } else if (saved) {
        imageView.alpha = saved.doubleValue;
        objc_setAssociatedObject(imageView, &WTLogoImageOpacityKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void WTLayoutLogo(UIButton *button) {
    NSDictionary *style = WTCurrent[WTLogoKey];
    NSInteger mode = [style[@"mode"] integerValue];
    if (!style[@"mode"] && [WTCurrent[WTIconAssets][@"brand"][@"hidden"] boolValue]) mode = 3;
    NSString *caption = WTValidCaption(style[@"text"]) ? style[@"text"] : nil;
    UIImage *originalLogo = objc_getAssociatedObject(button, &WTNativeLogoImageKey);
    UIImage *currentLogo = objc_getAssociatedObject(button, &WTToolbarOriginalImagesKey)[@(UIControlStateNormal)] ?:
        [button imageForState:UIControlStateNormal];
    BOOL isLogo = !button.selected;
    UIView *overlay = objc_getAssociatedObject(button, &WTLogoOverlayKey);
    UIView *host = button.superview;
    while (host.superview && CGRectGetWidth(host.bounds) < CGRectGetWidth(button.bounds) * 2)
        host = host.superview;
    BOOL visible = host && !button.hidden && button.alpha >= 0.01 && button.window && !CGRectIsEmpty(button.bounds);
    for (UIView *ancestor = button.superview; visible && ancestor && ancestor != host; ancestor = ancestor.superview)
        visible = !ancestor.hidden && ancestor.alpha >= 0.01;

    if (!WTOn() || !isLogo || !visible || ((mode != 1 && mode != 2) || !caption.length)) {
        [overlay removeFromSuperview];
        WTShowNativeLogoImage(button, !(WTOn() && isLogo && mode == 3));
        return;
    }

    CGRect anchor = [host convertRect:button.bounds fromView:button];
    CGFloat left = CGRectGetMinX(anchor);
    CGFloat right = WTNextToolbarButtonX(host, host, button, anchor, CGRectGetMaxX(host.bounds) - 5);
    CGFloat available = MAX(CGRectGetWidth(anchor), right - left);
    CGFloat height = CGRectGetHeight(anchor);
    BOOL dark = WTDark(button);
    CGFloat size = [(WTElementMetric(WTCurrent, @"brand", @"textSize") ?: @12) doubleValue];
    CGFloat iconSize = MIN(height, [(WTElementMetric(WTCurrent, @"brand", @"iconSize") ?: @18) doubleValue]);
    UIFont *font = [UIFont systemFontOfSize:MIN(size, height / 1.2) weight:UIFontWeightMedium];
    CGFloat leading = mode == 2 ? iconSize + 4 : 0;
    CGFloat inkWidth = MIN(available - 8, leading + ceil([caption sizeWithAttributes:@{NSFontAttributeName:font}].width));
    if (inkWidth <= leading) {
        [overlay removeFromSuperview];
        WTShowNativeLogoImage(button, YES);
        return;
    }
    if (!overlay) {
        overlay = [UIView new];
        overlay.userInteractionEnabled = NO;
        overlay.accessibilityElementsHidden = YES;
        UIImageView *icon = [UIImageView new];
        icon.tag = 1;
        icon.contentMode = UIViewContentModeScaleAspectFit;
        [overlay addSubview:icon];
        UILabel *label = [UILabel new];
        label.tag = 2;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.65;
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        [overlay addSubview:label];
        objc_setAssociatedObject(button, &WTLogoOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (overlay.superview != host) [host addSubview:overlay];
    overlay.frame = CGRectMake(left, CGRectGetMinY(anchor), available, height);
    UIImageView *image = [overlay viewWithTag:1];
    image.hidden = mode != 2;
    UIImage *glyph = WTThemeImage(WTCurrent, @"brand") ?: currentLogo ?: originalLogo;
    if ([WTCurrent[WTIconAssets][@"brand"][@"hidden"] boolValue]) glyph = originalLogo ?: currentLogo;
    UIColor *iconTint = WTElementColor(WTCurrent, dark, @"brand", @"tint");
    image.image = iconTint ? [glyph imageWithTintColor:iconTint renderingMode:UIImageRenderingModeAlwaysOriginal] :
                            [glyph imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    image.frame = CGRectMake(4, (height - iconSize) / 2, iconSize, iconSize);
    UILabel *label = [overlay viewWithTag:2];
    label.text = caption;
    label.font = font;
    label.textColor = WTElementColor(WTCurrent, dark, @"brand", @"textTint") ?: WTTintForView(button) ?: UIColor.labelColor;
    label.frame = CGRectMake(4 + leading, 0, inkWidth - leading, height);

    BOOL backdrop = [style[@"background"] boolValue];
    CGFloat w = MIN(available, [(WTElementMetric(WTCurrent, @"logoText", @"backgroundWidth") ?: @92) doubleValue]);
    CGFloat h = MIN(height, [(WTElementMetric(WTCurrent, @"logoText", @"backgroundHeight") ?: @30) doubleValue]);
    CGFloat radius = [(WTElementMetric(WTCurrent, @"logoText", @"radius") ?: @10) doubleValue];
    UIColor *fill = WTElementColor(WTCurrent, dark, @"logoText", @"fill") ?: UIColor.tertiarySystemFillColor;
    WTRoundedBackdrop(overlay, &WTToolbarDiskKey, backdrop ? fill : nil, CGRectMake(0, (height - h) / 2, w, h), radius);
    WTShowNativeLogoImage(button, NO);
}

static void WTToolbarButton(id view, NSString *slot) {
    Class buttonClass = NSClassFromString(@"WBButton");
    if (!buttonClass || ![view isKindOfClass:buttonClass] || !WTOriginalSetButtonImage) return;
    UIButton *control = view;
    if (slot)
        objc_setAssociatedObject(control, &WTToolbarSlotKey, slot, OBJC_ASSOCIATION_COPY_NONATOMIC);
    slot = slot ?: WTToolbarSlot(control);
    if (!slot) return;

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
    if ([slot isEqual:@"brand"]) WTLayoutLogo(control);
    WTToolbarDisk(control, slot);
}

static UIButton *WTLogoFactory(id factory, SEL selector) {
    UIButton *button = WTOriginalLogoFactory(factory, selector);
    if (button)
        objc_setAssociatedObject(button, &WTNativeLogoImageKey, [button imageForState:UIControlStateNormal],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTToolbarButton(button, @"brand");
    return button;
}

static void WTToolbarAppearance(id bar, SEL selector) {
    WTOriginalToolbarAppearance(bar, selector);
    WTToolbarButton(WTObject(bar, NSSelectorFromString(@"voiceInputButton")), @"voice");
    WTToolbarButton(WTObject(bar, NSSelectorFromString(@"pasteboardStayButton")), @"clipboard");
    id items = WTObject(bar, NSSelectorFromString(@"funcButtons"));
    if ([items isKindOfClass:NSDictionary.class]) items = [items allValues];
    if ([items isKindOfClass:NSArray.class])
        for (id control in items) WTToolbarButton(control, nil);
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

static NSNumber *WTCandidateSize(void) {
    return WTOn() ? WTElementMetric(WTCurrent, @"candidateBar", @"textSize") : nil;
}

static CGFloat WTCandidateWidth(id item, SEL selector, id arrange, NSDictionary *attributes,
                                CGFloat edges, CGFloat limit) {
    UIFont *font = [attributes isKindOfClass:NSDictionary.class] ? attributes[NSFontAttributeName] : nil;
    if (WTOn() && [font isKindOfClass:UIFont.class]) {
        UIFont *styled = WTThemeFont(WTCurrent, font);
        NSNumber *size = WTCandidateSize();
        if (size) styled = [styled fontWithSize:size.doubleValue];
        if (styled && ![styled isEqual:font]) {
            NSMutableDictionary *updated = [attributes mutableCopy];
            updated[NSFontAttributeName] = styled;
            attributes = updated;
        }
    }
    return WTOriginalCandidateWidth(item, selector, arrange, attributes, edges, limit);
}

static void WTCandidateText(UIView *cell, SEL selector) {
    WTOriginalCandidateText(cell, selector);
    UILabel *label = WTObject(cell, @selector(textLabel));
    NSNumber *size = WTCandidateSize();
    if (!size) WTObserveLabelFont(label, @"candidateBar");
    UIColor *tint = WTOn() && WTCandidateIsFocused(cell) ?
        WTElementColor(WTCurrent, WTDark(cell), @"candidateFocus", @"tint") : nil;
    if (WTOn() && !tint) tint = WTElementColor(WTCurrent, WTDark(cell), @"candidateBar", @"tint");
    WTStyleLabel(label, WTCurrent, size, tint);
    if (size) [cell setNeedsLayout];
}

static void WTRestoreCandidateFocus(CALayer *layer) {
    NSNumber *hidden = objc_getAssociatedObject(layer, &WTCandidateNativeFocusKey);
    if (!hidden) return;
    layer.hidden = hidden.boolValue;
    objc_setAssociatedObject(layer, &WTCandidateNativeFocusKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WTDrawCandidateFocus(UIView *cell) {
    BOOL focused = WTOn() && WTCandidateIsFocused(cell);
    UIColor *color = focused ? WTElementColor(WTCurrent, WTDark(cell), @"candidateFocus", @"fill") : nil;
    NSNumber *radius = focused ? WTElementMetric(WTCurrent, @"candidateFocus", @"radius") : nil;
    NSNumber *size = focused ? WTCandidateSize() : nil;
    CALayer *native = WTObject(cell, NSSelectorFromString(@"backgroundLayer"));
    if (![native isKindOfClass:CALayer.class]) native = nil;
    if ((!color && !radius && !size) || CGRectIsEmpty(cell.bounds)) {
        WTRestoreCandidateFocus(native);
        WTRoundedBackdrop(cell, &WTCandidateFocusKey, nil, CGRectZero, 0);
        return;
    }

    CGRect rect = native ? CGRectIntersection(cell.bounds, native.frame) : cell.bounds;
    if (CGRectIsEmpty(rect) || CGRectIsNull(rect)) rect = cell.bounds;
    UILabel *label = WTObject(cell, @selector(textLabel));
    NSAttributedString *text = label.attributedText;
    if (text.length && label.superview) {
        CGRect frame = [cell convertRect:label.bounds fromView:label];
        CGSize ink = text.size;
        CGFloat width = MIN(CGRectGetWidth(frame), ceil(ink.width)) + 14;
        CGFloat height = MIN(CGRectGetHeight(frame), ceil(ink.height)) + 10;
        CGRect padded = CGRectMake(CGRectGetMidX(frame) - width / 2, CGRectGetMidY(frame) - height / 2, width, height);
        rect = CGRectIntersection(cell.bounds, CGRectUnion(rect, padded));
    }
    if (native && !objc_getAssociatedObject(native, &WTCandidateNativeFocusKey)) {
        objc_setAssociatedObject(native, &WTCandidateNativeFocusKey, @(native.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        native.hidden = YES;
    }
    UIColor *nativeColor = native.backgroundColor ? [UIColor colorWithCGColor:native.backgroundColor] : nil;
    CGFloat corner = radius ? radius.doubleValue : native ? native.cornerRadius : 8;
    WTRoundedBackdrop(cell, &WTCandidateFocusKey, color ?: nativeColor ?: UIColor.tertiarySystemFillColor, rect, corner);
}

static void WTCandidateFocus(UIView *cell, SEL selector) {
    CALayer *native = WTObject(cell, NSSelectorFromString(@"backgroundLayer"));
    if ([native isKindOfClass:CALayer.class]) WTRestoreCandidateFocus(native);
    WTOriginalCandidateFocus(cell, selector);
    native = WTObject(cell, NSSelectorFromString(@"backgroundLayer"));
    if ([native isKindOfClass:CALayer.class] && WTCandidateIsFocused(cell) && !native.hidden)
        WTObserveAppearance(@"candidateFocus", @{@"radius":@(native.cornerRadius)}, nil);
    WTDrawCandidateFocus(cell);
}

static void WTCandidateCellLayout(UIView *cell, SEL selector) {
    WTOriginalCandidateCellLayout(cell, selector);
    WTSizeLabel(WTObject(cell, @selector(textLabel)), cell, WTCandidateSize(), NO);
    WTDrawCandidateFocus(cell);
}

static BOOL WTHideCandidateBar(void) {
    return WTOn() && ![WTCurrent[WTCandidateVisible] boolValue];
}

static void WTCandidateSetHidden(UIView *view, SEL selector, BOOL hidden) {
    BOOL suppressed = WTHideCandidateBar();
    objc_setAssociatedObject(view, &WTCandidateVisibilityKey, suppressed ? @(hidden) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTOriginalCandidateHidden(view, selector, suppressed || hidden);
}

static void WTCandidateApplyVisibility(UIView *view) {
    if (!WTOriginalCandidateHidden) return;
    NSNumber *native = objc_getAssociatedObject(view, &WTCandidateVisibilityKey);
    if (WTHideCandidateBar() != (native != nil))
        WTCandidateSetHidden(view, @selector(setHidden:), native ? native.boolValue : view.hidden);
}

static void WTCandidateLayout(UIView *view, SEL selector) {
    WTOriginalCandidateLayout(view, selector);
    WTCandidateApplyVisibility(view);
    if (view.hidden || CGRectIsEmpty(view.bounds)) return;

    CGRect bounds = view.bounds;
    WTObserveAppearance(@"candidateBar", @{@"width":@(CGRectGetWidth(bounds)), @"height":@(CGRectGetHeight(bounds)),
                                          @"radius":@8}, nil);
    NSNumber *width = WTOn() ? WTElementMetric(WTCurrent, @"candidateBar", @"width") : nil;
    NSNumber *height = WTOn() ? WTElementMetric(WTCurrent, @"candidateBar", @"height") : nil;
    CGFloat dx = width ? MAX(0, (CGRectGetWidth(bounds) - width.doubleValue) / 2) : 0;
    CGFloat dy = height ? MAX(0, (CGRectGetHeight(bounds) - height.doubleValue) / 2) : 0;
    CGRect region = CGRectInset(bounds, dx, dy);
    UIColor *color = WTOn() ? WTElementColor(WTCurrent, WTDark(view), @"candidateBar", @"fill") : nil;
    NSNumber *radius = WTOn() ? WTElementMetric(WTCurrent, @"candidateBar", @"radius") : nil;
    id base = objc_getAssociatedObject(view, &WTCandidateBarBaseKey);
    if (color || radius || dx || dy) {
        UIColor *incoming = view.backgroundColor;
        if (!base || (incoming && ![incoming isEqual:UIColor.clearColor])) {
            base = incoming ?: NSNull.null;
            objc_setAssociatedObject(view, &WTCandidateBarBaseKey, base, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (![incoming isEqual:UIColor.clearColor]) view.backgroundColor = UIColor.clearColor;
        color = color ?: (base == NSNull.null ? nil : base) ?: UIColor.tertiarySystemFillColor;
    } else if (base) {
        view.backgroundColor = base == NSNull.null ? nil : base;
        objc_setAssociatedObject(view, &WTCandidateBarBaseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    WTRoundedBackdrop(view, &WTCandidateBarKey, color, region, radius ? radius.doubleValue : 8);
    WTToolbarButton(WTObject(view, NSSelectorFromString(@"expandButton")), @"candidateExpand");
}

static void WTCandidateRefresh(UIView *view) {
    WTCandidateApplyVisibility(view);
    NSArray *stamp = WTOn() ? @[WTCurrent[WTFont], WTCurrent[WTFontAsset], WTCandidateSize() ?: @0] : @[];
    NSArray *previous = objc_getAssociatedObject(view, &WTCandidateFontStampKey);
    if ([previous isEqual:stamp]) return;
    objc_setAssociatedObject(view, &WTCandidateFontStampKey, stamp, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!previous && (!WTOn() || (![WTCurrent[WTFont] integerValue] && ![WTCurrent[WTFontAsset] count] && !WTCandidateSize()))) return;
    Ivar ivar = class_getInstanceVariable(WTCandidateViewClass, "_arrangeView");
    UIView *arrange = ivar ? object_getIvar(view, ivar) : nil;
    if ([arrange isKindOfClass:NSClassFromString(@"WBArrangeView")])
        WTUpdateAppearance(arrange, @"reloadData");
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
    } else if (WTCandidateViewClass && [view isKindOfClass:WTCandidateViewClass]) {
        WTCandidateRefresh(view);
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
    SEL backgroundSetter = @selector(setBackgroundColor:);
    Method buttonBackground = class_getInstanceMethod(button, backgroundSetter);
    char backgroundReturn[8] = {0}, backgroundArgument[16] = {0};
    if (buttonBackground && method_getNumberOfArguments(buttonBackground) == 3) {
        method_getReturnType(buttonBackground, backgroundReturn, sizeof(backgroundReturn));
        method_getArgumentType(buttonBackground, 2, backgroundArgument, sizeof(backgroundArgument));
    }
    if (backgroundReturn[0] == 'v' && backgroundArgument[0] == '@') {
        WTOriginalButtonBackground = (void (*)(UIButton *, SEL, UIColor *))method_getImplementation(buttonBackground);
        class_replaceMethod(button, backgroundSetter, (IMP)WTSetToolbarBackground, method_getTypeEncoding(buttonBackground));
    }
    WTOriginalButtonLayout = (void (*)(UIView *, SEL))WTReplaceMethod(button, @selector(layoutSubviews),
                                                      (IMP)WTButtonLayout, 'v', 2);
    WTOriginalToolLayout = (void (*)(UIView *, SEL))WTReplaceMethod(WTToolBarButtonClass, @selector(layoutSubviews),
                                                      (IMP)WTToolLayout, 'v', 2);
    WTCandidateViewClass = NSClassFromString(@"WBCandidateView");
    WTCandidateCellClass = NSClassFromString(@"WBCandidateCell");
    WTOriginalCandidateHidden = (void (*)(UIView *, SEL, BOOL))WTReplaceMethod(WTCandidateViewClass,
        @selector(setHidden:), (IMP)WTCandidateSetHidden, 'v', 3);
    WTOriginalCandidateCellLayout = (void (*)(UIView *, SEL))WTReplaceMethod(WTCandidateCellClass,
        @selector(layoutSubviews), (IMP)WTCandidateCellLayout, 'v', 2);
    Class candidateWord = NSClassFromString(@"KBIMECandidateWord");
    SEL width = NSSelectorFromString(@"widthForArrangeView:attributes:horizontalEdges:limitedWidth:");
    Method candidateWidth = class_getInstanceMethod(candidateWord, width);
    if (candidateWidth && strcmp(method_getTypeEncoding(candidateWidth), "d48@0:8@16@24d32d40") == 0)
        WTOriginalCandidateWidth = (CGFloat (*)(id, SEL, id, NSDictionary *, CGFloat, CGFloat))
            WTReplaceMethod(candidateWord, width, (IMP)WTCandidateWidth, 'd', 6);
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
