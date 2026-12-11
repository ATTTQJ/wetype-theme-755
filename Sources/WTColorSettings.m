#import "WTTheme.h"
#import <math.h>

static NSString *const WTRecentColors = @"colorHistory";
static NSString *const WTFavoriteColors = @"favoriteColors";
static NSString *const WTAllColors = @"all";

static NSArray<NSNumber *> *WTUIColorComponents(UIColor *color) {
    CGFloat red, green, blue, alpha;
    if (![color getRed:&red green:&green blue:&blue alpha:&alpha]) return nil;
    return @[@(round(MIN(1, MAX(0, red)) * 255) / 255), @(round(MIN(1, MAX(0, green)) * 255) / 255),
             @(round(MIN(1, MAX(0, blue)) * 255) / 255), @(round(MIN(1, MAX(0, alpha)) * 255) / 255)];
}

static NSArray *WTValidColors(id list) {
    if (![list isKindOfClass:NSArray.class]) return @[];
    NSMutableArray *result = [NSMutableArray new];
    for (id entry in list) {
        NSArray *normalized = WTUIColorComponents(WTColorFromComponents(entry));
        if (normalized && ![result containsObject:normalized]) [result addObject:normalized];
    }
    return result;
}

static NSArray *WTPrependColor(NSArray *colors, NSArray *color, NSUInteger maxCount) {
    NSMutableArray *next = [colors mutableCopy];
    [next removeObject:color];
    [next insertObject:color atIndex:0];
    if (next.count > maxCount) [next removeObjectsInRange:NSMakeRange(maxCount, next.count - maxCount)];
    return next;
}

static NSString *WTColorLabel(NSArray<NSNumber *> *rgba) {
    return [NSString stringWithFormat:@"#%02lX%02lX%02lX · %.0f%%",
        lround(rgba[0].doubleValue * 255), lround(rgba[1].doubleValue * 255),
        lround(rgba[2].doubleValue * 255), rgba[3].doubleValue * 100];
}

@interface WTColorSettings : UITableViewController <UIColorPickerViewControllerDelegate>
@property(nonatomic, copy) NSDictionary *values;
@property(nonatomic, copy) NSString *colorKey;
@property(nonatomic, strong) UIColor *initial;
@property(nonatomic, copy) BOOL (^save)(NSDictionary *values);
@property(nonatomic, copy) NSArray *(^readColor)(NSDictionary *values);
@property(nonatomic, copy) void (^writeColor)(NSMutableDictionary *values, NSArray *color);
@end

@implementation WTColorSettings

- (NSArray *)favorites { return WTValidColors(self.values[WTFavoriteColors]); }
- (NSArray *)recent { return WTValidColors(self.values[WTRecentColors][self.colorKey ?: WTAllColors]); }

- (NSArray *)currentColor {
    if (!self.colorKey) return nil;
    NSArray *color = self.readColor ? self.readColor(self.values) : self.values[WTCustomColors][self.colorKey];
    return WTUIColorComponents(WTColorFromComponents(color));
}

- (void)apply:(NSDictionary *)next {
    if (!self.save(next)) return;
    self.values = next;
    [self.tableView reloadData];
}

- (void)writeColor:(NSArray *)color toSettings:(NSMutableDictionary *)next {
    if (self.writeColor) {
        self.writeColor(next, color);
        return;
    }
    NSMutableDictionary *overrides = [next[WTCustomColors] mutableCopy] ?: [NSMutableDictionary new];
    overrides[self.colorKey] = color;
    next[WTCustomColors] = overrides;
}

- (void)selectColor:(NSArray *)color {
    if (!self.colorKey || !color) return;
    NSMutableDictionary *next = [self.values mutableCopy];
    [self writeColor:color toSettings:next];
    NSMutableDictionary *history = [next[WTRecentColors] mutableCopy] ?: [NSMutableDictionary new];
    for (NSString *key in @[self.colorKey, WTAllColors])
        history[key] = WTPrependColor(WTValidColors(history[key]), color, 3);
    next[WTRecentColors] = history;
    [self apply:next];
}

- (void)restoreColor {
    NSMutableDictionary *next = [self.values mutableCopy];
    [self writeColor:nil toSettings:next];
    [self apply:next];
}

- (void)favoriteColor:(NSArray *)color {
    if (!color) return;
    NSMutableDictionary *next = [self.values mutableCopy];
    next[WTFavoriteColors] = WTPrependColor(self.favorites, color, NSUIntegerMax);
    [self apply:next];
}

