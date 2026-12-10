#import "WTTheme.h"
#import "WTKeyLayout.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *const WTBackupFormat = @"WeTypeThemeConfiguration";
static NSUInteger const WTBackupSizeLimit = 128 * 1024 * 1024;

static void WTBackupError(NSError **error, NSString *message) {
    if (error) *error = [NSError errorWithDomain:@"WeTypeThemeBackup" code:1
                                       userInfo:@{NSLocalizedDescriptionKey:message}];
}

static NSArray<NSString *> *WTBackupCategoryKeys(BOOL sound) {
    return sound ? @[WTAudioAsset, WTAudioLibrary] : @[WTFont, WTFontAsset, WTFontLibrary];
}

static NSURL *WTBackupScratchDirectory(NSError **error) {
    NSURL *directory = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString
                                                                                       isDirectory:YES];
    if (![NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:NO attributes:nil error:error])
        return nil;
    return directory;
}

static BOOL WTBackupCollect(NSMutableDictionary *assets, id asset, WTAssetKind kind) {
    if (![asset isKindOfClass:NSDictionary.class]) return NO;
    if (![asset count]) return kind != WTAssetIcon;
    if (kind == WTAssetIcon && [asset[@"hidden"] isEqual:@YES]) return YES;
    NSURL *url = WTAssetURL(asset);
    NSArray *extension = kind == WTAssetIcon ? @[@"png"] :
                         kind == WTAssetFont ? @[@"ttf", @"otf"] : @[@"aif", @"wav", @"caf"];
    if (!url || ![extension containsObject:url.pathExtension]) return NO;
    assets[url.lastPathComponent] = @[@(kind), asset];
    return YES;
}

static NSDictionary *WTBackupAssets(NSDictionary *settings, BOOL fonts, BOOL sounds) {
    NSMutableDictionary *assets = [NSMutableDictionary new];
    for (id icon in [settings[WTIconAssets] allValues])
        if (!WTBackupCollect(assets, icon, WTAssetIcon)) return nil;
    for (NSNumber *category in @[@(WTAssetFont), @(WTAssetAudio)]) {
        BOOL audio = category.integerValue == WTAssetAudio;
        if (!(audio ? sounds : fonts)) continue;
        NSString *active = audio ? WTAudioAsset : WTFontAsset;
        NSString *library = audio ? WTAudioLibrary : WTFontLibrary;
        if (!WTBackupCollect(assets, settings[active], category.integerValue)) return nil;
        for (id entry in settings[library])
            if (![entry isKindOfClass:NSDictionary.class] || ![entry count] ||
                !WTBackupCollect(assets, entry, category.integerValue)) return nil;
    }
    return assets;
}

static NSData *WTReadBackupFile(NSURL *url, NSUInteger maximum, NSError **error) {
    NSNumber *size = nil;
    if (![url getResourceValue:&size forKey:NSURLFileSizeKey error:error]) return nil;
    if (size.unsignedLongLongValue > maximum) {
        WTBackupError(error, @"备份超过 128 MB。可以关闭字体或音效后重试。");
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:error];
    if (data.length <= maximum) return data;
    WTBackupError(error, @"备份超过 128 MB。");
    return nil;
}

static void WTPruneMissingBackupAssets(NSMutableDictionary *settings, NSSet<NSString *> *missing) {
    if (!missing.count) return;
    NSMutableDictionary *icons = [settings[WTIconAssets] mutableCopy];
    for (NSString *slot in icons.allKeys) {
        NSString *name = icons[slot][@"file"];
        if (name && [missing containsObject:name]) [icons removeObjectForKey:slot];
    }
    settings[WTIconAssets] = icons;
    for (NSArray<NSString *> *keys in @[@[WTFontAsset, WTFontLibrary], @[WTAudioAsset, WTAudioLibrary]]) {
        NSString *active = keys[0], *library = keys[1];
        NSString *name = settings[active][@"file"];
        if (name && [missing containsObject:name]) settings[active] = @{};
        if (!settings[library]) continue;
        NSMutableArray *available = [NSMutableArray new];
        for (NSDictionary *asset in settings[library])
            if (![missing containsObject:asset[@"file"]]) [available addObject:asset];
        settings[library] = available;
    }
}

