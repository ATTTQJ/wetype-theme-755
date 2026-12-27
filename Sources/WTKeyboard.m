#import "WTGlass.h"
#import "WTIdlePolicy.h"
#import "WTTopGap.h"
#import <sys/stat.h>
#import "WTTheme.h"
#import "WTSkinSurface.h"
#import "WTSkinMotion.h"
#import "WTKeyLayout.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <string.h>
#import <notify.h>
#import <errno.h>
#import <fcntl.h>
#import <unistd.h>

static NSDictionary *WTCurrent;
static NSDictionary *WTLastReadSettings;
static struct stat WTLastReadSettingsFile;
static __weak UIViewController *WTKeyboardController;
static void (*WTOriginalKeyboardAppear)(id, SEL, BOOL);
static void (*WTOriginalKeyLayout)(id, SEL);
static void (*WTOriginalReturnStyle)(id, SEL);
static NSString *(*WTOriginalReturnText)(id, SEL);
static Class WTReturnKeyClass;
static void (*WTOriginalToolbarAppearance)(id, SEL);
static void (*WTOriginalInputLayout)(id, SEL);
static void (*WTOriginalBottomPanelAnimating)(UIView *, SEL, BOOL);
static BOOL WTKeyboardViewFlag(id view, SEL selector);
static void (*WTOriginalControlCenterLayout)(UIView *, SEL);
static void (*WTOriginalControlCenterDidHide)(UIView *, SEL);
static void (*WTOriginalCenterTransitions)(UIView *, SEL, UIView *, UIView *);
static void (*WTOriginalLogoHidden)(UIButton *, SEL, BOOL);
static void (*WTOriginalLogoAlpha)(UIButton *, SEL, CGFloat);
static __weak UIButton *WTMainLogoButton;
// Chrome ownership belongs to a particular keyboard instance.
static char WTIdleOwnsChromeKey;
static char WTIdleRowKey, WTIdlePendingKey, WTIdleCachedRowKey;
static void WTIdleRemoveRow(UIView *input);
static void WTTrimHiddenIdleRow(UIView *input);
static void WTIdleNativeChanged(UIView *bar);
static BOOL (*WTOriginalButtonPointInside)(UIButton *, SEL, CGPoint, UIEvent *);
static char WTNativeRadiusKey;
static __weak UIView *WTInputRoot;
static BOOL WTAmbientSession;
static dispatch_source_t WTSettingsObserver;
static __weak UIView *WTLastAppliedRoot;
static NSDictionary *WTLastAppliedSettings;
static NSUInteger WTLastAppliedKeyCount;
static __weak UIViewController *WTAppearingController;
static NSDictionary<NSValue *, NSArray *> *WTPreAppearanceViews;
static BOOL WTPreAppearanceEditing;
static UIUserInterfaceStyle WTLastInputStyle;
static void WTQueueAppearanceRefresh(void);
static void (*WTOriginalTraitsChanged)(UIViewController *, SEL, UITraitCollection *);
static NSCache<NSArray *, UIImage *> *WTRenderedIconCache;
static void (*WTOriginalDidDisappear)(id, SEL, BOOL);
static void (*WTOriginalDidAppear)(id, SEL, BOOL);
static void WTObserveVisibleSettings(void);
static void WTReloadKeyboard(NSString *trigger, BOOL liveOnly);
static BOOL WTLayoutEditing;
static id (*WTOriginalBackground)(id, SEL);
static id (*WTOriginalForeground)(id, SEL);
static CGFloat (*WTOriginalItemRadius)(id, SEL);
static void (*WTOriginalSetTitle)(id, SEL, NSString *);
static void (*WTOriginalSetUpTitle)(id, SEL, NSString *);
static id (*WTOriginalTint)(id, SEL);
static id (*WTOriginalKeyShadowColor)(id, SEL);
static id (*WTOriginalSubTint)(id, SEL);
static void (*WTOriginalButtonLayout)(UIView *, SEL);
static void (*WTOriginalToolLayout)(UIView *, SEL);
static void (*WTOriginalButtonBackground)(UIButton *, SEL, UIColor *);
static void (*WTOriginalCandidateLayout)(UIView *, SEL);
static void (*WTOriginalCandidateText)(UIView *, SEL);
static void (*WTOriginalCandidateFocus)(UIView *, SEL);
static void (*WTOriginalCandidateCellLayout)(UIView *, SEL);
static void (*WTOriginalSplitCandidateLayout)(UIView *, SEL);
static CGFloat (*WTOriginalCandidateWidth)(id, SEL, id, NSDictionary *, CGFloat, CGFloat);
static Class WTCandidateViewClass, WTSplitViewClass;
static Class WTCandidateCellClass;
static Class WTKeyboardKeyClass;
static Class WTFunctionToolbarClass;
static char WTToolbarDiskKey;
static char WTToolbarDiskBaseKey;
static char WTNativeLogoImageKey;
static char WTLogoOverlayKey;
static char WTLogoHostOverlayKey;
static char WTLogoHighlightKey;
static char WTSpaceOverlayKey, WTSpaceLabelOpacityKey;
static char WTToolbarBackgroundImagesKey;
static void WTLayoutSpace(UIView *key);
static void WTToolbarButton(id view, NSString *slot);
static char WTCandidateBarKey;
static char WTCandidateBarBaseKey;
static char WTCandidateDecorationHiddenKey;
static char WTCandidateNativeFocusKey;
static char WTCandidateFontStampKey;
static char WTLabelSizeFrameKey;
static char WTCandidateFocusKey;
static id (*WTOriginalCandidateFont)(id, SEL);
static id (*WTOriginalIcon)(id, SEL);
static char WTMaskKey, WTNestedCapMaskHostKey, WTCapMaskRadiusKey, WTCapMaskRectKey, WTCapGeometryKey, WTCapLayoutActiveKey, WTCapKeyGeometryKey;

@interface WTKeyCapGeometry : NSObject
@property(nonatomic) CGRect bounds;
@property(nonatomic) CGRect renderedRect;
@property(nonatomic) CGRect nativeRect; // native background in key coordinates
@property(nonatomic) CGRect cell;
@property(nonatomic) BOOL ordinaryMask;
@property(nonatomic) CGFloat gap, percent;
@property(nonatomic) BOOL expanded, needsMask;
@property(nonatomic) CATransform3D baseTransform, appliedTransform;
@property(nonatomic) CGPoint basePosition, appliedPosition, anchor;
@property(nonatomic, weak) CALayer *container;
@property(nonatomic, weak) CALayer *maskHost;
@end
@implementation WTKeyCapGeometry
@end
static char WTBaseTintKey;
static char WTPanelColorLayerKey;
static char WTKeyFontActiveKey;
static char WTLabelOriginalTextKey;
static char WTLabelStyledTextKey;
static char WTLabelFontSettingsKey;
static char WTPlainOriginalFontKey, WTPlainAppliedFontKey;
static char WTToolbarSlotKey;
static char WTToolbarOriginalImagesKey;
static char WTToolbarReplacementsKey;
static Class WTToolBarButtonClass;
static void (*WTOriginalSetButtonImage)(UIButton *, SEL, UIImage *, UIControlState);
static UIButton *(*WTOriginalLogoFactory)(id, SEL);
static char WTReturnImageKey;
static char WTNativeReturnHiddenKey;

static BOOL WTOn(void) { return [WTCurrent[WTEnabled] boolValue]; }

// Resolve feature flags once per immutable settings snapshot, outside the key drawing path.
static NSDictionary *WTKeyMotionStyle;
static BOOL WTAnyCapResizing;
static NSDictionary *WTKeySurfaces;
static NSDictionary *WTKeyMaterials;

static NSDictionary *WTKeyEntries(NSDictionary *entries) {
    NSUInteger backgrounds = (entries[@"light.background"] != nil) + (entries[@"dark.background"] != nil);
    return entries.count > backgrounds ? entries : nil;
}

static void WTSetRenderSettings(NSDictionary *snapshot) {
    if (snapshot == WTCurrent) return;
    WTCurrent = snapshot;
    WTSetTopGapOptions(snapshot[WTSkinRegions][@"panel"], WTKeyboardController);
    WTAnyCapResizing = WTOn() && ([snapshot[WTGap] doubleValue] > 0 || WTKeyCapSizingActive(snapshot));
    NSDictionary *motion = WTOn() ? snapshot[WTSkinMotion] : nil;
    if (WTKeyMotionStyle && ![WTKeyMotionStyle isEqual:motion]) WTStopAllKeyMotion();
    WTKeyMotionStyle = motion.count ? motion : nil;
    WTKeySurfaces = WTOn() ? WTKeyEntries(snapshot[WTSkinSurfaces]) : nil;
    WTKeyMaterials = WTOn() ? WTKeyEntries(snapshot[WTSkinMaterials]) : nil;
}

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
    static char nameStamp;
    NSArray *stamp = objc_getAssociatedObject(key, &nameStamp);
    if (stamp && [stamp[0] isEqualToString:name]) return stamp[1];
    static NSCharacterSet *brackets;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ brackets = [NSCharacterSet characterSetWithCharactersInString:@"[]"]; });
    NSString *value = [[name stringByTrimmingCharactersInSet:brackets] uppercaseString];
    if ([value hasPrefix:@"KEY_"]) value = [value substringFromIndex:4];
    objc_setAssociatedObject(key, &nameStamp, @[[name copy], value], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return value;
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
    return WTPanelFunctionSlot(WTKeyPanelIdentifier(key), WTKeyName(key));
}

static UIColor *WTKeySpecificColor(UIView *key, NSString *role) {
    if (![WTCurrent[WTKeyColorMode] boolValue]) return nil;
    BOOL dark = WTDark(key);
    NSString *individual = WTKeyIndividualColorKey(key, WTCurrent[WTCustomColors], dark, role);
    return (individual ? WTColorFromComponents(WTCurrent[WTCustomColors][individual]) : nil) ?:
        WTElementColor(WTCurrent, dark, WTFunctionSlot(key), role);
}

static UIColor *WTKeySpecificTint(UIView *key) {
    return WTOn() ? WTKeySpecificColor(WTKeyColorSource(key), @"tint") : nil;
}

static BOOL WTDocumentHasText;
static UIColor *WTReturnFill(UIView *key) {
    NSDictionary *spec = WTCurrent[WTSkinRegions][@"return"];
    if (!WTOn() || ![spec[@"enabled"] boolValue] || WTHighlighted(key) ||
        (![key isKindOfClass:WTReturnKeyClass] && ![WTFunctionSlot(key) isEqual:@"return"])) return nil;
    BOOL dark = WTDark(key);
    return WTRegionColor(spec, dark, WTDocumentHasText ? @"Active" : @"Empty") ?:
        (WTDocumentHasText ? UIColor.systemBlueColor : dark ? [UIColor colorWithWhite:.28 alpha:1] : UIColor.whiteColor);
}

static UIColor *WTKeyFillOverride(id key) {
    if (!WTOn()) return nil;
    UIColor *stateFill = WTReturnFill(key);
    if (stateFill) return stateFill;
    if (!WTKeyName(key).length) return nil;
    UIView *source = WTKeyColorSource(key);
    NSString *slot = WTFunctionSlot(source);
    BOOL mainKey = !slot || [slot isEqual:@"space"];
    BOOL pressed = WTHighlighted(key);
    BOOL dark = WTDark(key);
    UIColor *specific = WTKeySpecificColor(source, pressed ? @"pressed" : @"fill");
    return specific ?: WTThemeColor(WTCurrent, dark, pressed ? @"pressed" : mainKey ? @"letter" : @"function");
}

static UIColor *WTBackground(id key, SEL selector) {
    return WTKeyFillOverride(key) ?: WTOriginalBackground(WTOn() ? WTKeyColorSource(key) : key, selector);
}

static BOOL WTUsesTranslucentKeyFill(UIView *key) {
    UIColor *fill = WTKeyFillOverride(key);
    return fill && CGColorGetAlpha(fill.CGColor) < 1.0;
}

static UIColor *WTKeyShadowColor(UIView *key, SEL selector) {
    if (WTHasCustomKeyShadow(key)) return UIColor.clearColor;
    if (WTOn() && [WTFunctionSlot(key) isEqual:@"back"] && WTUsesTranslucentKeyFill(key))
        return UIColor.clearColor;
    return WTOriginalKeyShadowColor(key, selector);
}

static UIImage *WTForeground(id key, SEL selector) {
    // The return arrow is drawn by WTKeyIcon. This layer only adds keycap decoration.
    if (WTUsesTranslucentKeyFill(key)) return nil;
    return WTOriginalForeground(key, selector);
}

static CGFloat WTItemRadius(id item, SEL selector) {
    return WTOn() ? [WTCurrent[WTRadius] doubleValue] : WTOriginalItemRadius(item, selector);
}

// STYLE_BACK_GREEN supplies a white arrow. A theme may replace its green
// background with a nearly white key. Keep the original shape and change only its ink.
static UIColor *WTBackArrowTint(UIView *key) {
    UIColor *fill = WTReturnFill(key);
    if (!fill && ![WTFunctionSlot(key) isEqual:@"back"]) return nil;
    if (!fill) fill = WTKeyFillOverride(key);
    CGFloat r, g, b, alpha;
    if (!fill || ![fill getRed:&r green:&g blue:&b alpha:&alpha]) return nil;
    CGFloat brightness = alpha * (.299*r + .587*g + .114*b) + (1-alpha) * (WTDark(key) ? .12 : .9);
    return brightness > .55 ? UIColor.blackColor : UIColor.whiteColor;
}

static UIColor *WTTextTint(id key, SEL selector) {
    UIView *source = WTOn() ? WTKeyColorSource(key) : key;
    UIColor *original = WTOriginalTint(source, selector);
    return WTOn() ? (WTKeySpecificColor(source, @"tint") ?: WTBackArrowTint(key) ?: (original ? WTTintForView(key) : nil) ?: original) : original;
}

static UIColor *WTSubTextTint(id key, SEL selector) {
    UIView *source = WTOn() ? WTKeyColorSource(key) : key;
    return (WTOn() ? WTKeySpecificColor(source, @"tint") : nil) ?: WTOriginalSubTint(source, selector);
}

static NSString *WTNativeReturnState(id key) {
    SEL title = NSSelectorFromString(@"mainTextForCurrentState");
    return WTReturnKeyClass && [key isKindOfClass:WTReturnKeyClass] && WTOriginalReturnText ?
        WTReturnStateForTitle(WTOriginalReturnText(key, title)) : nil;
}

