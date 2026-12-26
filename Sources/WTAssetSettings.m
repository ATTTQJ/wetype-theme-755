#import "WTTheme.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface WTAssetSettings : UITableViewController <UIDocumentPickerDelegate>
@property(nonatomic) WTAssetKind kind;
@property(nonatomic, copy) NSString *group;
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *);
@end

@implementation WTAssetSettings

- (BOOL)isSound { return self.kind == WTAssetAudio; }
- (NSString *)assetKey { return self.isSound ? WTAudioAsset : WTFontAsset; }
- (NSString *)libraryKey { return self.isSound ? WTAudioLibrary : WTFontLibrary; }
- (NSArray<NSDictionary *> *)assets { return WTAssetLibrary(self.values, self.kind); }

- (NSDictionary *)activeAsset {
    return self.group ? self.values[WTAudioGroups][self.group] : self.values[self.assetKey];
}

- (void)selectAsset:(NSDictionary *)asset inSettings:(NSMutableDictionary *)next {
    if (!self.group) {
        next[self.assetKey] = asset;
        return;
    }
    NSMutableDictionary *groups = [next[WTAudioGroups] mutableCopy] ?: [NSMutableDictionary new];
    groups[self.group] = asset.count ? asset : nil;
    next[WTAudioGroups] = [groups copy];
}

- (BOOL)assetAvailable:(NSDictionary *)asset error:(NSError **)error {
    NSURL *url = WTAssetURL(asset);
    if (!url) return NO;
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:url error:error];
    [handle closeAndReturnError:nil];
    return handle != nil;
}

- (BOOL)assetAvailable:(NSDictionary *)asset { return [self assetAvailable:asset error:nil]; }

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSString *status = nil;
    NSDictionary *saved = WTReadSettingsWithStatus(&status);
    if ([status isEqual:@"ok"]) self.values = saved;
    [self.tableView reloadData];
}

