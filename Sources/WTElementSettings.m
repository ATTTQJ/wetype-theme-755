#import "WTTheme.h"

@interface WTElementController : UITableViewController <UIColorPickerViewControllerDelegate>
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *);
@property(nonatomic, copy) NSString *element;
@property(nonatomic) NSInteger group;
@property(nonatomic, copy) NSString *colorKey;
@end

@implementation WTElementController

- (NSArray<NSArray<NSString *> *> *)elements:(NSInteger)section {
    switch (section) {
        case 0: return @[@[@"shift", @"大小写"], @[@"numbers", @"数字与符号入口"], @[@"emoji", @"表情"],
                         @[@"comma", @"逗号"], @[@"at", @"@"], @[@"language", @"中英切换"],
                         @[@"delete", @"删除"], @[@"return", @"回车与换行"], @[@"switch", @"键盘内切换"],
                         @[@"symbols", @"符号入口"], @[@"back", @"返回"], @[@"letters", @"返回字母"],
                         @[@"space", @"空格"]];
        case 1: return @[@[@"brand", @"Logo"], @[@"voice", @"语音"], @[@"clipboard", @"剪贴板"]];
        default: return @[@[@"candidateBar", @"候选栏"], @[@"candidateFocus", @"选中候选框"]];
    }
}

- (NSArray<NSArray<NSString *> *> *)colorRows {
    if (self.group == 0)
        return @[@[@"fill", @"底色"], @[@"pressed", @"按下底色"], @[@"tint", @"图标与文字"]];
    if ([self.element isEqual:@"candidateFocus"])
        return @[@[@"fill", @"选中框底色"], @[@"tint", @"选中文字"]];
    if ([self.element isEqual:@"brand"])
        return @[@[@"fill", @"底板颜色"], @[@"tint", @"Logo 图标颜色"]];
    return @[@[@"fill", @"底板颜色"]];
}

- (NSArray<NSArray<NSString *> *> *)metricRows {
    if (self.group == 1) return @[@[@"size", @"底板大小"], @[@"radius", @"底板圆角"]];
    if ([self.element isEqual:@"candidateBar"])
        return @[@[@"visible", @"显示候选栏"], @[@"width", @"宽度"], @[@"height", @"高度"], @[@"radius", @"圆角"]];
    return @[@[@"radius", @"圆角"]];
}

- (BOOL)isCandidateBar {
    return [self.element isEqual:@"candidateBar"];
}

- (NSInteger)metricSection {
    return self.isCandidateBar ? 0 : 2;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.element && self.group == 0 ? 2 : 3;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!self.element) return [self elements:section].count;
    return section == self.metricSection ? self.metricRows.count : self.colorRows.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (self.isCandidateBar) return @[@"显示与形状", @"浅色", @"深色"][section];
    return self.element ? @[@"浅色", @"深色", @"形状"][section] : @[@"功能键", @"工具栏底板", @"候选栏"][section];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (self.isCandidateBar && section == self.metricSection)
        return @"关闭后仍保留候选栏与选中候选框的样式。宽高以键盘预留的空间为上限。";
    if (!self.element && section == 2) return @"展开按钮的图片在「自定义图标」中更换。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    if (!self.element) {
        cell.textLabel.text = [self elements:index.section][index.row][1];
    } else if (index.section == self.metricSection) {
        NSArray *row = self.metricRows[index.row];
        cell.textLabel.text = row[1];
        if ([row[0] isEqual:@"visible"]) {
            UISwitch *toggle = [UISwitch new];
            toggle.on = [self.values[WTCandidateVisible] boolValue];
            toggle.accessibilityLabel = cell.textLabel.text;
            [toggle addTarget:self action:@selector(toggleCandidate:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else {
            NSNumber *value = WTElementMetric(self.values, self.element, row[0]);
            cell.detailTextLabel.text = value ? [NSString stringWithFormat:@"%@ pt", value] : @"默认";
        }
    } else {
        NSArray *row = self.colorRows[index.row];
        UIColor *color = WTElementColor(self.values, index.section == (self.isCandidateBar ? 2 : 1), self.element, row[0]);
        cell.textLabel.text = row[1];
        if (color) {
            UIView *swatch = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 24, 24)];
            swatch.layer.cornerRadius = 12;
            swatch.backgroundColor = color;
            cell.accessoryView = swatch;
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f%% 不透明度", CGColorGetAlpha(color.CGColor) * 100];
        } else {
            cell.detailTextLabel.text = @"默认";
        }
    }
    return cell;
}

