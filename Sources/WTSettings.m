#import "WTTheme.h"
#import <math.h>
#import <objc/runtime.h>

@interface WTSettingsController : UITableViewController
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *values;
@end

@implementation WTSettingsController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) _values = [WTReadSettings() mutableCopy];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"键盘外观";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                     target:self action:@selector(close)];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [@[@1, @4, @2, @1][section] integerValue];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"键帽预览", @"外观", @"形状", @"恢复默认"][section];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1 && !WTStoreAvailable()) return @"当前签名缺少可用的主题共享容器。";
    if (section == 2) return @"间距调整键帽的可见边缘。切回键盘即可查看。";
    return nil;
}

- (NSArray<NSString *> *)optionsForKey:(NSString *)key {
    if ([key isEqualToString:WTPalette]) return @[@"石墨", @"雾蓝", @"松绿"];
    if ([key isEqualToString:WTFont]) return @[@"输入法默认", @"系统中等", @"系统圆体"];
    return @[@"原有图标", @"系统符号"];
}

- (UITableViewCell *)previewCell {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                                  reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIStackView *row = [[UIStackView alloc] init];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.distribution = UIStackViewDistributionFillEqually;
    row.spacing = 4 + self.values[WTGap].doubleValue * 2;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    NSInteger palette = self.values[WTPalette].integerValue;
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    for (NSString *text in @[@"Q", @"W", @"E", @"中"]) {
        UILabel *key = [UILabel new];
        key.text = text;
        key.textAlignment = NSTextAlignmentCenter;
        key.adjustsFontForContentSizeCategory = YES;
        key.font = WTFontWithChoice([UIFont preferredFontForTextStyle:UIFontTextStyleTitle3],
                                    self.values[WTFont].integerValue);
        key.textColor = WTIconColor(palette, dark);
        key.backgroundColor = WTKeyColor(palette, dark, [text isEqualToString:@"中"], NO);
        key.layer.cornerRadius = self.values[WTRadius].doubleValue;
        key.layer.masksToBounds = YES;
        [row addArrangedSubview:key];
    }
    row.isAccessibilityElement = YES;
    row.accessibilityLabel = [NSString stringWithFormat:@"%@配色预览",
                               [self optionsForKey:WTPalette][palette]];
    [cell.contentView addSubview:row];
    UILayoutGuide *margins = cell.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:margins.topAnchor],
        [row.bottomAnchor constraintEqualToAnchor:margins.bottomAnchor],
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:50]
    ]];
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 0) return [self previewCell];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
                                                  reuseIdentifier:nil];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    if (path.section == 1 && path.row == 0) {
        cell.textLabel.text = @"启用主题";
        UISwitch *toggle = [UISwitch new];
        toggle.accessibilityLabel = @"启用主题";
        toggle.on = self.values[WTEnabled].boolValue;
        toggle.enabled = WTStoreAvailable();
        [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (path.section == 1) {
        NSString *key = @[WTPalette, WTFont, WTIcons][path.row - 1];
        cell.textLabel.text = @[@"配色", @"键帽字体", @"按钮图标"][path.row - 1];
        cell.detailTextLabel.text = [self optionsForKey:key][self.values[key].integerValue];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (path.section == 2) {
        NSString *key = path.row == 0 ? WTRadius : WTGap;
        cell.textLabel.text = path.row == 0 ? @"键帽圆角" : @"键帽间距";
        UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(0, 0, 135, 44)];
        slider.accessibilityLabel = cell.textLabel.text;
        slider.tag = path.row;
        slider.minimumValue = 0;
        slider.maximumValue = path.row == 0 ? 14 : 3;
        slider.value = self.values[key].floatValue;
        slider.continuous = NO;
        slider.enabled = WTStoreAvailable();
        [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = slider;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        cell.textLabel.text = @"恢复默认设置";
        cell.textLabel.textColor = UIColor.systemRedColor;
    }
    return cell;
}

- (void)update:(NSDictionary *)next {
    NSError *error = nil;
    if (WTSaveSettings(next, &error)) {
        self.values = [next mutableCopy];
    } else {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"保存失败"
                                               message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
    [self.tableView reloadData];
}

- (void)setValue:(NSNumber *)value forThemeKey:(NSString *)key {
    NSMutableDictionary *next = [self.values mutableCopy];
    next[key] = value;
    [self update:next];
}

- (void)toggle:(UISwitch *)sender { [self setValue:@(sender.on) forThemeKey:WTEnabled]; }

- (void)sliderChanged:(UISlider *)sender {
    [self setValue:@(roundf(sender.value)) forThemeKey:sender.tag == 0 ? WTRadius : WTGap];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (!WTStoreAvailable()) return;
    if (path.section == 3) {
        [self update:WTDefaults()];
    } else if (path.section == 1 && path.row > 0) {
        NSString *key = @[WTPalette, WTFont, WTIcons][path.row - 1];
        UITableViewCell *cell = [tableView cellForRowAtIndexPath:path];
        UIAlertController *picker = [UIAlertController alertControllerWithTitle:cell.textLabel.text
                                                      message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        NSArray *options = [self optionsForKey:key];
        for (NSInteger i = 0; i < (NSInteger)options.count; i++) {
            [picker addAction:[UIAlertAction actionWithTitle:options[i] style:UIAlertActionStyleDefault
                  handler:^(__unused UIAlertAction *action) { [self setValue:@(i) forThemeKey:key]; }]];
        }
        [picker addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        picker.popoverPresentationController.sourceView = cell;
        picker.popoverPresentationController.sourceRect = cell.bounds;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (self.traitCollection.userInterfaceStyle != previous.userInterfaceStyle) [self.tableView reloadData];
}
@end

static void (*WTOriginalMainAppear)(id, SEL, BOOL);
static char WTEntryKey;

static void WTAddEntry(UIViewController *controller) {
    if (objc_getAssociatedObject(controller, &WTEntryKey)) return;
    __weak UIViewController *weakController = controller;
    UIAction *action = [UIAction actionWithTitle:@"键盘外观" image:[UIImage systemImageNamed:@"paintbrush"]
                                identifier:nil handler:^(__unused UIAction *sender) {
        UIViewController *host = weakController;
        if (!host || host.presentedViewController) return;
        UINavigationController *settings = [[UINavigationController alloc]
                        initWithRootViewController:[WTSettingsController new]];
        [host presentViewController:settings animated:YES completion:nil];
    }];
    UIBarButtonItem *navEntry = nil;
    if (@available(iOS 16.0, *)) {
        if (controller.navigationController && !controller.navigationController.navigationBarHidden) {
            navEntry = [[UIBarButtonItem alloc] initWithPrimaryAction:action menu:nil];
        }
    }
    if (navEntry) {
        NSArray *items = controller.navigationItem.rightBarButtonItems ?: @[];
        controller.navigationItem.rightBarButtonItems = [items arrayByAddingObject:navEntry];
        objc_setAssociatedObject(controller, &WTEntryKey, navEntry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    UIButtonConfiguration *style = UIButtonConfiguration.tintedButtonConfiguration;
    style.title = @"键盘外观";
    style.image = [UIImage systemImageNamed:@"paintbrush"];
    style.imagePadding = 6;
    style.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    UIButton *entry = [UIButton buttonWithConfiguration:style primaryAction:action];
    entry.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *view = controller.view;
    [view addSubview:entry];
    UIEdgeInsets insets = controller.additionalSafeAreaInsets;
    insets.top += 52;
    controller.additionalSafeAreaInsets = insets;
    [NSLayoutConstraint activateConstraints:@[
        [entry.trailingAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [entry.bottomAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.topAnchor constant:-4],
        [entry.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
    objc_setAssociatedObject(controller, &WTEntryKey, entry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WTMainAppear(UIViewController *self, SEL selector, BOOL animated) {
    WTOriginalMainAppear(self, selector, animated);
    WTAddEntry(self);
}

void WTInstallAppEntry(void) {
    WTOriginalMainAppear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBMainRNViewController"), @selector(viewDidAppear:),
        (IMP)WTMainAppear, 'v', 3);
}
