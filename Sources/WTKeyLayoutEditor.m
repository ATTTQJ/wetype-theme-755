#import "WTKeyLayout.h"
#import "WTTheme.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#import <string.h>
#import <QuartzCore/QuartzCore.h>

@interface WTNativePanelKeys : NSObject
@property(nonatomic, copy) NSString *identifier;
@property(nonatomic, copy) NSDictionary<NSString *, UIView *> *views;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *nativeFrames;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *appliedFrames;
@property(nonatomic, copy) NSDictionary<NSString *, NSString *> *frameSources;
@property(nonatomic, copy) NSDictionary<NSString *, NSString *> *colorSources;
@property(nonatomic, copy) NSDictionary<NSString *, UIView *> *replacementButtons;
@property(nonatomic) CGRect previewBounds;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *previewSourceFrames;
@property(nonatomic, copy) NSDictionary<NSString *, NSArray *> *previewGeometry;
@end

@implementation WTNativePanelKeys
@end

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
static __weak UIInputViewController *WTLayoutController;
static __weak UIView *WTEditorRoot;
static WTKeyInspector *WTInspector;
static BOOL WTEditing;
static char WTPanelStateKey, WTSelectionViewKey, WTReplacementStamp, WTForegroundAlpha, WTKeyShadowLayer, WTAliasDestination;
static Class WTKeyViewClass, WTPanelClass;
static void (*WTNativePanelLayout)(UIView *, SEL);
static void (*WTNativeRootLayout)(UIView *, SEL);
static UIView *(*WTNativeKeyAtPoint)(id, SEL, CGPoint, UIEvent *);
static UIView *(*WTNativePanelHit)(UIView *, SEL, CGPoint, UIEvent *);

