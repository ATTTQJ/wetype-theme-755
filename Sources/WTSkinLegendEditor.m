#import "WTSkinEditorUI.h"
#import "WTTheme.h"
#import "WTKeyLayout.h"
#import "WTKeyLegends.h"
#import <math.h>

@interface WTSkinLegendEditor () <UIColorPickerViewControllerDelegate>
@property(nonatomic, strong) NSMutableOrderedSet<NSString *> *selection;
@property(nonatomic, copy) NSString *selectionPanel;
@property(nonatomic, copy) NSDictionary *base, *copiedFormat;
@property(nonatomic, strong) UISegmentedControl *roles;
@property(nonatomic, strong) UIButton *multi, *textButton, *fontButton, *colorButton, *options, *presets;
@property(nonatomic, strong) NSMutableArray<UISlider *> *sliders;
@property(nonatomic, strong) NSMutableArray<UILabel *> *metrics;
@property(nonatomic, strong) UIBarButtonItem *undoButton, *redoButton;
@property(nonatomic, strong) UILabel *note;
@end

@implementation WTSkinLegendEditor
- (NSString *)role { return @[@"main", @"hint", @"extra"][self.roles.selectedSegmentIndex]; }
- (NSString *)colorField { return self.appearance.selectedSegmentIndex ? @"dark" : @"light"; }
- (NSString *)metric:(NSInteger)index { return @[@"size", @"x", @"y"][index]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"字符排版";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.canvas.imageDirectory = self.document.imageDirectory;
    self.selection = [NSMutableOrderedSet orderedSetWithArray:self.initialKeys ?: @[]];
    self.selectionPanel = self.panel;
    self.undoButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemUndo target:self action:@selector(undoEdit)];
    self.redoButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRedo target:self action:@selector(redoEdit)];
    self.navigationItem.rightBarButtonItems = @[self.redoButton, self.undoButton];
    self.contentStack.spacing = 9;
    self.multi = WTSkinButton(@"多选", self, @selector(toggleMulti));
    self.multi.selected = self.selection.count > 1;
    self.presets = WTSkinButton(@"排版预设", nil, NULL);
    self.presets.showsMenuAsPrimaryAction = YES;
    [self.contentStack addArrangedSubview:WTSkinRow(@[self.multi,
        WTSkinButton(@"选字母", self, @selector(selectLetters)),
        WTSkinButton(@"选字符键", self, @selector(selectCharacters)), self.presets])];
    self.roles = [[UISegmentedControl alloc] initWithItems:@[@"主字符", @"上标", @"附加字符"]];
    self.roles.selectedSegmentIndex = 0;
    [self.roles addTarget:self action:@selector(sync) forControlEvents:UIControlEventValueChanged];
    [self.contentStack addArrangedSubview:self.roles];
    self.textButton = WTSkinButton(@"编辑文字", self, @selector(editText));
    self.fontButton = WTSkinButton(@"字体", nil, NULL);
    self.colorButton = WTSkinButton(@"颜色", self, @selector(pickInk));
    self.options = WTSkinButton(@"更多", nil, NULL);
    self.fontButton.showsMenuAsPrimaryAction = self.options.showsMenuAsPrimaryAction = YES;
    [self.contentStack addArrangedSubview:WTSkinRow(@[self.textButton, self.fontButton, self.colorButton, self.options])];
    self.sliders = [NSMutableArray new];
    self.metrics = [NSMutableArray new];
    for (NSInteger i = 0; i < 3; i++) {
        UILabel *label = [UILabel new];
        label.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];
        label.adjustsFontSizeToFitWidth = YES;
        UISlider *slider = WTSkinSlider();
        slider.tag = i;
        slider.minimumValue = i ? 0 : 5;
        slider.maximumValue = i ? 100 : 36;
        slider.accessibilityLabel = @[@"字号", @"水平位置", @"垂直位置"][i];
        [slider addTarget:self action:@selector(previewSlider:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(commitSlider:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
        [slider addTarget:self action:@selector(renderPanel) forControlEvents:UIControlEventTouchCancel];
        [self.sliders addObject:slider];
        [self.metrics addObject:label];
        UIStackView *row = WTSkinRow(@[label, slider]);
        row.distribution = UIStackViewDistributionFill;
        [label.widthAnchor constraintEqualToAnchor:row.widthAnchor multiplier:.34].active = YES;
        [self.contentStack addArrangedSubview:WTSkinNumberRow(self, row, slider)];
    }
    self.note = [UILabel new];
    self.note.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.note.numberOfLines = 0;
    self.note.textColor = UIColor.secondaryLabelColor;
    [self.contentStack addArrangedSubview:self.note];
}

- (void)viewWillAppear:(BOOL)animated {
    self.base = WTReadSettings() ?: WTDefaults();
    [super viewWillAppear:animated];
}

- (void)renderPanel {
    if (![self.panel isEqual:self.selectionPanel]) {
        self.selectionPanel = self.panel;
        [self.selection removeAllObjects];
    }
    self.settings = WTSkinMergedSettings(self.base, self.document.style) ?: self.document.style;
    self.parentEditor.panel = self.panel;
    self.parentEditor.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    self.parentEditor.pressState.selectedSegmentIndex = self.pressState.selectedSegmentIndex;
    [super renderPanel];
    NSMutableSet *valid = [NSMutableSet new];
    for (WTPreviewKeyButton *button in self.canvas.keyButtons) {
        button.accessibilityHint = button.legendsBlocked ? @"此键沿用已设置的替换内容" : @"轻点编辑字符";
        if (!button.legendsBlocked) [valid addObject:button.keyID];
    }
    [self.selection intersectSet:valid];
    [self sync];
}

- (void)selectKey:(WTPreviewKeyButton *)button {
    if (button.legendsBlocked) {
        self.status.text = @"该键已有按键替换或空格内容，请在对应设置中编辑。";
        return;
    }
    if (!self.multi.selected) [self.selection removeAllObjects];
    if ([self.selection containsObject:button.keyID]) [self.selection removeObject:button.keyID];
    else [self.selection addObject:button.keyID];
    [self sync];
}

- (void)toggleMulti {
    self.multi.selected = !self.multi.selected;
    if (!self.multi.selected && self.selection.count > 1)
        self.selection = [NSMutableOrderedSet orderedSetWithObject:self.selection.lastObject];
    [self sync];
}

- (void)selectLetters { [self selectGroup:YES]; }
- (void)selectCharacters { [self selectGroup:NO]; }
- (void)selectGroup:(BOOL)letters {
    [self.selection removeAllObjects];
    for (WTPreviewKeyButton *button in self.canvas.keyButtons) {
        if (button.legendsBlocked) continue;
        NSString *name = WTResourceKeyID(button.keyID);
        BOOL letter = name.length == 5 && [name characterAtIndex:4] >= 'A' && [name characterAtIndex:4] <= 'Z';
        if (letters ? letter : !WTPanelFunctionSlot(self.panel, button.keyID)) [self.selection addObject:button.keyID];
    }
    self.multi.selected = self.selection.count > 1;
    [self sync];
}

- (NSDictionary *)entry:(NSString *)key {
    NSDictionary *entries = self.document.style[WTSkinLegends][self.panel];
    return key ? entries[WTLegendStorageKey(entries, key)] : nil;
}

- (void)transform:(NSDictionary *(^)(NSDictionary *entry, NSString *key))change {
    if (!self.selection.count) return;
    NSDictionary *style = self.document.style;
    for (NSString *key in self.selection) {
        NSDictionary *next = change([self entry:key], key);
        style = WTSkinEdit(style, self.panel, @[key], nil, NO, @"legends", next.count ? next : nil);
    }
    NSError *error = nil;
    if (![self.document edit:style error:&error]) WTSkinMessage(self, @"未保存字符", error.localizedDescription);
    [self renderPanel];
}

- (NSDictionary *)changing:(NSDictionary *)entry field:(NSString *)field value:(id)value {
    NSMutableDictionary *result = [entry mutableCopy] ?: [NSMutableDictionary new];
    NSString *role = self.role;
    if (!field) [result removeObjectForKey:role];
    else {
        NSMutableDictionary *part = [result[role] mutableCopy] ?: [NSMutableDictionary new];
        part[field] = value;
        if ([field isEqual:@"text"]) [part removeObjectForKey:@"hidden"];
        result[role] = part.count ? [part copy] : nil;
    }
    return [result copy];
}

- (void)setField:(NSString *)field value:(id)value {
    [self transform:^NSDictionary *(NSDictionary *entry, __unused NSString *key) {
        return [self changing:entry field:field value:value];
    }];
}

- (void)undoEdit {
    NSError *error = nil;
    if (![self.document undo:&error]) WTSkinMessage(self, @"无法撤销", error.localizedDescription);
    [self renderPanel];
}
- (void)redoEdit {
    NSError *error = nil;
    if (![self.document redo:&error]) WTSkinMessage(self, @"无法重做", error.localizedDescription);
    [self renderPanel];
}

- (void)editText {
    NSString *message = self.selection.count > 1 ? @"将为所有选中的键显示同一段文字。留空恢复原文。" :
        @"可输入多个字符，最多 16 个字符。留空恢复原文，按键输入内容保持不变。";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"键面文字" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *input) {
        input.text = [self entry:self.selection.firstObject][self.role][@"text"];
        input.placeholder = @"自定义文字";
        input.clearButtonMode = UITextFieldViewModeAlways;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *text = weakAlert.textFields.firstObject.text;
        if (text.length && !WTValidLegendText(text)) {
            dispatch_async(dispatch_get_main_queue(), ^{
                WTSkinMessage(self, @"未更改文字", @"请缩短文字，避免换行、控制字符或全空格。");
            });
            return;
        }
        [self setField:@"text" value:text.length ? text : nil];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)pickInk {
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.supportsAlpha = YES;
    UIColor *color = WTColorFromComponents([self entry:self.selection.firstObject][self.role][self.colorField]);
    for (WTPreviewKeyButton *button in self.canvas.keyButtons) {
        if ([button.keyID isEqual:self.selection.firstObject] && !color)
            color = [button titleColorForState:UIControlStateNormal];
    }
    picker.selectedColor = color ?: UIColor.labelColor;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    NSArray *color = WTSkinRGBA(picker.selectedColor);
    if (color) [self setField:self.colorField value:color];
}

- (void)showValue:(UISlider *)slider {
    NSString *unit = slider.tag ? @"%" : @" pt";
    self.metrics[slider.tag].text = [NSString stringWithFormat:@"%@ %.0f%@", slider.accessibilityLabel, round(slider.value), unit];
}
- (void)previewSlider:(UISlider *)slider {
    if (!slider.tracking) { [self commitSlider:slider]; return; }
    [self showValue:slider];
    if (!WTSkinPreviewTick(slider)) return;
    for (WTPreviewKeyButton *button in self.canvas.keyButtons) {
        if (![self.selection containsObject:button.keyID]) continue;
        button.legend = [self changing:[self entry:button.keyID] field:[self metric:slider.tag] value:@(round(slider.value))];
        [button refreshLegend];
    }
}
- (void)commitSlider:(UISlider *)slider {
    [self setField:[self metric:slider.tag] value:@(round(slider.value))];
}

- (UIMenu *)choicesForField:(NSString *)field title:(NSString *)title names:(NSArray *)names values:(NSArray *)values {
    __weak typeof(self) owner = self;
    NSString *current = [self entry:self.selection.firstObject][self.role][field] ?: @"";
    NSMutableArray *items = [NSMutableArray new];
    for (NSUInteger i = 0; i < names.count; i++) {
        NSString *value = values[i];
        UIAction *item = [UIAction actionWithTitle:names[i] image:nil identifier:nil handler:^(__unused UIAction *action) {
            [owner setField:field value:value.length ? value : nil];
        }];
        if ([current isEqual:value]) item.state = UIMenuElementStateOn;
        [items addObject:item];
    }
    return [UIMenu menuWithTitle:title children:items];
}

- (void)preset:(NSInteger)index {
    [self transform:^NSDictionary *(NSDictionary *entry, NSString *key) {
        if (index == 3) return nil;
        NSMutableDictionary *out = [entry mutableCopy] ?: [NSMutableDictionary new];
        NSMutableDictionary *main = [out[@"main"] mutableCopy] ?: [NSMutableDictionary new];
        NSMutableDictionary *hint = [out[@"hint"] mutableCopy] ?: [NSMutableDictionary new];
        [main removeObjectForKey:@"hidden"];
        [hint removeObjectForKey:@"hidden"];
        main[@"x"] = @50;
        main[@"y"] = index == 2 ? @50 : @64;
        main[@"size"] = index == 2 ? @19 : @17;
        if (index == 2) hint[@"hidden"] = @YES;
        else {
            hint[@"x"] = index == 1 ? @50 : @76;
            hint[@"y"] = @20;
            hint[@"size"] = @9;
            // Use the actual symbol from this panel when the native sublabel is absent.
            NSString *symbol = self.display[@"hints"][key];
            if (!hint[@"text"] && WTValidLegendText(symbol)) hint[@"text"] = symbol;
        }
        out[@"main"] = [main copy];
        out[@"hint"] = [hint copy];
        return [out copy];
    }];
}

- (void)buildMenus:(NSDictionary *)part {
    __weak typeof(self) owner = self;
    NSMutableArray *presets = [NSMutableArray new];
    NSArray *titles = @[@"右上角标", @"上下居中", @"居中主字，隐藏上标", @"还原所选键的全部字符"];
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        [presets addObject:[UIAction actionWithTitle:titles[i] image:nil identifier:nil handler:^(__unused UIAction *sender) {
            [owner preset:i];
        }]];
    }
    self.presets.menu = [UIMenu menuWithTitle:@"双层预设会补入面板的上滑符号" children:presets];
    self.fontButton.menu = [self choicesForField:@"font" title:@"当前文字层"
        names:@[@"跟随主题", @"系统", @"圆体", @"等宽", @"粗体", @"特粗"]
        values:@[@"", @"system", @"rounded", @"mono", @"bold", @"heavy"]];
    UIMenu *letterCase = [self choicesForField:@"case" title:@"大小写"
        names:@[@"跟随原文", @"大写", @"小写"] values:@[@"", @"upper", @"lower"]];
    BOOL hidden = [part[@"hidden"] boolValue];
    UIAction *visibility = [UIAction actionWithTitle:hidden ? @"显示这一层" : @"隐藏这一层" image:nil identifier:nil
        handler:^(__unused UIAction *sender) { [owner setField:@"hidden" value:hidden ? nil : @YES]; }];
    UIAction *resetInk = [UIAction actionWithTitle:@"恢复当前模式的颜色" image:nil identifier:nil
        handler:^(__unused UIAction *sender) { [owner setField:owner.colorField value:nil]; }];
    UIAction *reset = [UIAction actionWithTitle:@"还原这一层" image:nil identifier:nil
        handler:^(__unused UIAction *sender) { [owner setField:nil value:nil]; }];
    UIAction *copy = [UIAction actionWithTitle:@"复制本层排版" image:nil identifier:nil handler:^(__unused UIAction *sender) {
        NSMutableDictionary *format = [part mutableCopy] ?: [NSMutableDictionary new];
        [format removeObjectsForKeys:@[@"text", @"hidden"]];
        owner.copiedFormat = format;
        [owner sync];
        owner.note.text = @"已复制排版。选择其他键或文字层，再从「更多」粘贴。";
    }];
    copy.attributes = self.selection.count == 1 ? 0 : UIMenuElementAttributesDisabled;
    UIAction *paste = [UIAction actionWithTitle:@"粘贴排版并保留文字" image:nil identifier:nil handler:^(__unused UIAction *sender) {
        NSString *role = owner.role;
        [owner transform:^NSDictionary *(NSDictionary *entry, __unused NSString *key) {
            NSMutableDictionary *next = [entry mutableCopy] ?: [NSMutableDictionary new];
            NSMutableDictionary *format = [owner.copiedFormat mutableCopy];
            for (NSString *field in @[@"text", @"hidden"]) format[field] = entry[role][field];
            next[role] = format.count ? [format copy] : nil;
            return [next copy];
        }];
    }];
    paste.attributes = self.copiedFormat ? 0 : UIMenuElementAttributesDisabled;
    self.options.menu = [UIMenu menuWithChildren:@[letterCase, visibility, copy, paste, resetInk, reset]];
}

