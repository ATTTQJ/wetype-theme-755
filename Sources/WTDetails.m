#import "WTEditableSettings.h"
#import "WTKeyLayout.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface WTDetailController : UITableViewController
    <UIDocumentPickerDelegate>
@property(nonatomic, copy) NSString *category;
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *);
@property(nonatomic, copy) NSString *selectedKey;
@end

@implementation WTDetailController

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.icons) return;
    NSString *status = nil;
    NSDictionary *stored = WTReadSettingsWithStatus(&status);
    if (![status isEqual:@"ok"]) return;
    NSMutableDictionary *settings = [self.values mutableCopy];
    for (NSString *key in @[WTKeyLayouts, WTKeyHitAreas, WTKeyReplacementText, WTLinkedKeyLayouts, WTKeyAppearance, WTKeySwaps,
                            WTKeyColorMode, WTKeyShadowMode, WTGlobalKeyShadow, WTCustomColors, @"colorHistory", @"favoriteColors"])
        settings[key] = stored[key];
    self.values = settings;
    [self.tableView reloadData];
}

- (NSArray<NSArray<NSString *> *> *)colors {
    return @[@[@"background",@"键盘底色"], @[@"letter",@"字母键"], @[@"function",@"功能键"],
             @[@"pressed",@"按下态"], @[@"text",@"文字与符号"]];
}

- (BOOL)icons { return ![self.category isEqual:@"colors"]; }

- (NSArray<NSArray<NSString *> *> *)iconSlots {
    NSMutableArray *slots = [NSMutableArray new];
    for (NSArray *item in WTIconSlots()) {
        BOOL otherArea = [@[@"brand", @"voice", @"clipboard", @"candidateExpand"] containsObject:item[0]];
        if ([self.category isEqual:item[0]] || ([self.category isEqual:@"keys"] && !otherArea))
            [slots addObject:item];
    }
    if (!slots.count && [self.category hasPrefix:@"toolbar."]) {
        for (NSArray *tool in WTObservedToolbarTools())
            if ([tool[0] isEqual:self.category]) [slots addObject:@[tool[0], tool[1], @"square.grid.2x2"]];
    }
    return slots;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.icons ? 1 : 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.icons ? self.iconSlots.count : section == 2 ? 4 : self.colors.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.icons || section == 2 ? nil : section == 0 ? @"浅色" : @"深色";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return !self.icons && section == 2 ? @"整体与逐键模式分别保存。逐键配色开启时，有单键覆盖的键优先使用单键值；其余沿用基础配色。切换模式不会删除已有设置。" : nil;
}

- (NSString *)colorKey:(NSIndexPath *)path {
    return [NSString stringWithFormat:@"%@.%@", path.section ? @"dark" : @"light", self.colors[path.row][0]];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    if (self.icons) {
        NSArray *slot = self.iconSlots[path.row];
        NSDictionary *asset = self.values[WTIconAssets][slot[0]];
        cell.textLabel.text = slot[1];
        cell.detailTextLabel.text = [asset[@"hidden"] boolValue] ? @"隐藏" : asset[@"name"] ?: @"默认";
        UIImage *image = WTThemeImage(self.values, slot[0]);
        if (image && ![asset[@"hidden"] boolValue]) {
            UIImageView *thumbnail = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 26, 26)];
            thumbnail.image = image;
            thumbnail.contentMode = UIViewContentModeScaleAspectFit;
            cell.accessoryView = thumbnail;
        } else {
            cell.imageView.image = [UIImage systemImageNamed:slot[2]];
        }
    } else if (path.section == 2) {
        if (path.row == 0 || path.row == 2) {
            BOOL colors = path.row == 0;
            cell.textLabel.text = colors ? @"配色模式" : @"阴影模式";
            UISegmentedControl *mode = [[UISegmentedControl alloc] initWithItems:@[@"整体", @"逐键"]];
            mode.tag = path.row;
            mode.accessibilityLabel = cell.textLabel.text;
            mode.selectedSegmentIndex = [self.values[colors ? WTKeyColorMode : WTKeyShadowMode] boolValue];
            [mode addTarget:self action:@selector(keyStyleModeChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = mode;
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else if (path.row == 1) {
            cell.textLabel.text = @"逐键配色与阴影";
        } else {
            cell.textLabel.text = @"整体按键阴影";
        }
    } else {
        NSArray *role = self.colors[path.row];
        cell.textLabel.text = role[1];
        UIColor *color = WTThemeColor(self.values, path.section != 0, role[0]);
        if (color) {
            UIView *swatch = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 24, 24)];
            swatch.backgroundColor = color;
            CGFloat alpha = CGColorGetAlpha(color.CGColor);
            if (alpha < 1.0) cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f%% 不透明度", alpha * 100];
            swatch.layer.cornerRadius = 12;
            cell.accessoryView = swatch;
        } else {
            cell.detailTextLabel.text = @"输入法原色";
        }
    }
    return cell;
}

