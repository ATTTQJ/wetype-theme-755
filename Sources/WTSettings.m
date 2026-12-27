#import "WTEditableSettings.h"
#import "WTKeyLayout.h"
#import "WTTopGapSettings.h"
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
    if (!item || item.leftBarButtonItem.target == self || WTPageUsesEmbeddedKeyboardPreview(page)) return;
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
    return YES;
}

- (BOOL)showKeyboardPreview {
    UIViewController *page = self.topViewController;
    if (!page.viewIfLoaded.window || self.presentedViewController || WTPageUsesEmbeddedKeyboardPreview(page)) return NO;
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
    self.title = @"按键布局";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    UIButton *open = [UIButton buttonWithType:UIButtonTypeSystem];
    [open setTitle:@"打开真键盘布局编辑器" forState:UIControlStateNormal];
    [open addTarget:self action:@selector(openEditor) forControlEvents:UIControlEventTouchUpInside];
    UIButton *replace = [UIButton buttonWithType:UIButtonTypeSystem];
    [replace setTitle:@"替换选中按键" forState:UIControlStateNormal];
    [replace addTarget:self action:@selector(replaceKey:) forControlEvents:UIControlEventTouchUpInside];
    UILabel *instructions = [UILabel new];
    instructions.numberOfLines = 0;
    instructions.text = @"切到微信键盘，点选或拖动键帽。位置、尺寸和重置都在键区下方。替换应用到当前选中的键。";
    instructions.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    instructions.adjustsFontForContentSizeCategory = YES;
    instructions.textColor = UIColor.secondaryLabelColor;
    UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:@[instructions, open, replace]];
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
        [replace.heightAnchor constraintGreaterThanOrEqualToConstant:44]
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

