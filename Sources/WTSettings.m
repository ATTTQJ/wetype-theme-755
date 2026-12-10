#import "WTTheme.h"
#import "WTKeyLayout.h"
#import <math.h>
#import <notify.h>
#import <objc/runtime.h>

@interface WTSettingsNavigationController : UINavigationController <UINavigationControllerDelegate, UITextFieldDelegate>
@property(nonatomic, strong) UITextField *previewField;
@property(nonatomic, weak) UINavigationItem *previewItem;
@property(nonatomic, strong) UIView *previousTitleView;
@property(nonatomic) UIEdgeInsets restingInsets;
@property(nonatomic, weak) UIViewController *previewPage;
@property(nonatomic, strong) NSTimer *layoutSessionTimer;
- (BOOL)showKeyboardPreview;
- (void)hideKeyboardPreview;
- (void)openLayoutEditor;
@end

@interface WTKeyLayoutPage : UIViewController
@property(nonatomic) BOOL shadowOnly;
@end

@implementation WTSettingsNavigationController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.delegate = self;
    [self addPreviewButtonToPage:self.topViewController];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardFrameChanged:)
        name:UIKeyboardWillChangeFrameNotification object:nil];
}

- (void)addPreviewButtonToPage:(UIViewController *)page {
    UINavigationItem *item = page.navigationItem;
    if (!item || item.leftBarButtonItem.target == self) return;
    item.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    item.leftItemsSupplementBackButton = YES;
    UIBarButtonItem *button = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"keyboard"]
        style:UIBarButtonItemStylePlain target:self action:@selector(toggleKeyboardPreview)];
    button.accessibilityLabel = @"键盘预览";
    button.accessibilityHint = @"在当前页面试用真实键盘";
    item.leftBarButtonItem = button;
}

- (void)navigationController:(UINavigationController *)navigationController
      willShowViewController:(UIViewController *)page animated:(BOOL)animated {
    if (self.previewPage != page) [self hideKeyboardPreview];
    [self addPreviewButtonToPage:page];
}

- (void)toggleKeyboardPreview {
    if (self.previewItem) [self hideKeyboardPreview];
    else [self showKeyboardPreview];
}

- (BOOL)focusPreviewField {
    if (self.previewField.isFirstResponder) return YES;
    if (![self.previewField becomeFirstResponder]) return NO;
    WTRequestKeyboardPreview();
    return YES;
}

- (BOOL)showKeyboardPreview {
    UIViewController *page = self.topViewController;
    if (!page.viewIfLoaded.window || self.presentedViewController) return NO;
    if (self.previewItem == page.navigationItem) return [self focusPreviewField];
    [self hideKeyboardPreview];

    if (!self.previewField) {
        UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 200, 34)];
        field.placeholder = @"试打键盘";
        field.accessibilityLabel = @"键盘预览试打";
        field.borderStyle = UITextBorderStyleRoundedRect;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        field.adjustsFontForContentSizeCategory = YES;
        [field setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                               forAxis:UILayoutConstraintAxisHorizontal];
        field.delegate = self;
        self.previewField = field;
    }
    UINavigationItem *item = page.navigationItem;
    self.previewPage = page;
    self.restingInsets = page.additionalSafeAreaInsets;
    self.previousTitleView = item.titleView;
    self.previewItem = item;
    item.titleView = self.previewField;
    item.leftBarButtonItem.image = [UIImage systemImageNamed:@"keyboard.chevron.compact.down"];
    item.leftBarButtonItem.accessibilityLabel = @"收起键盘预览";
    item.leftBarButtonItem.accessibilityHint = nil;
    [self.navigationBar layoutIfNeeded];
    if ([self focusPreviewField]) return YES;
    [self hideKeyboardPreview];
    return NO;
}

- (void)openLayoutEditor {
    NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
    if (!self.layoutSessionTimer) WTKeyLayoutPublishSelection(nil, nil, nil);
    if (![self showKeyboardPreview] || !WTKeyLayoutSetEditing(YES, bundle)) return;
    [self.layoutSessionTimer invalidate];
    self.layoutSessionTimer = [NSTimer scheduledTimerWithTimeInterval:10 repeats:YES block:^(NSTimer *timer) {
        if (!WTKeyLayoutSetEditing(YES, bundle)) [timer invalidate];
    }];
}

