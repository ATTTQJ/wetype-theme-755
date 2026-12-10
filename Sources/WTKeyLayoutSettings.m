#import "WTKeyLayout.h"
#import "WTTheme.h"

static BOOL WTWriteAppearance(NSDictionary *selection, NSDictionary *changes, NSArray *removed, BOOL removeText, NSError **error) {
    NSMutableDictionary *settings = [WTReadSettings() mutableCopy];
    NSString *panel = selection[@"panel"], *key = selection[@"key"];
    NSMutableDictionary *panels = [settings[WTKeyAppearance] mutableCopy];
    NSMutableDictionary *keys = [panels[panel] mutableCopy] ?: [NSMutableDictionary new];
    NSMutableDictionary *entry = [keys[key] mutableCopy] ?: [NSMutableDictionary new];
    if (removed.count) [entry removeObjectsForKeys:removed];
    [entry addEntriesFromDictionary:changes];
    if (entry.count) keys[key] = entry;
    else [keys removeObjectForKey:key];
    if (keys.count) panels[panel] = keys;
    else [panels removeObjectForKey:panel];
    NSDictionary *valid = WTValidatedKeyAppearance(panels);
    if (![valid isEqual:panels]) return NO;
    settings[WTKeyAppearance] = valid;
    if (removeText) {
        NSMutableDictionary *texts = [settings[WTKeyReplacementText] mutableCopy];
        NSMutableDictionary *panelText = [texts[panel] mutableCopy];
        [panelText removeObjectForKey:key];
        if (panelText.count) texts[panel] = panelText;
        else [texts removeObjectForKey:panel];
        settings[WTKeyReplacementText] = texts;
    }
    settings[WTRevision] = NSUUID.UUID.UUIDString;
    settings[WTLiveApply] = @YES;
    if (!WTSaveSettings(settings, error)) return NO;
    WTRequestReload();
    return YES;
}

static void WTShowKeySettingsError(UIViewController *page, NSError *error) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"未能保存"
        message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [page presentViewController:alert animated:YES completion:nil];
}

@interface WTLayoutActionList : UITableViewController <UISearchResultsUpdating>
@property(nonatomic, copy) NSDictionary *selection;
@property(nonatomic, copy) NSDictionary<NSString *, NSString *> *catalog;
@property(nonatomic, copy) NSArray<NSString *> *results;
@end

@implementation WTLayoutActionList

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"现有按键";
    self.catalog = WTKeyLayoutCatalog();
    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = @"搜索按键";
    self.navigationItem.searchController = search;
    self.definesPresentationContext = YES;
    [self updateSearchResultsForSearchController:search];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSString *query = searchController.searchBar.text;
    NSMutableArray *matches = [NSMutableArray new];
    for (NSString *key in self.catalog) {
        if (!query.length || [key localizedCaseInsensitiveContainsString:query] ||
            [self.catalog[key] localizedCaseInsensitiveContainsString:query]) [matches addObject:key];
    }
    [matches sortUsingComparator:^NSComparisonResult(NSString *left, NSString *right) {
        NSComparisonResult order = [self.catalog[left] localizedStandardCompare:self.catalog[right]];
        return order == NSOrderedSame ? [left localizedStandardCompare:right] : order;
    }];
    self.results = matches;
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.results.count + 1; }

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return @"列表来自已打开过的键盘页面。可在编辑器里切到其他键盘页面，补充可选按键。";
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    NSString *key = path.row ? self.results[path.row - 1] : nil;
    cell.textLabel.text = key ? self.catalog[key] : @"恢复原按键动作";
    if (key) cell.detailTextLabel.text = [[key componentsSeparatedByString:@":"] lastObject];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSString *key = path.row ? self.results[path.row - 1] : nil;
    NSDictionary *changes = key ? @{@"action":key, @"caption":self.catalog[key]} : @{};
    NSError *error = nil;
    if (WTWriteAppearance(self.selection, changes, @[@"action", @"caption"], YES, &error)) {
        self.navigationItem.searchController.active = NO;
        [self.navigationController popViewControllerAnimated:YES];
    } else WTShowKeySettingsError(self, error);
}