- (void)replaceKeyText:(NSDictionary *)selection {
    [(WTSettingsNavigationController *)self.navigationController hideKeyboardPreview];
    NSString *panel = selection[@"panel"], *key = selection[@"key"];
    NSDictionary *values = WTReadEditableSettings(NULL);
    if (!values) { WTEditReadAlert(self); return; }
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
        NSMutableDictionary *settings = [WTReadEditableSettings(NULL) mutableCopy];
        if (!settings || (values[WTRevision] && !settings[WTRevision])) { WTEditReadAlert(weakPage); return; }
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

// One stable route per feature. Both table presentation and navigation use this catalog.
typedef NS_ENUM(NSInteger, WTSettingsRoute) {
    WTMenuEnable, WTMenuSkin, WTMenuPalette, WTMenuColors, WTMenuFunctionColors, WTMenuFavorites,
    WTMenuRadius, WTMenuGap, WTMenuLayout, WTMenuReturn, WTMenuSpace, WTMenuClipboard,
    WTMenuIdle, WTMenuCandidate, WTMenuToolbar, WTMenuFont, WTMenuGlyphs, WTMenuIcons, WTMenuAudio,
    WTMenuSystemGap, WTMenuAuto, WTMenuReload, WTMenuReopen, WTMenuLog, WTMenuStatus, WTMenuBackup, WTMenuReset
};

static NSArray<NSArray<NSNumber *> *> *WTMenuGroups(void) {
    static NSArray *groups; static dispatch_once_t once;
    dispatch_once(&once, ^{
        groups = @[
            @[@(WTMenuEnable), @(WTMenuSkin)],
            @[@(WTMenuPalette), @(WTMenuColors), @(WTMenuFunctionColors), @(WTMenuRadius), @(WTMenuGap), @(WTMenuFavorites)],
            @[@(WTMenuLayout), @(WTMenuReturn), @(WTMenuSpace)],
            @[@(WTMenuIdle), @(WTMenuCandidate), @(WTMenuToolbar), @(WTMenuClipboard)],
            @[@(WTMenuFont), @(WTMenuGlyphs), @(WTMenuIcons), @(WTMenuAudio)],
            @[@(WTMenuSystemGap)],
            @[@(WTMenuAuto), @(WTMenuReload), @(WTMenuReopen), @(WTMenuLog), @(WTMenuStatus)],
            @[@(WTMenuBackup), @(WTMenuReset)]
        ];
    });
    return groups;
}

static NSString *WTMenuTitle(WTSettingsRoute route) {
    return @[@"启用主题", @"皮肤库与草稿", @"配色预设", @"全局与逐键配色、阴影", @"功能键配色", @"颜色收藏",
        @"键帽圆角", @"键帽间距", @"键位、热区与动作替换", @"回车键显示", @"空格键内容", @"展开一天前的剪贴板",
        @"空闲时常驻候选栏", @"候选栏与选词外观", @"工具栏与 Logo 外观", @"键盘字体", @"键帽字号", @"键帽图标", @"按键音",
        @"键盘顶部额外留白", @"保存后自动重载", @"立即重载键盘", @"重新唤起试打键盘", @"诊断日志", @"状态", @"完整备份与恢复", @"恢复默认设置"][route];
}

static WTSettingsRoute WTMenuRoute(NSIndexPath *path) { return [WTMenuGroups()[path.section][path.row] integerValue]; }

@interface WTSettingsController : UITableViewController
@property(nonatomic, strong) NSMutableDictionary *values;
@property(nonatomic, copy) NSDictionary *savedValues;
@property(nonatomic, copy) NSString *reloadMessage;
@property(nonatomic) int acknowledgementToken;
@property(nonatomic, copy) NSString *waitingRevision;
@end

@implementation WTSettingsController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _savedValues = WTReadEditableSettings(NULL);
        _values = [(_savedValues ?: WTDefaults()) mutableCopy];
        _acknowledgementToken = NOTIFY_TOKEN_INVALID;
        _reloadMessage = @"点左上角的键盘按钮试打。";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"键盘插件设置";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                     target:self action:@selector(close)];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSString *status = nil;
    NSDictionary *current = WTReadSettingsWithStatus(&status);
    if ([status isEqual:@"ok"] || (!self.savedValues[WTRevision] && [status isEqual:@"read_failed NSCocoaErrorDomain:260"])) {
        self.savedValues = current;
        self.values = [current mutableCopy];
        [self.tableView reloadData];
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
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return WTMenuGroups().count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return WTMenuGroups()[section].count; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"皮肤方案", @"当前外观 · 直接生效", @"键位与输入动作", @"候选与工具栏", @"字体、图标与声音",
             @"系统适配", @"试打与诊断", @"数据管理"][section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (!section) return WTStoreAvailable() ? @"皮肤库中编辑的是草稿，点「应用」才会替换当前外观。" : @"当前签名缺少可用的主题共享容器。";
    if (section == 3) return @"空闲时优先显示原生联想。显示常用词时，左右滑动选词，下拉展开全部工具。右侧快捷键的点击和下滑可分别自定义，长按仍打开剪贴板。";
    if (section == 5) return @"独立于皮肤。切换皮肤不会覆盖这些设置。";
    if (section == 6) return @"重新唤起只关闭并重新打开试打键盘，不重启主程序。";
    return nil;
}

- (NSArray<NSString *> *)optionsForKey:(NSString *)key {
    if ([key isEqualToString:WTPalette]) return @[@"石墨", @"雾蓝", @"松绿", @"输入法默认", @"雾面蓝灰"];
    if ([key isEqualToString:WTFont]) return @[@"输入法默认", @"系统中等", @"系统圆体"];
    return @[];
}

