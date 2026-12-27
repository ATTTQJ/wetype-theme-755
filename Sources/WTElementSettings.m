#import "WTEditableSettings.h"

@interface WTElementController : UITableViewController
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *);
@property(nonatomic, copy) NSString *element;
@property(nonatomic, copy) NSString *category;
@property(nonatomic, copy) NSArray<NSArray<NSString *> *> *options;
@end

@implementation WTElementController

- (BOOL)isToolbar { return [self.category isEqual:@"toolbar"]; }
- (BOOL)isCandidate { return [self.category isEqual:@"candidate"]; }
- (BOOL)isCandidateBar { return [self.element isEqual:@"candidateBar"]; }

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (!self.element) {
        if (self.isToolbar) {
            NSArray *fixed = @[@[@"toolbarVisible", @"显示工具栏底板"], @[@"brand", @"Logo"], @[@"toolbarAll", @"全部工具底板"],
                               @[@"voice", @"语音"], @[@"clipboard", @"剪贴板"]];
            self.options = [fixed arrayByAddingObjectsFromArray:WTObservedToolbarTools()];
        } else if (self.isCandidate) {
            self.options = @[@[@"candidateBar", @"候选栏与文字"], @[@"candidateFocus", @"选中候选框"],
                             @[@"candidateExpand", @"展开箭头"], @[@"idleTools", @"空闲候选栏快捷键"]];
        } else {
            self.options = @[@[@"shift", @"大小写"], @[@"numbers", @"数字与符号入口"], @[@"emoji", @"表情"],
                             @[@"comma", @"逗号"], @[@"at", @"@"], @[@"language", @"中英切换"],
                             @[@"delete", @"删除"], @[@"return", @"回车与换行"], @[@"switch", @"键盘内切换"],
                             @[@"symbols", @"符号入口"], @[@"back", @"返回"], @[@"letters", @"返回字母"],
                             @[@"space", @"空格"]];
        }
    }
    [self.tableView reloadData];
}

- (NSArray<NSArray<NSString *> *> *)colorRows {
    if ([self.category isEqual:@"keys"])
        return @[@[@"fill", @"底色"], @[@"pressed", @"按下底色"], @[@"tint", @"图标与文字"]];
    if ([self.element isEqual:@"candidateFocus"])
        return @[@[@"fill", @"选中框底色"], @[@"tint", @"选中文字"]];
    if (self.isCandidateBar)
        return @[@[@"fill", @"候选栏背景"], @[@"tint", @"候选字颜色"]];
    return @[@[@"fill", @"底板颜色"]];
}

- (NSArray<NSArray<NSString *> *> *)metricRows {
    if (self.isToolbar) {
        NSArray *shape = @[@[@"backgroundWidth", @"底板宽度"], @[@"backgroundHeight", @"底板高度"],
                           @[@"radius", @"底板圆角"]];
        if ([self.element isEqual:@"toolbarAll"] || [self.element isEqual:@"brand"]) return shape;
        return [shape arrayByAddingObject:@[@"icon", @"图标与大小"]];
    }
    if (self.isCandidateBar)
        return @[@[@"visible", @"显示候选栏背景"], @[@"textSize", @"候选字号"], @[@"width", @"背景宽度"],
                 @[@"height", @"背景高度"], @[@"radius", @"背景圆角"]];
    return @[@[@"radius", @"圆角"]];
}

// Mirrors the runtime fallback order. Clearing a conflict is an explicit per-field operation
// on the live appearance; it must never alter the stored draft or unrelated region fields.
- (NSArray<NSString *> *)overrideAt:(NSIndexPath *)path {
    if (!self.element) return nil;
    NSString *region = nil, *field = nil;
    if ([self isMetricSection:path.section]) {
        if (self.isCandidateBar) {
            region = @"candidate";
            field = @{@"textSize":@"size", @"width":@"inset", @"height":@"height", @"radius":@"radius"}[self.metricRows[path.row][0]];
        }
    } else {
        BOOL dark = [self isDarkSection:path.section];
        NSString *role = self.colorRows[path.row][0], *suffix = nil;
        if (self.isCandidateBar) { region = @"candidate"; suffix = [role isEqual:@"fill"] ? @"Fill" : @"Ink"; }
        if ([self.element isEqual:@"candidateFocus"]) { region = @"candidate"; suffix = [role isEqual:@"fill"] ? @"Focus" : @"Accent"; }
        if (suffix) field = [dark ? @"dark" : @"light" stringByAppendingString:suffix];
        if ([self.element isEqual:@"return"] && [role isEqual:@"fill"] && [self.values[WTSkinRegions][@"return"][@"enabled"] boolValue]) {
            region = @"return"; field = @"enabled";
        }
    }
    if (!region || !field || !self.values[WTSkinRegions][region][field]) return nil;
    return @[region, field];
}

