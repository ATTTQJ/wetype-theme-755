#import "WTKeyLayout.h"
#import "WTTheme.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#import <string.h>

@interface WTNativePanelKeys : NSObject
@property(nonatomic, copy) NSString *identifier;
@property(nonatomic, copy) NSDictionary<NSString *, UIView *> *views;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *nativeFrames;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *appliedFrames;
@property(nonatomic, copy) NSDictionary<NSString *, UIButton *> *replacementButtons;
@end

@implementation WTNativePanelKeys
@end

@interface WTKeyInspector : UIView
@property(nonatomic, weak) UIView *panel;
@property(nonatomic, copy) NSString *selectedKey;
@property(nonatomic, strong) UILabel *status;
@property(nonatomic, strong) UIStackView *values;
@property(nonatomic, strong) UIStackView *actions;
@property(nonatomic, strong) UIStackView *numberRow;
@property(nonatomic, strong) UIButton *mode;
@property(nonatomic, strong) UIButton *swap;
@property(nonatomic, strong) UIButton *reset;
@property(nonatomic, strong) UIButton *resetPage;
@property(nonatomic, copy) NSArray<UIButton *> *measurements;
@property(nonatomic, strong) NSMutableString *number;
@property(nonatomic) NSInteger editingField;
@property(nonatomic) BOOL trying;
@property(nonatomic) BOOL swapping;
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
static NSDictionary *WTLayoutThemeSettings;
static __weak UIInputViewController *WTLayoutController;
static __weak UIView *WTEditorRoot;
static WTKeyInspector *WTInspector;
static BOOL WTEditing;
static char WTPanelStateKey, WTSelectionViewKey;
static Class WTKeyViewClass, WTPanelClass;
static void (*WTNativePanelLayout)(UIView *, SEL);
static void (*WTNativeRootLayout)(UIView *, SEL);
static UIView *(*WTNativeKeyAtPoint)(id, SEL, CGPoint, UIEvent *);
static UIView *(*WTNativePanelHit)(UIView *, SEL, CGPoint, UIEvent *);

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
        if (![view isKindOfClass:WTKeyViewClass] || view.hidden || view.alpha < .05 ||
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
            CGRect overlap = CGRectIntersection(rect, frames[other].CGRectValue);
            if (CGRectIsEmpty(overlap)) continue;
            CGRect original = CGRectIntersection(native[key].CGRectValue, native[other].CGRectValue);
            CGFloat originalArea = CGRectIsEmpty(original) ? 0 : original.size.width * original.size.height;
            if (overlap.size.width * overlap.size.height > originalArea + 0.5) return NO;
        }
    }
    return YES;
}

static NSDictionary<NSString *, NSValue *> *WTResolveFrames(UIView *panel, WTNativePanelKeys *state, NSDictionary *layout) {
    NSMutableDictionary *frames = [state.nativeFrames mutableCopy];
    NSMutableSet *changed = [NSMutableSet new];
    for (NSString *key in state.views) {
        CGRect rect = WTKeyLayoutRect(layout[key]);
        if (CGRectIsNull(rect)) continue;
        frames[key] = [NSValue valueWithCGRect:WTLayoutScale(rect, panel.bounds)];
        [changed addObject:key];
    }
    return WTFramesFit(frames, state.nativeFrames, changed, panel.bounds) ? frames : nil;
}

static void WTInvalidateNativeHitMap(UIView *panel) {
    id layout = WTObject(panel, NSSelectorFromString(@"layout"));
    SEL selector = NSSelectorFromString(@"invalidateHitTestCache");
    Method method = layout ? class_getInstanceMethod(object_getClass(layout), selector) : NULL;
    if (method && strcmp(method_getTypeEncoding(method), "v16@0:8") == 0)
        ((void (*)(id, SEL))objc_msgSend)(layout, selector);
}

