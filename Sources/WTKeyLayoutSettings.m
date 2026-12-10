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

@interface WTLayoutShadowPage : UITableViewController <UIColorPickerViewControllerDelegate>
@property(nonatomic, copy) NSDictionary *selection;
@property(nonatomic, strong) NSMutableDictionary *shadow;
@end

@implementation WTLayoutShadowPage

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"按键阴影";
    self.shadow = [WTReadSettings()[WTKeyAppearance][self.selection[@"panel"]][self.selection[@"key"]][@"shadow"] mutableCopy]
        ?: [NSMutableDictionary new];
}

- (NSArray *)metrics {
    return @[@[@"透明度", @"opacity", @0, @1, @0.3], @[@"模糊半径", @"radius", @0, @20, @2],
        @[@"扩展大小", @"spread", @0, @12, @0], @[@"横向偏移", @"x", @-15, @15, @0], @[@"纵向偏移", @"y", @-15, @15, @2]];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 3; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section == 1 ? self.metrics.count : 1; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? self.selection[@"caption"] : nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    if (path.section == 0) {
        cell.textLabel.text = @"阴影颜色";
        UIView *swatch = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 26, 26)];
        swatch.layer.cornerRadius = 8;
        swatch.backgroundColor = WTColorFromComponents(self.shadow[@"color"]) ?: UIColor.blackColor;
        cell.accessoryView = swatch;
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
        cell.textLabel.text = [NSString stringWithFormat:@"%@ %@", metric[0],
            path.row ? [NSString stringWithFormat:@"%.1f pt", slider.value] : [NSString stringWithFormat:@"%.0f%%", slider.value * 100]];
        cell.accessoryView = slider;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return cell;
}

- (void)saveShadow:(NSDictionary *)shadow {
    NSError *error = nil;
    if (WTWriteAppearance(self.selection, shadow.count ? @{@"shadow":shadow} : @{}, @[@"shadow"], NO, &error))
        self.shadow = [shadow mutableCopy];
    else WTShowKeySettingsError(self, error);
    [self.tableView reloadData];
}

- (void)sliderChanged:(UISlider *)slider {
    NSMutableDictionary *changes = [self.shadow mutableCopy];
    changes[self.metrics[slider.tag][1]] = @(slider.value);
    [self saveShadow:changes];
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section == 2) { [self saveShadow:@{}]; return; }
    if (path.section != 0) return;
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.delegate = self;
    picker.selectedColor = WTColorFromComponents(self.shadow[@"color"]) ?: UIColor.blackColor;
    picker.supportsAlpha = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    CGFloat r, g, b, a;
    if (![picker.selectedColor getRed:&r green:&g blue:&b alpha:&a]) return;
    NSMutableDictionary *changes = [self.shadow mutableCopy];
    changes[@"color"] = @[@(r), @(g), @(b), @1];
    [self saveShadow:changes];
}

@end

UIViewController *WTLayoutActionPicker(NSDictionary *selection) {
    WTLayoutActionList *picker = [[WTLayoutActionList alloc] initWithStyle:UITableViewStyleInsetGrouped];
    picker.selection = selection;
    return picker;
}

UIViewController *WTLayoutShadowSettings(NSDictionary *selection) {
    WTLayoutShadowPage *page = [[WTLayoutShadowPage alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.selection = selection;
    return page;
}
