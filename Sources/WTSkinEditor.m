#import "WTGlass.h"
#import "WTTheme.h"
#import "WTAssetStore.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "WTKeyLayout.h"
#import "WTSkinEditorUI.h"
#import "WTSkinNumberPolicy.h"
#import "WTSkinArchive.h"
#import <UIKit/UIGestureRecognizerSubclass.h>

void WTSkinMessage(UIViewController *page, NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [page presentViewController:alert animated:YES completion:nil];
}

static NSDictionary *WTLiveSkinSettings(void) {
    NSString *status = nil;
    NSDictionary *values = WTReadSettingsWithStatus(&status);
    return [status isEqual:@"ok"] || [status isEqual:@"read_failed NSCocoaErrorDomain:260"] ? values : nil;
}

static BOOL WTApplySkin(UIViewController *page, WTSkinDocument *doc, BOOL (^apply)(NSDictionary *)) {
    NSError *error = nil;
    if (![doc applyToSettings:WTLiveSkinSettings() save:apply error:&error]) {
        WTSkinMessage(page, @"未应用皮肤", error.localizedDescription ?: @"无法读取或保存当前配置。草稿仍在「我的皮肤」中。");
        return NO;
    }
    return YES;
}

NSArray *WTSkinRGBA(UIColor *color) {
    CGFloat r, g, b, a;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return nil;
    return @[@(MAX(0, MIN(1, r))), @(MAX(0, MIN(1, g))), @(MAX(0, MIN(1, b))), @(a)];
}

UIButton *WTSkinButton(NSString *title, id target, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *config = [UIButtonConfiguration tintedButtonConfiguration];
    config.title = title;
    config.contentInsets = NSDirectionalEdgeInsetsMake(6, 3, 6, 3);
    button.configuration = config;
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    button.titleLabel.minimumScaleFactor = .72;
    if (action) [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    NSLayoutConstraint *height = [button.heightAnchor constraintGreaterThanOrEqualToConstant:42];
    height.priority = 999; // A hidden stack row must be able to collapse.
    height.active = YES;
    return button;
}

UIStackView *WTSkinRow(NSArray *items) {
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:items];
    row.spacing = 6;
    row.alignment = UIStackViewAlignmentCenter;
    row.distribution = UIStackViewDistributionFillEqually;
    return row;
}

// A slider drag must win over navigation (including the iOS 26 full-content
// back swipe) and scroll panning, without consuming the UISlider's native touches.
@interface WTSkinSliderTouchGate : UIGestureRecognizer
@property(nonatomic, weak) UITouch *activeTouch;
@end

@implementation WTSkinSliderTouchGate
- (BOOL)competesWithAncestor:(UIGestureRecognizer *)other {
    UIView *slider = self.view, *ancestor = other.view;
    if (!slider || !ancestor || slider == ancestor || ![slider isDescendantOfView:ancestor]) return NO;
    if ([other isKindOfClass:UIPanGestureRecognizer.class] || [other isKindOfClass:UISwipeGestureRecognizer.class]) return YES;
    for (UIResponder *item = slider; item; item = item.nextResponder) {
        if (![item isKindOfClass:UINavigationController.class]) continue;
        UINavigationController *navigation = (UINavigationController *)item;
        if (other == navigation.interactivePopGestureRecognizer) return YES;
        // This property is public starting in iOS 26; resolve it at runtime so
        // builds with the iOS 16 SDK and older devices still work.
        SEL selector = NSSelectorFromString(@"interactiveContentPopGestureRecognizer");
        if ([navigation respondsToSelector:selector]) {
            UIGestureRecognizer *(*getter)(id, SEL) = (void *)[navigation methodForSelector:selector];
            if (getter && other == getter(navigation, selector)) return YES;
        }
    }
    return NO;
}
- (BOOL)shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    // Establish a dynamic dependency only for recognizers sharing this touch.
    return [self competesWithAncestor:other] || [super shouldBeRequiredToFailByGestureRecognizer:other];
}
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other {
    return [self competesWithAncestor:other];
}
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other {
    // The guard must stay alive even if UISlider uses a private recognizer for
    // tracking; the guard never prevents gestures on the slider itself.
    return NO;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    if (self.state == UIGestureRecognizerStatePossible) {
        UISlider *slider = (UISlider *)self.view;
        if (![slider isKindOfClass:UISlider.class] || !slider.enabled) {
            self.state = UIGestureRecognizerStateFailed;
            return;
        }
        self.activeTouch = touches.anyObject;
        if (!self.activeTouch) { self.state = UIGestureRecognizerStateFailed; return; }
        self.state = UIGestureRecognizerStateBegan;
    }
    for (UITouch *touch in touches) if (touch != self.activeTouch) [self ignoreTouch:touch forEvent:event];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesMoved:touches withEvent:event];
    if (self.activeTouch && [touches containsObject:self.activeTouch]) self.state = UIGestureRecognizerStateChanged;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
    if (self.activeTouch && [touches containsObject:self.activeTouch]) self.state = UIGestureRecognizerStateEnded;
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];
    if (self.activeTouch && [touches containsObject:self.activeTouch]) self.state = UIGestureRecognizerStateCancelled;
}
- (void)reset {
    [super reset];
    self.activeTouch = nil;
}
@end

// Keep UIKit's normal accessibility behavior for existing sliders. Percentage
// sliders can opt in to a precise increment, so every integer is accessible.
@interface WTSkinAccessibleSlider : UISlider
@property(nonatomic) float accessibilityStep;
@property(nonatomic, weak) UIViewController *numberPage;
@property(nonatomic, weak) UIButton *numberButton;
@property(nonatomic, copy) NSString *numberUnit;
@property(nonatomic, copy) NSString *defaultText;
@property(nonatomic) CFTimeInterval lastPreview;