- (void)offerLocalSetting:(NSIndexPath *)path override:(NSArray<NSString *> *)source {
    BOOL isReturn = [source[0] isEqual:@"return"];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"此项使用皮肤设置"
        message:isReturn ? @"回车键目前按有无文字变色。改用本机设置将关闭当前键盘的状态变色，不修改皮肤草稿。"
                         : @"此项目前由皮肤覆盖。改用本机设置只会解除这一项覆盖，其他外观和已保存的皮肤草稿不变。"
        preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) owner = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"改用本机设置" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        WTElementController *page = owner;
        NSMutableDictionary *next = [WTReadEditableSettings(NULL) mutableCopy];
        if (!page || !next) { WTEditReadAlert(page); return; }
        NSMutableDictionary *regions = [next[WTSkinRegions] mutableCopy];
        NSMutableDictionary *item = [regions[source[0]] mutableCopy];
        [item removeObjectForKey:source[1]];
        regions[source[0]] = item.count ? [item copy] : nil;
        next[WTSkinRegions] = [regions copy];
        if (![page saveChild:next]) { WTEditReadAlert(page); return; }
        dispatch_async(dispatch_get_main_queue(), ^{ [page openLocalRow:path]; });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    if (!self.element) return 1;
    return [self.category isEqual:@"keys"] ? 2 : 3;
}

- (BOOL)isDarkSection:(NSInteger)section {
    return section == ([self.category isEqual:@"keys"] ? 1 : 2);
}