static NSString *WTNearestKey(NSDictionary<NSString *, UIView *> *views, CGPoint point, BOOL includeDisabled) {
    NSString *nearest = nil;
    CGFloat best = CGFLOAT_MAX;
    for (NSString *key in views) {
        UIView *view = views[key];
        if ((!includeDisabled && !view.userInteractionEnabled) || view.hidden || !CGRectContainsPoint(view.frame, point)) continue;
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
    NSInteger tag = WTIntegerProperty(WTObject(view, NSSelectorFromString(@"item")), @selector(tag));
    NSString *name = WTLayoutKeyName(view);
    return name.length && tag != NSNotFound ? [NSString stringWithFormat:@"%ld:%@", (long)tag, name] : nil;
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
        if (![view isKindOfClass:WTKeyViewClass] || objc_getAssociatedObject(view, &WTReplacementStamp) || view.hidden || view.alpha < .05 ||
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

static CGRect WTLayoutScale(CGRect rect, CGRect bounds) {
    return CGRectMake(bounds.origin.x + rect.origin.x * bounds.size.width,
                      bounds.origin.y + rect.origin.y * bounds.size.height,
                      rect.size.width * bounds.size.width, rect.size.height * bounds.size.height);
}

static CGRect WTLayoutNormalize(CGRect frame, CGRect bounds) {
    return CGRectMake((frame.origin.x - bounds.origin.x) / bounds.size.width,
                      (frame.origin.y - bounds.origin.y) / bounds.size.height,
                      frame.size.width / bounds.size.width, frame.size.height / bounds.size.height);
}

static BOOL WTFramesFit(NSDictionary<NSString *, NSValue *> *frames, NSDictionary<NSString *, NSValue *> *native,
                        NSSet<NSString *> *changed, CGRect bounds) {
    for (NSString *key in changed) {
        CGRect rect = frames[key].CGRectValue;
        if (rect.size.width < 18 || rect.size.height < 22 || !CGRectContainsRect(CGRectInset(bounds, -.01, -.01), rect)) return NO;
        for (NSString *other in frames) {
            if ([other isEqual:key]) continue;
            if (!WTKeyOverlapAllowed(rect, frames[other].CGRectValue, native[key].CGRectValue, native[other].CGRectValue)) return NO;
        }
    }
    return YES;
}

static void WTExchange(NSMutableDictionary *values, NSString *left, NSString *right) {
    id previous = values[left];
    values[left] = values[right];
    values[right] = previous;
}

static NSDictionary<NSString *, NSValue *> *WTResolveFrames(UIView *panel, WTNativePanelKeys *state, NSDictionary *layout,
                    NSDictionary *linked, NSArray<NSDictionary *> *swaps, NSDictionary *requiredSwap, BOOL publish) {
    NSMutableDictionary *frames = [state.nativeFrames mutableCopy];
    NSMutableSet *changed = [NSMutableSet new];
    for (NSString *key in state.views) {
        CGRect rect = WTKeyLayoutRect(layout[key]);
        if (CGRectIsNull(rect)) continue;
        frames[key] = [NSValue valueWithCGRect:WTLayoutScale(rect, panel.bounds)];
        [changed addObject:key];
    }
    if (!WTFramesFit(frames, state.nativeFrames, changed, panel.bounds)) return nil;
    NSArray *keys = state.views.allKeys;
    NSDictionary *roles = swaps.count ? WTQWERTYKeyRoles(keys) : nil;
    NSMutableSet *paired = [NSMutableSet new];
    for (NSDictionary *swap in swaps) {
        NSArray *pair = WTKeySwapPair(swap, state.identifier, keys, roles);
        if (pair) [paired addObjectsFromArray:pair];
    }
    NSMutableSet *inherited = [NSMutableSet new];
    for (NSString *key in [keys sortedArrayUsingSelector:@selector(compare:)]) {
        if ([changed containsObject:key] || [paired containsObject:key]) continue;
        NSString *name = WTLinkedKeyName(key);
        NSArray *delta = name ? linked[name] : nil;
        if (!delta || [inherited containsObject:name]) continue;
        CGRect base = WTLayoutNormalize(state.nativeFrames[key].CGRectValue, panel.bounds);
        CGRect rect = CGRectMake(base.origin.x + [delta[0] doubleValue], base.origin.y + [delta[1] doubleValue],
                                base.size.width + [delta[2] doubleValue], base.size.height + [delta[3] doubleValue]);
        if (CGRectIsNull(WTKeyLayoutRect(WTKeyLayoutRectValues(rect)))) continue;
        NSValue *previous = frames[key];
        frames[key] = [NSValue valueWithCGRect:WTLayoutScale(rect, panel.bounds)];
        if (WTFramesFit(frames, state.nativeFrames, [NSSet setWithObject:key], panel.bounds)) [inherited addObject:name];
        else frames[key] = previous;
    }
    NSMutableDictionary *frameSources = [NSMutableDictionary new], *colorSources = [NSMutableDictionary new];
    NSMutableDictionary *reference = [state.nativeFrames mutableCopy];
    for (NSDictionary *swap in swaps) {
        NSArray *pair = WTKeySwapPair(swap, state.identifier, keys, roles);
        if (!pair) {
            if (swap == requiredSwap && [swap[@"panel"] isEqual:state.identifier]) return nil;
            continue;
        }
        NSString *left = pair.firstObject, *right = pair.lastObject;
        WTExchange(frames, left, right);
        WTExchange(reference, left, right);
        if (!WTFramesFit(frames, reference, [NSSet setWithArray:pair], panel.bounds)) {
            if (swap == requiredSwap) return nil;
            WTExchange(frames, left, right);
            WTExchange(reference, left, right);
            continue;
        }
        if (!frameSources[left]) frameSources[left] = left;
        if (!frameSources[right]) frameSources[right] = right;
        WTExchange(frameSources, left, right);
        if ([swap[@"keepColors"] boolValue]) {
            if (!colorSources[left]) colorSources[left] = left;
            if (!colorSources[right]) colorSources[right] = right;
            WTExchange(colorSources, left, right);
        }
    }
    if (publish) {
        state.frameSources = frameSources;
        state.colorSources = colorSources;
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

static void WTDecorateKeyForeground(UIView *key, BOOL hide) {
    for (NSString *part in @[@"label", @"subLabel", @"imageView"]) {
        UIView *view = WTObject(key, NSSelectorFromString(part));
        if (![view isKindOfClass:UIView.class]) continue;
        NSNumber *alpha = objc_getAssociatedObject(view, &WTForegroundAlpha);
        if (hide) {
            if (!alpha || view.alpha != 0) objc_setAssociatedObject(view, &WTForegroundAlpha, @(view.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            view.alpha = 0;
        } else if (alpha) {
            view.alpha = alpha.doubleValue;
            objc_setAssociatedObject(view, &WTForegroundAlpha, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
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

NSString *WTKeyIndividualColorKey(UIView *key, NSDictionary *colors, BOOL dark, NSString *role) {
    WTNativePanelKeys *state = objc_getAssociatedObject(key.superview, &WTPanelStateKey);
    NSString *identifier = state ? WTLayoutKeyID(key) : nil;
    return WTResolvedKeyColorKey(colors, state.identifier, identifier, dark, role);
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
    if (identifier && state.views[identifier] != key) return;
    WTDecorateKeyForeground(key, identifier && state.replacementButtons[identifier] != nil);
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
    CGFloat gap = [WTLayoutThemeSettings[WTEnabled] boolValue] ? [WTLayoutThemeSettings[WTGap] doubleValue] : 0;
    if (![background isKindOfClass:CALayer.class]) background = key.layer;
    CGFloat spread = [style[@"spread"] doubleValue];
    CGRect outline = [key.layer convertRect:background.bounds fromLayer:background];
    outline = CGRectInset(outline, gap - spread, gap - spread);
    BOOL follows = !style[@"followCorner"] || [style[@"followCorner"] boolValue];
    CGFloat corner = follows ? MAX(0, background.cornerRadius + spread) : [(style[@"corner"] ?: @9) doubleValue];
    corner = MIN(corner, MAX(0, MIN(CGRectGetWidth(outline), CGRectGetHeight(outline)) / 2));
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
    NSMutableDictionary *buttons = [NSMutableDictionary new];
    for (NSString *key in state.views) {
        UIView *view = state.views[key];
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
    for (UIView *view in state.views.allValues) WTDecorateLayoutKey(view);
}

static NSDictionary<NSString *, NSArray *> *WTPanelPreviewGeometry(WTNativePanelKeys *state,
    NSDictionary<NSString *, NSValue *> *frames, CGRect bounds) {
    if (CGRectEqualToRect(bounds, state.previewBounds) && [state.previewSourceFrames isEqualToDictionary:frames])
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
    return state.previewGeometry;
}

static void WTApplyPanelFrames(UIView *panel) {
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    if (!state) return;
    state.frameSources = nil;
    state.colorSources = nil;
    NSDictionary *layout = WTLayouts[state.identifier];
    NSDictionary<NSString *, NSValue *> *frames = state.nativeFrames;
    if (layout.count || WTLinkedFrames.count || WTSwaps.count) {
        frames = WTResolveFrames(panel, state, layout, WTLinkedFrames, WTSwaps, nil, YES) ?: frames;
    }
    NSMutableDictionary *applied = [NSMutableDictionary new];
    BOOL changed = NO;
    for (NSString *key in state.views) {
        UIView *view = state.views[key];
        CGRect frame = frames[key].CGRectValue;
        if (!CGRectEqualToRect(frame, view.frame)) {
            view.frame = frame;
            changed = YES;
        }
        if (!CGRectEqualToRect(frame, state.nativeFrames[key].CGRectValue)) applied[key] = frames[key];
    }
    state.appliedFrames = applied;
    if (changed) WTInvalidateNativeHitMap(panel);
    WTApplyReplacementButtons(panel, state);
    CGRect bounds = panel.bounds;
    if (!WTPanelVisible(panel) || CGRectIsEmpty(bounds)) return;
    NSDictionary<NSString *, NSArray *> *geometryByKey = WTPanelPreviewGeometry(state, frames, bounds);
    NSMutableDictionary *catalog = [NSMutableDictionary new];
    NSMutableDictionary *previewFrames = [NSMutableDictionary new];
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
    }
    CGFloat aspect = CGRectGetWidth(bounds) / CGRectGetHeight(bounds);
    WTKeyPublishAppearanceCatalog(state.identifier, catalog, state.colorSources, previewFrames, round(aspect * 1000) / 1000);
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
    WTLayoutThemeSettings = settings;
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    [UIView performWithoutAnimation:^{
        WTApplyPanelFrames(panel);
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

static BOOL WTSaveSwap(UIView *panel, NSString *first, NSString *second, BOOL linked, BOOL keepColors) {
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    if (!state.views[first] || !state.views[second]) return NO;
    NSMutableDictionary *settings = WTReadLayoutForEdit();
    if (!settings) return NO;
    NSMutableArray *swaps = [settings[WTKeySwaps] mutableCopy];
    NSDictionary *swap = @{@"panel":state.identifier, @"keys":@[first, second], @"linked":@(linked), @"keepColors":@(keepColors)};
    NSMutableDictionary *layouts = [settings[WTKeyLayouts] mutableCopy];
    NSMutableDictionary *layout = [layouts[state.identifier] mutableCopy] ?: [NSMutableDictionary new];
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
    NSMutableDictionary *layout = [WTLayouts[state.identifier] mutableCopy] ?: [NSMutableDictionary new];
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
    NSMutableDictionary *layout = [WTLayouts[state.identifier] mutableCopy] ?: [NSMutableDictionary new];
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
    if (!WTNativeKeyAtPoint || kind == NSNotFound || !keys.count || CGRectIsEmpty(panel.bounds)) {
        [previous.replacementButtons.allValues makeObjectsPerformSelector:@selector(removeFromSuperview)];
        objc_setAssociatedObject(panel, &WTPanelStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        overlay.hidden = YES;
        return;
    }
    WTNativePanelKeys *state = [WTNativePanelKeys new];
    state.identifier = [NSString stringWithFormat:@"%ld", (long)kind];
    state.views = keys;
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
    state.replacementButtons = previous.replacementButtons;
    NSMutableDictionary *frames = [NSMutableDictionary new];
    for (NSString *key in keys) frames[key] = [NSValue valueWithCGRect:[keys[key] frame]];
    state.nativeFrames = frames;
    objc_setAssociatedObject(panel, &WTPanelStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTApplyPanelFrames(panel);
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

static UIView *WTPanelHit(UIView *panel, SEL selector, CGPoint point, UIEvent *event) {
    WTKeySelectionView *overlay = objc_getAssociatedObject(panel, &WTSelectionViewKey);
    if (overlay && !overlay.hidden && WTEditing && !WTInspector.trying) {
        UIView *view = [overlay hitTest:[overlay convertPoint:point fromView:panel] withEvent:event];
        if (view) return view;
    }
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    if (panel.userInteractionEnabled && !panel.hidden && panel.alpha >= .05 && [panel pointInside:point withEvent:event]) {
        NSString *nearest = WTNearestKey(state.views, point, YES);
        UIView *button = nearest ? state.replacementButtons[nearest] : nil;
        if ([button isKindOfClass:UIButton.class]) {
            UIView *hit = [button hitTest:[button convertPoint:point fromView:panel] withEvent:event];
            if (hit) return hit;
        }
    }
    return WTNativePanelHit(panel, selector, point, event);
}

static UIView *WTLayoutHit(id layout, SEL selector, CGPoint point, UIEvent *event) {
    UIView *panel = WTObject(layout, NSSelectorFromString(@"layoutDelegate"));
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    if (!state.appliedFrames.count && !state.replacementButtons.count) return WTNativeKeyAtPoint(layout, selector, point, event);
    NSString *nearest = WTNearestKey(state.views, point, YES);
    if (nearest) {
        UIView *replacement = state.replacementButtons[nearest];
        if (replacement) return [replacement isKindOfClass:WTKeyViewClass] ? replacement : nil;
        if (state.appliedFrames[nearest]) return state.views[nearest];
    }
    UIView *native = WTNativeKeyAtPoint(layout, selector, point, event);
    NSString *key = WTLayoutKeyID(native);
    if (key && state.replacementButtons[key]) return nil;
    return key && state.appliedFrames[key] && !CGRectContainsPoint(native.frame, point) ? nil : native;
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

static void WTRefreshPanels(UIView *view) {
    if ([view isKindOfClass:WTPanelClass]) [view setNeedsLayout];
    for (UIView *child in view.subviews) WTRefreshPanels(child);
}

void WTCloseKeyLayoutEditor(void) {
    WTEditing = NO;
    UIView *root = WTEditorRoot;
    WTKeySelectionView *overlay = objc_getAssociatedObject(WTInspector.panel, &WTSelectionViewKey);
    [overlay finishDrag:NO];
    overlay.hidden = YES;
    if (WTInspector && WTObject(root, NSSelectorFromString(@"debugAccessoryView")) == WTInspector)
        WTSetInspector(root, nil);
    WTInspector = nil;
    WTRefreshPanels(root);
    WTEditorRoot = nil;
}

void WTUpdateKeyLayoutEditor(UIViewController *controller, UIView *input, NSDictionary *settings, BOOL editing) {
    UIView *root = input;
    Class rootClass = NSClassFromString(@"WBRootInputView");
    while (root && ![root isKindOfClass:rootClass]) root = root.superview;
    if (root != WTEditorRoot) WTCloseKeyLayoutEditor();
    BOOL changed = ![WTLayouts isEqual:settings[WTKeyLayouts]] || ![WTReplacementTexts isEqual:settings[WTKeyReplacementText]] ||
                   ![WTLinkedFrames isEqual:settings[WTLinkedKeyLayouts]] || ![WTKeyExtras isEqual:settings[WTKeyAppearance]] ||
                   ![WTSwaps isEqual:settings[WTKeySwaps]];
    WTLayouts = settings[WTKeyLayouts];
    WTReplacementTexts = settings[WTKeyReplacementText];
    WTLinkedFrames = settings[WTLinkedKeyLayouts];
    WTKeyExtras = settings[WTKeyAppearance];
    WTSwaps = settings[WTKeySwaps];
    WTLayoutThemeSettings = settings;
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
}

static IMP WTInstallPointMethod(Class type, SEL selector, IMP replacement) {
    Method method = type ? class_getInstanceMethod(type, selector) : NULL;
    if (!method || strcmp(method_getTypeEncoding(method), "@40@0:8{CGPoint=dd}16@32") != 0) return NULL;
    return WTReplaceMethod(type, selector, replacement, '@', 4);
}

void WTInstallKeyLayoutEditor(void) {
    WTKeyViewClass = NSClassFromString(@"WBKeyView");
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
}