@end
@implementation WTSkinAccessibleSlider
- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    self.numberButton.enabled = enabled;
}
- (NSNumber *)parseNumber:(NSString *)string {
    NSString *input = [string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    double value = 0;
    const char *bytes = input.UTF8String;
    if (!bytes || strlen(bytes) != [input lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) return nil;
    return WTSkinParseNumber(bytes, self.minimumValue, self.maximumValue, self.accessibilityStep ?: 1, &value) ? @(value) : nil;
}
- (void)inputNumber {
    UIViewController *page = self.numberPage;
    if (!self.enabled || !page.viewIfLoaded.window || page.presentedViewController) return;
    NSString *hint = [NSString stringWithFormat:@"范围 %g–%g%@ · 步进 %g%@\n默认：%@",
        self.minimumValue, self.maximumValue, self.numberUnit, self.accessibilityStep ?: 1, self.numberUnit, self.defaultText];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.accessibilityLabel message:hint preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSlider = self;
    __weak UIAlertController *weakAlert = alert;
    UIAlertAction *done = [UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
        WTSkinAccessibleSlider *slider = weakSlider;
        NSNumber *n = [slider parseNumber:weakAlert.textFields.firstObject.text];
        // Same path as an accessibility increment: no synthetic touch sequence and exactly one commit.
        if (!n || !slider.enabled || !slider.window) return;
        slider.value = n.floatValue;
        [slider sendActionsForControlEvents:UIControlEventValueChanged];
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = self.minimumValue < 0 ? UIKeyboardTypeNumbersAndPunctuation : UIKeyboardTypeDecimalPad;
        field.text = [NSString stringWithFormat:@"%g", round(self.value / (self.accessibilityStep ?: 1)) * (self.accessibilityStep ?: 1)];
        field.clearButtonMode = UITextFieldViewModeAlways;
        field.accessibilityLabel = self.accessibilityLabel;
        [field addAction:[UIAction actionWithHandler:^(__unused UIAction *action) {
            done.enabled = [weakSlider parseNumber:weakAlert.textFields.firstObject.text] != nil;
        }] forControlEvents:UIControlEventEditingChanged];
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:done];
    alert.preferredAction = done;
    [page presentViewController:alert animated:YES completion:^{ [weakAlert.textFields.firstObject selectAll:nil]; }];
}
- (void)stepAccessibleValue:(float)delta {
    if (!self.enabled) return;
    float value = MAX(self.minimumValue, MIN(self.maximumValue, self.value + delta));
    if (value == self.value) return;
    self.value = value;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}
- (void)accessibilityIncrement {
    if (self.accessibilityStep > 0) [self stepAccessibleValue:self.accessibilityStep];
    else [super accessibilityIncrement];
}
- (void)accessibilityDecrement {
    if (self.accessibilityStep > 0) [self stepAccessibleValue:-self.accessibilityStep];
    else [super accessibilityDecrement];
}
@end

UISlider *WTSkinSlider(void) {
    UISlider *slider = [WTSkinAccessibleSlider new];
    WTSkinSliderTouchGate *gate = [[WTSkinSliderTouchGate alloc] initWithTarget:nil action:NULL];
    gate.cancelsTouchesInView = NO;
    gate.delaysTouchesBegan = NO;
    gate.delaysTouchesEnded = NO;
    [slider addGestureRecognizer:gate];
    return slider;
}

UIStackView *WTSkinNumberRow(UIViewController *page, UIStackView *row, UISlider *slider) {
    WTSkinAccessibleSlider *control = (WTSkinAccessibleSlider *)slider;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentTrailing;
    button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    button.titleLabel.numberOfLines = 2;
    button.enabled = slider.enabled;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    control.numberButton = button;
    control.numberPage = page;
    [button addTarget:control action:@selector(inputNumber) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[row, button]];
    stack.axis = UILayoutConstraintAxisVertical;
    return stack;
}

void WTSkinNumberSpec(UISlider *slider, NSString *unit, NSString *defaultText, float step) {
    WTSkinAccessibleSlider *control = (WTSkinAccessibleSlider *)slider;
    control.accessibilityStep = step;
    NSString *caption = [NSString stringWithFormat:@"%@，输入数值，默认 %@", slider.accessibilityLabel ?: @"", defaultText];
    if ([unit isEqual:control.numberUnit] && [defaultText isEqual:control.defaultText] && [caption isEqual:control.numberButton.accessibilityLabel]) return;
    control.numberUnit = unit;
    control.defaultText = defaultText;
    NSString *title = [@"输入数值 · 默认 " stringByAppendingString:defaultText];
    [control.numberButton setTitle:title forState:UIControlStateNormal];
    control.numberButton.accessibilityLabel = caption;
}

BOOL WTSkinPreviewTick(UISlider *slider) {
    if (!slider.tracking) return YES;
    WTSkinAccessibleSlider *control = (WTSkinAccessibleSlider *)slider;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - control.lastPreview < 1.0/30.0) return NO;
    control.lastPreview = now;
    return YES;
}

static UILabel *WTSkinSection(NSString *title) {
    UILabel *label = [UILabel new]; label.text = title;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    label.adjustsFontForContentSizeCategory = YES;
    return label;
}

// Keycap size has its own studio: group defaults, then overrides of physical
// keys in the selected panel. All changes share the skin document's history.
@interface WTSkinCapSizeEditor : WTKeyAppearancePreviewPage
@property(nonatomic, strong) WTSkinDocument *document;
@property(nonatomic, weak) WTKeyAppearancePreviewPage *parentEditor;
@property(nonatomic, copy) NSArray<NSString *> *initialKeys;
@property(nonatomic, copy) NSDictionary *base;
@property(nonatomic, strong) NSMutableOrderedSet<NSString *> *selection;
@property(nonatomic, copy) NSString *selectionPanel;
@property(nonatomic, copy) NSArray<UISlider *> *groupSliders;
@property(nonatomic, copy) NSArray<UILabel *> *groupLabels;
@property(nonatomic, copy) NSArray<UIButton *> *groupResets;
@property(nonatomic, strong) UISlider *singleSlider;
@property(nonatomic, strong) UILabel *singleLabel;
@property(nonatomic, strong) UIButton *singleReset;
@property(nonatomic, strong) UIButton *multi;
@property(nonatomic, strong) UIButton *clearSelection;
@property(nonatomic, strong) UIBarButtonItem *undoItem;
@property(nonatomic, strong) UIBarButtonItem *redoItem;
@property(nonatomic, weak) UISlider *activeSlider;
@property(nonatomic, weak) UISlider *cancelledSlider;
@property(nonatomic, copy) NSString *activePanel;
@property(nonatomic, copy) NSArray<NSString *> *activeKeys;
@property(nonatomic, copy) NSArray<NSString *> *activeLiveKeys;
@property(nonatomic) BOOL activeChanged;
@end

@implementation WTSkinCapSizeEditor
- (NSArray<NSString *> *)groupFields { return @[WTLetterKeyCapScale, WTFunctionKeyCapScale, WTSpaceKeyCapScale]; }
- (NSArray<NSString *> *)groupNames { return @[@"字符/数字", @"功能键", @"空格键"]; }
- (NSArray<NSString *> *)liveKeys { return [self.display[@"frames"] allKeys] ?: @[]; }

- (UILabel *)sectionTitle:(NSString *)title {
    UILabel *label = [UILabel new];
    label.text = title;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    label.accessibilityTraits |= UIAccessibilityTraitHeader;
    return label;
}

- (UILabel *)sizeLabel {
    UILabel *label = [UILabel new];
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    NSLayoutConstraint *width = [label.widthAnchor constraintEqualToConstant:92];
    width.priority = UILayoutPriorityDefaultHigh;
    width.active = YES;
    return label;
}

- (UISlider *)sizeSlider:(NSString *)title index:(NSInteger)index {
    UISlider *slider = WTSkinSlider();
    ((WTSkinAccessibleSlider *)slider).accessibilityStep = 1;
    slider.minimumValue = 50;
    slider.maximumValue = 150;
    slider.value = 100;
    slider.continuous = YES;
    slider.exclusiveTouch = YES;
    slider.tag = index;
    slider.accessibilityLabel = title;
    slider.accessibilityHint = @"50% 至 150%，100% 为原始大小。";
    [slider.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [slider addTarget:self action:@selector(beginScale:) forControlEvents:UIControlEventTouchDown];
    [slider addTarget:self action:@selector(scaleChanged:) forControlEvents:UIControlEventValueChanged];
    [slider addTarget:self action:@selector(finishScale:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    [slider addTarget:self action:@selector(cancelScale:) forControlEvents:UIControlEventTouchCancel];
    return slider;
}

- (UIStackView *)sizeRow:(UILabel *)label slider:(UISlider *)slider reset:(UIButton *)reset {
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label, slider, reset]];
    row.alignment = UIStackViewAlignmentCenter;
    row.distribution = UIStackViewDistributionFill;
    row.spacing = 8;
    [reset setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [reset setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *field = WTSkinNumberRow(self, row, slider);
    WTSkinNumberSpec(slider, @"%", slider.tag == 3 ? @"随所属分类" : @"100%", 1);
    return field;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"键帽大小";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.undoItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemUndo target:self action:@selector(history:)];
    self.redoItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRedo target:self action:@selector(history:)];
    self.navigationItem.rightBarButtonItems = @[self.redoItem, self.undoItem];
    self.contentStack.spacing = 10;
    self.canvas.imageDirectory = self.document.imageDirectory;
    self.canvas.accessibilityLabel = @"键帽大小预览，点按选择按键";
    self.selection = [NSMutableOrderedSet orderedSetWithArray:self.initialKeys ?: @[]];
    self.selectionPanel = self.panel;

    [self.contentStack addArrangedSubview:[self sectionTitle:@"分类批量调整"]];
    NSMutableArray *sliders = [NSMutableArray new], *labels = [NSMutableArray new], *resets = [NSMutableArray new];
    NSArray *names = self.groupNames;
    for (NSInteger i = 0; i < (NSInteger)names.count; i++) {
        UILabel *label = [self sizeLabel];
        UISlider *slider = [self sizeSlider:[names[i] stringByAppendingString:@"键帽大小"] index:i];
        UIButton *reset = WTSkinButton(@"重置", self, @selector(resetGroup:));
        reset.tag = i;
        reset.accessibilityLabel = [NSString stringWithFormat:@"重置%@键帽大小为100%%", names[i]];
        [labels addObject:label]; [sliders addObject:slider]; [resets addObject:reset];
        [self.contentStack addArrangedSubview:[self sizeRow:label slider:slider reset:reset]];
    }
    self.groupSliders = sliders;
    self.groupLabels = labels;
    self.groupResets = resets;

    [self.contentStack addArrangedSubview:[self sectionTitle:@"单键精细调整"]];
    self.multi = WTSkinButton(@"多选", self, @selector(toggleMulti));
    self.multi.selected = self.selection.count > 1;
    self.multi.configurationUpdateHandler = ^(UIButton *button) {
        UIButtonConfiguration *config = button.selected ? [UIButtonConfiguration filledButtonConfiguration] :
                                                          [UIButtonConfiguration tintedButtonConfiguration];
        config.title = button.selected ? @"多选：开启" : @"多选";
        config.contentInsets = NSDirectionalEdgeInsetsMake(6, 3, 6, 3);
        button.configuration = config;
    };
    self.clearSelection = WTSkinButton(@"清空所选", self, @selector(clearKeys));
    [self.contentStack addArrangedSubview:WTSkinRow(@[self.multi, self.clearSelection])];
    self.singleLabel = [self sizeLabel];
    self.singleSlider = [self sizeSlider:@"所选按键独立大小" index:3];
    self.singleReset = WTSkinButton(@"恢复分类值", self, @selector(restoreSelected));
    self.singleReset.accessibilityLabel = @"清除所选按键的独立大小，恢复所属分类值";
    [self.contentStack addArrangedSubview:[self sizeRow:self.singleLabel slider:self.singleSlider reset:self.singleReset]];
    UILabel *note = [UILabel new];
    note.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    note.adjustsFontForContentSizeCategory = YES;
    note.textColor = UIColor.secondaryLabelColor;
    note.numberOfLines = 0;
    note.text = @"全局分类可连续调节 50–150%，100% 为原始大小。点按上方预览选键，长按或开启多选可批量覆盖。单键值优先于分类，恢复分类值后随分类变化。放大受现有键位空间限制，不改变位置或触控范围。返回皮肤编辑器后点「应用」生效。";
    [self.contentStack addArrangedSubview:note];
}

- (void)viewWillAppear:(BOOL)animated {
    self.base = WTLiveSkinSettings() ?: WTDefaults();
    self.cancelledSlider = nil;
    [super viewWillAppear:animated];
}

- (void)clearTracking {
    self.activeSlider = nil;
    self.activePanel = nil;
    self.activeKeys = nil;
    self.activeLiveKeys = nil;
    self.activeChanged = NO;
}

- (void)renderPanel {
    // A system notification or mode change can rebuild the canvas mid-drag.
    // Discard that unsaved gesture rather than committing to a different panel.
    if (self.activeSlider) self.cancelledSlider = self.activeSlider;
    [self clearTracking];
    if (![self.panel isEqual:self.selectionPanel]) {
        self.selectionPanel = self.panel;
        [self.selection removeAllObjects];
        self.multi.selected = NO;
    }
    self.settings = WTSkinMergedSettings(self.base ?: WTDefaults(), self.document.style) ?: self.document.style;
    self.parentEditor.panel = self.panel;
    self.parentEditor.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    self.parentEditor.pressState.selectedSegmentIndex = self.pressState.selectedSegmentIndex;
    [super renderPanel];
    NSMutableSet *visible = [NSMutableSet new];
    for (WTPreviewKeyButton *key in self.canvas.keyButtons) {
        [visible addObject:key.keyID];
        key.accessibilityHint = @"选择按键，调整独立大小";
        [key addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPressKey:)]];
    }
    [self.selection intersectSet:visible];
    [self showStyle:self.document.style];
}

- (void)selectKey:(WTPreviewKeyButton *)button {
    if (!self.multi.selected) {
        [self.selection removeAllObjects];
        [self.selection addObject:button.keyID];
    } else if ([self.selection containsObject:button.keyID]) [self.selection removeObject:button.keyID];
    else [self.selection addObject:button.keyID];
    [self showStyle:self.document.style];
}

- (void)longPressKey:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    self.multi.selected = YES;
    [self.selection addObject:((WTPreviewKeyButton *)gesture.view).keyID];
    [self showStyle:self.document.style];
}

- (void)toggleMulti {
    self.multi.selected = !self.multi.selected;
    if (!self.multi.selected && self.selection.count > 1) {
        NSString *key = self.selection.lastObject;
        [self.selection removeAllObjects];
        [self.selection addObject:key];
    }
    [self showStyle:self.document.style];
}

- (void)clearKeys {
    [self.selection removeAllObjects];
    [self showStyle:self.document.style];
}