- (void)hideKeyboardPreview {
    if (self.layoutSessionTimer) {
        [self.layoutSessionTimer invalidate];
        self.layoutSessionTimer = nil;
        WTKeyLayoutSetEditing(NO, NSBundle.mainBundle.bundleIdentifier);
    }
    UINavigationItem *item = self.previewItem;
    if (!item) return;
    self.previewItem = nil;
    self.previewPage.additionalSafeAreaInsets = self.restingInsets;
    self.previewPage = nil;
    [self.previewField resignFirstResponder];
    item.titleView = self.previousTitleView;
    self.previousTitleView = nil;
    item.leftBarButtonItem.image = [UIImage systemImageNamed:@"keyboard"];
    item.leftBarButtonItem.accessibilityLabel = @"键盘预览";
    item.leftBarButtonItem.accessibilityHint = @"在当前页面试用真实键盘";
}

- (void)keyboardFrameChanged:(NSNotification *)notification {
    UIViewController *page = self.previewPage;
    UIWindow *window = page.viewIfLoaded.window;
    if (!window) return;

    NSDictionary *info = notification.userInfo;
    CGRect screenFrame = [info[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect windowFrame = [window convertRect:screenFrame fromCoordinateSpace:window.screen.coordinateSpace];
    CGRect keyboard = [page.view convertRect:windowFrame fromView:window];
    CGRect bounds = page.view.bounds;
    UIEdgeInsets insets = self.restingInsets;
    if (CGRectIntersectsRect(bounds, keyboard) && CGRectGetMaxY(keyboard) >= CGRectGetMaxY(bounds) - 1) {
        CGFloat currentExtra = page.additionalSafeAreaInsets.bottom - insets.bottom;
        CGFloat restingBottom = MAX(0, page.view.safeAreaInsets.bottom - currentExtra);
        insets.bottom += MAX(0, CGRectGetMaxY(bounds) - CGRectGetMinY(keyboard) - restingBottom);
    }
    if (UIEdgeInsetsEqualToEdgeInsets(insets, page.additionalSafeAreaInsets)) return;

    NSTimeInterval duration = [info[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    NSUInteger curve = [info[UIKeyboardAnimationCurveUserInfoKey] unsignedIntegerValue];
    [UIView animateWithDuration:duration delay:0
        options:(UIViewAnimationOptions)(curve << 16) | UIViewAnimationOptionBeginFromCurrentState
        animations:^{
            page.additionalSafeAreaInsets = insets;
            [page.view layoutIfNeeded];
        } completion:nil];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [self hideKeyboardPreview];
    return YES;
}

- (void)textFieldDidEndEditing:(UITextField *)field {
    if (self.previewItem) [self hideKeyboardPreview];
}

@end

@implementation WTKeyLayoutPage

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.shadowOnly ? @"按键阴影" : @"按键布局";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    UIButton *open = [UIButton buttonWithType:UIButtonTypeSystem];
    [open setTitle:self.shadowOnly ? @"打开真键盘选键" : @"打开真键盘布局编辑器" forState:UIControlStateNormal];
    [open addTarget:self action:@selector(openEditor) forControlEvents:UIControlEventTouchUpInside];
    UIButton *replace = [UIButton buttonWithType:UIButtonTypeSystem];
    [replace setTitle:@"替换选中按键" forState:UIControlStateNormal];
    [replace addTarget:self action:@selector(replaceKey:) forControlEvents:UIControlEventTouchUpInside];
    UIButton *shadow = [UIButton buttonWithType:UIButtonTypeSystem];
    [shadow setTitle:@"选中按键的阴影" forState:UIControlStateNormal];
    [shadow addTarget:self action:@selector(editShadow) forControlEvents:UIControlEventTouchUpInside];
    UILabel *instructions = [UILabel new];
    instructions.numberOfLines = 0;
    instructions.text = self.shadowOnly ? @"在真键盘上点选一个键，再调整它的颜色、透明度和阴影大小。" :
        @"切到微信键盘，点选或拖动键帽。位置、尺寸和重置都在键区下方。替换应用到当前选中的键。";
    instructions.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    instructions.adjustsFontForContentSizeCategory = YES;
    instructions.textColor = UIColor.secondaryLabelColor;
    UIButton *edit = self.shadowOnly ? shadow : replace;
    UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:@[instructions, open, edit]];
    content.axis = UILayoutConstraintAxisVertical;
    content.spacing = 12;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:content];
    UILayoutGuide *margins = self.view.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        [content.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16],
        [open.heightAnchor constraintGreaterThanOrEqualToConstant:44],
        [edit.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
}

- (void)openEditor {
    [(WTSettingsNavigationController *)self.navigationController openLayoutEditor];
}

- (NSDictionary *)requireSelection {
    NSDictionary *selection = WTKeyLayoutSelection();
    if (!selection) {
        UIAlertController *message = [UIAlertController alertControllerWithTitle:@"请先在真键盘上选一个键"
            message:nil preferredStyle:UIAlertControllerStyleAlert];
        [message addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:message animated:YES completion:nil];
        return nil;
    }
    return selection;
}

- (void)replaceKey:(UIButton *)sender {
    NSDictionary *selection = [self requireSelection];
    if (!selection) return;
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:selection[@"caption"] message:nil
        preferredStyle:UIAlertControllerStyleActionSheet];
    [menu addAction:[UIAlertAction actionWithTitle:@"从现有按键选择" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [self.navigationController pushViewController:WTLayoutActionPicker(selection) animated:YES];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"输入自定义文字" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self replaceKeyText:selection]; });
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    menu.popoverPresentationController.sourceView = sender;
    menu.popoverPresentationController.sourceRect = sender.bounds;
    [self presentViewController:menu animated:YES completion:nil];
}