static NSURL *WTExportBackup(NSDictionary *source, BOOL fonts, BOOL sounds, NSUInteger *missingCount, NSError **error) {
    NSMutableDictionary *settings = [WTValidatedSettings(source) mutableCopy];
    [settings removeObjectsForKeys:@[WTRevision, WTLiveApply]];
    if (!fonts) [settings removeObjectsForKeys:WTBackupCategoryKeys(NO)];
    if (!sounds) [settings removeObjectsForKeys:WTBackupCategoryKeys(YES)];

    NSDictionary *assets = WTBackupAssets(settings, fonts, sounds);
    if (!assets) {
        WTBackupError(error, @"有主题素材无法读取。");
        return nil;
    }
    NSUInteger remaining = WTBackupSizeLimit;
    NSMutableDictionary *files = [NSMutableDictionary new];
    NSMutableSet<NSString *> *missing = [NSMutableSet new];
    for (NSString *name in assets) {
        NSArray *entry = assets[name];
        NSError *readError = nil;
        NSData *data = WTReadBackupFile(WTAssetURL(entry[1]), remaining, &readError);
        if (!data) {
            if ([readError.domain isEqual:NSCocoaErrorDomain] &&
                (readError.code == NSFileNoSuchFileError || readError.code == NSFileReadNoSuchFileError)) {
                [missing addObject:name];
                continue;
            }
            if (error) *error = readError;
            return nil;
        }
        files[name] = data;
        remaining -= data.length;
    }
    BOOL hadFonts = [settings[WTFontAsset] count] || [settings[WTFontLibrary] count];
    BOOL hadSounds = [settings[WTAudioAsset] count] || [settings[WTAudioLibrary] count];
    WTPruneMissingBackupAssets(settings, missing);
    if (fonts && hadFonts && ![settings[WTFontAsset] count] && ![settings[WTFontLibrary] count]) {
        fonts = NO;
        [settings removeObjectsForKeys:WTBackupCategoryKeys(NO)];
    }
    if (sounds && hadSounds && ![settings[WTAudioAsset] count] && ![settings[WTAudioLibrary] count]) {
        sounds = NO;
        [settings removeObjectsForKeys:WTBackupCategoryKeys(YES)];
    }
    if (missingCount) *missingCount = missing.count;
    NSDictionary *backup = @{@"format":WTBackupFormat, @"schema":@1, @"appVersion":WTVersion,
        @"includesFonts":@(fonts), @"includesSounds":@(sounds), @"settings":settings, @"files":files};
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:backup format:NSPropertyListBinaryFormat_v1_0
                                                             options:0 error:error];
    if (!data) return nil;
    if (data.length > WTBackupSizeLimit) {
        WTBackupError(error, @"备份超过 128 MB。可以关闭字体或音效后重试。");
        return nil;
    }

    NSURL *directory = WTBackupScratchDirectory(error);
    if (!directory) return nil;
    NSDateFormatter *date = [NSDateFormatter new];
    date.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    date.dateFormat = @"yyyyMMdd-HHmmss";
    NSString *name = [NSString stringWithFormat:@"微信键盘主题-%@.wetypebackup", [date stringFromDate:NSDate.date]];
    NSURL *url = [directory URLByAppendingPathComponent:name];
    if ([data writeToURL:url options:NSDataWritingAtomic error:error]) return url;
    [NSFileManager.defaultManager removeItemAtURL:directory error:NULL];
    return nil;
}

static BOOL WTBackupCaptionIsValid(id style, NSInteger maxMode) {
    if (![style isKindOfClass:NSDictionary.class]) return NO;
    id mode = style[@"mode"], text = style[@"text"], font = style[@"font"], background = style[@"background"];
    return (!mode || ([mode isKindOfClass:NSNumber.class] && [mode integerValue] >= 0 && [mode integerValue] <= maxMode)) &&
           (!text || WTValidCaption(text) || [text isEqual:@""]) &&
           (!font || ([font isKindOfClass:NSNumber.class] && [font integerValue] >= 0 && [font integerValue] <= 3)) &&
           (!background || [background isEqual:@YES] || [background isEqual:@NO]);
}

static BOOL WTBackupColorListIsValid(id list) {
    if (![list isKindOfClass:NSArray.class]) return NO;
    for (id color in list) if (!WTColorFromComponents(color)) return NO;
    return YES;
}

static BOOL WTBackupSettingsAreValid(NSDictionary *settings) {
    if (!WTBackupCaptionIsValid(settings[WTLogoKey], 3) || !WTBackupCaptionIsValid(settings[WTSpaceKey], 3)) return NO;
    for (id entry in [settings[WTReturnStatesKey] allValues])
        if (!WTBackupCaptionIsValid(entry, 2)) return NO;
    for (id color in [settings[WTCustomColors] allValues])
        if (!WTColorFromComponents(color)) return NO;
    for (id list in [settings[@"colorHistory"] allValues])
        if (!WTBackupColorListIsValid(list) || [list count] > 3) return NO;
    return WTBackupColorListIsValid(settings[@"favoriteColors"]);
}

static void WTRemoveBackupAssets(NSArray<NSURL *> *assets) {
    for (NSURL *url in assets) [NSFileManager.defaultManager removeItemAtURL:url error:NULL];
}