- (void)showStyle:(NSDictionary *)style {
    NSArray *fields = self.groupFields, *names = self.groupNames;
    for (NSUInteger i = 0; i < self.groupSliders.count; i++) {
        NSInteger percent = [(style[fields[i]] ?: @100) integerValue];
        UISlider *slider = self.groupSliders[i];
        slider.value = percent;
        slider.accessibilityValue = [NSString stringWithFormat:@"%ld%%", (long)percent];
        self.groupLabels[i].text = [NSString stringWithFormat:@"%@\n%ld%%", names[i], (long)percent];
        self.groupResets[i].enabled = percent != 100;
    }
    NSArray *live = self.liveKeys;
    NSDictionary *overrides = WTLocalKeyMap(style[WTKeyCapOverrides][self.panel ?: @""], live);
    NSInteger first = 100;
    BOOL mixed = NO, overridden = NO, hasValue = NO;
    NSString *caption = nil;
    for (WTPreviewKeyButton *key in self.canvas.keyButtons) {
        BOOL active = [self.selection containsObject:key.keyID];
        key.layer.borderWidth = active ? 2 : 0;
        key.layer.borderColor = UIColor.systemBlueColor.CGColor;
        if (!active) { key.accessibilityTraits &= ~UIAccessibilityTraitSelected; continue; }
        key.accessibilityTraits |= UIAccessibilityTraitSelected;
        caption = key.accessibilityLabel;
        NSInteger value = WTKeyCapScaleForKey(style, self.panel, key.keyID, live);
        if (!hasValue) { first = value; hasValue = YES; }
        else mixed |= first != value;
        overridden |= overrides[key.keyID] != nil;
    }
    NSMutableOrderedSet *defaults = [NSMutableOrderedSet orderedSet];
    for (NSString *key in self.selection) {
        NSNumber *inherited = style[WTKeyCapGroupForKey(self.panel, key)] ?: @100;
        [defaults addObject:[NSString stringWithFormat:@"%@%%", inherited]];
    }
    NSString *inherit = defaults.count ? [@"随分类 " stringByAppendingString:[defaults.array componentsJoinedByString:@" / "]] : @"随所属分类";
    WTSkinNumberSpec(self.singleSlider, @"%", inherit, 1);
    self.singleSlider.enabled = hasValue;
    self.singleSlider.value = first;
    self.singleSlider.accessibilityValue = !hasValue ? @"未选键" : mixed ? @"混合大小" :
                                      [NSString stringWithFormat:@"%ld%%", (long)first];
    self.singleLabel.text = [@"所选按键\n" stringByAppendingString:!hasValue ? @"—" : mixed ? @"混合" :
                                      [NSString stringWithFormat:@"%ld%%", (long)first]];
    self.singleReset.enabled = overridden;
    self.clearSelection.enabled = hasValue;
    self.undoItem.enabled = self.document.canUndo;
    self.redoItem.enabled = self.document.canRedo;
    if (!self.canvas.keyButtons.count) self.status.text = @"当前模式没有可用键位，先用真实键盘打开此模式。";
    else if (!hasValue) self.status.text = @"轻点上方预览选择单键，长按可多选。";
    else if (self.selection.count == 1) self.status.text = [NSString stringWithFormat:@"已选 · %@（%@）", caption ?: @"按键", overridden ? @"独立大小" : @"随分类调整"];
    else self.status.text = [NSString stringWithFormat:@"已选 %lu 个按键%@", (unsigned long)self.selection.count, mixed ? @" · 大小混合" : @""];
    if ([self.display[@"reference"] boolValue] || ![self.catalog[self.panel ?: @""][@"frames"] count])
        self.status.text = [@"参考布局 · " stringByAppendingString:self.status.text];
}

- (void)showPreview:(NSDictionary *)style {
    self.canvas.letterCapScale = [(style[WTLetterKeyCapScale] ?: @100) doubleValue];
    self.canvas.functionCapScale = [(style[WTFunctionKeyCapScale] ?: @100) doubleValue];
    self.canvas.spaceCapScale = [(style[WTSpaceKeyCapScale] ?: @100) doubleValue];
    self.canvas.capOverrides = WTLocalKeyMap(style[WTKeyCapOverrides][self.panel ?: @""], self.liveKeys);
    [self.canvas setNeedsLayout];
    [self showStyle:style];
}

- (NSDictionary *)styleForSlider:(UISlider *)sender panel:(NSString *)panel
                    keys:(NSArray<NSString *> *)keys live:(NSArray<NSString *> *)live {
    NSInteger percent = MAX(50, MIN(150, (NSInteger)lroundf(sender.value)));
    NSMutableDictionary *next = [self.document.style mutableCopy];
    if (sender.tag >= 0 && sender.tag < (NSInteger)self.groupFields.count) next[self.groupFields[sender.tag]] = @(percent);
    else if (sender == self.singleSlider && panel.length && keys.count) {
        // Merely touching a slider, or moving a selection back to its original
        // effective size, must not turn an inherited key into a new override.
        BOOL changed = NO;
        for (NSString *key in keys) if (WTKeyCapScaleForKey(next, panel, key, live) != percent) { changed = YES; break; }
        if (changed) next[WTKeyCapOverrides] = WTKeyCapOverridesEditing(next[WTKeyCapOverrides], panel, live, keys, @(percent));
    }
    return [next copy];
}

- (void)saveStyle:(NSDictionary *)next {
    if ([next isEqual:self.document.style]) { [self showPreview:self.document.style]; return; }
    NSError *error = nil;
    BOOL ok = [self.document edit:next error:&error];
    [self renderPanel];
    if (!ok) WTSkinMessage(self, @"键帽大小未保存", error.localizedDescription);
}

- (void)beginScale:(UISlider *)sender {
    if (self.activeSlider == sender) return;
    self.cancelledSlider = nil;
    self.activeSlider = sender;
    self.activePanel = self.panel;
    self.activeKeys = self.selection.array;
    self.activeLiveKeys = self.liveKeys;
    self.activeChanged = NO;
}

- (BOOL)activeTargetIsValid:(UISlider *)sender {
    return sender != self.singleSlider || ([self.activePanel isEqual:self.panel] &&
                                            [self.activeKeys isEqualToArray:self.selection.array]);
}

- (void)scaleChanged:(UISlider *)sender {
    // UISlider continuously reports floating values; snap to 1% without a
    // separate stepper. Updating .value does not send another control event.
    sender.value = roundf(sender.value);
    if (self.cancelledSlider == sender) { [self showStyle:self.document.style]; return; }
    if (self.activeSlider == sender || sender.tracking) {
        if (self.activeSlider != sender) [self beginScale:sender];
        if (![self activeTargetIsValid:sender]) {
            self.cancelledSlider = sender;
            [self clearTracking];
            [self showPreview:self.document.style];
            return;
        }
        self.activeChanged = YES;
        if (!WTSkinPreviewTick(sender)) return;
        // Only update the canvas field being dragged. Resolve canonical IDs, refresh selection,
        // and write the document once when the gesture ends, not for every sample.
        NSInteger n = lroundf(sender.value);
        NSString *shown = [NSString stringWithFormat:@"%ld%%", (long)n];
        sender.accessibilityValue = shown;
        if (sender == self.singleSlider) {
            NSMutableDictionary *visible = [self.canvas.capOverrides mutableCopy] ?: [NSMutableDictionary new];
            for (NSString *key in self.activeKeys) visible[key] = @(n);
            self.canvas.capOverrides = [visible copy];
            self.singleLabel.text = [@"所选按键\n" stringByAppendingString:shown];
        } else {
            if (sender.tag == 0) self.canvas.letterCapScale = n;
            else if (sender.tag == 1) self.canvas.functionCapScale = n;
            else self.canvas.spaceCapScale = n;
            self.groupLabels[sender.tag].text = [NSString stringWithFormat:@"%@\n%@", self.groupNames[sender.tag], shown];
        }
        [self.canvas setNeedsLayout];
    } else {
        // Accessibility or other non-touch control changes have no TouchUp.
        [self saveStyle:[self styleForSlider:sender panel:self.panel keys:self.selection.array live:self.liveKeys]];
    }
}

- (void)finishScale:(UISlider *)sender {
    if (self.cancelledSlider == sender) { self.cancelledSlider = nil; [self showPreview:self.document.style]; return; }
    if (self.activeSlider != sender) return;
    NSDictionary *next = self.activeChanged && [self activeTargetIsValid:sender] ?
        [self styleForSlider:sender panel:self.activePanel keys:self.activeKeys live:self.activeLiveKeys] : self.document.style;
    [self clearTracking];
    [self saveStyle:next];
}

- (void)cancelScale:(UISlider *)sender {
    if (self.activeSlider == sender) [self clearTracking];
    if (self.cancelledSlider == sender) self.cancelledSlider = nil;
    [self showPreview:self.document.style];
}

- (void)resetGroup:(UIButton *)sender {
    NSArray *fields = self.groupFields;
    if (sender.tag < 0 || sender.tag >= (NSInteger)fields.count) return;
    NSMutableDictionary *next = [self.document.style mutableCopy];
    next[fields[sender.tag]] = @100;
    [self saveStyle:[next copy]];
}

- (void)restoreSelected {
    if (!self.selection.count || !self.panel.length) return;
    NSMutableDictionary *next = [self.document.style mutableCopy];
    next[WTKeyCapOverrides] = WTKeyCapOverridesEditing(next[WTKeyCapOverrides], self.panel, self.liveKeys, self.selection.array, nil);
    [self saveStyle:[next copy]];
}

- (void)history:(UIBarButtonItem *)sender {
    NSError *error = nil;
    BOOL ok = sender == self.undoItem ? [self.document undo:&error] : [self.document redo:&error];
    [self renderPanel];
    if (!ok) WTSkinMessage(self, @"无法更新草稿", error.localizedDescription);
}
@end

@interface WTSkinEditor : WTKeyAppearancePreviewPage <UIColorPickerViewControllerDelegate, UIDocumentPickerDelegate>
@property(nonatomic, strong) UIButton *glassButton;
@property(nonatomic, strong) UIButton *partsButton;
@property(nonatomic, strong) UIStackView *surfaceTools;
@property(nonatomic, strong) UIButton *surfaceOptions;
@property(nonatomic, strong) UIButton *materialButton;
@property(nonatomic, copy) NSString *materialColor;
@property(nonatomic, strong) UIButton *gradientButton;
@property(nonatomic, copy) NSString *gradientEndpoint;
@property(nonatomic, strong) WTSkinDocument *document;
@property(nonatomic, copy) NSDictionary *local;
@property(nonatomic, strong) NSMutableOrderedSet<NSString *> *selection;
@property(nonatomic, copy) NSString *selectionPanel;
@property(nonatomic, strong) UISegmentedControl *propertyControl;
@property(nonatomic, strong) UIButton *multi;
@property(nonatomic, strong) UIButton *pickerButton;
@property(nonatomic, strong) UIButton *clearButton;
@property(nonatomic, strong) UIButton *styleCopyButton;
@property(nonatomic, strong) UIButton *pasteButton;
@property(nonatomic, copy) NSDictionary *copiedStyle;
@property(nonatomic, strong) UIStackView *swatches;
@property(nonatomic, strong) UISlider *slider;
@property(nonatomic, strong) UILabel *metric;
@property(nonatomic, strong) UILabel *note;
@property(nonatomic, strong) UIBarButtonItem *undoItem;
@property(nonatomic, strong) UIBarButtonItem *redoItem;
@end