- (void)editShadow {
    NSDictionary *selection = [self requireSelection];
    if (selection) [self.navigationController pushViewController:WTLayoutShadowSettings(selection) animated:YES];
}

- (void)replaceKeyText:(NSDictionary *)selection {
    [(WTSettingsNavigationController *)self.navigationController hideKeyboardPreview];
    NSString *panel = selection[@"panel"], *key = selection[@"key"];
    NSDictionary *values = WTReadSettings();
    UIAlertController *editor = [UIAlertController alertControllerWithTitle:selection[@"caption"]
        message:@"输入字符、表情或短语。清空后保存可恢复原按键动作。" preferredStyle:UIAlertControllerStyleAlert];
    [editor addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"新输入内容";
        field.text = values[WTKeyReplacementText][panel][key];
    }];
    [editor addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakEditor = editor;
    __weak WTKeyLayoutPage *weakPage = self;
    [editor addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *text = weakEditor.textFields.firstObject.text ?: @"";
        NSMutableDictionary *settings = [WTReadSettings() mutableCopy];
        NSMutableDictionary *panels = [settings[WTKeyReplacementText] mutableCopy];
        NSMutableDictionary *keys = [panels[panel] mutableCopy] ?: [NSMutableDictionary new];
        if (text.length) keys[key] = text;
        else [keys removeObjectForKey:key];
        if (keys.count) panels[panel] = keys;
        else [panels removeObjectForKey:panel];
        NSError *error = nil;
        NSDictionary *validated = WTValidatedKeyReplacementText(panels);
        if ([validated isEqual:panels]) {
            settings[WTKeyReplacementText] = validated;
            NSMutableDictionary *appearance = [settings[WTKeyAppearance] mutableCopy];
            NSMutableDictionary *panelStyles = [appearance[panel] mutableCopy];
            NSMutableDictionary *style = [panelStyles[key] mutableCopy];
            [style removeObjectsForKeys:@[@"action", @"caption"]];
            if (style.count) panelStyles[key] = style;
            else [panelStyles removeObjectForKey:key];
            if (panelStyles.count) appearance[panel] = panelStyles;
            else [appearance removeObjectForKey:panel];
            settings[WTKeyAppearance] = WTValidatedKeyAppearance(appearance);
            settings[WTRevision] = NSUUID.UUID.UUIDString;
            settings[WTLiveApply] = @YES;
            if (WTSaveSettings(settings, &error)) {
                WTRequestReload();
                return;
            }
        }
        UIAlertController *message = [UIAlertController alertControllerWithTitle:@"替换未保存"
            message:error.localizedDescription ?: @"请输入 64 个 UTF-16 代码单元以内的单行文字。"
            preferredStyle:UIAlertControllerStyleAlert];
        [message addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        dispatch_async(dispatch_get_main_queue(), ^{ [weakPage presentViewController:message animated:YES completion:nil]; });
    }]];
    [self presentViewController:editor animated:YES completion:nil];
}

@end