static void WTApplyReplacementButtons(UIView *panel, WTNativePanelKeys *state) {
    NSDictionary *texts = WTReplacementTexts[state.identifier];
    NSMutableDictionary *buttons = [NSMutableDictionary new];
    for (NSString *key in texts) {
        UIView *view = state.views[key];
        if (!view) continue;
        NSString *text = texts[key];
        UIButton *button = state.replacementButtons[key];
        if (!button || ![button.currentTitle isEqual:text]) {
            [button removeFromSuperview];
            button = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:[UIAction actionWithHandler:^(__unused UIAction *action) {
                [WTLayoutController.textDocumentProxy insertText:text];
            }]];
            [button setTitle:text forState:UIControlStateNormal];
            button.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
            button.titleLabel.adjustsFontSizeToFitWidth = YES;
            button.titleLabel.minimumScaleFactor = .6;
            button.accessibilityLabel = text;
        }
        UIColor *fill = WTObject(view, NSSelectorFromString(@"backgroundColorForCurrentState"));
        UIColor *tint = WTObject(view, NSSelectorFromString(@"tintColorForCurrentState"));
        UIFont *font = WTObject(view, NSSelectorFromString(@"mainTextFontForCurrentState"));
        button.backgroundColor = [fill isKindOfClass:UIColor.class] && CGColorGetAlpha(fill.CGColor) >= .99 ? fill : UIColor.secondarySystemBackgroundColor;
        if ([tint isKindOfClass:UIColor.class]) [button setTitleColor:tint forState:UIControlStateNormal];
        button.titleLabel.font = WTThemeFont(WTLayoutThemeSettings, [font isKindOfClass:UIFont.class] ? font : [UIFont systemFontOfSize:18]);
        button.layer.cornerRadius = [WTLayoutThemeSettings[WTEnabled] boolValue] ? [WTLayoutThemeSettings[WTRadius] doubleValue] : 5;
        button.frame = view.frame;
        if (button.superview != panel) [panel addSubview:button];
        buttons[key] = button;
    }
    for (NSString *key in state.replacementButtons) {
        if (!buttons[key]) [state.replacementButtons[key] removeFromSuperview];
    }
    state.replacementButtons = buttons;
}

static void WTApplyPanelFrames(UIView *panel) {
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    if (!state) return;
    NSDictionary<NSString *, NSValue *> *frames = WTResolveFrames(panel, state, WTLayouts[state.identifier]) ?: state.nativeFrames;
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
}

static BOOL WTSavePanelChanges(UIView *panel, NSDictionary *layout, BOOL resetText, NSString *resetKey) {
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    if (!state || !WTResolveFrames(panel, state, layout)) {
        WTInspector.status.text = @"按键重叠、越界或尺寸太小";
        return NO;
    }
    NSMutableDictionary *settings = [WTReadSettings() mutableCopy];
    NSMutableDictionary *layouts = [settings[WTKeyLayouts] mutableCopy];
    if (layout.count) layouts[state.identifier] = layout;
    else [layouts removeObjectForKey:state.identifier];
    NSDictionary *validated = WTValidatedKeyLayouts(layouts);
    if (![validated isEqual:layouts]) {
        WTInspector.status.text = @"无法保存这个布局";
        return NO;
    }
    settings[WTKeyLayouts] = validated;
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
    }
    settings[WTRevision] = NSUUID.UUID.UUIDString;
    settings[WTLiveApply] = @YES;
    NSError *error = nil;
    if (!WTSaveSettings(settings, &error)) {
        WTInspector.status.text = error.localizedDescription ?: @"布局保存失败";
        return NO;
    }
    WTLayouts = validated;
    WTReplacementTexts = settings[WTKeyReplacementText];
    WTApplyPanelFrames(panel);
    WTRequestReload();
    return YES;
}

static BOOL WTSavePanelFrames(UIView *panel, NSDictionary *layout) {
    return WTSavePanelChanges(panel, layout, NO, nil);
}