@implementation WTSkinEditor
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.document.name;
    self.selection = [NSMutableOrderedSet new];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.undoItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemUndo target:self action:@selector(goBackOne)];
    self.redoItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRedo target:self action:@selector(goForwardOne)];
    UIBarButtonItem *apply = [[UIBarButtonItem alloc] initWithTitle:@"应用" style:UIBarButtonItemStyleDone target:self action:@selector(applySkin)];
    self.navigationItem.rightBarButtonItems = @[apply, self.redoItem, self.undoItem];
    self.contentStack.spacing = 10;
    UIButton *layers = WTSkinButton(@"自由图层", self, @selector(openLayers));
    UIButtonConfiguration *config = layers.configuration;
    config.image = [UIImage systemImageNamed:@"square.3.layers.3d"];
    config.imagePadding = 6;
    layers.configuration = config;
    UIButton *motion = WTSkinButton(@"按键动效", self, @selector(openMotion));
    UIButtonConfiguration *motionConfig = motion.configuration;
    motionConfig.image = [UIImage systemImageNamed:@"waveform.path"];
    motionConfig.imagePadding = 6;
    motion.configuration = motionConfig;
    UIButton *layout = WTSkinButton(@"自由布局", self, @selector(openLayout));
    UIButton *capSize = WTSkinButton(@"键帽大小 · 分类 / 单键", self, @selector(openCapSizes));
    UIButtonConfiguration *capConfig = capSize.configuration;
    capConfig.image = [UIImage systemImageNamed:@"slider.horizontal.3"];
    capConfig.imagePadding = 6;
    capSize.configuration = capConfig;
    capSize.accessibilityHint = @"进入键帽大小编辑器，调整分类和单个按键。";
    self.glassButton = WTSkinButton(@"玻璃材质", nil, NULL);
    self.partsButton = WTSkinButton(@"随皮肤保存的组件", nil, NULL);
    self.glassButton.showsMenuAsPrimaryAction = self.partsButton.showsMenuAsPrimaryAction = YES;
    UIButton *letters = WTSkinButton(@"字符排版", self, @selector(openLegends));
    [self.contentStack addArrangedSubview:WTSkinSection(@"键帽与布局")];
    [self.contentStack addArrangedSubview:capSize];
    [self.contentStack addArrangedSubview:WTSkinRow(@[letters, layout])];
    [self.contentStack addArrangedSubview:WTSkinSection(@"背景与装饰")];
    [self.contentStack addArrangedSubview:WTSkinRow(@[WTSkinButton(@"区域与外框", self, @selector(openRegion)), self.glassButton, layers])];
    [self.contentStack addArrangedSubview:WTSkinRow(@[WTSkinButton(@"动态背景与粒子", self, @selector(openAmbient)), motion])];
    [self.contentStack addArrangedSubview:self.partsButton];
    [self.contentStack addArrangedSubview:WTSkinSection(@"局部样式 · 在预览中选键")];
    self.multi = WTSkinButton(@"多选", self, @selector(toggleMulti));
    self.multi.configurationUpdateHandler = ^(UIButton *button) {
        UIButtonConfiguration *config = button.selected ? [UIButtonConfiguration filledButtonConfiguration] :
                                                          [UIButtonConfiguration tintedButtonConfiguration];
        config.title = @"多选";
        config.contentInsets = NSDirectionalEdgeInsetsMake(6, 3, 6, 3);
        button.configuration = config;
    };
    NSMutableArray *buttons = [NSMutableArray arrayWithObject:self.multi];
    for (NSString *title in @[@"字符键", @"功能键", @"全选", @"清空"]) {
        UIButton *button = WTSkinButton(title, self, @selector(selectGroup:));
        button.tag = buttons.count;
        [buttons addObject:button];
    }
    [self.contentStack addArrangedSubview:WTSkinRow(buttons)];
    self.propertyControl = [[UISegmentedControl alloc] initWithItems:@[@"键帽", @"文字图标", @"圆角", @"投影", @"背景"]];
    self.propertyControl.selectedSegmentIndex = 0;
    [self.propertyControl addTarget:self action:@selector(updateControls) forControlEvents:UIControlEventValueChanged];
    [self.propertyControl.heightAnchor constraintGreaterThanOrEqualToConstant:38].active = YES;
    [self.contentStack addArrangedSubview:self.propertyControl];
    self.gradientButton = WTSkinButton(@"渐变", self, nil);
    self.gradientButton.showsMenuAsPrimaryAction = YES;
    self.surfaceOptions = WTSkinButton(@"样式", self, nil);
    self.surfaceOptions.showsMenuAsPrimaryAction = YES;
    self.materialButton = WTSkinButton(@"材质", self, nil);
    self.materialButton.showsMenuAsPrimaryAction = YES;
    self.surfaceTools = WTSkinRow(@[WTSkinButton(@"图片", self, @selector(chooseImage)), self.gradientButton,
                                    self.surfaceOptions, self.materialButton, WTSkinButton(@"清贴图", self, @selector(clearSurface))]);
    [self.contentStack addArrangedSubview:self.surfaceTools];
    NSMutableArray *chips = [NSMutableArray new];
    for (NSNumber *color in @[@0xFFFFFF, @0xBBE7D8, @0x167867, @0xF9C5D3, @0xF5BF83, @0x80B1E6, @0x455165, @0x15181B]) {
        NSUInteger rgb = color.unsignedIntegerValue;
        UIButton *chip = [UIButton new];
        chip.backgroundColor = [UIColor colorWithRed:(rgb >> 16)/255.0 green:((rgb >> 8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
        chip.layer.cornerRadius = 10;
        chip.layer.borderWidth = 1;
        chip.layer.borderColor = UIColor.separatorColor.CGColor;
        chip.accessibilityLabel = [NSString stringWithFormat:@"颜色 #%06lX", (unsigned long)rgb];
        [chip addTarget:self action:@selector(useChip:) forControlEvents:UIControlEventTouchUpInside];
        [chip.heightAnchor constraintEqualToConstant:40].active = YES;
        [chips addObject:chip];
    }
    self.swatches = WTSkinRow(chips);
    [self.contentStack addArrangedSubview:self.swatches];
    self.metric = [UILabel new];
    self.metric.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.metric.adjustsFontSizeToFitWidth = YES;
    self.slider = WTSkinSlider();
    self.slider.maximumValue = 100;
    [self.slider addTarget:self action:@selector(previewMetric) forControlEvents:UIControlEventValueChanged];
    [self.slider addTarget:self action:@selector(commitMetric) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    [self.slider addTarget:self action:@selector(renderPanel) forControlEvents:UIControlEventTouchCancel];
    UIStackView *row = WTSkinRow(@[self.metric, self.slider]);
    row.distribution = UIStackViewDistributionFill;
    [self.metric.widthAnchor constraintEqualToAnchor:row.widthAnchor multiplier:.34].active = YES;
    [self.contentStack addArrangedSubview:WTSkinNumberRow(self, row, self.slider)];
    self.pickerButton = WTSkinButton(@"自选颜色", self, @selector(pickColor));
    self.clearButton = WTSkinButton(@"还原此项", self, @selector(clearValue));
    self.styleCopyButton = WTSkinButton(@"复制样式", self, @selector(captureAppearance));
    self.pasteButton = WTSkinButton(@"粘贴样式", self, @selector(pasteAppearance));
    [self.contentStack addArrangedSubview:WTSkinRow(@[self.pickerButton, self.clearButton, self.styleCopyButton, self.pasteButton])];
    self.note = [UILabel new];
    self.note.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.note.textColor = UIColor.secondaryLabelColor;
    self.note.numberOfLines = 0;
    [self.contentStack addArrangedSubview:self.note];
}

- (void)viewWillAppear:(BOOL)animated {
    self.local = WTLiveSkinSettings() ?: WTDefaults();
    [super viewWillAppear:animated];
}

- (void)renderPanel {
    if (![self.panel isEqual:self.selectionPanel]) {
        self.selectionPanel = self.panel;
        [self.selection removeAllObjects];
        self.multi.selected = NO;
    }
    [self updateSkinMenus];
    self.settings = WTSkinMergedSettings(self.local, self.document.style) ?: self.document.style;
    self.canvas.imageDirectory = self.document.imageDirectory;
    [super renderPanel];
    [self.selection intersectSet:[NSSet setWithArray:[self.display[@"frames"] allKeys] ?: @[]]];
    for (WTPreviewKeyButton *button in self.canvas.keyButtons) {
        [button addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPress:)]];
    }
    [self updateControls];
}

- (void)openCapSizes {
    WTSkinCapSizeEditor *page = [WTSkinCapSizeEditor new];
    page.document = self.document;
    page.parentEditor = self;
    page.initialKeys = self.selection.array;
    page.panel = self.panel;
    [page loadViewIfNeeded];
    page.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    page.pressState.selectedSegmentIndex = self.pressState.selectedSegmentIndex;
    [self.navigationController pushViewController:page animated:YES];
}

- (void)changeGlass:(NSString *)region mode:(NSInteger)mode {
    NSMutableDictionary *style = [self.document.style mutableCopy];
    NSMutableDictionary *glass = [style[WTSkinGlass] mutableCopy];
    glass[region] = mode ? @(mode) : nil;
    style[WTSkinGlass] = [glass copy];
    [self store:[style copy]];
}

- (void)captureParts:(NSArray *)names remove:(BOOL)remove {
    NSMutableDictionary *style = [self.document.style mutableCopy];
    NSMutableDictionary *parts = [style[WTSkinParts] mutableCopy];
    NSDictionary *live = remove ? nil : WTLiveSkinSettings();
    for (NSString *part in names) {
        if (remove) [parts removeObjectForKey:part];
        else {
            NSDictionary *value = WTSkinCapturePart(part, live);
            if (!value) {
                WTSkinMessage(self, @"未收录", @"无法读取当前组件设置，已保留原草稿。");
                return;
            }
            parts[part] = value;
        }
    }
    if (live) self.local = live;
    style[WTSkinParts] = [parts copy];
    [self store:[style copy]];
}

- (void)updateSkinMenus {
    __weak typeof(self) weakSelf = self;
    NSDictionary *glass = self.document.style[WTSkinGlass];
    NSMutableArray *regions = [NSMutableArray new];
    NSArray *modes = @[@"关闭", @"标准", @"清透"];
    for (NSArray *pair in @[@[@"panel", @"键盘底板"], @[@"keys", @"普通键与空格"], @[@"function", @"功能键"]]) {
        NSString *region = pair[0];
        NSInteger current = [glass[region] integerValue];
        NSMutableArray *choices = [NSMutableArray new];
        for (NSInteger mode = 0; mode < 3; mode++) {
            UIAction *choice = [UIAction actionWithTitle:modes[mode] image:nil identifier:nil handler:^(__unused UIAction *action) {
                [weakSelf changeGlass:region mode:mode];
            }];
            choice.state = current == mode ? UIMenuElementStateOn : UIMenuElementStateOff;
            [choices addObject:choice];
        }
        [regions addObject:[UIMenu menuWithTitle:[NSString stringWithFormat:@"%@ · %@", pair[1], modes[current]] children:choices]];
    }
    NSString *info = WTSystemGlassAvailable() ? @"系统玻璃 · 浅色与深色共用" :
        UIAccessibilityIsReduceTransparencyEnabled() ? @"已降低透明度，仅保存玻璃设置" : @"当前环境不支持系统玻璃，仅保存设置";
    self.glassButton.menu = [UIMenu menuWithTitle:info children:regions];
    UIButtonConfiguration *config = self.glassButton.configuration;
    config.title = glass.count ? [NSString stringWithFormat:@"系统玻璃 · %lu", (unsigned long)glass.count] : @"系统玻璃";
    self.glassButton.configuration = config;

    NSDictionary *parts = self.document.style[WTSkinParts];
    NSMutableArray *items = [NSMutableArray new];
    for (NSArray *pair in @[@[@"font", @"全局、Logo 和空格字体"], @[@"icons", @"自定义图标"],
                           @[@"sound", @"通用与分类按键音"], @[@"layout", @"按键布局、移除、热区与换位"],
                           @[@"bars", @"字号、尺寸与顶栏底色开关"], @[@"labels", @"Logo、空格和回车内容"]]) {
        NSString *name = pair[0];
        BOOL selected = parts[name] != nil;
        UIAction *item = [UIAction actionWithTitle:pair[1] image:nil identifier:nil handler:^(__unused UIAction *action) {
            [weakSelf captureParts:@[name] remove:selected];
        }];
        item.state = selected ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:item];
    }
    if (parts.count) {
        [items addObject:[UIAction actionWithTitle:@"用当前设置更新已选项" image:[UIImage systemImageNamed:@"arrow.clockwise"]
            identifier:nil handler:^(__unused UIAction *action) {
                [weakSelf captureParts:parts.allKeys remove:NO];
            }]];
    }
    self.partsButton.menu = [UIMenu menuWithTitle:@"勾选收录当前设置和素材，随皮肤应用及导出" children:items];
    config = self.partsButton.configuration;
    config.title = parts.count ? [NSString stringWithFormat:@"皮肤组件 · %lu", (unsigned long)parts.count] : @"皮肤组件";
    self.partsButton.configuration = config;
}

