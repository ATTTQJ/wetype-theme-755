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
                  NSNumber *defaultValue, void (^save)(NSNumber *value)) {
    NSInteger minimum = WTMetricMinimum(metric);
    NSInteger maximum = WTMetricMaximum(metric);
    NSString *fallback = defaultValue ? [NSString stringWithFormat:@"默认 %@ pt", defaultValue] : @"默认随键盘布局";
    NSString *message = [NSString stringWithFormat:@"%@ · 范围 %ld 至 %ld pt", fallback, (long)minimum, (long)maximum];
    __weak UIViewController *weakHost = host;
    UIKeyboardType keyboard = minimum < 0 ? UIKeyboardTypeNumbersAndPunctuation : UIKeyboardTypeNumberPad;
    WTInputAlert(host, title, message, (current ?: defaultValue).stringValue, keyboard, ^(NSString *text) {
        NSInteger value = 0;
        NSScanner *scanner = [NSScanner scannerWithString:text ?: @""];
        if ([scanner scanInteger:&value] && scanner.isAtEnd &&
            value >= minimum && value <= maximum) save(@(value));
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

- (BOOL)isSpace { return [self.page isEqual:@"space"]; }
- (BOOL)isLogo { return [self.page isEqual:@"logo"]; }
- (BOOL)isCaption { return self.isLogo || self.isSpace; }

- (NSDictionary *)preferences {
    if (self.state) return WTReturnPreferences(self.values, self.state);
    return self.values[self.isSpace ? WTSpaceKey : WTLogoKey];
}

- (NSString *)captionElement { return self.isSpace ? @"space" : @"brand"; }
- (NSString *)captionIconSlot { return self.isSpace ? @"spaceContent" : @"brand"; }

- (NSArray<NSString *> *)captionMetrics {
    return @[@"iconSize", @"textSize", @"offsetX", @"offsetY", @"gap"];
}

- (BOOL)isCaptionColorSection:(NSInteger)section {
    return (self.isLogo && section >= 2) || (self.isSpace && section >= 1);
}

- (BOOL)isCaptionDarkSection:(NSInteger)section {
    return section == (self.isSpace ? 2 : 3);
}

- (NSArray<NSString *> *)rows {
    if (self.isCaption)
        return @[@"显示方式", @"文字内容", @"文字字体", @"图标来源", @"图标大小", @"文字大小",
                 @"横向位置", @"纵向位置", @"图文间距"];
    if ([self.page isEqual:@"glyphs"]) return @[@"字母键字号", @"数字和符号字号", @"上标字号"];
    return @[@"显示方式", @"文字内容", @"导入图标", @"字体", @"文字大小", @"图标大小"];
}

- (NSArray<NSString *> *)fontNames { return @[@"跟随键盘字体", @"输入法原字体", @"系统中等", @"系统圆体"]; }
- (NSArray<NSString *> *)returnModes { return @[@"输入法默认", @"自定义文字", @"自定义图标"]; }
- (NSArray<NSString *> *)captionModes {
    return self.isSpace ? @[@"输入法默认", @"纯文字", @"图标加文字", @"纯图标"]
                        : @[@"图标", @"纯文字", @"图标加文字", @"隐藏"];
}

- (BOOL)usesLogoText {
    NSInteger mode = [self.preferences[@"mode"] integerValue];
    return self.isLogo && (mode == 1 || mode == 2);
}

- (NSArray<NSArray<NSString *> *> *)logoBackgroundRows {
    return @[@[@"background", @"显示背景框"], @[@"backgroundWidth", @"背景宽度"],
             @[@"backgroundHeight", @"背景高度"], @[@"radius", @"背景圆角"]];
}

- (NSArray<NSArray<NSString *> *> *)logoColorRows {
    if (self.isSpace) return @[@[@"spaceContent", @"tint", @"图标颜色"], @[@"spaceContent", @"textTint", @"文字颜色"]];
    NSMutableArray *rows = [NSMutableArray new];
    if ([self.preferences[@"mode"] integerValue] != 1) [rows addObject:@[@"brand", @"tint", @"图标颜色"]];
    if (self.usesLogoText) {
        [rows addObject:@[@"brand", @"textTint", @"文字颜色"]];
        if ([self.preferences[@"background"] boolValue]) [rows addObject:@[@"logoText", @"fill", @"背景颜色"]];
    }
    return rows;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.isLogo ? 4 : self.isSpace ? 3 : 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if ([self.page isEqual:@"logo"] && section == 1)
        return self.usesLogoText && [self.preferences[@"background"] boolValue] ? self.logoBackgroundRows.count : 1;
    if ([self isCaptionColorSection:section]) return self.logoColorRows.count;
    return [self.page isEqual:@"return"] && !self.state ? WTReturnStates().count : self.rows.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (self.isLogo) return @[@"内容与位置", @"背景", @"浅色配色", @"深色配色"][section];
    if (self.isSpace) return @[@"内容与位置", @"浅色配色", @"深色配色"][section];
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (self.isLogo && section == 0)
        return @"文字会使用 Logo 右边的空位。位置以原按钮为起点，显示范围限于当前工具栏。";
    if (self.isSpace && section == 0) return @"位置以空格键中心为起点，正值向右或向下。";
    return nil;
}

- (NSString *)metricTitle:(NSString *)metric element:(NSString *)element {
    return WTMetricSummary(self.values, element, metric);
}

- (NSString *)descriptionForRow:(NSInteger)row {
    NSDictionary *prefs = self.preferences;
    NSInteger mode = [prefs[@"mode"] integerValue];
    if ([self.page isEqual:@"glyphs"]) return [self metricTitle:@"textSize"
        element:@[@"glyph.letter", @"glyph.symbol", @"glyph.hint"][row]];
    if (self.isCaption) {
        if (row == 0) return self.captionModes[MIN(3, MAX(0, mode))];
        if (row == 1) return prefs[@"text"];
        if (row == 2) {
            if (self.isLogo && WTLogoUsesSystemFont(prefs)) return @"使用系统字体";
            NSString *file = prefs[WTCaptionFontFile];
            if (!file) return @"跟随全局字体";
            for (NSDictionary *asset in WTAssetLibrary(self.values, WTAssetFont)) {
                if (![asset[@"file"] isEqual:file]) continue;
                NSURL *url = WTAssetURL(asset);
                if (url && [NSFileManager.defaultManager isReadableFileAtPath:url.path])
                    return [asset[@"name"] isKindOfClass:NSString.class] ? asset[@"name"] : file;
                break;
            }
            return @"字体不可用 · 跟随全局";
        }
        if (row == 3) return self.values[WTIconAssets][self.captionIconSlot][@"name"] ?: (self.isLogo ? @"原 Logo" : @"未导入");
        return [self metricTitle:self.captionMetrics[row - 4] element:self.captionElement];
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
    if ([self.page isEqual:@"logo"] && index.section == 1) {
        if (!self.usesLogoText) {
            cell.textLabel.text = @"图标底板";
        } else {
            NSArray *row = self.logoBackgroundRows[index.row];
            cell.textLabel.text = row[1];
            if (index.row == 0) {
                UISwitch *toggle = [UISwitch new];
                toggle.on = [self.preferences[@"background"] boolValue];
                toggle.accessibilityLabel = cell.textLabel.text;
                [toggle addTarget:self action:@selector(toggleLogoBackground:) forControlEvents:UIControlEventValueChanged];
                cell.accessoryView = toggle;
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
            } else {
                cell.detailTextLabel.text = WTMetricSummary(self.values, @"logoText", row[0]);
            }
        }
    } else if ([self isCaptionColorSection:index.section]) {
        NSArray *row = self.logoColorRows[index.row];
        cell.textLabel.text = row[2];
        UIColor *color = WTElementColor(self.values, [self isCaptionDarkSection:index.section], row[0], row[1]);
        cell.detailTextLabel.text = color ? [NSString stringWithFormat:@"%.0f%% 不透明度", CGColorGetAlpha(color.CGColor) * 100] : @"默认";
        if (color) {
            UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:18];
            cell.imageView.image = [[UIImage systemImageNamed:@"circle.fill" withConfiguration:config]
                imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
        }
    } else if ([self.page isEqual:@"return"] && !self.state) {
        NSArray *action = WTReturnStates()[index.row];
        NSDictionary *prefs = WTReturnPreferences(self.values, action[0]);
        NSInteger mode = [prefs[@"mode"] integerValue];
        cell.textLabel.text = action[1];
        cell.detailTextLabel.text = mode == WTReturnCustomText ? prefs[@"text"] :
            self.returnModes[MIN(2, MAX(0, mode))];
    } else {
        cell.textLabel.text = self.rows[index.row];
        cell.detailTextLabel.text = [self descriptionForRow:index.row];
        if (self.isCaption && index.row == 1 && cell.detailTextLabel.text.length) {
            NSString *styleKey = self.isSpace ? WTSpaceKey : WTLogoKey;
            cell.detailTextLabel.font = WTThemeCaptionFont(self.values, styleKey, cell.detailTextLabel.font);
        }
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
        next[self.isSpace ? WTSpaceKey : WTLogoKey] = prefs;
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

- (void)chooseCaptionFont:(UITableViewCell *)source {
    NSArray<NSDictionary *> *assets = WTAssetLibrary(self.values, WTAssetFont);
    NSMutableArray<NSString *> *titles = [NSMutableArray arrayWithObject:@"跟随全局字体"];
    BOOL logo = self.isLogo;
    if (logo) [titles addObject:@"使用系统字体"];
    NSInteger firstLocal = (NSInteger)titles.count;
    NSMutableArray<NSString *> *files = [NSMutableArray new];
    for (NSDictionary *asset in assets) {
        NSString *file = WTValidatedCaptionFontFile(asset[@"file"]);
        NSURL *url = file ? WTAssetURL(asset) : nil;
        if (!url || ![NSFileManager.defaultManager isReadableFileAtPath:url.path]) continue;
        [files addObject:file];
        NSString *title = [asset[@"name"] isKindOfClass:NSString.class] ? asset[@"name"] : file;
        [titles addObject:[@"单独使用 · " stringByAppendingString:title]];
    }
    [self choose:titles title:files.count ? @"文字字体" : @"可在字体管理导入独立字体" source:source apply:^(NSInteger choice) {
        NSMutableDictionary *next = [self.values mutableCopy];
        NSMutableDictionary *prefs = [self.preferences mutableCopy] ?: [NSMutableDictionary new];
        BOOL local = choice >= firstLocal;
        prefs[WTCaptionFontFile] = local ? files[choice - firstLocal] : nil;
        if (local) next[WTFontLibrary] = assets;
        [self putPreferences:prefs into:next];
        if (logo) WTSetLogoSystemFont(next, choice == 1);
        [self apply:next];
    }];
}

- (void)chooseMode:(UITableViewCell *)source {
    BOOL caption = self.isCaption;
    NSArray *modes = caption ? self.captionModes : self.returnModes;
    [self choose:modes title:@"显示方式" source:source apply:^(NSInteger index) {
        if ((index == 1 || (caption && index == 2)) && !WTValidCaption(self.preferences[@"text"])) {
            [self editTextForMode:index];
        } else if ((!caption && index == WTReturnCustomImage &&
                    !self.values[WTIconAssets][WTReturnIconSlot(self.values, self.state)]) ||
                   (self.isSpace && index == 3 && !self.values[WTIconAssets][self.captionIconSlot])) {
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
    NSString *slot = self.state ? [@"return." stringByAppendingString:self.state] : self.captionIconSlot;
    icons[slot] = asset;
    next[WTIconAssets] = icons;
    if (self.state) prefs[@"mode"] = @(WTReturnCustomImage);
    else if (self.isSpace) {
        NSInteger mode = [prefs[@"mode"] integerValue];
        if (asset && mode != 2) prefs[@"mode"] = @(mode == 1 ? 2 : 3);
        if (!asset && (mode == 2 || mode == 3)) prefs[@"mode"] = @(mode == 2 ? 1 : 0);
    } else if ([prefs[@"mode"] integerValue] == 3) prefs[@"mode"] = @0;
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

- (void)toggleLogoBackground:(UISwitch *)toggle {
    [self editPreference:@"background" value:@(toggle.on)];
    toggle.on = [self.preferences[@"background"] boolValue];
}

- (BOOL)saveChild:(NSDictionary *)next {
    if (!self.save(next)) return NO;
    self.values = next;
    [self.tableView reloadData];
    return YES;
}

- (void)editSize:(NSString *)metric element:(NSString *)element title:(NSString *)title {
    WTEditMetric(self, title, metric, WTElementMetric(self.values, element, metric), WTDefaultMetric(element, metric), ^(NSNumber *value) {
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
    if ([self isCaptionColorSection:index.section]) {
        NSArray *option = self.logoColorRows[row];
        BOOL dark = [self isCaptionDarkSection:index.section];
        NSString *key = WTElementColorKey(dark, option[0], option[1]);
        UIColor *color = WTElementColor(self.values, dark, option[0], option[1]);
        __weak WTContentController *weakSelf = self;
        [self.navigationController pushViewController:WTColorController(option[2], key, color, self.values,
            ^BOOL(NSDictionary *next) { return [weakSelf saveChild:next]; }) animated:YES];
        return;
    }
    if ([self.page isEqual:@"logo"] && index.section == 1) {
        if (!self.usesLogoText) {
            __weak WTContentController *weakSelf = self;
            [self.navigationController pushViewController:WTElementDetailController(@"toolbar", @"brand", @"图标底板", self.values,
                ^BOOL(NSDictionary *next) { return [weakSelf saveChild:next]; }) animated:YES];
        } else if (row > 0) {
            NSArray *option = self.logoBackgroundRows[row];
            [self editSize:option[0] element:@"logoText" title:option[1]];
        }
        return;
    }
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
        [self editTextForMode:self.isCaption && mode == 2 ? 2 : 1];
    } else if (self.isCaption && row == 2) {
        [self chooseCaptionFont:cell];
    } else if (row == (self.isCaption ? 3 : 2)) {
        if (self.state) [self importIcon];
        else [self choose:@[self.isSpace ? @"移除自定义图标" : @"使用原 Logo", @"从文件导入"]
                    title:@"图标来源" source:cell apply:^(NSInteger choice) {
            if (choice == 0) [self saveIcon:nil]; else [self importIcon];
        }];
    } else if (self.isCaption) {
        [self editSize:self.captionMetrics[row - 4] element:self.captionElement title:self.rows[row]];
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
    controller.title = @{@"return":@"回车键", @"logo":@"Logo", @"space":@"空格键内容", @"glyphs":@"键帽字号"}[page];
    controller.values = values;
    controller.save = save;
    return controller;
}
