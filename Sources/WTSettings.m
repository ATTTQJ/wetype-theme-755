#import "WTTheme.h"
#import <math.h>
#import <notify.h>
#import <objc/runtime.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface WTSettingsController : UITableViewController <UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate, UITextFieldDelegate>
@property(nonatomic, strong) NSMutableDictionary *values;
@property(nonatomic, weak) UIButton *entryButton;
@property(nonatomic, strong) UITextField *previewField;
@property(nonatomic, weak) UIDocumentPickerViewController *audioPicker;
@property(nonatomic, weak) UIDocumentPickerViewController *returnPicker;
@property(nonatomic, strong) UILabel *reloadStatus;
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

- (void)dealloc {
    if (_acknowledgementToken != NOTIFY_TOKEN_INVALID) notify_cancel(_acknowledgementToken);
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
    return [@[@1, @2, @9, @4, @1][section] integerValue];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"键盘预览", @"形状", @"外观", @"生效方式", @"恢复默认"][section];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 2 && !WTStoreAvailable()) return @"当前签名缺少可用的主题共享容器。";
    if (section == 1) return @"间距调整键帽的可见边缘。";
    if (section == 3) return @"重新唤起会关闭并打开试打键盘。要让主程序和键盘扩展都从头启动，请重启 iPhone。";
    return nil;
}

- (NSArray<NSString *> *)optionsForKey:(NSString *)key {
    if ([key isEqualToString:WTPalette]) return @[@"石墨", @"雾蓝", @"松绿", @"输入法默认", @"雾面蓝灰"];
    if ([key isEqualToString:WTFont]) return @[@"输入法默认", @"系统中等", @"系统圆体"];
    return @[@"原有图标", @"系统符号"];
}

- (UITableViewCell *)previewCell {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if (!self.previewField) {
        self.previewField = [UITextField new];
        self.previewField.placeholder = @"点此试用真实键盘";
        self.previewField.borderStyle = UITextBorderStyleRoundedRect;
        self.previewField.returnKeyType = UIReturnKeyDefault;
        self.previewField.delegate = self;
        self.previewField.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        self.previewField.adjustsFontForContentSizeCategory = YES;
        self.reloadStatus = [UILabel new];
        self.reloadStatus.numberOfLines = 0;
        self.reloadStatus.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        self.reloadStatus.adjustsFontForContentSizeCategory = YES;
        self.reloadStatus.textColor = UIColor.secondaryLabelColor;
        self.reloadStatus.text = @"使用地球键选中微信输入法，可在试打时调整外观。";
    }
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.previewField, self.reloadStatus]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:stack];
    UILayoutGuide *margins = cell.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:margins.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:margins.bottomAnchor],
        [self.previewField.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
    return cell;
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [field resignFirstResponder];
    return YES;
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
        cell.textLabel.text = @[@"启用主题", @"配色预设", @"自定义配色", @"字体", @"图标预设", @"自定义图标", @"按键音", @"回车键", @"分项外观"][path.row];
        if (path.row == 0) {
            cell.accessoryView = [self switchForKey:WTEnabled title:cell.textLabel.text];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            if (path.row == 1) cell.detailTextLabel.text = [self optionsForKey:WTPalette][[self.values[WTPalette] integerValue]];
            if (path.row == 3) cell.detailTextLabel.text = self.values[WTFontAsset][@"name"] ?:
                [self optionsForKey:WTFont][[self.values[WTFont] integerValue]];
            if (path.row == 4) cell.detailTextLabel.text = [self optionsForKey:WTIcons][[self.values[WTIcons] integerValue]];
            if (path.row == 6) cell.detailTextLabel.text = self.values[WTAudioAsset][@"name"] ?: @"输入法原声";
            if (path.row == 7) {
                NSInteger mode = [self.values[WTReturnMode] integerValue];
                cell.detailTextLabel.text = mode == WTReturnCustomText ? self.values[WTReturnText] :
                    mode == WTReturnCustomImage ? @"自定义图标" : @"输入法默认";
            }
        }
    } else if (path.section == 1) {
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
        label.text = title;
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
    } else if (path.section == 3) {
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

- (void)reloadControls {
    NSIndexSet *sections = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(1, 4)];
    [self.tableView reloadSections:sections withRowAnimation:UITableViewRowAnimationNone];
}

- (void)stopWaiting {
    if (self.acknowledgementToken != NOTIFY_TOKEN_INVALID) {
        notify_cancel(self.acknowledgementToken);
        self.acknowledgementToken = NOTIFY_TOKEN_INVALID;
    }
    self.waitingRevision = nil;
}

