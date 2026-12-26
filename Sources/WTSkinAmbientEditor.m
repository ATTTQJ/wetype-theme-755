#import "WTSkinEditorUI.h"
#import "WTSkinSurface.h"
#import "WTTheme.h"

@interface WTSkinAmbientEditor () <UIColorPickerViewControllerDelegate>
@property(nonatomic, strong) UISegmentedControl *flow;
@property(nonatomic, strong) UISegmentedControl *particles;
@property(nonatomic, strong) UIButton *tint;
@property(nonatomic, strong) UIButton *clear;
@property(nonatomic, strong) UIButton *syncButton;
@property(nonatomic, strong) UIBarButtonItem *undoItem;
@property(nonatomic, strong) UIBarButtonItem *redoItem;
@property(nonatomic, copy) NSArray<UISlider *> *sliders;
@property(nonatomic, copy) NSArray<UILabel *> *labels;
@property(nonatomic, copy) NSArray *colors;
@property(nonatomic, copy) NSArray *flows;
@property(nonatomic, copy) NSArray *shapes;
@end

@implementation WTSkinAmbientEditor

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"动态背景与粒子";
    self.canvas.imageDirectory = self.document.imageDirectory;
    self.pressState.hidden = YES;
    self.undoItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemUndo target:self action:@selector(history:)];
    self.redoItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRedo target:self action:@selector(history:)];
    self.navigationItem.rightBarButtonItems = @[self.redoItem, self.undoItem];
    self.contentStack.spacing = 12;
    self.flows = @[@"none", @"drift", @"pulse"];
    self.shapes = @[@"none", @"snow", @"stars", @"dust"];
    self.flow = [[UISegmentedControl alloc] initWithItems:@[@"静态", @"流光", @"呼吸"]];
    self.particles = [[UISegmentedControl alloc] initWithItems:@[@"无粒子", @"飘雪", @"星芒", @"浮尘"]];
    self.flow.accessibilityLabel = @"背景动效";
    self.particles.accessibilityLabel = @"粒子类型";
    for (UISegmentedControl *control in @[self.flow, self.particles]) {
        [control addTarget:self action:@selector(commit) forControlEvents:UIControlEventValueChanged];
        [self.contentStack addArrangedSubview:control];
    }
    NSMutableArray *labels = [NSMutableArray new], *sliders = [NSMutableArray new];
    for (NSString *name in @[@"速度", @"强度", @"密度"]) {
        UILabel *label = [UILabel new];
        label.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];
        [label.widthAnchor constraintEqualToConstant:100].active = YES;
        UISlider *slider = WTSkinSlider();
        slider.minimumValue = sliders.count ? 5 : 25;
        slider.maximumValue = sliders.count ? 100 : 200;
        slider.accessibilityLabel = name;
        [slider addTarget:self action:@selector(slide:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(commit) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
        [slider addTarget:self action:@selector(cancelPreview) forControlEvents:UIControlEventTouchCancel];
        [sliders addObject:slider];
        [labels addObject:label];
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label, slider]];
        [self.contentStack addArrangedSubview:WTSkinNumberRow(self, row, slider)];
        WTSkinNumberSpec(slider, @"%", @[@"100%", @"58%", @"45%"][sliders.count - 1], 1);
    }
    self.sliders = sliders;
    self.labels = labels;
    self.tint = WTSkinButton(@"色彩", self, @selector(pickColor));
    self.clear = WTSkinButton(@"关闭当前", self, @selector(disable));
    self.syncButton = WTSkinButton(@"同步到深色", self, @selector(syncAcross));
    [self.contentStack addArrangedSubview:WTSkinRow(@[self.tint, self.syncButton, self.clear])];
    UILabel *note = [UILabel new];
    note.text = @"动效叠在原背景上，浅色和深色可分开设置。拖动预览，松手保存；也可点「输入数值」。低电量模式或减弱动态效果开启时自动暂停。";
    note.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    note.textColor = UIColor.secondaryLabelColor;
    note.numberOfLines = 0;
    [self.contentStack addArrangedSubview:note];
}

- (NSString *)mode { return self.appearance.selectedSegmentIndex == 1 ? @"dark" : @"light"; }

- (void)renderPanel {
    self.settings = WTSkinMergedSettings(self.settings ?: WTDefaults(), self.document.style) ?: self.document.style;
    self.parentEditor.panel = self.panel;
    self.parentEditor.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    [super renderPanel];
    [self syncControls];
}

- (void)selectKey:(WTPreviewKeyButton *)button {}

- (void)updateLabels {
    for (NSUInteger i = 0; i < self.sliders.count; i++) {
        UISlider *slider = self.sliders[i];
        self.labels[i].text = [NSString stringWithFormat:@"%@  %.0f%%", slider.accessibilityLabel, slider.value];
    }
}

