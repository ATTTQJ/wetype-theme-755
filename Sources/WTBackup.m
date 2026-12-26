#import "WTTheme.h"
#import "WTBackupArchive.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface WTBackupSettings : UITableViewController <UIDocumentPickerDelegate>
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *);
@property(nonatomic) BOOL includeFonts;
@property(nonatomic) BOOL includeSounds;
@property(nonatomic) BOOL busy;
@end

@implementation WTBackupSettings

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return 2; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"备份内容" : nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == 0 ? @"备份已应用的外观、系统玻璃、键帽材质、字符排版、区域与外框、动态背景、粒子、按键动效、自由图层、背景和键帽图片、布局、移除的按键、触摸区域、替换动作、颜色历史、收藏和图标。字体和音效可分别选择，音效包含分类设置。「我的皮肤」草稿只保存在本机。"
                        : @"恢复会应用备份中的外观。未包含的字体或音效会保留本机设置。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    if (path.section == 0) {
        cell.textLabel.text = path.row == 0 ? @"包含字体" : @"包含音效";
        UISwitch *toggle = [UISwitch new];
        toggle.tag = path.row;
        toggle.on = path.row == 0 ? self.includeFonts : self.includeSounds;
        toggle.accessibilityLabel = cell.textLabel.text;
        [toggle addTarget:self action:@selector(toggleOption:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        cell.textLabel.text = path.row == 0 ? @"导出备份" : @"从文件恢复";
        cell.textLabel.textColor = self.busy ? UIColor.tertiaryLabelColor : UIColor.linkColor;
    }
    return cell;
}

- (void)toggleOption:(UISwitch *)toggle {
    if (toggle.tag == 0) self.includeFonts = toggle.on;
    else self.includeSounds = toggle.on;
}

- (void)report:(NSString *)title error:(NSError *)error {
    if (!self.viewIfLoaded.window) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:error.localizedDescription
                                                                preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)shareExportAt:(NSURL *)url anchor:(CGRect)anchor {
    if (!self.viewIfLoaded.window) {
        [NSFileManager.defaultManager removeItemAtURL:[url URLByDeletingLastPathComponent] error:nil];
        return;
    }
    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    activity.popoverPresentationController.sourceView = self.view;
    activity.popoverPresentationController.sourceRect = anchor;
    activity.completionWithItemsHandler = ^(__unused UIActivityType type, __unused BOOL completed,
                                            __unused NSArray *items, __unused NSError *error) {
        [NSFileManager.defaultManager removeItemAtURL:[url URLByDeletingLastPathComponent] error:nil];
    };
    [self presentViewController:activity animated:YES completion:nil];
}

- (void)exportFrom:(UITableViewCell *)cell {
    CGRect anchor = [self.view convertRect:cell.bounds fromView:cell];
    self.busy = YES;
    [self.tableView reloadData];
    NSString *status = nil;
    NSDictionary *saved = WTReadSettingsWithStatus(&status);
    NSDictionary *settings = [status isEqual:@"ok"] ? saved : self.values;
    BOOL fonts = self.includeFonts, sounds = self.includeSounds;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSUInteger missingCount = 0;
        NSURL *url = WTExportBackup(settings, fonts, sounds, &missingCount, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            [self.tableView reloadData];
            if (!url) {
                [self report:@"导出失败" error:error];
                return;
            }
            if (!self.viewIfLoaded.window) {
                [NSFileManager.defaultManager removeItemAtURL:[url URLByDeletingLastPathComponent] error:NULL];
                return;
            }
            if (!missingCount) { [self shareExportAt:url anchor:anchor]; return; }
            NSString *message = [NSString stringWithFormat:@"%lu 个素材文件已缺失。继续会导出配置和其余可用素材。", (unsigned long)missingCount];
            UIAlertController *warning = [UIAlertController alertControllerWithTitle:@"部分素材缺失" message:message
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [warning addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(__unused UIAlertAction *action) {
                [NSFileManager.defaultManager removeItemAtURL:[url URLByDeletingLastPathComponent] error:nil];
            }]];
            [warning addAction:[UIAlertAction actionWithTitle:@"继续导出" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    id<UIViewControllerTransitionCoordinator> transition = self.presentedViewController.transitionCoordinator;
                    BOOL scheduled = [transition animateAlongsideTransition:nil completion:^(__unused id<UIViewControllerTransitionCoordinatorContext> context) {
                        [self shareExportAt:url anchor:anchor];
                    }];
                    if (!scheduled) [self shareExportAt:url anchor:anchor];
                });
            }]];
            [self presentViewController:warning animated:YES completion:nil];
        });
    });
}

- (void)restoreFrom:(NSURL *)url {
    self.busy = YES;
    [self.tableView reloadData];
    NSDictionary *current = self.values;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSMutableArray<NSURL *> *created = [NSMutableArray new];
        WTBackupKinds kinds = 0;
        NSDictionary *restored = WTStageBackup(url, current, created, &kinds, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            [self.tableView reloadData];
            NSMutableDictionary *next = [restored mutableCopy];
            NSString *status = nil;
            BOOL unavailable = NO;
            if (next && kinds != (WTBackupFonts | WTBackupSounds)) {
                NSDictionary *local = WTReadSettingsWithStatus(&status);
                BOOL firstUse = !current[WTRevision] && [status isEqual:@"read_failed NSCocoaErrorDomain:260"];
                unavailable = !firstUse && ![status isEqual:@"ok"];
                if (!unavailable) WTPreserveOmittedBackupAssets(next, firstUse ? current : local, kinds);
            }
            if (WTCommitBackupRestore(unavailable ? nil : next, created, self.save)) {
                self.values = next;
                [self report:@"配置已恢复" error:nil];
            } else {
                NSError *failure = error ?: [NSError errorWithDomain:@"WeTypeThemeBackup" code:2
                    userInfo:@{NSLocalizedDescriptionKey:unavailable ? @"无法读取本机配置以保留已有素材，请稍后重试。" : @"无法保存本机配置。"}];
                [self report:@"恢复失败" error:failure];
            }
        });
    });
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count != 1) return;
    NSURL *url = urls.firstObject;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复这份主题配置"
        message:@"备份里的外观会替换当前设置。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) { [self restoreFrom:url]; }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section != 1 || self.busy) return;
    if (path.row == 0) {
        [self exportFrom:[tableView cellForRowAtIndexPath:path]];
    } else {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}
@end

UITableViewController *WTBackupController(NSDictionary *settings, BOOL (^save)(NSDictionary *values)) {
    WTBackupSettings *controller = [[WTBackupSettings alloc] initWithStyle:UITableViewStyleInsetGrouped];
    controller.title = @"配置备份与恢复";
    controller.values = settings;
    controller.save = save;
    return controller;
}
