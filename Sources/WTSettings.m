#import "WTTheme.h"
#import <math.h>
#import <objc/runtime.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface WTSettingsController : UITableViewController <UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate>
@property(nonatomic, strong) NSMutableDictionary *values;
@property(nonatomic, weak) UIButton *entryButton;
@property(nonatomic) BOOL previewNineKey;
@property(nonatomic) NSInteger previewAppearance;
@property(nonatomic, weak) UIView *board;
@property(nonatomic, weak) UIStackView *previewStack;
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
    UIButton *entry = self.entryButton;
    [self dismissViewControllerAnimated:YES completion:^{ entry.hidden = NO; }];
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    self.entryButton.hidden = NO;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 5; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [@[@1, @2, @6, @2, @1][section] integerValue];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"键盘预览", @"形状", @"外观", @"生效方式", @"恢复默认"][section];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 2 && !WTStoreAvailable()) return @"当前签名缺少可用的主题共享容器。";
    if (section == 1) return @"间距调整键帽的可见边缘，预览随拖动更新。";
    if (section == 3) return @"重载会刷新键盘外观。下次调出键盘时也会读取最新设置。";
    return nil;
}

- (NSArray<NSString *> *)optionsForKey:(NSString *)key {
    if ([key isEqualToString:WTPalette]) return @[@"石墨", @"雾蓝", @"松绿"];
    if ([key isEqualToString:WTFont]) return @[@"输入法默认", @"系统中等", @"系统圆体"];
    return @[@"原有图标", @"系统符号"];
}

- (void)refreshPreview {
    if (!self.previewStack) return;
    [self.board removeFromSuperview];
    BOOL dark = self.previewAppearance == 2 || (self.previewAppearance == 0 &&
        self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    UIView *board = WTKeyboardPreview(self.values, dark, self.previewNineKey);
    [self.previewStack addArrangedSubview:board];
    self.board = board;
}

- (UITableViewCell *)previewCell {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSInteger i = 0; i < 2; i++) {
        NSArray *items = i == 0 ? @[@"26 键", @"九宫格"] : @[@"跟随系统", @"浅色", @"深色"];
        UISegmentedControl *control = [[UISegmentedControl alloc] initWithItems:items];
        control.tag = i;
        control.accessibilityLabel = i == 0 ? @"预览键盘布局" : @"预览外观";
        control.selectedSegmentIndex = i == 0 ? self.previewNineKey : self.previewAppearance;
        [control addTarget:self action:@selector(previewSelection:) forControlEvents:UIControlEventValueChanged];
        [stack addArrangedSubview:control];
    }
    [cell.contentView addSubview:stack];
    UILayoutGuide *margins = cell.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:margins.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:margins.bottomAnchor]
    ]];
    self.previewStack = stack;
    [self refreshPreview];
    return cell;
}

- (void)previewSelection:(UISegmentedControl *)sender {
    if (sender.tag == 0) self.previewNineKey = sender.selectedSegmentIndex != 0;
    else self.previewAppearance = sender.selectedSegmentIndex;
    [self refreshPreview];
}

