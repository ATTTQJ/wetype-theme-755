#import "WTSkinEditorUI.h"
#import "WTSkinSurface.h"
#import "WTTheme.h"
#import "WTKeyLayout.h"

@interface WTSkinRegionEditor () <UIColorPickerViewControllerDelegate>
@property(nonatomic, strong) UISegmentedControl *sections;
@property(nonatomic, strong) UIStackView *controls;
@property(nonatomic, weak) UILabel *spacingSample;
@property(nonatomic, strong) UIBarButtonItem *backward;
@property(nonatomic, strong) UIBarButtonItem *forward;
@property(nonatomic, copy) NSString *colorKey;
@end

@implementation WTSkinRegionEditor

- (NSString *)section {
    return @[@"panel", @"toolbar", @"candidate", @"return"][self.sections.selectedSegmentIndex];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"区域与外框";
    self.backward = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemUndo target:self action:@selector(history:)];
    self.forward = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRedo target:self action:@selector(history:)];
    self.navigationItem.rightBarButtonItems = @[self.forward, self.backward];
    self.canvas.layer.borderWidth = 0;
    self.canvas.imageDirectory = self.document.imageDirectory;
    [self.pressState setTitle:@"空闲" forSegmentAtIndex:0];
    [self.pressState setTitle:@"选词" forSegmentAtIndex:1];
    self.pressState.accessibilityLabel = @"顶栏预览";
    self.sections = [[UISegmentedControl alloc] initWithItems:@[@"外框",@"工具栏",@"候选栏",@"回车键"]];
    self.sections.selectedSegmentIndex = 0;
    [self.sections addTarget:self action:@selector(changeSection) forControlEvents:UIControlEventValueChanged];
    [self.contentStack addArrangedSubview:self.sections];
    self.controls = [UIStackView new];
    self.controls.axis = UILayoutConstraintAxisVertical;
    self.controls.spacing = 10;
    [self.contentStack addArrangedSubview:self.controls];
    [self.contentStack addArrangedSubview:WTSkinButton(@"还原当前区域", self, @selector(clearSection))];
}

- (void)changeSection {
    self.pressState.selectedSegmentIndex = self.sections.selectedSegmentIndex == 2 ? 1 : 0;
    BOOL enter = [self.section isEqual:@"return"];
    [self.pressState setTitle:enter ? @"无文字" : @"空闲" forSegmentAtIndex:0];
    [self.pressState setTitle:enter ? @"有文字" : @"选词" forSegmentAtIndex:1];
    [self renderPanel];
}

- (void)selectKey:(WTPreviewKeyButton *)button {}

- (void)renderPanel {
    self.settings = WTSkinMergedSettings(self.settings ?: WTDefaults(), self.document.style) ?: self.document.style;
    self.parentEditor.panel = self.panel;
    self.parentEditor.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    // The two states here switch header samples; keys stay unpressed.
    NSInteger mode = self.pressState.selectedSegmentIndex;
    self.pressState.selectedSegmentIndex = 0;
    [super renderPanel];
    self.pressState.selectedSegmentIndex = mode;
    [self updateControls];
}

- (void)preview:(NSDictionary *)regions {
    BOOL candidate = self.pressState.selectedSegmentIndex == 1;
    BOOL dark = self.appearance.selectedSegmentIndex == 1;
    NSDictionary *enter = regions[@"return"];
    if ([enter[@"enabled"] boolValue]) {
        for (WTPreviewKeyButton *button in self.canvas.keyButtons) {
            if (![WTKeyFunctionSlot(button.keyID) isEqual:@"return"]) continue;
            button.surface = nil;
            button.backgroundColor = WTRegionColor(enter, dark, candidate ? @"Active" : @"Empty") ?:
                (candidate ? UIColor.systemBlueColor : dark ? [UIColor colorWithWhite:.28 alpha:1] : UIColor.whiteColor);
        }
    }
    [self updatePreviewChromeWithRegions:regions activeCandidates:candidate];
}

- (NSDictionary *)changing:(NSString *)field value:(id)value {
    NSMutableDictionary *regions = [self.document.style[WTSkinRegions] mutableCopy];
    NSMutableDictionary *spec = [regions[self.section] mutableCopy] ?: [NSMutableDictionary new];
    if (field) spec[field] = value;
    else [spec removeAllObjects];
    regions[self.section] = spec.count ? [spec copy] : nil;
    return [regions copy];
}

- (void)saveRegions:(NSDictionary *)regions {
    NSMutableDictionary *next = [self.document.style mutableCopy];
    next[WTSkinRegions] = regions;
    NSError *error = nil;
    BOOL saved = [self.document edit:[next copy] error:&error];
    [self renderPanel];
    if (!saved) WTSkinMessage(self, @"区域设置未保存", error.localizedDescription);
}

- (void)clearSection {
    [self saveRegions:[self changing:nil value:nil]];
}