static BOOL WTSaveKeyFrame(UIView *panel, NSString *key, CGRect frame) {
    WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
    if (!state.views[key] || CGRectIsEmpty(panel.bounds)) return NO;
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
    self.mode = WTInspectorButton(@"试打", self, @selector(toggleMode));
    self.swap = WTInspectorButton(@"交换键位", self, @selector(swapKey));
    self.reset = WTInspectorButton(@"重置此键", self, @selector(resetKey));
    self.resetPage = WTInspectorButton(@"重置本页", self, @selector(resetLayout));
    self.actions = [[UIStackView alloc] initWithArrangedSubviews:@[self.mode, self.swap, self.reset, self.resetPage]];
    self.numberRow = [[UIStackView alloc] initWithArrangedSubviews:@[
        WTInspectorButton(@"取消", self, @selector(cancelNumber)), WTInspectorButton(@"退格", self, @selector(backspace)),
        WTInspectorButton(@"应用", self, @selector(applyNumber))]];
    for (UIStackView *row in @[self.values, self.actions, self.numberRow]) row.distribution = UIStackViewDistributionFillEqually;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.status, self.values, self.actions, self.numberRow]];
    stack.axis = UILayoutConstraintAxisVertical;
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

- (void)selectPanel:(UIView *)panel key:(NSString *)key {
    if (self.swapping && self.panel == panel && self.selectedKey && ![self.selectedKey isEqual:key]) {
        WTNativePanelKeys *state = objc_getAssociatedObject(panel, &WTPanelStateKey);
        UIView *source = state.views[self.selectedKey], *target = state.views[key];
        self.swapping = NO;
        if (source && target) {
            NSMutableDictionary *layout = [WTLayouts[state.identifier] mutableCopy] ?: [NSMutableDictionary new];
            layout[self.selectedKey] = WTKeyLayoutRectValues(WTLayoutNormalize(target.frame, panel.bounds));
            layout[key] = WTKeyLayoutRectValues(WTLayoutNormalize(source.frame, panel.bounds));
            if (!WTSavePanelFrames(panel, layout)) return;
        }
    } else if (self.panel != panel) {
        self.swapping = NO;
    }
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
    self.actions.hidden = self.editingField >= 0;
    self.values.hidden = self.trying || self.editingField >= 0;
    self.swap.enabled = key && !self.trying;
    self.reset.enabled = key && !self.trying;
    self.resetPage.enabled = state && !self.trying;
    [self.mode setTitle:self.trying ? @"继续编辑" : @"试打" forState:UIControlStateNormal];
    CGRect frame = key.frame;
    CGFloat metrics[] = {frame.origin.x, frame.origin.y, frame.size.width, frame.size.height};
    for (NSUInteger i = 0; i < self.measurements.count; i++) {
        UIButton *button = self.measurements[i];
        NSString *prefix = @[@"X", @"Y", @"宽", @"高"][i];
        [button setTitle:key ? [NSString stringWithFormat:@"%@ %.1f", prefix, metrics[i]] : prefix forState:UIControlStateNormal];
        button.enabled = key != nil;
    }
    if (self.editingField >= 0) self.status.text = [NSString stringWithFormat:@"%@ · %@ pt",
        @[@"X 坐标", @"Y 坐标", @"宽度", @"高度"][self.editingField], self.number.length ? self.number : @"—"];
    else if (self.trying) self.status.text = @"在上方试打 · 布局已保存";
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

- (void)resetKey {
    WTNativePanelKeys *state = objc_getAssociatedObject(self.panel, &WTPanelStateKey);
    if (!state || !self.selectedKey) return;
    NSMutableDictionary *layout = [WTLayouts[state.identifier] mutableCopy] ?: [NSMutableDictionary new];
    [layout removeObjectForKey:self.selectedKey];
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

@implementation WTKeySelectionView {
    UIStackView *_numberPad;
}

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
    UIStackView *pad = [UIStackView new];
    pad.axis = UILayoutConstraintAxisVertical;
    pad.distribution = UIStackViewDistributionFillEqually;
    pad.spacing = 4;
    for (NSArray<NSString *> *digits in @[@[@"1", @"2", @"3", @"4"], @[@"5", @"6", @"7", @"8"], @[@"9", @"0", @"."]]) {
        UIStackView *row = [UIStackView new];
        row.distribution = UIStackViewDistributionFillEqually;
        row.spacing = 4;
        for (NSString *digit in digits) {
            UIButton *button = WTInspectorButton(digit, self, @selector(digitPressed:));
            button.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
            button.layer.cornerRadius = 6;
            [row addArrangedSubview:button];
        }
        [pad addArrangedSubview:row];
    }
    _numberPad = pad;
    [self addSubview:pad];
    return self;
}

- (void)digitPressed:(UIButton *)button {
    [WTInspector appendNumber:button.currentTitle];
}

- (void)refresh {
    WTNativePanelKeys *state = objc_getAssociatedObject(self.panel, &WTPanelStateKey);
    UIView *key = WTInspector.panel == self.panel && WTInspector.selectedKey ? state.views[WTInspector.selectedKey] : nil;
    self.hidden = !WTEditing || !WTInspector || WTInspector.trying || !WTPanelVisible(self.panel);
    _numberPad.hidden = !key || WTInspector.editingField < 0;
    self.backgroundColor = _numberPad.hidden ? UIColor.clearColor : UIColor.systemBackgroundColor;
    _numberPad.frame = CGRectInset(self.bounds, 8, 5);
    self.outline.hidden = self.handle.hidden = !key || !_numberPad.hidden;
    self.outline.frame = key.frame;
    self.outline.layer.borderColor = UIColor.systemBlueColor.CGColor;
    self.handle.frame = CGRectMake(CGRectGetMaxX(key.frame) - 10, CGRectGetMaxY(key.frame) - 10, 10, 10);
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.draggedKey || touches.count != 1 || !_numberPad.hidden) return;
    UITouch *touch = touches.anyObject;
    CGPoint point = [touch locationInView:self.panel];
    WTNativePanelKeys *state = objc_getAssociatedObject(self.panel, &WTPanelStateKey);
    NSString *selected = WTInspector.panel == self.panel ? WTInspector.selectedKey : nil;
    NSString *pressed = nil;
    for (NSString *key in state.views) {
        if (CGRectContainsPoint(state.views[key].frame, point)) { pressed = key; break; }
    }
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
    if (!WTEditing && !WTLayouts.count && !WTReplacementTexts.count) {
        if (previous.appliedFrames.count) WTInvalidateNativeHitMap(panel);
        [previous.replacementButtons.allValues makeObjectsPerformSelector:@selector(removeFromSuperview)];
        objc_setAssociatedObject(panel, &WTPanelStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        overlay.hidden = YES;
        return;
    }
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
    state.replacementButtons = previous.replacementButtons;
    NSMutableDictionary *frames = [NSMutableDictionary new];
    for (NSString *key in keys) frames[key] = [NSValue valueWithCGRect:[keys[key] frame]];
    state.nativeFrames = frames;
    objc_setAssociatedObject(panel, &WTPanelStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTApplyPanelFrames(panel);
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
        for (UIButton *button in state.replacementButtons.allValues) {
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
    for (NSString *key in state.appliedFrames) {
        UIView *view = state.views[key];
        if (!view.hidden && view.userInteractionEnabled && CGRectContainsPoint(view.frame, point))
            return state.replacementButtons[key] ? nil : view;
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
    BOOL changed = ![WTLayouts isEqual:settings[WTKeyLayouts]] || ![WTReplacementTexts isEqual:settings[WTKeyReplacementText]];
    WTLayouts = settings[WTKeyLayouts];
    WTReplacementTexts = settings[WTKeyReplacementText];
    WTLayoutThemeSettings = settings;
    WTLayoutController = [controller isKindOfClass:UIInputViewController.class] ? (UIInputViewController *)controller : nil;
    WTEditorRoot = root;
    if (!editing && WTInspector) {
        WTCloseKeyLayoutEditor();
        WTEditorRoot = root;
    }
    if (editing && !WTInspector && root.window && controller.viewIfLoaded.window && WTNativeRootLayout &&
        WTNativePanelLayout && WTNativePanelHit && WTNativeKeyAtPoint && !WTObject(root, NSSelectorFromString(@"debugAccessoryView"))) {
        WTKeyInspector *inspector = [[WTKeyInspector alloc] initWithFrame:CGRectMake(0, 0, root.bounds.size.width, 96)];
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
    WTLog(@"layout hooks root=%d panel=%d selection=%d touch=%d", WTNativeRootLayout != NULL,
          WTNativePanelLayout != NULL, WTNativePanelHit != NULL, WTNativeKeyAtPoint != NULL);
}