- (void)openLayout {
    WTSkinLayoutEditor *page = [WTSkinLayoutEditor new];
    page.document = self.document;
    page.parentEditor = self;
    page.initialKeys = self.selection.array;
    page.panel = self.panel;
    [page loadViewIfNeeded];
    page.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    [self.navigationController pushViewController:page animated:YES];
}

- (void)openLegends {
    WTSkinLegendEditor *page = [WTSkinLegendEditor new];
    page.document = self.document;
    page.parentEditor = self;
    page.initialKeys = self.selection.array;
    page.panel = self.panel;
    [page loadViewIfNeeded];
    page.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    page.pressState.selectedSegmentIndex = self.pressState.selectedSegmentIndex;
    [self.navigationController pushViewController:page animated:YES];
}

- (void)openAmbient {
    WTSkinAmbientEditor *page = [WTSkinAmbientEditor new];
    page.document = self.document;
    page.parentEditor = self;
    page.panel = self.panel;
    [page loadViewIfNeeded];
    page.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    [self.navigationController pushViewController:page animated:YES];
}

- (void)openRegion {
    WTSkinRegionEditor *page = [WTSkinRegionEditor new];
    page.document = self.document;
    page.parentEditor = self;
    page.panel = self.panel;
    [page loadViewIfNeeded];
    page.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    [self.navigationController pushViewController:page animated:YES];
}

- (void)openMotion {
    WTSkinMotionEditor *page = [WTSkinMotionEditor new];
    page.document = self.document;
    page.parentEditor = self;
    page.panel = self.panel;
    [page loadViewIfNeeded];
    page.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    [self.navigationController pushViewController:page animated:YES];
}

- (void)openLayers {
    WTSkinLayerEditor *page = [WTSkinLayerEditor new];
    page.document = self.document;
    page.parentEditor = self;
    page.panel = self.panel;
    [page loadViewIfNeeded];
    page.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    page.pressState.selectedSegmentIndex = self.pressState.selectedSegmentIndex;
    [self.navigationController pushViewController:page animated:YES];
}

- (void)longPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    self.multi.selected = YES;
    [self.selection addObject:((WTPreviewKeyButton *)gesture.view).keyID];
    [self updateControls];
}

- (void)selectKey:(WTPreviewKeyButton *)button {
    if (!self.multi.selected) [self.selection removeAllObjects];
    if ([self.selection containsObject:button.keyID]) [self.selection removeObject:button.keyID];
    else [self.selection addObject:button.keyID];
    if (self.propertyControl.selectedSegmentIndex == 4) self.propertyControl.selectedSegmentIndex = 0;
    [self updateControls];
}

- (void)toggleMulti {
    self.multi.selected = !self.multi.selected;
    if (!self.multi.selected && self.selection.count > 1) {
        NSString *last = self.selection.lastObject;
        [self.selection removeAllObjects];
        [self.selection addObject:last];
    }
    [self updateControls];
}

- (void)selectGroup:(UIButton *)sender {
    [self.selection removeAllObjects];
    for (WTPreviewKeyButton *key in self.canvas.keyButtons) {
        NSString *slot = WTPanelFunctionSlot(self.panel, key.keyID);
        BOOL function = slot && ![slot isEqual:@"comma"] && ![slot isEqual:@"at"];
        if (sender.tag == 3 || (sender.tag == 1 && !function) || (sender.tag == 2 && function))
            [self.selection addObject:key.keyID];
    }
    self.multi.selected = self.selection.count > 1;
    if (self.propertyControl.selectedSegmentIndex == 4) self.propertyControl.selectedSegmentIndex = 0;
    [self updateControls];
}

- (NSString *)propertyName {
    return @[self.pressState.selectedSegmentIndex ? @"pressed" : @"fill", @"tint", @"radius", @"shadow", @"background"][self.propertyControl.selectedSegmentIndex];
}

- (UIColor *)currentColor {
    if (self.propertyControl.selectedSegmentIndex == 4) return self.canvas.regionColor ?: self.canvas.backgroundColor;
    for (WTPreviewKeyButton *key in self.canvas.keyButtons) {
        if ([key.keyID isEqual:self.selection.firstObject])
            return self.propertyControl.selectedSegmentIndex == 1 ? [key titleColorForState:UIControlStateNormal] : key.backgroundColor;
    }
    return UIColor.labelColor;
}

- (void)updateControls {
    NSInteger index = self.propertyControl.selectedSegmentIndex;
    BOOL background = index == 4;
    BOOL enabled = background || self.selection.count > 0;
    BOOL color = index < 2 || background;
    NSString *title = nil;
    CGFloat first = -1;
    BOOL mixed = NO;
    for (WTPreviewKeyButton *key in self.canvas.keyButtons) {
        BOOL selected = !background && [self.selection containsObject:key.keyID];
        key.layer.borderWidth = selected ? 2 : 0;
        key.layer.borderColor = UIColor.systemBlueColor.CGColor;
        if (!selected) { key.accessibilityTraits &= ~UIAccessibilityTraitSelected; continue; }
        key.accessibilityTraits |= UIAccessibilityTraitSelected;
        title = key.accessibilityLabel;
        CGFloat metric;
        if (index == 2) metric = [(key.customRadius ?: self.settings[WTRadius]) doubleValue];
        else if (index == 3) metric = key.shadowStyle.count ? [(key.shadowStyle[@"opacity"] ?: @.3) doubleValue]*100 : 0;
        else metric = CGColorGetAlpha((index == 1 ? [key titleColorForState:UIControlStateNormal] : key.backgroundColor).CGColor)*100;
        if (first < 0) first = metric;
        else if (round(first) != round(metric)) mixed = YES;
    }
    if (background) first = CGColorGetAlpha((self.canvas.regionColor ?: self.canvas.backgroundColor).CGColor)*100;
    self.status.text = background ? @"编辑当前深浅模式下的键盘背景" : !enabled ? @"轻点选键，长按可多选。也可以按类型批量选择。" :
        self.selection.count == 1 ? [NSString stringWithFormat:@"已选 · %@", title ?: @"按键"] :
        [NSString stringWithFormat:@"已选 %lu 个按键", (unsigned long)self.selection.count];
    if ([self.display[@"reference"] boolValue] || ![self.catalog[self.panel][@"frames"] count])
        self.status.text = [@"参考布局 · " stringByAppendingString:self.status.text];
    if (self.display[@"geometryOK"] && ![self.display[@"geometryOK"] boolValue])
        self.status.text = @"此布局在当前尺寸下有冲突，已预览原始键位。请进入自由布局调整。";
    else if (self.document.style[WTSkinParts][@"layout"] && !self.display[@"native"])
        self.status.text = [@"旧键位记录 · " stringByAppendingString:self.status.text];
    if (!self.canvas.keyButtons.count) self.status.text = @"该面板暂无键位，请先用真键盘打开一次。";
    self.surfaceTools.hidden = index != 0 && !background;
    if (!self.surfaceTools.hidden) [self updateSurfaceTools:enabled];
    self.undoItem.enabled = self.document.canUndo;
    self.redoItem.enabled = self.document.canRedo;
    self.pickerButton.hidden = self.swatches.hidden = !color;
    self.swatches.userInteractionEnabled = self.pickerButton.enabled = self.clearButton.enabled = self.slider.enabled = enabled;
    self.swatches.alpha = enabled ? 1 : .4;
    self.styleCopyButton.enabled = !background && self.selection.count == 1;
    self.pasteButton.enabled = !background && self.selection.count && self.copiedStyle != nil;
    self.slider.maximumValue = index == 2 ? 22 : 100;
    self.slider.value = MAX(0, first);
    self.slider.accessibilityLabel = index == 2 ? @"圆角" : index == 3 ? @"投影强度" : @"不透明度";
    NSString *unit = index == 2 ? @" pt" : @"%";
    NSString *baseline = nil;
    if (index == 2) baseline = [NSString stringWithFormat:@"%@ pt（整体圆角）", self.settings[WTRadius] ?: @9];
    else if (index == 3) {
        NSDictionary *shadow = [self.settings[WTKeyShadowMode] boolValue] ? nil : self.settings[WTGlobalKeyShadow];
        baseline = [NSString stringWithFormat:@"%.0f%%（无单键覆盖）", shadow.count ? [(shadow[@"opacity"] ?: @.3) doubleValue]*100 : 0.0];
    } else {
        BOOL dark = self.appearance.selectedSegmentIndex == 1;
        NSArray *keys = self.selection.array;
        NSDictionary *cleared = [self change:self.settings keys:keys value:nil];
        NSMutableOrderedSet *defaults = [NSMutableOrderedSet orderedSet];
        if (background) {
            UIColor *fallback = WTThemeColor(cleared, dark, @"background");
            [defaults addObject:[NSString stringWithFormat:@"%.0f%%", fallback ? CGColorGetAlpha(fallback.CGColor)*100 : 100.0]];
        } else for (NSString *key in keys) {
            NSString *source = self.display[@"colors"][key] ?: key;
            UIColor *fallback = WTPreviewColor(cleared, self.panel, source, self.propertyName, dark);
            [defaults addObject:[NSString stringWithFormat:@"%.0f%%", fallback ? CGColorGetAlpha(fallback.CGColor)*100 : 100.0]];
        }
        baseline = defaults.count ? [NSString stringWithFormat:@"%@（随配色）", [defaults.array componentsJoinedByString:@" / "]] : @"随配色，选键后显示";
    }
    WTSkinNumberSpec(self.slider, unit, baseline, 1);
    [self showMetric];
    if (!enabled || mixed) self.metric.text = [self.slider.accessibilityLabel stringByAppendingString:mixed ? @" · 混合" : @" · —"];
    if ([self.document.style[WTSkinGlass] count] && !WTSystemGlassAvailable())
        self.note.text = @"已保存玻璃样式。需在支持系统玻璃的 iOS 26 或更新版本中关闭「降低透明度」才能显示。";
    else if ([self.document.style[WTSkinGlass] count] && !self.surfaceTools.hidden && enabled)
        self.note.text = @"玻璃叠在底色和贴图上。降低底色或图片的不透明度，可以透出下方内容。";
    else if (!self.surfaceTools.hidden && enabled)
        self.note.text = @"色板和滑杆调整底色。图片或渐变叠在底色上，可在「样式」单独调节。按下时默认沿用普通键帽效果。";
    else if (index == 3 && ![self.settings[WTKeyShadowMode] boolValue])
        self.note.text = @"修改投影会开启逐键阴影。圆角和投影在深浅模式下共用。";
    else if (index <= 1 && ![self.settings[WTKeyColorMode] boolValue])
        self.note.text = @"修改按键颜色会开启逐键配色。点「应用」后才会更新键盘。";
    else self.note.text = index == 2 || index == 3 ? @"圆角与投影由深浅模式共用。更改自动存入草稿。" :
        @"草稿自动保存。点「应用」后才会启用主题并更新键盘。";
}