- (void)store:(id)value atKey:(NSString *)key inGroup:(NSString *)group {
    NSMutableDictionary *next = [self.values mutableCopy];
    NSMutableDictionary *items = [next[group] mutableCopy] ?: [NSMutableDictionary new];
    items[key] = value;
    next[group] = items;
    if (self.save(next)) {
        self.values = next;
        [self.tableView reloadData];
    }
}

- (void)toggleCandidate:(UISwitch *)toggle {
    NSMutableDictionary *next = [self.values mutableCopy];
    next[WTCandidateVisible] = @(toggle.on);
    if (self.save(next)) self.values = next;
    else toggle.on = [self.values[WTCandidateVisible] boolValue];
}

- (void)editMetric:(NSString *)metric title:(NSString *)title {
    if ([metric isEqual:@"visible"]) return;
    NSString *key = [NSString stringWithFormat:@"%@.%@", self.element, metric];
    WTEditMetric(self, title, metric, WTElementMetric(self.values, self.element, metric), ^(NSNumber *value) {
        [self store:value atKey:key inGroup:@"elementMetrics"];
    });
}

- (void)editColor:(NSString *)role title:(NSString *)title dark:(BOOL)dark source:(UITableViewCell *)source {
    self.colorKey = [NSString stringWithFormat:@"%@.element.%@.%@", dark ? @"dark" : @"light", self.element, role];
    NSString *key = self.colorKey;
    UIColor *current = WTElementColor(self.values, dark, self.element, role);
    void (^showPicker)(void) = ^{
        UIColorPickerViewController *picker = [UIColorPickerViewController new];
        picker.title = title;
        picker.delegate = self;
        picker.supportsAlpha = YES;
        if (current) picker.selectedColor = current;
        [self presentViewController:picker animated:YES completion:nil];
    };
    if (!current) {
        showPicker();
        return;
    }
    UIAlertController *options = [UIAlertController alertControllerWithTitle:title message:nil
                                                               preferredStyle:UIAlertControllerStyleActionSheet];
    [options addAction:[UIAlertAction actionWithTitle:@"调整颜色" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) { showPicker(); }]];
    [options addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) { [self store:nil atKey:key inGroup:WTCustomColors]; }]];
    [options addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    options.popoverPresentationController.sourceView = source;
    options.popoverPresentationController.sourceRect = source.bounds;
    [self presentViewController:options animated:YES completion:nil];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    CGFloat r, g, b, a;
    if ([picker.selectedColor getRed:&r green:&g blue:&b alpha:&a]) {
        NSArray *rgba = @[@(MIN(1, MAX(0, r))), @(MIN(1, MAX(0, g))),
                          @(MIN(1, MAX(0, b))), @(MIN(1, MAX(0, a)))];
        [self store:rgba atKey:self.colorKey inGroup:WTCustomColors];
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index {
    [tableView deselectRowAtIndexPath:index animated:YES];
    if (!self.element) {
        NSArray *row = [self elements:index.section][index.row];
        WTElementController *detail = [[WTElementController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        detail.values = self.values;
        detail.title = row[1];
        detail.element = row[0];
        detail.group = index.section;
        __weak WTElementController *weakSelf = self;
        detail.save = ^BOOL(NSDictionary *next) {
            WTElementController *parent = weakSelf;
            if (!parent.save(next)) return NO;
            parent.values = next;
            return YES;
        };
        [self.navigationController pushViewController:detail animated:YES];
    } else if (index.section == self.metricSection) {
        NSArray *row = self.metricRows[index.row];
        [self editMetric:row[0] title:row[1]];
    } else {
        NSArray *row = self.colorRows[index.row];
        [self editColor:row[0] title:row[1] dark:index.section == (self.isCandidateBar ? 2 : 1)
                 source:[tableView cellForRowAtIndexPath:index]];
    }
}
@end

UITableViewController *WTElementSettingsController(NSDictionary *settings, BOOL (^save)(NSDictionary *)) {
    WTElementController *controller = [[WTElementController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    controller.values = settings;
    controller.save = save;
    controller.title = @"分项外观";
    return controller;
}