- (void)slide:(UISlider *)slider {
    [self updateLabels];
    if (!slider.tracking) { [self commit]; return; }
    if (!WTSkinPreviewTick(slider)) return;
    self.canvas.ambient = [self currentItem];
    [self.canvas setNeedsLayout];
}

- (void)cancelPreview {
    self.canvas.ambient = self.document.style[WTSkinAmbient][self.mode];
    [self.canvas setNeedsLayout];
    [self syncControls];
}
- (void)syncControls {
    NSDictionary *item = self.document.style[WTSkinAmbient][self.mode];
    BOOL dark = [self.mode isEqual:@"dark"];
    self.flow.selectedSegmentIndex = [self.flows indexOfObject:item[@"flow"] ?: @"none"];
    self.particles.selectedSegmentIndex = [self.shapes indexOfObject:item[@"particles"] ?: @"none"];
    self.sliders[0].value = 100 * [(item[@"speed"] ?: @1) floatValue];
    self.sliders[1].value = 100 * [(item[@"strength"] ?: @.58) floatValue];
    self.sliders[2].value = 100 * [(item[@"density"] ?: @.45) floatValue];
    self.colors = item[@"color"] ?: (dark ? @[@.72,@.89,@1,@1] : @[@.3,@.55,@.9,@1]);
    for (UISlider *slider in self.sliders) slider.enabled = item.count > 0;
    self.sliders[2].enabled = self.particles.selectedSegmentIndex != 0;
    [self updateLabels];
    self.tint.enabled = self.syncButton.enabled = self.clear.enabled = item.count > 0;
    UIButtonConfiguration *config = self.tint.configuration;
    config.image = [[UIImage systemImageNamed:@"circle.fill"] imageWithTintColor:WTColorFromComponents(self.colors)
        renderingMode:UIImageRenderingModeAlwaysOriginal];
    config.imagePadding = 5;
    self.tint.configuration = config;
    config = self.syncButton.configuration;
    config.title = dark ? @"同步到浅色" : @"同步到深色";
    self.syncButton.configuration = config;
    self.undoItem.enabled = self.document.canUndo;
    self.redoItem.enabled = self.document.canRedo;
    self.status.text = !item.count ? @"可以单独开启背景动效或粒子，也可以同时使用。" :
        !WTAmbientAllowed() ? @"系统已暂停动态效果，当前设置仍会保存。" : @"正在预览当前配色。返回编辑器后点「应用」生效。";
}

- (void)save:(NSDictionary *)item mode:(NSString *)mode {
    NSMutableDictionary *style = [self.document.style mutableCopy];
    NSMutableDictionary *modes = [style[WTSkinAmbient] mutableCopy];
    modes[mode] = item;
    style[WTSkinAmbient] = [modes copy];
    NSError *error = nil;
    BOOL saved = [self.document edit:[style copy] error:&error];
    self.canvas.ambient = self.document.style[WTSkinAmbient][self.mode];
    [self.canvas setNeedsLayout];
    [self syncControls];
    if (!saved) WTSkinMessage(self, @"动态背景未保存", error.localizedDescription);
}

- (void)disable { [self save:nil mode:self.mode]; }

- (void)syncAcross {
    [self save:self.document.style[WTSkinAmbient][self.mode] mode:[self.mode isEqual:@"dark"] ? @"light" : @"dark"];
}

- (void)commit {
    if (!self.flow.selectedSegmentIndex && !self.particles.selectedSegmentIndex) {
        [self disable];
        return;
    }
    [self save:[self currentItem] mode:self.mode];
}
- (NSDictionary *)currentItem {
    return @{@"flow":self.flows[self.flow.selectedSegmentIndex], @"particles":self.shapes[self.particles.selectedSegmentIndex],
                 @"speed":@(round(self.sliders[0].value)/100), @"strength":@(round(self.sliders[1].value)/100),
                 @"density":@(round(self.sliders[2].value)/100), @"color":self.colors};
}

- (void)history:(UIBarButtonItem *)sender {
    NSError *error = nil;
    BOOL saved = sender == self.undoItem ? [self.document undo:&error] : [self.document redo:&error];
    [self renderPanel];
    if (!saved) WTSkinMessage(self, @"无法更新草稿", error.localizedDescription);
}

- (void)pickColor {
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.selectedColor = WTColorFromComponents(self.colors);
    picker.supportsAlpha = YES;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    NSArray *color = WTSkinRGBA(picker.selectedColor);
    if (color) {
        self.colors = color;
        [self commit];
    }
}
@end
