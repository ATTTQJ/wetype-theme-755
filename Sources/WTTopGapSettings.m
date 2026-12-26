#import "WTTopGapSettings.h"
#import "WTTheme.h"
#import "WTTopGapPolicy.h"
#import <math.h>
#import <string.h>

@interface WTTopGapController : UITableViewController
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *);
@end

@implementation WTTopGapController

- (NSNumber *)legacyLimit {
    id value = self.values[WTSkinRegions][@"panel"][@"extraTopBandLimit"];
    return WTValidTopGapLimit(value) ? value : nil;
}

- (NSNumber *)heightValue {
    id n=self.values[WTSkinRegions][@"panel"][@"extraTopBandHeight"];
    return [n isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)n)!=CFBooleanGetTypeID() &&
        [n doubleValue]>=0 && [n doubleValue]<=48 ? n : nil;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"键盘额头";
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 52;
}

- (NSString *)display:(NSNumber *)number {
    return [NSString stringWithFormat:@"%.1f pt", number.doubleValue];
}

- (void)alert:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)commitHeight:(NSNumber *)limit {
    if (limit && !(limit.doubleValue>=0 && limit.doubleValue<=48)) return;
    // This screen changes only one global option. Preserve changes made elsewhere
    // (for example the live keyboard layout editor) after this page was opened.
    NSString *readStatus = nil;
    NSDictionary *current = WTReadSettingsWithStatus(&readStatus);
    if ([readStatus isEqual:@"ok"]) self.values = current;
    else if (![readStatus isEqual:@"read_failed NSCocoaErrorDomain:260"] || self.values[WTRevision]) {
        [self alert:@"暂时无法读取当前配置" message:@"为避免覆盖其它尚未同步的设置，请返回重试。"];
        [self.tableView reloadData];
        return;
    }
    NSNumber *old = self.heightValue;
    if (!self.legacyLimit && ((!old && !limit) || [old isEqual:limit])) {
        [self.tableView reloadData];
        return;
    }
    NSMutableDictionary *next = [self.values mutableCopy];
    NSMutableDictionary *regions = [next[WTSkinRegions] mutableCopy] ?: [NSMutableDictionary new];
    NSMutableDictionary *panel = [regions[@"panel"] mutableCopy] ?: [NSMutableDictionary new];
    panel[@"extraTopBandLimit"] = nil; // selecting a new mode explicitly retires the legacy cap
    panel[@"extraTopBandHeight"] = limit;
    regions[@"panel"] = panel.count ? [panel copy] : nil;
    next[WTSkinRegions] = [regions copy];
    if (self.save && self.save([next copy])) self.values = [next copy];
    else {
        NSString *status;
        NSDictionary *disk = WTReadSettingsWithStatus(&status);
        if ([status isEqual:@"ok"]) self.values = disk;
        [self alert:@"无法保存额头设置" message:@"当前配置未更改，请重试。"];
    }
    [self.tableView reloadData];
}

- (void)slide:(UISlider *)sender {
    // A continuous slider remains responsive; do not reflow the real keyboard while dragging.
    sender.value = round(sender.value * 10) / 10;
    NSNumber *number = @(round((double)sender.value * 10) / 10);
    sender.accessibilityValue = [self display:number];
    if (!sender.tracking) { [self commitHeight:number]; return; }
    UITableViewCell *numberCell = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:1]];
    numberCell.detailTextLabel.text = [self display:number];
}

- (void)finish:(UISlider *)sender {
    [self commitHeight:@(round((double)sender.value * 10) / 10)];
}

- (void)cancelSlider:(__unused UISlider *)sender {
    [self.tableView reloadData];
}