@end

static NSDictionary *WTStoredShadow(NSDictionary *settings, NSDictionary *selection) {
    return selection ? settings[WTKeyAppearance][selection[@"panel"]][selection[@"key"]][@"shadow"] ?: @{} :
                       settings[WTGlobalKeyShadow];
}

static void WTStoreShadow(NSMutableDictionary *settings, NSDictionary *selection, NSDictionary *shadow) {
    if (!selection) {
        settings[WTGlobalKeyShadow] = shadow;
        return;
    }
    NSString *panel = selection[@"panel"], *key = selection[@"key"];
    NSMutableDictionary *appearance = [settings[WTKeyAppearance] mutableCopy];
    NSMutableDictionary *keys = [appearance[panel] mutableCopy] ?: [NSMutableDictionary new];
    NSMutableDictionary *entry = [keys[key] mutableCopy] ?: [NSMutableDictionary new];
    entry[@"shadow"] = shadow.count ? shadow : nil;
    keys[key] = entry.count ? entry : nil;
    appearance[panel] = keys.count ? keys : nil;
    settings[WTKeyAppearance] = WTValidatedKeyAppearance(appearance);
}

@interface WTLayoutShadowPage : UITableViewController
@property(nonatomic, copy) NSDictionary *selection;
@property(nonatomic, copy) NSDictionary *shadow;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *values);
@end

@implementation WTLayoutShadowPage

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.selection ? @"按键阴影" : @"整体按键阴影";
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.shadow = WTStoredShadow(WTReadSettings(), self.selection);
    [self.tableView reloadData];
}

- (BOOL)followsCorner { return !self.shadow[@"followCorner"] || [self.shadow[@"followCorner"] boolValue]; }

- (NSArray *)metrics {
    NSArray *metrics = @[@[@"不透明度", @"opacity", @0, @1, @0.3], @[@"模糊半径", @"radius", @0, @20, @2],
        @[@"扩展大小", @"spread", @0, @12, @0], @[@"横向偏移", @"x", @-15, @15, @0], @[@"纵向偏移", @"y", @-15, @15, @2]];
    return self.followsCorner ? metrics : [metrics arrayByAddingObject:@[@"阴影圆角", @"corner", @0, @32, @9]];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 3; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section == 1 ? self.metrics.count : section == 0 ? 2 : 1; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? self.selection[@"caption"] : nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section != 0) return nil;
    BOOL individual = [WTReadSettings()[WTKeyShadowMode] boolValue];
    return individual == (self.selection != nil) ? nil : @"设置会保留，切到对应阴影模式后生效。";
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    if (path.section == 0 && path.row == 0) {
        cell.textLabel.text = @"阴影颜色";
        UIView *swatch = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 26, 26)];
        swatch.layer.cornerRadius = 8;
        swatch.backgroundColor = WTColorFromComponents(self.shadow[@"color"]) ?: UIColor.blackColor;
        cell.accessoryView = swatch;
    } else if (path.section == 0) {
        cell.textLabel.text = @"跟随键帽圆角";
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UISwitch *toggle = [UISwitch new];
        toggle.on = self.followsCorner;
        toggle.accessibilityLabel = cell.textLabel.text;
        [toggle addTarget:self action:@selector(followChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    } else if (path.section == 2) {
        cell.textLabel.text = @"恢复原生阴影";
        cell.textLabel.textColor = UIColor.linkColor;
    } else {
        NSArray *metric = self.metrics[path.row];
        UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(0, 0, 140, 44)];
        slider.minimumValue = [metric[2] floatValue];
        slider.maximumValue = [metric[3] floatValue];
        slider.value = [(self.shadow[metric[1]] ?: metric[4]) floatValue];
        slider.tag = path.row;
        slider.continuous = NO;
        slider.accessibilityLabel = metric[0];
        [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
        cell.textLabel.text = metric[0];
        cell.detailTextLabel.text = path.row ? [NSString stringWithFormat:@"%.1f pt", slider.value] :
                                               [NSString stringWithFormat:@"%.0f%%", slider.value * 100];
        slider.accessibilityValue = cell.detailTextLabel.text;
        cell.accessoryView = slider;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return cell;
}

- (void)saveShadow:(NSDictionary *)shadow {
    NSMutableDictionary *settings = [WTReadSettings() mutableCopy];
    WTStoreShadow(settings, self.selection, WTValidatedShadow(shadow));
    if (self.save(settings)) self.shadow = WTStoredShadow(settings, self.selection);
    else WTShowKeySettingsError(self, nil);
    [self.tableView reloadData];
}

- (void)followChanged:(UISwitch *)toggle {
    NSMutableDictionary *changes = [self.shadow mutableCopy];
    changes[@"followCorner"] = @(toggle.on);
    [self saveShadow:changes];
}

- (void)sliderChanged:(UISlider *)slider {
    NSMutableDictionary *changes = [self.shadow mutableCopy];
    changes[self.metrics[slider.tag][1]] = @(slider.value);
    [self saveShadow:changes];
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section == 2) { [self saveShadow:@{}]; return; }
    if (path.section != 0 || path.row != 0) return;
    NSDictionary *selection = self.selection;
    NSString *history = selection ? [NSString stringWithFormat:@"shadow.%@.%@", selection[@"panel"], selection[@"key"]] : @"shadow.global";
    UIViewController *colors = WTColorControllerWithStorage(@"阴影颜色", history, UIColor.blackColor, WTReadSettings(),
        ^NSArray *(NSDictionary *settings) { return WTStoredShadow(settings, selection)[@"color"]; },
        ^(NSMutableDictionary *settings, NSArray *color) {
            NSMutableDictionary *shadow = [WTStoredShadow(settings, selection) mutableCopy];
            shadow[@"color"] = color;
            WTStoreShadow(settings, selection, shadow);
        }, self.save);
    [self.navigationController pushViewController:colors animated:YES];
}

@end

@interface WTIndividualKeyPage : UITableViewController
@property(nonatomic, copy) NSDictionary *selection;
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *values);
@end