- (UISwitch *)switchForKey:(NSString *)key title:(NSString *)title {
    UISwitch *toggle = [UISwitch new];
    toggle.accessibilityLabel = title;
    toggle.tag = [@[WTEnabled, WTAutoReload, WTExpandClipboard] indexOfObject:key];
    toggle.on = [self.values[key] boolValue];
    toggle.enabled = WTStoreAvailable();
    [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
    return toggle;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    WTSettingsRoute route = WTMenuRoute(path);
    NSString *title = WTMenuTitle(route);
    if (route == WTMenuRadius || route == WTMenuGap) {
        NSString *key = route == WTMenuRadius ? WTRadius : WTGap;
        UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(0, 0, 116, 44)];
        slider.accessibilityLabel = title;
        slider.tag = route == WTMenuRadius ? 0 : 1;
        slider.minimumValue = 0;
        slider.maximumValue = route == WTMenuRadius ? 14 : 3;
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
        reset.tag = route == WTMenuRadius ? 0 : 1;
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
            (UIControlEventTouchUpInside | UIControlEventTouchUpOutside)];
        [slider addTarget:self action:@selector(cancelShape:) forControlEvents:UIControlEventTouchCancel];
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
        return cell;
    }
    cell.textLabel.text = title;
    cell.textLabel.numberOfLines = 2;
    if (route == WTMenuStatus) {
        cell.textLabel.text = self.reloadMessage;
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        cell.textLabel.textColor = UIColor.secondaryLabelColor;
        cell.textLabel.numberOfLines = 0;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (route == WTMenuEnable || route == WTMenuAuto || route == WTMenuClipboard || route == WTMenuIdle) {
        if (route == WTMenuIdle) {
            UISwitch *toggle = [UISwitch new];
            toggle.on = [self.values[WTSkinRegions][@"toolbar"][@"idle"] boolValue];
            toggle.enabled = WTStoreAvailable(); toggle.accessibilityLabel = title;
            [toggle addTarget:self action:@selector(toggleIdle:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
        } else cell.accessoryView = [self switchForKey:route == WTMenuEnable ? WTEnabled : route == WTMenuAuto ? WTAutoReload : WTExpandClipboard title:title];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (route == WTMenuReload || route == WTMenuReopen || route == WTMenuReset) {
        cell.textLabel.textColor = route == WTMenuReset ? UIColor.systemRedColor : UIColor.linkColor;
    } else {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        if (route == WTMenuSkin) cell.imageView.image = [UIImage systemImageNamed:@"paintpalette"];
        if (route == WTMenuPalette) cell.detailTextLabel.text = [self optionsForKey:WTPalette][[self.values[WTPalette] integerValue]];
        if (route == WTMenuFont) cell.detailTextLabel.text = self.values[WTFontAsset][@"name"] ?: [self optionsForKey:WTFont][[self.values[WTFont] integerValue]];
        if (route == WTMenuAudio) {
            NSUInteger count = [self.values[WTAudioGroups] count];
            cell.detailTextLabel.text = count ? [NSString stringWithFormat:@"已自定义 %lu 类", (unsigned long)count] : self.values[WTAudioAsset][@"name"] ?: @"输入法原声";
        }
    }
    return cell;
}

- (void)showError:(NSString *)title error:(NSError *)error {
    if (!self.viewIfLoaded.window || self.presentedViewController || self.isBeingDismissed || self.navigationController.isBeingDismissed) return;
    NSString *reason = error.localizedDescription ?: self.reloadMessage ?: @"未写入更改，请重新打开设置后重试。";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:reason preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)reloadControls {
    [self.tableView reloadData];
}

- (void)updateReloadMessage:(NSString *)message {
    self.reloadMessage = message;
    for (NSIndexPath *path in self.tableView.indexPathsForVisibleRows)
        if (WTMenuRoute(path) == WTMenuStatus) {
            [self.tableView reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
            break;
        }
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
            WTLog(@"键盘确认已应用 版本=%@", revision);
            [owner stopWaiting];
        });
    if (result == NOTIFY_STATUS_OK) self.acknowledgementToken = token;
    else WTLog(@"回执监听失败 状态=%u 版本=%@", result, revision);
}

- (BOOL)persist:(NSDictionary *)next requestReload:(BOOL)request {
    NSDictionary *live = WTReadEditableSettings(NULL);
    NSString *knownRevision = self.savedValues[WTRevision], *currentRevision = live[WTRevision];
    BOOL changed = (knownRevision || currentRevision) && ![knownRevision isEqual:currentRevision] &&
                   ![next[WTRevision] isEqual:currentRevision];
    if (!self.savedValues || !live || !next || changed) {
        self.values = [(self.savedValues ?: WTDefaults()) mutableCopy];
        [self updateReloadMessage:changed ? @"其他页面已修改配置，未覆盖；请重新打开设置。" : @"无法确认当前配置，未写入更改。"];
        [self reloadControls];
        return NO;
    }
    [self stopWaiting];
    NSMutableDictionary *snapshot = [next mutableCopy];
    NSString *revision = NSUUID.UUID.UUIDString;
    snapshot[WTRevision] = revision;
    snapshot[WTLiveApply] = @(request);
    if (request) [self watchRevision:revision];
    NSError *error = nil;
    if (!WTSaveSettings(snapshot, &error)) {
        WTLog(@"配置保存失败 %@:%ld", error.domain, (long)error.code);
        [self stopWaiting];
        NSString *status = nil;
        NSDictionary *disk = WTReadSettingsWithStatus(&status);
        if ([status isEqual:@"ok"]) self.savedValues = disk;
        self.values = [self.savedValues mutableCopy];
        [self updateReloadMessage:error.localizedDescription];
        [self reloadControls];
        return NO;
    }
    self.savedValues = snapshot;
    self.values = snapshot;
    WTLog(@"已保存配置 版本=%@ 即时生效=%d 启用=%@ 圆角=%@ 间距=%@",
          revision, request, snapshot[WTEnabled], snapshot[WTRadius], snapshot[WTGap]);
    if (!request) {
        [self updateReloadMessage:@"已保存，可点「立即重载键盘」应用。"];
        return YES;
    }
    [self updateReloadMessage:@"已保存，等待微信键盘刷新。"];
    WTLog(@"已发送重载通知 状态=%u 版本=%@", WTRequestReload(), revision);
    __weak WTSettingsController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if ([weakSelf.waitingRevision isEqual:revision])
            WTLog(@"重试重载通知 状态=%u 版本=%@", WTRequestReload(), revision);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if ([weakSelf.waitingRevision isEqual:revision]) {
            WTLog(@"尚未收到键盘回执 版本=%@", revision);
            [weakSelf updateReloadMessage:@"尚无键盘回执。点左上角预览并切到微信输入法；若仍无回执，请导出诊断日志。"];
        }
    });
    return YES;
}