UIViewController *WTKeyShadowPicker(void) {
    WTKeyLayoutPage *page = [WTKeyLayoutPage new];
    page.shadowOnly = YES;
    return page;
}

typedef NS_ENUM(NSInteger, WTSettingsSection) {
    WTSettingsSectionTheme,
    WTSettingsSectionKeys,
    WTSettingsSectionBars,
    WTSettingsSectionSound,
    WTSettingsSectionReload,
    WTSettingsSectionReset,
    WTSettingsSectionCount,
};

@interface WTSettingsController : UITableViewController <UIAdaptivePresentationControllerDelegate>
@property(nonatomic, strong) NSMutableDictionary *values;
@property(nonatomic, weak) UIButton *entryButton;
@property(nonatomic, copy) NSString *reloadMessage;
@property(nonatomic) int acknowledgementToken;
@property(nonatomic, copy) NSString *waitingRevision;
@property(nonatomic, strong) NSTimer *shapeSaveTimer;
@end

@implementation WTSettingsController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _values = [WTReadSettings() mutableCopy];
        _acknowledgementToken = NOTIFY_TOKEN_INVALID;
        _reloadMessage = @"点左上角的键盘按钮试打。";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"键盘外观";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                     target:self action:@selector(close)];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (!self.shapeSaveTimer) {
        NSString *status = nil;
        NSDictionary *current = WTReadSettingsWithStatus(&status);
        if (![status isEqual:@"ok"]) return;
        self.values[WTKeyLayouts] = current[WTKeyLayouts];
        self.values[WTKeyReplacementText] = current[WTKeyReplacementText];
        self.values[WTLinkedKeyLayouts] = current[WTLinkedKeyLayouts];
        self.values[WTKeyAppearance] = current[WTKeyAppearance];
    }
}

- (void)dealloc {
    if (_acknowledgementToken != NOTIFY_TOKEN_INVALID) notify_cancel(_acknowledgementToken);
}

- (WTSettingsNavigationController *)settingsNavigation {
    return (WTSettingsNavigationController *)self.navigationController;
}

- (void)close {
    [self.settingsNavigation hideKeyboardPreview];
    UIButton *entry = self.entryButton;
    [self dismissViewControllerAnimated:YES completion:^{ entry.hidden = NO; }];
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    self.entryButton.hidden = NO;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return WTSettingsSectionCount; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [@[@4, @10, @2, @1, @5, @2][section] integerValue];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"主题与配色", @"键帽与按键", @"工具栏与候选", @"声音", @"生效与诊断", @"配置管理"][section];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == WTSettingsSectionTheme && !WTStoreAvailable()) return @"当前签名缺少可用的主题共享容器。";
    if (section == WTSettingsSectionReload) return @"重新唤起会关闭并打开试打键盘。要让主程序和键盘扩展都从头启动，请重启 iPhone。";
    return nil;
}