@implementation WTIndividualKeyPage

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.title = self.selection[@"caption"];
    self.values = WTReadSettings();
    [self.tableView reloadData];
}

- (NSString *)colorKeyAt:(NSIndexPath *)path {
    NSString *panel = self.selection[@"panel"], *key = self.selection[@"key"];
    NSString *source = WTKeyAppearanceCatalog()[panel][@"colors"][key] ?: key;
    return WTIndividualKeyColorKey(panel, source, path.section == 1, @[@"fill", @"pressed", @"tint"][path.row]);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 2 ? 1 : 3; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"浅色", @"深色", @"阴影"][section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1 && ![self.values[WTKeyColorMode] boolValue]) return @"切换到逐键配色后，这里的颜色才会生效。";
    if (section == 2 && ![self.values[WTKeyShadowMode] boolValue]) return @"切换到逐键阴影后，这里的阴影才会生效。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    if (path.section == 2) {
        cell.textLabel.text = @"按键阴影";
        cell.detailTextLabel.text = [WTStoredShadow(self.values, self.selection) count] ? @"自定义" : @"原生";
    } else {
        cell.textLabel.text = @[@"底色", @"按下底色", @"文字与图标"][path.row];
        UIColor *color = WTColorFromComponents(self.values[WTCustomColors][[self colorKeyAt:path]]);
        if (color) {
            cell.imageView.image = [[UIImage systemImageNamed:@"circle.fill"] imageWithTintColor:color
                                                             renderingMode:UIImageRenderingModeAlwaysOriginal];
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f%%", CGColorGetAlpha(color.CGColor) * 100];
        } else cell.detailTextLabel.text = @"跟随主题";
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    UIViewController *page = nil;
    if (path.section == 2) page = WTLayoutShadowSettings(self.selection, self.save);
    else {
        NSString *key = [self colorKeyAt:path];
        NSString *title = [tableView cellForRowAtIndexPath:path].textLabel.text;
        page = WTColorController(title, key, nil, self.values, self.save);
    }
    [self.navigationController pushViewController:page animated:YES];
}

@end

