#import "WTTheme.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static void WTInputAlert(UIViewController *host, NSString *title, NSString *message,
                         NSString *current, UIKeyboardType input, void (^save)(NSString *text),
                         void (^reset)(void)) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = current;
        field.keyboardType = input;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    if (reset) [alert addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) { reset(); }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) { save(weakAlert.textFields.firstObject.text); }]];
    [host presentViewController:alert animated:YES completion:nil];
}

static void WTAlert(UIViewController *host, NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [host presentViewController:alert animated:YES completion:nil];
}

void WTEditMetric(UIViewController *host, NSString *title, NSString *metric, NSNumber *current,
                  void (^save)(NSNumber *value)) {
    NSRange limits = WTMetricLimits(metric);
    NSString *message = [NSString stringWithFormat:@"%lu–%lu pt", (unsigned long)limits.location,
                         (unsigned long)NSMaxRange(limits)];
    __weak UIViewController *weakHost = host;
    WTInputAlert(host, title, message, current.stringValue, UIKeyboardTypeNumberPad, ^(NSString *text) {
        NSInteger value = 0;
        NSScanner *scanner = [NSScanner scannerWithString:text ?: @""];
        if ([scanner scanInteger:&value] && scanner.isAtEnd &&
            value >= (NSInteger)limits.location && value <= (NSInteger)NSMaxRange(limits)) save(@(value));
        else WTAlert(weakHost, @"数值超出范围", message);
    }, ^{ save(nil); });
}

@interface WTContentController : UITableViewController <UIDocumentPickerDelegate>
@property(nonatomic, copy) NSString *page;
@property(nonatomic, copy) NSString *state;
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *);
@end

@implementation WTContentController

- (NSDictionary *)preferences {
    if (self.state) return WTReturnPreferences(self.values, self.state);
    return self.values[WTLogoKey];
}

- (NSArray<NSString *> *)rows {
    if ([self.page isEqual:@"logo"]) return @[@"显示方式", @"文字内容", @"图标来源", @"图标大小", @"文字大小"];
    if ([self.page isEqual:@"glyphs"]) return @[@"字母键字号", @"数字和符号字号", @"上标字号"];
    return @[@"显示方式", @"文字内容", @"导入图标", @"字体", @"文字大小", @"图标大小"];
}

- (NSArray<NSString *> *)fontNames { return @[@"跟随键盘字体", @"输入法原字体", @"系统中等", @"系统圆体"]; }
- (NSArray<NSString *> *)returnModes { return @[@"输入法默认", @"自定义文字", @"自定义图标"]; }
- (NSArray<NSString *> *)logoModes { return @[@"图标", @"纯文字", @"图标加文字", @"隐藏"]; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [self.page isEqual:@"return"] && !self.state ? WTReturnStates().count : self.rows.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if ([self.page isEqual:@"logo"]) return @"图标可在「分项外观 → 工具栏底板 → Logo」改色。图标加文字时，文字排在图标下方。";
    return nil;
}

- (NSString *)metricTitle:(NSString *)metric element:(NSString *)element {
    NSNumber *value = WTElementMetric(self.values, element, metric);
    return value ? [NSString stringWithFormat:@"%@ pt", value] : @"默认";
}