- (void)removeColor:(NSArray *)color favorite:(BOOL)favorite {
    NSMutableDictionary *next = [self.values mutableCopy];
    NSMutableArray *remaining = [(favorite ? self.favorites : self.recent) mutableCopy];
    [remaining removeObject:color];
    if (favorite) next[WTFavoriteColors] = remaining;
    else {
        NSMutableDictionary *history = [next[WTRecentColors] mutableCopy];
        history[self.colorKey ?: WTAllColors] = remaining;
        next[WTRecentColors] = history;
    }
    [self apply:next];
}

- (void)chooseColor {
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.delegate = self;
    picker.supportsAlpha = YES;
    picker.selectedColor = WTColorFromComponents(self.currentColor) ?: self.initial ?: UIColor.blackColor;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    NSArray *color = WTUIColorComponents(picker.selectedColor);
    if (self.colorKey) [self selectColor:color];
    else [self favoriteColor:color];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return !self.colorKey ? 1 : self.currentColor ? 3 : 1;
    return section == 1 ? self.recent.count : self.favorites.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 1) return self.recent.count ? @"最近 3 色" : nil;
    if (section == 2) return self.favorites.count ? @"收藏" : nil;
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0 && !self.colorKey) return @"所有配色项目共用收藏。";
    if ((section == 1 && self.recent.count) || (section == 2 && self.favorites.count))
        return self.colorKey ? @"点按应用，向左滑动可管理颜色。" : @"向左滑动可管理颜色。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    NSArray *color = nil;
    if (path.section == 0) {
        if (!self.colorKey) cell.textLabel.text = @"添加收藏颜色";
        else if (path.row == 0) {
            cell.textLabel.text = @"调整颜色";
            color = self.currentColor;
            if (color) cell.detailTextLabel.text = WTColorLabel(color);
        } else {
            cell.textLabel.text = path.row == 1 ? @"收藏当前颜色" : @"恢复默认颜色";
        }
    } else {
        color = (path.section == 1 ? self.recent : self.favorites)[path.row];
        cell.textLabel.text = WTColorLabel(color);
        if (self.colorKey) cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    if (color && cell.accessoryType == UITableViewCellAccessoryNone) {
        UIView *swatch = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 24, 24)];
        swatch.layer.cornerRadius = 12;
        swatch.layer.borderWidth = 1;
        swatch.layer.borderColor = UIColor.separatorColor.CGColor;
        swatch.backgroundColor = WTColorFromComponents(color);
        cell.accessoryView = swatch;
    } else if (color) {
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:18];
        cell.imageView.image = [[UIImage systemImageNamed:@"circle.fill" withConfiguration:config]
            imageWithTintColor:WTColorFromComponents(color) renderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 0) {
        if (path.row == 0) [self chooseColor];
        else if (path.row == 1) [self favoriteColor:self.currentColor];
        else [self restoreColor];
    } else if (self.colorKey) {
        [self selectColor:(path.section == 1 ? self.recent : self.favorites)[path.row]];
    }
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)path {
    if (!path.section) return nil;
    BOOL favorite = path.section == 2;
    NSArray *color = (favorite ? self.favorites : self.recent)[path.row];
    UIContextualAction *delete = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
        title:@"删除" handler:^(__unused UIContextualAction *action, __unused UIView *view, void (^done)(BOOL)) {
            done(YES);
            [self removeColor:color favorite:favorite];
        }];
    UIContextualAction *save = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
        title:@"收藏" handler:^(__unused UIContextualAction *action, __unused UIView *view, void (^done)(BOOL)) {
            done(YES);
            [self favoriteColor:color];
        }];
    save.backgroundColor = UIColor.systemBlueColor;
    UISwipeActionsConfiguration *swipe = [UISwipeActionsConfiguration configurationWithActions:favorite ? @[delete] : @[delete, save]];
    swipe.performsFirstActionWithFullSwipe = NO;
    return swipe;
}
@end

UITableViewController *WTColorController(NSString *title, NSString *key, UIColor *initial,
                                         NSDictionary *settings, BOOL (^save)(NSDictionary *values)) {
    return WTColorControllerWithStorage(title, key, initial, settings, nil, nil, save);
}

UITableViewController *WTColorControllerWithStorage(NSString *title, NSString *key, UIColor *initial,
    NSDictionary *settings, NSArray *(^read)(NSDictionary *), void (^write)(NSMutableDictionary *, NSArray *),
    BOOL (^save)(NSDictionary *values)) {
    WTColorSettings *controller = [[WTColorSettings alloc] initWithStyle:UITableViewStyleInsetGrouped];
    controller.title = title;
    controller.colorKey = key;
    controller.initial = initial;
    controller.values = settings;
    controller.readColor = read;
    controller.writeColor = write;
    controller.save = save;
    return controller;
}
