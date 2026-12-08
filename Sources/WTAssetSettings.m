#import "WTTheme.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface WTAssetSettings : UITableViewController <UIDocumentPickerDelegate>
@property(nonatomic) WTAssetKind kind;
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *);
@end

@implementation WTAssetSettings

- (BOOL)isSound { return self.kind == WTAssetAudio; }
- (NSString *)assetKey { return self.isSound ? WTAudioAsset : WTFontAsset; }
- (NSString *)libraryKey { return self.isSound ? WTAudioLibrary : WTFontLibrary; }
- (NSArray<NSDictionary *> *)assets { return WTAssetLibrary(self.values, self.kind); }

- (NSArray<NSString *> *)presets {
    return self.isSound ? @[@"输入法原声"] : @[@"输入法默认", @"系统中等", @"系统圆体"];
}

- (BOOL)apply:(NSDictionary *)values {
    if (!self.save(values)) return NO;
    self.values = values;
    [self.tableView reloadData];
    return YES;
}

- (void)showError:(NSString *)message error:(NSError *)error {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:message message:error.localizedDescription
                                                                preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)importAsset {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[self.isSound ? UTTypeAudio : UTTypeFont] asCopy:YES];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count != 1) return;
    NSError *error = nil;
    NSDictionary *asset = WTImportThemeAsset(urls.firstObject, self.kind, &error);
    if (!asset) {
        [self showError:@"导入失败" error:error];
        return;
    }
    NSMutableDictionary *next = [self.values mutableCopy];
    next[self.libraryKey] = [@[asset] arrayByAddingObjectsFromArray:self.assets];
    next[self.assetKey] = asset;
    if (![self apply:next]) [self showError:@"保存失败" error:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return self.presets.count;
    if (section == 1) return self.assets.count;
    return self.isSound && WTAssetURL(self.values[self.assetKey]) ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 1 && self.assets.count ? @"已导入" : nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section != 2) return nil;
    return self.isSound ? @"支持 1 秒以内的 AIFF、WAV、CAF 短音效。键盘播放沿用输入法的按键音开关。"
                        : @"支持 TTF 和 OTF。导入后可在「已导入」中直接切换。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    NSDictionary *active = self.values[self.assetKey];
    if (path.section == 0) {
        cell.textLabel.text = self.presets[path.row];
        if (!WTAssetURL(active) && (self.isSound || path.row == [self.values[WTFont] integerValue]))
            cell.accessoryType = UITableViewCellAccessoryCheckmark;
    } else if (path.section == 1) {
        NSDictionary *asset = self.assets[path.row];
        cell.textLabel.text = asset[@"name"] ?: asset[@"file"];
        if ([asset[@"file"] isEqual:active[@"file"]]) cell.accessoryType = UITableViewCellAccessoryCheckmark;
    } else {
        cell.textLabel.text = path.row == 0 ? @"从文件导入" : @"试听当前音效";
        cell.textLabel.textColor = UIColor.linkColor;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 2) {
        if (path.row == 0) [self importAsset];
        else if (!WTPreviewClickSound(self.values[self.assetKey])) [self showError:@"音效播放失败" error:nil];
        return;
    }

    NSMutableDictionary *next = [self.values mutableCopy];
    NSArray *assets = self.assets;
    next[self.libraryKey] = assets;
    next[self.assetKey] = path.section == 1 ? assets[path.row] : @{};
    if (path.section == 0 && !self.isSound) next[WTFont] = @(path.row);
    if (![self apply:next]) [self showError:@"保存失败" error:nil];
}
@end

UITableViewController *WTAssetSettingsController(WTAssetKind kind, NSDictionary *settings, BOOL (^save)(NSDictionary *values)) {
    WTAssetSettings *controller = [[WTAssetSettings alloc] initWithStyle:UITableViewStyleInsetGrouped];
    controller.title = kind == WTAssetAudio ? @"按键音" : @"键盘字体";
    controller.kind = kind;
    controller.values = settings;
    controller.save = save;
    return controller;
}