- (void)sync {
    BOOL active = self.selection.count > 0;
    self.undoButton.enabled = self.document.canUndo;
    self.redoButton.enabled = self.document.canRedo;
    UIButtonConfiguration *config = self.multi.configuration;
    config.title = self.multi.selected ? @"多选 ✓" : @"多选";
    self.multi.configuration = config;
    for (WTPreviewKeyButton *button in self.canvas.keyButtons) {
        BOOL selected = [self.selection containsObject:button.keyID];
        button.layer.borderWidth = selected ? 2 : 0;
        if (selected) button.layer.borderColor = UIColor.systemBlueColor.CGColor;
        button.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    }
    NSDictionary *part = [self entry:self.selection.firstObject][self.role];
    for (UIButton *item in @[self.textButton, self.fontButton, self.colorButton, self.options, self.presets]) item.enabled = active;
    NSDictionary *defaults = WTLegendDefaults(self.role);
    for (UISlider *slider in self.sliders) {
        NSString *field = [self metric:slider.tag];
        slider.enabled = active;
        slider.value = [(part[field] ?: defaults[field]) floatValue];
        NSString *unit = slider.tag ? @"%" : @" pt";
        WTSkinNumberSpec(slider, unit, [NSString stringWithFormat:@"%@%@", defaults[field], unit], 1);
        [self showValue:slider];
    }
    if (active) [self buildMenus:part];
    if (!self.canvas.keyButtons.count) self.status.text = @"此面板还没有键位，请先在真键盘中打开一次。";
    else if (!active) self.status.text = @"轻点要编辑的键，或批量选择字母和字符键。";
    else {
        NSString *text = part[@"text"] ?: ([self.role isEqual:@"extra"] ? @"尚未输入" : @"跟随原文");
        if ([part[@"hidden"] boolValue]) text = @"已隐藏";
        NSString *prefix = self.selection.count > 1 ? @"首键" : @"当前层";
        self.status.text = [NSString stringWithFormat:@"已选 %lu 键 · %@ · %@", (unsigned long)self.selection.count, prefix, text];
    }
    self.note.text = @"颜色按浅色和深色分别保存。其余排版共用。预设和文字只改变键面，实际输入与滑动操作保持原样。自定义文字会随皮肤导出。";
}
@end