- (void)keyStyleModeChanged:(UISegmentedControl *)control {
    NSString *key = control.tag == 0 ? WTKeyColorMode : WTKeyShadowMode;
    NSMutableDictionary *next = [WTReadEditableSettings(NULL) mutableCopy];
    if (!next) { control.selectedSegmentIndex = [self.values[key] boolValue]; WTEditReadAlert(self); return; }
    next[key] = @(control.selectedSegmentIndex == 1);
    if (self.save(next)) self.values = next;
    else control.selectedSegmentIndex = [self.values[key] boolValue];
}

- (void)storeValue:(id)value group:(NSString *)group key:(NSString *)key {
    NSMutableDictionary *next = [self.values mutableCopy];
    NSMutableDictionary *items = [next[group] mutableCopy];
    items[key] = value;
    next[group] = items;
    if (self.save(next)) {
        self.values = next;
        [self.tableView reloadData];
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (!self.icons && path.section == 2) {
        UIViewController *page = nil;
        if (path.row == 1) page = WTKeyAppearancePreview(self.save);
        if (path.row == 3) page = WTLayoutShadowSettings(nil, self.save);
        if (page) [self.navigationController pushViewController:page animated:YES];
        return;
    }
    UITableViewCell *source = [tableView cellForRowAtIndexPath:path];
    if (self.icons) {
        self.selectedKey = self.iconSlots[path.row][0];
        NSString *slot = self.selectedKey;
        UIAlertController *options = [UIAlertController alertControllerWithTitle:source.textLabel.text
                                         message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        [options addAction:[UIAlertAction actionWithTitle:@"从文件导入" style:UIAlertActionStyleDefault
              handler:^(__unused UIAlertAction *action) {
            UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
                                                     initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
            picker.delegate = self;
            [self presentViewController:picker animated:YES completion:nil];
        }]];
        NSNumber *size = WTElementMetric(self.values, slot, @"iconSize");
        NSString *sizeTitle = [NSString stringWithFormat:@"图标大小（%@）", WTMetricSummary(self.values, slot, @"iconSize")];
        [options addAction:[UIAlertAction actionWithTitle:sizeTitle style:UIAlertActionStyleDefault
            handler:^(__unused UIAlertAction *action) {
                WTEditMetric(self, @"图标大小", @"iconSize", size, WTDefaultMetric(slot, @"iconSize"), ^(NSNumber *value) {
                    [self storeValue:value group:@"elementMetrics" key:[slot stringByAppendingString:@".iconSize"]];
                });
            }]];
        [options addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDefault
              handler:^(__unused UIAlertAction *action) {
            [self storeValue:nil group:WTIconAssets key:self.selectedKey];
        }]];
        [options addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        options.popoverPresentationController.sourceView = source;
        options.popoverPresentationController.sourceRect = source.bounds;
        [self presentViewController:options animated:YES completion:nil];
    } else {
        NSString *key = [self colorKey:path];
        UIColor *initial = WTThemeColor(self.values, path.section != 0, self.colors[path.row][0]);
        __weak WTDetailController *weakSelf = self;
        [self.navigationController pushViewController:WTColorController(source.textLabel.text, key, initial, self.values,
            ^BOOL(NSDictionary *next) {
                WTDetailController *owner = weakSelf;
                if (!owner || !owner.save(next)) return NO;
                owner.values = next;
                [owner.tableView reloadData];
                return YES;
            }) animated:YES];
    }
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count != 1) return;
    NSError *error = nil;
    NSDictionary *asset = WTImportThemeAsset(urls.firstObject, WTAssetIcon, &error);
    if (asset) {
        [self storeValue:asset group:WTIconAssets key:self.selectedKey];
    } else {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"图标导入失败"
                                     message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}
@end

UITableViewController *WTDetailsController(NSString *category, NSDictionary *settings, BOOL (^save)(NSDictionary *)) {
    WTDetailController *controller = [[WTDetailController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    controller.category = category;
    controller.values = settings;
    controller.save = save;
    controller.title = [category isEqual:@"colors"] ? @"键盘配色与阴影" : @"自定义图标";
    return controller;
}