- (void)watchRevision:(NSString *)revision {
    self.waitingRevision = revision;
    __weak WTSettingsController *weakSelf = self;
    int token = NOTIFY_TOKEN_INVALID;
    uint32_t result = notify_register_dispatch(WTAcknowledgementName(revision).UTF8String, &token,
        dispatch_get_main_queue(), ^(__unused int deliveredToken) {
            WTSettingsController *owner = weakSelf;
            if (![owner.waitingRevision isEqual:revision]) return;
            owner.reloadStatus.text = [owner.values[WTEnabled] boolValue] ?
                @"微信键盘已读取本次设置并刷新键帽。" : @"微信键盘已读取设置，主题已关闭。";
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
        self.reloadStatus.text = error.localizedDescription;
        [self reloadControls];
        return NO;
    }
    self.values = snapshot;
    WTLog(@"saved revision=%@ live=%d enabled=%@ radius=%@ gap=%@",
          revision, request, snapshot[WTEnabled], snapshot[WTRadius], snapshot[WTGap]);
    if (!request) {
        self.reloadStatus.text = @"已保存，可点「立即重载键盘」应用。";
        return YES;
    }
    self.reloadStatus.text = @"已保存，等待微信键盘刷新。";
    WTLog(@"reload sent status=%u revision=%@", WTRequestReload(), revision);
    __weak WTSettingsController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if ([weakSelf.waitingRevision isEqual:revision])
            WTLog(@"reload retried status=%u revision=%@", WTRequestReload(), revision);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if ([weakSelf.waitingRevision isEqual:revision]) {
            WTLog(@"no acknowledgement yet revision=%@", revision);
            weakSelf.reloadStatus.text = @"尚无键盘回执。点上方试打框并切到微信输入法；若仍无回执，请在「诊断日志」中导出记录。";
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

- (void)pickFont {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
                                               initForOpeningContentTypes:@[UTTypeFont] asCopy:YES];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)showClickSoundOptionsFrom:(UITableViewCell *)cell {
    UIAlertController *options = [UIAlertController alertControllerWithTitle:@"按键音"
        message:@"使用键盘时，请打开微信输入法的按键音和 iOS 的「允许完全访问」。"
        preferredStyle:UIAlertControllerStyleActionSheet];
    [options addAction:[UIAlertAction actionWithTitle:@"从文件导入" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
                initForOpeningContentTypes:@[UTTypeAudio] asCopy:YES];
            picker.delegate = self;
            self.audioPicker = picker;
            [self presentViewController:picker animated:YES completion:nil];
        }]];
    NSDictionary *asset = self.values[WTAudioAsset];
    if (asset.count) {
        [options addAction:[UIAlertAction actionWithTitle:@"试听当前音效" style:UIAlertActionStyleDefault
            handler:^(__unused UIAlertAction *action) {
                if (!WTPreviewClickSound(asset)) [self showError:@"音效播放失败" error:nil];
            }]];
        [options addAction:[UIAlertAction actionWithTitle:@"恢复输入法原声" style:UIAlertActionStyleDefault
            handler:^(__unused UIAlertAction *action) {
                NSMutableDictionary *next = [self.values mutableCopy];
                next[WTAudioAsset] = @{};
                if ([self save:next]) WTPrepareClickSound(nil);
                else [self showError:@"音效保存失败" error:nil];
            }]];
    }
    [options addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    options.popoverPresentationController.sourceView = cell;
    options.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:options animated:YES completion:nil];
}