- (NSArray<NSString *> *)presets {
    if (self.group) return @[@"跟随通用音效"];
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
    [self selectAsset:asset inSettings:next];
    if (![self apply:next]) {
        [NSFileManager.defaultManager removeItemAtURL:WTAssetURL(asset) error:nil];
        [self showError:@"保存失败" error:nil];
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.isSound && !self.group ? 4 : 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return self.presets.count;
    if (section == 1) return self.assets.count;
    if (section == 3) return WTClickGroups().count;
    return self.isSound && [self assetAvailable:self.activeAsset ?: self.values[self.assetKey]] ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 3) return @"分类按键音";
    if (!section && self.isSound && !self.group) return @"通用音效";
    return section == 1 && self.assets.count ? @"已导入" : nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 3) return @"未单独指定的按键跟随通用音效。编辑皮肤时，在「皮肤组件」中勾选按键音即可一起保存。";
    if (section != 2) return nil;
    if (self.group) return @"选择或导入只改变本类按键。左滑删除会从整个音效库移除文件，所有引用此文件的分类将跟随通用音效。";
    return self.isSound ? @"支持 1 秒以内的 AIFF、WAV、CAF 短音效。键盘播放沿用输入法的按键音开关。"
                        : @"支持 TTF 和 OTF。旧文件缺失时可重新导入原文件。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    NSDictionary *active = self.activeAsset;
    if (path.section == 0) {
        cell.textLabel.text = self.presets[path.row];
        if (![self assetAvailable:active] && (self.isSound || path.row == [self.values[WTFont] integerValue]))
            cell.accessoryType = UITableViewCellAccessoryCheckmark;
    } else if (path.section == 1) {
        NSDictionary *asset = self.assets[path.row];
        cell.textLabel.text = asset[@"name"] ?: asset[@"file"];
        if (![self assetAvailable:asset]) {
            cell.detailTextLabel.text = @"文件不可用 · 左滑移除";
            cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        } else if ([asset[@"file"] isEqual:active[@"file"]]) cell.accessoryType = UITableViewCellAccessoryCheckmark;
    } else if (path.section == 3) {
        NSString *group = WTClickGroups()[path.row];
        NSDictionary *asset = self.values[WTAudioGroups][group];
        cell.textLabel.text = @[@"普通键与标点", @"空格", @"删除", @"回车", @"其他功能键"][path.row];
        cell.detailTextLabel.text = !asset ? @"跟随通用音效" : [self assetAvailable:asset] ?
            asset[@"name"] ?: asset[@"file"] : @"文件不可用 · 跟随通用音效";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.textLabel.text = path.row == 0 ? @"从文件导入" : @"试听当前音效";
        cell.textLabel.textColor = UIColor.linkColor;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 3) {
        WTAssetSettings *page = (id)WTAssetSettingsController(self.kind, self.values, self.save);
        page.group = WTClickGroups()[path.row];
        page.title = [tableView cellForRowAtIndexPath:path].textLabel.text;
        [self.navigationController pushViewController:page animated:YES];
        return;
    }
    if (path.section == 2) {
        if (path.row == 0) [self importAsset];
        else if (!WTPreviewClickSound(self.activeAsset ?: self.values[self.assetKey])) [self showError:@"音效播放失败" error:nil];
        return;
    }

    NSMutableDictionary *next = [self.values mutableCopy];
    NSArray *assets = self.assets;
    next[self.libraryKey] = assets;
    NSDictionary *selected = path.section == 1 ? assets[path.row] : @{};
    NSError *readError = nil;
    if (path.section == 1 && ![self assetAvailable:selected error:&readError]) {
        [self showError:self.isSound ? @"无法打开音效文件" : @"无法打开字体文件" error:readError];
        return;
    }
    [self selectAsset:selected inSettings:next];
    if (path.section == 0 && !self.isSound) next[WTFont] = @(path.row);
    if (![self apply:next]) [self showError:@"保存失败" error:nil];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section != 1) return nil;
    NSDictionary *asset = self.assets[path.row];
    UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
        title:@"删除" handler:^(__unused UIContextualAction *action, __unused UIView *view, void (^completion)(BOOL)) {
        NSString *filename = asset[@"file"];
        NSArray *assets = self.assets;
        NSIndexSet *matching = [assets indexesOfObjectsPassingTest:^BOOL(NSDictionary *entry, NSUInteger idx, BOOL *stop) {
            (void)idx;
            (void)stop;
            return [entry[@"file"] isEqual:filename];
        }];
        if (!matching.count) { completion(NO); return; }
        NSMutableDictionary *next = [self.values mutableCopy];
        NSMutableArray *remaining = [assets mutableCopy];
        [remaining removeObjectsAtIndexes:matching];
        next[self.libraryKey] = remaining;
        if ([next[self.assetKey][@"file"] isEqual:filename]) {
            next[self.assetKey] = @{};
            if (!self.isSound) next[WTFont] = @0;
        }
        if (self.isSound) {
            NSMutableDictionary *groups = [next[WTAudioGroups] mutableCopy];
            for (NSString *group in groups.allKeys)
                if ([groups[group][@"file"] isEqual:filename]) [groups removeObjectForKey:group];
            next[WTAudioGroups] = [groups copy] ?: @{};
        } else {
            WTRewriteCaptionFontReferences(next, ^NSString *(__unused NSString *styleKey, NSString *selected) {
                return [selected isEqual:filename] ? nil : selected;
            });
        }
        if (![self apply:next]) {
            completion(NO);
            [self showError:@"删除设置保存失败" error:nil];
            return;
        }
        completion(YES);
        NSURL *url = WTAssetURL(asset);
        NSError *error = nil;
        if (url && ![NSFileManager.defaultManager removeItemAtURL:url error:&error] &&
            !([error.domain isEqual:NSCocoaErrorDomain] && (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError)))
            [self showError:@"已从列表移除，文件清理失败" error:error];
    }];
    UISwipeActionsConfiguration *actions = [UISwipeActionsConfiguration configurationWithActions:@[remove]];
    actions.performsFirstActionWithFullSwipe = NO;
    return actions;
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