- (void)showMetric {
    self.metric.text = [NSString stringWithFormat:@"%@ %.0f%@", self.slider.accessibilityLabel, self.slider.value,
                        self.propertyControl.selectedSegmentIndex == 2 ? @" pt" : @"%"];
}

- (void)previewMetric {
    [self showMetric];
    if (!self.slider.tracking) { [self commitMetric]; return; }
    if (!WTSkinPreviewTick(self.slider)) return;
    NSInteger index = self.propertyControl.selectedSegmentIndex;
    CGFloat value = round(self.slider.value);
    if (index == 4) {
        UIColor *sample = [(self.canvas.regionColor ?: self.canvas.backgroundColor) colorWithAlphaComponent:value/100];
        self.canvas.regionColor = sample;
        if (!self.canvas.regionHeader) self.canvas.backgroundColor = sample;
        [self.canvas setNeedsLayout];
    }
    for (WTPreviewKeyButton *key in self.canvas.keyButtons) {
        if (![self.selection containsObject:key.keyID]) continue;
        if (index == 0) key.backgroundColor = [key.backgroundColor colorWithAlphaComponent:value/100];
        if (index == 1) {
            key.tintColor = [[key titleColorForState:UIControlStateNormal] colorWithAlphaComponent:value/100];
            [key setTitleColor:key.tintColor forState:UIControlStateNormal];
        }
        if (index == 2) key.customRadius = @(value);
        if (index == 3) key.layer.shadowOpacity = value/100;
    }
    if (index == 2 || index == 0) [self.canvas setNeedsLayout];
}

- (NSDictionary *)change:(NSDictionary *)style keys:(NSArray *)keys value:(id)value {
    return WTSkinEdit(style, self.panel, keys, self.display[@"colors"], self.appearance.selectedSegmentIndex == 1,
                      self.propertyName, value);
}

// The style buffer lives only in this editor. It never touches the system pasteboard.
- (void)captureAppearance {
    NSString *key = self.selection.firstObject;
    if (!key) return;
    NSString *source = self.display[@"colors"][key] ?: key;
    NSMutableDictionary *copy = [NSMutableDictionary new];
    for (NSString *role in @[@"fill", @"pressed", @"tint"])
        copy[role] = WTSkinRGBA(WTPreviewColor(self.settings, self.panel, source, role, self.appearance.selectedSegmentIndex == 1));
    for (NSString *role in @[@"fill", @"pressed"]) {
        NSDictionary *items = self.settings[WTSkinSurfaces];
        NSString *slot = WTResolvedKeyColorKey(items, self.panel, source, self.appearance.selectedSegmentIndex == 1, role);
        copy[[@"surface." stringByAppendingString:role]] = items[slot];
        NSDictionary *materials = self.settings[WTSkinMaterials];
        NSString *code = WTResolvedKeyColorKey(materials, self.panel, source, self.appearance.selectedSegmentIndex == 1, role);
        copy[[@"material." stringByAppendingString:role]] = materials[code];
    }
    for (WTPreviewKeyButton *button in self.canvas.keyButtons) {
        if (![button.keyID isEqual:key]) continue;
        copy[@"radius"] = button.customRadius ?: self.settings[WTRadius];
        if (button.shadowStyle.count) copy[@"shadow"] = button.shadowStyle;
        break;
    }
    self.copiedStyle = copy;
    [self updateControls];
    self.note.text = @"已复制当前模式的配色、贴图、材质、圆角和投影，可跨面板粘贴。";
}

- (void)pasteAppearance {
    if (!self.copiedStyle || !self.selection.count) return;
    NSDictionary *next = self.document.style;
    for (NSString *property in @[@"fill", @"pressed", @"tint", @"radius", @"shadow", @"surface.fill", @"surface.pressed", @"material.fill", @"material.pressed"])
        next = WTSkinEdit(next, self.panel, self.selection.array, self.display[@"colors"],
                          self.appearance.selectedSegmentIndex == 1, property, self.copiedStyle[property]);
    [self store:next];
}

- (void)commitMetric {
    CGFloat value = round(self.slider.value);
    NSInteger index = self.propertyControl.selectedSegmentIndex;
    NSDictionary *next = self.document.style;
    if (index == 4) next = [self change:next keys:@[] value:WTSkinRGBA([(self.canvas.regionColor ?: self.canvas.backgroundColor) colorWithAlphaComponent:value/100])];
    else for (WTPreviewKeyButton *key in self.canvas.keyButtons) {
        if (![self.selection containsObject:key.keyID]) continue;
        id metric = @(value);
        if (index == 3) {
            NSMutableDictionary *shadow = [key.shadowStyle mutableCopy] ?: [NSMutableDictionary new];
            shadow[@"opacity"] = @(value/100);
            metric = shadow;
        } else if (index != 2) {
            UIColor *base = index == 1 ? [key titleColorForState:UIControlStateNormal] : key.backgroundColor;
            metric = WTSkinRGBA([base colorWithAlphaComponent:value/100]);
            if (!metric) continue;
        }
        next = [self change:next keys:@[key.keyID] value:metric];
    }
    [self store:next];
}

- (void)store:(NSDictionary *)style {
    NSError *error = nil;
    BOOL ok = [self.document edit:style error:&error];
    [self renderPanel];
    if (!ok) WTSkinMessage(self, @"草稿未保存", error.localizedDescription);
}
- (void)goBackOne {
    NSError *error = nil;
    if ([self.document undo:&error]) [self renderPanel];
    else WTSkinMessage(self, @"无法撤销", error.localizedDescription);
}
- (void)goForwardOne {
    NSError *error = nil;
    if ([self.document redo:&error]) [self renderPanel];
    else WTSkinMessage(self, @"无法重做", error.localizedDescription);
}
- (NSDictionary *)surfaceForKey:(NSString *)key {
    NSDictionary *items = self.document.style[WTSkinSurfaces];
    BOOL dark = self.appearance.selectedSegmentIndex == 1;
    if (self.propertyControl.selectedSegmentIndex == 4) return items[dark ? @"dark.background" : @"light.background"];
    if (!key) return nil;
    NSString *source = self.display[@"colors"][key] ?: key;
    return items[WTIndividualKeyColorStorageKey(items, self.panel, source, dark, self.propertyName)];
}

- (void)editSurfaces:(NSDictionary *(^)(NSDictionary *))change {
    BOOL background = self.propertyControl.selectedSegmentIndex == 4;
    NSString *property = [@"surface." stringByAppendingString:self.propertyName];
    NSDictionary *next = self.document.style;
    for (NSString *key in background ? @[@""] : self.selection.array) {
        NSDictionary *old = [self surfaceForKey:key];
        NSDictionary *item = change(old);
        if (item == old) continue;
        next = WTSkinEdit(next, self.panel, @[key], self.display[@"colors"],
                          self.appearance.selectedSegmentIndex == 1, property, item);
    }
    [self store:next];
}

- (void)clearSurface { [self editSurfaces:^NSDictionary *(__unused NSDictionary *old) { return nil; }]; }

- (void)chooseImage {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *source = urls.firstObject;
    if (!source) return;
    BOOL background = self.propertyControl.selectedSegmentIndex == 4;
    NSURL *directory = self.document.imageDirectory;
    // Freeze the target while decoding: navigation and panel changes must not redirect the import.
    NSArray *keys = self.selection.array;
    NSString *panel = self.panel;
    NSDictionary *sources = self.display[@"colors"];
    NSString *property = [@"surface." stringByAppendingString:self.propertyName];
    BOOL dark = self.appearance.selectedSegmentIndex == 1;
    self.view.userInteractionEnabled = NO;
    for (UIBarButtonItem *item in self.navigationItem.rightBarButtonItems) item.enabled = NO;
    self.note.text = @"正在处理图片…";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSDictionary *asset = WTImportSkinImage(source, background, directory, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.view.userInteractionEnabled = YES;
            self.navigationItem.rightBarButtonItems.firstObject.enabled = YES;
            if (!self.navigationController) {
                if (asset) [NSFileManager.defaultManager removeItemAtURL:[directory URLByAppendingPathComponent:asset[@"file"]] error:NULL];
                return;
            }
            if (!asset) {
                [self updateControls];
                WTSkinMessage(self, @"无法导入图片", error.localizedDescription);
                return;
            }
            NSDictionary *item = @{@"file":asset[@"file"], @"mode":background ? @"cover" : @"slice",
                                   @"inset":@20, @"opacity":@1};
            NSDictionary *next = WTSkinEdit(self.document.style, panel, keys, sources, dark, property, item);
            [self store:next];
            if (![self.document.style isEqual:next])
                [NSFileManager.defaultManager removeItemAtURL:[directory URLByAppendingPathComponent:asset[@"file"]] error:NULL];
        });
    });
}

- (UIMenu *)surfaceMenu:(NSString *)title field:(NSString *)field labels:(NSArray *)labels values:(NSArray *)values
                 sample:(NSDictionary *)sample {
    __weak typeof(self) weakSelf = self;
    NSMutableArray *actions = [NSMutableArray new];
    for (NSUInteger i = 0; i < values.count; i++) {
        id value = values[i];
        UIAction *action = [UIAction actionWithTitle:labels[i] image:nil identifier:nil handler:^(__unused UIAction *sender) {
            [weakSelf editSurfaces:^NSDictionary *(NSDictionary *old) {
                BOOL tileSize = [field isEqual:@"tileWidth"];
                if (tileSize ? !old[@"file"] : !old[field]) return old;
                NSMutableDictionary *item = [old mutableCopy];
                item[field] = value;
                if ([field isEqual:@"inset"]) item[@"mode"] = @"slice";
                if (tileSize) item[@"mode"] = @"tile";
                if ([item[@"mode"] isEqual:@"tile"]) item[@"tileWidth"] = item[@"tileWidth"] ?: @24;
                else [item removeObjectForKey:@"tileWidth"];
                return [item copy];
            }];
        }];
        if ([sample[field] isEqual:value]) action.state = UIMenuElementStateOn;
        [actions addObject:action];
    }
    return [UIMenu menuWithTitle:title children:actions];
}

- (NSDictionary *)materialForKey:(NSString *)key {
    NSDictionary *items = self.document.style[WTSkinMaterials];
    BOOL dark = self.appearance.selectedSegmentIndex == 1;
    if (self.propertyControl.selectedSegmentIndex == 4) return items[dark ? @"dark.background" : @"light.background"];
    if (!key) return nil;
    NSString *source = self.display[@"colors"][key] ?: key;
    return items[WTIndividualKeyColorStorageKey(items, self.panel, source, dark, self.propertyName)];
}

- (NSDictionary *)defaultMaterial {
    BOOL dark = self.appearance.selectedSegmentIndex == 1;
    return @{@"stroke":@{@"size":@.5, @"color":@[@1,@1,@1,dark ? @.28 : @.78]},
             @"light":@{@"size":@40, @"color":@[@1,@1,@1,dark ? @.13 : @.36]},
             @"shade":@{@"size":@3, @"y":@(-1), @"color":@[@.04,@.07,@.14,dark ? @.38 : @.16]},
             @"lines":@{@"size":@4, @"color":dark ? @[@1,@1,@1,@.1] : @[@0,@0,@0,@.09]}};
}