- (NSString *)descriptionForRow:(NSInteger)row {
    NSDictionary *prefs = self.preferences;
    NSInteger mode = [prefs[@"mode"] integerValue];
    if ([self.page isEqual:@"glyphs"]) return [self metricTitle:@"textSize"
        element:@[@"glyph.letter", @"glyph.symbol", @"glyph.hint"][row]];
    if ([self.page isEqual:@"logo"]) {
        if (row == 0) return self.logoModes[MIN(3, MAX(0, mode))];
        if (row == 1) return prefs[@"text"];
        if (row == 2) return self.values[WTIconAssets][@"brand"][@"name"] ?: @"原 Logo";
        return [self metricTitle:row == 3 ? @"iconSize" : @"textSize" element:@"brand"];
    }
    if (row == 0) return self.returnModes[MIN(2, MAX(0, mode))];
    if (row == 1) return prefs[@"text"];
    if (row == 2) {
        NSString *slot = WTReturnIconSlot(self.values, self.state);
        return self.values[WTIconAssets][slot][@"name"] ?: @"未导入";
    }
    if (row == 3) return self.fontNames[MIN(3, MAX(0, [prefs[@"font"] integerValue]))];
    return [self metricTitle:row == 4 ? @"textSize" : @"iconSize" element:[@"return." stringByAppendingString:self.state]];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    if ([self.page isEqual:@"return"] && !self.state) {
        NSArray *action = WTReturnStates()[index.row];
        NSDictionary *prefs = WTReturnPreferences(self.values, action[0]);
        NSInteger mode = [prefs[@"mode"] integerValue];
        cell.textLabel.text = action[1];
        cell.detailTextLabel.text = mode == WTReturnCustomText ? prefs[@"text"] :
            self.returnModes[MIN(2, MAX(0, mode))];
    } else {
        cell.textLabel.text = self.rows[index.row];
        cell.detailTextLabel.text = [self descriptionForRow:index.row];
    }
    return cell;
}

- (void)apply:(NSDictionary *)next {
    if (self.save(next)) {
        self.values = next;
        [self.tableView reloadData];
    }
}

- (void)putPreferences:(NSDictionary *)prefs into:(NSMutableDictionary *)next {
    if (self.state) {
        NSMutableDictionary *states = [next[WTReturnStatesKey] mutableCopy] ?: [NSMutableDictionary new];
        states[self.state] = prefs;
        next[WTReturnStatesKey] = states;
    } else {
        next[WTLogoKey] = prefs;
    }
}

- (void)editPreference:(NSString *)key value:(id)value {
    NSMutableDictionary *prefs = [self.preferences mutableCopy] ?: [NSMutableDictionary new];
    prefs[key] = value;
    NSMutableDictionary *next = [self.values mutableCopy];
    [self putPreferences:prefs into:next];
    [self apply:next];
}

- (void)choose:(NSArray<NSString *> *)labels title:(NSString *)title source:(UITableViewCell *)cell
         apply:(void (^)(NSInteger index))apply {
    UIAlertController *options = [UIAlertController alertControllerWithTitle:title message:nil
                                                              preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger i = 0; i < (NSInteger)labels.count; i++) {
        [options addAction:[UIAlertAction actionWithTitle:labels[i] style:UIAlertActionStyleDefault
            handler:^(__unused UIAlertAction *action) { apply(i); }]];
    }
    [options addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    options.popoverPresentationController.sourceView = cell;
    options.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:options animated:YES completion:nil];
}

- (void)editTextForMode:(NSInteger)mode {
    WTInputAlert(self, @"文字内容", nil, self.preferences[@"text"], UIKeyboardTypeDefault, ^(NSString *input) {
        NSString *value = [input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!WTValidCaption(value)) {
            WTAlert(self, @"请输入简短的单行文字", nil);
            return;
        }
        NSMutableDictionary *prefs = [self.preferences mutableCopy] ?: [NSMutableDictionary new];
        prefs[@"text"] = value;
        prefs[@"mode"] = @(mode);
        NSMutableDictionary *next = [self.values mutableCopy];
        [self putPreferences:prefs into:next];
        [self apply:next];
    }, nil);
}

- (void)chooseMode:(UITableViewCell *)source {
    BOOL logo = [self.page isEqual:@"logo"];
    NSArray *modes = logo ? self.logoModes : self.returnModes;
    [self choose:modes title:@"显示方式" source:source apply:^(NSInteger index) {
        if ((index == 1 || (logo && index == 2)) && !WTValidCaption(self.preferences[@"text"])) {
            [self editTextForMode:index];
        } else if (!logo && index == WTReturnCustomImage &&
                   !self.values[WTIconAssets][WTReturnIconSlot(self.values, self.state)]) {
            [self importIcon];
        } else {
            [self editPreference:@"mode" value:@(index)];
        }
    }];
}

