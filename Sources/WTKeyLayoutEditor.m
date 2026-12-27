#import "WTKeyLayout.h"
#import "WTPreviewHintPolicy.h"
#import "WTIdlePolicy.h"
#import "WTRuntimeWorkPolicy.h"
#import "WTTouchRoutingPolicy.h"
#import "WTTheme.h"
#import "WTSkinSurface.h"
#import "WTKeyLegends.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#import <string.h>
#import <QuartzCore/QuartzCore.h>

@interface WTNativePanelKeys : NSObject
@property(nonatomic, copy) NSString *identifier;
@property(nonatomic, copy) NSDictionary<NSString *, UIView *> *views;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *nativeFrames;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *touchFrames;
@property(nonatomic, copy) NSDictionary *removed;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *appliedFrames;
@property(nonatomic, copy) NSDictionary<NSString *, NSString *> *frameSources;
@property(nonatomic, copy) NSDictionary<NSString *, NSString *> *colorSources;
@property(nonatomic, copy) NSDictionary<NSString *, UIView *> *replacementButtons;
@property(nonatomic) BOOL plainPanelClean;
@property(nonatomic) CGRect previewBounds;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *previewSourceFrames;
@property(nonatomic, copy) NSDictionary<NSString *, NSArray *> *previewGeometry;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *previewEffectiveFrames;
@property(nonatomic, copy) NSDictionary<NSString *, NSNumber *> *previewHintVisibility;
@property(nonatomic, copy) NSDictionary *previewChrome;
@property(nonatomic, strong) NSDictionary *capScaleSettings;
@property(nonatomic, copy) NSDictionary<NSString *, NSNumber *> *capScales;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *capCellFrames;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *capCells;
@property(nonatomic) CGRect capCellBounds;
@end

@implementation WTNativePanelKeys
@end

@interface WTKeyShadowRenderStamp : NSObject
@property(nonatomic) CGRect frame, outline;
@property(nonatomic) CGFloat corner;
@property(nonatomic, copy) NSDictionary *style;
@end
@implementation WTKeyShadowRenderStamp
@end
static char WTKeyShadowStampKey;

@interface WTActionTemplate : NSObject
@property(nonatomic, strong) id config;
@property(nonatomic) Class viewClass;
@property(nonatomic) NSInteger tag;
@end
@implementation WTActionTemplate
@end

@interface WTKeyInspector : UIView
@property(nonatomic, weak) UIView *panel;
@property(nonatomic, copy) NSString *selectedKey;
@property(nonatomic, strong) UILabel *status;
@property(nonatomic, strong) UIStackView *values;
@property(nonatomic, strong) UIStackView *actions;
@property(nonatomic, strong) UIStackView *numberRow;
@property(nonatomic, strong) UIStackView *swapActions;
@property(nonatomic, strong) UIButton *swapScope;
@property(nonatomic, copy) NSArray<UIStackView *> *digitRows;
@property(nonatomic, strong) UIButton *mode;
@property(nonatomic, strong) UIButton *swap;
@property(nonatomic, strong) UIButton *reset;
@property(nonatomic, strong) UIButton *resetPage;
@property(nonatomic, copy) NSArray<UIButton *> *measurements;
@property(nonatomic, strong) NSMutableString *number;
@property(nonatomic) NSInteger editingField;
@property(nonatomic) BOOL trying;
@property(nonatomic) BOOL swapping;
@property(nonatomic) BOOL linkedSwap;
@property(nonatomic) BOOL canLinkSwap;
@property(nonatomic) BOOL confirmingColors;
@property(nonatomic, copy) NSString *swapTarget;
- (void)selectPanel:(UIView *)panel key:(NSString *)key;
- (void)refresh;
- (void)appendNumber:(NSString *)digit;
@end

@interface WTKeySelectionView : UIView
@property(nonatomic, weak) UIView *panel;
@property(nonatomic, strong) UIView *outline;
@property(nonatomic, strong) UIView *handle;
@property(nonatomic, strong) UIView *draggedKey;
@property(nonatomic) CGRect startFrame;
@property(nonatomic) BOOL resizing;
@property(nonatomic) BOOL moved;
- (void)refresh;
- (void)finishDrag:(BOOL)save;
@end

static NSDictionary *WTLayouts;
static NSDictionary *WTReplacementTexts;
static NSDictionary *WTKeyExtras;
static NSDictionary *WTLinkedFrames;
static NSArray<NSDictionary *> *WTSwaps;
static NSMutableDictionary<NSString *, WTActionTemplate *> *WTActionTemplates;
static NSDictionary *WTLayoutThemeSettings;
static BOOL WTLayoutCapSizing;

static void WTUseLayoutSettings(NSDictionary *settings) {
    if (settings == WTLayoutThemeSettings) return;
    WTLayoutThemeSettings = settings;
    WTLayoutCapSizing = [settings[WTEnabled] boolValue] && WTKeyCapSizingActive(settings);
}

static BOOL WTLayoutInputsChanged(NSDictionary *previous, NSDictionary *next) {
    if (previous == next) return NO;
    static NSArray *fields;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fields = @[WTEnabled, WTKeyCapScale, WTLetterKeyCapScale, WTFunctionKeyCapScale,
            WTSpaceKeyCapScale, WTKeyCapOverrides, WTKeyRemovals, WTKeyHitAreas,
            WTSkinLegends, WTSkinLayers, WTKeyLayouts, WTKeyReplacementText,
            WTLinkedKeyLayouts, WTKeyAppearance, WTKeySwaps, WTKeyShadowMode, WTGlobalKeyShadow];
    });
    for (NSString *field in fields) {
        id before = previous[field], after = next[field];
        if (before != after && ![before isEqual:after]) return YES;
    }
    return NO;
}
static __weak UIInputViewController *WTLayoutController;
static __weak UIView *WTEditorRoot;
static WTKeyInspector *WTInspector;
static BOOL WTEditing;
static NSHashTable<UIView *> *WTCustomInputPanels;
static char WTPanelStateKey, WTSelectionViewKey, WTReplacementStamp, WTForegroundAlpha, WTKeyShadowLayer, WTAliasDestination;
static Class WTKeyViewClass, WTPanelClass;
static void (*WTNativePanelLayout)(UIView *, SEL);
static void (*WTNativeRootLayout)(UIView *, SEL);
static UIView *(*WTNativeKeyAtPoint)(id, SEL, CGPoint, UIEvent *);
static UIView *(*WTNativePanelHit)(UIView *, SEL, CGPoint, UIEvent *);