// One undo step per edit, preserving other effects on each selected key.
- (void)editMaterial:(NSString *)part field:(NSString *)field value:(id)value {
    BOOL background = self.propertyControl.selectedSegmentIndex == 4;
    NSString *property = [@"material." stringByAppendingString:self.propertyName];
    NSDictionary *next = self.document.style;
    NSDictionary *defaults = self.defaultMaterial;
    for (NSString *key in background ? @[@""] : self.selection.array) {
        NSDictionary *item = value;
        if (part) {
            NSMutableDictionary *material = [[self materialForKey:key] mutableCopy] ?: [NSMutableDictionary new];
            if (field) {
                NSMutableDictionary *component = [(material[part] ?: defaults[part]) mutableCopy];
                component[field] = value;
                material[part] = [component copy];
            } else material[part] = value;
            item = material.count ? [material copy] : nil;
        }
        next = WTSkinEdit(next, self.panel, @[key], self.display[@"colors"],
                          self.appearance.selectedSegmentIndex == 1, property, item);
    }
    [self store:next];
}

- (UIMenu *)materialSizes:(NSArray *)sizes title:(NSString *)title part:(NSString *)part
                    field:(NSString *)field sample:(NSDictionary *)sample {
    __weak typeof(self) weakSelf = self;
    NSMutableArray *choices = [NSMutableArray new];
    for (NSNumber *size in sizes) {
        NSString *unit = [part isEqual:@"light"] ? @"%" : @" pt";
        NSString *label = [size.stringValue stringByAppendingString:unit];
        UIAction *item = [UIAction actionWithTitle:label image:nil identifier:nil handler:^(__unused UIAction *action) {
            [weakSelf editMaterial:part field:field value:size];
        }];
        if ([size isEqual:sample[field]]) item.state = UIMenuElementStateOn;
        [choices addObject:item];
    }
    return [UIMenu menuWithTitle:title children:choices];
}

- (UIMenu *)materialMenu {
    __weak typeof(self) weakSelf = self;
    NSDictionary *defaults = self.defaultMaterial;
    NSDictionary *sample = [self materialForKey:self.selection.firstObject];
    NSMutableArray *items = [NSMutableArray new], *presets = [NSMutableArray new];
    for (NSArray *row in @[@[@"柔光边缘", @"stroke", @"light", @"shade"], @[@"细斜纹", @"lines"],
                            @[@"磨砂条纹", @"lines", @"light", @"stroke"], @[@"凹面", @"shade", @"stroke"]]) {
        NSMutableDictionary *preset = [NSMutableDictionary new];
        for (NSUInteger i = 1; i < row.count; ++i) preset[row[i]] = defaults[row[i]];
        [presets addObject:[UIAction actionWithTitle:row.firstObject image:nil identifier:nil handler:^(__unused UIAction *action) {
            [weakSelf editMaterial:nil field:nil value:[preset copy]];
        }]];
    }
    [items addObject:[UIMenu menuWithTitle:@"替换为预设" children:presets]];
    for (NSArray *row in @[@[@"stroke", @"描边", @"宽度", @[@.25,@.5,@1,@1.5,@2,@3,@4]],
                            @[@"shade", @"内阴影", @"模糊半径", @[@.5,@1,@2,@3,@4,@6,@8,@12]],
                            @[@"light", @"顶部高光", @"覆盖高度", @[@10,@20,@30,@40,@50,@75,@100]],
                            @[@"lines", @"斜纹", @"线条间距", @[@2,@3,@4,@6,@8,@12,@16,@24]]]) {
        NSString *part = row[0];
        BOOL active = sample[part] != nil;
        NSMutableArray *controls = [NSMutableArray new];
        [controls addObject:[UIAction actionWithTitle:active ? @"关闭此项" : @"启用此项" image:nil identifier:nil handler:^(__unused UIAction *action) {
            [weakSelf editMaterial:part field:nil value:active ? nil : defaults[part]];
        }]];
        [controls addObject:[UIAction actionWithTitle:@"颜色与不透明度" image:nil identifier:nil handler:^(__unused UIAction *action) {
            weakSelf.gradientEndpoint = nil;
            weakSelf.materialColor = part;
            [weakSelf presentColorPicker];
        }]];
        [controls addObject:[self materialSizes:row[3] title:row[2] part:part field:@"size" sample:sample[part]]];
        if ([part isEqual:@"shade"])
            [controls addObject:[self materialSizes:@[@(-8),@(-4),@(-2),@(-1),@0,@1,@2,@4,@8]
                                               title:@"垂直偏移" part:part field:@"y" sample:sample[part]]];
        NSString *title = active ? [row[1] stringByAppendingString:@" · 已开启"] : row[1];
        [items addObject:[UIMenu menuWithTitle:title children:controls]];
    }
    [items addObject:[UIAction actionWithTitle:@"清除当前材质" image:nil identifier:nil handler:^(__unused UIAction *action) {
        [weakSelf editMaterial:nil field:nil value:nil];
    }]];
    BOOL pressed = [self.propertyName isEqual:@"pressed"];
    NSString *title = pressed ? @"按下材质 · 清除后沿用普通状态" : @"材质可叠加，独立于贴图和系统玻璃";
    if (self.selection.count > 1 && self.propertyControl.selectedSegmentIndex != 4)
        title = [title stringByAppendingString:@" · 显示首个选键的设置"];
    return [UIMenu menuWithTitle:title children:items];
}

- (void)updateSurfaceTools:(BOOL)enabled {
    BOOL background = self.propertyControl.selectedSegmentIndex == 4;
    NSDictionary *picture = nil, *gradient = nil;
    for (NSString *key in background ? @[@""] : self.selection.array) {
        NSDictionary *item = [self surfaceForKey:key];
        if (item[@"file"]) picture = item;
        else if (item) gradient = item;
    }
    for (UIButton *button in self.surfaceTools.arrangedSubviews) button.enabled = enabled;
    __weak typeof(self) weakSelf = self;
    NSMutableArray *colors = [NSMutableArray new];
    for (NSString *endpoint in @[@"from", @"to"]) {
        NSString *label = [endpoint isEqual:@"from"] ? @"选择起点颜色" : @"选择终点颜色";
        [colors addObject:[UIAction actionWithTitle:label image:nil identifier:nil handler:^(__unused UIAction *action) {
            weakSelf.materialColor = nil;
            weakSelf.gradientEndpoint = endpoint;
            [weakSelf presentColorPicker];
        }]];
    }
    self.gradientButton.menu = [UIMenu menuWithTitle:@"另一端默认使用底色" children:colors];
    self.materialButton.menu = enabled ? [self materialMenu] : nil;
    self.surfaceOptions.enabled = enabled && (picture || gradient);
    ((UIButton *)self.surfaceTools.arrangedSubviews.lastObject).enabled = self.surfaceOptions.enabled;
    NSMutableArray *menus = [NSMutableArray new];
    if (picture) {
        [menus addObject:[self surfaceMenu:@"图片缩放" field:@"mode" labels:@[@"铺满裁切", @"完整显示", @"拉伸", @"九宫格拉伸", @"平铺"]
                                    values:@[@"cover", @"fit", @"stretch", @"slice", @"tile"] sample:picture]];
        [menus addObject:[self surfaceMenu:@"平铺单元宽度" field:@"tileWidth" labels:@[@"4 pt", @"8 pt", @"12 pt", @"16 pt", @"24 pt", @"32 pt", @"48 pt", @"64 pt", @"96 pt", @"128 pt"]
                                    values:@[@4,@8,@12,@16,@24,@32,@48,@64,@96,@128] sample:picture]];
        [menus addObject:[self surfaceMenu:@"九宫格边距" field:@"inset" labels:@[@"10%", @"15%", @"20%", @"25%", @"33%", @"40%"]
                                    values:@[@10,@15,@20,@25,@33,@40] sample:picture]];
    }
    if (gradient)
        [menus addObject:[self surfaceMenu:@"渐变方向" field:@"angle" labels:@[@"向右", @"右下", @"向下", @"左下", @"向左", @"左上", @"向上", @"右上"]
                                    values:@[@0,@45,@90,@135,@180,@225,@270,@315] sample:gradient]];
    [menus addObject:[self surfaceMenu:@"效果不透明度" field:@"opacity" labels:@[@"10%", @"25%", @"50%", @"75%", @"90%", @"100%"]
                                values:@[@.1,@.25,@.5,@.75,@.9,@1] sample:picture ?: gradient]];
    self.surfaceOptions.menu = [UIMenu menuWithTitle:@"" children:menus];
}

- (void)clearValue { [self store:[self change:self.document.style keys:self.selection.array value:nil]]; }
- (void)useChip:(UIButton *)chip {
    [self store:[self change:self.document.style keys:self.selection.array value:WTSkinRGBA(chip.backgroundColor)]];
}
- (void)pickColor {
    self.materialColor = nil;
    self.gradientEndpoint = nil;
    [self presentColorPicker];
}
- (void)presentColorPicker {
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.supportsAlpha = YES;
    NSDictionary *item = self.gradientEndpoint ? [self surfaceForKey:self.selection.firstObject] : nil;
    picker.selectedColor = (item ? WTColorFromComponents(item[self.gradientEndpoint]) : nil) ?: self.currentColor ?: UIColor.labelColor;
    if (self.materialColor) {
        NSDictionary *part = [self materialForKey:self.selection.firstObject][self.materialColor] ?: self.defaultMaterial[self.materialColor];
        picker.selectedColor = WTColorFromComponents(part[@"color"]);
    }
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    NSArray *rgba = WTSkinRGBA(picker.selectedColor);
    if (self.materialColor) {
        NSString *part = self.materialColor;
        self.materialColor = nil;
        if (rgba) [self editMaterial:part field:@"color" value:rgba];
        return;
    }
    if (self.gradientEndpoint) {
        NSString *endpoint = self.gradientEndpoint;
        self.gradientEndpoint = nil;
        NSArray *base = WTSkinRGBA(self.currentColor);
        if (!base || !rgba) return;
        [self editSurfaces:^NSDictionary *(NSDictionary *old) {
            NSMutableDictionary *item = old[@"from"] ? [old mutableCopy] :
                [@{@"from":base, @"to":base, @"angle":@90, @"opacity":@1} mutableCopy];
            item[endpoint] = rgba;
            return [item copy];
        }];
        return;
    }
    if (rgba && (self.selection.count > 1 || ![rgba isEqual:WTSkinRGBA(self.currentColor)]))
        [self store:[self change:self.document.style keys:self.selection.array value:rgba]];
}
- (void)applySkin {
    if (!WTApplySkin(self, self.document, self.save)) return;
    self.note.text = @"已保存并请求重载。点左上角的键盘按钮，切到微信输入法试打。";
    self.status.text = @"已应用当前皮肤，点击左上角键盘可试打。";
}
@end

@interface WTSkinLibrary : UITableViewController <UIDocumentPickerDelegate>
@property(nonatomic, strong) NSURL *pendingExport;
@property(nonatomic) BOOL busy;
@property(nonatomic, strong) NSURL *directory;
@property(nonatomic, copy) NSArray<WTSkinDocument *> *documents;
@property(nonatomic, copy) BOOL (^apply)(NSDictionary *values);
@end