- (void)editNumber {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"扩展顶部留白"
        message:@"输入 0–48 pt，最多一位小数。0 不会隐藏候选栏。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = [NSString stringWithFormat:@"%.1f", self.heightValue.doubleValue];
        field.keyboardType = UIKeyboardTypeDecimalPad;
        field.accessibilityLabel = @"扩展顶部留白";
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert = alert;
    __weak WTTopGapController *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        WTTopGapController *owner = weakSelf;
        NSString *text = [weakAlert.textFields.firstObject.text ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        // Accept the decimal-pad's localized separator as well as the ordinary dot.
        NSString *separator = NSLocale.currentLocale.decimalSeparator ?: @".";
        if (![separator isEqual:@"."]) text = [text stringByReplacingOccurrencesOfString:separator withString:@"."];
        double number = 0;
        // NSString may contain NUL despite keyboard restrictions. Reject before UTF8String parsing.
        const char *utf8 = text.UTF8String;
        BOOL clean = utf8 && strlen(utf8) == [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if (clean && WTParseTopGapValue(utf8,48,&number))
            [owner commitHeight:@(number)];
        else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (owner.viewIfLoaded.window) [owner alert:@"数值无效" message:@"请输入 0–48 之间的数值，例如 8.5（最多一位小数）。"];
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView { return self.heightValue ? 2 : 1; }

- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(__unused NSInteger)section { return 2; }

- (NSString *)tableView:(__unused UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"扩展顶部留白模式" : @"指定高度";
}
- (NSString *)tableView:(__unused UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section==0 && self.legacyLimit) return [NSString stringWithFormat:@"当前沿用旧版 %.1f pt 上限（只减不增）。选择“指定高度”才会切换为可增减的顶部留白。",self.legacyLimit.doubleValue];
    return section==0 ? @"调整键盘扩展内部、候选或工具栏上方的留白。未设置时跟随原生；此项独立于皮肤。" :
        @"0–48 pt，默认跟随原生。0 不隐藏候选或工具栏，不压缩按键，也不能修改系统外框。仅适配 iPhone 微信输入法 4.0.4（759）常规布局；宿主拒绝增高时仅使用获准的空间。未开启实时应用时，收起并重新唤起键盘。";
}

- (UITableViewCell *)tableView:(__unused UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    if (path.section == 0) {
        BOOL custom = path.row == 1;
        cell.textLabel.text = custom ? @"指定高度" : @"跟随原生";
        cell.accessoryType = (!self.legacyLimit && ((self.heightValue != nil) == custom)) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    } else if (path.row == 0) {
        UISlider *slider = [UISlider new];
        slider.minimumValue=0; slider.maximumValue=48; slider.value=self.heightValue.floatValue;
        slider.accessibilityLabel = @"扩展顶部留白";
        slider.accessibilityValue = [self display:self.heightValue];
        slider.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:slider];
        UILayoutGuide *margins=cell.contentView.layoutMarginsGuide;
        [NSLayoutConstraint activateConstraints:@[
            [slider.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
            [slider.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
            [slider.topAnchor constraintEqualToAnchor:margins.topAnchor],
            [slider.bottomAnchor constraintEqualToAnchor:margins.bottomAnchor],
            [slider.heightAnchor constraintGreaterThanOrEqualToConstant:32]
        ]];
        [slider addTarget:self action:@selector(slide:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(finish:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
        [slider addTarget:self action:@selector(cancelSlider:) forControlEvents:UIControlEventTouchCancel];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        cell.textLabel.text = @"直接输入高度";
        cell.detailTextLabel.text = [self display:self.heightValue];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 0) {
        if (path.row == 0 && (self.heightValue || self.legacyLimit)) [self commitHeight:nil];
        else if (path.row == 1 && !self.heightValue) [self commitHeight:self.legacyLimit ?: @12];
    } else if (path.row == 1) [self editNumber];
}
@end

UIViewController *WTTopGapSettingsController(NSDictionary *values, BOOL (^save)(NSDictionary *)) {
    WTTopGapController *page = [[WTTopGapController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.values = WTValidatedSettings(values);
    page.save = save;
    return page;
}