- (BOOL)isMetricSection:(NSInteger)section {
    return section == 0 && ![self.category isEqual:@"keys"];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!self.element) return self.options.count;
    return [self isMetricSection:section] ? self.metricRows.count : self.colorRows.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (!self.element) return nil;
    if ([self isMetricSection:section]) return self.isCandidateBar ? @"显示、字号与背景" : @"外观";
    return [self isDarkSection:section] ? @"深色配色" : @"浅色配色";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (self.isToolbar && !self.element) return @"在键盘里打开工具栏后，已出现的工具会列在这里。重新打开本页可刷新列表。";
    if (self.isCandidateBar && [self isMetricSection:section]) return @"标有「皮肤覆盖」的项优先使用当前皮肤，点该项可改用本机设置。背景尺寸以键盘预留空间为上限。";
    if ([self.category isEqual:@"keys"] && self.element) return @"功能键配色在「逐键配色」模式生效，同一键的独立颜色优先；回车状态色优先于普通底色。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    BOOL measure = self.element && [self isMetricSection:index.section];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:measure ? UITableViewCellStyleSubtitle :
                             UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    if (!self.element) {
        NSArray *option = self.options[index.row];
        cell.textLabel.text = option[1];
        if ([option[0] isEqual:@"idleTools"]) {
            cell.detailTextLabel.text = [self.values[WTIdleToolsVisible] isEqual:@NO] ? @"已隐藏" :
                WTMetricSummary(self.values, @"idleTools", @"iconSize");
        }
        if ([option[0] isEqual:@"toolbarVisible"]) {
            UISwitch *toggle = [UISwitch new];
            toggle.on = [self.values[WTToolbarBackgroundVisible] boolValue];
            toggle.accessibilityLabel = cell.textLabel.text;
            [toggle addTarget:self action:@selector(toggleToolbar:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
    } else if (measure) {
        NSArray *row = self.metricRows[index.row];
        cell.textLabel.text = row[1];
        if ([row[0] isEqual:@"visible"]) {
            UISwitch *toggle = [UISwitch new];
            toggle.on = [self.values[WTCandidateBackgroundVisible] boolValue];
            toggle.accessibilityLabel = cell.textLabel.text;
            [toggle addTarget:self action:@selector(toggleCandidate:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else if ([row[0] isEqual:@"icon"]) {
            cell.detailTextLabel.text = WTMetricSummary(self.values, self.element, @"iconSize");
        } else {
            cell.detailTextLabel.text = WTMetricSummary(self.values, self.element, row[0]);
        }
    } else {
        NSArray *row = self.colorRows[index.row];
        BOOL dark = [self isDarkSection:index.section];
        UIColor *color = WTElementColor(self.values, dark, self.element, row[0]);
        cell.textLabel.text = row[1];
        if (color) {
            UIView *swatch = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 24, 24)];
            swatch.layer.cornerRadius = 12;
            swatch.layer.borderWidth = 1;
            swatch.layer.borderColor = UIColor.separatorColor.CGColor;
            swatch.backgroundColor = color;
            cell.accessoryView = swatch;
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f%% 不透明度", CGColorGetAlpha(color.CGColor) * 100];
        } else {
            cell.detailTextLabel.text = @"默认";
        }
    }
    if ([self overrideAt:index]) cell.detailTextLabel.text = @"皮肤覆盖 · 点此切换";
    return cell;
}

- (BOOL)saveChild:(NSDictionary *)values {
    if (!self.save(values)) return NO;
    self.values = values;
    [self.tableView reloadData];
    return YES;
}

- (void)updateSwitch:(UISwitch *)toggle key:(NSString *)key {
    NSMutableDictionary *next = [self.values mutableCopy];
    next[key] = @(toggle.on);
    if (self.save(next)) self.values = next;
    else toggle.on = [self.values[key] boolValue];
}

- (void)toggleCandidate:(UISwitch *)toggle {
    [self updateSwitch:toggle key:WTCandidateBackgroundVisible];
}

- (void)toggleToolbar:(UISwitch *)toggle {
    [self updateSwitch:toggle key:WTToolbarBackgroundVisible];
}

- (void)editMetric:(NSString *)metric title:(NSString *)title {
    NSString *key = [NSString stringWithFormat:@"%@.%@", self.element, metric];
    NSNumber *current = WTElementMetric(self.values, self.element, metric);
    BOOL legacyDimension = self.isToolbar && [@[@"backgroundWidth", @"backgroundHeight"] containsObject:metric];
    if (!current && legacyDimension) current = WTElementMetric(self.values, self.element, @"size");
    WTEditMetric(self, title, metric, current, WTDefaultMetric(self.element, metric), ^(NSNumber *value) {
            NSMutableDictionary *next = [self.values mutableCopy];
            NSMutableDictionary *metrics = [next[@"elementMetrics"] mutableCopy] ?: [NSMutableDictionary new];
            if (legacyDimension) {
                NSString *legacy = [self.element stringByAppendingString:@".size"];
                NSNumber *size = metrics[legacy];
                if (size) {
                    for (NSString *dimension in @[@"backgroundWidth", @"backgroundHeight"]) {
                        NSString *dimensionKey = [NSString stringWithFormat:@"%@.%@", self.element, dimension];
                        if (!metrics[dimensionKey]) metrics[dimensionKey] = size;
                    }
                    [metrics removeObjectForKey:legacy];
                }
            }
            metrics[key] = value;
            next[@"elementMetrics"] = metrics;
            [self saveChild:next];
        });
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index {
    [tableView deselectRowAtIndexPath:index animated:YES];
    NSArray *source = [self overrideAt:index];
    if (source) { [self offerLocalSetting:index override:source]; return; }
    [self openLocalRow:index];
}
- (void)openLocalRow:(NSIndexPath *)index {
    __weak WTElementController *weakSelf = self;
    BOOL (^save)(NSDictionary *) = ^BOOL(NSDictionary *values) { return [weakSelf saveChild:values]; };
    UIViewController *detail = nil;
    if (!self.element) {
        NSArray *row = self.options[index.row];
        if ([row[0] isEqual:@"toolbarVisible"]) return;
        if ([row[0] isEqual:@"brand"]) detail = WTContentSettingsController(@"logo", self.values, save);
        else if ([row[0] isEqual:@"candidateExpand"] || [row[0] isEqual:@"idleTools"]) detail = WTDetailsController(row[0], self.values, save);
        else detail = WTElementDetailController(self.category, row[0], row[1], self.values, save);
    } else if ([self isMetricSection:index.section]) {
        NSArray *row = self.metricRows[index.row];
        if ([row[0] isEqual:@"icon"]) detail = WTDetailsController(self.element, self.values, save);
        else if (![row[0] isEqual:@"visible"]) [self editMetric:row[0] title:row[1]];
    } else {
        NSArray *row = self.colorRows[index.row];
        BOOL dark = [self isDarkSection:index.section];
        NSString *key = WTElementColorKey(dark, self.element, row[0]);
        UIColor *color = WTElementColor(self.values, dark, self.element, row[0]);
        detail = WTColorController(row[1], key, color, self.values, save);
    }
    if (detail) [self.navigationController pushViewController:detail animated:YES];
}
@end

UITableViewController *WTElementDetailController(NSString *category, NSString *element, NSString *title,
    NSDictionary *settings, BOOL (^save)(NSDictionary *values)) {
    WTElementController *controller = [[WTElementController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    controller.values = settings;
    controller.save = save;
    controller.category = category;
    controller.element = element;
    controller.title = title;
    return controller;
}

UITableViewController *WTElementSettingsController(NSString *category, NSDictionary *settings, BOOL (^save)(NSDictionary *)) {
    NSString *title = [category isEqual:@"keys"] ? @"功能键配色" : [category isEqual:@"toolbar"] ? @"工具栏与 Logo" : @"候选字与候选栏";
    return WTElementDetailController(category, nil, title, settings, save);
}