static NSMutableDictionary *WTStageBackup(NSURL *url, NSDictionary *current, NSMutableArray<NSURL *> *created, NSError **error) {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSData *data = WTReadBackupFile(url, WTBackupSizeLimit, error);
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!data) return nil;
    id archive = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:error];
    if (![archive isKindOfClass:NSDictionary.class] || ![archive[@"format"] isEqual:WTBackupFormat] ||
        ![archive[@"schema"] isEqual:@1] || ![archive[@"settings"] isKindOfClass:NSDictionary.class] ||
        ![archive[@"files"] isKindOfClass:NSDictionary.class]) {
        WTBackupError(error, @"无法读取这个主题备份，或备份格式版本较新。");
        return nil;
    }
    BOOL fonts = [archive[@"includesFonts"] isEqual:@YES];
    BOOL sounds = [archive[@"includesSounds"] isEqual:@YES];
    NSDictionary *stored = archive[@"settings"];
    NSMutableDictionary *settings = [WTValidatedSettings(stored) mutableCopy];
    for (NSString *key in @[WTKeySwaps, WTGlobalKeyShadow, WTKeyColorMode, WTKeyShadowMode]) {
        if (stored[key] && ![stored[key] isEqual:settings[key]]) {
            WTBackupError(error, @"备份中的换位、配色或阴影设置无效。");
            return nil;
        }
    }
    if (!WTBackupSettingsAreValid(settings)) {
        WTBackupError(error, @"备份中的外观设置无法读取。");
        return nil;
    }
    NSDictionary *references = WTBackupAssets(settings, fonts, sounds);
    NSDictionary *files = archive[@"files"];
    if (!references || references.count != files.count) {
        WTBackupError(error, @"备份中的素材清单不完整。");
        return nil;
    }
    NSURL *staging = WTBackupScratchDirectory(error);
    if (!staging) return nil;
    BOOL valid = YES;
    NSMutableDictionary *replacement = [NSMutableDictionary new];
    for (NSString *name in references) {
        id file = files[name];
        if (![file isKindOfClass:NSData.class]) {
            WTBackupError(error, @"备份缺少需要的素材。");
            valid = NO;
            break;
        }
        NSArray *entry = references[name];
        NSURL *download = [staging URLByAppendingPathComponent:name];
        if (![(NSData *)file writeToURL:download options:NSDataWritingAtomic error:error]) {
            valid = NO;
            break;
        }
        NSDictionary *asset = WTImportThemeAsset(download, [entry[0] integerValue], error);
        if (!asset) {
            valid = NO;
            break;
        }
        [created addObject:WTAssetURL(asset)];
        NSMutableDictionary *item = [asset mutableCopy];
        id oldName = entry[1][@"name"];
        if ([oldName isKindOfClass:NSString.class] && [oldName length] <= 255) item[@"name"] = oldName;
        replacement[name] = item;
    }
    [NSFileManager.defaultManager removeItemAtURL:staging error:NULL];
    if (!valid) return nil;

    NSMutableDictionary *icons = [settings[WTIconAssets] mutableCopy];
    for (NSString *slot in icons.allKeys) {
        id asset = icons[slot];
        icons[slot] = [asset[@"hidden"] isEqual:@YES] ? @{@"hidden":@YES} : replacement[asset[@"file"]];
    }
    settings[WTIconAssets] = icons;
    for (NSNumber *option in @[@NO, @YES]) {
        BOOL audio = option.boolValue;
        if (!(audio ? sounds : fonts)) {
            for (NSString *key in WTBackupCategoryKeys(audio)) settings[key] = current[key];
            continue;
        }
        NSString *active = audio ? WTAudioAsset : WTFontAsset;
        NSString *library = audio ? WTAudioLibrary : WTFontLibrary;
        NSString *activeFile = settings[active][@"file"];
        settings[active] = activeFile ? replacement[activeFile] : @{};
        NSMutableArray *entries = [NSMutableArray new];
        for (NSDictionary *asset in settings[library]) [entries addObject:replacement[asset[@"file"]]];
        settings[library] = entries;
    }
    [settings removeObjectsForKeys:@[WTRevision, WTLiveApply]];
    return settings;
}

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
    return section == 0 ? @"主题外观、按键布局、替换动作、阴影、颜色历史、收藏和自定义图标会备份。字体和音效可分别选择。"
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
        NSDictionary *restored = WTStageBackup(url, current, created, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            [self.tableView reloadData];
            if (restored && self.save(restored)) {
                self.values = restored;
                [self report:@"配置已恢复" error:nil];
            } else {
                WTRemoveBackupAssets(created);
                [self report:@"恢复失败" error:error];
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