- (BOOL)save:(NSDictionary *)next {
    BOOL success = [self persist:next requestReload:[next[WTAutoReload] boolValue]];
    if (success) [self reloadControls];
    return success;
}

- (void)toggleIdle:(UISwitch *)sender {
    NSMutableDictionary *regions = [self.values[WTSkinRegions] mutableCopy] ?: [NSMutableDictionary new];
    NSMutableDictionary *toolbar = [regions[@"toolbar"] mutableCopy] ?: [NSMutableDictionary new];
    toolbar[@"idle"] = sender.on ? @YES : nil;
    regions[@"toolbar"] = toolbar.count ? [toolbar copy] : nil;
    [self setValue:[regions copy] forThemeKey:WTSkinRegions];
}

- (void)resetShape:(UIButton *)sender {
    NSString *key = sender.tag == 0 ? WTRadius : WTGap;
    [self setValue:WTDefaults()[key] forThemeKey:key];
}

- (void)setValue:(id)value forThemeKey:(NSString *)key {
    NSMutableDictionary *next = [self.values mutableCopy];
    next[key] = value;
    if ([key isEqualToString:WTFont]) next[WTFontAsset] = @{};
    if (![self save:next]) [self showError:@"主题保存失败" error:nil];
}

- (void)toggle:(UISwitch *)sender {
    [self setValue:@(sender.on) forThemeKey:@[WTEnabled, WTAutoReload, WTExpandClipboard][sender.tag]];
}

- (void)sliderChanged:(UISlider *)sender {
    NSString *key = sender.tag == 0 ? WTRadius : WTGap;
    float value = roundf(sender.value);
    if ([self.values[key] floatValue] != value) {
        self.values[key] = @(value);
    }
    UILabel *number = [sender.superview viewWithTag:112];
    number.text = [NSString stringWithFormat:@"%.0f pt", value];
    sender.accessibilityValue = number.text;
    if (!sender.tracking) [self sliderFinished:sender];
}

- (void)cancelShape:(UISlider *)sender {
    NSString *key = sender.tag == 0 ? WTRadius : WTGap;
    self.values[key] = self.savedValues[key] ?: WTDefaults()[key];
    [self reloadControls];
}