@implementation WTSkinLibrary
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"我的皮肤";
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    NSURL *root = [NSFileManager.defaultManager URLForDirectory:NSApplicationSupportDirectory
                    inDomain:NSUserDomainMask appropriateForURL:nil create:YES error:NULL];
    self.directory = [root URLByAppendingPathComponent:@"WeTypeTheme-Skins" isDirectory:YES];
}
- (void)reloadLibrary {
    NSError *error = nil;
    if (self.directory && [NSFileManager.defaultManager createDirectoryAtURL:self.directory
                                 withIntermediateDirectories:YES attributes:nil error:&error])
        self.documents = [WTSkinDocument documentsAt:self.directory error:&error];
    if (!self.documents) WTSkinMessage(self, @"无法打开皮肤库", error.localizedDescription);
    [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadLibrary];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 3 : self.documents.count;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"新建或导入" : @"本机草稿";
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (!section) return @"编辑系统玻璃、配色、图片、动效和图层。在「随皮肤保存的组件」勾选字体、声音等附加项；未选项沿用本机配置。候选行为和键盘额外留白不会随皮肤改变。";
    return self.documents.count ? @"点右侧菜单导出或分享 .wttskin。文件包含键帽字符、装饰文字、图片和勾选的组件素材，分享前请核对内容和素材授权。" : @"新建第一份皮肤，试试批量配色。";
}
- (void)open:(WTSkinDocument *)doc {
    WTSkinEditor *page = [WTSkinEditor new];
    page.document = doc;
    page.save = self.apply;
    [self.navigationController pushViewController:page animated:YES];
}
- (void)nameDocument:(WTSkinDocument *)existing source:(NSDictionary *)settings suggestion:(NSString *)suggestion {
    UIAlertController *prompt = [UIAlertController alertControllerWithTitle:existing ? @"重命名皮肤" : @"新建皮肤"
        message:nil preferredStyle:UIAlertControllerStyleAlert];
    [prompt addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = suggestion;
        field.placeholder = @"皮肤名称";
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak UIAlertController *weakPrompt = prompt;
    [prompt addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [prompt addAction:[UIAlertAction actionWithTitle:existing ? @"保存" : @"创建" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            NSString *name = weakPrompt.textFields.firstObject.text;
            NSError *error = nil;
            WTSkinDocument *doc = existing;
            if (!existing) doc = [WTSkinDocument createAt:self.directory name:name settings:settings error:&error];
            if (!doc || (existing && ![existing rename:name error:&error])) {
                dispatch_async(dispatch_get_main_queue(), ^{ WTSkinMessage(self, @"未保存", error.localizedDescription); });
            } else if (!existing) [self open:doc];
            else [self reloadLibrary];
        }]];
    [self presentViewController:prompt animated:YES completion:nil];
}
- (void)deleteDocument:(WTSkinDocument *)doc {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"删除「%@」？", doc.name]
        message:@"仅删除本机草稿，已应用的外观不变。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        NSError *error = nil;
        if ([doc remove:&error]) [self reloadLibrary];
        else dispatch_async(dispatch_get_main_queue(), ^{ WTSkinMessage(self, @"未删除", error.localizedDescription); });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)showBusy:(BOOL)busy {
    self.busy = busy;
    self.tableView.userInteractionEnabled = !busy;
    if (!busy) { self.navigationItem.rightBarButtonItem = nil; return; }
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    [spinner startAnimating];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:spinner];
}

- (void)clearExport {
    if (!self.pendingExport) return;
    [NSFileManager.defaultManager removeItemAtURL:self.pendingExport.URLByDeletingLastPathComponent error:NULL];
    self.pendingExport = nil;
}

- (void)exportDocument:(WTSkinDocument *)doc share:(BOOL)share {
    if (self.busy || self.presentedViewController) return;
    [self showBusy:YES];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSURL *file = WTExportSkin(doc, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showBusy:NO];
            if (!self.viewIfLoaded.window || self.navigationController.topViewController != self) {
                if (file) [NSFileManager.defaultManager removeItemAtURL:file.URLByDeletingLastPathComponent error:NULL];
                return;
            }
            if (!file) { WTSkinMessage(self, @"导出失败", error.localizedDescription); return; }
            if (!share) {
                [self clearExport];
                self.pendingExport = file;
                UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
                    initForExportingURLs:@[file] asCopy:YES];
                picker.delegate = self;
                [self presentViewController:picker animated:YES completion:nil];
                return;
            }
            UIActivityViewController *sheet = [[UIActivityViewController alloc]
                initWithActivityItems:@[file] applicationActivities:nil];
            NSUInteger index = [self.documents indexOfObjectIdenticalTo:doc];
            UIView *anchor = index == NSNotFound ? nil :
                [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:index inSection:1]].accessoryView;
            sheet.popoverPresentationController.sourceView = anchor ?: self.view;
            sheet.popoverPresentationController.sourceRect = anchor ? anchor.bounds :
                CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
            sheet.completionWithItemsHandler = ^(__unused UIActivityType type, __unused BOOL completed,
                                                  __unused NSArray *items, __unused NSError *failure) {
                [NSFileManager.defaultManager removeItemAtURL:file.URLByDeletingLastPathComponent error:NULL];
            };
            [self presentViewController:sheet animated:YES completion:nil];
        });
    });
}

- (void)dealloc {
    if (_pendingExport) [NSFileManager.defaultManager removeItemAtURL:_pendingExport.URLByDeletingLastPathComponent error:NULL];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    [self clearExport];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (self.pendingExport) { [self clearExport]; return; }
    NSURL *source = urls.firstObject;
    if (self.busy || !source) return;
    [self showBusy:YES];
    NSURL *library = self.directory;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        WTSkinDocument *doc = WTImportSkin(source, library, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showBusy:NO];
            if (self.navigationController.topViewController != self) return;
            if (!doc) { WTSkinMessage(self, @"导入失败", error.localizedDescription); return; }
            [self reloadLibrary];
            [self open:doc];
        });
    });
}

- (UIMenu *)menuForDocument:(WTSkinDocument *)doc {
    __weak WTSkinLibrary *owner = self;
    UIAction *apply = [UIAction actionWithTitle:@"应用皮肤" image:[UIImage systemImageNamed:@"checkmark.circle"]
        identifier:nil handler:^(__unused UIAction *action) {
            WTSkinLibrary *page = owner;
            if (page && WTApplySkin(page, doc, page.apply)) {
                WTSkinMessage(page, @"已保存并请求重载", doc.name);
            }
        }];
    UIAction *duplicate = [UIAction actionWithTitle:@"复制" image:[UIImage systemImageNamed:@"doc.on.doc"]
        identifier:nil handler:^(__unused UIAction *action) {
            [owner nameDocument:nil source:doc.style suggestion:[doc.name stringByAppendingString:@" 副本"]];
        }];
    UIAction *rename = [UIAction actionWithTitle:@"重命名" image:[UIImage systemImageNamed:@"pencil"]
        identifier:nil handler:^(__unused UIAction *action) {
            [owner nameDocument:doc source:nil suggestion:doc.name];
        }];
    UIAction *remove = [UIAction actionWithTitle:@"删除" image:[UIImage systemImageNamed:@"trash"]
        identifier:nil handler:^(__unused UIAction *action) { [owner deleteDocument:doc]; }];
    remove.attributes = UIMenuElementAttributesDestructive;
    UIAction *export = [UIAction actionWithTitle:@"导出到文件" image:[UIImage systemImageNamed:@"folder"]
        identifier:nil handler:^(__unused UIAction *action) { [owner exportDocument:doc share:NO]; }];
    UIAction *share = [UIAction actionWithTitle:@"分享皮肤" image:[UIImage systemImageNamed:@"square.and.arrow.up"]
        identifier:nil handler:^(__unused UIAction *action) { [owner exportDocument:doc share:YES]; }];
    return [UIMenu menuWithChildren:@[apply, export, share, duplicate, rename, remove]];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    if (path.section == 0) {
        cell.textLabel.text = @[@"以当前外观为基础", @"从默认外观开始", @"导入皮肤"][path.row];
        cell.imageView.image = [UIImage systemImageNamed:@[@"paintpalette", @"plus.circle", @"square.and.arrow.down"][path.row]];
        if (path.row == 2) cell.detailTextLabel.text = @".wttskin 文件将另存为草稿，不会自动应用";
    } else {
        WTSkinDocument *doc = self.documents[path.row];
        cell.textLabel.text = doc.name;
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 项配色 · %lu 项效果 · %lu 组图层",
            (unsigned long)[doc.style[WTCustomColors] count], (unsigned long)[doc.style[WTSkinSurfaces] count], (unsigned long)[doc.style[WTSkinLayers] count]];
        if ([doc.style[WTSkinParts] count] || [doc.style[WTSkinGlass] count] || [doc.style[WTSkinLegends] count] || [doc.style[WTSkinRegions] count] || [doc.style[WTSkinAmbient] count]) {
            NSArray *names = @[@"字体", @"图标", @"音效", @"布局", @"字号与顶栏", @"自定义文字"];
            NSArray *keys = @[@"font", @"icons", @"sound", @"layout", @"bars", @"labels"];
            NSMutableArray *included = [NSMutableArray new];
            if ([doc.style[WTSkinGlass] count]) [included addObject:@"系统玻璃"];
            if ([doc.style[WTSkinAmbient] count]) [included addObject:@"动态背景与粒子"];
            if ([doc.style[WTSkinRegions] count]) [included addObject:@"区域与外框"];
            if ([doc.style[WTSkinLegends] count]) [included addObject:@"字符排版"];
            for (NSUInteger i = 0; i < keys.count; ++i)
                if (doc.style[WTSkinParts][keys[i]]) [included addObject:names[i]];
            cell.detailTextLabel.text = [included componentsJoinedByString:@" · "];
            cell.detailTextLabel.numberOfLines = 0;
        }
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        UIButton *more = [UIButton buttonWithType:UIButtonTypeSystem];
        more.frame = CGRectMake(0, 0, 44, 44);
        more.accessibilityLabel = [doc.name stringByAppendingString:@"，更多操作"];
        [more setImage:[UIImage systemImageNamed:@"ellipsis.circle"] forState:UIControlStateNormal];
        more.showsMenuAsPrimaryAction = YES;
        more.menu = [self menuForDocument:doc];
        cell.accessoryView = more;
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (self.busy) return;
    if (path.section) { [self open:self.documents[path.row]]; return; }
    if (path.row == 2) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
        return;
    }
    NSDictionary *settings = path.row ? WTDefaults() : WTLiveSkinSettings();
    if (!settings) { WTSkinMessage(self, @"无法读取当前外观", @"请检查共享目录后重试。"); return; }
    [self nameDocument:nil source:settings suggestion:[NSString stringWithFormat:@"皮肤 %lu", (unsigned long)self.documents.count + 1]];
}
@end

UIViewController *WTSkinLibraryController(BOOL (^apply)(NSDictionary *values)) {
    WTSkinLibrary *page = [[WTSkinLibrary alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.apply = apply;
    return page;
}