- (void)history:(UIBarButtonItem *)sender {
    NSError *error = nil;
    BOOL saved = sender == self.backward ? [self.document undo:&error] : [self.document redo:&error];
    [self renderPanel];
    if (!saved) WTSkinMessage(self, @"无法更新草稿", error.localizedDescription);
}

- (void)toggle:(UISwitch *)sender {
    [self saveRegions:[self changing:sender.accessibilityIdentifier value:sender.on ? @YES : nil]];
}

- (void)slide:(UISlider *)sender {
    NSString *field = sender.accessibilityIdentifier;
    CGFloat steps = [field isEqual:@"border"] ? 4 : 1;
    NSNumber *value = @(round(sender.value * steps) / steps);
    UILabel *title = (id)[(UIStackView *)sender.superview arrangedSubviews].firstObject;
    title.text = [NSString stringWithFormat:@"%@  %@ pt", sender.accessibilityLabel, value];
    if (!WTSkinPreviewTick(sender)) return;
    NSDictionary *regions = [self changing:field value:value];
    if (sender.tracking) {
        if ([field isEqual:@"spacing"] && self.spacingSample.attributedText.length >= 2) {
            NSMutableAttributedString *sample=[self.spacingSample.attributedText mutableCopy];
            [sample addAttribute:NSKernAttributeName value:value range:NSMakeRange(1,1)];
            self.spacingSample.attributedText=sample;
        }
        [self updatePreviewChromeWithRegions:regions activeCandidates:self.pressState.selectedSegmentIndex == 1];

    }
    else [self saveRegions:regions];
}

- (void)finishSlider:(UISlider *)sender {
    CGFloat steps = [sender.accessibilityIdentifier isEqual:@"border"] ? 4 : 1;
    [self saveRegions:[self changing:sender.accessibilityIdentifier value:@(round(sender.value * steps) / steps)]];
}

- (void)pickColor:(UIButton *)sender {
    self.colorKey = sender.accessibilityIdentifier;
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.selectedColor = WTColorFromComponents(self.document.style[WTSkinRegions][self.section][self.colorKey]) ?:
        (self.appearance.selectedSegmentIndex == 1 ? UIColor.whiteColor : UIColor.blackColor);
    picker.supportsAlpha = YES;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    NSArray *rgba = WTSkinRGBA(picker.selectedColor);
    if (!rgba) return;
    NSMutableDictionary *regions = [[self changing:self.colorKey value:rgba] mutableCopy];
    if ([self.colorKey hasSuffix:@"Stroke"] && ![regions[@"panel"][@"border"] doubleValue]) {
        NSMutableDictionary *panel = [regions[@"panel"] mutableCopy];
        panel[@"border"] = @1;
        regions[@"panel"] = panel;
    }
    [self saveRegions:[regions copy]];
}