- (void)importIcon {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)saveIcon:(NSDictionary *)asset {
    NSMutableDictionary *next = [self.values mutableCopy];
    NSMutableDictionary *icons = [next[WTIconAssets] mutableCopy] ?: [NSMutableDictionary new];
    NSMutableDictionary *prefs = [self.preferences mutableCopy] ?: [NSMutableDictionary new];
    NSString *slot = self.state ? [@"return." stringByAppendingString:self.state] : @"brand";
    icons[slot] = asset;
    next[WTIconAssets] = icons;
    if (self.state) prefs[@"mode"] = @(WTReturnCustomImage);
    else if ([prefs[@"mode"] integerValue] == 3) prefs[@"mode"] = @0;
    [self putPreferences:prefs into:next];
    [self apply:next];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count != 1) return;
    NSError *error = nil;
    NSDictionary *asset = WTImportThemeAsset(urls.firstObject, WTAssetIcon, &error);
    if (asset) [self saveIcon:asset];
    else WTAlert(self, @"图标导入失败", error.localizedDescription);
}

- (void)editSize:(NSString *)metric element:(NSString *)element title:(NSString *)title {
    WTEditMetric(self, title, metric, WTElementMetric(self.values, element, metric), ^(NSNumber *value) {
        NSMutableDictionary *next = [self.values mutableCopy];
        NSMutableDictionary *metrics = [next[@"elementMetrics"] mutableCopy] ?: [NSMutableDictionary new];
        metrics[[NSString stringWithFormat:@"%@.%@", element, metric]] = value;
        next[@"elementMetrics"] = metrics;
        [self apply:next];
    });
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index {
    [tableView deselectRowAtIndexPath:index animated:YES];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:index];
    NSInteger row = index.row;
    if ([self.page isEqual:@"return"] && !self.state) {
        NSArray *action = WTReturnStates()[row];
        WTContentController *child = [[WTContentController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        child.title = action[1];
        child.state = action[0];
        child.page = self.page;
        child.values = self.values;
        __weak WTContentController *weakSelf = self;
        child.save = ^BOOL(NSDictionary *next) {
            WTContentController *owner = weakSelf;
            if (!owner || !owner.save(next)) return NO;
            owner.values = next;
            [owner.tableView reloadData];
            return YES;
        };
        [self.navigationController pushViewController:child animated:YES];
        return;
    }
    if ([self.page isEqual:@"glyphs"]) {
        [self editSize:@"textSize" element:@[@"glyph.letter", @"glyph.symbol", @"glyph.hint"][row]
                 title:self.rows[row]];
    } else if (row == 0) {
        [self chooseMode:cell];
    } else if (row == 1) {
        NSInteger mode = [self.preferences[@"mode"] integerValue];
        [self editTextForMode:!self.state && mode == 2 ? 2 : 1];
    } else if (row == 2) {
        if (self.state) [self importIcon];
        else [self choose:@[@"使用原 Logo", @"从文件导入"] title:@"图标来源" source:cell apply:^(NSInteger choice) {
            if (choice == 0) [self saveIcon:nil]; else [self importIcon];
        }];
    } else if (self.state && row == 3) {
        [self choose:self.fontNames title:@"字体" source:cell
               apply:^(NSInteger choice) { [self editPreference:@"font" value:@(choice)]; }];
    } else {
        NSString *element = self.state ? [@"return." stringByAppendingString:self.state] : @"brand";
        [self editSize:row == 4 ? @"textSize" : @"iconSize" element:element title:self.rows[row]];
    }
}
@end

UITableViewController *WTContentSettingsController(NSString *page, NSDictionary *values, BOOL (^save)(NSDictionary *)) {
    WTContentController *controller = [[WTContentController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    controller.page = page;
    controller.title = [page isEqual:@"return"] ? @"回车键" : [page isEqual:@"logo"] ? @"Logo" : @"键帽字号";
    controller.values = values;
    controller.save = save;
    return controller;
}
