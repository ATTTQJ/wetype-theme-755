#import "WTSkinEditorUI.h"
#import "WTSkinMotion.h"
#import "WTTheme.h"

@interface WTSkinMotionEditor () <UIColorPickerViewControllerDelegate>
@property(nonatomic, strong) UISegmentedControl *press;
@property(nonatomic, strong) UISegmentedControl *effect;
@property(nonatomic, strong) UISlider *strength;
@property(nonatomic, strong) UISlider *duration;
@property(nonatomic, strong) UILabel *strengthLabel;
@property(nonatomic, strong) UILabel *durationLabel;
@property(nonatomic, strong) UIButton *tint;
@property(nonatomic, strong) UIButton *demo;
@property(nonatomic, strong) UIButton *reset;
@property(nonatomic, strong) UIBarButtonItem *undoButton;
@property(nonatomic, strong) UIBarButtonItem *redoButton;
@property(nonatomic, copy) NSArray *ink;
@property(nonatomic) CFTimeInterval lastDemo;
@property(nonatomic, copy) NSArray *pressNames;
@property(nonatomic, copy) NSArray *effectNames;
@end

@implementation WTSkinMotionEditor

- (UILabel *)caption:(NSString *)text {
    UILabel *label = [UILabel new];
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    label.text = text;
    label.numberOfLines = 0;
    return label;
}

- (UISegmentedControl *)choices:(NSArray *)titles label:(NSString *)title {
    UISegmentedControl *segments = [[UISegmentedControl alloc] initWithItems:titles];
    segments.accessibilityLabel = title;
    [segments addTarget:self action:@selector(commit) forControlEvents:UIControlEventValueChanged];
    [self.contentStack addArrangedSubview:[self caption:title]];
    [self.contentStack addArrangedSubview:segments];
    return segments;
}

- (UISlider *)sliderFor:(UILabel *)label minimum:(float)minimum maximum:(float)maximum {
    UISlider *slider = WTSkinSlider();
    slider.accessibilityLabel = label.text;
    slider.maximumValue = maximum;
    slider.minimumValue = minimum;
    [slider addTarget:self action:@selector(slide:) forControlEvents:UIControlEventValueChanged];
    [slider addTarget:self action:@selector(commit) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    [slider addTarget:self action:@selector(syncControls) forControlEvents:UIControlEventTouchCancel];
    UIStackView *row = WTSkinRow(@[label, slider]);
    row.distribution = UIStackViewDistributionFill;
    [label.widthAnchor constraintEqualToAnchor:row.widthAnchor multiplier:.38].active = YES;
    [self.contentStack addArrangedSubview:WTSkinNumberRow(self, row, slider)];
    WTSkinNumberSpec(slider, maximum == 100 ? @"%" : @" ms", maximum == 100 ? @"65%" : @"240 ms", 1);
    return slider;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"按键动效";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.undoButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemUndo target:self action:@selector(history:)];
    self.redoButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRedo target:self action:@selector(history:)];
    self.navigationItem.rightBarButtonItems = @[self.redoButton, self.undoButton];
    self.pressState.hidden = YES;
    self.contentStack.spacing = 10;
    self.canvas.imageDirectory = self.document.imageDirectory;
    self.pressNames = @[@"none", @"shrink", @"spring", @"lift"];
    self.effectNames = @[@"none", @"ripple", @"flash", @"rays"];
    self.press = [self choices:@[@"关闭", @"缩小", @"回弹", @"上浮"] label:@"按键动作"];
    self.effect = [self choices:@[@"关闭", @"涟漪", @"闪光", @"放射"] label:@"按键光效"];
    self.strengthLabel = [self caption:@"强度"];
    self.durationLabel = [self caption:@"时长"];
    self.strength = [self sliderFor:self.strengthLabel minimum:10 maximum:100];
    self.duration = [self sliderFor:self.durationLabel minimum:100 maximum:500];
    self.tint = WTSkinButton(@"光效颜色", self, @selector(pickTint));
    self.demo = WTSkinButton(@"试播", self, @selector(play));
    self.reset = WTSkinButton(@"全部关闭", self, @selector(clearMotion));
    [self.contentStack addArrangedSubview:WTSkinRow(@[self.tint, self.demo, self.reset])];
    UILabel *note = [self caption:@"所有面板和深浅模式共用动效。修改自动存入草稿，返回后点「应用」生效。"];
    note.textColor = UIColor.secondaryLabelColor;
    [self.contentStack addArrangedSubview:note];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(motionPreferenceChanged:)
        name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
}

- (void)motionPreferenceChanged:(NSNotification *)notification {
    if (UIAccessibilityIsReduceMotionEnabled()) WTStopAllKeyMotion();
    [self syncControls];
}

- (void)renderPanel {
    self.settings = WTSkinMergedSettings(self.settings ?: WTDefaults(), self.document.style) ?: self.document.style;
    self.parentEditor.panel = self.panel;
    self.parentEditor.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    [super renderPanel];
    for (WTPreviewKeyButton *key in self.canvas.keyButtons)
        key.accessibilityHint = @"轻点试播动效";
    [self syncControls];
}

- (void)selectKey:(WTPreviewKeyButton *)button {
    // The button has already animated on touch down. Stay in the motion editor.
}