@interface WTKeyAppearanceListPage : UITableViewController <UISearchResultsUpdating>
@property(nonatomic, copy) NSDictionary *catalog;
@property(nonatomic, copy) NSArray<NSString *> *panels;
@property(nonatomic, copy) NSDictionary *matches;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *values);
@end

@implementation WTKeyAppearanceListPage

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"逐键配色与阴影";
    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = @"搜索按键";
    self.navigationItem.searchController = search;
    self.definesPresentationContext = YES;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.catalog = WTKeyAppearanceCatalog();
    [self updateSearchResultsForSearchController:self.navigationItem.searchController];
}

- (NSString *)captionForKey:(NSString *)key panel:(NSString *)panel {
    static NSDictionary *labels;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        labels = @{@"language":@"中英切换", @"space":@"空格", @"return":@"回车", @"delete":@"删除",
                   @"shift":@"大小写", @"emoji":@"表情", @"comma":@"逗号", @"period":@"句号",
                   @"symbols":@"符号", @"numbers":@"数字面板"};
    });
    NSString *role = WTKeySwapRole(key);
    return (role ? labels[role] : nil) ?: self.catalog[panel][@"keys"][key];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)search {
    NSString *query = search.searchBar.text;
    NSMutableDictionary *matches = [NSMutableDictionary new];
    for (NSString *panel in self.catalog) {
        NSDictionary *keys = self.catalog[panel][@"keys"];
        if (![keys isKindOfClass:NSDictionary.class]) continue;
        NSMutableArray *filtered = [NSMutableArray new];
        for (NSString *key in keys) {
            NSString *caption = [self captionForKey:key panel:panel];
            if (!query.length || [caption localizedCaseInsensitiveContainsString:query] ||
                [key localizedCaseInsensitiveContainsString:query]) [filtered addObject:key];
        }
        if (filtered.count) matches[panel] = [filtered sortedArrayUsingComparator:^NSComparisonResult(NSString *first, NSString *second) {
            return [[self captionForKey:first panel:panel] localizedStandardCompare:[self captionForKey:second panel:panel]];
        }];
    }
    self.matches = matches;
    self.panels = [matches.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    if (!self.panels.count) {
        UILabel *message = [UILabel new];
        message.text = self.catalog.count ? @"未找到按键" : @"先打开微信键盘，再返回这里查看按键。";
        message.textAlignment = NSTextAlignmentCenter;
        message.numberOfLines = 0;
        message.textColor = UIColor.secondaryLabelColor;
        self.tableView.backgroundView = message;
    } else self.tableView.backgroundView = nil;
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.panels.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [self.matches[self.panels[section]] count];
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSString *panel = self.panels[section];
    NSDictionary *keys = self.catalog[panel][@"keys"];
    return [NSString stringWithFormat:@"%@面板 %@", WTQWERTYKeyRoles(keys.allKeys) ? @"26 键 · " : @"", panel];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    NSString *panel = self.panels[path.section], *key = self.matches[panel][path.row];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.text = [self captionForKey:key panel:panel];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    NSString *panel = self.panels[path.section], *key = self.matches[panel][path.row];
    WTIndividualKeyPage *page = [[WTIndividualKeyPage alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.selection = @{@"panel":panel, @"key":key, @"caption":[self captionForKey:key panel:panel]};
    page.save = self.save;
    [self.navigationController pushViewController:page animated:YES];
}

@end

UIViewController *WTKeyAppearanceList(BOOL (^save)(NSDictionary *values)) {
    WTKeyAppearanceListPage *page = [[WTKeyAppearanceListPage alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.save = save;
    return page;
}

UIViewController *WTLayoutActionPicker(NSDictionary *selection) {
    WTLayoutActionList *picker = [[WTLayoutActionList alloc] initWithStyle:UITableViewStyleInsetGrouped];
    picker.selection = selection;
    return picker;
}

UIViewController *WTLayoutShadowSettings(NSDictionary *selection, BOOL (^save)(NSDictionary *values)) {
    WTLayoutShadowPage *page = [[WTLayoutShadowPage alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.selection = selection;
    page.save = save;
    return page;
}