static void WTStylePlainLabel(UILabel *label, NSDictionary *fontPrefs, BOOL fontActive, NSNumber *size, UIColor *tint) {
    UIFont *current = label.font;
    UIFont *applied = objc_getAssociatedObject(label, &WTPlainAppliedFontKey);
    UIFont *original = [current isEqual:applied] ? objc_getAssociatedObject(label, &WTPlainOriginalFontKey) : current;
    UIFont *font = fontActive ? WTThemeFont(fontPrefs, original) : original;
    if (size) font = [font fontWithSize:size.doubleValue];
    if (font && ![current isEqual:font]) label.font = font;
    BOOL styled = font && ![font isEqual:original];
    objc_setAssociatedObject(label, &WTPlainOriginalFontKey, styled ? original : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(label, &WTPlainAppliedFontKey, styled ? font : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (tint) label.textColor = tint;
}

static void WTStyleLabel(id label, NSDictionary *fontPrefs, NSNumber *pointSize, UIColor *tint) {
    SEL setText = @selector(setAttributedText:);
    if (![label respondsToSelector:setText]) return;
    NSAttributedString *displayed = WTObject(label, @selector(attributedText));
    BOOL fontActive = WTOn() && ([fontPrefs[WTFont] integerValue] != 0 || [fontPrefs[WTFontAsset] count] > 0);
    if (![displayed isKindOfClass:NSAttributedString.class] || !displayed.length) {
        if ([label isKindOfClass:UILabel.class]) WTStylePlainLabel(label, fontPrefs, fontActive, pointSize, tint);
        return;
    }

    NSAttributedString *previous = objc_getAssociatedObject(label, &WTLabelStyledTextKey);
    BOOL previouslyStyled = [previous isEqualToAttributedString:displayed];
    BOOL enabled = fontActive || pointSize || tint;
    NSArray *options = enabled ? @[fontPrefs[WTFont] ?: @0, fontPrefs[WTFontAsset] ?: @{},
                                   pointSize ?: @0, tint ?: NSNull.null, fontPrefs[WTRevision] ?: @"",
                                   @([fontPrefs[WTFontAsset] count] ? WTThemeFontGeneration() : 0)] : nil;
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
    CGSize fit = [text isKindOfClass:NSAttributedString.class] && text.length ? text.size : label.intrinsicContentSize;
    if (fit.width <= 0 || fit.height <= 0) return;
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

// Some panels update Shift and the secondary symbol without laying out the key.
static void WTRefreshLegendTitle(UIView *key, NSString *title, BOOL hint) {
    static char mainToken, hintToken;
    if (!WTOn() || ![WTCurrent[WTSkinLegends] count]) return;
    const void *token = hint ? &hintToken : &mainToken;
    NSString *value = [title isKindOfClass:NSString.class] ? title : @"";
    if ([value isEqual:objc_getAssociatedObject(key, token)]) return;
    objc_setAssociatedObject(key, token, value, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [key setNeedsLayout];
}

static void WTSetTitle(id key, SEL selector, NSString *title) {
    WTOriginalSetTitle(key, selector, title);
    WTStyleKeyLabels(key);
    WTRefreshLegendTitle(key, title, NO);
}

static void WTSetUpTitle(id key, SEL selector, NSString *title) {
    WTOriginalSetUpTitle(key, selector, title);
    WTStyleKeyLabels(key);
    WTRefreshLegendTitle(key, title, YES);
}

static UIFont *WTCandidateFont(id view, SEL selector) {
    UIFont *original = WTOriginalCandidateFont(view, selector);
    return WTOn() ? WTThemeFont(WTCurrent, original) : original;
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

static NSCache<NSArray *, UIImage *> *WTKeyboardRenderedIcons(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        WTRenderedIconCache = [NSCache new];
        WTRenderedIconCache.countLimit = 32;
        WTRenderedIconCache.totalCostLimit = 2 * 1024 * 1024;
    });
    return WTRenderedIconCache;
}

static UIImage *WTKeyIcon(id key, SEL selector) {
    UIImage *original = WTOriginalIcon(key, selector);
    if (!WTOn()) return original;
    if ([WTKeyPanelIdentifier(key) isEqual:@"2"] && [WTFunctionSlot(key) isEqual:@"back"]) return nil;
    if (![original isKindOfClass:UIImage.class]) {
        if (![WTFunctionSlot(key) isEqual:@"back"]) return original;
        // 4.0.4: t9_number uses STYLE_BACK_WHITE + TITLE=返回. Only
        // icon-only styles need the missing native glyph fallback.
        NSString *panel = WTKeyPanelIdentifier(key);
        id title = WTObject(key, NSSelectorFromString(@"mainTextForCurrentState"));
        if ([title isKindOfClass:NSString.class] && [title length]) return original;
        if (![@[@"3", @"7", @"8", @"9"] containsObject:panel ?: @""]) return original;
        original = [UIImage imageNamed:@"icon_keys_return" inBundle:NSBundle.mainBundle
                 compatibleWithTraitCollection:((UIView *)key).traitCollection];
        if (!original) return nil;
    }
    NSString *name = WTKeyName(key);
    NSString *slot = nil;
    if ([name isEqualToString:@"DEL"]) {
        slot = WTHighlighted(key) ? @"deletePressed" : @"delete";
    } else if ([name isEqualToString:@"EMOTION"]) {
        slot = @"emoji";
    } else if ([WTPanelFunctionSlot(WTKeyPanelIdentifier(key), name) isEqual:@"language"]) {
        slot = @"language";
    } else if ([name isEqualToString:@"SWITCH"]) {
        slot = @"globe";
    } else if ([name isEqualToString:@"SHIFT"]) {
        NSInteger index = WTShiftIndex(key);
        if (index >= 0 && index < 3) {
            slot = @[@"shiftOff", @"shiftOn", @"capsLock"][index];
        }
    }
    UIImage *custom = WTThemeImage(WTCurrent, slot);
    if (!custom && [slot isEqualToString:@"deletePressed"]) custom = WTThemeImage(WTCurrent, @"delete");
    NSNumber *size = slot ? WTElementMetric(WTCurrent, slot, @"iconSize") : nil;
    CGFloat limit = size ? MIN(size.doubleValue, MIN(CGRectGetWidth([key bounds]), CGRectGetHeight([key bounds])) - 2) : 18;
    BOOL explicitSize = limit >= 4 && size != nil;
    UIColor *specific = WTKeySpecificTint(key) ?: WTBackArrowTint(key);
    if (!custom && !explicitSize && !specific) return original;

    CGSize canvas = explicitSize ? CGSizeMake(limit, limit) : original.size;
    NSArray *cacheKey = @[original, custom ?: NSNull.null, @(original.renderingMode), @(explicitSize),
                          @(canvas.width), @(canvas.height), @(limit), specific ?: NSNull.null,
                          @(WTDark(key)), @(WTShiftIndex(key))];
    NSCache<NSArray *, UIImage *> *cache = WTKeyboardRenderedIcons();
    UIImage *result = [cache objectForKey:cacheKey];
    if (result) return result;

    UIImage *rendered = WTFitIcon(custom, canvas, explicitSize ? 1 : 0.82, limit);
    result = rendered ?: (explicitSize ?
        [WTFitIcon(original, canvas, 1, limit) imageWithRenderingMode:original.renderingMode] : original) ?: original;
    if (specific) {
        // The English-state PNG ships in full color whereas the Chinese one is a template.
        result = [[result imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]
                    imageWithTintColor:specific renderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    if (result && result != original) {
        [cache setObject:result forKey:cacheKey
                    cost:WTImageByteCost(result) + WTImageByteCost(original) + WTImageByteCost(custom)];
    }
    return result;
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
    UIColor *tint = WTKeySpecificTint(key) ?: WTBackArrowTint(key);
    overlay.image = tint ? [custom imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal] : custom;
    overlay.hidden = WTKeyContentHidden(key);
    overlay.alpha = label.alpha;
    label.hidden = YES;
}

static void WTReturnStyleChanged(UIView *key, SEL selector) {
    WTOriginalReturnStyle(key, selector);
    if (objc_getAssociatedObject(key, &WTReturnImageKey) || WTOn())
        [key setNeedsLayout];
}

static NSDictionary *WTKeyDetail(UIView *key, NSDictionary *items) {
    if (!items) return nil;
    UIView *source = WTKeyColorSource(key);
    BOOL dark = WTDark(key);
    NSString *pressed = WTHighlighted(key) ? WTKeyIndividualColorKey(source, items, dark, @"pressed") : nil;
    if (pressed && items[pressed]) return items[pressed];
    NSString *fill = WTKeyIndividualColorKey(source, items, dark, @"fill");
    return fill ? items[fill] : nil;
}

// Never replace a mask the native key owns. With an ordinary (untransformed)
// native mask we can additionally clip its alpha using our own nested mask.
// If it has another mask already, preserve that native masking chain.
static CALayer *WTKeyCapMaskHost(CALayer *layer, CAShapeLayer *capMask) {
    CALayer *native = layer.mask;
    if (!native || native == capMask) return layer;
    if (!CATransform3DIsIdentity(native.transform) || (native.mask && native.mask != capMask)) return nil;
    return native;
}

static BOOL WTCapGeometryMatchesLayer(WTKeyCapGeometry *geometry, CALayer *layer) {
    return geometry && geometry.container == layer.superlayer && CGPointEqualToPoint(geometry.anchor, layer.anchorPoint) &&
           CGRectEqualToRect(geometry.bounds, layer.bounds) &&
           CATransform3DEqualToTransform(geometry.appliedTransform, layer.transform) &&
           CGPointEqualToPoint(geometry.appliedPosition, layer.position);
}

CGRect WTKeyCapLayerRect(UIView *key, CALayer *layer, NSDictionary *settings) {
    if (!layer || ![settings[WTEnabled] boolValue]) return layer ? layer.bounds : CGRectZero;
    if (settings == WTCurrent && !WTAnyCapResizing) return layer.bounds;
    CGFloat gap = [settings[WTGap] doubleValue];
    if (!gap && settings != WTCurrent && !WTKeyCapSizingActive(settings)) return layer.bounds;
    CGFloat scale = WTLayoutKeyCapScale(key, settings);
    if (!gap && scale == 100) return layer.bounds;
    WTKeyCapGeometry *geometry = objc_getAssociatedObject(layer, &WTCapGeometryKey);
    if (geometry.gap == gap && geometry.percent == scale && WTCapGeometryMatchesLayer(geometry, layer))
        return geometry.renderedRect;
    CAShapeLayer *capMask = objc_getAssociatedObject(layer, &WTMaskKey);
    // Before a key has laid out, use only its safe local extent. Actual expansion
    // is performed once by WTPrepareKeyCap, never on a highlight callback.
    if (!WTKeyCapMaskHost(layer, capMask) || CGRectGetWidth(layer.bounds) < 12 || CGRectGetHeight(layer.bounds) < 12)
        scale = 100;
    return WTKeyCapRect(layer.bounds, gap, scale);
}

static void WTApplyKeyCapMask(CALayer *layer, CGRect frame, CGFloat radius) {
    CAShapeLayer *capMask = objc_getAssociatedObject(layer, &WTMaskKey);
    CALayer *host = WTKeyCapMaskHost(layer, capMask);
    CALayer *previous = objc_getAssociatedObject(layer, &WTNestedCapMaskHostKey);
    BOOL needsMask = host && !CGRectIsEmpty(frame) && !CGRectEqualToRect(frame, layer.bounds) &&
        CGRectGetWidth(layer.bounds) >= 12 && CGRectGetHeight(layer.bounds) >= 12;
    if (!needsMask && (!capMask || (!previous && layer.mask != capMask))) return;
    CGPoint origin = host == layer ? layer.bounds.origin : host.frame.origin;
    CGRect visible = CGRectOffset(frame, -origin.x, -origin.y);
    // A stable layout must not recreate paths or touch layer properties for
    // presses, repeated panel layouts, or unchanged slider values.
    NSNumber *lastRadius = objc_getAssociatedObject(capMask, &WTCapMaskRadiusKey);
    NSValue *lastRect = objc_getAssociatedObject(capMask, &WTCapMaskRectKey);
    if (needsMask && capMask && host.mask == capMask &&
        (!previous || previous == host) && CGRectEqualToRect(capMask.frame, host.bounds) &&
        capMask.path && lastRect && CGRectEqualToRect(lastRect.CGRectValue, visible) &&
        lastRadius && lastRadius.doubleValue == radius) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (previous && (!needsMask || previous != host)) {
        if (previous.mask == capMask) previous.mask = nil;
        objc_setAssociatedObject(layer, &WTNestedCapMaskHostKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!needsMask) {
        if (capMask && layer.mask == capMask) layer.mask = nil;
        [CATransaction commit];
        return;
    }
    if (!capMask) {
        capMask = [CAShapeLayer layer];
        capMask.fillColor = UIColor.blackColor.CGColor;
        objc_setAssociatedObject(layer, &WTMaskKey, capMask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (host != layer) objc_setAssociatedObject(layer, &WTNestedCapMaskHostKey, host, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // The mask's path is local. For a native mask the offset is from its
    // frame in the background layer; the background bounds need not start at zero.
    capMask.frame = host.bounds;
    capMask.path = [UIBezierPath bezierPathWithRoundedRect:visible cornerRadius:radius].CGPath;
    objc_setAssociatedObject(capMask, &WTCapMaskRadiusKey, @(radius), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(capMask, &WTCapMaskRectKey, [NSValue valueWithCGRect:visible], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (host.mask != capMask) host.mask = capMask;
    [CATransaction commit];
}

// Restore only properties still owned by us before the original native layout.
// An application-owned transform or independently changed position is never
// overwritten. No UIView frame, bounds, hit-test map or userInteraction flag
// is changed; the sole expanded object is the background's CALayer.
static void WTRestoreCapExpansion(CALayer *layer) {
    WTKeyCapGeometry *geometry = objc_getAssociatedObject(layer, &WTCapGeometryKey);
    if (!geometry.expanded) return;
    BOOL restoreTransform = CATransform3DEqualToTransform(layer.transform, geometry.appliedTransform);
    BOOL restorePosition = CGPointEqualToPoint(layer.position, geometry.appliedPosition);
    if (restoreTransform || restorePosition) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        if (restoreTransform) layer.transform = geometry.baseTransform;
        if (restorePosition) layer.position = geometry.basePosition;
        [CATransaction commit];
    }
    geometry.expanded = NO;
}

static void WTPrepareKeyCap(UIView *key, CALayer *layer) {
    CGFloat gap = WTOn() ? [WTCurrent[WTGap] doubleValue] : 0;
    CGFloat scale = WTOn() ? WTLayoutKeyCapScale(key, WTCurrent) : 100;
    WTKeyCapGeometry *geometry = objc_getAssociatedObject(layer, &WTCapGeometryKey);
    CAShapeLayer *crop = objc_getAssociatedObject(layer, &WTMaskKey);
    if (!gap && scale == 100) {
        // Theme off / follow original: release only our rendering state.
        if (geometry) WTRestoreCapExpansion(layer);
        if (crop) WTApplyKeyCapMask(layer, layer.bounds, layer.cornerRadius);
        if (geometry) objc_setAssociatedObject(layer, &WTCapGeometryKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(key, &WTCapKeyGeometryKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    BOOL ordinaryMask = WTKeyCapMaskHost(layer, crop) && CGRectGetWidth(layer.bounds) >= 12 && CGRectGetHeight(layer.bounds) >= 12;
    CGRect cell = scale > 100 ? WTLayoutKeyCapCell(key) : CGRectZero;
    if (geometry && geometry.gap == gap && geometry.percent == scale && geometry.ordinaryMask == ordinaryMask &&
        geometry.container == layer.superlayer && CGPointEqualToPoint(geometry.anchor, layer.anchorPoint) &&
        CGRectEqualToRect(geometry.bounds, layer.bounds) && CGRectEqualToRect(geometry.cell, cell) &&
        CATransform3DEqualToTransform(geometry.baseTransform, layer.transform) &&
        CGPointEqualToPoint(geometry.basePosition, layer.position)) {
        BOOL expand = !CATransform3DEqualToTransform(geometry.baseTransform, geometry.appliedTransform);
        if (expand) {
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            layer.transform = geometry.appliedTransform; layer.position = geometry.appliedPosition;
            [CATransaction commit];
        }
        geometry.expanded = expand;
        CGRect cached = geometry.renderedRect;
        CGFloat radius = MAX(0, MIN(layer.cornerRadius, MIN(CGRectGetWidth(cached), CGRectGetHeight(cached)) / 2));
        WTApplyKeyCapMask(layer, cached, radius);
        crop = objc_getAssociatedObject(layer, &WTMaskKey);
        CALayer *host = WTKeyCapMaskHost(layer, crop);
        geometry.needsMask = crop && host.mask == crop;
        geometry.maskHost = geometry.needsMask ? host : nil;
        return;
    }
    if (!geometry) {
        geometry = [WTKeyCapGeometry new];
        objc_setAssociatedObject(layer, &WTCapGeometryKey, geometry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(key, &WTCapKeyGeometryKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    geometry.cell = cell; geometry.ordinaryMask = ordinaryMask;
    geometry.bounds = layer.bounds;
    geometry.container = layer.superlayer; geometry.anchor = layer.anchorPoint;
    geometry.gap = gap; geometry.percent = scale;
    geometry.baseTransform = layer.transform; geometry.basePosition = layer.position;
    geometry.expanded = NO;
    CGRect frame = WTKeyCapRect(layer.bounds, gap, ordinaryMask ? scale : 100);
    CGRect native = [layer convertRect:layer.bounds toLayer:key.layer];
    geometry.nativeRect = native;
    if (ordinaryMask && scale > 100 && layer.superlayer == key.layer &&
        CATransform3DIsIdentity(layer.transform) && !CGRectIsEmpty(native)) {
        CGRect target = WTKeyCapRectInCell(native, gap, scale, cell);
        CGFloat sx = MAX(1, CGRectGetWidth(target) / CGRectGetWidth(native));
        CGFloat sy = MAX(1, CGRectGetHeight(target) / CGRectGetHeight(native));
        if (sx > 1.00001 || sy > 1.00001) {
            CGPoint anchor = layer.anchorPoint, base = geometry.basePosition;
            CGPoint center = CGPointMake(base.x + (.5-anchor.x)*CGRectGetWidth(layer.bounds)*(1-sx),
                                         base.y + (.5-anchor.y)*CGRectGetHeight(layer.bounds)*(1-sy));
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            layer.transform = CATransform3DMakeScale(sx, sy, 1);
            layer.position = center;
            [CATransaction commit];
            geometry.expanded = YES;
        }
        // The enlarged native fill really extends into its allocated cell. Art
        // and any added crop use the inverse-transformed local target, so they
        // do not enlarge twice and cannot be clipped to the old fill rectangle.
        frame = [layer convertRect:target fromLayer:key.layer];
        frame = CGRectIntersection(frame, layer.bounds);
        if (CGRectIsNull(frame)) frame = layer.bounds;
    }
    geometry.renderedRect = frame;
    geometry.appliedTransform = layer.transform; geometry.appliedPosition = layer.position;
    CGFloat radius = MAX(0, MIN(layer.cornerRadius, MIN(CGRectGetWidth(frame), CGRectGetHeight(frame)) / 2));
    WTApplyKeyCapMask(layer, frame, radius);
    crop = objc_getAssociatedObject(layer, &WTMaskKey);
    CALayer *host = WTKeyCapMaskHost(layer, crop);
    geometry.needsMask = crop && host.mask == crop;
    geometry.maskHost = geometry.needsMask ? host : nil;
}

static void WTUpdateKeySurface(UIView *key, CALayer *layer) {
    NSDictionary *spec = WTKeySurfaces && !WTReturnFill(key) ? WTKeyDetail(key, WTKeySurfaces) : nil;
    CGRect frame = WTKeyCapLayerRect(key, layer, WTCurrent);
    CGFloat radius = MAX(0, MIN(layer.cornerRadius, MIN(CGRectGetWidth(frame), CGRectGetHeight(frame)) / 2));
    WTUpdateSkinSurface(layer, CGRectIsEmpty(frame) ? nil : spec, frame, radius, nil);
    NSDictionary *material = WTKeyDetail(key, WTKeyMaterials);
    NSDictionary *glass = WTOn() ? WTCurrent[WTSkinGlass] : nil;
    NSInteger mode = glass.count && WTKeyName(key).length ? WTKeyGlassMode(glass, WTFunctionSlot(WTKeyColorSource(key))) : 0;
    CGRect box = (mode || material) && !CGRectIsEmpty(frame) ? [layer convertRect:frame toLayer:key.layer] : CGRectZero;
    CGFloat keyRadius = !CGRectIsEmpty(box) ? radius * MIN(CGRectGetWidth(box)/CGRectGetWidth(frame),
        CGRectGetHeight(box)/CGRectGetHeight(frame)) : radius;
    CALayer *effect = WTUpdateGlass(key, mode, box, keyRadius, layer);
    WTUpdateSkinMaterial(key.layer, material, box, keyRadius, effect ?: layer);
}

static void (*WTOriginalHighlighted)(UIView *, SEL, BOOL);
static void WTKeyHighlighted(UIView *key, SEL selector, BOOL highlighted) {
    if (!WTLayoutEditing && WTUsesClickGroups() && highlighted) WTNoteClickKey(key, WTKeyName(key), YES);
    WTOriginalHighlighted(key, selector, highlighted);
    if (!highlighted && WTUsesClickGroups()) WTNoteClickKey(key, nil, NO);
    if ((WTKeyMaterials || WTKeySurfaces) && !objc_getAssociatedObject(key, &WTCapLayoutActiveKey)) {
        // A highlight can change the selected surface but not the native key
        // geometry. Refresh its inert artwork immediately instead of forcing
        // a second native layout on every key down/up when a skin has any art.
        CALayer *background = WTObject(key, NSSelectorFromString(@"backgroundLayer"));
        if ([background isKindOfClass:CALayer.class]) WTUpdateKeySurface(key, background);
    }
    if (WTKeyMotionStyle && !WTLayoutEditing)
        WTKeyMotionHighlight(key, WTKeyMotionStyle, highlighted);
}

static void (*WTOriginalUpdateBackground)(id, SEL);
static void WTUpdateKeyBackground(id key, SEL selector) {
    WTOriginalUpdateBackground(key, selector);
    // Also observe native background updates that bypass the highlight setter.
    if (WTKeyMotionStyle && !WTLayoutEditing)
        WTKeyMotionHighlight(key, WTKeyMotionStyle, WTHighlighted(key));
    if (objc_getAssociatedObject(key, &WTCapLayoutActiveKey)) return;
    if (!WTKeySurfaces && !WTKeyMaterials && !WTAnyCapResizing) return;
    id layer = WTObject(key, NSSelectorFromString(@"backgroundLayer"));
    if (![layer isKindOfClass:CALayer.class]) return;
    // Usually a highlight only updates the native fill color. Do not compute
    // cells, recreate shape paths or mutate transforms for either touch edge.
    WTKeyCapGeometry *geometry = objc_getAssociatedObject(layer, &WTCapGeometryKey);
    if (geometry && (!WTCapGeometryMatchesLayer(geometry, layer) ||
        (geometry.needsMask && geometry.maskHost.mask != objc_getAssociatedObject(layer, &WTMaskKey))))
        [key setNeedsLayout];
    if (WTKeySurfaces || WTKeyMaterials) WTUpdateKeySurface(key, layer);
}

static void WTKeyLayout(id key, SEL selector) {
    BOOL capLayout = WTAnyCapResizing || objc_getAssociatedObject(key, &WTCapKeyGeometryKey) != nil;
    if (capLayout) {
        if (objc_getAssociatedObject(key, &WTCapLayoutActiveKey)) { WTOriginalKeyLayout(key, selector); return; }
        id before = WTObject(key, NSSelectorFromString(@"backgroundLayer"));
        if ([before isKindOfClass:CALayer.class]) WTRestoreCapExpansion(before);
        objc_setAssociatedObject(key, &WTCapLayoutActiveKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    WTOriginalKeyLayout(key, selector);
    if (capLayout) objc_setAssociatedObject(key, &WTCapLayoutActiveKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTStyleKeyLabels(key);
    if (WTReturnKeyClass && [key isKindOfClass:WTReturnKeyClass]) WTUpdateReturnIcon(key);
    WTLayoutSpace(key);
    id candidate = WTObject(key, NSSelectorFromString(@"backgroundLayer"));
    if (![candidate isKindOfClass:CALayer.class]) {
        WTUpdateGlass(key, 0, CGRectZero, 0, nil);
        WTUpdateSkinMaterial([(UIView *)key layer], nil, CGRectZero, 0, nil);
        WTDecorateLayoutKey(key);
        return;
    }
    CALayer *layer = candidate;
    NSNumber *nativeRadius = objc_getAssociatedObject(layer, &WTNativeRadiusKey);
    if (WTOn()) {
        if (!nativeRadius) objc_setAssociatedObject(layer, &WTNativeRadiusKey, @(layer.cornerRadius),
                                                    OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        layer.cornerRadius = [(WTLayoutKeyRadius(key) ?: WTCurrent[WTRadius]) doubleValue];
    } else if (nativeRadius) {
        layer.cornerRadius = nativeRadius.doubleValue;
        objc_setAssociatedObject(layer, &WTNativeRadiusKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (capLayout) WTPrepareKeyCap(key, layer);
    WTUpdateKeySurface(key, layer);
    WTDecorateLayoutKey(key);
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

static BOOL WTIsLogoSlot(NSString *slot) {
    return [slot isEqual:@"brand"] || [slot isEqual:@"brandBack"];
}

static BOOL WTLogoUsesCaption(UIButton *button) {
    UIView *caption = objc_getAssociatedObject(button, &WTLogoOverlayKey);
    return WTOn() && caption.superview != nil;
}

static BOOL WTToolbarState(NSString *slot, UIControlState state) {
    if ([slot isEqual:@"clipboard"] || WTIsLogoSlot(slot))
        return (state & ~(UIControlStateHighlighted | UIControlStateSelected)) == 0;
    return slot && (state == UIControlStateNormal || state == UIControlStateHighlighted);
}

static NSInteger WTLogoMode(void) {
    NSDictionary *style = WTCurrent[WTLogoKey];
    if (!style[@"mode"] && [WTCurrent[WTIconAssets][@"brand"][@"hidden"] boolValue]) return 3;
    return [style[@"mode"] integerValue];
}

static UIImage *WTInvisibleToolbarImage(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 1)];
        image = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {}];
    });
    return image;
}

// The native light Logo has opaque white strokes on a colored disk.
// Preserve that second tone, including partially covered edge pixels.
static UIImage *WTTintedLogo(UIImage *source, UIColor *tint, BOOL dark) {
    NSCache *cache = WTKeyboardRenderedIcons();
    NSArray *key = @[@"brand", source, tint, @(dark)];
    UIImage *hit = [cache objectForKey:key];
    if (hit) return hit;
    CGImageRef cg = source.CGImage;
    size_t w = cg ? CGImageGetWidth(cg) : 0, h = cg ? CGImageGetHeight(cg) : 0;
    CGFloat r, g, b, a;
    if (!w || !h || w > 512 || h > 512 || ![tint getRed:&r green:&g blue:&b alpha:&a])
        return [source imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, 4*w, space,
                                            kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return source;
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
    uint8_t *pixels = CGBitmapContextGetData(ctx);
    BOOL colored = NO;
    for (size_t i = 0; i < w*h; ++i) {
        uint8_t *p = pixels + i*4;
        if (p[3] > 200 && MAX(p[0], MAX(p[1], p[2])) - MIN(p[0], MIN(p[1], p[2])) > 40) {
            colored = YES;
            break;
        }
    }
    CGFloat ink = .299*r + .587*g + .114*b > .72 ? .12 : 1;
    for (size_t i = 0; i < w*h; ++i) {
        uint8_t *p = pixels + i*4;
        if (!p[3]) continue;
        CGFloat white = colored ? MAX(0, (MIN(p[0], MIN(p[1], p[2])) / (CGFloat)p[3] - .2) / .8) : 0;
        p[3] = (uint8_t)round(p[3] * a);
        p[0] = (uint8_t)round(p[3] * ((1-white)*r + white*ink));
        p[1] = (uint8_t)round(p[3] * ((1-white)*g + white*ink));
        p[2] = (uint8_t)round(p[3] * ((1-white)*b + white*ink));
    }
    CGImageRef output = CGBitmapContextCreateImage(ctx);
    UIImage *image = output ? [UIImage imageWithCGImage:output scale:source.scale orientation:source.imageOrientation] : source;
    CGImageRelease(output);
    CGContextRelease(ctx);
    image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    [cache setObject:image forKey:key cost:WTImageByteCost(image)];
    return image;
}

static NSDictionary *WTRegion(NSString *name) {
    return WTOn() ? WTCurrent[WTSkinRegions][name] : nil;
}

static UIImage *WTToolbarReplacement(UIButton *control, NSString *slot, UIImage *base, UIControlState state) {
    if (!WTOn() || !base) return nil;
    if (WTIsLogoSlot(slot) && WTLogoUsesCaption(control)) return WTInvisibleToolbarImage();
    if ([slot isEqual:@"brandBack"]) return nil;
    NSNumber *size = WTElementMetric(WTCurrent, slot, @"iconSize");
    UIImage *custom = WTThemeImage(WTCurrent, slot);
    UIColor *tint = nil;
    if ([slot isEqual:@"brand"]) {
        if (state & UIControlStateSelected) return nil;
        if (WTLogoMode() == 3) return WTInvisibleToolbarImage();
        if ([WTCurrent[WTIconAssets][@"brand"][@"hidden"] boolValue]) custom = nil;
        tint = WTElementColor(WTCurrent, WTDark(control), slot, @"tint");
    }
    if ([slot hasPrefix:@"toolbar."] || [slot isEqual:@"voice"] || [slot isEqual:@"clipboard"] || [slot isEqual:@"brand"])
        tint = WTRegionColor(WTRegion(@"toolbar"), WTDark(control), @"Ink") ?: tint;
    if (!custom && !size && !tint) return nil;

    NSCache<NSArray *, UIImage *> *cache = WTKeyboardRenderedIcons();
    CGFloat limit = size ? MIN(size.doubleValue, CGRectGetWidth(control.bounds) > 4 ?
                                            CGRectGetWidth(control.bounds) : 36) : 18;
    CGSize canvas = size ? CGSizeMake(limit, limit) : base.size;
    NSArray *dimensions = @[@(canvas.width), @(canvas.height), size ?: @0];
    NSArray *key = @[slot, custom ?: base, dimensions, tint ?: NSNull.null, @(WTDark(control)), @(custom != nil)];
    UIImage *image = [cache objectForKey:key];
    if (!image) {
        UIImage *source = custom ?: base;
        if (tint && !custom) source = WTIsLogoSlot(slot) ? WTTintedLogo(base, tint, WTDark(control)) :
            [base imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal];
        image = tint && !custom && !size ? source : WTFitIcon(source, canvas, size ? 1 : 0.81, limit);
        if (tint && custom) image = [image imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal];
        else if (!custom && !tint) image = [image imageWithRenderingMode:base.renderingMode];
        if (image) [cache setObject:image forKey:key cost:WTImageByteCost(image)];
    }
    return image;
}

void WTPurgeKeyboardThemeCaches(void) {
    if (NSThread.isMainThread) {
        WTStopAllKeyMotion();
        WTAmbientSession = NO;
        WTStopAmbient(WTInputRoot.layer);
        WTTrimHiddenIdleRow(WTInputRoot);
    }
    WTPurgeSkinImages();
    WTTrimPreviewCatalogCache();
    [WTRenderedIconCache removeAllObjects];
    WTPurgeAssetCaches();
}

static void WTApplyToolbarImage(UIButton *button, SEL selector, UIImage *base, UIControlState state) {
    NSString *slot = WTToolbarSlot(button);
    NSMutableDictionary *originals = objc_getAssociatedObject(button, &WTToolbarOriginalImagesKey);
    NSMutableDictionary *replacements = objc_getAssociatedObject(button, &WTToolbarReplacementsKey);
    NSNumber *stateKey = @(state);
    UIImage *replacement = WTToolbarState(slot, state) ? WTToolbarReplacement(button, slot, base, state) : nil;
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
    NSString *slot = WTToolbarSlot(control);
    if (slot) WTApplyToolbarImage(control, selector, image, state);
    else WTOriginalSetButtonImage(control, selector, image, state);
    if (WTIsLogoSlot(slot)) [control setNeedsLayout];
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

static BOOL WTHideToolbarBackground(void) {
    return WTOn() && ![WTCurrent[WTToolbarBackgroundVisible] boolValue];
}

static BOOL WTHideLogoBackdrop(UIButton *button, NSString *slot) {
    return WTLogoUsesCaption(button) || ([slot isEqual:@"brand"] && !button.selected && WTLogoMode() == 3);
}

static BOOL WTToolbarUsesBackdrop(UIButton *button, NSString *slot) {
    if (!WTOn() || !slot || [slot isEqual:@"candidateExpand"]) return NO;
    if (WTHideToolbarBackground() || WTHideLogoBackdrop(button, slot)) return YES;
    if ([slot isEqual:@"brandBack"]) return NO;
    return WTToolbarFill(button, slot) || WTToolbarMetric(slot, @"size") ||
           WTToolbarMetric(slot, @"backgroundWidth") || WTToolbarMetric(slot, @"backgroundHeight") ||
           WTToolbarMetric(slot, @"radius");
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

static void WTToolbarBackgroundImages(UIButton *button, BOOL hidden) {
    NSDictionary *saved = objc_getAssociatedObject(button, &WTToolbarBackgroundImagesKey);
    if (!hidden) {
        for (NSNumber *state in saved)
            if (![button backgroundImageForState:state.unsignedIntegerValue])
                [button setBackgroundImage:saved[state] forState:state.unsignedIntegerValue];
        if (saved) objc_setAssociatedObject(button, &WTToolbarBackgroundImagesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    NSMutableDictionary *images = [saved mutableCopy] ?: [NSMutableDictionary new];
    const UIControlState states[] = {UIControlStateNormal, UIControlStateHighlighted, UIControlStateSelected, UIControlStateDisabled};
    for (NSUInteger i = 0; i < sizeof(states) / sizeof(states[0]); i++) {
        UIImage *image = [button backgroundImageForState:states[i]];
        if (image) images[@(states[i])] = image;
    }
    if (images.count) {
        objc_setAssociatedObject(button, &WTToolbarBackgroundImagesKey, images, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (NSNumber *state in images)
            if ([button backgroundImageForState:state.unsignedIntegerValue])
                [button setBackgroundImage:nil forState:state.unsignedIntegerValue];
    }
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
    BOOL replace = WTToolbarUsesBackdrop(button, slot);
    WTToolbarBackgroundImages(button, replace);
    if (!replace) {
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
    if (WTHideToolbarBackground() || WTHideLogoBackdrop(button, slot)) {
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

static void WTStyleLaidOutToolbarButton(UIButton *button) {
    NSString *slot = WTToolbarSlot(button);
    if (WTIsLogoSlot(slot)) WTToolbarButton(button, slot);
    else WTToolbarDisk(button, slot);
}

static void WTButtonLayout(UIView *view, SEL selector) {
    WTOriginalButtonLayout(view, selector);
    if ([view isKindOfClass:UIButton.class] && ![view isKindOfClass:WTToolBarButtonClass])
        WTStyleLaidOutToolbarButton((UIButton *)view);
}

static void WTToolLayout(UIView *view, SEL selector) {
    WTOriginalToolLayout(view, selector);
    WTStyleLaidOutToolbarButton((UIButton *)view);
}

static CGFloat WTNextLogoControlX(UIView *view, UIView *host, UIButton *logo, UIView *idleRow, CGRect anchor, CGFloat right) {
    for (UIView *child in view.subviews) {
        if (child == logo || child == idleRow || child.hidden || child.alpha < 0.01 || !child.userInteractionEnabled) continue;
        if ([child isKindOfClass:UIControl.class]) {
            CGRect rect = [host convertRect:child.bounds fromView:child];
            CGFloat x = CGRectGetMinX(rect);
            CGFloat centerOffset = fabs(CGRectGetMidY(rect) - CGRectGetMidY(anchor));
            if (CGRectGetWidth(rect) >= 10 && x > CGRectGetMaxX(anchor) - 2 &&
                centerOffset <= CGRectGetHeight(anchor) * 0.5) right = MIN(right, x - 5);
        } else if (child.subviews.count) {
            right = WTNextLogoControlX(child, host, logo, idleRow, anchor, right);
        }
    }
    return right;
}

static void WTShowNativeCaption(UIView *view, const void *key, BOOL visible) {
    if (![view isKindOfClass:UIView.class]) return;
    NSNumber *saved = objc_getAssociatedObject(view, key);
    if (!visible) {
        if (!saved) objc_setAssociatedObject(view, key, @(view.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (view.alpha != 0) view.alpha = 0;
    } else if (saved) {
        if (view.alpha == 0) view.alpha = saved.doubleValue;
        objc_setAssociatedObject(view, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static CGFloat WTCaptionMetric(NSString *element, NSString *metric, CGFloat fallback) {
    NSNumber *value = WTElementMetric(WTCurrent, element, metric);
    return value ? value.doubleValue : fallback;
}

static UIView *WTCaptionOverlay(UIView *owner, const void *key) {
    UIView *overlay = objc_getAssociatedObject(owner, key);
    if (overlay) return overlay;
    overlay = [UIView new];
    overlay.userInteractionEnabled = NO;
    overlay.accessibilityElementsHidden = YES;
    UIImageView *image = [UIImageView new];
    image.tag = 1;
    image.contentMode = UIViewContentModeScaleAspectFit;
    [overlay addSubview:image];
    UILabel *label = [UILabel new];
    label.tag = 2;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.6;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [overlay addSubview:label];
    objc_setAssociatedObject(owner, key, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return overlay;
}

static CGFloat WTCaptionContentWidth(NSString *text, UIFont *font, UIImage *glyph, CGFloat iconSize, CGFloat gap) {
    return (glyph ? iconSize : 0) + (glyph && text.length ? gap : 0) +
           (text.length ? ceil([text sizeWithAttributes:@{NSFontAttributeName:font}].width) : 0);
}

static void WTDrawCaptionInColumn(UIView *overlay, NSString *text, UIFont *font, UIImage *glyph,
                                 UIColor *textColor, UIColor *iconColor, CGFloat iconSize, CGFloat column, CGFloat gap) {
    static char sourceKey, tintKey;
    CGSize bounds = overlay.bounds.size;
    UIImageView *image = (UIImageView *)[overlay viewWithTag:1];
    if (image.hidden != (glyph == nil)) image.hidden = glyph == nil;
    CGFloat shownIcon = glyph ? MIN(iconSize, MIN(column, bounds.width)) : 0;
    CGRect imageFrame = CGRectMake((column - shownIcon) / 2, (bounds.height - shownIcon) / 2, shownIcon, shownIcon);
    if (!CGRectEqualToRect(image.frame, imageFrame)) image.frame = imageFrame;
    UIImage *previous = objc_getAssociatedObject(image, &sourceKey);
    UIColor *previousTint = objc_getAssociatedObject(image, &tintKey);
    if (previous != glyph || (previousTint != iconColor && ![previousTint isEqual:iconColor])) {
        image.image = iconColor ? [glyph imageWithTintColor:iconColor renderingMode:UIImageRenderingModeAlwaysOriginal] :
                                 [glyph imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        objc_setAssociatedObject(image, &sourceKey, glyph, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(image, &tintKey, iconColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UILabel *label = (UILabel *)[overlay viewWithTag:2];
    if (label.text != text && ![label.text isEqual:text]) label.text = text;
    if (![label.font isEqual:font]) label.font = font;
    if (![label.textColor isEqual:textColor]) label.textColor = textColor;
    CGFloat left = MIN(bounds.width, column + (column && text.length ? gap : 0));
    CGRect textFrame = CGRectMake(left, 0, bounds.width - left, bounds.height);
    if (!CGRectEqualToRect(label.frame, textFrame)) label.frame = textFrame;
}

static void WTDrawCaption(UIView *overlay, NSString *text, UIFont *font, UIImage *glyph,
                          UIColor *textColor, UIColor *iconColor, CGFloat iconSize, CGFloat gap) {
    WTDrawCaptionInColumn(overlay, text, font, glyph, textColor, iconColor, iconSize, glyph ? iconSize : 0, gap);
}

static void WTLayoutSpace(UIView *key) {
    UIView *overlay = objc_getAssociatedObject(key, &WTSpaceOverlayKey);
    if (!overlay && (!WTOn() || ![WTCurrent[WTSpaceKey][@"mode"] integerValue])) return;
    if (!overlay && ![WTFunctionSlot(key) isEqual:@"space"]) return;

    NSDictionary *style = WTCurrent[WTSpaceKey];
    NSInteger mode = [style[@"mode"] integerValue];
    BOOL active = WTOn() && mode && [WTFunctionSlot(key) isEqual:@"space"];
    NSString *text = active && (mode == 1 || mode == 2) && WTValidCaption(style[@"text"]) ? style[@"text"] : nil;
    UIImage *glyph = active && (mode == 2 || mode == 3) ? WTThemeImage(WTCurrent, @"spaceContent") : nil;
    UIView *native = WTObject(key, NSSelectorFromString(@"label"));
    if ((!text.length && !glyph) || CGRectIsEmpty(key.bounds)) {
        [overlay removeFromSuperview];
        if (WTKeyContentHidden(key))
            objc_setAssociatedObject(native, &WTSpaceLabelOpacityKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        else WTShowNativeCaption(native, &WTSpaceLabelOpacityKey, YES);
        return;
    }

    CGRect bounds = CGRectInset(key.bounds, 4, 2);
    if (CGRectIsEmpty(bounds)) return;
    CGFloat size = MIN(WTCaptionMetric(@"space", @"textSize", 12), CGRectGetHeight(bounds) / 1.2);
    UIFont *font = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    if (text.length) font = WTThemeCaptionFont(WTCurrent, WTSpaceKey, font);
    CGFloat iconSize = MIN(WTCaptionMetric(@"space", @"iconSize", 18), CGRectGetHeight(bounds));
    CGFloat gap = WTCaptionMetric(@"space", @"gap", 4);
    CGFloat width = MIN(CGRectGetWidth(bounds), WTCaptionContentWidth(text, font, glyph, iconSize, gap));
    CGFloat height = MIN(CGRectGetHeight(bounds), MAX(glyph ? iconSize : 0, text.length ? ceil(font.lineHeight) : 0));
    CGFloat x = CGRectGetMidX(bounds) - width / 2 + WTCaptionMetric(@"space", @"offsetX", 0);
    CGFloat y = CGRectGetMidY(bounds) - height / 2 + WTCaptionMetric(@"space", @"offsetY", 0);
    x = MIN(MAX(CGRectGetMinX(bounds), x), CGRectGetMaxX(bounds) - width);
    y = MIN(MAX(CGRectGetMinY(bounds), y), CGRectGetMaxY(bounds) - height);
    overlay = WTCaptionOverlay(key, &WTSpaceOverlayKey);
    if (overlay.superview != key) [key addSubview:overlay];
    overlay.frame = CGRectMake(x, y, width, height);
    BOOL dark = WTDark(key);
    UIColor *tint = WTElementColor(WTCurrent, dark, @"spaceContent", @"textTint") ?: WTKeySpecificTint(key) ?:
                    WTTintForView(key) ?: UIColor.labelColor;
    UIColor *icon = WTElementColor(WTCurrent, dark, @"spaceContent", @"tint");
    WTDrawCaption(overlay, text, font, glyph, tint, icon, iconSize, gap);
    overlay.hidden = WTKeyContentHidden(key);
    if (!overlay.hidden) WTShowNativeCaption(native, &WTSpaceLabelOpacityKey, NO);
}

BOOL WTKeyContentHidden(UIView *key) {
    return WTKeyboardViewFlag(key, NSSelectorFromString(@"hidesContent"));
}

// Both 755 and 759 write content and key alpha directly here, even when
// ending/cancelling a cursor drag requires no further layout. Synchronize
// only existing overlays and masks, in the same transaction as the host.
static void (*WTOriginalHidesContent)(UIView *, SEL, BOOL);
static void WTKeyHidesContent(UIView *key, SEL selector, BOOL hidden) {
    WTOriginalHidesContent(key, selector, hidden);
    WTLayoutKeyContentChanged(key, hidden);
    UIView *space = objc_getAssociatedObject(key, &WTSpaceOverlayKey);
    if (space && space.superview == key) {
        space.hidden = hidden;
        if (!hidden) WTShowNativeCaption(WTObject(key, NSSelectorFromString(@"label")), &WTSpaceLabelOpacityKey, NO);
    }
    UIImageView *icon = objc_getAssociatedObject(key, &WTReturnImageKey);
    if (icon) {
        icon.hidden = hidden;
        if (!hidden) {
            UIView *label = WTObject(key, NSSelectorFromString(@"label"));
            if ([label isKindOfClass:UIView.class]) icon.alpha = label.alpha;
        }
    }
}

static void WTSetLogoHighlightHidden(UIButton *button, BOOL hidden) {
    CALayer *layer = WTObject(button, NSSelectorFromString(@"highlightedBackgroundLayer"));
    if (![layer isKindOfClass:CALayer.class]) return;
    NSNumber *prior = objc_getAssociatedObject(layer, &WTLogoHighlightKey);
    if (hidden) {
        if (!prior) objc_setAssociatedObject(layer, &WTLogoHighlightKey, @(layer.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        layer.hidden = YES;
    } else if (prior) {
        layer.hidden = prior.boolValue;
        objc_setAssociatedObject(layer, &WTLogoHighlightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void WTRemoveLogoCaption(UIButton *button) {
    UIView *overlay = objc_getAssociatedObject(button, &WTLogoOverlayKey);
    UIView *host = overlay.superview;
    if (host && objc_getAssociatedObject(host, &WTLogoHostOverlayKey) == overlay)
        objc_setAssociatedObject(host, &WTLogoHostOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [overlay removeFromSuperview];
    WTSetLogoHighlightHidden(button, WTHideToolbarBackground());
}

static UIView *WTLogoAncestor(UIView *button, NSString *name) {
    Class type = NSClassFromString(name);
    for (UIView *ancestor = button.superview; ancestor; ancestor = ancestor.superview)
        if ([ancestor isKindOfClass:type]) return ancestor;
    return nil;
}

static void WTUpdateLogoVisibility(UIButton *button) {
    UIView *overlay = objc_getAssociatedObject(button, &WTLogoOverlayKey);
    UIView *host = overlay.superview;
    if (!host) return;
    CGFloat alpha = 1;
    BOOL hidden = NO;
    for (UIView *view = button; view && view != host; view = view.superview) {
        hidden = hidden || view.hidden;
        alpha *= view.alpha;
    }
    if (overlay.hidden != hidden) overlay.hidden = hidden;
    if (overlay.alpha != alpha) overlay.alpha = alpha;
}

static void WTLogoSetHidden(UIButton *button, SEL selector, BOOL hidden) {
    WTOriginalLogoHidden(button, selector, hidden);
    if (WTIsLogoSlot(WTToolbarSlot(button))) WTUpdateLogoVisibility(button);
}

// Keep the last native alpha even when wxkb animates a suppressed item.
static char WTRegionAlphaKey, WTRegionPlateKey;
static void (*WTOriginalBarAlpha)(UIView *, SEL, CGFloat);
static void (*WTOriginalBarLayout)(UIView *, SEL);

static CGFloat WTRegionAlpha(UIView *view, CGFloat requested) {
    if (!objc_getAssociatedObject(view, &WTRegionAlphaKey)) return requested;
    objc_setAssociatedObject(view, &WTRegionAlphaKey, @(requested), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return 0;
}

static void WTBarAlpha(UIView *bar, SEL selector, CGFloat alpha) {
    WTOriginalBarAlpha(bar, selector, WTRegionAlpha(bar, alpha));
}

static void WTRegionSuppress(UIView *view, BOOL suppress, BOOL logo) {
    NSNumber *old = objc_getAssociatedObject(view, &WTRegionAlphaKey);
    if (suppress == (old != nil)) {
        if (suppress && view.alpha != 0) view.alpha = 0;
        return;
    }
    objc_setAssociatedObject(view, &WTRegionAlphaKey, suppress ? @(view.alpha) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat alpha = suppress ? 0 : old.doubleValue;
    if (logo && WTOriginalLogoAlpha) WTOriginalLogoAlpha((UIButton *)view, @selector(setAlpha:), alpha);
    else if (!logo && WTOriginalBarAlpha) WTOriginalBarAlpha(view, @selector(setAlpha:), alpha);
    else view.alpha = alpha;
}

static void WTLogoSetAlpha(UIButton *button, SEL selector, CGFloat alpha) {
    WTOriginalLogoAlpha(button, selector, WTRegionAlpha(button, alpha));
    if (WTIsLogoSlot(WTToolbarSlot(button))) WTUpdateLogoVisibility(button);
}

static void WTAttachLogoCaption(UIView *overlay, UIView *host, UIButton *button, UIView *main) {
    if (overlay.superview == host) return;
    UIView *formerHost = overlay.superview;
    if (formerHost && objc_getAssociatedObject(formerHost, &WTLogoHostOverlayKey) == overlay)
        objc_setAssociatedObject(formerHost, &WTLogoHostOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *previous = objc_getAssociatedObject(host, &WTLogoHostOverlayKey);
    if (previous != overlay) [previous removeFromSuperview];
    objc_setAssociatedObject(host, &WTLogoHostOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *anchor = main ?: button;
    while (anchor.superview && anchor.superview != host) anchor = anchor.superview;
    if (anchor.superview == host) [host insertSubview:overlay aboveSubview:anchor];
    else [host addSubview:overlay];
}

static UIImage *WTLogoGlyph(UIButton *source) {
    UIImage *custom = WTThemeImage(WTCurrent, @"brand");
    if (custom && ![WTCurrent[WTIconAssets][@"brand"][@"hidden"] boolValue]) return custom;
    if (!source) return nil;
    return objc_getAssociatedObject(source, &WTToolbarOriginalImagesKey)[@(UIControlStateNormal)] ?:
           objc_getAssociatedObject(source, &WTNativeLogoImageKey) ?: [source imageForState:UIControlStateNormal];
}

static void WTUpdateLogoCaption(UIButton *button, NSString *slot) {
    if (!WTOn() || WTLogoMode() == 3) {
        WTRemoveLogoCaption(button);
        return;
    }

    NSInteger mode = WTLogoMode();
    BOOL controlCenter = [slot isEqual:@"brandBack"];
    NSDictionary *style = WTCurrent[WTLogoKey];
    NSString *caption = (mode == 1 || mode == 2) && WTValidCaption(style[@"text"]) ? style[@"text"] : nil;
    if (!controlCenter) WTMainLogoButton = button;
    UIImage *glyph = mode != 1 ? WTLogoGlyph(controlCenter ? WTMainLogoButton : button) : nil;
    if (!caption.length && !glyph) {
        WTRemoveLogoCaption(button);
        return;
    }

    UIView *main = controlCenter ? nil : WTLogoAncestor(button, @"WBMainInputView");
    UIView *host = WTLogoAncestor(button, controlCenter ? @"WBControlCenterView" : @"WBRootInputView");
    UIView *overlay = objc_getAssociatedObject(button, &WTLogoOverlayKey);
    WTUpdateLogoVisibility(button);
    if (!host || CGRectIsEmpty(button.bounds) || button.hidden || button.alpha < 0.01) return;

    // The native panel animation reparents the Logo and temporarily clips its containers.
    // The caption stays in the outer keyboard view until the native animation is complete.
    BOOL transitioning = main && WTKeyboardViewFlag(main, NSSelectorFromString(@"animatingBottomPanel"));
    if (transitioning && overlay.superview == host && !CGRectIsEmpty(overlay.bounds)) return;

    CGRect anchor = [host convertRect:button.bounds fromView:button];
    CGFloat height = CGRectGetHeight(anchor);
    if (CGRectIsEmpty(anchor) || height < 12) return;
    CGFloat right = WTNextLogoControlX(main ?: host, host, button, objc_getAssociatedObject(main, &WTIdleRowKey), anchor, CGRectGetMaxX(host.bounds) - 5);
    CGFloat size = MIN(WTCaptionMetric(@"brand", @"textSize", 12), height / 1.2);
    UIFont *font = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    if (caption.length) font = WTThemeCaptionFont(WTCurrent, WTLogoKey, font);
    CGFloat stockSize = glyph ? MAX(glyph.size.width, glyph.size.height) : 0;
    CGFloat defaultSize = mode == 0 && stockSize >= 8 && stockSize <= height && !WTThemeImage(WTCurrent, @"brand") ? stockSize : 18;
    CGFloat iconSize = glyph ? MIN(height, WTCaptionMetric(@"brand", @"iconSize", defaultSize)) : 0;
    CGFloat column = glyph ? (caption.length ? MAX(iconSize, height) : iconSize) : 0;
    CGFloat gap = WTCaptionMetric(@"brand", @"gap", 4);
    CGFloat contentWidth = WTCaptionContentWidth(caption, font, glyph, column, gap);
    BOOL backdrop = caption.length && [style[@"background"] boolValue] && !WTHideToolbarBackground();
    CGFloat backdropWidth = backdrop ? WTCaptionMetric(@"logoText", @"backgroundWidth", 92) : 0;
    CGFloat minX = CGRectGetMinX(host.bounds);
    CGFloat maxX = MAX(CGRectGetMaxX(anchor), right);
    CGFloat width = MIN(MAX(contentWidth + 8, backdropWidth), maxX - minX);
    if (width < 12) return;

    CGFloat offsetX = WTCaptionMetric(@"brand", @"offsetX", 0);
    CGFloat offsetY = WTCaptionMetric(@"brand", @"offsetY", 0);
    CGFloat alignment = caption.length ? CGRectGetMinX(anchor) : CGRectGetMidX(anchor) - width / 2;
    CGFloat x = MIN(MAX(minX, alignment + offsetX), maxX - width);
    CGFloat inkHeight = MAX(iconSize, caption.length ? ceil(font.lineHeight) : 0);
    CGFloat paddingY = MAX(0, (height - inkHeight) / 2);
    CGFloat y = MIN(paddingY, MAX(-paddingY, offsetY));
    overlay = WTCaptionOverlay(button, &WTLogoOverlayKey);
    WTAttachLogoCaption(overlay, host, button, main);
    CGRect frame = CGRectMake(x + 4, CGRectGetMinY(anchor) + y, width - 8, height);
    if (!CGRectEqualToRect(overlay.frame, frame)) {
        overlay.frame = frame;
        if (objc_getAssociatedObject(main, &WTIdleRowKey)) [main setNeedsLayout];
    }
    BOOL dark = WTDark(button);
    UIColor *textColor = WTElementColor(WTCurrent, dark, @"brand", @"textTint") ?: WTTintForView(button) ?: UIColor.labelColor;
    UIColor *iconColor = (controlCenter ? nil : WTRegionColor(WTRegion(@"toolbar"), dark, @"Ink")) ?:
        WTElementColor(WTCurrent, dark, @"brand", @"tint");
    if (glyph && iconColor && (glyph != WTThemeImage(WTCurrent, @"brand") ||
                              [WTCurrent[WTIconAssets][@"brand"][@"hidden"] boolValue])) {
        glyph = WTTintedLogo(glyph, iconColor, dark);
        iconColor = nil;
    }
    WTDrawCaptionInColumn(overlay, caption, font, glyph, textColor, iconColor, iconSize, column, gap);
    CGFloat w = MIN(width, backdropWidth);
    CGFloat h = MIN(height, WTCaptionMetric(@"logoText", @"backgroundHeight", 30));
    CGFloat radius = WTCaptionMetric(@"logoText", @"radius", 10);
    UIColor *fill = WTElementColor(WTCurrent, dark, @"logoText", @"fill") ?: UIColor.tertiarySystemFillColor;
    WTRoundedBackdrop(overlay, &WTToolbarDiskKey, backdrop ? fill : nil, CGRectMake(-4, (height - h) / 2, w, h), radius);
    WTUpdateLogoVisibility(button);
    WTSetLogoHighlightHidden(button, YES);
}

static void WTLayoutLogo(UIButton *button, NSString *slot) {
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        WTUpdateLogoCaption(button, slot);
        [CATransaction commit];
    }];
}

static void WTBottomPanelAnimating(UIView *view, SEL selector, BOOL animating) {
    WTOriginalBottomPanelAnimating(view, selector, animating);
    if (view == WTInputRoot && [WTRegion(@"toolbar")[@"idle"] boolValue]) {
        if (animating) WTIdleRemoveRow(view);
        [view setNeedsLayout];
    }
    if (!animating) [WTObject(view, NSSelectorFromString(@"logoButton")) setNeedsLayout];
}

static BOOL WTLogoPointInside(UIButton *button, SEL selector, CGPoint point, UIEvent *event) {
    if (WTOriginalButtonPointInside(button, selector, point, event)) return YES;
    if (!WTLogoUsesCaption(button) || button.hidden || button.alpha < 0.01 || !button.enabled) return NO;
    UIView *overlay = objc_getAssociatedObject(button, &WTLogoOverlayKey);
    if (overlay.hidden || overlay.alpha < 0.01 || !overlay.window || overlay.window != button.window) return NO;
    return CGRectContainsPoint(CGRectInset(overlay.bounds, -4, 0), [overlay convertPoint:point fromView:button]);
}

static void WTIdleObserveControlCenter(UIView *center);
static void WTControlCenterLayout(UIView *view, SEL selector) {
    WTOriginalControlCenterLayout(view, selector);
    WTToolbarButton(WTObject(view, NSSelectorFromString(@"backButton")), @"brandBack");
    WTIdleObserveControlCenter(view);
}

static BOOL WTSameToolbarImage(UIImage *first, UIImage *second) {
    return first == second || (first.CGImage && first.CGImage == second.CGImage &&
                               first.scale == second.scale && first.imageOrientation == second.imageOrientation);
}

static void WTApplyLogoSuppression(UIButton *control, UIView *input) {
    BOOL candidateOnly = objc_getAssociatedObject(input, &WTIdleOwnsChromeKey) != nil;
    BOOL hideByTheme = input && [WTRegion(@"toolbar")[@"logoHidden"] boolValue] && !control.selected &&
        !WTKeyboardViewFlag(input, NSSelectorFromString(@"showingBottomPanel")) &&
        !WTKeyboardViewFlag(input, NSSelectorFromString(@"animatingBottomPanel")) &&
        !WTKeyboardViewFlag(input, NSSelectorFromString(@"showingCandidateExpandView"));
    WTRegionSuppress(control, candidateOnly || hideByTheme, YES);
    WTUpdateLogoVisibility(control); // The caption lives outside of WBTopBar.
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
    if (WTIsLogoSlot(slot)) {
        UIView *input = [slot isEqual:@"brand"] ? WTLogoAncestor(control, @"WBMainInputView") : nil;
        WTApplyLogoSuppression(control, input);
        WTLayoutLogo(control, slot);
        WTUpdateLogoVisibility(control);
    }
    const UIControlState states[] = { UIControlStateNormal, UIControlStateSelected,
                                    UIControlStateHighlighted, UIControlStateSelected | UIControlStateHighlighted };
    NSUInteger count = WTIsLogoSlot(slot) ? sizeof(states) / sizeof(states[0]) : 2;
    for (NSUInteger i = 0; i < count; i++) {
        UIControlState state = states[i];
        if (!WTToolbarState(slot, state)) continue;
        UIImage *current = [control imageForState:state];
        UIImage *oldReplacement = replacements[@(state)];
        BOOL wasReplaced = oldReplacement && WTSameToolbarImage(current, oldReplacement);
        UIImage *base = wasReplaced ? originals[@(state)] : current;
        UIImage *replacement = WTToolbarReplacement(control, slot, base, state);
        if ((wasReplaced && replacement != oldReplacement) ||
            (!wasReplaced && !WTSameToolbarImage(current, replacement ?: base)))
            WTApplyToolbarImage(control, @selector(setImage:forState:), base, state);
    }

    // Native code also sets these two states on some toolbar buttons.
    for (NSNumber *number in WTIsLogoSlot(slot) ? @[] : [originals.allKeys copy]) {
        UIControlState state = number.unsignedIntegerValue;
        if (!(state & UIControlStateHighlighted)) continue;
        UIImage *base = originals[number];
        UIImage *replacement = WTToolbarReplacement(control, slot, base, state);
        if (replacements[number] != replacement)
            WTApplyToolbarImage(control, @selector(setImage:forState:), base, state);
    }
    WTToolbarDisk(control, slot);
}

// Read-only, bounded observations for the app preview. Observe the real
// managed Logo overlay (not the original button rectangle) and actual toolbar
// image/plate/label. Do not inspect candidate words, pasteboard, or arbitrary UI.
NSString *WTPreviewToolbarObservedSlot(UIButton *button) {
    return [button isKindOfClass:UIButton.class] ? WTToolbarSlot(button) : nil;
}
static BOOL WTPreviewChromeVisibleView(UIView *view, UIView *outer) {
    if (!view.window || view.window!=outer.window || CGRectIsEmpty(view.bounds) || ![view isDescendantOfView:outer]) return NO;
    for (UIView *p=view;p && p!=outer;p=p.superview)
        if (p.hidden || p.alpha<.05 || p.layer.hidden || p.layer.opacity<.05) return NO;
    return YES;
}
static NSArray *WTPreviewChromeBox(CGRect rect, UIView *outer) {
    rect=CGRectIntersection(outer.bounds,rect);
    if (CGRectIsEmpty(rect) || CGRectIsEmpty(outer.bounds)) return nil;
    CGRect n=WTLayoutNormalize(rect,outer.bounds);
    CGFloat x=round(CGRectGetMinX(n)*10000)/10000,y=round(CGRectGetMinY(n)*10000)/10000;
    CGFloat right=round(CGRectGetMaxX(n)*10000)/10000,bottom=round(CGRectGetMaxY(n)*10000)/10000;
    return right>x && bottom>y ? WTKeyLayoutRectValues(CGRectMake(x,y,right-x,bottom-y)) : nil;
}
static NSArray *WTPreviewChromeRGBA(UIColor *color, UITraitCollection *trait) {
    CGFloat r,g,b,a;
    if (!color || ![[color resolvedColorWithTraitCollection:trait] getRed:&r green:&g blue:&b alpha:&a]) return nil;
    return @[@(round(r*255)/255),@(round(g*255)/255),@(round(b*255)/255),@(round(a*255)/255)];
}
static NSArray<NSString *> *WTPreviewKnownToolbarAssets(NSString *slot) {
    if ([slot isEqual:@"brand"]) return @[@"logo_white",@"logo_grey",@"logo_white_dark",@"logo_grey_dark"];
    if ([slot isEqual:@"voice"]) return @[@"icon_bar_voice_24",@"control_center_voice",@"icon_keybar_voice_switch"];
    if ([slot isEqual:@"clipboard"]) return @[@"icon_keybar_clipboard_24"];
    return @[@"icon_keybar_setup",@"icon_toolbar_more",@"icon_toolbar_logo",@"icon_toolbar_emotion_24",
        @"icon_keybar_option_sticker",@"icon_keybar_option_emoji",@"icon_toolbar_custom_sticker",
        @"icon_toolbar_delete",@"icon_toolbar_font",@"icon_toolbar_return",@"icon_toolbar_close"];
}
static BOOL WTPreviewSmallStaticImage(UIImage *image) {
    CGImageRef pixels=image.CGImage;
    return pixels && CGImageGetWidth(pixels)>0 && CGImageGetHeight(pixels)>0 &&
        CGImageGetWidth(pixels)<=192 && CGImageGetHeight(pixels)<=192;
}
// A real packed toolbar icon can be stored only if its source has exactly
// matched one of the extension's whitelisted static images. No unknown image
// (e.g. a clipboard thumbnail or personal sticker) is written to the catalog.
static NSString *WTPreviewKnownToolbarAsset(UIImage *base, NSString *slot, UITraitCollection *trait) {
    if (!WTPreviewSmallStaticImage(base)) return nil;
    static char matchedKey;
    NSDictionary *previous=objc_getAssociatedObject(base,&matchedKey);
    if ([previous[@"slot"] isEqual:slot]) return [previous[@"asset"] length]?previous[@"asset"]:nil;
    NSData *bytes=nil; NSString *match=nil;
    for (NSString *name in WTPreviewKnownToolbarAssets(slot)) {
        UIImage *stock=[UIImage imageNamed:name inBundle:NSBundle.mainBundle compatibleWithTraitCollection:trait];
        if (!WTPreviewSmallStaticImage(stock) || !CGSizeEqualToSize(stock.size,base.size)) continue;
        if (WTSameToolbarImage(base,stock)) { match=name; break; }
        // Compare in memory only, once per native UIImage. Unknown bytes never escape.
        if (!bytes) bytes=UIImagePNGRepresentation(base);
        if (bytes.length<=16*1024 && [bytes isEqual:UIImagePNGRepresentation(stock)]) { match=name; break; }
    }
    objc_setAssociatedObject(base,&matchedKey,@{@"slot":slot,@"asset":match ?: @""},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return match;
}
static NSData *WTPreviewMatchedToolbarPNG(UIImage *image, NSString *verifiedAsset) {
    if (!verifiedAsset.length || !WTPreviewSmallStaticImage(image)) return nil;
    static char rasterKey;
    id cached=objc_getAssociatedObject(image,&rasterKey);
    if (cached) return [cached isKindOfClass:NSData.class]?cached:nil;
    NSData *data=UIImagePNGRepresentation(image);
    if (!data.length || data.length>12*1024) data=nil;
    objc_setAssociatedObject(image,&rasterKey,data ?: NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return data;
}
static CGRect WTPreviewActualImageRect(UIImageView *view) {
    CGRect b=view.bounds; CGSize s=view.image.size;
    if (CGRectIsEmpty(b) || s.width<=0 || s.height<=0) return CGRectZero;
    if (view.contentMode==UIViewContentModeScaleAspectFit || view.contentMode==UIViewContentModeCenter) {
        CGFloat scale=view.contentMode==UIViewContentModeCenter ? 1 : MIN(b.size.width/s.width,b.size.height/s.height);
        CGSize d=CGSizeMake(s.width*scale,s.height*scale);
        // The toolbar uses aspect-fit or center, never enlarge a clipped glyph.
        if (d.width>b.size.width+.01 || d.height>b.size.height+.01) return b;
        return CGRectMake(CGRectGetMidX(b)-d.width/2,CGRectGetMidY(b)-d.height/2,d.width,d.height);
    }
    return b;
}
NSDictionary *WTPreviewToolbarObservedAppearance(UIButton *button, NSString *slot, UIView *outer) {
    if (![button isKindOfClass:UIButton.class] || !NSThread.isMainThread ||
        !WTPreviewChromeVisibleView(button,outer) || button.highlighted || button.selected) return nil;
    BOOL logo=[slot isEqual:@"brand"], dark=WTDark(button);
    UIView *overlay=logo ? objc_getAssociatedObject(button,&WTLogoOverlayKey) : nil;
    BOOL managed=WTPreviewChromeVisibleView(overlay,outer);
    UIImageView *icon=managed ? (id)[overlay viewWithTag:1] :
        button.currentImage ? button.imageView : nil;
    UILabel *caption=managed ? (id)[overlay viewWithTag:2] : nil;
    UIView *owner=managed?overlay:button;
    NSMutableDictionary *item=[@{@"version":@2,@"dark":@(dark),
        @"signature":WTPreviewToolbarSignature(WTCurrent ?: @{},slot,dark),
        @"managedLogo":@(managed),@"iconVisible":@NO,@"captionVisible":@NO,@"plateVisible":@NO} mutableCopy];
    NSArray *overlayFrame=managed ? WTPreviewChromeBox([overlay convertRect:overlay.bounds toView:outer],outer) : nil;
    if (overlayFrame) item[@"overlayFrame"]=overlayFrame;
    if ([icon isKindOfClass:UIImageView.class] && icon.image && WTPreviewChromeVisibleView(icon,outer)) {
        NSArray *frame=WTPreviewChromeBox([icon convertRect:WTPreviewActualImageRect(icon) toView:outer],outer);
        if (frame) {
            item[@"iconVisible"]=@YES; item[@"iconFrame"]=frame;
            // User-selected icon remains in the existing skin asset store; don't duplicate its image.
            UIImage *custom=WTOn()?WTThemeImage(WTCurrent,slot):nil;
            if (logo && ([WTCurrent[WTIconAssets][@"brand"][@"hidden"] boolValue] || WTLogoMode()==1)) custom=nil;
            item[@"customIcon"]=@(custom!=nil);
            UIImage *base=objc_getAssociatedObject(button,&WTToolbarOriginalImagesKey)[@(UIControlStateNormal)] ?:
                (logo?objc_getAssociatedObject(button,&WTNativeLogoImageKey):nil) ?: [button imageForState:UIControlStateNormal];
            NSString *name=WTPreviewKnownToolbarAsset(base,slot,button.traitCollection);
            if (name) {
                item[@"nativeAsset"]=name;
                if (!custom) {
                    UIImage *replacement=objc_getAssociatedObject(button,&WTToolbarReplacementsKey)[@(UIControlStateNormal)];
                    BOOL known=WTSameToolbarImage(icon.image,base);
                    if (!known && replacement && WTSameToolbarImage(icon.image,replacement)) {
                        // Revalidate with current native-only style; a prior
                        // custom image can linger during a settings transition.
                        UIImage *expected=WTToolbarReplacement(button,slot,base,UIControlStateNormal);
                        known=WTSameToolbarImage(icon.image,expected);
                    }
                    // A managed native Logo is tinted by our known two-tone function.
                    if (!known && logo && managed) {
                        UIColor *ink=WTRegionColor(WTRegion(@"toolbar"),dark,@"Ink") ?: WTElementColor(WTCurrent,dark,@"brand",@"tint");
                        if (ink) known=WTSameToolbarImage(icon.image,WTTintedLogo(base,ink,dark));
                    }
                    // A verified base does not authorize saving an unrelated current image.
                    NSData *raster=known?WTPreviewMatchedToolbarPNG(icon.image,name):nil;
                    if (raster) item[@"staticIconPNG"]=raster;
                }
            }
            BOOL templated=icon.image.renderingMode==UIImageRenderingModeAlwaysTemplate;
            item[@"template"]=@(templated);
            NSArray *tint=WTPreviewChromeRGBA(icon.tintColor,icon.traitCollection);
            if (tint) item[@"iconTint"]=tint;
        }
    }
    // Only the plugin's configured Logo caption: never record label text or
    // inspect any other native toolbar text. The app already owns this setting.
    NSString *configured=WTOn()?WTCurrent[WTLogoKey][@"text"]:nil;
    if (logo && [caption isKindOfClass:UILabel.class] && WTValidCaption(configured) &&
        [caption.text isEqual:configured] && WTPreviewChromeVisibleView(caption,outer)) {
        NSArray *frame=WTPreviewChromeBox([caption convertRect:caption.bounds toView:outer],outer);
        if (frame) {
            item[@"captionVisible"]=@YES; item[@"captionFrame"]=frame;
            if (caption.font.fontName.length) item[@"fontName"]=caption.font.fontName;
            item[@"fontSize"]=@(round(caption.font.pointSize*100)/100);
            NSArray *color=WTPreviewChromeRGBA(caption.textColor,caption.traitCollection);
            if (color) item[@"captionColor"]=color;
        }
    }
    CALayer *plate=objc_getAssociatedObject(owner,&WTToolbarDiskKey);
    if (!plate && !managed) plate=button.layer;
    if (plate && !plate.hidden && plate.opacity>.01 && plate.backgroundColor && CGColorGetAlpha(plate.backgroundColor)>.01) {
        NSArray *frame=WTPreviewChromeBox([plate convertRect:plate.bounds toLayer:outer.layer],outer);
        if (frame) {
            item[@"plateVisible"]=@YES; item[@"plateFrame"]=frame;
            item[@"plateRadius"]=@(round(plate.cornerRadius*100)/100);
            NSArray *color=WTPreviewChromeRGBA([UIColor colorWithCGColor:plate.backgroundColor],owner.traitCollection);
            if (color) item[@"plateColor"]=color;
        }
    }
    return [item copy];
}

static UIButton *WTLogoFactory(id factory, SEL selector) {
    UIButton *button = WTOriginalLogoFactory(factory, selector);
    if (button) {
        WTMainLogoButton = button;
        objc_setAssociatedObject(button, &WTNativeLogoImageKey, [button imageForState:UIControlStateNormal],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    WTToolbarButton(button, @"brand");
    return button;
}

static void WTToolbarAppearance(id bar, SEL selector) {
    WTOriginalToolbarAppearance(bar, selector);
    SEL voiceSelector = NSSelectorFromString(@"voiceInputButton");
    id voice = WTObject(bar, voiceSelector);
    if (![bar respondsToSelector:voiceSelector]) {
        // Build 759 removed the getter. Build 755 queried functions 41 then 1.
        SEL lookup = NSSelectorFromString(@"buttonWithFunc:");
        Method method = class_getInstanceMethod(object_getClass(bar), lookup);
        if (method && !strcmp(method_getTypeEncoding(method), "@24@0:8Q16")) {
            id (*button)(id, SEL, NSUInteger) = (void *)objc_msgSend;
            voice = button(bar, lookup, 41) ?: button(bar, lookup, 1);
        }
    }
    WTToolbarButton(voice, @"voice");
    WTToolbarButton(WTObject(bar, NSSelectorFromString(@"pasteboardStayButton")), @"clipboard");
    id items = WTObject(bar, NSSelectorFromString(@"funcButtons"));
    if ([items isKindOfClass:NSDictionary.class]) items = [items allValues];
    if ([items isKindOfClass:NSArray.class])
        for (id control in items) WTToolbarButton(control, nil);
}


static void WTBarLayout(UIView *bar, SEL selector) {
    WTOriginalBarLayout(bar, selector);
    // WBTopBar also hosts candidates. Never suppress it or resize its children.
    NSDictionary *spec = WTRegion(@"toolbar");
    UIView *owner = spec.count ? WTLogoAncestor(bar, @"WBMainInputView") : nil;
    if (!owner) spec = nil;
    BOOL hidden = WTIdleHidesToolbar(objc_getAssociatedObject(owner, &WTIdleOwnsChromeKey) != nil,
                                    [spec[@"hidden"] boolValue]);
    WTRegionSuppress(bar, hidden, NO);
    UIColor *fill = nil;
    if (!hidden && !WTHideToolbarBackground() && spec.count) {
        fill = WTRegionColor(spec, WTDark(bar), @"Fill");
        if (!fill && (spec[@"height"] || spec[@"radius"] || spec[@"inset"]))
            fill = [UIColor.tertiarySystemFillColor resolvedColorWithTraitCollection:bar.traitCollection];
    }
    WTRoundedBackdrop(bar, &WTRegionPlateKey, fill, WTRegionRect(bar.bounds, spec, NO), [(spec[@"radius"] ?: @14) doubleValue]);
}

static void WTUpdatePanelColor(UIView *view) {
    UIColor *background = WTOn() ? WTThemeColor(WTCurrent, WTDark(view), @"background") : nil;
    NSDictionary *surface = WTOn() ? WTCurrent[WTSkinSurfaces][WTDark(view) ? @"dark.background" : @"light.background"] : nil;
    NSDictionary *spec = WTRegion(@"panel");
    CGRect frame = WTRegionRect(view.bounds, spec, YES);
    CGFloat radius = [(spec[@"radius"] ?: @24) doubleValue];
    if ((surface || spec.count) && !background) background = UIColor.clearColor;
    WTRoundedBackdrop(view, &WTPanelColorLayerKey, background, frame, radius);
    CALayer *layer = objc_getAssociatedObject(view, &WTPanelColorLayerKey);
    WTUpdateSkinSurface(layer, surface, layer.bounds, layer.cornerRadius, nil);
    CALayer *effect = WTUpdateGlass(view, WTOn() ? [WTCurrent[WTSkinGlass][@"panel"] integerValue] : 0, frame, radius, layer);
    NSDictionary *material = WTOn() ? WTCurrent[WTSkinMaterials][WTDark(view) ? @"dark.background" : @"light.background"] : nil;
    WTUpdateSkinMaterial(view.layer, material, frame, radius, effect ?: layer);
    NSDictionary *ambient = WTAmbientSession && !WTLayoutEditing && WTOn() && view.window && view == WTInputRoot ?
        WTCurrent[WTSkinAmbient][WTDark(view) ? @"dark" : @"light"] : nil;
    WTUpdateAmbient(view.layer, ambient, frame, radius, effect ?: layer);
    WTRegionBorder(view.layer, spec, WTDark(view), frame, radius, effect ?: layer);
}

static BOOL WTKeyboardViewFlag(id view, SEL selector) {
    Method method = view ? class_getInstanceMethod(object_getClass(view), selector) : NULL;
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char type[8] = {0};
    method_getReturnType(method, type, sizeof(type));
    return (type[0] == 'B' || type[0] == 'c') && ((BOOL (*)(id, SEL))objc_msgSend)(view, selector);
}

static void (*WTOriginalDocumentChange)(id, SEL);
static void (*WTOriginalTextChange)(id, SEL, id);
static BOOL WTReadReturnState(void) {
    // Inspect only UIKeyInput.hasText. Never retrieve or persist document contents.
    BOOL present = NO;
    if (WTOn() && [WTCurrent[WTSkinRegions][@"return"][@"enabled"] boolValue] &&
        [WTKeyboardController isKindOfClass:UIInputViewController.class]) {
        id<UITextDocumentProxy> proxy = ((UIInputViewController *)WTKeyboardController).textDocumentProxy;
        present = proxy.hasText;
    }
    BOOL changed = WTDocumentHasText != present;
    WTDocumentHasText = present;
    return changed;
}

static void WTRefreshReturnKeys(UIView *view) {
    if ([view isKindOfClass:WTReturnKeyClass] ||
        ([view isKindOfClass:WTKeyboardKeyClass] && [WTFunctionSlot(view) isEqual:@"return"])) {
        SEL update = NSSelectorFromString(@"setNeedsUpdateBackgroundColor");
        if ([view respondsToSelector:update]) ((void (*)(id, SEL))objc_msgSend)(view, update);
        SEL tint = NSSelectorFromString(@"updateTintColor");
        if ([view respondsToSelector:tint]) ((void (*)(id, SEL))objc_msgSend)(view, tint);
        [view setNeedsLayout];
        return;
    }
    for (UIView *child in view.subviews) WTRefreshReturnKeys(child);
}

static void WTCheckReturnState(void) {
    if (WTReadReturnState() && WTInputRoot) {
        if ([WTRegion(@"return")[@"enabled"] boolValue]) WTRefreshReturnKeys(WTInputRoot);
    }
}

static void WTDocumentChange(id input, SEL selector) {
    WTOriginalDocumentChange(input, selector);
    WTCheckReturnState();
}

static void WTTextChange(id controller, SEL selector, id document) {
    WTOriginalTextChange(controller, selector, document);
    WTCheckReturnState();
}

// The host owns the entire pending composition line, including its attributed
// text, compression and selected ranges in both collapsed and expanded mode.
static char WTCompactKey;
static void (*WTOriginalTopLayout)(UIView *, SEL);

// These selectors belong to the WeType view hosting, not UIKit's document proxy.
// hasText does not include uncommitted pinyin. Do not inspect or log document contents.
static id WTIdleHost(UIView *bar) {
    if (!bar) return nil;
    SEL hosting = NSSelectorFromString(@"hosting");
    id host = WTObject(WTObject(bar, NSSelectorFromString(@"context")), hosting);
    return host ?: WTObject(WTObject(WTKeyboardController, NSSelectorFromString(@"inputViewContext")), hosting);
}

static NSInteger WTIdlePanel(id host) {
    SEL sel = NSSelectorFromString(@"currentPanelType");
    Method m = class_getInstanceMethod(object_getClass(host), sel);
    return m && !strcmp(method_getTypeEncoding(m), "q16@0:8") ?
        ((NSInteger (*)(id,SEL))objc_msgSend)(host,sel) : NSNotFound;
}

static BOOL WTIdleHasWords(id owner, NSString *getter) {
    id words = WTObject(owner, NSSelectorFromString(getter));
    return [words respondsToSelector:@selector(count)] && [words count] != 0;
}

static BOOL WTIdleHeaderAvailable(UIView *input, UIView *bar) {
    if (![bar isKindOfClass:UIView.class] || !bar.window || bar.hidden || bar.alpha < .05 || WTLayoutEditing ||
        WTKeyboardViewFlag(input, NSSelectorFromString(@"showingBottomPanel")) ||
        WTKeyboardViewFlag(input, NSSelectorFromString(@"animatingBottomPanel")) ||
        WTKeyboardViewFlag(input, NSSelectorFromString(@"showingCandidateExpandView"))) return NO;
    UIView *tips = WTObject(bar, NSSelectorFromString(@"tipsButton"));
    return !WTKeyboardViewFlag(bar, NSSelectorFromString(@"hasOverlayLogoContent")) &&
        !WTKeyboardViewFlag(bar, NSSelectorFromString(@"isCorrectionNoticeViewVisible")) &&
        !([tips isKindOfClass:UIView.class] && tips.window && !tips.hidden && tips.alpha > .05 &&
          WTKeyboardViewFlag(bar, NSSelectorFromString(@"hasTips")));
}

// Called only after the native header/notice/panel availability checks above.
static BOOL WTHeaderIsFree(UIView *input, UIView *bar, id host) {
    (void)input;
    SEL pendingSel = NSSelectorFromString(@"hasPendingInput");
    Method pendingMethod = class_getInstanceMethod(object_getClass(host), pendingSel);
    if (!pendingMethod || strcmp(method_getTypeEncoding(pendingMethod), "B16@0:8")) return NO;
    BOOL nativeEmpty = WTKeyboardViewFlag(bar, NSSelectorFromString(@"currentTopBarEmpty"));
    BOOL pending = ((BOOL (*)(id,SEL))objc_msgSend)(host,pendingSel);
    if (!nativeEmpty || pending || objc_getAssociatedObject(bar, &WTIdlePendingKey)) return NO;
    UIView *pendingView = WTObject(bar, NSSelectorFromString(@"pendingInputView"));
    if ([pendingView isKindOfClass:UIView.class] && pendingView.window && !pendingView.hidden && pendingView.alpha > .01) {
        id pendingModel = WTObject(pendingView, NSSelectorFromString(@"pendingInput"));
        NSString *plain = WTObject(pendingModel, NSSelectorFromString(@"fullPlain"));
        UILabel *label = WTObject(pendingView, NSSelectorFromString(@"label"));
        if (([plain isKindOfClass:NSString.class] && plain.length) ||
            ([label isKindOfClass:UILabel.class] && label.text.length)) return NO;
    }
    // currentCandidateView may be the business/predictive list rather than candidateWords' backing list.
    id candidate = WTObject(bar, NSSelectorFromString(@"currentCandidateView"));
    BOOL words = WTIdleHasWords(bar, @"candidateWords") || WTIdleHasWords(candidate, @"candidateWords");
    return WTIdleNativeFree(nativeEmpty, pending, words, 0);
}

static BOOL WTNativeCandidateVisible(UIView *bar) {
    UIView *candidate = WTObject(bar, NSSelectorFromString(@"currentCandidateView"));
    if (![candidate isKindOfClass:UIView.class] || !candidate.window || ![candidate isDescendantOfView:bar] ||
        CGRectIsEmpty(candidate.bounds)) return NO;
    for (UIView *v = candidate; v && v != bar; v = v.superview)
        if (v.hidden || v.alpha < .05) return NO;
    return WTIdleHasWords(candidate, @"candidateWords") || WTIdleHasWords(bar, @"candidateWords");
}

static void WTIdleRefreshTools(UIView *bar, BOOL owned) {
    BOOL hide = WTIdleHidesToolbar(owned, [WTRegion(@"toolbar")[@"hidden"] boolValue]);
    UIView *tools = WTObject(bar, NSSelectorFromString(@"toolBar"));
    // WeType can reparent this toolbar into its expanded control center.
    if ([tools isKindOfClass:WTFunctionToolbarClass])
        WTRegionSuppress(tools, hide && [tools isDescendantOfView:bar], NO);
    for (UIView *child in bar.subviews) {
        if ([child isKindOfClass:WTFunctionToolbarClass]) WTRegionSuppress(child, hide, NO);
        else if (child == tools) for (UIView *nested in child.subviews)
            if ([nested isKindOfClass:WTFunctionToolbarClass]) WTRegionSuppress(nested, hide, NO);
    }
}

static void WTIdleSetChrome(UIView *input, UIView *bar, BOOL owned, BOOL panelReturned) {
    if (!input) return;
    BOOL wasOwned = objc_getAssociatedObject(input, &WTIdleOwnsChromeKey) != nil;
    if (!WTIdleNeedsChromeSync(wasOwned, owned, panelReturned)) return;
    if (wasOwned != owned)
        objc_setAssociatedObject(input, &WTIdleOwnsChromeKey, owned ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIButton *logo = WTObject(input, NSSelectorFromString(@"logoButton"));
    if ([logo isKindOfClass:NSClassFromString(@"WBButton")]) WTApplyLogoSuppression(logo, input);
    WTIdleRefreshTools(bar, owned);
}

static void WTIdleDetachRow(UIView *input) {
    UIView *row = objc_getAssociatedObject(input, &WTIdleRowKey);
    if (!row) return;
    objc_setAssociatedObject(input, &WTIdleRowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    row.userInteractionEnabled = NO;
    row.hidden = YES; // Keep renderer state for a later idle transition within this keyboard session.
}

static void WTIdleRemoveRow(UIView *input) {
    WTIdleDetachRow(input);
    WTIdleSetChrome(input, WTObject(input, NSSelectorFromString(@"topBar")), NO, NO);
}
static void WTIdleReleaseCachedRow(UIView *input) {
    WTIdleRemoveRow(input);
    UIView *row = objc_getAssociatedObject(input,&WTIdleCachedRowKey);
    [row removeFromSuperview];
    objc_setAssociatedObject(input,&WTIdleCachedRowKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static WTIdleMode WTIdleCurrentMode(UIView *bar, id host, BOOL available, BOOL nativeFree) {
    if (![WTRegion(@"toolbar")[@"idle"] boolValue] || !available) return WTIdleHostHeader;
    NSInteger panel = WTIdlePanel(host);
    BOOL native = !nativeFree && WTNativeCandidateVisible(bar);
    return WTIdleResolve(1, panel, available, native, nativeFree);
}

static void WTIdleNativeChanged(UIView *bar) {
    UIView *input = WTInputRoot;
    if (!input || !bar || ![WTRegion(@"toolbar")[@"idle"] boolValue] ||
        bar != WTObject(input, NSSelectorFromString(@"topBar"))) return;
    // Observe the real candidate view; never seed it with fabricated IME IDs or force its state.
    id host = WTIdleHost(bar);
    BOOL available = WTIdleHeaderAvailable(input, bar);
    BOOL nativeFree = available && WTHeaderIsFree(input, bar, host);
    WTIdleMode mode = WTIdleCurrentMode(bar,host,available,nativeFree);
    UIView *row = objc_getAssociatedObject(input, &WTIdleRowKey);
    if (mode != WTIdleStarterCandidates) {
        if (row) WTIdleDetachRow(input);
        WTIdleSetChrome(input,bar,mode == WTIdleNativeCandidates,NO);
    } else if (!row) {
        [input setNeedsLayout];
    }
}

static void (*WTOriginalTopPending)(UIView *,SEL,id);
static void WTTopPending(UIView *bar, SEL selector, id model) {
    // setPendingInput: also runs when WeType composes inline and does not create a pending-input view.
    NSDictionary *toolbar = WTRegion(@"toolbar");
    BOOL idle = [toolbar[@"idle"] boolValue];
    BOOL compact = [toolbar[@"compact"] doubleValue] > 0 && [toolbar[@"hidden"] boolValue] &&
                   [toolbar[@"logoHidden"] boolValue] && !WTTopGapHasConfiguredCap();
    BOOL enabled = idle || compact;
    NSString *text = enabled ? WTObject(model, NSSelectorFromString(@"fullPlain")) : nil;
    if (![text isKindOfClass:NSString.class] || !text.length)
        text = enabled ? WTObject(model, NSSelectorFromString(@"plain")) : nil;
    BOOL pending = [text isKindOfClass:NSString.class] && text.length;
    if (pending != (objc_getAssociatedObject(bar, &WTIdlePendingKey) != nil))
        objc_setAssociatedObject(bar, &WTIdlePendingKey, pending ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (pending && bar == WTObject(WTInputRoot, NSSelectorFromString(@"topBar")))
        WTIdleDetachRow(WTInputRoot);
    WTOriginalTopPending(bar,selector,model);
    if (idle) WTIdleNativeChanged(bar);
    if (compact && bar == WTObject(WTInputRoot, NSSelectorFromString(@"topBar"))) [WTInputRoot setNeedsLayout];
}

static void (*WTOriginalTopState)(UIView *,SEL);
static void WTTopState(UIView *bar, SEL selector) {
    WTOriginalTopState(bar,selector);
    WTIdleNativeChanged(bar);
}

static void (*WTOriginalTopWords)(UIView *,SEL,id,NSUInteger);
static void WTTopWords(UIView *bar, SEL selector, id words, NSUInteger focus) {
    if (objc_getAssociatedObject(WTInputRoot, &WTIdleRowKey) && [words respondsToSelector:@selector(count)] &&
        [words count] && bar == WTObject(WTInputRoot, NSSelectorFromString(@"topBar"))) WTIdleDetachRow(WTInputRoot);
    WTOriginalTopWords(bar,selector,words,focus);
    WTIdleNativeChanged(bar);
}

static BOOL WTIdleHostVersionKnown(void) {
    static BOOL known = NO; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *build = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleVersion"];
        known = [build isEqual:@"755"] || [build isEqual:@"759"];
    });
    return known;
}

static BOOL WTIdleMethod(Class c, NSString *name, const char *encoding) {
    Method m = class_getInstanceMethod(c, NSSelectorFromString(name));
    return m && !strcmp(method_getTypeEncoding(m), encoding);
}

static CGRect WTIdleRowFrame(UIView *input, UIView *bar, UIView *board) {
    if (!bar || ![bar isDescendantOfView:input]) return CGRectZero;
    CGRect bounds = bar.bounds;
    CGRect header = CGRectIntersection(input.bounds, [bar convertRect:bounds toView:input]);
    if (CGRectIsNull(header) || CGRectIsEmpty(header)) return CGRectZero;
    UIView *native = WTObject(bar, NSSelectorFromString(@"currentCandidateView"));
    // This getter does not construct a view. Even when the original candidate row is hidden,
    // WBTopBar lays out its frame. Read geometry only, never borrow its model/delegate.
    if ([native isKindOfClass:WTCandidateViewClass] && [native isDescendantOfView:bar] &&
        !CGRectIsEmpty(native.bounds)) {
        CGRect rect = CGRectIntersection(header, [native convertRect:native.bounds toView:input]);
        if (!CGRectIsNull(rect) && CGRectGetWidth(rect) >= CGRectGetWidth(header)*.8 &&
            CGRectGetHeight(rect) >= 24) header = rect;
    } else {
        // Verified 755/759 WBTopBar::layoutSubviews candidate frame for the empty/no-pending band:
        // (0,max(11,keyboardContentTopInView(self)-2),bounds.width,bounds.height-y).
        id host = WTIdleHost(bar);
        if (WTIdleHostVersionKnown() &&
            WTIdleMethod(object_getClass(host),@"keyboardContentTopInView:","d24@0:8@16")) {
            CGFloat top = ((CGFloat (*)(id,SEL,id))objc_msgSend)(host,NSSelectorFromString(@"keyboardContentTopInView:"),bar);
            CGFloat y = WTIdleNativeTop(CGRectGetHeight(bounds),top);
            if (y > 0) {
                CGRect rect = CGRectMake(CGRectGetMinX(bounds),CGRectGetMinY(bounds)+y,CGRectGetWidth(bounds),CGRectGetHeight(bounds)-y);
                header = CGRectIntersection(input.bounds,[bar convertRect:rect toView:input]);
            }
        }
    }
    if (board.window && [board isDescendantOfView:input]) {
        CGRect keys = CGRectIntersection(input.bounds,[board convertRect:board.bounds toView:input]);
        if (!CGRectIsNull(keys)) {
            CGFloat limit = CGRectGetMinY(keys);
            if (limit > CGRectGetMinY(header)) header.size.height = MIN(header.size.height, limit - CGRectGetMinY(header));
        }
    }
    return CGRectIsNull(header) ? CGRectZero : header;
}

static void WTIdleSelectionFeedback(id host) {
    // Native didSelectCandidateWord:source:index:isFirstScreen: calls this with type 0.
    // The host reads the current option mask (including both disabled); do not call the generator directly.
    SEL sel = NSSelectorFromString(@"impactFeedback:");
    Method m = class_getInstanceMethod(object_getClass(host),sel);
    if (m && !strcmp(method_getTypeEncoding(m), "v24@0:8Q16"))
        ((void (*)(id,SEL,NSUInteger))objc_msgSend)(host,sel,0);
}

// A drag beginning on a word button must cancel that touch and remain a scroll,
// never insert a word. UIScrollView's default may decline cancellation for UIControl.
@interface WTIdleScrollView : UIScrollView
@end
@implementation WTIdleScrollView
- (BOOL)touchesShouldCancelInContentView:(UIView *)view {
    return [view isKindOfClass:UIControl.class] || [super touchesShouldCancelInContentView:view];
}
@end

@interface WTIdleStrip : UIView <UIGestureRecognizerDelegate> {
@public
    int _selecting;
}
@property(nonatomic,weak) UIView *input;
@property(nonatomic,strong) UIView *nativeRender;
@property(nonatomic) BOOL attemptedNative;
@property(nonatomic,strong) UIScrollView *scroller;
@property(nonatomic,strong) UIStackView *words;
@property(nonatomic,strong) NSArray<UIButton *> *wordButtons;
@property(nonatomic,strong) UIButton *toolsButton;
@property(nonatomic,strong) UIImageView *toolsGlyph;
@property(nonatomic,strong) UIPanGestureRecognizer *shortcutSwipe;
@property(nonatomic) CGFloat toolsSize;
@property(nonatomic) CGPoint toolsOffset;
@property(nonatomic,strong) UIColor *lastInk;
@property(nonatomic,weak) NSDictionary *styledSettings;
@property(nonatomic) UIUserInterfaceStyle styledStyle;
@property(nonatomic) CGFloat headerHeight;

@end

static void WTIdleSelectWord(UIView *input, WTIdleStrip *row, NSString *word);
static void WTIdleOpenTools(WTIdleStrip *row, BOOL clipboard);
static void WTIdleDispatchShortcut(WTIdleStrip *row, NSString *action);

@implementation WTIdleStrip
// WBCandidateView delegate (same selectors/arguments as WBTopBar in 755 and 759).
// All fixed words are local display-only models; no engine ID, learning or report calls.
- (void)candidateView:(UIView *)view didSelectCandidate:(id)candidate atIndex:(NSInteger)index isFirstScreen:(BOOL)first {
    (void)first;
    NSArray<NSString *> *words = WTStarterWords();
    if (view != self.nativeRender || !WTIdleRenderedIndex(index,words.count,1)) return;
    NSString *word = WTObject(candidate, NSSelectorFromString(@"word"));
    if (WTIdleRenderedIndex(index,words.count,[word isKindOfClass:NSString.class] && [word isEqual:words[(NSUInteger)index]]))
        WTIdleSelectWord(self.input,self,word);
}
- (void)candidateView:(__unused UIView *)v touchBeginAtCandidate:(__unused id)c atIndex:(__unused NSInteger)i isFirstScreen:(__unused BOOL)f {}
- (void)candidateView:(__unused UIView *)v requireMoreCandidate:(__unused id)c {}
- (void)candidateView:(__unused UIView *)v scrollViewDidScroll:(__unused id)s {}
- (void)candidateView:(__unused UIView *)v willResetContentOffset:(__unused CGPoint)p {}
- (BOOL)candidateView:(__unused UIView *)v didLongPressCandidate:(__unused id)c atIndex:(__unused NSInteger)i isFirstScreen:(__unused BOOL)f sourceRect:(__unused CGRect)r { return NO; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.clipsToBounds = YES;
        _scroller = [WTIdleScrollView new];
        _scroller.showsHorizontalScrollIndicator = NO;
        _scroller.delaysContentTouches = NO;
        _scroller.canCancelContentTouches = YES;
        _scroller.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        _words = [UIStackView new];
        _words.distribution = UIStackViewDistributionFillEqually;
        [_scroller addSubview:_words]; [self addSubview:_scroller];
        _toolsButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _toolsGlyph = [UIImageView new];
        _toolsGlyph.userInteractionEnabled = NO;
        _toolsGlyph.contentMode = UIViewContentModeScaleAspectFit;
        [_toolsButton addSubview:_toolsGlyph];
        _toolsButton.accessibilityLabel = @"展开全部工具";
        _toolsButton.accessibilityHint = @"长按打开剪贴板";
        [_toolsButton addTarget:self action:@selector(openTools) forControlEvents:UIControlEventTouchUpInside];
        UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self
            action:@selector(openClipboard:)];
        hold.minimumPressDuration = .42;
        hold.cancelsTouchesInView = YES;
        [_toolsButton addGestureRecognizer:hold];
        // A pan belongs only to the button, not to the candidate renderer.
        _shortcutSwipe = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(swipeShortcut:)];
        _shortcutSwipe.maximumNumberOfTouches = 1;
        _shortcutSwipe.cancelsTouchesInView = YES;
        _shortcutSwipe.delaysTouchesEnded = YES;
        _shortcutSwipe.delegate = self;
        [_toolsButton addGestureRecognizer:_shortcutSwipe];
        [self addSubview:_toolsButton];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds), h = MIN(CGRectGetHeight(self.bounds),self.headerHeight);
    CGFloat available = WTIdleCandidateWidth(WTIdleStarterCandidates,w,44,!self.toolsButton.hidden);
    self.toolsButton.frame = CGRectMake(available,0,w-available,h);
    CGFloat side = MIN(self.toolsSize, MIN(w-available,h));
    CGFloat lift = WTIdleWordLift(self.nativeRender != nil, 1);
    self.toolsGlyph.frame = CGRectMake(WTIdleGlyphOrigin(w-available, side, self.toolsOffset.x),
                                      WTIdleGlyphOrigin(h, side, self.toolsOffset.y-lift), side, side);
    if (self.nativeRender) self.nativeRender.frame = CGRectMake(0,0,available,h);
    self.scroller.frame = CGRectMake(0,0,available,h);
    UIButton *first = self.words.arrangedSubviews.firstObject;
    CGFloat minWidth = MAX(32,ceil(first.titleLabel.font.pointSize)+12);
    CGFloat content = WTIdleScrollContentWidth(available,self.words.arrangedSubviews.count,minWidth);
    self.words.frame = CGRectMake(0,0,content,h);
    self.scroller.contentSize = CGSizeMake(content,h);
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (gesture != self.shortcutSwipe) return YES;
    CGPoint motion = [self.shortcutSwipe translationInView:self];
    if (motion.x == 0 && motion.y == 0) motion = [self.shortcutSwipe velocityInView:self];
    return WTIdleShortcutDown(motion.x, motion.y, 0);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    // Give a button-originating downward pan priority over the known host
    // control-center pan. Candidate touches never reach this recognizer.
    UIView *root = WTLogoAncestor(self, @"WBRootInputView");
    return gesture == self.shortcutSwipe && root && other.view == root &&
        [other isKindOfClass:UIPanGestureRecognizer.class];
}
- (void)openTools { WTIdleDispatchShortcut(self, WTIdleShortcutAction(WTCurrent, NO)); }
- (void)swipeShortcut:(UIPanGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateEnded) return;
    CGPoint motion = [gesture translationInView:self];
    if (WTIdleShortcutDown(motion.x, motion.y, 20)) WTIdleDispatchShortcut(self, WTIdleShortcutAction(WTCurrent, YES));
}
- (void)openClipboard:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) WTIdleOpenTools(self, YES);
}
@end

static NSNumber *WTCandidateSize(void);
static void WTCandidateRefresh(UIView *view);
static void WTUpdateIdleHeader(UIView *input);

// Only this local renderer subclass overrides exposure and long-press. The owner
// WBTopBar's ordinary candidate view is not modified or fed any of our local models.
static void WTStarterNoExposure(__unused id self, __unused SEL sel, __unused id arrange,
                                __unused id item, __unused id cell, __unused NSUInteger index) {}
static BOOL WTStarterNoLongPress(__unused id self, __unused SEL sel, __unused id recognizer) { return NO; }
static Class WTIdleNativeRendererClass(void) {
    static Class renderer; static dispatch_once_t once;
    if (!WTIdleHostVersionKnown()) return Nil;
    dispatch_once(&once, ^{
        Class base = WTCandidateViewClass;
        Class word = NSClassFromString(@"KBIMECandidateWord");
        if (!WTIdleMethod(base, @"initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16") ||
            !WTIdleMethod(base, @"setDelegate:", "v24@0:8@16") ||
            !WTIdleMethod(base, @"setActive:", "v20@0:8B16") ||
            !WTIdleMethod(base, @"setCanExpand:", "v20@0:8B16") ||
            !WTIdleMethod(base, @"setHidesRightButton:", "v20@0:8B16") ||
            !WTIdleMethod(base, @"hidesRightButton", "B16@0:8") ||
            !WTIdleMethod(base, @"expandButton", "@16@0:8") ||
            !WTIdleMethod(base, @"candidateWords", "@16@0:8") ||
            !WTIdleMethod(base, @"presentationTypeDidChange", "v16@0:8") ||
            !WTIdleMethod(base, @"setCandidateWords:focusedIndex:completion:", "v40@0:8@16Q24@?32") ||
            !WTIdleMethod(base, @"arrangeView:didFullShowArrangeItem:forCell:atIndex:", "v48@0:8@16@24@32Q40") ||
            !WTIdleMethod(base, @"gestureRecognizerShouldBegin:", "B24@0:8@16") ||
            !WTIdleMethod(word, @"initWithString:", "@24@0:8@16") ||
            !WTIdleMethod(word, @"word", "@16@0:8")) return;
        Class c = objc_allocateClassPair(base,"WTStarterNativeCandidateRenderer",0);
        if (!c) return;
        BOOL added = class_addMethod(c,NSSelectorFromString(@"arrangeView:didFullShowArrangeItem:forCell:atIndex:"),
                                    (IMP)WTStarterNoExposure,"v48@0:8@16@24@32Q40");
        added = class_addMethod(c,NSSelectorFromString(@"gestureRecognizerShouldBegin:"),
                                (IMP)WTStarterNoLongPress,"B24@0:8@16") && added;
        if (!added) { objc_disposeClassPair(c); return; }
        objc_registerClassPair(c); renderer = c;
    });
    return renderer;
}

// This is a local view-model initializer (no engine IDs or session mutation).
@protocol WTIdleDisplayWord <NSObject>
- (instancetype)initWithString:(NSString *)word;
@end

static void WTIdleInstallNativeRenderer(WTIdleStrip *row, id host) {
    if (row.attemptedNative || row.nativeRender || !row.window) return;
    Class renderer = WTIdleNativeRendererClass();
    if (!renderer) { row.attemptedNative = YES; return; }
    if (![host isKindOfClass:NSClassFromString(@"WBRootViewManager")]) return;
    row.attemptedNative = YES;
    CGRect frame = CGRectMake(0,0,WTIdleCandidateWidth(WTIdleStarterCandidates,row.bounds.size.width,44,!row.toolsButton.hidden),row.headerHeight);
    UIView *view = [[renderer alloc] initWithFrame:frame];
    if (!view || ![view isKindOfClass:renderer]) return;
    view.hidden = YES;
    [row insertSubview:view belowSubview:row.toolsButton];
    // UIView's Hosting category obtains context through the responder chain. Refuse
    // to use this renderer without the same live keyboard host as the native row.
    if (WTObject(WTObject(view,NSSelectorFromString(@"context")),NSSelectorFromString(@"hosting")) != host) {
        [view removeFromSuperview]; return;
    }
    NSMutableArray *models = [NSMutableArray new];
    Class wordClass = NSClassFromString(@"KBIMECandidateWord");
    for (NSString *word in WTStarterWords()) {
        id<WTIdleDisplayWord> model = [(id<WTIdleDisplayWord>)[wordClass alloc] initWithString:word];
        if (!model || ![WTObject(model,NSSelectorFromString(@"word")) isEqual:word]) {
            [view removeFromSuperview]; return;
        }
        [models addObject:model];
    }
    UIButton *arrow = WTObject(view,NSSelectorFromString(@"expandButton"));
    if (![arrow isKindOfClass:UIButton.class]) { [view removeFromSuperview]; return; }

    row.nativeRender = view;
    // Only our private delegate receives synthetic word touches. Never call
    // WBTopBar didSelectCandidate or install models into WBRootViewManager.
    ((void (*)(id,SEL,id))objc_msgSend)(view,NSSelectorFromString(@"setDelegate:"),row);
    ((void (*)(id,SEL,BOOL))objc_msgSend)(view,NSSelectorFromString(@"setActive:"),YES);
    ((void (*)(id,SEL,BOOL))objc_msgSend)(view,NSSelectorFromString(@"setCanExpand:"),YES);
    // This native flag removes the entire action region, including its separator,
    // and layoutSubviews computes the arrange view from the full width (755/759).
    ((void (*)(id,SEL,BOOL))objc_msgSend)(view,NSSelectorFromString(@"setHidesRightButton:"),
                                        !WTIdleShowsRightAction(WTIdleStarterCandidates));
    ((void (*)(id,SEL))objc_msgSend)(view,NSSelectorFromString(@"presentationTypeDidChange"));
    ((void (*)(id,SEL,id,NSUInteger,id))objc_msgSend)(view,NSSelectorFromString(@"setCandidateWords:focusedIndex:completion:"),
                                                    models,NSNotFound,nil);
    [arrow removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
    arrow.hidden = YES;
    arrow.userInteractionEnabled = NO;
    arrow.enabled = NO;
    arrow.isAccessibilityElement = NO;
    arrow.accessibilityElementsHidden = YES;
    view.hidden = NO; [view setNeedsLayout]; [view layoutIfNeeded];
    id populated = WTObject(view,NSSelectorFromString(@"candidateWords"));
    if (![populated respondsToSelector:@selector(count)] || [populated count] != models.count ||
        !WTKeyboardViewFlag(view,NSSelectorFromString(@"hidesRightButton")) || !arrow.hidden || arrow.userInteractionEnabled) {
        // Unsupported state even with a compatible ABI: keep the old local row clickable.
        ((void (*)(id,SEL,id))objc_msgSend)(view,NSSelectorFromString(@"setDelegate:"),nil);
        [view removeFromSuperview]; row.nativeRender = nil; return;
    }
    row.scroller.hidden = YES;
    [row setNeedsLayout];
}


static BOOL WTIdleStillOwns(UIView *input, WTIdleStrip *row, UIView *bar, id host) {
    if (!input || !row.window || input != WTInputRoot || row != objc_getAssociatedObject(input, &WTIdleRowKey) ||
        !WTIdleHeaderAvailable(input,bar)) return NO;
    return WTIdleCurrentMode(bar,host,YES,WTHeaderIsFree(input,bar,host)) == WTIdleStarterCandidates;
}

// Read only real UI controls on the current host's default tool panel.
static UIView *WTIdleCenter(UIView *input) {
    UIView *root = WTLogoAncestor(input, @"WBRootInputView");
    if (!root || !WTIdleMethod(object_getClass(root), @"controlCenter", "@16@0:8")) return nil;
    UIView *center = WTObject(root, NSSelectorFromString(@"controlCenter"));
    return [center isKindOfClass:NSClassFromString(@"WBControlCenterView")] ? center : nil;
}

static UIView *WTIdleMenu(UIView *center) {
    if (!center.window || !WTIdleHostVersionKnown() ||
        !WTIdleMethod(object_getClass(center), @"mainContentView", "@16@0:8") ||
        !WTIdleMethod(object_getClass(center), @"contentView", "@16@0:8") ||
        !WTKeyboardViewFlag(center, NSSelectorFromString(@"showing"))) return nil;
    UIView *main = WTObject(center, NSSelectorFromString(@"mainContentView"));
    if (![main isKindOfClass:NSClassFromString(@"WBCCMainView")] ||
        main != WTObject(center, NSSelectorFromString(@"contentView")) ||
        main.window != center.window) return nil;
    // Never search a nested feature panel (clipboard, voice or user content).
    UIView *presented = WTIdleMethod(object_getClass(main), @"presentedView", "@16@0:8") ?
        WTObject(main, NSSelectorFromString(@"presentedView")) : nil;
    if ([presented isKindOfClass:UIView.class] && presented.window && !presented.hidden && presented.alpha >= .01) return nil;
    return main;
}

static BOOL WTIdleNativeControl(UIControl *control, UIView *main) {
    if (![control isKindOfClass:UIControl.class] || !control.enabled || !control.window ||
        control.window != main.window || ![control isDescendantOfView:main]) return NO;
    for (UIView *view = control; view; view = view.superview) {
        if (view.hidden || view.alpha < .01 || !view.userInteractionEnabled) return NO;
        if (view == main) break;
    }
    if (WTIdleMethod(object_getClass(control), @"dimmed", "B16@0:8") &&
        WTKeyboardViewFlag(control, NSSelectorFromString(@"dimmed"))) return NO;
    if (WTIdleMethod(object_getClass(control), @"editing", "B16@0:8") &&
        WTKeyboardViewFlag(control, NSSelectorFromString(@"editing"))) return NO;
    if (control.allControlEvents & UIControlEventTouchUpInside) return YES;
    return [control isKindOfClass:NSClassFromString(@"WBControlItem")] &&
        WTIdleMethod(object_getClass(control), @"action", "v16@0:8") &&
        WTIdleMethod(object_getClass(control), @"actionHandler", "@?16@0:8") &&
        WTObject(control, NSSelectorFromString(@"actionHandler")) != nil;
}

static NSString *WTIdleNativeTitle(UIControl *control) {
    id text = nil;
    if ([control isKindOfClass:NSClassFromString(@"WBControlItem")] &&
        WTIdleMethod(object_getClass(control), @"normalTitle", "@16@0:8"))
        text = WTObject(control, NSSelectorFromString(@"normalTitle"));
    if (![text isKindOfClass:NSString.class] && [control isKindOfClass:WTToolBarButtonClass])
        text = WTObject(control, NSSelectorFromString(@"desc"));
    if (![text isKindOfClass:NSString.class] || ![text length])
        text = [control isKindOfClass:UIButton.class] ? ((UIButton *)control).currentTitle : nil;
    if (![text isKindOfClass:NSString.class] || ![text length]) text = control.accessibilityLabel;
    if (![text isKindOfClass:NSString.class] || ![text length] || [text length] > 56 ||
        [text rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
    return text;
}

static void WTIdleFindNativeControls(UIView *view, UIView *main, NSMutableDictionary *actions,
                                    NSMutableDictionary *titles, NSMutableSet *handled, NSMutableSet *ambiguous, NSUInteger depth) {
    if (depth > 16 || actions.count >= 96 || view.hidden || view.alpha < .01) return;
    // Only the native command-item classes, never arbitrary text/UI controls.
    NSArray *registered = [view isKindOfClass:UIButton.class] ?
        [(UIButton *)view actionsForTarget:main forControlEvent:UIControlEventTouchUpInside] : nil;
    BOOL nativeSettings = [registered containsObject:@"handleSettingButton:"];
    BOOL nativeKeyboard = [registered containsObject:@"handleKeyboardTypeItem:"] ||
        [registered containsObject:@"handleInputTypeItem:"];
    if (([view isKindOfClass:NSClassFromString(@"WBControlItem")] ||
         [view isKindOfClass:WTToolBarButtonClass] || nativeSettings || nativeKeyboard) &&
        ![handled containsObject:view] && WTIdleNativeControl((UIControl *)view, main)) {
        UIControl *control = (UIControl *)view;
        NSString *title = WTIdleNativeTitle(control);
        NSString *action = nil;
        if (nativeSettings) { action = @"settings"; title = title ?: @"设置"; }
        else if ([view isKindOfClass:WTToolBarButtonClass]) action = WTToolbarSlot((UIButton *)view);
        else if (title.length) action = [@"control." stringByAppendingString:title];
        // Developer diagnostics are not ordinary shortcuts. No inferred
        // handlers, synthetic keyboard input or saved selectors are allowed.
        if (WTValidIdleShortcutAction(action) && title.length &&
            [title rangeOfString:@"debug" options:NSCaseInsensitiveSearch].location == NSNotFound &&
            [title rangeOfString:@"调试"].location == NSNotFound && ![ambiguous containsObject:action]) {
            if (actions[action] && actions[action] != control) {
                // Duplicate native titles/IDs need a real unambiguous live item.
                [actions removeObjectForKey:action];
                [titles removeObjectForKey:action];
                [ambiguous addObject:action];
            } else {
                actions[action] = control;
                titles[action] = title;
            }
        }
    }
    for (UIView *child in view.subviews) WTIdleFindNativeControls(child, main, actions, titles, handled, ambiguous, depth+1);
}

static NSDictionary<NSString *, UIControl *> *WTIdleNativeActions(UIView *main, NSDictionary **names) {
    NSMutableDictionary *actions = [NSMutableDictionary new], *titles = [NSMutableDictionary new];
    NSMutableSet *handled = [NSMutableSet new];
    for (NSArray *entry in WTIdleShortcutDefinitions()) {
        NSString *getter = entry[3]; // A compile-time allowlist, never a saved selector.
        if (!getter.length || !WTIdleMethod(object_getClass(main), getter, "@16@0:8")) continue;
        UIControl *control = WTObject(main, NSSelectorFromString(getter));
        if (!WTIdleNativeControl(control, main)) continue;
        actions[entry[0]] = control;
        titles[entry[0]] = WTIdleNativeTitle(control) ?: entry[1];
        [handled addObject:control];
    }
    WTIdleFindNativeControls(main, main, actions, titles, handled, [NSMutableSet new], 0);
    if (names) *names = [titles copy];
    return actions;
}

static void WTIdleObserveControlCenter(UIView *center) {
    if (!NSThread.isMainThread || ![WTRegion(@"toolbar")[@"idle"] boolValue]) return;
    UIView *menu = WTIdleMenu(center);
    if (!menu) return;
    static __weak UIView *lastMenu;
    static NSTimeInterval lastCheck;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (lastMenu == menu && now - lastCheck < .6) return;
    lastMenu = menu; lastCheck = now;
    NSDictionary *names = nil;
    WTIdleNativeActions(menu, &names);
    WTObserveIdleShortcutTools(names);
}

static BOOL WTIdleShowCenter(UIView *input, id host, BOOL animated) {
    // Same options as an ordinary Logo tap in 755/759.
    NSString *show = @"showControlCenterWithOptions:userInfo:animated:callback:";
    if (WTIdleMethod(object_getClass(host), show, "v44@0:8Q16@24B32@?36")) {
        ((void (*)(id,SEL,NSUInteger,id,BOOL,id))objc_msgSend)(host,NSSelectorFromString(show),0,nil,animated,nil);
        return YES;
    }
    if (WTIdleMethod(object_getClass(input), @"handleLogoButtonEvent:", "v24@0:8@16")) {
        id logo = WTObject(input, NSSelectorFromString(@"logoButton"));
        if (!logo) return NO;
        ((void (*)(id,SEL,id))objc_msgSend)(input,NSSelectorFromString(@"handleLogoButtonEvent:"),logo);
        return YES;
    }
    return NO;
}

// Leave the idle strip beneath native panels; dismissal restores candidates.
static void WTIdleOpenTools(WTIdleStrip *row, BOOL clipboard) {
    UIView *input = row.input;
    UIView *bar = WTObject(input, NSSelectorFromString(@"topBar"));
    id host = WTIdleHost(bar);
    if (row.toolsButton.hidden || !WTIdleStillOwns(input, row, bar, host) || !WTIdleHostVersionKnown() ||
        ![input isKindOfClass:NSClassFromString(@"WBMainInputView")] ||
        WTKeyboardViewFlag(host, NSSelectorFromString(@"isShowingControlCenter"))) return;
    if (clipboard && WTIdleMethod(object_getClass(input), @"showPasteboardListView:", "v20@0:8B16")) {
        // Existing native clipboard path. No clipboard contents are accessed.
        ((void (*)(id, SEL, BOOL))objc_msgSend)(input, NSSelectorFromString(@"showPasteboardListView:"), YES);
    } else if (WTIdleShowCenter(input, host, YES)) {
        __weak UIView *owner = input;
        // Capture only menu labels after the ordinary opening animation.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 700 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            UIView *current = owner;
            if (current && current == WTInputRoot) WTIdleObserveControlCenter(WTIdleCenter(current));
        });
    }
}

static void WTIdleDispatchShortcut(WTIdleStrip *row, NSString *action) {
    if (!NSThread.isMainThread || !WTIdleHostVersionKnown() || !WTValidIdleShortcutAction(action) ||
        [action isEqual:@"none"] || row.toolsButton.hidden) return;
    UIView *input = row.input, *bar = WTObject(input, NSSelectorFromString(@"topBar"));
    id host = WTIdleHost(bar);
    if (!input.window || input != WTInputRoot || row.window != input.window ||
        ![input isKindOfClass:NSClassFromString(@"WBMainInputView")]) return;
    BOOL showing = WTKeyboardViewFlag(host, NSSelectorFromString(@"isShowingControlCenter"));
    if (showing) {
        if ([action isEqual:@"toggle"] || [action isEqual:@"close"]) {
            UIView *center = WTIdleCenter(input);
            UIControl *back = WTObject(center, NSSelectorFromString(@"backButton"));
            // The native back button retains all normal confirmation logic.
            if (WTIdleNativeControl(back, center))
                [back sendActionsForControlEvents:UIControlEventTouchUpInside];
        }
        return;
    }
    if ([action isEqual:@"close"] || !WTIdleStillOwns(input, row, bar, host)) return;
    if ([action isEqual:@"open"] || [action isEqual:@"toggle"] || [action isEqual:@"clipboard"]) {
        WTIdleOpenTools(row, [action isEqual:@"clipboard"]);
        return;
    }
    // Open the native panel once, without a custom transition. The next UI
    // turn uses only the selected, live, enabled native item. If the host
    // withholds it for this account/version/permission, leave the native menu
    // open for the user instead of guessing an implementation.
    if (!WTIdleShowCenter(input, host, NO)) return;
    __weak UIView *owner = input;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *current = owner;
        if (!current.window || current != WTInputRoot) return;
        UIView *center = WTIdleCenter(current), *menu = WTIdleMenu(center);
        if (!menu) return;
        NSDictionary *names = nil;
        NSDictionary *actions = WTIdleNativeActions(menu, &names);
        WTObserveIdleShortcutTools(names);
        UIControl *control = actions[action];
        if (!WTIdleNativeControl(control, menu)) return;
        if (control.allControlEvents & UIControlEventTouchUpInside)
            [control sendActionsForControlEvents:UIControlEventTouchUpInside];
        else if ([control isKindOfClass:NSClassFromString(@"WBControlItem")] &&
                 WTIdleMethod(object_getClass(control), @"action", "v16@0:8"))
            ((void (*)(id,SEL))objc_msgSend)(control,NSSelectorFromString(@"action"));
    });
}

// Verified on 755 and 759: insertTextDocument:(NSString *) delegates to the native
// insertTextDocument:reason: path, which updates the document and notifies the IME.
// Do NOT synthesize KBIMECandidateWord/engine IDs, reset its session, or perform a
// second proxy insertion if the native path elects not to edit a particular field.
static BOOL WTIdleHostCanCommit(id host) {
    if (!WTIdleHostVersionKnown() || ![host isKindOfClass:NSClassFromString(@"WBRootViewManager")]) return NO;
    Method m = class_getInstanceMethod(object_getClass(host), NSSelectorFromString(@"insertTextDocument:"));
    return m && !strcmp(method_getTypeEncoding(m), "v24@0:8@16");
}

// Native results are never mirrored: their real controls keep selection, expand and feedback.
static void WTIdleSelectWord(UIView *input, WTIdleStrip *row, NSString *word) {
    UIView *bar = WTObject(input, NSSelectorFromString(@"topBar"));
    id host = WTIdleHost(bar);
    if (!WTIdleStillOwns(input,row,bar,host) || ![WTKeyboardController isKindOfClass:UIInputViewController.class]) {
        [input setNeedsLayout]; return;
    }
    id<UITextDocumentProxy> proxy = [(UIInputViewController *)WTKeyboardController textDocumentProxy];
    if (!proxy || !WTIdleBeginSelection(&row->_selecting)) return;
    if (WTIdleHostCanCommit(host))
        ((void (*)(id,SEL,NSString *))objc_msgSend)(host, NSSelectorFromString(@"insertTextDocument:"), word);
    else
        [proxy insertText:word];
    WTIdleSelectionFeedback(host);
    row->_selecting = 0;
    WTCheckReturnState();
    WTIdleNativeChanged(bar);  // An immediate native association now owns the strip, even in a nonempty field.
    [input setNeedsLayout];    // Otherwise the starter words remain actionable; do not consume the strip.
}

static UIButton *WTIdleWordButton(UIView *input, WTIdleStrip *row, NSString *word) {
    __weak WTIdleStrip *weakRow = row; __weak UIView *weakInput = input;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:word forState:UIControlStateNormal];
    [button addAction:[UIAction actionWithHandler:^(__unused UIAction *action) {
        WTIdleSelectWord(weakInput,weakRow,word);
    }] forControlEvents:UIControlEventTouchUpInside];
    return button;
}

static void WTBuildIdleButtons(WTIdleStrip *row, UIView *input) {
    row.input = input;
    NSMutableArray *buttons = [NSMutableArray new];
    for (NSString *word in WTStarterWords()) {
        UIButton *button = WTIdleWordButton(input,row,word);
        [buttons addObject:button]; [row.words addArrangedSubview:button];
    }
    row.wordButtons = buttons;
}

static BOOL WTIdleCacheTracking(UIView *view) {
    if ([view isKindOfClass:UIControl.class] && ((UIControl *)view).isTracking) return YES;
    if ([view isKindOfClass:UIScrollView.class]) {
        UIScrollView *scroll = (UIScrollView *)view;
        if (scroll.isTracking || scroll.isDragging || scroll.isDecelerating) return YES;
    }
    for (UIGestureRecognizer *gesture in view.gestureRecognizers)
        if (gesture.numberOfTouches || gesture.state == UIGestureRecognizerStateBegan ||
            gesture.state == UIGestureRecognizerStateChanged) return YES;
    // Only the small private starter row; not the keyboard's whole view tree.
    for (UIView *subview in view.subviews) if (WTIdleCacheTracking(subview)) return YES;
    return NO;
}

static void WTTrimHiddenIdleRow(UIView *input) {
    if (!input) return;
    WTIdleStrip *cached = objc_getAssociatedObject(input, &WTIdleCachedRowKey);
    BOOL active = objc_getAssociatedObject(input, &WTIdleRowKey) != nil;
    if (![cached isKindOfClass:WTIdleStrip.class] || active || !cached.hidden || cached.userInteractionEnabled ||
        cached->_selecting || WTIdleCacheTracking(cached)) return;
    UIView *bar = WTObject(input, NSSelectorFromString(@"topBar"));
    id host = WTIdleHost(bar);
    BOOL noComposition = [bar isKindOfClass:UIView.class] && host && WTHeaderIsFree(input,bar,host);
    if (!WTIdleMayDiscardCache(active,cached.hidden,cached.userInteractionEnabled,cached->_selecting,0,noComposition)) return;
    // Do not restore chrome or touch the real candidate row when disposing
    // this non-active cache. Detach its private renderer delegate only.
    if (cached.nativeRender)
        ((void (*)(id,SEL,id))objc_msgSend)(cached.nativeRender,NSSelectorFromString(@"setDelegate:"),nil);
    [cached removeFromSuperview];
    objc_setAssociatedObject(input,&WTIdleCachedRowKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTTrace(@"资源警告：清理已经隐藏的空闲候选缓存");
}

static void WTUpdateIdleHeader(UIView *input) {
    if (!input || input != WTInputRoot) return;
    NSDictionary *toolbar = WTRegion(@"toolbar");
    WTIdleStrip *row = objc_getAssociatedObject(input, &WTIdleRowKey);
    NSArray *old = objc_getAssociatedObject(input, &WTCompactKey);
    CGFloat compact = WTTopGapHasConfiguredCap() ? 0 : [toolbar[@"compact"] doubleValue];
    BOOL idle = [toolbar[@"idle"] boolValue];
    if (!idle && objc_getAssociatedObject(input, &WTIdleCachedRowKey)) WTIdleReleaseCachedRow(input);
    if (!idle && !compact && !row && !old && !objc_getAssociatedObject(input,&WTIdleOwnsChromeKey)) return;
    UIView *bar = WTObject(input, NSSelectorFromString(@"topBar"));
    UIView *board = WTObject(input, NSSelectorFromString(@"keyboardView"));
    if (![bar isKindOfClass:UIView.class]) bar = nil;
    if (![board isKindOfClass:UIView.class]) board = nil;
    id host = WTIdleHost(bar);
    BOOL available = WTIdleHeaderAvailable(input,bar);
    BOOL freeBar = available && WTHeaderIsFree(input,bar,host);
    WTIdleMode mode = WTIdleCurrentMode(bar,host,available,freeBar);
    CGRect frame = mode == WTIdleStarterCandidates ? WTIdleRowFrame(input,bar,board) : CGRectZero;
    BOOL show = CGRectGetWidth(frame) >= 78 && CGRectGetHeight(frame) >= 24;
    if (!show && row) WTIdleDetachRow(input);
    WTIdleSetChrome(input,bar,show || mode == WTIdleNativeCandidates,NO);
    if (show) {
        if (!row) {
            row = objc_getAssociatedObject(input,&WTIdleCachedRowKey);
            if (!row) {
                row = [WTIdleStrip new];
                WTBuildIdleButtons(row,input);
                objc_setAssociatedObject(input,&WTIdleCachedRowKey,row,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            row.hidden = NO; row.userInteractionEnabled = YES;
            objc_setAssociatedObject(input,&WTIdleRowKey,row,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (row.superview != input) [input addSubview:row];
        else if (input.subviews.lastObject != row) [input bringSubviewToFront:row];
        row.headerHeight = CGRectGetHeight(frame);
        if (!CGRectEqualToRect(row.frame,frame)) row.frame = frame;
        BOOL hidden = [WTCurrent[WTIdleToolsVisible] isEqual:@NO];
        if (row.toolsButton.hidden != hidden) {
            row.toolsButton.hidden = hidden;
            [row setNeedsLayout];
        }
        WTIdleInstallNativeRenderer(row, host);
        if (row.styledSettings != WTCurrent || row.styledStyle != bar.traitCollection.userInterfaceStyle || !row.lastInk) {
            row.styledSettings = WTCurrent; row.styledStyle = bar.traitCollection.userInterfaceStyle;
            NSDictionary *spec = WTRegion(@"candidate");
            UIColor *ink = WTRegionColor(spec, WTDark(bar), @"Ink") ?:
                WTElementColor(WTCurrent,WTDark(bar),@"candidateBar",@"tint") ?: UIColor.labelColor;
            UIFont *stock = nil;
            if (WTIdleHostVersionKnown() && WTIdleMethod(object_getClass(host),@"candidateTextAttributesWithSource:","@24@0:8q16")) {
                id attrs = ((id (*)(id,SEL,NSInteger))objc_msgSend)(host,NSSelectorFromString(@"candidateTextAttributesWithSource:"),1);
                if ([attrs isKindOfClass:NSDictionary.class] && [attrs[NSFontAttributeName] isKindOfClass:UIFont.class])
                    stock = attrs[NSFontAttributeName];
            }
            CGFloat size = [(WTCandidateSize() ?: @(stock ? stock.pointSize : 18)) doubleValue];
            UIFont *font = WTThemeFont(WTCurrent,stock ? [stock fontWithSize:size] : [UIFont systemFontOfSize:size]);
            row.lastInk = ink; row.tintColor = ink; row.toolsButton.tintColor = ink;
            row.toolsSize = [(WTElementMetric(WTCurrent, @"idleTools", @"iconSize") ?:
                              WTDefaultMetric(@"idleTools", @"iconSize")) doubleValue];
            row.toolsOffset = CGPointMake([WTElementMetric(WTCurrent, @"idleTools", @"shiftX") doubleValue],
                                          [WTElementMetric(WTCurrent, @"idleTools", @"shiftY") doubleValue]);
            UIImage *custom = hidden ? nil : WTThemeImage(WTCurrent, @"idleTools");
            UIImage *symbol = [UIImage systemImageNamed:WTIdleShortcutSymbol(WTCurrent)] ?:
                [UIImage systemImageNamed:@"square.grid.2x2"];
            row.toolsGlyph.image = hidden ? nil : custom ? [custom imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] :
                [symbol imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
            row.toolsButton.accessibilityLabel = WTIdleShortcutTitle(WTIdleShortcutAction(WTCurrent, NO));
            row.toolsButton.accessibilityHint = [NSString stringWithFormat:@"下滑：%@；长按：剪贴板",
                WTIdleShortcutTitle(WTIdleShortcutAction(WTCurrent, YES))];
            row.toolsGlyph.tintColor = ink;
            if (row.nativeRender) WTCandidateRefresh(row.nativeRender);
            for (UIButton *button in row.wordButtons) {
                [button setTitleColor:ink forState:UIControlStateNormal];
                button.titleLabel.font = font;
            }
            [row setNeedsLayout];
        }
    }
    if (old && old[0] != board) {
        UIView *former = old[0];
        if (CGRectEqualToRect(former.frame, [old[2] CGRectValue])) former.frame = [old[1] CGRectValue];
        old = nil;
        objc_setAssociatedObject(input, &WTCompactKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!board.superview || !CGAffineTransformIsIdentity(board.transform)) return;
    CGRect base = old && CGRectEqualToRect(board.frame, [old[2] CGRectValue]) ? [old[1] CGRectValue] : board.frame;
    CGRect adjusted = base;
    // Only reclaim a verified empty gap. Keep the keyboard bottom fixed and never move the candidate hit targets.
    if (!show && freeBar && compact > 0 &&
        [toolbar[@"hidden"] boolValue] && [toolbar[@"logoHidden"] boolValue] &&
        ![bar isDescendantOfView:board] && ![board isDescendantOfView:bar]) {
        CGRect top = [bar convertRect:bar.bounds toView:board.superview];
        CGFloat space = MIN(base.origin.y - CGRectGetMinY(top), base.origin.y - CGRectGetMinY(board.superview.bounds));
        CGFloat shift = MIN(compact, MAX(0, space - 4));
        if (fabs(base.origin.y - CGRectGetMaxY(top)) < 12 && shift > 0) {
            adjusted.origin.y -= shift;
            adjusted.size.height += shift;
        }
    }
    if (!CGRectEqualToRect(board.frame, adjusted)) board.frame = adjusted;
    if (!CGRectEqualToRect(base, adjusted))
        objc_setAssociatedObject(input, &WTCompactKey, @[board,[NSValue valueWithCGRect:base],[NSValue valueWithCGRect:adjusted]], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    else if (old) objc_setAssociatedObject(input, &WTCompactKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WTControlCenterTransitions(UIView *center, SEL selector, UIView *left, UIView *right) {
    // On 755/759 the keyboard logo and the single-row toolbar are borrowed
    // independently and faded back in before controlCenterDidHide. A pull-down
    // can supply only the left view. Never suppress the panel's own back button.
    UIView *input = WTInputRoot;
    if (input.window && [WTRegion(@"toolbar")[@"idle"] boolValue]) {
        BOOL owned = objc_getAssociatedObject(input, &WTIdleOwnsChromeKey) != nil;
        if (left && WTIdleSkipHeaderTransition(owned, left == WTObject(input, NSSelectorFromString(@"logoButton"))))
            left = nil;
        UIView *bar = WTObject(input, NSSelectorFromString(@"topBar"));
        if (right && WTIdleSkipHeaderTransition(owned, right == WTObject(bar, NSSelectorFromString(@"toolBar"))))
            right = nil;
    }
    WTOriginalCenterTransitions(center, selector, left, right);
}

static void WTControlCenterDidHide(UIView *center, SEL selector) {
    // Recheck after the host returns any borrowed views or changes panels.
    // The toolbar can keep its size, so layoutSubviews need not run again.
    UIView *input = WTInputRoot;
    UIWindow *window = center.window;
    WTOriginalControlCenterDidHide(center, selector);
    if (!input || input != WTInputRoot || !input.window || (window && input.window != window) ||
        ![WTRegion(@"toolbar")[@"idle"] boolValue]) return;
    UIView *bar = WTObject(input, NSSelectorFromString(@"topBar"));
    if (![bar isKindOfClass:UIView.class] || ![bar isDescendantOfView:input]) return;
    [UIView performWithoutAnimation:^{
        // Pasting can change the native prediction state while covered.
        WTUpdateIdleHeader(input);
        BOOL owned = objc_getAssociatedObject(input, &WTIdleOwnsChromeKey) != nil;
        WTIdleSetChrome(input, bar, owned, YES);
    }];
    // The selected tool may also have changed the active keyboard panel.
    [input setNeedsLayout];
}

static void WTTopLayout(UIView *bar, SEL selector) {
    WTOriginalTopLayout(bar, selector);
    if (bar == WTObject(WTInputRoot, NSSelectorFromString(@"topBar"))) WTUpdateIdleHeader(WTInputRoot);
}


static void WTInputLayout(UIView *view, SEL selector) {
    WTOriginalInputLayout(view, selector);
    UIUserInterfaceStyle style = view.traitCollection.userInterfaceStyle;
    if (view.window && style != UIUserInterfaceStyleUnspecified) {
        if (WTLastInputStyle && style != WTLastInputStyle) WTQueueAppearanceRefresh();
        WTLastInputStyle = style;
    }
    if (view.window && WTInputRoot != view) {
        WTStopAmbient(WTInputRoot.layer);
        WTIdleReleaseCachedRow(WTInputRoot);
        WTInputRoot = view;
        WTObserveVisibleSettings();
        dispatch_async(dispatch_get_main_queue(), ^{ WTReloadKeyboard(@"input-layout", NO); });
    }
    WTToolbarButton(WTObject(view, NSSelectorFromString(@"logoButton")), @"brand");
    WTUpdatePanelColor(view);
    WTUpdateIdleHeader(view);
    WTUpdateKeyLayoutEditor(WTKeyboardController, view, WTCurrent, WTLayoutEditing);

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
    return WTRegion(@"candidate")[@"size"] ?: (WTOn() ? WTElementMetric(WTCurrent, @"candidateBar", @"textSize") : nil);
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
        WTRegionColor(WTRegion(@"candidate"), WTDark(cell), @"Accent") ?:
        WTElementColor(WTCurrent, WTDark(cell), @"candidateFocus", @"tint") : nil;
    if (WTOn() && !tint) tint = WTRegionColor(WTRegion(@"candidate"), WTDark(cell), @"Ink") ?: WTElementColor(WTCurrent, WTDark(cell), @"candidateBar", @"tint");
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
    UIColor *color = focused ? WTRegionColor(WTRegion(@"candidate"), WTDark(cell), @"Focus") ?:
        WTElementColor(WTCurrent, WTDark(cell), @"candidateFocus", @"fill") : nil;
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

static BOOL WTHideCandidateBackground(void) {
    return WTOn() && ![WTCurrent[WTCandidateBackgroundVisible] boolValue];
}

static void WTSetCandidateDecorationHidden(CALayer *layer, BOOL hidden) {
    if (![layer isKindOfClass:CALayer.class]) return;
    NSNumber *native = objc_getAssociatedObject(layer, &WTCandidateDecorationHiddenKey);
    if (hidden) {
        if (!native) objc_setAssociatedObject(layer, &WTCandidateDecorationHiddenKey, @(layer.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        layer.hidden = YES;
    } else if (native) {
        layer.hidden = native.boolValue;
        objc_setAssociatedObject(layer, &WTCandidateDecorationHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void WTSplitCandidateLayout(UIView *view, SEL selector) {
    WTOriginalSplitCandidateLayout(view, selector);
    BOOL dark = WTDark(view);
    BOOL hide = WTHideCandidateBackground() || (WTOn() &&
        (WTRegionColor(WTRegion(@"candidate"), dark, @"Fill") || WTRegion(@"candidate")[@"inset"] ||
         WTRegion(@"candidate")[@"height"] || WTRegion(@"candidate")[@"radius"] ||
         WTElementColor(WTCurrent, dark, @"candidateBar", @"fill") ||
         WTElementMetric(WTCurrent, @"candidateBar", @"width") ||
         WTElementMetric(WTCurrent, @"candidateBar", @"height") ||
         WTElementMetric(WTCurrent, @"candidateBar", @"radius")));
    WTSetCandidateDecorationHidden(WTObject(view, NSSelectorFromString(@"backgroundLayer")), hide);
    WTSetCandidateDecorationHidden(WTObject(view, NSSelectorFromString(@"foregroundLayer")), hide);
}

static void WTCandidateLayout(UIView *view, SEL selector) {
    WTOriginalCandidateLayout(view, selector);
    if (view.hidden || CGRectIsEmpty(view.bounds)) return;

    CGRect bounds = view.bounds;
    WTObserveAppearance(@"candidateBar", @{@"width":@(CGRectGetWidth(bounds)), @"height":@(CGRectGetHeight(bounds)),
                                          @"radius":@8}, nil);
    NSDictionary *spec = WTRegion(@"candidate");
    NSNumber *width = WTOn() && !spec[@"inset"] ? WTElementMetric(WTCurrent, @"candidateBar", @"width") : nil;
    NSNumber *height = WTOn() && !spec[@"height"] ? WTElementMetric(WTCurrent, @"candidateBar", @"height") : nil;
    CGFloat dx = width ? MAX(0, (CGRectGetWidth(bounds) - width.doubleValue) / 2) : 0;
    CGFloat dy = height ? MAX(0, (CGRectGetHeight(bounds) - height.doubleValue) / 2) : 0;
    CGRect region = WTRegionRect(CGRectInset(bounds, dx, dy), spec, NO);
    UIColor *color = WTOn() ? WTRegionColor(spec, WTDark(view), @"Fill") ?:
        WTElementColor(WTCurrent, WTDark(view), @"candidateBar", @"fill") : nil;
    NSNumber *radius = WTOn() ? spec[@"radius"] ?: WTElementMetric(WTCurrent, @"candidateBar", @"radius") : nil;
    id base = objc_getAssociatedObject(view, &WTCandidateBarBaseKey);
    BOOL hide = WTHideCandidateBackground();
    if (hide || color || radius || !CGRectEqualToRect(bounds, region)) {
        UIColor *incoming = view.backgroundColor;
        if (!base || (incoming && ![incoming isEqual:UIColor.clearColor])) {
            base = incoming ?: NSNull.null;
            objc_setAssociatedObject(view, &WTCandidateBarBaseKey, base, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (![incoming isEqual:UIColor.clearColor]) view.backgroundColor = UIColor.clearColor;
        UIColor *underlying = base == NSNull.null ? nil : base;
        if (underlying && CGColorGetAlpha(underlying.CGColor) == 0) underlying = nil;
        color = hide ? nil : color ?: underlying ?: UIColor.tertiarySystemFillColor;
    } else if (base) {
        view.backgroundColor = base == NSNull.null ? nil : base;
        objc_setAssociatedObject(view, &WTCandidateBarBaseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    WTRoundedBackdrop(view, &WTCandidateBarKey, color, region, radius ? radius.doubleValue : 8);
    WTToolbarButton(WTObject(view, NSSelectorFromString(@"expandButton")), @"candidateExpand");
}

static void WTCandidateRefresh(UIView *view) {
    NSArray *stamp = WTOn() ? @[WTCurrent[WTFont], WTCurrent[WTFontAsset], WTCandidateSize() ?: @0,
                               @([WTCurrent[WTFontAsset] count] ? WTThemeFontGeneration() : 0)] : @[];
    NSArray *previous = objc_getAssociatedObject(view, &WTCandidateFontStampKey);
    if ([previous isEqual:stamp]) return;
    objc_setAssociatedObject(view, &WTCandidateFontStampKey, stamp, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!previous && (!WTOn() || (![WTCurrent[WTFont] integerValue] && ![WTCurrent[WTFontAsset] count] && !WTCandidateSize()))) return;
    Ivar ivar = class_getInstanceVariable(WTCandidateViewClass, "_arrangeView");
    UIView *arrange = ivar ? object_getIvar(view, ivar) : nil;
    if ([arrange isKindOfClass:NSClassFromString(@"WBArrangeView")])
        WTUpdateAppearance(arrange, @"reloadData");
}

typedef NS_ENUM(NSInteger, WTRefreshableView) {
    WTRefreshNone, WTRefreshCandidateSplit, WTRefreshKey, WTRefreshCandidate, WTRefreshCandidateCell, WTRefreshToolbar, WTRefreshToolbarButton
};

static WTRefreshableView WTRefreshableViewKind(UIView *view) {
    if ([view isKindOfClass:WTKeyboardKeyClass]) return WTRefreshKey;
    if ([view isKindOfClass:WTCandidateViewClass]) return WTRefreshCandidate;
    if ([view isKindOfClass:WTSplitViewClass]) return WTRefreshCandidateSplit;
    if ([view isKindOfClass:WTCandidateCellClass]) return WTRefreshCandidateCell;
    if ([view isKindOfClass:WTFunctionToolbarClass]) return WTRefreshToolbar;
    if ([view isKindOfClass:WTToolBarButtonClass]) return WTRefreshToolbarButton;
    return WTRefreshNone;
}

static NSValue *WTViewIdentity(UIView *view) {
    return [NSValue valueWithPointer:(__bridge const void *)view];
}

static NSArray *WTViewRefreshState(UIView *view, WTRefreshableView kind) {
    id item = kind == WTRefreshKey ? WTObject(view, NSSelectorFromString(@"item")) : nil;
    id title = kind == WTRefreshKey ? WTObject(view, NSSelectorFromString(@"mainTextForCurrentState")) : nil;
    if (kind == WTRefreshCandidateCell) title = WTObject(WTObject(view, @selector(textLabel)), @selector(text));
    BOOL highlighted = kind == WTRefreshKey || kind == WTRefreshToolbarButton ? WTHighlighted(view) :
                       kind == WTRefreshCandidateCell && WTCandidateIsFocused(view);
    return @[view, view.superview ?: NSNull.null, [NSValue valueWithCGRect:view.bounds],
             @(view.traitCollection.userInterfaceStyle), @(view.hidden), @(highlighted), item ?: NSNull.null,
             [title isKindOfClass:NSString.class] ? [title copy] : NSNull.null];
}

static void WTRefreshThemedView(UIView *view, WTRefreshableView kind) {
    switch (kind) {
        case WTRefreshKey:
            WTUpdateAppearance(view, @"setNeedsUpdateAppearance");
            WTUpdateAppearance(view, @"setNeedsUpdateBackgroundColor");
            WTUpdateAppearance(view, @"updateTintColor");
            WTUpdateAppearance(view, @"setNeedsUpdateMainTitle");
            WTUpdateAppearance(view, @"setNeedsUpdateTitleFont");
            WTUpdateAppearance(view, @"setNeedsUpdateImage");
            WTStyleKeyLabels(view);
            [view setNeedsLayout];
            break;
        case WTRefreshCandidate:
            WTCandidateRefresh(view);
            [view setNeedsLayout];
            break;
        case WTRefreshCandidateSplit:
            [view setNeedsLayout];
            break;
        case WTRefreshCandidateCell:
            WTUpdateAppearance(view, @"applyLabelAttributedText");
            WTUpdateAppearance(view, @"updateHighlightedBg");
            break;
        case WTRefreshToolbar:
            WTUpdateAppearance(view, @"updateButtonsAppearance");
            [view setNeedsLayout];
            break;
        case WTRefreshToolbarButton:
            WTToolbarButton(view, nil);
            break;
        case WTRefreshNone:
            break;
    }
}

static NSUInteger WTRefreshView(UIView *view, NSDictionary<NSValue *, NSArray *> *previous, NSUInteger *updated) {
    WTRefreshableView kind = WTRefreshableViewKind(view);
    if (kind != WTRefreshNone) {
        NSArray *prior = previous ? previous[WTViewIdentity(view)] : nil;
        if (!prior || ![prior isEqualToArray:WTViewRefreshState(view, kind)]) {
            WTRefreshThemedView(view, kind);
            (*updated)++;
        }
    }
    NSUInteger keys = kind == WTRefreshKey ? 1 : 0;
    for (UIView *child in view.subviews) keys += WTRefreshView(child, previous, updated);
    return keys;
}

static void WTCollectAppearanceViews(UIView *view, NSMutableDictionary<NSValue *, NSArray *> *states) {
    WTRefreshableView kind = WTRefreshableViewKind(view);
    if (kind != WTRefreshNone) states[WTViewIdentity(view)] = WTViewRefreshState(view, kind);
    for (UIView *child in view.subviews) WTCollectAppearanceViews(child, states);
}

static UIView *WTVisibleKeyboardRoot(void) {
    UIView *controllerView = WTKeyboardController.viewIfLoaded;
    return controllerView.window ? controllerView : (WTInputRoot.window ? WTInputRoot : nil);
}

// UIKit propagates traits through the keyboard in stages. Repaint once after
// propagation even when the revision and the view instances have not changed.
static void WTQueueAppearanceRefresh(void) {
    static BOOL queued;
    if (queued || !WTOn()) return;
    queued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        queued = NO;
        [WTRenderedIconCache removeAllObjects];
        WTPreAppearanceViews = nil;
        WTLastAppliedRoot = nil;
        UIView *root = WTVisibleKeyboardRoot();
        if (!root || !WTOn()) return;
        [UIView performWithoutAnimation:^{
            [WTInputRoot setNeedsLayout];
            if ([WTCurrent[WTSkinLayers] count]) WTRefreshPanels(root);
            [root layoutIfNeeded];
            NSUInteger updated = 0;
            WTRefreshView(root, nil, &updated);
            [root layoutIfNeeded];
            WTTrace(@"深浅色切换 整体刷新=%lu", (unsigned long)updated);
        }];
    });
}

static void WTTraitsChanged(UIViewController *controller, SEL selector, UITraitCollection *previous) {
    WTOriginalTraitsChanged(controller, selector, previous);
    if (previous && [controller.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previous])
        WTQueueAppearanceRefresh();
}

static void WTUpdateLayoutSession(void) {
    id context = WTObject(WTKeyboardController, NSSelectorFromString(@"inputViewContext"));
    id host = WTObject(context, NSSelectorFromString(@"hostBundleID"));
    WTLayoutEditing = [host isKindOfClass:NSString.class] && WTKeyLayoutIsEditing(host);
    if (WTLayoutEditing) WTStopAllKeyMotion();
    if ([WTCurrent[WTSkinAmbient] count]) [WTInputRoot setNeedsLayout];
    WTUpdateKeyLayoutEditor(WTKeyboardController, WTInputRoot, WTCurrent, WTLayoutEditing);
}

static BOOL WTSameSettingsFile(const struct stat *left, const struct stat *right) {
    return left->st_dev == right->st_dev && left->st_ino == right->st_ino &&
        left->st_size == right->st_size &&
        left->st_mtimespec.tv_sec == right->st_mtimespec.tv_sec &&
        left->st_mtimespec.tv_nsec == right->st_mtimespec.tv_nsec &&
        left->st_ctimespec.tv_sec == right->st_ctimespec.tv_sec &&
        left->st_ctimespec.tv_nsec == right->st_ctimespec.tv_nsec;
}

static NSDictionary *WTReadKeyboardSettings(NSString **status) {
    NSURL *url = WTSettingsURL();
    struct stat before, after;
    BOOL identified = url && stat(url.fileSystemRepresentation, &before) == 0;
    if (identified && WTLastReadSettings && WTSameSettingsFile(&before, &WTLastReadSettingsFile)) {
        if (status) *status = @"ok";
        return WTLastReadSettings;
    }

    NSString *readStatus = nil;
    NSMutableDictionary *renderSettings = [WTReadSettingsWithStatus(&readStatus) mutableCopy];
    [renderSettings removeObjectsForKeys:@[WTFontLibrary, WTAudioLibrary, @"favoriteColors", @"colorHistory"]];
    NSDictionary *settings = [renderSettings copy];
    if (status) *status = readStatus;
    // A concurrent atomic replacement must be read again on the next notification.
    if (identified && [readStatus isEqual:@"ok"] && stat(url.fileSystemRepresentation, &after) == 0 &&
        WTSameSettingsFile(&before, &after)) {
        WTLastReadSettingsFile = after;
        WTLastReadSettings = settings;
    } else {
        WTLastReadSettings = nil;
    }
    return settings;
}

static void WTReloadKeyboard(NSString *trigger, BOOL liveOnly) {
    NSString *readStatus = nil;
    NSDictionary *snapshot = WTReadKeyboardSettings(&readStatus);
    NSString *revision = snapshot[WTRevision];
    if (liveOnly && ![snapshot[WTLiveApply] boolValue]) {
        if ([trigger isEqual:@"notification"]) {
            WTLog(@"%@ 跳过自动重载 读取=%@ 版本=%@", trigger, readStatus, revision ?: @"none");
        }
        return;
    }

    if (![readStatus isEqual:@"ok"] && WTCurrent[WTRevision]) return;
    if ([trigger isEqual:@"settings-file"] && revision && [WTLastAppliedSettings[WTRevision] isEqual:revision]
        && WTLastAppliedRoot && WTLastAppliedRoot == WTVisibleKeyboardRoot()) return;
    WTSetRenderSettings(snapshot);
    WTCheckReturnState();
    WTUpdateKeyLayoutEditor(WTKeyboardController, WTInputRoot, snapshot, WTLayoutEditing);
    UIView *root = WTVisibleKeyboardRoot();
    if (!root) {
        WTLog(@"%@ 读取=%@ 版本=%@ 键盘已隐藏", trigger, readStatus, revision ?: @"none");
        return;
    }
    if (WTOn() && [snapshot[WTFontAsset] count]) {
        WTThemeFont(snapshot, [UIFont systemFontOfSize:16]);
    } else if (WTOn() && revision && ![revision isEqual:WTLastAppliedSettings[WTRevision]]) {
        WTLog(@"使用内置字体 选项=%@ 配置状态=%@", snapshot[WTFont], readStatus);
    }

    UIViewController *controller = WTKeyboardController;
    BOOL fullAccess = [controller isKindOfClass:UIInputViewController.class] &&
                      ((UIInputViewController *)controller).hasFullAccess;
    WTPrepareClickSounds(fullAccess && WTOn() ? snapshot : nil);
    BOOL appeared = [trigger isEqual:@"appear"];
    BOOL sameAppearance = controller && controller == WTAppearingController;
    BOOL sameSettings = [WTLastAppliedSettings isEqual:snapshot];
    NSDictionary<NSValue *, NSArray *> *previous = nil;
    if (appeared && sameAppearance && sameSettings && WTPreAppearanceEditing == WTLayoutEditing)
        previous = WTPreAppearanceViews;

    BOOL reused = !appeared && WTLastAppliedRoot == root && sameSettings;
    NSUInteger keys = WTLastAppliedKeyCount;
    if (!reused) {
        [WTInputRoot setNeedsLayout];
        BOOL measure = WTDetailedDiagnosticsEnabled();
        NSTimeInterval started = measure ? NSProcessInfo.processInfo.systemUptime : 0;
        [root layoutIfNeeded];
        if (appeared) root = WTVisibleKeyboardRoot() ?: root;
        NSUInteger updated = 0;
        keys = WTRefreshView(root, previous, &updated);
        if (updated) [root layoutIfNeeded];
        reused = previous && !updated && keys;
        if (measure) {
            double duration = (NSProcessInfo.processInfo.systemUptime - started) * 1000;
            if (previous) {
                WTTrace(@"主题显示复核 键数=%lu 补刷视图=%lu 耗时=%.2f 毫秒",
                        (unsigned long)keys, (unsigned long)updated, duration);
            } else {
                WTTrace(@"主题完整刷新 触发=%@ 键数=%lu 耗时=%.2f 毫秒",
                        trigger, (unsigned long)keys, duration);
            }
        }
        if (keys) {
            WTLastAppliedRoot = root;
            WTLastAppliedSettings = snapshot;
            WTLastAppliedKeyCount = keys;
            if (sameAppearance && !appeared) {
                NSMutableDictionary<NSValue *, NSArray *> *views = [NSMutableDictionary new];
                WTCollectAppearanceViews(root, views);
                WTPreAppearanceViews = views;
                WTPreAppearanceEditing = WTLayoutEditing;
            }
        } else if (appeared) {
            WTLastAppliedRoot = nil;
        }
    }
    NSString *confirmation = keys && revision ? WTAcknowledgementName(revision) : nil;
    uint32_t acknowledgement = confirmation ? notify_post(confirmation.UTF8String) : 0;
    if (!reused || acknowledgement != NOTIFY_STATUS_OK) {
        WTLog(@"%@ 读取=%@ 键盘可见 完全访问=%d 键数=%lu 启用=%d 圆角=%@ 间距=%@ 版本=%@ 回执=%@",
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
        WTLog(@"监听主题配置失败 系统错误码=%d", errno);
        return;
    }
    WTSettingsObserver = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, (uintptr_t)fd,
                                                DISPATCH_VNODE_WRITE, dispatch_get_main_queue());
    if (!WTSettingsObserver) {
        close(fd);
        return;
    }
    dispatch_source_set_cancel_handler(WTSettingsObserver, ^{ close(fd); });
    NSURL *settingsURL = WTSettingsURL();
    __block struct stat last = {0};
    if (settingsURL) stat(settingsURL.fileSystemRepresentation, &last);
    dispatch_source_set_event_handler(WTSettingsObserver, ^{
        if (!WTVisibleKeyboardRoot()) {
            WTStopObservingSettings();
            return;
        }
        struct stat current;
        if (!settingsURL || stat(settingsURL.fileSystemRepresentation, &current) != 0) return;
        if (WTSameSettingsFile(&last, &current)) return;
        last = current;
        WTReloadKeyboard(@"settings-file", YES);
    });
    dispatch_resume(WTSettingsObserver);
}

static void WTKeyboardAppear(id controller, SEL selector, BOOL animated) {
    WTTrace(@"键盘即将显示");
    WTAmbientSession = YES;
    WTKeyboardController = controller;
    WTAppearingController = controller;
    WTLastAppliedRoot = nil;
    WTPreAppearanceViews = nil;
    NSString *status = nil;
    NSDictionary *settings = WTReadKeyboardSettings(&status);
    if ([status isEqual:@"ok"] || !WTCurrent) WTSetRenderSettings(settings);
    WTOriginalKeyboardAppear(controller, selector, animated);
    WTCheckReturnState();
}

static void WTKeyboardDidAppear(id controller, SEL selector, BOOL animated) {
    WTOriginalDidAppear(controller, selector, animated);
    WTKeyboardController = controller;
    WTUpdateLayoutSession();
    WTLog(@"键盘已显示");
    WTTraceNativeSettings(@"键盘已显示");
    if (WTDetailedDiagnosticsEnabled())
        WTTraceTopGap(controller, WTObject(WTInputRoot, NSSelectorFromString(@"topBar")),
                     WTObject(WTInputRoot, NSSelectorFromString(@"keyboardView")));
    WTObserveVisibleSettings();
    WTReloadKeyboard(@"appear", NO);
    WTCheckReturnState();
    WTUpdateIdleHeader(WTInputRoot);
    WTAppearingController = nil;
    WTPreAppearanceViews = nil;
}

static void WTKeyboardDidDisappear(id controller, SEL selector, BOOL animated) {
    WTOriginalDidDisappear(controller, selector, animated);
    if (WTKeyboardController != controller) return;
    WTIdleReleaseCachedRow(WTInputRoot);
    WTStopObservingSettings();
    WTDocumentHasText = NO;
    WTLayoutEditing = NO;
    WTStopAllKeyMotion();
    WTAmbientSession = NO;
    WTStopAmbient(WTInputRoot.layer);
    WTCloseKeyLayoutEditor();
    WTFlushPreviewCatalogOnHide();
    // Only derived raster caches. Installed layer contents, decoded source
    // assets and font faces stay valid if UIKit immediately reuses the view.
    WTTrimSkinRendersOnHide();
    [WTRenderedIconCache removeAllObjects];
    WTPrepareClickSounds(nil);
    WTLastAppliedRoot = nil;
    WTAppearingController = nil;
    WTPreAppearanceViews = nil;
    WTInputRoot = nil;
    WTLastInputStyle = UIUserInterfaceStyleUnspecified;
    WTLog(@"键盘已收起");
    WTFlushDiagnostics();
}

static id (*WTOriginalPasteboardModels)(id, SEL, id);
static ptrdiff_t WTFullListOffset;

static id WTPasteboardModels(id view, SEL selector, id table) {
    if (![WTCurrent[WTExpandClipboard] boolValue] || !NSThread.isMainThread)
        return WTOriginalPasteboardModels(view, selector, table);
    // Only override the native request for the duration of model creation.
    // Neither keep the returned items nor change the user's native expansion state.
    BOOL *flag = (BOOL *)((uint8_t *)(__bridge void *)view + WTFullListOffset);
    BOOL previous = *flag;
    @try {
        *flag = YES;
        return WTOriginalPasteboardModels(view, selector, table);
    } @finally {
        *flag = previous;
    }
}

static void WTInstallClipboardOption(void) {
    Class type = NSClassFromString(@"WBPasteboardListView");
    SEL selector = NSSelectorFromString(@"cellModelsForTableView:");
    Method method = type ? class_getInstanceMethod(type, selector) : NULL;
    Ivar full = type ? class_getInstanceVariable(type, "_requestFullList") : NULL;
    if (!method || strcmp(method_getTypeEncoding(method), "@24@0:8@16") ||
        !full || !ivar_getTypeEncoding(full) || strcmp(ivar_getTypeEncoding(full), @encode(BOOL))) return;
    ptrdiff_t offset = ivar_getOffset(full);
    if (offset < (ptrdiff_t)sizeof(void *) || (size_t)offset + sizeof(BOOL) > class_getInstanceSize(type)) return;
    WTFullListOffset = offset;
    WTOriginalPasteboardModels = (id (*)(id, SEL, id))method_getImplementation(method);
    class_replaceMethod(type, selector, (IMP)WTPasteboardModels, method_getTypeEncoding(method));
}

void WTInstallKeyboardTheme(void) {
    WTInstallTopGap();
    WTInstallKeyLayoutEditor();
    WTOriginalKeyboardAppear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBInputViewController"), @selector(viewWillAppear:),
        (IMP)WTKeyboardAppear, 'v', 3);
    WTOriginalDidAppear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBInputViewController"), @selector(viewDidAppear:),
        (IMP)WTKeyboardDidAppear, 'v', 3);
    WTOriginalDidDisappear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBInputViewController"), @selector(viewDidDisappear:),
        (IMP)WTKeyboardDidDisappear, 'v', 3);
    WTSetRenderSettings(WTReadKeyboardSettings(NULL));
    WTInstallClipboardOption();
    Class controller = NSClassFromString(@"WBInputViewController");
    SEL traits = @selector(traitCollectionDidChange:);
    Method method = controller ? class_getInstanceMethod(controller, traits) : NULL;
    if (method && !strcmp(method_getTypeEncoding(method), "v24@0:8@16")) {
        WTOriginalTraitsChanged = (void (*)(UIViewController *, SEL, UITraitCollection *))method_getImplementation(method);
        class_replaceMethod(controller, traits, (IMP)WTTraitsChanged, method_getTypeEncoding(method));
    }
    WTLog(@"外观变化监听=%d 剪贴板完整列表支持=%d", WTOriginalTraitsChanged != NULL, WTOriginalPasteboardModels != NULL);
    Class key = NSClassFromString(@"WBKeyView");
    WTKeyboardKeyClass = key;
    WTFunctionToolbarClass = NSClassFromString(@"WBFunctionToolBar");
    WTReturnKeyClass = NSClassFromString(@"WBReturnKeyView");
    WTOriginalReturnText = (NSString *(*)(id, SEL))WTReplaceMethod(WTReturnKeyClass,
        NSSelectorFromString(@"mainTextForCurrentState"), (IMP)WTCustomReturnText, '@', 2);
    WTOriginalReturnStyle = (void (*)(id, SEL))WTReplaceMethod(WTReturnKeyClass,
        NSSelectorFromString(@"updateReturnStyle"), (IMP)WTReturnStyleChanged, 'v', 2);
    if (WTIdleHostVersionKnown() && WTIdleMethod(key, @"setHidesContent:", "v20@0:8B16") &&
        WTIdleMethod(key, @"hidesContent", "B16@0:8"))
        WTOriginalHidesContent = (void (*)(UIView *, SEL, BOOL))WTReplaceMethod(key,
            NSSelectorFromString(@"setHidesContent:"), (IMP)WTKeyHidesContent, 'v', 3);
    WTOriginalKeyLayout = (void (*)(id, SEL))WTReplaceMethod(key, @selector(layoutSubviews),
                                                            (IMP)WTKeyLayout, 'v', 2);
    WTOriginalHighlighted = (void (*)(UIView *, SEL, BOOL))WTReplaceMethod(key, @selector(setHighlighted:),
                                                                         (IMP)WTKeyHighlighted, 'v', 3);
    WTOriginalUpdateBackground = (void (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"updateBackgroundColor"),
                                                                   (IMP)WTUpdateKeyBackground, 'v', 2);
    WTOriginalBackground = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"backgroundColorForCurrentState"),
                                                           (IMP)WTBackground, '@', 2);
    WTOriginalKeyShadowColor = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"shadowColorForCurrentState"),
                                                              (IMP)WTKeyShadowColor, '@', 2);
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
    Method pointInside = class_getInstanceMethod(button, @selector(pointInside:withEvent:));
    char pointArgument[32] = {0}, eventArgument[8] = {0};
    if (pointInside && method_getNumberOfArguments(pointInside) == 4) {
        method_getArgumentType(pointInside, 2, pointArgument, sizeof(pointArgument));
        method_getArgumentType(pointInside, 3, eventArgument, sizeof(eventArgument));
    }
    if (strncmp(pointArgument, "{CGPoint=dd}", 12) == 0 && eventArgument[0] == '@')
        WTOriginalButtonPointInside = (BOOL (*)(UIButton *, SEL, CGPoint, UIEvent *))
            WTReplaceMethod(button, @selector(pointInside:withEvent:), (IMP)WTLogoPointInside, 'B', 4);
    WTOriginalLogoHidden = (void (*)(UIButton *, SEL, BOOL))WTReplaceMethod(button,
        @selector(setHidden:), (IMP)WTLogoSetHidden, 'v', 3);
    Method logoAlpha = class_getInstanceMethod(button, @selector(setAlpha:));
    char alphaArgument[8] = {0}, alphaReturn[8] = {0};
    if (logoAlpha && method_getNumberOfArguments(logoAlpha) == 3) {
        method_getArgumentType(logoAlpha, 2, alphaArgument, sizeof(alphaArgument));
        method_getReturnType(logoAlpha, alphaReturn, sizeof(alphaReturn));
    }
    if (alphaArgument[0] == 'd' && alphaReturn[0] == 'v') {
        WTOriginalLogoAlpha = (void (*)(UIButton *, SEL, CGFloat))method_getImplementation(logoAlpha);
        class_replaceMethod(button, @selector(setAlpha:), (IMP)WTLogoSetAlpha, method_getTypeEncoding(logoAlpha));
    }
    Class center = NSClassFromString(@"WBControlCenterView");
    WTOriginalControlCenterLayout = (void (*)(UIView *, SEL))WTReplaceMethod(center,
        @selector(layoutSubviews), (IMP)WTControlCenterLayout, 'v', 2);
    NSString *transitions = @"setLeftTransitionView:rightTransitionView:";
    if (WTIdleHostVersionKnown() && WTIdleMethod(center, transitions, "v32@0:8@16@24"))
        WTOriginalCenterTransitions = (void (*)(UIView *, SEL, UIView *, UIView *))WTReplaceMethod(center,
            NSSelectorFromString(transitions), (IMP)WTControlCenterTransitions, 'v', 4);
    if (WTIdleHostVersionKnown() && WTIdleMethod(center, @"controlCenterDidHide", "v16@0:8"))
        WTOriginalControlCenterDidHide = (void (*)(UIView *, SEL))WTReplaceMethod(center,
            NSSelectorFromString(@"controlCenterDidHide"), (IMP)WTControlCenterDidHide, 'v', 2);
    WTOriginalButtonLayout = (void (*)(UIView *, SEL))WTReplaceMethod(button, @selector(layoutSubviews),
                                                      (IMP)WTButtonLayout, 'v', 2);
    WTOriginalToolLayout = (void (*)(UIView *, SEL))WTReplaceMethod(WTToolBarButtonClass, @selector(layoutSubviews),
                                                      (IMP)WTToolLayout, 'v', 2);
    WTCandidateViewClass = NSClassFromString(@"WBCandidateView");
    WTCandidateCellClass = NSClassFromString(@"WBCandidateCell");
    WTSplitViewClass = NSClassFromString(@"WBSplitCandidateView");
    WTOriginalSplitCandidateLayout = (void (*)(UIView *, SEL))WTReplaceMethod(WTSplitViewClass,
        @selector(layoutSubviews), (IMP)WTSplitCandidateLayout, 'v', 2);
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
    WTOriginalBarLayout = (void (*)(UIView *, SEL))WTReplaceMethod(WTFunctionToolbarClass,
        @selector(layoutSubviews), (IMP)WTBarLayout, 'v', 2);
    Method barAlpha = WTFunctionToolbarClass ? class_getInstanceMethod(WTFunctionToolbarClass, @selector(setAlpha:)) : NULL;
    if (barAlpha && !strcmp(method_getTypeEncoding(barAlpha), method_getTypeEncoding(class_getInstanceMethod(UIView.class, @selector(setAlpha:))))) {
        WTOriginalBarAlpha = (void (*)(UIView *, SEL, CGFloat))method_getImplementation(barAlpha);
        class_replaceMethod(WTFunctionToolbarClass, @selector(setAlpha:), (IMP)WTBarAlpha, method_getTypeEncoding(barAlpha));
    }
    WTOriginalToolbarAppearance = (void (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBFunctionToolBar"),
        NSSelectorFromString(@"updateButtonsAppearance"), (IMP)WTToolbarAppearance, 'v', 2);
    Class mainInput = NSClassFromString(@"WBMainInputView");
    WTOriginalInputLayout = (void (*)(id, SEL))WTReplaceMethod(mainInput,
        @selector(layoutSubviews), (IMP)WTInputLayout, 'v', 2);
    WTOriginalTopLayout = (void (*)(UIView *, SEL))WTReplaceMethod(NSClassFromString(@"WBTopBar"),
        @selector(layoutSubviews), (IMP)WTTopLayout, 'v', 2);
    Class topClass = NSClassFromString(@"WBTopBar");
    SEL pendingSel = NSSelectorFromString(@"setPendingInput:");
    Method setPending = class_getInstanceMethod(topClass,pendingSel);
    // WTReplaceMethod accepts only a BOOL for three-argument methods.
    // This setter takes an object. Observe its state without rewriting the model.
    if (setPending && !strcmp(method_getTypeEncoding(setPending),"v24@0:8@16")) {
        WTOriginalTopPending = (void (*)(UIView *,SEL,id))method_getImplementation(setPending);
        class_replaceMethod(topClass,pendingSel,(IMP)WTTopPending,method_getTypeEncoding(setPending));
    }
    SEL stateSel = NSSelectorFromString(@"updateTopBarState");
    Method topState = class_getInstanceMethod(topClass,stateSel);
    if (topState && !strcmp(method_getTypeEncoding(topState),"v16@0:8"))
        WTOriginalTopState = (void (*)(UIView *,SEL))WTReplaceMethod(topClass,stateSel,(IMP)WTTopState,'v',2);
    SEL wordsSel = NSSelectorFromString(@"setCandidateWords:focusedIndex:");
    Method setWords = class_getInstanceMethod(topClass,wordsSel);
    if (setWords && !strcmp(method_getTypeEncoding(setWords),"v32@0:8@16Q24"))
        WTOriginalTopWords = (void (*)(UIView *,SEL,id,NSUInteger))WTReplaceMethod(topClass,wordsSel,(IMP)WTTopWords,'v',4);
    WTOriginalDocumentChange = (void (*)(id, SEL))WTReplaceMethod(mainInput,
        NSSelectorFromString(@"hasDocumentTextDidChange"), (IMP)WTDocumentChange, 'v', 2);
    Class inputController = NSClassFromString(@"WBInputViewController");
    Method changed = class_getInstanceMethod(inputController, @selector(textDidChange:));
    if (changed && !strcmp(method_getTypeEncoding(changed), "v24@0:8@16")) {
        WTOriginalTextChange = (void (*)(id, SEL, id))method_getImplementation(changed);
        class_replaceMethod(inputController, @selector(textDidChange:), (IMP)WTTextChange, method_getTypeEncoding(changed));
    }
    WTOriginalBottomPanelAnimating = (void (*)(UIView *, SEL, BOOL))WTReplaceMethod(mainInput,
        NSSelectorFromString(@"setAnimatingBottomPanel:"), (IMP)WTBottomPanelAnimating, 'v', 3);
    WTLog(@"按键动效 高亮回调=%d 背景回调=%d", WTOriginalHighlighted != NULL, WTOriginalUpdateBackground != NULL);
    [NSNotificationCenter.defaultCenter addObserverForName:UIAccessibilityReduceMotionStatusDidChangeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            if (UIAccessibilityIsReduceMotionEnabled()) WTStopAllKeyMotion();
            if ([WTCurrent[WTSkinAmbient] count]) [WTInputRoot setNeedsLayout];
        }];
    [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoPowerStateDidChangeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            if ([WTCurrent[WTSkinAmbient] count]) [WTInputRoot setNeedsLayout];
        }];
    [NSNotificationCenter.defaultCenter addObserverForName:UIAccessibilityReduceTransparencyStatusDidChangeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            if ([WTCurrent[WTSkinGlass] count]) WTQueueAppearanceRefresh();
        }];
    WTInstallClickSound();
    static int reloadToken, recoveryToken;
    NSString *notification = WTReloadNotificationName();
    uint32_t status = NOTIFY_STATUS_INVALID_NAME;
    if (notification) {
        status = notify_register_dispatch(notification.UTF8String, &reloadToken, dispatch_get_main_queue(),
            ^(__unused int token) { WTReloadKeyboard(@"notification", YES); });
        notify_register_dispatch([notification stringByAppendingString:@".recovered"].UTF8String,
            &recoveryToken, dispatch_get_main_queue(), ^(__unused int token) {
                WTLastReadSettings = nil;
                WTLastAppliedRoot = nil;
                WTPreAppearanceViews = nil;
                WTPurgeKeyboardThemeCaches();
                WTAmbientSession = WTVisibleKeyboardRoot() != nil;
                WTStopObservingSettings();
                if (WTVisibleKeyboardRoot()) WTObserveVisibleSettings();
                WTReloadKeyboard(@"recovered", NO);
            });
    }
    NSString *editNotification = WTKeyLayoutNotification();
    if (editNotification) {
        static int editorToken;
        notify_register_dispatch(editNotification.UTF8String, &editorToken, dispatch_get_main_queue(),
            ^(__unused int token) { WTUpdateLayoutSession(); });
    }
    WTLog(@"外观回调 显示=%d/%d 收起=%d 布局=%d 按键=%d 填充=%d 边缘=%d 字体=%d/%d 图标=%d 回车=%d 工具栏=%d/%d 标识=%d 候选栏=%d/%d/%d 通知=%u",
          WTOriginalKeyboardAppear != NULL, WTOriginalDidAppear != NULL, WTOriginalDidDisappear != NULL,
          WTOriginalInputLayout != NULL, WTOriginalKeyLayout != NULL, WTOriginalBackground != NULL,
          WTOriginalForeground != NULL, WTOriginalSetTitle != NULL, WTOriginalSetUpTitle != NULL,
          WTOriginalIcon != NULL, WTOriginalReturnStyle != NULL, WTOriginalToolbarAppearance != NULL,
          WTOriginalSetButtonImage != NULL, WTOriginalLogoFactory != NULL, WTOriginalCandidateLayout != NULL,
          WTOriginalCandidateText != NULL, WTOriginalCandidateFocus != NULL, status);
}