- (void)updateLabels {
    self.strengthLabel.text = [NSString stringWithFormat:@"强度 %.0f%%", self.strength.value];
    self.durationLabel.text = [NSString stringWithFormat:@"时长 %.0f ms", self.duration.value];
}

- (void)syncControls {
    NSDictionary *motion = self.document.style[WTSkinMotion];
    self.press.selectedSegmentIndex = motion.count ? [self.pressNames indexOfObject:motion[@"press"]] : 0;
    self.effect.selectedSegmentIndex = motion.count ? [self.effectNames indexOfObject:motion[@"effect"]] : 0;
    self.strength.value = motion.count ? [motion[@"strength"] doubleValue]*100 : 65;
    self.duration.value = motion.count ? [motion[@"duration"] doubleValue] : 240;
    self.ink = motion[@"color"] ?: @[@.12, @.72, @.69, @1];
    self.tint.enabled = self.effect.selectedSegmentIndex > 0;
    UIButtonConfiguration *config = self.tint.configuration;
    config.image = [[UIImage systemImageNamed:@"circle.fill"] imageWithTintColor:WTColorFromComponents(self.ink)
                                                                  renderingMode:UIImageRenderingModeAlwaysOriginal];
    config.imagePadding = 5;
    self.tint.configuration = config;
    self.undoButton.enabled = self.document.canUndo;
    self.redoButton.enabled = self.document.canRedo;
    self.strength.enabled = self.duration.enabled = self.reset.enabled = motion.count > 0;
    BOOL reduced = UIAccessibilityIsReduceMotionEnabled();
    self.demo.enabled = motion.count && self.canvas.keyButtons.count && !reduced;
    self.status.text = reduced ? @"系统已开启「减弱动态效果」，预览与键盘均暂停播放。" :
        !motion.count ? @"选择按键动作或光效，轻点上方按键试用。" :
        self.canvas.keyButtons.count ? @"轻点任意预览键试用，长按只播放一次。" : @"此面板暂无键位，请切换面板试播。";
    for (WTPreviewKeyButton *key in self.canvas.keyButtons) key.motion = motion;
    [self updateLabels];
}

- (void)play {
    if (!self.demo.enabled) return;
    CGPoint center = CGPointMake(CGRectGetMidX(self.canvas.bounds), CGRectGetMidY(self.canvas.bounds));
    WTPreviewKeyButton *nearest = nil;
    CGFloat best = CGFLOAT_MAX;
    for (WTPreviewKeyButton *key in self.canvas.keyButtons) {
        CGFloat distance = hypot(key.center.x - center.x, key.center.y - center.y);
        if (distance < best) { nearest = key; best = distance; }
    }
    if (nearest) WTPlayKeyMotion(nearest, self.document.style[WTSkinMotion]);
}

- (void)slide:(UISlider *)slider {
    [self updateLabels];
    if (!slider.tracking) { [self commit]; return; }
    if (!WTSkinPreviewTick(slider)) return;
    // Update the demo key without restarting animations on every touch event.
    WTPreviewKeyButton *key = self.canvas.keyButtons.firstObject;
    NSMutableDictionary *sample = [self.document.style[WTSkinMotion] mutableCopy];
    if (key && sample.count) {
        sample[@"strength"] = @(round(self.strength.value)/100);
        sample[@"duration"] = @(round(self.duration.value));
        key.motion = sample;
        if (CACurrentMediaTime() - self.lastDemo >= .55 && !UIAccessibilityIsReduceMotionEnabled()) {
            self.lastDemo = CACurrentMediaTime();
            WTPlayKeyMotion(key, sample);
        }
    }
}

- (void)commit {
    NSDictionary *motion = @{};
    if (self.press.selectedSegmentIndex || self.effect.selectedSegmentIndex)
        motion = @{@"press":self.pressNames[self.press.selectedSegmentIndex],
                   @"effect":self.effectNames[self.effect.selectedSegmentIndex], @"color":self.ink,
                   @"strength":@(round(self.strength.value)/100), @"duration":@(round(self.duration.value))};
    NSMutableDictionary *next = [self.document.style mutableCopy];
    next[WTSkinMotion] = motion;
    NSError *error = nil;
    BOOL saved = [self.document edit:[next copy] error:&error];
    WTStopAllKeyMotion();
    [self syncControls];
    if (saved) [self play];
    else WTSkinMessage(self, @"动效未保存", error.localizedDescription);
}

- (void)clearMotion {
    self.press.selectedSegmentIndex = self.effect.selectedSegmentIndex = 0;
    [self commit];
}

- (void)history:(UIBarButtonItem *)sender {
    NSError *error = nil;
    BOOL saved = sender == self.undoButton ? [self.document undo:&error] : [self.document redo:&error];
    WTStopAllKeyMotion();
    [self renderPanel];
    if (!saved) WTSkinMessage(self, @"无法更新草稿", error.localizedDescription);
}

- (void)pickTint {
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.selectedColor = WTColorFromComponents(self.ink);
    picker.supportsAlpha = YES;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    NSArray *rgba = WTSkinRGBA(picker.selectedColor);
    if (!rgba) return;
    self.ink = rgba;
    [self commit];
}
@end