- (void)sliderFinished:(UISlider *)sender {
    NSString *key = sender.tag == 0 ? WTRadius : WTGap;
    NSNumber *finished = @(roundf(sender.value));
    if (![self.savedValues[key] isEqual:finished]) [self setValue:finished forThemeKey:key];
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
    if (WTStoreAvailable() && ![self persist:self.values requestReload:YES]) return;
    [self.settingsNavigation hideKeyboardPreview];
    WTLog(@"试打框请求重新唤起键盘");
    __weak WTSettingsController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        WTSettingsController *controller = weakSelf;
        if (!controller.viewIfLoaded.window || controller.navigationController.topViewController != controller)
            return;
        BOOL focused = [controller.settingsNavigation showKeyboardPreview];
        WTLog(@"试打框已获得焦点=%d", focused);
    });
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    WTSettingsRoute route = WTMenuRoute(path);
    if (route == WTMenuLog) {
        [self.settingsNavigation hideKeyboardPreview];
        [self.navigationController pushViewController:WTDiagnosticsController() animated:YES];
        return;
    }
    if (route == WTMenuReopen) {
        [self reopenKeyboard];
        return;
    }
    if (route == WTMenuSkin) {
        __weak WTSettingsController *owner = self;
        UIViewController *library = WTSkinLibraryController(^BOOL(NSDictionary *values) {
            WTSettingsController *controller = owner;
            // A missing file is only a valid baseline on a fresh installation.
            if (!controller || (controller.savedValues[WTRevision] && !values[WTRevision])) return NO;
            if (![controller persist:values requestReload:YES]) return NO;
            [controller reloadControls];
            return YES;
        });
        [self.navigationController pushViewController:library animated:YES];
        return;
    }
    if (!WTStoreAvailable()) return;
    __weak WTSettingsController *weakSelf = self;
    BOOL (^save)(NSDictionary *) = ^BOOL(NSDictionary *values) { return [weakSelf save:values]; };
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:path];
    UIViewController *detail = nil;
    if (route == WTMenuBackup) {
        detail = WTBackupController(self.values, save);
    } else if (route == WTMenuReset) {
        NSMutableDictionary *defaults = [WTDefaults() mutableCopy];
        defaults[@"favoriteColors"] = self.values[@"favoriteColors"] ?: @[];
        defaults[@"colorHistory"] = self.values[@"colorHistory"] ?: @{};
        defaults[WTFontLibrary] = WTAssetLibrary(self.values, WTAssetFont);
        defaults[WTAudioLibrary] = WTAssetLibrary(self.values, WTAssetAudio);
        if (![self save:defaults]) [self showError:@"恢复失败" error:nil];
    } else switch (route) {
        case WTMenuReload: [self persist:self.values requestReload:YES]; break;
        case WTMenuPalette: [self choosePreset:WTPalette from:cell]; break;
        case WTMenuColors: detail = WTDetailsController(@"colors", self.values, save); break;
        case WTMenuFunctionColors: detail = WTElementSettingsController(@"keys", self.values, save); break;
        case WTMenuFavorites: detail = WTColorController(@"颜色收藏", nil, nil, self.values, save); break;
        case WTMenuLayout: detail = [WTKeyLayoutPage new]; break;
        case WTMenuReturn: detail = WTContentSettingsController(@"return", self.values, save); break;
        case WTMenuSpace: detail = WTContentSettingsController(@"space", self.values, save); break;
        case WTMenuToolbar: detail = WTElementSettingsController(@"toolbar", self.values, save); break;
        case WTMenuCandidate: detail = WTElementSettingsController(@"candidate", self.values, save); break;
        case WTMenuFont: detail = WTAssetSettingsController(WTAssetFont, self.values, save); break;
        case WTMenuGlyphs: detail = WTContentSettingsController(@"glyphs", self.values, save); break;
        case WTMenuIcons: detail = WTDetailsController(@"keys", self.values, save); break;
        case WTMenuAudio: detail = WTAssetSettingsController(WTAssetAudio, self.values, save); break;
        case WTMenuSystemGap: detail = WTTopGapSettingsController(self.values, save); break;
        default: break;
    }
    if (detail) [self.navigationController pushViewController:detail animated:YES];
}

@end

UINavigationController *WTCreatePluginSettingsNavigation(void) {
    return [[WTSettingsNavigationController alloc] initWithRootViewController:[WTSettingsController new]];
}