- (void)updateControls {
    self.backward.enabled = self.document.canUndo;
    self.forward.enabled = self.document.canRedo;
    NSDictionary *regions = self.document.style[WTSkinRegions];
    [self preview:regions];
    [self.controls.arrangedSubviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    NSString *name = self.section;
    NSDictionary *spec = regions[name];
    BOOL panel = [name isEqual:@"panel"], toolbar = [name isEqual:@"toolbar"], enter = [name isEqual:@"return"];
    BOOL dark = self.appearance.selectedSegmentIndex == 1;
    self.status.text = panel ? @"背景顶部内缩只裁切外观，不移动按键。键盘实际额外留白在插件首页「系统适配」单独设置。" :
        toolbar ? @"压缩仅作用于已隐藏的空闲工具栏，实际高度请用真键盘确认；常驻候选在插件首页设置。" :
                  @"选词预览使用示例文字。底色尺寸不改变触摸范围，字号参与候选词宽度计算。";
    if (enter) self.status.text = @"按输入框有无文字切换回车键底色。按下时仍显示按压效果。";
    else if (!panel && self.pressState.selectedSegmentIndex != self.sections.selectedSegmentIndex - 1)
        self.status.text = toolbar ? @"切到「空闲」预览工具栏。" : @"切到「选词」预览候选栏。";
    else if (!panel && ![self.settings[toolbar ? WTToolbarBackgroundVisible : WTCandidateBackgroundVisible] boolValue])
        self.status.text = @"当前配置已关闭此栏背景，底色和圆角暂不显示。";
    if (toolbar || enter) {
        NSMutableArray *toggles = [NSMutableArray new];
        NSArray *fields = enter ? @[@"enabled"] : @[@"hidden", @"logoHidden"];
        for (NSString *field in fields) {
            UISwitch *toggle = [UISwitch new];
            toggle.on = [spec[field] boolValue];
            toggle.accessibilityIdentifier = field;
            [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
            UILabel *label = [UILabel new];
            label.text = enter ? @"有文字时变色" :
                [field isEqual:@"hidden"] ? @"隐藏工具栏" : @"隐藏 Logo";
            label.font = [UIFont systemFontOfSize:14];
            label.adjustsFontSizeToFitWidth = YES;
            toggle.accessibilityLabel = label.text;
            UIStackView *pair = [[UIStackView alloc] initWithArrangedSubviews:@[label, toggle]];
            pair.spacing = 4;
            if (enter) [self.controls addArrangedSubview:pair];
            else [toggles addObject:pair];
        }
        if (toggles.count) [self.controls addArrangedSubview:WTSkinRow(toggles)];
    }
    NSDictionary *names = @{@"radius":@"圆角", @"top":@"背景顶部内缩", @"inset":@"左右内缩", @"border":@"边线宽度",
                             @"height":@"底色高度", @"size":@"候选字号", @"compact":@"空闲工具栏压缩", @"spacing":@"字拼间距"};
    for (NSString *field in @[@"compact",@"spacing",@"top",@"inset",@"radius",@"border",@"height",@"size"]) {
        NSArray *range = WTRegionMetrics(name)[field];
        if (!range) continue;
        UISlider *slider = WTSkinSlider();
        slider.minimumValue = [range[0] floatValue];
        slider.maximumValue = [range[1] floatValue];
        slider.value = [(spec[field] ?: range[2]) floatValue];
        slider.accessibilityIdentifier = field;
        slider.accessibilityLabel = names[field];
        [slider addTarget:self action:@selector(slide:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(finishSlider:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
        [slider addTarget:self action:@selector(updateControls) forControlEvents:UIControlEventTouchCancel];
        UILabel *title = [UILabel new];
        title.text = [NSString stringWithFormat:@"%@  %@ pt", names[field], spec[field] ?: range[2]];
        title.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];
        [title.widthAnchor constraintEqualToConstant:110].active = YES;
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[title, slider]];
        [self.controls addArrangedSubview:WTSkinNumberRow(self, row, slider)];
        WTSkinNumberSpec(slider, @" pt", [NSString stringWithFormat:@"%@ pt", range[2]], [field isEqual:@"border"] ? .25 : 1);
    }
    if ([name isEqual:@"candidate"]) {
        UILabel *sample = [UILabel new];
        self.spacingSample = sample;
        sample.textAlignment = NSTextAlignmentCenter;
        NSMutableAttributedString *example = [[NSMutableAttributedString alloc] initWithString:@"今天jin'tian"];
        UIColor *base = WTRegionColor(spec, dark, @"Ink") ?: (dark ? UIColor.whiteColor : UIColor.blackColor);
        [example addAttribute:NSForegroundColorAttributeName value:WTRegionColor(spec, dark, @"Selected") ?: base range:NSMakeRange(0, 2)];
        [example addAttribute:NSForegroundColorAttributeName value:WTRegionColor(spec, dark, @"Pending") ?: base range:NSMakeRange(2, example.length-2)];
        [example addAttribute:NSKernAttributeName value:spec[@"spacing"] ?: @3 range:NSMakeRange(1, 1)];
        sample.attributedText = example;
        sample.backgroundColor = dark ? [UIColor colorWithWhite:.2 alpha:1] : [UIColor colorWithWhite:.93 alpha:1];
        [sample.heightAnchor constraintEqualToConstant:34].active = YES;
        [self.controls addArrangedSubview:sample];
    }
    NSArray *roles = enter ? @[@"Empty",@"Active"] : panel ? @[@"Stroke"] : toolbar ? @[@"Fill",@"Ink"] :
        @[@"Selected",@"Pending",@"Fill",@"Ink",@"Focus",@"Accent"];
    NSDictionary *titles = @{@"Stroke":@"外框颜色", @"Fill":@"底色", @"Ink":toolbar ? @"图标" : @"文字",
                             @"Focus":@"首选底色", @"Accent":@"首选文字", @"Selected":@"已选汉字", @"Pending":@"待选拼音",
                             @"Empty":@"无文字颜色", @"Active":@"有文字颜色"};
    NSMutableArray *row = [NSMutableArray new];
    for (NSString *role in roles) {
        UIButton *button = WTSkinButton(titles[role], self, @selector(pickColor:));
        button.accessibilityIdentifier = [(dark ? @"dark" : @"light") stringByAppendingString:role];
        UIColor *color = WTRegionColor(spec, dark, role);
        UIButtonConfiguration *config = button.configuration;
        config.image = color ? [[UIImage systemImageNamed:@"circle.fill"] imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal] :
            [UIImage systemImageNamed:@"circle.dashed"];
        config.imagePadding = 5;
        button.configuration = config;
        if (color) {
            __weak WTSkinRegionEditor *weakSelf = self;
            NSString *key = button.accessibilityIdentifier;
            button.menu = [UIMenu menuWithChildren:@[[UIAction actionWithTitle:@"还原这项颜色" image:nil identifier:nil
                handler:^(__unused UIAction *action) {
                    [weakSelf saveRegions:[weakSelf changing:key value:nil]];
                }]]];
        }
        [row addObject:button];
        if (row.count == 2 || role == roles.lastObject) {
            [self.controls addArrangedSubview:WTSkinRow([row copy])];
            [row removeAllObjects];
        }
    }
}
@end