- (NSArray<NSString *> *)optionsForKey:(NSString *)key {
    if ([key isEqualToString:WTPalette]) return @[@"石墨", @"雾蓝", @"松绿", @"输入法默认", @"雾面蓝灰"];
    if ([key isEqualToString:WTFont]) return @[@"输入法默认", @"系统中等", @"系统圆体"];
    return @[@"原有图标", @"系统符号"];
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
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    if (path.section == WTSettingsSectionTheme) {
        cell.textLabel.text = @[@"启用主题", @"配色预设", @"整体配色", @"颜色收藏"][path.row];
        if (path.row == 0) {
            cell.accessoryView = [self switchForKey:WTEnabled title:cell.textLabel.text];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            if (path.row == 1) cell.detailTextLabel.text = [self optionsForKey:WTPalette][[self.values[WTPalette] integerValue]];
        }
    } else if (path.section == WTSettingsSectionKeys && path.row < 2) {
        NSString *key = path.row == 0 ? WTRadius : WTGap;
        NSString *title = path.row == 0 ? @"键帽圆角" : @"键帽间距";
        UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(0, 0, 116, 44)];
        slider.accessibilityLabel = title;
        slider.tag = path.row;
        slider.minimumValue = 0;
        slider.maximumValue = path.row == 0 ? 14 : 3;
        slider.value = [self.values[key] floatValue];
        slider.continuous = YES;
        slider.enabled = WTStoreAvailable();
        UILabel *number = [UILabel new];
        number.tag = 112;
        number.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightRegular];
        number.textColor = UIColor.secondaryLabelColor;
        number.textAlignment = NSTextAlignmentRight;
        number.text = [NSString stringWithFormat:@"%.0f pt", slider.value];
        slider.accessibilityValue = number.text;
        [number.widthAnchor constraintGreaterThanOrEqualToConstant:42].active = YES;
        UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
        [reset setTitle:@"重置" forState:UIControlStateNormal];
        reset.accessibilityLabel = [NSString stringWithFormat:@"重置%@为 %@ pt", title, WTDefaults()[key]];
        reset.tag = path.row;
        reset.enabled = WTStoreAvailable();
        [reset.widthAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
        [reset.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
        [reset addTarget:self action:@selector(resetShape:) forControlEvents:UIControlEventTouchUpInside];
        UILabel *label = [UILabel new];
        label.text = [NSString stringWithFormat:@"%@（默认 %@ pt）", title, WTDefaults()[key]];
        label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        label.adjustsFontForContentSizeCategory = YES;
        UIStackView *accessory = [[UIStackView alloc] initWithArrangedSubviews:@[slider, number, reset]];
        accessory.alignment = UIStackViewAlignmentCenter;
        accessory.spacing = 6;
        [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(sliderFinished:) forControlEvents:
            (UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[label, accessory]];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:stack];
        UILayoutGuide *margins = cell.contentView.layoutMarginsGuide;
        [NSLayoutConstraint activateConstraints:@[
            [stack.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
            [stack.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
            [stack.topAnchor constraintEqualToAnchor:margins.topAnchor],
            [stack.bottomAnchor constraintEqualToAnchor:margins.bottomAnchor]
        ]];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (path.section == WTSettingsSectionKeys) {
        cell.textLabel.text = @[@"键盘字体", @"键帽字号", @"回车键", @"图标预设", @"键帽图标", @"功能键配色", @"空格键内容", @"按键布局"][path.row - 2];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        if (path.row == 2) cell.detailTextLabel.text = self.values[WTFontAsset][@"name"] ?:
            [self optionsForKey:WTFont][[self.values[WTFont] integerValue]];
        if (path.row == 5) cell.detailTextLabel.text = [self optionsForKey:WTIcons][[self.values[WTIcons] integerValue]];
    } else if (path.section == WTSettingsSectionBars) {
        cell.textLabel.text = path.row == 0 ? @"工具栏与 Logo" : @"候选字与候选栏";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (path.section == WTSettingsSectionSound) {
        cell.textLabel.text = @"按键音";
        cell.detailTextLabel.text = self.values[WTAudioAsset][@"name"] ?: @"输入法原声";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (path.section == WTSettingsSectionReload) {
        if (path.row == 4) {
            cell.textLabel.text = self.reloadMessage;
            cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
            cell.textLabel.textColor = UIColor.secondaryLabelColor;
            cell.textLabel.numberOfLines = 0;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            return cell;
        }
        cell.textLabel.text = @[@"保存后自动重载", @"立即重载键盘", @"重新唤起键盘", @"诊断日志"][path.row];
        if (path.row == 0) {
            cell.accessoryView = [self switchForKey:WTAutoReload title:cell.textLabel.text];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else if (path.row == 3) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            cell.textLabel.textColor = UIColor.linkColor;
        }
    } else {
        cell.textLabel.text = path.row == 0 ? @"配置备份与恢复" : @"恢复默认设置";
        if (path.row == 0) cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        else cell.textLabel.textColor = UIColor.systemRedColor;
    }
    return cell;
}

- (void)showError:(NSString *)title error:(NSError *)error {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                           message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)reloadControls {
    [self.tableView reloadData];
}

- (void)updateReloadMessage:(NSString *)message {
    self.reloadMessage = message;
    NSIndexPath *path = [NSIndexPath indexPathForRow:4 inSection:WTSettingsSectionReload];
    if ([self.tableView cellForRowAtIndexPath:path])
        [self.tableView reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)stopWaiting {
    if (self.acknowledgementToken != NOTIFY_TOKEN_INVALID) {
        notify_cancel(self.acknowledgementToken);
        self.acknowledgementToken = NOTIFY_TOKEN_INVALID;
    }
    self.waitingRevision = nil;
}

- (void)watchRevision:(NSString *)revision {
    NSString *name = WTAcknowledgementName(revision);
    if (!name) return;
    self.waitingRevision = revision;
    __weak WTSettingsController *weakSelf = self;
    int token = NOTIFY_TOKEN_INVALID;
    uint32_t result = notify_register_dispatch(name.UTF8String, &token,
        dispatch_get_main_queue(), ^(__unused int deliveredToken) {
            WTSettingsController *owner = weakSelf;
            if (![owner.waitingRevision isEqual:revision]) return;
            [owner updateReloadMessage:[owner.values[WTEnabled] boolValue] ?
                @"微信键盘已读取本次设置并刷新键帽。" : @"微信键盘已读取设置，主题已关闭。"];
            WTLog(@"keyboard acknowledgement revision=%@", revision);
            [owner stopWaiting];
        });
    if (result == NOTIFY_STATUS_OK) self.acknowledgementToken = token;
    else WTLog(@"acknowledgement observer failed status=%u revision=%@", result, revision);
}

- (BOOL)persist:(NSDictionary *)next requestReload:(BOOL)request {
    [self stopWaiting];
    NSMutableDictionary *snapshot = [next mutableCopy];
    NSString *revision = NSUUID.UUID.UUIDString;
    snapshot[WTRevision] = revision;
    snapshot[WTLiveApply] = @(request);
    if (request) [self watchRevision:revision];
    NSError *error = nil;
    if (!WTSaveSettings(snapshot, &error)) {
        WTLog(@"settings save failed %@:%ld", error.domain, (long)error.code);
        [self stopWaiting];
        self.values = [WTReadSettings() mutableCopy];
        [self updateReloadMessage:error.localizedDescription];
        [self reloadControls];
        return NO;
    }
    self.values = snapshot;
    WTLog(@"saved revision=%@ live=%d enabled=%@ radius=%@ gap=%@",
          revision, request, snapshot[WTEnabled], snapshot[WTRadius], snapshot[WTGap]);
    if (!request) {
        [self updateReloadMessage:@"已保存，可点「立即重载键盘」应用。"];
        return YES;
    }
    [self updateReloadMessage:@"已保存，等待微信键盘刷新。"];
    WTLog(@"reload sent status=%u revision=%@", WTRequestReload(), revision);
    __weak WTSettingsController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if ([weakSelf.waitingRevision isEqual:revision])
            WTLog(@"reload retried status=%u revision=%@", WTRequestReload(), revision);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if ([weakSelf.waitingRevision isEqual:revision]) {
            WTLog(@"no acknowledgement yet revision=%@", revision);
            [weakSelf updateReloadMessage:@"尚无键盘回执。点左上角预览并切到微信输入法；若仍无回执，请导出诊断日志。"];
        }
    });
    return YES;
}

- (BOOL)save:(NSDictionary *)next {
    [self.shapeSaveTimer invalidate];
    self.shapeSaveTimer = nil;
    BOOL success = [self persist:next requestReload:[next[WTAutoReload] boolValue]];
    if (success) [self reloadControls];
    return success;
}

- (void)resetShape:(UIButton *)sender {
    NSString *key = sender.tag == 0 ? WTRadius : WTGap;
    [self setValue:WTDefaults()[key] forThemeKey:key];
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
        if (sender.tracking && [self.values[WTAutoReload] boolValue] && !self.shapeSaveTimer) {
            __weak WTSettingsController *weakSelf = self;
            self.shapeSaveTimer = [NSTimer timerWithTimeInterval:0.12 repeats:NO block:^(__unused NSTimer *timer) {
                WTSettingsController *owner = weakSelf;
                owner.shapeSaveTimer = nil;
                [owner persist:owner.values requestReload:YES];
            }];
            [NSRunLoop.mainRunLoop addTimer:self.shapeSaveTimer forMode:NSRunLoopCommonModes];
        }
    }
    UILabel *number = [sender.superview viewWithTag:112];
    number.text = [NSString stringWithFormat:@"%.0f pt", value];
    sender.accessibilityValue = number.text;
    if (!sender.tracking) [self sliderFinished:sender];
}

- (void)sliderFinished:(UISlider *)sender {
    [self setValue:@(roundf(sender.value)) forThemeKey:sender.tag == 0 ? WTRadius : WTGap];
}

- (void)choosePreset:(NSString *)key from:(UITableViewCell *)cell {
    UIAlertController *picker = [UIAlertController alertControllerWithTitle:cell.textLabel.text message:nil
                                                     preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *options = [self optionsForKey:key];
    BOOL palette = [key isEqualToString:WTPalette];
    for (NSUInteger row = 0; row < options.count; row++) {
        NSUInteger index = palette ? (row + WTPaletteOriginal) % options.count : row;
        [picker addAction:[UIAlertAction actionWithTitle:options[index] style:UIAlertActionStyleDefault
             handler:^(__unused UIAlertAction *action) { [self setValue:@(index) forThemeKey:key]; }]];
    }
    [picker addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    picker.popoverPresentationController.sourceView = cell;
    picker.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)reopenKeyboard {
    [self.shapeSaveTimer invalidate];
    self.shapeSaveTimer = nil;
    if (WTStoreAvailable() && ![self persist:self.values requestReload:YES]) return;
    [self.settingsNavigation hideKeyboardPreview];
    WTLog(@"reopen requested in preview");
    __weak WTSettingsController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        WTSettingsController *controller = weakSelf;
        if (!controller.viewIfLoaded.window || controller.navigationController.topViewController != controller)
            return;
        BOOL focused = [controller.settingsNavigation showKeyboardPreview];
        WTLog(@"reopen preview focused=%d", focused);
    });
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == WTSettingsSectionReload && path.row == 3) {
        [self.settingsNavigation hideKeyboardPreview];
        [self.navigationController pushViewController:WTDiagnosticsController() animated:YES];
        return;
    }
    if (path.section == WTSettingsSectionReload && path.row == 2) {
        [self reopenKeyboard];
        return;
    }
    if (!WTStoreAvailable()) return;
    __weak WTSettingsController *weakSelf = self;
    BOOL (^save)(NSDictionary *) = ^BOOL(NSDictionary *values) { return [weakSelf save:values]; };
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:path];
    UIViewController *detail = nil;
    if (path.section == WTSettingsSectionReset && path.row == 0) {
        detail = WTBackupController(self.values, save);
    } else if (path.section == WTSettingsSectionReset) {
        NSMutableDictionary *defaults = [WTDefaults() mutableCopy];
        defaults[@"favoriteColors"] = self.values[@"favoriteColors"] ?: @[];
        defaults[@"colorHistory"] = self.values[@"colorHistory"] ?: @{};
        defaults[WTFontLibrary] = WTAssetLibrary(self.values, WTAssetFont);
        defaults[WTAudioLibrary] = WTAssetLibrary(self.values, WTAssetAudio);
        if (![self save:defaults]) [self showError:@"恢复失败" error:nil];
    } else if (path.section == WTSettingsSectionReload && path.row == 1) {
        [self persist:self.values requestReload:YES];
    } else if (path.section == WTSettingsSectionTheme) {
        if (path.row == 1) [self choosePreset:WTPalette from:cell];
        if (path.row == 2) detail = WTDetailsController(@"colors", self.values, save);
        if (path.row == 3) detail = WTColorController(@"颜色收藏", nil, nil, self.values, save);
    } else if (path.section == WTSettingsSectionKeys) {
        switch (path.row) {
            case 2: detail = WTAssetSettingsController(WTAssetFont, self.values, save); break;
            case 3: detail = WTContentSettingsController(@"glyphs", self.values, save); break;
            case 4: detail = WTContentSettingsController(@"return", self.values, save); break;
            case 5: [self choosePreset:WTIcons from:cell]; break;
            case 6: detail = WTDetailsController(@"keys", self.values, save); break;
            case 7: detail = WTElementSettingsController(@"keys", self.values, save); break;
            case 8: detail = WTContentSettingsController(@"space", self.values, save); break;
            case 9: detail = [WTKeyLayoutPage new]; break;
        }
    } else if (path.section == WTSettingsSectionBars) {
        detail = WTElementSettingsController(path.row == 0 ? @"toolbar" : @"candidate", self.values, save);
    } else if (path.section == WTSettingsSectionSound) {
        detail = WTAssetSettingsController(WTAssetAudio, self.values, save);
    }
    if (detail) [self.navigationController pushViewController:detail animated:YES];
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
        WTSettingsNavigationController *navigation = [[WTSettingsNavigationController alloc]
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
    WTLog(@"settings entry attached");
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
    WTLog(@"window observers installed; page callback %@",
          WTOriginalMainAppear ? @"available" : @"unavailable");
}