- (void)editReturnText {
    UIAlertController *editor = [UIAlertController alertControllerWithTitle:@"自定义回车键文字"
        message:nil preferredStyle:UIAlertControllerStyleAlert];
    [editor addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = self.values[WTReturnText];
        field.placeholder = @"例如 Return ↵";
        field.accessibilityLabel = @"回车键文字";
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [editor addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakEditor = editor;
    [editor addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            NSString *text = [weakEditor.textFields.firstObject.text
                stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (!text.length || text.length > 64 ||
                [text rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound) {
                UIAlertController *notice = [UIAlertController alertControllerWithTitle:@"请输入简短的单行文字"
                    message:nil preferredStyle:UIAlertControllerStyleAlert];
                [notice addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
                [self presentViewController:notice animated:YES completion:nil];
                return;
            }
            NSMutableDictionary *next = [self.values mutableCopy];
            next[WTReturnMode] = @(WTReturnCustomText);
            next[WTReturnText] = text;
            if (![self save:next]) [self showError:@"回车键设置保存失败" error:nil];
        }]];
    [self presentViewController:editor animated:YES completion:nil];
}

- (void)showReturnOptionsFrom:(UITableViewCell *)cell {
    UIAlertController *options = [UIAlertController alertControllerWithTitle:@"回车键"
        message:@"适用于换行和完成键。" preferredStyle:UIAlertControllerStyleActionSheet];
    [options addAction:[UIAlertAction actionWithTitle:@"输入法默认" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) { [self setValue:@(WTReturnOriginal) forThemeKey:WTReturnMode]; }]];
    [options addAction:[UIAlertAction actionWithTitle:@"自定义文字" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) { [self editReturnText]; }]];
    if (self.values[WTIconAssets][@"return"]) {
        [options addAction:[UIAlertAction actionWithTitle:@"使用已导入图标" style:UIAlertActionStyleDefault
            handler:^(__unused UIAlertAction *action) {
                [self setValue:@(WTReturnCustomImage) forThemeKey:WTReturnMode];
            }]];
    }
    [options addAction:[UIAlertAction actionWithTitle:@"导入图标" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
                initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
            picker.delegate = self;
            self.returnPicker = picker;
            [self presentViewController:picker animated:YES completion:nil];
        }]];
    [options addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    options.popoverPresentationController.sourceView = cell;
    options.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:options animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count != 1) return;
    BOOL isSound = picker == self.audioPicker;
    BOOL isReturn = picker == self.returnPicker;
    WTAssetKind kind = isSound ? WTAssetAudio : isReturn ? WTAssetIcon : WTAssetFont;
    NSString *name = isSound ? @"音效" : isReturn ? @"回车键图标" : @"字体";
    NSError *error = nil;
    NSDictionary *asset = WTImportThemeAsset(urls.firstObject, kind, &error);
    if (!asset) {
        [self showError:[name stringByAppendingString:@"导入失败"] error:error];
        return;
    }
    NSMutableDictionary *next = [self.values mutableCopy];
    if (isReturn) {
        NSMutableDictionary *icons = [next[WTIconAssets] mutableCopy];
        icons[@"return"] = asset;
        next[WTIconAssets] = icons;
        next[WTReturnMode] = @(WTReturnCustomImage);
    } else {
        next[isSound ? WTAudioAsset : WTFontAsset] = asset;
    }
    if (![self save:next]) [self showError:[name stringByAppendingString:@"保存失败"] error:nil];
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
    if ([key isEqualToString:WTFont]) {
        [picker addAction:[UIAlertAction actionWithTitle:@"从文件导入 TTF / OTF" style:UIAlertActionStyleDefault
              handler:^(__unused UIAlertAction *action) { [self pickFont]; }]];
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
    [self.view endEditing:YES];
    WTLog(@"reopen requested in preview");
    [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]
                          atScrollPosition:UITableViewScrollPositionTop animated:NO];
    [self.tableView layoutIfNeeded];
    __weak WTSettingsController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        WTSettingsController *controller = weakSelf;
        if (!controller.viewIfLoaded.window || controller.navigationController.topViewController != controller)
            return;
        BOOL focused = [controller.previewField becomeFirstResponder];
        WTLog(@"reopen preview focused=%d", focused);
    });
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 3 && path.row == 3) {
        [self.view endEditing:YES];
        [self.navigationController pushViewController:WTDiagnosticsController() animated:YES];
        return;
    }
    if (path.section == 3 && path.row == 2) {
        [self reopenKeyboard];
        return;
    }
    if (!WTStoreAvailable()) return;
    if (path.section == 4) {
        if (![self save:WTDefaults()]) [self showError:@"恢复失败" error:nil];
    } else if (path.section == 3 && path.row == 1) {
        [self persist:self.values requestReload:YES];
        [tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]
                         atScrollPosition:UITableViewScrollPositionTop animated:YES];
    } else if (path.section == 2) {
        if (path.row == 8) {
            __weak WTSettingsController *weakSelf = self;
            [self.navigationController pushViewController:WTElementSettingsController(self.values,
                ^BOOL(NSDictionary *values) { return [weakSelf save:values]; }) animated:YES];
        } else if (path.row == 7) {
            [self showReturnOptionsFrom:[tableView cellForRowAtIndexPath:path]];
        } else if (path.row == 6) {
            [self showClickSoundOptionsFrom:[tableView cellForRowAtIndexPath:path]];
        } else if (path.row == 2 || path.row == 5) {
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
