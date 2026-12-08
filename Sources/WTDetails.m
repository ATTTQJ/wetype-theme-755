#import "WTTheme.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface WTDetailController : UITableViewController
    <UIDocumentPickerDelegate, UIColorPickerViewControllerDelegate>
@property(nonatomic) BOOL icons;
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *);
@property(nonatomic, copy) NSString *selectedKey;
@end

@implementation WTDetailController

- (NSArray<NSArray<NSString *> *> *)colors {
    return @[@[@"background",@"键盘底色"], @[@"letter",@"字母键"], @[@"function",@"功能键"],
             @[@"pressed",@"按下态"], @[@"text",@"文字与符号"]];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.icons ? 1 : 2; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.icons ? WTIconSlots().count : self.colors.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.icons ? nil : section == 0 ? @"浅色" : @"深色";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return self.icons ? @"每个按钮和状态可单独导入图片。品牌图标也可以隐藏。" : nil;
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
        NSArray *slot = WTIconSlots()[path.row];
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
    UITableViewCell *source = [tableView cellForRowAtIndexPath:path];
    if (self.icons) {
        self.selectedKey = WTIconSlots()[path.row][0];
        if ([self.selectedKey isEqual:@"brand"]) {
            __weak WTDetailController *weakSelf = self;
            [self.navigationController pushViewController:WTContentSettingsController(@"logo", self.values,
                ^BOOL(NSDictionary *next) {
                    WTDetailController *owner = weakSelf;
                    if (!owner || !owner.save(next)) return NO;
                    owner.values = next;
                    [owner.tableView reloadData];
                    return YES;
                }) animated:YES];
            return;
        }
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
        NSString *sizeTitle = size ? [NSString stringWithFormat:@"图标大小（%@ pt）", size] : @"图标大小";
        [options addAction:[UIAlertAction actionWithTitle:sizeTitle style:UIAlertActionStyleDefault
            handler:^(__unused UIAlertAction *action) {
                WTEditMetric(self, @"图标大小", @"iconSize", size, ^(NSNumber *value) {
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
        self.selectedKey = [self colorKey:path];
        if (!self.values[WTCustomColors][self.selectedKey]) {
            [self showColorPickerForRow:path title:source.textLabel.text];
            return;
        }
        UIAlertController *options = [UIAlertController alertControllerWithTitle:source.textLabel.text
                                         message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        [options addAction:[UIAlertAction actionWithTitle:@"调整颜色" style:UIAlertActionStyleDefault
            handler:^(__unused UIAlertAction *action) { [self showColorPickerForRow:path title:source.textLabel.text]; }]];
        [options addAction:[UIAlertAction actionWithTitle:@"跟随配色预设" style:UIAlertActionStyleDefault
            handler:^(__unused UIAlertAction *action) { [self storeValue:nil group:WTCustomColors key:self.selectedKey]; }]];
        [options addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        options.popoverPresentationController.sourceView = source;
        options.popoverPresentationController.sourceRect = source.bounds;
        [self presentViewController:options animated:YES completion:nil];
    }
}

- (void)showColorPickerForRow:(NSIndexPath *)path title:(NSString *)title {
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.title = title;
    picker.delegate = self;
    picker.supportsAlpha = YES;
    UIColor *initial = WTThemeColor(self.values, path.section != 0, self.colors[path.row][0]);
    if (initial) picker.selectedColor = initial;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    CGFloat r, g, b, a;
    if ([picker.selectedColor getRed:&r green:&g blue:&b alpha:&a]) {
        NSArray *rgba = @[@(MIN(1, MAX(0, r))), @(MIN(1, MAX(0, g))),
                          @(MIN(1, MAX(0, b))), @(MIN(1, MAX(0, a)))];
        [self storeValue:rgba group:WTCustomColors key:self.selectedKey];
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

UITableViewController *WTDetailsController(BOOL icons, NSDictionary *settings, BOOL (^save)(NSDictionary *)) {
    WTDetailController *controller = [[WTDetailController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    controller.icons = icons;
    controller.values = settings;
    controller.save = save;
    controller.title = icons ? @"自定义图标" : @"自定义配色";
    return controller;
}