- (UISwitch *)switchForKey:(NSString *)key title:(NSString *)title {
    UISwitch *toggle = [UISwitch new];
    toggle.accessibilityLabel = title;
    toggle.tag = [key isEqualToString:WTEnabled] ? 0 : 1;
    toggle.on = [self.values[key] boolValue];
    toggle.enabled = WTStoreAvailable();
    [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
    return toggle;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 0) return [self previewCell];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    if (path.section == 2) {
        cell.textLabel.text = @[@"启用主题", @"配色预设", @"自定义配色", @"字体", @"图标预设", @"自定义图标"][path.row];
        if (path.row == 0) {
            cell.accessoryView = [self switchForKey:WTEnabled title:cell.textLabel.text];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            if (path.row == 1) cell.detailTextLabel.text = [self optionsForKey:WTPalette][[self.values[WTPalette] integerValue]];
            if (path.row == 3) cell.detailTextLabel.text = self.values[WTFontAsset][@"name"] ?:
                [self optionsForKey:WTFont][[self.values[WTFont] integerValue]];
            if (path.row == 4) cell.detailTextLabel.text = [self optionsForKey:WTIcons][[self.values[WTIcons] integerValue]];
        }
    } else if (path.section == 1) {
        NSString *key = path.row == 0 ? WTRadius : WTGap;
        cell.textLabel.text = path.row == 0 ? @"键帽圆角" : @"键帽间距";
        UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(0, 0, 116, 44)];
        slider.accessibilityLabel = cell.textLabel.text;
        slider.tag = path.row;
        slider.minimumValue = 0;
        slider.maximumValue = path.row == 0 ? 14 : 3;
        slider.value = [self.values[key] floatValue];
        slider.continuous = YES;
        slider.enabled = WTStoreAvailable();
        [slider.widthAnchor constraintEqualToConstant:116].active = YES;
        UILabel *number = [UILabel new];
        number.tag = 112;
        number.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightRegular];
        number.textColor = UIColor.secondaryLabelColor;
        number.textAlignment = NSTextAlignmentRight;
        number.text = [NSString stringWithFormat:@"%.0f pt", slider.value];
        slider.accessibilityValue = number.text;
        [number.widthAnchor constraintGreaterThanOrEqualToConstant:42].active = YES;
        UIStackView *accessory = [[UIStackView alloc] initWithArrangedSubviews:@[slider, number]];
        accessory.frame = CGRectMake(0, 0, 164, 44);
        accessory.alignment = UIStackViewAlignmentCenter;
        accessory.spacing = 6;
        [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(sliderFinished:) forControlEvents:
            (UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
        cell.accessoryView = accessory;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (path.section == 3) {
        cell.textLabel.text = path.row == 0 ? @"保存后自动重载" : @"立即重载键盘";
        if (path.row == 0) {
            cell.accessoryView = [self switchForKey:WTAutoReload title:cell.textLabel.text];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else {
            cell.textLabel.textColor = UIColor.linkColor;
        }
    } else {
        cell.textLabel.text = @"恢复默认设置";
        cell.textLabel.textColor = UIColor.systemRedColor;
    }
    return cell;
}

- (void)showError:(NSString *)title error:(NSError *)error {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                           message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (BOOL)save:(NSDictionary *)next {
    NSError *error = nil;
    if (!WTSaveSettings(next, &error)) {
        self.values = [WTReadSettings() mutableCopy];
        [self.tableView reloadData];
        return NO;
    }
    self.values = [next mutableCopy];
    if ([next[WTAutoReload] boolValue]) WTRequestReload();
    [self.tableView reloadData];
    return YES;
}

- (void)setValue:(NSNumber *)value forThemeKey:(NSString *)key {
    NSMutableDictionary *next = [self.values mutableCopy];
    next[key] = value;
    if ([key isEqualToString:WTFont]) next[WTFontAsset] = @{};
    if (![self save:next]) [self showError:@"主题保存失败" error:nil];
}

- (void)toggle:(UISwitch *)sender {
    [self setValue:@(sender.on) forThemeKey:sender.tag == 0 ? WTEnabled : WTAutoReload];
}

- (void)sliderChanged:(UISlider *)sender {
    NSString *key = sender.tag == 0 ? WTRadius : WTGap;
    float value = roundf(sender.value);
    if ([self.values[key] floatValue] != value) {
        self.values[key] = @(value);
        [self refreshPreview];
    }
    UILabel *number = [sender.superview viewWithTag:112];
    number.text = [NSString stringWithFormat:@"%.0f pt", value];
    sender.accessibilityValue = number.text;
    if (!sender.tracking) [self sliderFinished:sender];
}

- (void)sliderFinished:(UISlider *)sender {
    [self setValue:@(roundf(sender.value)) forThemeKey:sender.tag == 0 ? WTRadius : WTGap];
}

- (void)pickFont {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
                                               initForOpeningContentTypes:@[UTTypeFont] asCopy:YES];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count != 1) return;
    NSError *error = nil;
    NSDictionary *asset = WTImportThemeAsset(urls.firstObject, YES, &error);
    if (!asset) { [self showError:@"字体导入失败" error:error]; return; }
    NSMutableDictionary *next = [self.values mutableCopy];
    next[WTFontAsset] = asset;
    if (![self save:next]) [self showError:@"字体保存失败" error:nil];
}

- (void)choosePreset:(NSString *)key from:(UITableViewCell *)cell {
    UIAlertController *picker = [UIAlertController alertControllerWithTitle:cell.textLabel.text message:nil
                                                     preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *options = [self optionsForKey:key];
    for (NSInteger i = 0; i < (NSInteger)options.count; i++) {
        [picker addAction:[UIAlertAction actionWithTitle:options[i] style:UIAlertActionStyleDefault
             handler:^(__unused UIAlertAction *action) { [self setValue:@(i) forThemeKey:key]; }]];
    }
    if ([key isEqualToString:WTFont]) {
        [picker addAction:[UIAlertAction actionWithTitle:@"从文件导入 TTF / OTF" style:UIAlertActionStyleDefault
              handler:^(__unused UIAlertAction *action) { [self pickFont]; }]];
    }
    [picker addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    picker.popoverPresentationController.sourceView = cell;
    picker.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (!WTStoreAvailable()) return;
    if (path.section == 4) {
        if (![self save:WTDefaults()]) [self showError:@"恢复失败" error:nil];
    } else if (path.section == 3 && path.row == 1) {
        WTRequestReload();
        UIAlertController *notice = [UIAlertController alertControllerWithTitle:@"已请求重载"
                                 message:@"可切回键盘查看新外观。" preferredStyle:UIAlertControllerStyleAlert];
        [notice addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:notice animated:YES completion:nil];
    } else if (path.section == 2) {
        if (path.row == 2 || path.row == 5) {
            __weak WTSettingsController *weakSelf = self;
            UITableViewController *details = WTDetailsController(path.row == 5, self.values,
                ^BOOL(NSDictionary *values) { return [weakSelf save:values]; });
            [self.navigationController pushViewController:details animated:YES];
        } else {
            NSString *key = path.row == 1 ? WTPalette : path.row == 3 ? WTFont : WTIcons;
            if (path.row > 0) [self choosePreset:key from:[tableView cellForRowAtIndexPath:path]];
        }
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (self.traitCollection.userInterfaceStyle != previous.userInterfaceStyle) [self refreshPreview];
}
@end

static void (*WTOriginalMainAppear)(id, SEL, BOOL);
static char WTEntryKey;

static UIViewController *WTPresentationHost(UIWindow *window) {
    UIViewController *host = window.rootViewController;
    while (host) {
        UIViewController *next = host.presentedViewController;
        if (!next && [host isKindOfClass:UINavigationController.class]) {
            next = ((UINavigationController *)host).visibleViewController;
        }
        if (!next && [host isKindOfClass:UITabBarController.class]) {
            next = ((UITabBarController *)host).selectedViewController;
        }
        if (!next || next == host) break;
        host = next;
    }
    return host;
}

static void WTAddEntry(UIWindow *window) {
    if (!window || !window.rootViewController || window.hidden ||
        window.windowLevel != UIWindowLevelNormal) return;
    UIButton *existing = objc_getAssociatedObject(window, &WTEntryKey);
    if (existing) {
        [window bringSubviewToFront:existing];
        return;
    }

    __weak UIWindow *weakWindow = window;
    UIAction *action = [UIAction actionWithTitle:@"键盘外观" image:[UIImage systemImageNamed:@"paintbrush"]
                                identifier:nil handler:^(__unused UIAction *sender) {
        UIWindow *strongWindow = weakWindow;
        UIViewController *host = WTPresentationHost(strongWindow);
        if (!host || host.viewIfLoaded.window != strongWindow ||
            host.isBeingDismissed || [host isKindOfClass:UIAlertController.class]) return;
        WTSettingsController *settings = [WTSettingsController new];
        settings.entryButton = objc_getAssociatedObject(strongWindow, &WTEntryKey);
        UINavigationController *navigation = [[UINavigationController alloc]
                                                initWithRootViewController:settings];
        navigation.presentationController.delegate = settings;
        [host presentViewController:navigation animated:YES completion:^{
            settings.entryButton.hidden = YES;
        }];
    }];
    UIButtonConfiguration *style = UIButtonConfiguration.tintedButtonConfiguration;
    style.title = @"键盘外观";
    style.image = [UIImage systemImageNamed:@"paintbrush"];
    style.imagePadding = 6;
    style.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    style.baseBackgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    UIButton *entry = [UIButton buttonWithConfiguration:style primaryAction:action];
    entry.translatesAutoresizingMaskIntoConstraints = NO;
    [window addSubview:entry];
    [NSLayoutConstraint activateConstraints:@[
        [entry.trailingAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [entry.topAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.topAnchor constant:6],
        [entry.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
    objc_setAssociatedObject(window, &WTEntryKey, entry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSLog(@"[WeTypeTheme 0.2] settings entry attached");
}

static void WTAttachToActiveScene(id object) {
    if (![object isKindOfClass:UIWindowScene.class]) return;
    for (UIWindow *window in ((UIWindowScene *)object).windows) {
        if (window.isKeyWindow) WTAddEntry(window);
    }
}

static void WTMainAppear(UIViewController *self, SEL selector, BOOL animated) {
    WTOriginalMainAppear(self, selector, animated);
    WTAddEntry(self.viewIfLoaded.window);
}

void WTInstallAppEntry(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIWindowDidBecomeKeyNotification object:nil
                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *event) {
        if ([event.object isKindOfClass:UIWindow.class]) WTAddEntry(event.object);
    }];
    [center addObserverForName:UISceneDidActivateNotification object:nil
                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *event) {
        WTAttachToActiveScene(event.object);
    }];
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *event) {
        id scenes = WTObject(event.object, NSSelectorFromString(@"connectedScenes"));
        if (![scenes isKindOfClass:NSSet.class]) return;
        for (UIScene *scene in scenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive) {
                WTAttachToActiveScene(scene);
            }
        }
    }];
    WTOriginalMainAppear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBMainRNViewController"), @selector(viewDidAppear:),
        (IMP)WTMainAppear, 'v', 3);
    NSLog(@"[WeTypeTheme 0.2] window observers installed; page callback %@",
          WTOriginalMainAppear ? @"available" : @"unavailable");
}