static char WTRemovedAlpha, WTNativeHintGateKey, WTHintPublishPendingKey;
static __weak UIView *WTLatestPreviewPanel;
static BOOL WTChromeResampleQueued;
static Ivar WTNativeSubLabelIvar;
static BOOL (*WTOriginalShouldShowUpTitle)(id, SEL, UIView *);
static void WTSetRemoved(UIView *view, BOOL removed) {
    NSNumber *alpha = objc_getAssociatedObject(view, &WTRemovedAlpha);
    if (removed) {
        if (!alpha || view.alpha > .01)
            objc_setAssociatedObject(view, &WTRemovedAlpha, @(view.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (view.alpha) view.alpha = 0;
        [objc_getAssociatedObject(view, &WTKeyShadowLayer) removeFromSuperlayer];
    } else if (alpha) {
        if (!view.alpha) view.alpha = alpha.doubleValue;
        objc_setAssociatedObject(view, &WTRemovedAlpha, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static NSString *WTNearestKey(NSDictionary<NSString *, UIView *> *views, CGPoint point, BOOL includeDisabled) {
    NSString *nearest = nil;
    CGFloat best = CGFLOAT_MAX;
    for (NSString *key in views) {
        UIView *view = views[key];
        if ((!includeDisabled && !view.userInteractionEnabled) || view.hidden || view.alpha < .05 || !CGRectContainsPoint(view.frame, point)) continue;
        CGFloat distance = hypot(CGRectGetMidX(view.frame) - point.x, CGRectGetMidY(view.frame) - point.y);
        if (distance < best || (distance == best && [key compare:nearest] == NSOrderedAscending)) {
            nearest = key;
            best = distance;
        }
    }
    return nearest;
}

static NSInteger WTIntegerProperty(id object, SEL selector) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), selector) : NULL;
    char result[8] = {0};
    if (!method || method_getNumberOfArguments(method) != 2) return NSNotFound;
    method_getReturnType(method, result, sizeof(result));
    if (result[0] != 'q' && result[0] != 'Q') return NSNotFound;
    return ((NSInteger (*)(id, SEL))objc_msgSend)(object, selector);
}

static NSString *WTLayoutKeyName(UIView *view) {
    id item = WTObject(view, NSSelectorFromString(@"item"));
    id name = WTObject(WTObject(item, NSSelectorFromString(@"config")), NSSelectorFromString(@"name"));
    return [name isKindOfClass:NSString.class] ? name : nil;
}

static NSString *WTLayoutKeyID(UIView *view) {
    id item = WTObject(view, NSSelectorFromString(@"item"));
    NSInteger tag = WTIntegerProperty(item, @selector(tag));
    NSString *name = WTObject(WTObject(item, NSSelectorFromString(@"config")), NSSelectorFromString(@"name"));
    if (tag == NSNotFound || ![name isKindOfClass:NSString.class] || !name.length) return nil;
    static char keyIDStamp;
    NSArray *stamp = objc_getAssociatedObject(view, &keyIDStamp);
    if (stamp && [stamp[0] integerValue] == tag && [stamp[1] isEqualToString:name]) return stamp[2];
    NSString *keyID = [NSString stringWithFormat:@"%ld:%@", (long)tag, name];
    objc_setAssociatedObject(view, &keyIDStamp, @[@(tag), [name copy], keyID], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return keyID;
}

static NSString *WTLayoutKeyCaption(UIView *view) {
    NSString *caption = view.accessibilityLabel;
    if (caption.length) return caption;
    NSString *name = WTLayoutKeyName(view);
    return name.length ? name : @"按键";
}

static BOOL WTPanelVisible(UIView *panel) {
    if (!panel.window || ![panel isDescendantOfView:WTEditorRoot]) return NO;
    for (UIView *view = panel; view && view != WTEditorRoot; view = view.superview) {
        if (view.hidden || view.alpha < .05 || !view.userInteractionEnabled) return NO;
    }
    return YES;
}

static NSDictionary<NSString *, UIView *> *WTEditableKeys(UIView *panel) {
    NSMutableDictionary *views = [NSMutableDictionary new];
    NSMutableSet *duplicates = [NSMutableSet new];
    for (UIView *view in panel.subviews) {
        if (![view isKindOfClass:WTKeyViewClass] || objc_getAssociatedObject(view, &WTReplacementStamp) || view.hidden ||
            (view.alpha < .05 && !objc_getAssociatedObject(view, &WTRemovedAlpha)) ||
            CGRectIsEmpty(view.frame) || !CGAffineTransformIsIdentity(view.transform)) continue;
        NSString *key = WTLayoutKeyID(view);
        if (!key || [duplicates containsObject:key]) continue;
        if (views[key]) {
            [views removeObjectForKey:key];
            [duplicates addObject:key];
        } else {
            views[key] = view;
        }
    }
    return views;
}

static NSDictionary<NSString *, NSValue *> *WTResolveFrames(UIView *panel, WTNativePanelKeys *state, NSDictionary *layout,
                    NSDictionary *linked, NSArray<NSDictionary *> *swaps, NSDictionary *requiredSwap, BOOL publish) {
    NSMutableDictionary *sources = [NSMutableDictionary new], *colors = [NSMutableDictionary new];
    NSDictionary *frames = WTVisibleKeyGeometry(panel.bounds, state.identifier, state.nativeFrames,
        layout, linked, swaps, requiredSwap, sources, colors, state.removed);
    if (publish && frames) {
        state.frameSources = sources;
        state.colorSources = colors;
    }
    return frames;
}

static void WTInvalidateNativeHitMap(UIView *panel) {
    id layout = WTObject(panel, NSSelectorFromString(@"layout"));
    SEL selector = NSSelectorFromString(@"invalidateHitTestCache");
    Method method = layout ? class_getInstanceMethod(object_getClass(layout), selector) : NULL;
    if (method && strcmp(method_getTypeEncoding(method), "v16@0:8") == 0)
        ((void (*)(id, SEL))objc_msgSend)(layout, selector);
}

static NSString *WTLegendLabelText(UIView *key, NSString *name) {
    id label = WTObject(key, NSSelectorFromString(name));
    id text = WTObject(label, @selector(text));
    if ([text isKindOfClass:NSString.class] && [text length]) return text;
    id attributed = WTObject(label, @selector(attributedText));
    return [attributed isKindOfClass:NSAttributedString.class] ? [attributed string] : nil;
}

// Do not invoke subLabel here: its native accessor lazily constructs labels,
// including for keys where the user has disabled hints. Read only an existing
// ivar with a checked object type. No hint text is persisted.
static NSInteger WTObservedNativeHint(UIView *key) {
    if (!WTNativeSubLabelIvar || key.hidden || key.alpha < .05 ||
        objc_getAssociatedObject(key, &WTRemovedAlpha)) return WTPreviewHintUnknown;
    NSNumber *gate = objc_getAssociatedObject(key, &WTNativeHintGateKey);
    if (gate && !gate.boolValue) return WTPreviewHintHidden;
    id native = object_getIvar(key, WTNativeSubLabelIvar);
    if (!native) return WTPreviewHintHidden;
    if (![native isKindOfClass:UIView.class]) return WTPreviewHintUnknown;
    UIView *label = native;
    if (!label.superview || label.hidden || label.layer.hidden || ![label isDescendantOfView:key]) return WTPreviewHintHidden;
    // WTDecorateKeyForeground masks native ink for skin overrides using alpha.
    // That is not evidence that the official upper-symbol option is disabled.
    NSNumber *originalAlpha = objc_getAssociatedObject(label, &WTForegroundAlpha);
    CGFloat inkAlpha = label.alpha <= .01 && originalAlpha ? originalAlpha.doubleValue : label.alpha;
    if (inkAlpha < .01 || (label.layer.opacity < .01 && !originalAlpha)) return WTPreviewHintHidden;
    for (UIView *parent = label.superview; parent && parent != key; parent = parent.superview) {
        if (parent.hidden || parent.alpha < .01 || parent.layer.opacity < .01) return WTPreviewHintHidden;
    }
    NSAttributedString *attr = [label isKindOfClass:UILabel.class] ? ((UILabel *)label).attributedText :
        WTObject(label, @selector(attributedText));
    NSString *text = [label isKindOfClass:UILabel.class] ? ((UILabel *)label).text :
        WTObject(label, @selector(text));
    if ((![text isKindOfClass:NSString.class] || !text.length) &&
        (![attr isKindOfClass:NSAttributedString.class] || !attr.length)) return WTPreviewHintHidden;
    UIColor *ink = [attr isKindOfClass:NSAttributedString.class] && attr.length ?
        [attr attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] : nil;
    if (!ink && [label isKindOfClass:UILabel.class]) ink = ((UILabel *)label).textColor;
    if ([ink isKindOfClass:UIColor.class] && CGColorGetAlpha(ink.CGColor) < .01)
        return WTPreviewHintHidden;
    if (CGRectIsEmpty(label.bounds)) return WTPreviewHintUnknown;  // native layout not ready yet
    CGRect area = [key convertRect:label.bounds fromView:label];
    if (CGRectIsEmpty(CGRectIntersection(key.bounds, area))) return WTPreviewHintHidden;
    return WTPreviewHintVisible;
}

static void WTPublishPanelAppearance(UIView *panel, WTNativePanelKeys *state,
                                    NSDictionary<NSString *, NSValue *> *frames);

static void WTScheduleHintPublication(UIView *panel) {
    if (!panel || objc_getAssociatedObject(panel, &WTHintPublishPendingKey)) return;
    objc_setAssociatedObject(panel, &WTHintPublishPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakPanel = panel;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *visible = weakPanel;
        if (!visible) return;
        objc_setAssociatedObject(visible, &WTHintPublishPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        WTNativePanelKeys *state = objc_getAssociatedObject(visible, &WTPanelStateKey);
        if (state.previewEffectiveFrames.count && WTPanelVisible(visible))
            WTPublishPanelAppearance(visible, state, state.previewEffectiveFrames);
    });
}

// Observe the answer the keyboard already made; never replace its decision.
// 4.0.4(759): WBRootViewManager.shouldShowUpTitleForKeyView: B24@0:8@16
static BOOL WTObserveShouldShowUpTitle(id owner, SEL selector, UIView *key) {
    BOOL answer = WTOriginalShouldShowUpTitle(owner, selector, key);
    if (!NSThread.isMainThread || ![key isKindOfClass:WTKeyViewClass]) return answer;
    NSNumber *previous = objc_getAssociatedObject(key, &WTNativeHintGateKey);
    if (!previous || previous.boolValue != answer) {
        objc_setAssociatedObject(key, &WTNativeHintGateKey, @(answer), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *panel = key.superview;
        if (objc_getAssociatedObject(panel, &WTPanelStateKey))
            WTScheduleHintPublication(panel);
    }
    return answer;
}

// A stored zero mask still owns an extra-only legend. Keep the mask so the
// cursor transition needs no font lookup, geometry pass or label reconstruction.
static char WTManagedInkKey;
enum { WTReplacementMask = 1 << 2 };

static void WTApplyKeyInk(UIView *key, NSUInteger mask, BOOL hidden, BOOL layout) {
    BOOL replacement = (mask & WTReplacementMask) != 0;
    WTKeyInkPolicy policy = WTKeyInk(objc_getAssociatedObject(key, &WTRemovedAlpha) != nil,
                                    hidden, replacement, mask & WTLegendMain, mask & WTLegendHint);
    if (policy.hideKey) {
        // The native setter also writes the alpha of the entire key. Never
        // remember its transient cursor-mode dimming as the normal opacity.
        if (hidden) key.alpha = 0;
        else WTSetRemoved(key, YES);
        return;
    }
    if (replacement) {
        WTNativePanelKeys *state = objc_getAssociatedObject(key.superview, &WTPanelStateKey);
        NSString *name = state ? WTLayoutKeyID(key) : nil;
        UIView *button = name && state.views[name] == key ? state.replacementButtons[name] : nil;
        if (button && button.hidden != policy.hideOverlay) button.hidden = policy.hideOverlay;
    } else WTSetLegendsHidden(key, policy.hideOverlay);

    // On entry the original setter already zeroed the native labels. On exit
    // it may restore 1 or 0.5 without ever invoking layoutSubviews.
    if (!layout && hidden) return;
    for (NSString *part in @[@"label", @"subLabel", @"imageView"]) {
        BOOL suppress = [part isEqual:@"subLabel"] ? policy.maskHint : policy.maskMain;
        if (!layout && !suppress) continue;
        UIView *view = WTObject(key, NSSelectorFromString(part));
        if (![view isKindOfClass:UIView.class]) continue;
        NSNumber *saved = objc_getAssociatedObject(view, &WTForegroundAlpha);
        if (suppress) {
            if (!hidden && (!saved || view.alpha != 0))
                objc_setAssociatedObject(view, &WTForegroundAlpha, @(view.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (view.alpha != 0) view.alpha = 0;
        } else if (saved) {
            if (!hidden && view.alpha == 0) view.alpha = saved.doubleValue;
            objc_setAssociatedObject(view, &WTForegroundAlpha, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

void WTLayoutKeyContentChanged(UIView *key, BOOL hidden) {
    NSNumber *managed = objc_getAssociatedObject(key, &WTManagedInkKey);
    if (!managed && !objc_getAssociatedObject(key, &WTRemovedAlpha)) return;
    WTApplyKeyInk(key, managed.unsignedIntegerValue, hidden, NO);
}

static void WTDecorateKeyForeground(UIView *key, BOOL replacement, NSDictionary *legend) {
    BOOL active = replacement || legend != nil;
    NSNumber *previous = objc_getAssociatedObject(key, &WTManagedInkKey);
    if (!active && !previous) return;
    WTLegendMask mask = 0;
    if (replacement) legend = nil;
    if (legend) {
        NSString *title = WTLegendLabelText(key, @"label");
        if (!title) {
            id value = WTObject(key, NSSelectorFromString(@"mainTextForCurrentState"));
            if ([value isKindOfClass:NSString.class]) title = value;
        }
        UIColor *tint = WTObject(key, NSSelectorFromString(@"tintColorForCurrentState"));
        BOOL dark = key.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
        CGFloat gap = [WTLayoutThemeSettings[WTGap] doubleValue];
        CGFloat scale = WTLayoutKeyCapScale(key, WTLayoutThemeSettings);
        CGRect frame = WTKeyCapRect(key.bounds, gap, scale);
        CALayer *background = WTObject(key, NSSelectorFromString(@"backgroundLayer"));
        if (scale != 100 && [background isKindOfClass:CALayer.class])
            frame = [key.layer convertRect:WTKeyCapLayerRect(key, background, WTLayoutThemeSettings) fromLayer:background];
        mask = WTUpdateKeyLegends(key, frame, legend, WTLayoutThemeSettings,
                                   title, WTLegendLabelText(key, @"subLabel"), tint, dark);
    } else WTUpdateKeyLegends(key, CGRectZero, nil, nil, nil, nil, nil, NO);
    NSUInteger bits = replacement ? WTReplacementMask : (NSUInteger)mask;
    if (active != (previous != nil) || bits != previous.unsignedIntegerValue)
        objc_setAssociatedObject(key, &WTManagedInkKey, active ? @(bits) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTApplyKeyInk(key, bits, WTKeyContentHidden(key), YES);
}

static UIView *WTMakeNativeAlias(UIView *panel, WTActionTemplate *source) {
    id config = source.config;
    NSInteger tag = source.tag;
    NSInteger panelType = WTIntegerProperty(panel, NSSelectorFromString(@"panelType"));
    SEL itemInit = NSSelectorFromString(@"initWithConfig:tag:panelType:"), viewInit = NSSelectorFromString(@"initWithItem:");
    SEL add = NSSelectorFromString(@"layout:addKeyView:");
    Class itemClass = NSClassFromString(@"WBKeyViewItem"), viewClass = source.viewClass;
    Method itemMethod = itemClass ? class_getInstanceMethod(itemClass, itemInit) : NULL;
    Method viewMethod = viewClass ? class_getInstanceMethod(viewClass, viewInit) : NULL;
    Method addMethod = class_getInstanceMethod(object_getClass(panel), add);
    if (!config || tag == NSNotFound || panelType == NSNotFound ||
        !itemMethod || strcmp(method_getTypeEncoding(itemMethod), "@40@0:8@16Q24q32") != 0 ||
        !viewMethod || strcmp(method_getTypeEncoding(viewMethod), "@24@0:8@16") != 0 ||
        !addMethod || strcmp(method_getTypeEncoding(addMethod), "v32@0:8@16@24") != 0) return nil;
    typedef id __attribute__((ns_returns_retained)) (*WTItemInit)(id __attribute__((ns_consumed)), SEL, id, NSUInteger, NSInteger);
    typedef UIView * __attribute__((ns_returns_retained)) (*WTViewInit)(id __attribute__((ns_consumed)), SEL, id);
    id item = ((WTItemInit)objc_msgSend)([itemClass alloc], itemInit, config, (NSUInteger)tag, panelType);
    UIView *alias = item ? ((WTViewInit)objc_msgSend)([viewClass alloc], viewInit, item) : nil;
    if (alias) ((void (*)(id, SEL, id, UIView *))objc_msgSend)(panel, add, WTObject(panel, NSSelectorFromString(@"layout")), alias);
    return alias;
}

UIView *WTKeyColorSource(UIView *key) {
    UIView *destination = objc_getAssociatedObject(key, &WTAliasDestination) ?: key;
    WTNativePanelKeys *state = objc_getAssociatedObject(destination.superview, &WTPanelStateKey);
    NSString *identifier = state.colorSources.count ? WTLayoutKeyID(destination) : nil;
    NSString *source = identifier ? state.colorSources[identifier] : nil;
    return source ? state.views[source] ?: destination : destination;
}

NSString *WTKeyPanelIdentifier(UIView *key) {
    WTNativePanelKeys *state = objc_getAssociatedObject(key.superview, &WTPanelStateKey);
    return state.identifier;
}

NSInteger WTLayoutKeyCapScale(UIView *key, NSDictionary *settings) {
    if (settings == WTLayoutThemeSettings ? !WTLayoutCapSizing :
        (![settings[WTEnabled] boolValue] || !WTKeyCapSizingActive(settings))) return 100;
    UIView *physical = objc_getAssociatedObject(key, &WTAliasDestination) ?: key;
    WTNativePanelKeys *state = objc_getAssociatedObject(physical.superview, &WTPanelStateKey);
    NSString *identifier = WTLayoutKeyID(physical);
    NSNumber *cached = identifier && state.capScaleSettings == settings ? state.capScales[identifier] : nil;
    if (cached) return cached.integerValue;
    NSString *name = identifier ?: WTLayoutKeyName(physical);
    return WTKeyCapScaleForKey(settings, state.identifier, name, state.views.allKeys);
}

CGRect WTLayoutKeyCapCell(UIView *key) {
    UIView *physical = objc_getAssociatedObject(key, &WTAliasDestination) ?: key;
    WTNativePanelKeys *state = objc_getAssociatedObject(physical.superview, &WTPanelStateKey);
    NSString *identifier = WTLayoutKeyID(physical);
    NSValue *cell = identifier ? state.capCells[identifier] : nil;
    if (!cell || !physical.superview || physical != key) return key.bounds;
    CGRect result = [physical convertRect:cell.CGRectValue fromView:physical.superview];
    if (key.clipsToBounds || key.layer.masksToBounds) result = CGRectIntersection(result, key.bounds);
    return CGRectIsNull(result) || CGRectIsEmpty(result) ? key.bounds : result;
}

NSString *WTKeyIndividualColorKey(UIView *key, NSDictionary *colors, BOOL dark, NSString *role) {
    WTNativePanelKeys *state = objc_getAssociatedObject(key.superview, &WTPanelStateKey);
    NSString *identifier = state ? WTLayoutKeyID(key) : nil;
    return WTResolvedKeyColorKey(colors, state.identifier, identifier, dark, role);
}

NSNumber *WTLayoutKeyRadius(UIView *key) {
    UIView *destination = objc_getAssociatedObject(key, &WTAliasDestination) ?: key;
    NSString *panel = WTKeyPanelIdentifier(destination);
    NSDictionary *keys = panel ? WTKeyExtras[panel] : nil;
    return keys.count ? WTKeyRadiusOverride(keys, WTLayoutKeyID(destination)) : nil;
}

static NSDictionary *WTKeyShadowStyle(UIView *key) {
    if (![WTLayoutThemeSettings[WTEnabled] boolValue]) return nil;
    if (![WTLayoutThemeSettings[WTKeyShadowMode] boolValue]) {
        NSDictionary *style = WTLayoutThemeSettings[WTGlobalKeyShadow];
        return style.count && WTLayoutKeyID(key) ? style : nil;
    }
    WTNativePanelKeys *state = objc_getAssociatedObject(key.superview, &WTPanelStateKey);
    NSString *identifier = state ? WTLayoutKeyID(key) : nil;
    if (!identifier || state.views[identifier] != key) return nil;
    NSDictionary *keys = WTKeyExtras[state.identifier];
    NSString *storage = WTKeyShadowStorageKey(keys, identifier);
    return keys[storage][@"shadow"];
}

BOOL WTHasCustomKeyShadow(UIView *key) {
    return objc_getAssociatedObject(key, &WTAliasDestination) != nil || WTKeyShadowStyle(key) != nil;
}

void WTDecorateLayoutKey(UIView *key) {
    if (objc_getAssociatedObject(key, &WTRemovedAlpha)) {
        WTSetRemoved(key, YES);
        return;
    }
    UIView *destination = objc_getAssociatedObject(key, &WTAliasDestination);
    if (destination) {
        CALayer *fill = WTObject(key, NSSelectorFromString(@"backgroundLayer"));
        fill.opacity = 0;
        UIColor *tint = WTObject(destination, NSSelectorFromString(@"tintColorForCurrentState"));
        UILabel *label = WTObject(key, NSSelectorFromString(@"label"));
        UIImageView *image = WTObject(key, NSSelectorFromString(@"imageView"));
        if ([tint isKindOfClass:UIColor.class]) {
            if ([label isKindOfClass:UILabel.class]) label.textColor = tint;
            if ([image isKindOfClass:UIImageView.class]) {
                image.tintColor = tint;
                if (image.image.renderingMode != UIImageRenderingModeAlwaysTemplate)
                    image.image = [image.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
            }
        }
        return;
    }
    WTNativePanelKeys *state = objc_getAssociatedObject(key.superview, &WTPanelStateKey);
    NSString *identifier = state ? WTLayoutKeyID(key) : nil;
    if (identifier && state.views[identifier] != key) {
        WTDecorateKeyForeground(key, NO, nil);
        return;
    }
    if (identifier && state.previewEffectiveFrames.count) {
        NSInteger observed = WTObservedNativeHint(key);
        if (observed != [state.previewHintVisibility[identifier] integerValue])
            WTScheduleHintPublication(key.superview);
    }
    NSDictionary *entries = identifier && [WTLayoutThemeSettings[WTEnabled] boolValue] ?
        WTLayoutThemeSettings[WTSkinLegends][state.identifier] : nil;
    NSDictionary *legend = entries.count ? entries[WTLegendStorageKey(entries, identifier)] : nil;
    if (legend && (WTKeyExtras[state.identifier][identifier][@"action"] ||
                   WTReplacementTexts[state.identifier][identifier] ||
                   ([WTLayoutThemeSettings[WTSpaceKey][@"mode"] integerValue] &&
                    [WTKeyFunctionSlot(identifier) isEqual:@"space"]))) legend = nil;
    WTDecorateKeyForeground(key, identifier && state.replacementButtons[identifier] != nil, legend);
    CAShapeLayer *shadow = objc_getAssociatedObject(key, &WTKeyShadowLayer);
    NSDictionary *style = WTKeyShadowStyle(key);
    if (!style || !key.layer.superlayer) {
        [shadow removeFromSuperlayer];
        return;
    }
    if (!shadow) {
        shadow = [CAShapeLayer layer];
        objc_setAssociatedObject(key, &WTKeyShadowLayer, shadow, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CALayer *background = WTObject(key, NSSelectorFromString(@"backgroundLayer"));
    if (![background isKindOfClass:CALayer.class]) background = key.layer;
    CGFloat spread = [style[@"spread"] doubleValue];
    CGRect cap = WTKeyCapLayerRect(key, background, WTLayoutThemeSettings);
    CGRect box = [key.layer convertRect:cap fromLayer:background];
    CGRect outline = CGRectInset(box, -spread, -spread);
    CGFloat scale = !CGRectIsEmpty(cap) ? MIN(CGRectGetWidth(box)/CGRectGetWidth(cap), CGRectGetHeight(box)/CGRectGetHeight(cap)) : 1;
    BOOL follows = !style[@"followCorner"] || [style[@"followCorner"] boolValue];
    CGFloat corner = follows ? MAX(0, background.cornerRadius*scale + spread) : [(style[@"corner"] ?: @9) doubleValue];
    corner = MIN(corner, MAX(0, MIN(CGRectGetWidth(outline), CGRectGetHeight(outline)) / 2));
    WTKeyShadowRenderStamp *stamp = objc_getAssociatedObject(shadow, &WTKeyShadowStampKey);
    if (stamp && shadow.superlayer == key.layer.superlayer && CGRectEqualToRect(stamp.frame, key.frame) &&
        CGRectEqualToRect(stamp.outline, outline) && stamp.corner == corner && [stamp.style isEqual:style]) return;
    if (!stamp) {
        stamp = [WTKeyShadowRenderStamp new];
        objc_setAssociatedObject(shadow, &WTKeyShadowStampKey, stamp, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    stamp.frame = key.frame; stamp.outline = outline; stamp.corner = corner; stamp.style = style;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    shadow.frame = key.frame;
    shadow.shadowPath = CGRectIsEmpty(outline) ? nil : [UIBezierPath bezierPathWithRoundedRect:outline cornerRadius:corner].CGPath;
    shadow.shadowColor = (WTColorFromComponents(style[@"color"]) ?: UIColor.blackColor).CGColor;
    shadow.shadowOpacity = [(style[@"opacity"] ?: @0.3) floatValue];
    shadow.shadowRadius = [(style[@"radius"] ?: @2) doubleValue];
    shadow.shadowOffset = CGSizeMake([style[@"x"] doubleValue], [(style[@"y"] ?: @2) doubleValue]);
    if (shadow.superlayer != key.layer.superlayer) [key.layer.superlayer insertSublayer:shadow below:key.layer];
    [CATransaction commit];
}

static void WTApplyReplacementButtons(UIView *panel, WTNativePanelKeys *state) {
    NSDictionary *texts = WTReplacementTexts[state.identifier];
    NSDictionary *extras = WTKeyExtras[state.identifier];
    if (!texts.count && !extras.count && !state.replacementButtons.count) return;
    NSMutableDictionary *buttons = [NSMutableDictionary new];
    for (NSString *key in state.views) {
        UIView *view = state.views[key];
        if (state.removed[key]) continue;
        NSString *action = extras[key][@"action"];
        NSString *text = texts[key];
        WTActionTemplate *source = action ? WTActionTemplates[action] : nil;
        if (!source && action && !WTLinkedKeyName(action)) {
            NSString *caption = extras[key][@"caption"];
            if (caption.length == 1 && ![caption isEqualToString:@" "]) text = caption;
        }
        NSString *token = source ? [@"key:" stringByAppendingString:action] : text ? [@"text:" stringByAppendingString:text] : nil;
        UIView *button = state.replacementButtons[key];
        if (!token || ![token isEqual:objc_getAssociatedObject(button, &WTReplacementStamp)]) {
            [button removeFromSuperview];
            button = source ? WTMakeNativeAlias(panel, source) : nil;
        }
        if (!button && text && !source) {
            button = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:[UIAction actionWithHandler:^(__unused UIAction *action) {
                [WTLayoutController.textDocumentProxy insertText:text];
            }]];
            [(UIButton *)button setTitle:text forState:UIControlStateNormal];
            [(UIButton *)button titleLabel].lineBreakMode = NSLineBreakByTruncatingTail;
            [(UIButton *)button titleLabel].adjustsFontSizeToFitWidth = YES;
            [(UIButton *)button titleLabel].minimumScaleFactor = .6;
            button.accessibilityLabel = text;
        }
        if (!button) continue;
        objc_setAssociatedObject(button, &WTReplacementStamp, token, OBJC_ASSOCIATION_COPY_NONATOMIC);
        UIColor *tint = WTObject(view, NSSelectorFromString(@"tintColorForCurrentState"));
        button.backgroundColor = UIColor.clearColor;
        if ([button isKindOfClass:UIButton.class]) {
            UIButton *textButton = (UIButton *)button;
            UIFont *font = WTObject(view, NSSelectorFromString(@"mainTextFontForCurrentState"));
            if ([tint isKindOfClass:UIColor.class]) [textButton setTitleColor:tint forState:UIControlStateNormal];
            textButton.titleLabel.font = WTThemeFont(WTLayoutThemeSettings, [font isKindOfClass:UIFont.class] ? font : [UIFont systemFontOfSize:18]);
        } else objc_setAssociatedObject(button, &WTAliasDestination, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        button.frame = view.frame;
        if (button.superview != panel) [panel addSubview:button];
        if (source) WTDecorateLayoutKey(button);
        buttons[key] = button;
    }
    for (NSString *key in state.replacementButtons) {
        if (!buttons[key]) [state.replacementButtons[key] removeFromSuperview];
    }
    state.replacementButtons = buttons;
}

static NSDictionary<NSString *, NSArray *> *WTPanelPreviewGeometry(WTNativePanelKeys *state,
    NSDictionary<NSString *, NSValue *> *frames, CGRect bounds) {
    if (state && CGRectEqualToRect(bounds, state.previewBounds) && [state.previewSourceFrames isEqualToDictionary:frames])
        return state.previewGeometry;

    NSMutableDictionary<NSString *, NSArray *> *result = [NSMutableDictionary new];
    for (NSString *key in frames) {
        CGRect visible = CGRectIntersection(frames[key].CGRectValue, bounds);
        if (CGRectIsEmpty(visible)) continue;
        CGRect normalized = WTLayoutNormalize(visible, bounds);
        CGFloat x = round(CGRectGetMinX(normalized) * 10000) / 10000;
        CGFloat y = round(CGRectGetMinY(normalized) * 10000) / 10000;
        CGFloat right = round(CGRectGetMaxX(normalized) * 10000) / 10000;
        CGFloat bottom = round(CGRectGetMaxY(normalized) * 10000) / 10000;
        NSArray *geometry = WTKeyLayoutRectValues(CGRectMake(x, y, right - x, bottom - y));
        if (!CGRectIsNull(WTKeyLayoutRect(geometry))) result[key] = geometry;
    }
    state.previewBounds = bounds;
    state.previewSourceFrames = frames;
    state.previewGeometry = result;
    return result;
}

static void WTApplyPanelFrames(UIView *panel, BOOL justCapturedNativeFrames) {
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    if (!state) return;
    state.frameSources = nil;
    state.colorSources = nil;
    NSDictionary *layout = WTLayouts[state.identifier];
    NSDictionary<NSString *, NSValue *> *frames = state.nativeFrames;
    NSDictionary *savedRemovals = [WTLayoutThemeSettings[WTEnabled] boolValue] ?
        WTLayoutThemeSettings[WTKeyRemovals][state.identifier] : nil;
    NSDictionary *removed = savedRemovals.count ? WTLocalRemovals(savedRemovals, state.views.allKeys) : @{};
    BOOL removalChanged = ![removed isEqual:state.removed ?: @{}];
    state.removed = removed;
    if (layout.count || WTLinkedFrames.count || WTSwaps.count || removed.count) {
        frames = WTResolveFrames(panel, state, layout, WTLinkedFrames, WTSwaps, nil, YES) ?: frames;
    }
    // A fresh native snapshot contains the exact frames currently on these
    // views. With no changed frames/removals there is nothing to re-apply.
    BOOL inspectFrames = WTPanelNeedsFramePass(justCapturedNativeFrames, frames == state.nativeFrames,
                                               removed.count != 0, removalChanged);
    NSMutableDictionary *applied = inspectFrames ? [NSMutableDictionary new] : nil;
    BOOL changed = NO;
    for (NSString *key in (inspectFrames ? state.views : nil)) {
        UIView *view = state.views[key];
        WTSetRemoved(view, removed[key] != nil);
        CGRect frame = frames[key].CGRectValue;
        if (!CGRectEqualToRect(frame, view.frame)) {
            view.frame = frame;
            changed = YES;
        }
        if (!CGRectEqualToRect(frame, state.nativeFrames[key].CGRectValue)) applied[key] = frames[key];
    }
    // The native layout has already restored the old frames. When the user
    // clears a move (or switches panels), changed alone can be false while
    // the native layout's hit cache still describes the previous geometry.
    BOOL lostApplied = state.appliedFrames.count && ![state.appliedFrames isEqualToDictionary:applied ?: @{}];
    state.appliedFrames = applied;
    // Cache physical size overrides and render cells once per panel geometry.
    // No neighboring-key search is needed in the key press/background path.
    NSMutableDictionary *scales = nil;
    BOOL expanding = NO;
    if (WTLayoutCapSizing) {
        scales = [NSMutableDictionary new];
        NSDictionary *local = WTLocalKeyMap(WTLayoutThemeSettings[WTKeyCapOverrides][state.identifier], state.views.allKeys);
        for (NSString *key in state.views) {
            NSNumber *scale = local[key] ?: WTLayoutThemeSettings[WTKeyCapGroupForKey(state.identifier, key)] ?: @100;
            scales[key] = scale;
            if (!removed[key] && scale.integerValue > 100) expanding = YES;
        }
    }
    NSDictionary *previousScales = state.capScales, *previousCells = state.capCells;
    state.capScales = scales ?: @{};
    state.capScaleSettings = WTLayoutThemeSettings;
    if (expanding) {
        NSMutableDictionary *visible = [frames mutableCopy];
        [visible removeObjectsForKeys:removed.allKeys];
        if (![state.capCellFrames isEqual:visible] || !CGRectEqualToRect(state.capCellBounds, panel.bounds)) {
            state.capCellFrames = [visible copy];
            state.capCellBounds = panel.bounds;
            state.capCells = WTKeyCapCells(visible, panel.bounds);
        }
    } else {
        state.capCellFrames = nil;
        state.capCells = nil;
    }
    if (![previousScales isEqual:state.capScales] || previousCells != state.capCells)
        for (NSString *key in state.views) {
            NSNumber *before = previousScales[key] ?: @100, *after = state.capScales[key] ?: @100;
            if (![before isEqual:after] || ((previousCells[key] || state.capCells[key]) && ![previousCells[key] isEqual:state.capCells[key]]))
                [state.views[key] setNeedsLayout];
        }
    NSDictionary *areas = [WTLayoutThemeSettings[WTEnabled] boolValue] ?
        WTLayoutThemeSettings[WTKeyHitAreas][state.identifier] : nil;
    NSMutableDictionary *touchFrames = nil;
    if (areas.count) {
        touchFrames = [NSMutableDictionary new];
        NSDictionary *local = WTLocalKeyMap(areas, state.views.allKeys);
        for (NSString *key in local) {
            if (WTReplacementTexts[state.identifier][key] || WTKeyExtras[state.identifier][key][@"action"]) continue;
            CGRect frame = frames[key].CGRectValue;
            CGRect touch = WTKeyTouchFrame(frame, local[key]);
            if (!CGRectEqualToRect(frame, touch)) touchFrames[key] = [NSValue valueWithCGRect:touch];
        }
    }
    BOOL touchChanged = ![state.touchFrames isEqual:touchFrames ?: @{}];
    state.touchFrames = touchFrames ?: @{};
    NSDictionary *oldButtons = state.replacementButtons;
    WTApplyReplacementButtons(panel, state);
    BOOL customInput = state.removed.count || state.appliedFrames.count || state.replacementButtons.count || state.touchFrames.count;
    if (customInput) {
        if (!WTCustomInputPanels) WTCustomInputPanels = [NSHashTable weakObjectsHashTable];
        [WTCustomInputPanels addObject:panel];
    } else [WTCustomInputPanels removeObject:panel];
    BOOL buttonsChanged = (oldButtons.count || state.replacementButtons.count) &&
        ![oldButtons isEqualToDictionary:state.replacementButtons];
    if (changed || lostApplied || touchChanged || removalChanged || buttonsChanged) WTInvalidateNativeHitMap(panel);
    // Never rebuild all legends/labels for an unadorned, unchanged panel.
    // Keep the first/cleanup pass and all active decorations. WTKeyLayout
    // independently follows current key titles and state where needed.
    BOOL themed = [WTLayoutThemeSettings[WTEnabled] boolValue];
    BOOL decorated = state.replacementButtons.count || (themed &&
        ([WTLayoutThemeSettings[WTSkinLegends][state.identifier] count] ||
         ([WTLayoutThemeSettings[WTKeyShadowMode] boolValue] ? [WTKeyExtras[state.identifier] count] :
          [WTLayoutThemeSettings[WTGlobalKeyShadow] count])));
    if (decorated || !state.plainPanelClean || removalChanged || buttonsChanged)
        for (NSString *key in state.views) WTDecorateLayoutKey(state.views[key]);
    state.plainPanelClean = !decorated;
    NSDictionary *groups = WTLayoutThemeSettings[WTSkinLayers];
    NSArray *layers = nil;
    if (groups.count && [WTLayoutThemeSettings[WTEnabled] boolValue] && !WTEditing) {
        BOOL dark = panel.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
        layers = groups[WTLayerSlot(state.identifier, dark)];
    }
    WTUpdateSkinLayers(panel.layer, layers, nil, -1);
    state.previewEffectiveFrames = frames;
    WTPublishPanelAppearance(panel, state, frames);
}

// The preview envelope is geometry, not a screenshot. Only inspect views
// belonging to the keyboard extension; never capture candidate/clipboard text,
// images, input state, host app, or iOS-owned windows outside the controller.
static NSArray *WTChromeRect(UIView *view, UIView *outer) {
    if (![view isKindOfClass:UIView.class] || (view != outer && ![view isDescendantOfView:outer]) ||
        CGRectIsEmpty(view.bounds) || CGRectIsEmpty(outer.bounds)) return nil;
    CGRect rect = CGRectIntersection(outer.bounds, [view convertRect:view.bounds toView:outer]);
    if (CGRectIsEmpty(rect)) return nil;
    CGRect q = WTLayoutNormalize(rect, outer.bounds);
    CGFloat x=round(CGRectGetMinX(q)*10000)/10000, y=round(CGRectGetMinY(q)*10000)/10000;
    CGFloat right=round(CGRectGetMaxX(q)*10000)/10000, bottom=round(CGRectGetMaxY(q)*10000)/10000;
    return right>x && bottom>y ? WTKeyLayoutRectValues(CGRectMake(x,y,right-x,bottom-y)) : nil;
}

static BOOL WTChromeVisible(UIView *view, UIView *outer) {
    if (![view isKindOfClass:UIView.class] || !view.window || CGRectIsEmpty(view.bounds) ||
        (view!=outer && ![view isDescendantOfView:outer])) return NO;
    for (UIView *v = view; v && v != outer; v = v.superview)
        if (v.hidden || v.alpha < .05 || v.layer.opacity < .05) return NO;
    return YES;
}

static void WTCollectChromeTools(UIView *view, UIView *outer, Class toolClass, NSMutableArray *items, NSUInteger depth) {
    if (items.count >= 18 || depth > 6 || !WTChromeVisible(view, outer)) return;
    if ([view isKindOfClass:toolClass]) {
        SEL selector = NSSelectorFromString(@"func");
        Method method = class_getInstanceMethod(object_getClass(view), selector);
        if (method && !strcmp(method_getTypeEncoding(method), "Q16@0:8")) {
            NSUInteger function = ((NSUInteger (*)(id,SEL))objc_msgSend)(view, selector);
            NSString *slot=WTPreviewToolbarObservedSlot((UIButton *)view);
            if (!slot.length || [slot hasPrefix:@"toolbar."])
                slot = function == 23 ? @"clipboard" : (function == 1 || function == 41) ? @"voice" :
                    function <= 150 ? [NSString stringWithFormat:@"toolbar.%lu",(unsigned long)function] : nil;
            NSArray *box=WTChromeRect(view,outer);
            if (slot && box) {
                NSMutableDictionary *item=[@{@"slot":slot,@"frame":box} mutableCopy];
                NSDictionary *appearance=WTPreviewToolbarObservedAppearance((UIButton *)view,slot,outer);
                if (appearance) item[@"appearance"]=appearance;
                [items addObject:[item copy]];
            }
        }
        return;
    }
    for (UIView *child in view.subviews) WTCollectChromeTools(child,outer,toolClass,items,depth+1);
}

static NSDictionary *WTObservedPreviewChrome(UIView *panel, WTNativePanelKeys *state) {
    if (WTEditing || !WTEditorRoot.window || !WTPanelVisible(panel)) return nil;
    UIView *outer = WTLayoutController.viewIfLoaded;
    if (!outer.window || (outer != WTEditorRoot && ![WTEditorRoot isDescendantOfView:outer])) outer = WTEditorRoot;
    Class mainClass = NSClassFromString(@"WBMainInputView");
    UIView *main = panel;
    while (main && ![main isKindOfClass:mainClass] && main != outer) main = main.superview;
    if (![main isKindOfClass:mainClass]) return nil;
    CGFloat w = outer.bounds.size.width, h = outer.bounds.size.height;
    if (w < 200 || w > 1500 || h < 120 || h > 1200 || h/w > 1.6) return nil;
    NSArray *keys = WTChromeRect(panel,outer), *mainRect = WTChromeRect(main,outer);
    CGRect keyRect = WTKeyLayoutRect(keys);
    if (CGRectIsNull(keyRect) || keyRect.size.width < .55 || keyRect.size.height < .18 || !mainRect) return nil;
    NSMutableDictionary *chrome = [@{@"version":@1, @"size":@[@(round(w*100)/100),@(round(h*100)/100)],
        @"keys":keys, @"main":mainRect} mutableCopy];
    CGFloat safeBottom=outer.safeAreaInsets.bottom;
    if (isfinite(safeBottom) && safeBottom>=0 && safeBottom<=h)
        chrome[@"safeBottom"]=@(round(safeBottom*100)/100);
    CGFloat radius = outer.layer.cornerRadius ?: main.layer.cornerRadius;
    if (radius > 0 && radius <= 80) chrome[@"corner"] = @(round(radius*100)/100);
    UIView *bar = WTObject(main, NSSelectorFromString(@"topBar"));
    UIView *candidate = WTObject(bar, NSSelectorFromString(@"currentCandidateView"));
    CGRect top = WTKeyLayoutRect(WTChromeRect(bar,outer));
    if (!CGRectIsNull(top) && CGRectGetMinY(top) < CGRectGetMinY(keyRect)) {
        top.size.height = MIN(top.size.height,CGRectGetMinY(keyRect)-CGRectGetMinY(top));
        if (top.size.height > .02) chrome[@"header"] = WTKeyLayoutRectValues(top);
        CGRect row = WTKeyLayoutRect(WTChromeRect(candidate,outer));
        if (!CGRectIsNull(row)) row = CGRectIntersection(top,row);
        if (!CGRectIsNull(row) && row.size.height*h >= 24 && row.size.width >= top.size.width*.8)
            chrome[@"candidate"] = WTKeyLayoutRectValues(row);
    }
    NSMutableArray *tools = [NSMutableArray new];
    UIView *brand = WTObject(main, NSSelectorFromString(@"logoButton"));
    if (WTChromeVisible(brand,outer)) {
        NSArray *box = WTChromeRect(brand,outer);
        CGRect r = WTKeyLayoutRect(box);
        if (!CGRectIsNull(r) && CGRectGetMidY(r)<CGRectGetMinY(keyRect)) {
            NSMutableDictionary *item=[@{@"slot":@"brand",@"frame":box} mutableCopy];
            NSDictionary *appearance=WTPreviewToolbarObservedAppearance((UIButton *)brand,@"brand",outer);
            if (appearance) item[@"appearance"]=appearance;
            [tools addObject:[item copy]];
        }
    }
    Class toolbarClass = NSClassFromString(@"WBFunctionToolBar"), toolClass = NSClassFromString(@"WBToolBarButton");
    UIView *toolbar = WTObject(bar, NSSelectorFromString(@"toolBar"));
    BOOL toolsVisible=NO;
    if (toolbarClass && toolClass) {
        if ([toolbar isKindOfClass:toolbarClass]) {
            toolsVisible=WTChromeVisible(toolbar,outer);
            WTCollectChromeTools(toolbar,outer,toolClass,tools,0);
        } else if ([bar isKindOfClass:UIView.class]) for (UIView *child in bar.subviews)
            if ([child isKindOfClass:toolbarClass]) {
                toolsVisible|=WTChromeVisible(child,outer);
                WTCollectChromeTools(child,outer,toolClass,tools,0);
            }
    }
    // Save only tools genuinely visible in the idle/native toolbar. Do not
    // replace an earlier tool measurement with an active candidate strip.
    // This tiny snapshot stays with the current panel (no view references).
    BOOL candidateOwned = WTChromeVisible(candidate,outer) ||
        ([WTLayoutThemeSettings[WTEnabled] boolValue] &&
         [WTLayoutThemeSettings[WTSkinRegions][@"toolbar"][@"idle"] boolValue] &&
         WTIdleChineseBoard(state.identifier.integerValue) && !toolsVisible);
    if (toolsVisible || (!candidateOwned && WTChromeVisible(bar,outer))) {
        [tools sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"frame"][0] compare:b[@"frame"][0]];
        }];
        chrome[@"tools"] = [tools copy];
    } else if (candidateOwned && state.previewChrome[@"tools"] && [state.previewChrome[@"size"] isEqual:chrome[@"size"]]) {
        chrome[@"tools"] = state.previewChrome[@"tools"];
    }
    return [chrome copy];
}

static void WTPublishPanelAppearance(UIView *panel, WTNativePanelKeys *state,
                                    NSDictionary<NSString *, NSValue *> *frames) {
    CGRect bounds = panel.bounds;
    if (!WTPanelVisible(panel) || CGRectIsEmpty(bounds)) return;
    WTLatestPreviewPanel=panel;
    NSDictionary<NSString *, NSArray *> *geometryByKey = WTPanelPreviewGeometry(state, frames, bounds);
    NSMutableDictionary *catalog = [NSMutableDictionary new];
    NSMutableDictionary *previewFrames = [NSMutableDictionary new];
    NSMutableDictionary *hintVisibility = [NSMutableDictionary new];
    for (NSString *key in state.views) {
        NSArray *geometry = geometryByKey[key];
        if (!geometry) continue;
        NSString *resource = WTResourceKeyID(key);
        NSString *caption = resource.length > 4 ? [resource substringFromIndex:4] : nil;
        if (caption.length == 1 && [caption characterAtIndex:0] >= 'A' && [caption characterAtIndex:0] <= 'Z') {
            id title = WTObject(state.views[key], NSSelectorFromString(@"mainTextForCurrentState"));
            if ([title isKindOfClass:NSString.class] && [title length] == 1 && [title caseInsensitiveCompare:caption] == NSOrderedSame)
                caption = title;
        }
        if (!caption.length || caption.length > 64) continue;
        catalog[key] = caption;
        previewFrames[key] = geometry;
        if (!state.removed[key]) {
            NSInteger hint = WTObservedNativeHint(state.views[key]);
            if (hint != WTPreviewHintUnknown) hintVisibility[key] = @(hint);
        }
    }
    CGFloat aspect = CGRectGetWidth(bounds) / CGRectGetHeight(bounds);
    NSDictionary *native = frames == state.nativeFrames ? previewFrames :
        WTPanelPreviewGeometry(nil, state.nativeFrames, bounds);
    state.previewHintVisibility = hintVisibility;
    NSDictionary *chrome=WTObservedPreviewChrome(panel,state);
    if (chrome) state.previewChrome=chrome;
    WTKeyPublishAppearanceCatalog(state.identifier, catalog, state.colorSources, previewFrames,
                                  round(aspect * 1000) / 1000, native, bounds.size, hintVisibility, state.previewChrome);
}

static void WTRefreshKeyAppearance(UIView *key) {
    SEL update = NSSelectorFromString(@"setNeedsUpdateAppearance");
    if ([key respondsToSelector:update]) ((void (*)(id, SEL))objc_msgSend)(key, update);
    SEL image = NSSelectorFromString(@"setNeedsUpdateImage");
    if ([key respondsToSelector:image]) ((void (*)(id, SEL))objc_msgSend)(key, image);
    [key setNeedsLayout];
}

static BOOL WTPersistLayout(UIView *panel, NSMutableDictionary *settings) {
    settings[WTRevision] = NSUUID.UUID.UUIDString;
    settings[WTLiveApply] = @YES;
    NSError *error = nil;
    if (!WTSaveSettings(settings, &error)) {
        WTInspector.status.text = error.localizedDescription ?: @"布局保存失败";
        return NO;
    }
    WTLayouts = settings[WTKeyLayouts];
    WTLinkedFrames = settings[WTLinkedKeyLayouts];
    WTReplacementTexts = settings[WTKeyReplacementText];
    WTKeyExtras = settings[WTKeyAppearance];
    WTSwaps = settings[WTKeySwaps];
    WTUseLayoutSettings(settings);
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    [UIView performWithoutAnimation:^{
        WTApplyPanelFrames(panel, NO);
        for (UIView *view in state.views.allValues) {
            WTRefreshKeyAppearance(view);
            [view layoutIfNeeded];
        }
        WTInvalidateNativeHitMap(panel);
    }];
    WTRequestReload();
    return YES;
}

static NSMutableDictionary *WTReadLayoutForEdit(void) {
    NSString *status = nil;
    NSDictionary *settings = WTReadSettingsWithStatus(&status);
    if ([status isEqual:@"ok"] || [status isEqual:@"read_failed NSCocoaErrorDomain:260"]) return [settings mutableCopy];
    WTInspector.status.text = @"读取布局失败。请重载键盘后重试。";
    return nil;
}

// Keep off-panel entries. A local edit or reset must also replace the portable
// resource alias of that key, otherwise an older rectangle can reappear.
static NSMutableDictionary *WTEditableLayoutMap(NSDictionary *stored, WTNativePanelKeys *state) {
    NSArray *keys = state.views.allKeys;
    NSDictionary *resolved = WTLocalKeyMap(stored, keys);
    NSMutableDictionary *result = [stored mutableCopy] ?: [NSMutableDictionary new];
    for (NSString *name in stored) {
        NSString *live = WTLiveKey(name, keys);
        if (live && resolved[live] && ![live isEqual:name]) [result removeObjectForKey:name];
    }
    [result addEntriesFromDictionary:resolved];
    return result;
}

static BOOL WTSaveSwap(UIView *panel, NSString *first, NSString *second, BOOL linked, BOOL keepColors) {
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    if (!state.views[first] || !state.views[second]) return NO;
    NSMutableDictionary *settings = WTReadLayoutForEdit();
    if (!settings) return NO;
    NSMutableArray *swaps = [settings[WTKeySwaps] mutableCopy];
    NSDictionary *swap = @{@"panel":state.identifier, @"keys":@[first, second], @"linked":@(linked), @"keepColors":@(keepColors)};
    NSMutableDictionary *layouts = [settings[WTKeyLayouts] mutableCopy];
    NSMutableDictionary *layout = WTEditableLayoutMap(layouts[state.identifier], state);
    BOOL oldPair = !swaps.count && layout[first] && layout[second] &&
        [layout[first] isEqual:WTKeyLayoutRectValues(WTLayoutNormalize(state.nativeFrames[second].CGRectValue, panel.bounds))] &&
        [layout[second] isEqual:WTKeyLayoutRectValues(WTLayoutNormalize(state.nativeFrames[first].CGRectValue, panel.bounds))];
    if (oldPair && linked) {
        [layout removeObjectsForKeys:@[first, second]];
        layouts[state.identifier] = layout.count ? layout : nil;
        NSMutableDictionary *linkedFrames = [settings[WTLinkedKeyLayouts] mutableCopy];
        for (NSString *key in @[first, second]) {
            NSString *role = WTLinkedKeyName(key);
            if (role) [linkedFrames removeObjectForKey:role];
        }
        settings[WTLinkedKeyLayouts] = linkedFrames;
    }
    [swaps addObject:swap];
    if (![WTValidatedKeySwaps(swaps) isEqual:swaps] ||
        !WTResolveFrames(panel, state, layout, settings[WTLinkedKeyLayouts], swaps, swap, NO)) {
        WTInspector.status.text = @"无法换位。请检查按键是否重叠或尺寸过小。";
        return NO;
    }
    settings[WTKeyLayouts] = layouts;
    settings[WTKeySwaps] = swaps;
    return WTPersistLayout(panel, settings);
}

static BOOL WTSavePanelChanges(UIView *panel, NSDictionary *layout, BOOL resetText, NSString *resetKey) {
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    NSMutableDictionary *settings = WTReadLayoutForEdit();
    if (!settings) return NO;
    NSArray *keys = state.views.allKeys;
    NSDictionary *roles = resetText ? WTQWERTYKeyRoles(keys) : nil;
    NSMutableArray *swaps = [settings[WTKeySwaps] mutableCopy];
    if (resetText) {
        NSIndexSet *remove = [swaps indexesOfObjectsPassingTest:^BOOL(NSDictionary *swap, NSUInteger idx, BOOL *stop) {
            (void)idx;
            (void)stop;
            NSArray *pair = WTKeySwapPair(swap, state.identifier, keys, roles);
            return resetKey ? [pair containsObject:resetKey] : pair != nil || [swap[@"panel"] isEqual:state.identifier];
        }];
        [swaps removeObjectsAtIndexes:remove];
    }
    if (!state || !WTResolveFrames(panel, state, layout, @{}, swaps, nil, NO)) {
        WTInspector.status.text = @"按键重叠、越界或尺寸太小";
        return NO;
    }
    if (resetText) {
        NSMutableDictionary *hits = [settings[WTKeyHitAreas] mutableCopy];
        NSMutableDictionary *panelHits = [hits[state.identifier] mutableCopy];
        for (NSString *name in panelHits.allKeys) {
            if (!resetKey || [WTLiveKey(name, keys) isEqual:resetKey]) [panelHits removeObjectForKey:name];
        }
        hits[state.identifier] = panelHits.count ? panelHits : nil;
        settings[WTKeyHitAreas] = hits;
        if (!resetKey) {
            NSMutableDictionary *removals = [settings[WTKeyRemovals] mutableCopy];
            [removals removeObjectForKey:state.identifier];
            settings[WTKeyRemovals] = [removals copy];
        }
    }
    NSMutableDictionary *layouts = [settings[WTKeyLayouts] mutableCopy];
    NSMutableDictionary *linked = [settings[WTLinkedKeyLayouts] mutableCopy];
    NSMutableSet<NSString *> *updatedFunctions = [NSMutableSet new];
    for (NSString *key in state.views) {
        NSString *name = WTLinkedKeyName(key);
        if (!name) continue;
        BOOL reset = resetText && (!resetKey || [resetKey isEqual:key]);
        if (reset) {
            [linked removeObjectForKey:name];
            [updatedFunctions addObject:name];
            continue;
        }
        id next = layout[key];
        if (!next || (linked[name] && [next isEqual:layouts[state.identifier][key]])) continue;
        CGRect desired = WTKeyLayoutRect(next);
        CGRect base = WTLayoutNormalize(state.nativeFrames[key].CGRectValue, panel.bounds);
        linked[name] = WTKeyLayoutRectValues(CGRectMake(desired.origin.x - base.origin.x, desired.origin.y - base.origin.y,
            desired.size.width - base.size.width, desired.size.height - base.size.height));
        [updatedFunctions addObject:name];
    }
    for (NSString *otherPanel in layouts.allKeys) {
        if ([otherPanel isEqual:state.identifier] || !updatedFunctions.count) continue;
        NSMutableDictionary *overrides = [layouts[otherPanel] mutableCopy];
        for (NSString *otherKey in overrides.allKeys) {
            NSString *name = WTLinkedKeyName(otherKey);
            if (name && [updatedFunctions containsObject:name]) [overrides removeObjectForKey:otherKey];
        }
        if (overrides.count) layouts[otherPanel] = overrides;
        else [layouts removeObjectForKey:otherPanel];
    }
    if (layout.count) layouts[state.identifier] = layout;
    else [layouts removeObjectForKey:state.identifier];
    NSDictionary *validated = WTValidatedKeyLayouts(layouts);
    if (![validated isEqual:layouts]) {
        WTInspector.status.text = @"无法保存这个布局";
        return NO;
    }
    settings[WTKeyLayouts] = validated;
    settings[WTKeySwaps] = swaps;
    settings[WTLinkedKeyLayouts] = WTValidatedLinkedKeyLayouts(linked);
    if (resetText) {
        NSMutableDictionary *texts = [settings[WTKeyReplacementText] mutableCopy];
        if (resetKey) {
            NSMutableDictionary *keys = [texts[state.identifier] mutableCopy];
            [keys removeObjectForKey:resetKey];
            if (keys.count) texts[state.identifier] = keys;
            else [texts removeObjectForKey:state.identifier];
        } else {
            [texts removeObjectForKey:state.identifier];
        }
        settings[WTKeyReplacementText] = texts;
        NSMutableDictionary *extras = [settings[WTKeyAppearance] mutableCopy];
        if (resetKey) {
            NSMutableDictionary *keys = [extras[state.identifier] mutableCopy];
            [keys removeObjectForKey:resetKey];
            if (keys.count) extras[state.identifier] = keys;
            else [extras removeObjectForKey:state.identifier];
        } else [extras removeObjectForKey:state.identifier];
        settings[WTKeyAppearance] = extras;
    }
    return WTPersistLayout(panel, settings);
}

static BOOL WTSavePanelFrames(UIView *panel, NSDictionary *layout) {
    return WTSavePanelChanges(panel, layout, NO, nil);
}

static BOOL WTSaveKeyFrame(UIView *panel, NSString *key, CGRect frame) {
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    if (!state.views[key] || CGRectIsEmpty(panel.bounds)) return NO;
    key = state.frameSources[key] ?: key;
    NSMutableDictionary *layout = WTEditableLayoutMap(WTLayouts[state.identifier], state);
    layout[key] = WTKeyLayoutRectValues(WTLayoutNormalize(frame, panel.bounds));
    if (CGRectIsNull(WTKeyLayoutRect(layout[key]))) {
        WTInspector.status.text = @"尺寸或位置超出键区";
        return NO;
    }
    return WTSavePanelFrames(panel, layout);
}

static UIButton *WTInspectorButton(NSString *title, id owner, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    [button addTarget:owner action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

@implementation WTKeyInspector

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.secondarySystemBackgroundColor;
    self.editingField = -1;
    self.status = [UILabel new];
    self.status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.status.adjustsFontForContentSizeCategory = YES;
    self.status.textAlignment = NSTextAlignmentCenter;
    self.status.adjustsFontSizeToFitWidth = YES;

    NSMutableArray *measurements = [NSMutableArray new];
    for (NSInteger i = 0; i < 4; i++) {
        UIButton *measure = WTInspectorButton(@[@"X", @"Y", @"宽", @"高"][i], self, @selector(editNumber:));
        measure.tag = i;
        [measurements addObject:measure];
    }
    self.measurements = measurements;
    self.values = [[UIStackView alloc] initWithArrangedSubviews:measurements];
    self.mode = WTInspectorButton(@"保存", self, @selector(toggleMode));
    UIButtonConfiguration *primary = [UIButtonConfiguration filledButtonConfiguration];
    primary.title = @"保存";
    primary.cornerStyle = UIButtonConfigurationCornerStyleMedium;
    self.mode.configuration = primary;
    self.swap = WTInspectorButton(@"换位", self, @selector(swapKey));
    self.reset = WTInspectorButton(@"重置", self, @selector(resetKey));
    self.resetPage = WTInspectorButton(@"整页重置", self, @selector(resetLayout));
    self.actions = [[UIStackView alloc] initWithArrangedSubviews:@[self.mode, self.swap, self.reset, self.resetPage]];
    self.swapScope = WTInspectorButton(@"中英 26 键", self, @selector(toggleSwapScope));
    self.swapActions = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.swapScope, WTInspectorButton(@"颜色跟键", self, @selector(commitSwap)),
        WTInspectorButton(@"颜色留位", self, @selector(confirmColorSwap)),
        WTInspectorButton(@"取消", self, @selector(cancelSwap))]];
    self.numberRow = [[UIStackView alloc] initWithArrangedSubviews:@[
        WTInspectorButton(@"取消", self, @selector(cancelNumber)), WTInspectorButton(@"退格", self, @selector(backspace)),
        WTInspectorButton(@"应用", self, @selector(applyNumber))]];
    NSMutableArray *digitRows = [NSMutableArray new];
    for (NSArray *row in @[@[@"1", @"2", @"3", @"4", @"5", @"6"], @[@"7", @"8", @"9", @"0", @"."]]) {
        NSMutableArray *digits = [NSMutableArray new];
        for (NSString *digit in row) {
            UIButton *button = WTInspectorButton(digit, self, @selector(digitPressed:));
            [digits addObject:button];
        }
        [digitRows addObject:[[UIStackView alloc] initWithArrangedSubviews:digits]];
    }
    self.digitRows = digitRows;
    NSArray *rows = [@[self.values, self.actions, self.swapActions] arrayByAddingObjectsFromArray:[self.digitRows arrayByAddingObject:self.numberRow]];
    for (UIStackView *row in rows) {
        row.distribution = UIStackViewDistributionFillEqually;
        row.spacing = 4;
    }
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:[@[self.status] arrayByAddingObjectsFromArray:rows]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.distribution = UIStackViewDistributionFillProportionally;
    stack.spacing = 2;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:self.topAnchor constant:4],
        [stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-4],
        [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:8],
        [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-8]
    ]];
    [self refresh];
    return self;
}

- (void)digitPressed:(UIButton *)button {
    [self appendNumber:button.currentTitle];
}

- (void)selectPanel:(UIView *)panel key:(NSString *)key {
    if (self.swapping && self.panel == panel && self.selectedKey && key && ![self.selectedKey isEqual:key]) {
        WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
        NSDictionary *roles = WTQWERTYKeyRoles(state.views.allKeys);
        NSString *first = WTKeySwapRole(self.selectedKey), *second = WTKeySwapRole(key);
        self.canLinkSwap = first && second && ![first isEqual:second] &&
                           [roles[first] isEqual:self.selectedKey] && [roles[second] isEqual:key];
        self.linkedSwap = self.canLinkSwap;
        self.swapTarget = key;
        self.confirmingColors = NO;
        [self refresh];
        return;
    } else if (self.panel != panel) {
        self.swapping = NO;
        self.swapTarget = nil;
    }
    if (self.swapping && self.swapTarget) return;
    self.panel = panel;
    self.selectedKey = key;
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    WTKeyLayoutPublishSelection(state.identifier, key, key ? WTLayoutKeyCaption(state.views[key]) : nil);
    [self refresh];
}

- (void)refresh {
    WTNativePanelKeys *state = objc_getAssociatedObject(self.panel, &WTPanelStateKey);
    UIView *key = self.selectedKey ? state.views[self.selectedKey] : nil;
    self.numberRow.hidden = self.editingField < 0;
    for (UIStackView *row in self.digitRows) row.hidden = self.editingField < 0;
    self.actions.hidden = self.editingField >= 0 || self.swapTarget != nil;
    self.values.hidden = self.trying || self.editingField >= 0 || self.swapTarget != nil;
    self.swapActions.hidden = self.swapTarget == nil;
    self.swapScope.enabled = self.canLinkSwap && !self.confirmingColors;
    [self.swapScope setTitle:self.linkedSwap ? @"中英 26 键" : @"当前面板" forState:UIControlStateNormal];
    UIButton *follow = (UIButton *)self.swapActions.arrangedSubviews[1];
    UIButton *stay = (UIButton *)self.swapActions.arrangedSubviews[2];
    follow.enabled = !self.confirmingColors;
    [stay setTitle:self.confirmingColors ? @"确认换位" : @"颜色留位" forState:UIControlStateNormal];
    self.swap.enabled = key && !self.trying;
    self.reset.enabled = key && !self.trying;
    self.resetPage.enabled = state && !self.trying;
    UIButtonConfiguration *configuration = self.mode.configuration;
    configuration.title = self.trying ? @"继续编辑" : @"保存";
    self.mode.configuration = configuration;
    CGRect frame = key.frame;
    CGRect native = self.selectedKey ? state.nativeFrames[self.selectedKey].CGRectValue : CGRectZero;
    CGFloat metrics[] = {frame.origin.x, frame.origin.y, frame.size.width, frame.size.height};
    CGFloat defaults[] = {native.origin.x, native.origin.y, native.size.width, native.size.height};
    for (NSUInteger i = 0; i < self.measurements.count; i++) {
        UIButton *button = self.measurements[i];
        NSString *prefix = @[@"X", @"Y", @"宽", @"高"][i];
        NSString *caption = key ? [NSString stringWithFormat:@"%@ %.1f\n默认 %.1f", prefix, metrics[i], defaults[i]] : prefix;
        button.titleLabel.numberOfLines = 2;
        button.titleLabel.textAlignment = NSTextAlignmentCenter;
        [button setTitle:caption forState:UIControlStateNormal];
        button.accessibilityLabel = caption;
        button.enabled = key != nil;
    }
    if (self.editingField >= 0) self.status.text = [NSString stringWithFormat:@"%@ %@ pt · 原始 %.1f pt",
        @[@"X", @"Y", @"宽度", @"高度"][self.editingField], self.number.length ? self.number : @"—", defaults[self.editingField]];
    else if (self.trying) self.status.text = @"在上方试打 · 布局已保存";
    else if (self.confirmingColors) self.status.text = @"颜色留在原位置，同时更新这两个键的配色设置。";
    else if (self.swapTarget) self.status.text = [NSString stringWithFormat:@"%@ ↔ %@：选择颜色如何处理",
        WTLayoutKeyCaption(key), WTLayoutKeyCaption(state.views[self.swapTarget])];
    else if (self.swapping) self.status.text = @"点另一个键，与选中键交换";
    else self.status.text = key ? WTLayoutKeyCaption(key) : @"点选按键，或拖动按键调整位置";
}

- (void)toggleMode {
    self.trying = !self.trying;
    self.swapping = NO;
    [self refresh];
    [objc_getAssociatedObject(self.panel, &WTSelectionViewKey) refresh];
}

- (void)swapKey {
    self.swapping = !self.swapping;
    [self refresh];
}

- (void)toggleSwapScope {
    self.linkedSwap = !self.linkedSwap;
    [self refresh];
}

- (void)cancelSwap {
    self.swapping = NO;
    self.swapTarget = nil;
    self.confirmingColors = NO;
    [self refresh];
}

- (void)commitSwap {
    NSString *target = self.swapTarget;
    if (!target || !WTSaveSwap(self.panel, self.selectedKey, target, self.linkedSwap, self.confirmingColors)) return;
    [self cancelSwap];
    [self selectPanel:self.panel key:target];
    [objc_getAssociatedObject(self.panel, &WTSelectionViewKey) refresh];
}

- (void)confirmColorSwap {
    if (self.confirmingColors) [self commitSwap];
    else {
        self.confirmingColors = YES;
        [self refresh];
    }
}

- (void)resetKey {
    WTNativePanelKeys *state = objc_getAssociatedObject(self.panel, &WTPanelStateKey);
    if (!state || !self.selectedKey) return;
    NSMutableDictionary *layout = WTEditableLayoutMap(WTLayouts[state.identifier], state);
    [layout removeObjectForKey:self.selectedKey];
    CGRect restored = state.nativeFrames[self.selectedKey].CGRectValue;
    for (NSString *other in layout.allKeys) {
        if (!state.views[other]) continue;
        CGRect changed = WTLayoutScale(WTKeyLayoutRect(layout[other]), self.panel.bounds);
        CGRect native = state.nativeFrames[other].CGRectValue;
        if (!WTKeyOverlapAllowed(restored, changed, restored, native)) [layout removeObjectForKey:other];
    }
    if (WTSavePanelChanges(self.panel, layout, YES, self.selectedKey)) {
        self.swapping = NO;
        [self refresh];
        [objc_getAssociatedObject(self.panel, &WTSelectionViewKey) refresh];
    }
}

- (void)resetLayout {
    if (WTSavePanelChanges(self.panel, @{}, YES, nil)) {
        self.swapping = NO;
        [self refresh];
        [objc_getAssociatedObject(self.panel, &WTSelectionViewKey) refresh];
    }
}

- (void)editNumber:(UIButton *)button {
    self.editingField = button.tag;
    self.swapping = NO;
    self.number = [NSMutableString new];
    [self refresh];
    [objc_getAssociatedObject(self.panel, &WTSelectionViewKey) refresh];
}

- (void)appendNumber:(NSString *)digit {
    if (self.number.length >= 7 || ([digit isEqual:@"."] && [self.number containsString:@"."])) return;
    [self.number appendString:digit];
    [self refresh];
}

- (void)backspace {
    if (self.number.length) [self.number deleteCharactersInRange:NSMakeRange(self.number.length - 1, 1)];
    [self refresh];
}

- (void)cancelNumber {
    self.editingField = -1;
    [self refresh];
    [objc_getAssociatedObject(self.panel, &WTSelectionViewKey) refresh];
}

- (void)applyNumber {
    if (!self.selectedKey || self.editingField < 0 || !self.number.length || [self.number isEqual:@"."]) return;
    WTNativePanelKeys *state = objc_getAssociatedObject(self.panel, &WTPanelStateKey);
    UIView *key = state.views[self.selectedKey];
    if (!key) return;
    CGRect frame = key.frame;
    CGFloat value = self.number.doubleValue;
    switch (self.editingField) {
        case 0: frame.origin.x = value; break;
        case 1: frame.origin.y = value; break;
        case 2: frame.size.width = value; break;
        case 3: frame.size.height = value; break;
    }
    if (WTSaveKeyFrame(self.panel, self.selectedKey, frame)) [self cancelNumber];
}

@end

@implementation WTKeySelectionView

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.outline = [UIView new];
    self.outline.userInteractionEnabled = NO;
    self.outline.layer.borderWidth = 2;
    self.outline.layer.cornerRadius = 4;
    [self addSubview:self.outline];
    self.handle = [UIView new];
    self.handle.backgroundColor = UIColor.systemBlueColor;
    self.handle.userInteractionEnabled = NO;
    self.handle.layer.cornerRadius = 5;
    [self addSubview:self.handle];
    return self;
}

- (void)refresh {
    WTNativePanelKeys *state = objc_getAssociatedObject(self.panel, &WTPanelStateKey);
    UIView *key = WTInspector.panel == self.panel && WTInspector.selectedKey ? state.views[WTInspector.selectedKey] : nil;
    self.hidden = !WTEditing || !WTInspector || WTInspector.trying || !WTPanelVisible(self.panel);
    self.outline.hidden = !key;
    self.handle.hidden = !key || WTInspector.editingField >= 0;
    self.outline.frame = key.frame;
    self.outline.layer.borderColor = UIColor.systemBlueColor.CGColor;
    self.handle.frame = CGRectMake(CGRectGetMaxX(key.frame) - 10, CGRectGetMaxY(key.frame) - 10, 10, 10);
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.draggedKey || touches.count != 1 || WTInspector.editingField >= 0 || WTInspector.swapTarget) return;
    UITouch *touch = touches.anyObject;
    CGPoint point = [touch locationInView:self.panel];
    WTNativePanelKeys *state = objc_getAssociatedObject(self.panel, &WTPanelStateKey);
    NSString *selected = WTInspector.panel == self.panel ? WTInspector.selectedKey : nil;
    NSString *pressed = WTNearestKey(state.views, point, YES);
    if (selected && !self.handle.hidden && CGRectContainsPoint(CGRectInset(self.handle.frame, -4, -4), point)) {
        pressed = selected;
        self.resizing = YES;
    }
    if (!pressed) return;
    if (WTInspector.swapping) {
        [WTInspector selectPanel:self.panel key:pressed];
        self.resizing = NO;
        [self refresh];
        return;
    }
    [WTInspector selectPanel:self.panel key:pressed];
    self.draggedKey = state.views[pressed];
    self.startFrame = self.draggedKey.frame;
    self.moved = NO;
    [self refresh];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.draggedKey) return;
    UITouch *touch = touches.anyObject;
    CGPoint before = [touch previousLocationInView:self.panel], now = [touch locationInView:self.panel];
    CGRect frame = self.draggedKey.frame;
    CGRect bounds = self.panel.bounds;
    if (self.resizing) {
        frame.size.width = MIN(CGRectGetMaxX(bounds) - frame.origin.x, MAX(18, frame.size.width + now.x - before.x));
        frame.size.height = MIN(CGRectGetMaxY(bounds) - frame.origin.y, MAX(22, frame.size.height + now.y - before.y));
    } else {
        frame.origin.x = MIN(CGRectGetMaxX(bounds) - frame.size.width, MAX(CGRectGetMinX(bounds), frame.origin.x + now.x - before.x));
        frame.origin.y = MIN(CGRectGetMaxY(bounds) - frame.size.height, MAX(CGRectGetMinY(bounds), frame.origin.y + now.y - before.y));
    }
    self.draggedKey.frame = frame;
    WTNativePanelKeys *state = objc_getAssociatedObject(self.panel, &WTPanelStateKey);
    state.replacementButtons[WTInspector.selectedKey].frame = frame;
    self.moved = YES;
    [WTInspector refresh];
    [self refresh];
}

- (void)finishDrag:(BOOL)save {
    UIView *key = self.draggedKey;
    if (!key) return;
    CGRect end = key.frame;
    key.frame = self.startFrame;
    self.draggedKey = nil;
    self.resizing = NO;
    if (!self.moved || !save || WTSaveKeyFrame(self.panel, WTInspector.selectedKey, end)) [WTInspector refresh];
    WTNativePanelKeys *state = objc_getAssociatedObject(self.panel, &WTPanelStateKey);
    if (WTInspector.selectedKey) state.replacementButtons[WTInspector.selectedKey].frame = key.frame;
    [self refresh];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self finishDrag:YES]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self finishDrag:NO]; }

@end

static void WTLayoutPanel(UIView *panel, SEL selector) {
    WTNativePanelKeys *previous = objc_getAssociatedObject(panel, &WTPanelStateKey);
    WTKeySelectionView *overlay = objc_getAssociatedObject(panel, &WTSelectionViewKey);
    if (overlay.draggedKey) { [overlay refresh]; return; }
    for (NSString *key in previous.appliedFrames) {
        UIView *view = previous.views[key];
        if (CGRectEqualToRect(view.frame, previous.appliedFrames[key].CGRectValue)) view.frame = previous.nativeFrames[key].CGRectValue;
    }
    WTNativePanelLayout(panel, selector);
    id layout = WTObject(panel, NSSelectorFromString(@"layout"));
    NSInteger kind = WTIntegerProperty(layout, NSSelectorFromString(@"panelType"));
    NSDictionary *keys = WTEditableKeys(panel);
    for (NSString *old in previous.removed) {
        UIView *view = previous.views[old];
        if (!WTNativeKeyAtPoint || kind == NSNotFound || keys[old] != view || CGRectIsEmpty(panel.bounds))
            WTSetRemoved(view, NO);
    }
    if (!WTNativeKeyAtPoint || kind == NSNotFound || !keys.count || CGRectIsEmpty(panel.bounds)) {
        [WTCustomInputPanels removeObject:panel];
        [previous.replacementButtons.allValues makeObjectsPerformSelector:@selector(removeFromSuperview)];
        for (UIView *oldKey in previous.views.allValues) WTDecorateKeyForeground(oldKey, NO, nil);
        WTUpdateSkinLayers(panel.layer, nil, nil, -1);
        if (previous.appliedFrames.count || previous.touchFrames.count || previous.removed.count || previous.replacementButtons.count)
            WTInvalidateNativeHitMap(panel);
        objc_setAssociatedObject(panel, &WTPanelStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        overlay.hidden = YES;
        return;
    }
    WTNativePanelKeys *state = [WTNativePanelKeys new];
    state.identifier = [NSString stringWithFormat:@"%ld", (long)kind];
    state.views = keys;
    if ([previous.identifier isEqual:state.identifier]) {
        state.previewChrome = previous.previewChrome;
        state.plainPanelClean = previous.plainPanelClean && [previous.views isEqualToDictionary:keys];
        state.capScaleSettings = previous.capScaleSettings;
        state.capScales = previous.capScales;
        state.capCells = previous.capCells;
        state.capCellFrames = previous.capCellFrames;
        state.capCellBounds = previous.capCellBounds;
    }
    if (previous.previewSourceFrames) {
        state.previewBounds = previous.previewBounds;
        state.previewSourceFrames = previous.previewSourceFrames;
        state.previewGeometry = previous.previewGeometry;
    }
    if (WTEditing || WTKeyExtras.count) {
        if (!WTActionTemplates) WTActionTemplates = [NSMutableDictionary new];
        NSMutableDictionary *catalog = [NSMutableDictionary new];
        for (NSString *key in keys) {
            if (!WTActionTemplates[key] && WTActionTemplates.count < 512) {
                UIView *view = keys[key];
                id item = WTObject(view, NSSelectorFromString(@"item"));
                WTActionTemplate *template = [WTActionTemplate new];
                template.config = WTObject(item, NSSelectorFromString(@"config"));
                template.viewClass = object_getClass(view);
                template.tag = WTIntegerProperty(item, @selector(tag));
                if (template.config && template.tag != NSNotFound) WTActionTemplates[key] = template;
            }
            if (WTEditing) catalog[key] = WTLayoutKeyCaption(keys[key]);
        }
        if (catalog.count) WTKeyLayoutPublishCatalog(catalog);
    }
    state.appliedFrames = previous.appliedFrames;
    state.removed = previous.removed;
    state.touchFrames = previous.touchFrames ?: @{};
    state.replacementButtons = previous.replacementButtons;
    NSMutableDictionary *frames = [NSMutableDictionary new];
    for (NSString *key in keys) frames[key] = [NSValue valueWithCGRect:[keys[key] frame]];
    state.nativeFrames = frames;
    objc_setAssociatedObject(panel, &WTPanelStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTApplyPanelFrames(panel, YES);
    if ([WTLayoutThemeSettings[WTEnabled] boolValue]) {
        for (NSString *key in keys) {
            NSString *source = state.colorSources[key] ?: key;
            NSString *previousSource = previous.colorSources[key] ?: key;
            if (previous.views[key] != keys[key] || ![previous.identifier isEqual:state.identifier] ||
                ![source isEqual:previousSource]) WTRefreshKeyAppearance(keys[key]);
        }
    }
    if (WTEditing && WTInspector && WTPanelVisible(panel)) {
        if (!WTPanelVisible(WTInspector.panel)) [WTInspector selectPanel:panel key:nil];
        if (!overlay) {
            overlay = [[WTKeySelectionView alloc] initWithFrame:panel.bounds];
            overlay.panel = panel;
            [panel addSubview:overlay];
            objc_setAssociatedObject(panel, &WTSelectionViewKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [panel bringSubviewToFront:overlay];
    }
    [overlay refresh];
}

// Resolve physical input regions before choosing the closest key. Appearance
// scaling does not modify these rectangles; a deliberately trimmed hit area
// must not win just because its full native key frame contains the point.
static NSString *WTNearestInputKey(WTNativePanelKeys *state, CGPoint point) {
    NSString *nearest = nil;
    CGFloat best = CGFLOAT_MAX;
    for (NSString *key in state.views) {
        UIView *view = state.views[key];
        if (state.removed[key] || view.hidden || view.alpha < .05) continue;
        NSValue *area = state.touchFrames[key];
        CGRect hit = area ? area.CGRectValue : view.frame;
        if (!CGRectContainsPoint(hit, point)) continue;
        CGFloat dx = CGRectGetMidX(view.frame) - point.x, dy = CGRectGetMidY(view.frame) - point.y;
        CGFloat distance = dx*dx + dy*dy;
        if (distance < best || (distance == best && [key compare:nearest] == NSOrderedAscending)) {
            nearest = key;
            best = distance;
        }
    }
    return nearest;
}

static UIView *WTPanelHit(UIView *panel, SEL selector, CGPoint point, UIEvent *event) {
    if (!WTEditing && !WTCustomInputPanels.count)
        return WTNativePanelHit(panel, selector, point, event);
    WTKeySelectionView *overlay = objc_getAssociatedObject(panel, &WTSelectionViewKey);
    if (overlay && !overlay.hidden && WTEditing && !WTInspector.trying) {
        UIView *view = [overlay hitTest:[overlay convertPoint:point fromView:panel] withEvent:event];
        if (view) return view;
    }
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    // The ordinary UIKit route is enough unless this panel has replacement
    // controls or deliberately blank key positions.
    if (!state.removed.count && !state.replacementButtons.count)
        return WTNativePanelHit(panel, selector, point, event);
    if (panel.userInteractionEnabled && !panel.hidden && panel.alpha >= .05 && [panel pointInside:point withEvent:event]) {
        NSString *nearest = WTNearestInputKey(state, point);
        if (!nearest) for (NSString *key in state.removed) {
            UIView *removed = state.views[key];
            if (removed && CGRectContainsPoint(removed.frame, point)) return nil;
        }
        UIView *button = nearest ? state.replacementButtons[nearest] : nil;
        if ([button isKindOfClass:UIButton.class]) {
            UIView *hit = [button hitTest:[button convertPoint:point fromView:panel] withEvent:event];
            if (hit) return hit;
        }
    }
    return WTNativePanelHit(panel, selector, point, event);
}

static UIView *WTResolveLayoutHit(id layout, SEL selector, CGPoint point, UIEvent *event, UIView **original) {
    // Preserve native touch/cancellation/slide arbitration, including for
    // panels with custom rules. Never bypass the original resolver completely.
    UIView *native = WTNativeKeyAtPoint(layout, selector, point, event);
    if (original) *original = native;
    if (!NSThread.isMainThread || !WTCustomInputPanels.count) return native;
    UIView *panel = WTObject(layout, NSSelectorFromString(@"layoutDelegate"));
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    if (!state.removed.count && !state.appliedFrames.count && !state.replacementButtons.count && !state.touchFrames.count)
        return native;
    NSString *key = WTLayoutKeyID(native);
    if (native && (!key || state.views[key] != native)) {
        // Another native key view or accessory not represented by the
        // catalog may implement special interaction. Do not reinterpret it.
        return native;
    }
    WTTouchRoute route;
    WTNativeHit nativeHit = WTNativeHitNone;
    if (native) {
        NSValue *area = state.touchFrames[key];
        CGRect physical = native.frame;
        if (state.removed[key] || state.replacementButtons[key] || native.hidden || native.alpha < .05 ||
            (area && !CGRectContainsPoint(area.CGRectValue, point))) nativeHit = WTNativeHitBlocked;
        else if (CGRectContainsPoint(area ? area.CGRectValue : physical, point)) nativeHit = WTNativeHitPhysical;
        else if (state.appliedFrames[key]) {
            CGFloat dx = MAX(0, MAX(CGRectGetMinX(physical)-point.x, point.x-CGRectGetMaxX(physical)));
            CGFloat dy = MAX(0, MAX(CGRectGetMinY(physical)-point.y, point.y-CGRectGetMaxY(physical)));
            nativeHit = WTAllowMovedNativeEdge(dx,dy,area != nil) ? WTNativeHitMovedEdge : WTNativeHitBlocked;
        } else nativeHit = WTNativeHitFuzzy;
    }
    if (nativeHit == WTNativeHitPhysical) return native;
    NSString *nearest = WTNearestInputKey(state, point);
    BOOL explicitlyBlank = NO;
    if (!nearest) for (NSString *removed in state.removed) {
        UIView *view = state.views[removed];
        if (view && CGRectContainsPoint(view.frame, point)) { explicitlyBlank = YES; break; }
    }
    UIView *replacement = nearest ? state.replacementButtons[nearest] : nil;
    BOOL claimCustomized = nearest && (replacement || state.touchFrames[nearest] || state.appliedFrames[nearest]);
    route = WTTouchRouteForHit(nativeHit, nearest != nil, claimCustomized, explicitlyBlank);
    if (route == WTKeepNativeHit) return native;
    if (route == WTBlankHit) return nil;
    if (replacement) return [replacement isKindOfClass:WTKeyViewClass] ? replacement : nil;
    return state.views[nearest];
}

static UIView *WTLayoutHit(id layout, SEL selector, CGPoint point, UIEvent *event) {
    BOOL trace = WTDetailedDiagnosticsEnabled() && NSThread.isMainThread && event.type == UIEventTypeTouches && event != nil;
    CFTimeInterval started = trace ? CACurrentMediaTime() : 0;
    __autoreleasing UIView *native = nil;
    UIView *view = WTResolveLayoutHit(layout, selector, point, event, trace ? &native : NULL);
    if (!WTEditing && WTUsesClickGroups() && event && event.type == UIEventTypeTouches &&
        [view isKindOfClass:WTKeyViewClass]) WTNoteClickKey(view, WTLayoutKeyID(view), YES);
    if (trace) {
        // Diagnostic mode only. These are hit-resolution calls, not committed
        // keystrokes. Never record key names, positions, input or documents.
        static NSUInteger calls, stockMiss, resultMiss, replaced, blocked;
        static CFTimeInterval first, worst;
        CFTimeInterval now = CACurrentMediaTime();
        if (!calls) first = started;
        if (now-first > 15 && calls < 200) {
            calls = stockMiss = resultMiss = replaced = blocked = 0; first = started; worst = 0;
        }
        ++calls;
        stockMiss += native == nil; resultMiss += view == nil;
        replaced += native != view; blocked += native != nil && view == nil;
        worst = MAX(worst, now-started);
        if (calls >= 200 || (now-first >= 5 && calls >= 40)) {
            WTTrace(@"触点解析（非按键提交数） 回调=%lu 原生空=%lu 最终空=%lu 改判=%lu 拦截=%lu 最慢=%.2fms",
                (unsigned long)calls, (unsigned long)stockMiss, (unsigned long)resultMiss,
                (unsigned long)replaced, (unsigned long)blocked, worst*1000);
            calls = stockMiss = resultMiss = replaced = blocked = 0; worst = 0;
        }
    }
    return view;
}

static void WTRootLayout(UIView *root, SEL selector) {
    WTNativeRootLayout(root, selector);
    if (!WTInspector || root != WTEditorRoot || WTInspector.superview != root) return;
    UIView *main = WTObject(root, NSSelectorFromString(@"mainView"));
    UIView *accessory = WTObject(root, NSSelectorFromString(@"accessoryView"));
    CGFloat height = WTInspector.bounds.size.height;
    if (main.superview != root || CGRectIsEmpty(main.frame) || CGRectGetMinY(main.frame) < height - 1) return;
    main.center = CGPointMake(main.center.x, main.center.y - height);
    if (accessory.superview == root && CGRectGetMinY(accessory.frame) >= height - 1)
        accessory.center = CGPointMake(accessory.center.x, accessory.center.y - height);
    WTInspector.frame = CGRectMake(0, CGRectGetMaxY(main.frame), root.bounds.size.width, height);
    [root bringSubviewToFront:WTInspector];
}

static BOOL WTSetInspector(UIView *root, UIView *inspector) {
    SEL selector = NSSelectorFromString(@"setDebugAccessoryView:");
    Method method = root ? class_getInstanceMethod(object_getClass(root), selector) : NULL;
    if (!method || strcmp(method_getTypeEncoding(method), "v24@0:8@16") != 0) return NO;
    ((void (*)(id, SEL, UIView *))objc_msgSend)(root, selector, inspector);
    [root setNeedsLayout];
    return YES;
}

void WTRefreshPanels(UIView *view) {
    if ([view isKindOfClass:WTPanelClass]) [view setNeedsLayout];
    for (UIView *child in view.subviews) WTRefreshPanels(child);
}

void WTCloseKeyLayoutEditor(void) {
    BOOL wasEditing = WTEditing || WTInspector != nil;
    WTEditing = NO;
    UIView *root = WTEditorRoot;
    WTKeySelectionView *overlay = objc_getAssociatedObject(WTInspector.panel, &WTSelectionViewKey);
    [overlay finishDrag:NO];
    overlay.hidden = YES;
    if (WTInspector && WTObject(root, NSSelectorFromString(@"debugAccessoryView")) == WTInspector)
        WTSetInspector(root, nil);
    WTInspector = nil;
    if (wasEditing) WTRefreshPanels(root);
    WTEditorRoot = nil;
}

void WTUpdateKeyLayoutEditor(UIViewController *controller, UIView *input, NSDictionary *settings, BOOL editing) {
    UIView *root = input;
    Class rootClass = NSClassFromString(@"WBRootInputView");
    while (root && ![root isKindOfClass:rootClass]) root = root.superview;
    if (root != WTEditorRoot) WTCloseKeyLayoutEditor();
    BOOL changed = WTLayoutInputsChanged(WTLayoutThemeSettings, settings);
    WTLayouts = settings[WTKeyLayouts];
    WTReplacementTexts = settings[WTKeyReplacementText];
    WTLinkedFrames = settings[WTLinkedKeyLayouts];
    WTKeyExtras = settings[WTKeyAppearance];
    WTSwaps = settings[WTKeySwaps];
    WTUseLayoutSettings(settings);
    WTLayoutController = [controller isKindOfClass:UIInputViewController.class] ? (UIInputViewController *)controller : nil;
    WTEditorRoot = root;
    if (!editing && WTInspector) {
        WTCloseKeyLayoutEditor();
        WTEditorRoot = root;
    }
    if (editing && !WTInspector && root.window && controller.viewIfLoaded.window && WTNativeRootLayout &&
        WTNativePanelLayout && WTNativePanelHit && WTNativeKeyAtPoint && !WTObject(root, NSSelectorFromString(@"debugAccessoryView"))) {
        WTKeyInspector *inspector = [[WTKeyInspector alloc] initWithFrame:CGRectMake(0, 0, root.bounds.size.width, 148)];
        if (WTSetInspector(root, inspector)) {
            WTInspector = inspector;
            WTEditing = YES;
            changed = YES;
        }
    }
    if (changed) WTRefreshPanels(root);
    // Main input layout finalizes toolbar/Logo overlays after child panel layout.
    // One coalesced sample, and no publication unless visible appearance changed.
    if (!WTEditing && WTLatestPreviewPanel && !WTChromeResampleQueued) {
        WTChromeResampleQueued=YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            WTChromeResampleQueued=NO;
            UIView *panel=WTLatestPreviewPanel;
            WTNativePanelKeys *state=objc_getAssociatedObject(panel,&WTPanelStateKey);
            if (!state.previewEffectiveFrames.count || !WTPanelVisible(panel)) return;
            NSDictionary *chrome=WTObservedPreviewChrome(panel,state);
            if (chrome && ![state.previewChrome isEqual:chrome]) {
                state.previewChrome=chrome;
                WTPublishPanelAppearance(panel,state,state.previewEffectiveFrames);
            }
        });
    }
}

static IMP WTInstallPointMethod(Class type, SEL selector, IMP replacement) {
    Method method = type ? class_getInstanceMethod(type, selector) : NULL;
    if (!method || strcmp(method_getTypeEncoding(method), "@40@0:8{CGPoint=dd}16@32") != 0) return NULL;
    return WTReplaceMethod(type, selector, replacement, '@', 4);
}

void WTInstallKeyLayoutEditor(void) {
    WTKeyViewClass = NSClassFromString(@"WBKeyView");
    Ivar sub = WTKeyViewClass ? class_getInstanceVariable(WTKeyViewClass, "_subLabel") : NULL;
    if (sub && strcmp(ivar_getTypeEncoding(sub), "@\"WBLabel\"") == 0) WTNativeSubLabelIvar = sub;
    Class manager = NSClassFromString(@"WBRootViewManager");
    SEL hintGate = NSSelectorFromString(@"shouldShowUpTitleForKeyView:");
    Method gate = manager ? class_getInstanceMethod(manager, hintGate) : NULL;
    if (WTNativeSubLabelIvar && gate && strcmp(method_getTypeEncoding(gate), "B24@0:8@16") == 0)
        WTOriginalShouldShowUpTitle = (BOOL (*)(id, SEL, UIView *))WTReplaceMethod(manager, hintGate,
            (IMP)WTObserveShouldShowUpTitle, 'B', 3);
    WTPanelClass = NSClassFromString(@"WBCommonPanelView");
    Class layout = NSClassFromString(@"WBPanelLayout");
    WTNativeRootLayout = (void (*)(UIView *, SEL))WTReplaceMethod(NSClassFromString(@"WBRootInputView"),
        @selector(layoutSubviews), (IMP)WTRootLayout, 'v', 2);
    WTNativePanelLayout = (void (*)(UIView *, SEL))WTReplaceMethod(WTPanelClass,
        @selector(layoutSubviews), (IMP)WTLayoutPanel, 'v', 2);
    WTNativePanelHit = (UIView *(*)(UIView *, SEL, CGPoint, UIEvent *))WTInstallPointMethod(WTPanelClass,
        @selector(hitTest:withEvent:), (IMP)WTPanelHit);
    WTNativeKeyAtPoint = (UIView *(*)(id, SEL, CGPoint, UIEvent *))WTInstallPointMethod(layout,
        NSSelectorFromString(@"viewForPoint:event:"), (IMP)WTLayoutHit);
    WTLog(@"布局回调 根视图=%d 面板=%d 选键=%d 触控=%d", WTNativeRootLayout != NULL,
          WTNativePanelLayout != NULL, WTNativePanelHit != NULL, WTNativeKeyAtPoint != NULL);
    WTLog(@"预览上标观测 实际子标签=%d 原生显示开关=%d", WTNativeSubLabelIvar != NULL, WTOriginalShouldShowUpTitle != NULL);
}
