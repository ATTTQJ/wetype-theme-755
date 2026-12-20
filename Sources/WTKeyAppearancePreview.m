#import "WTTheme.h"
#import "WTKeyLayout.h"
#import <math.h>

static NSArray<NSArray<NSString *> *> *WTPreviewModes(void) {
    return @[@[@"5", @"t26_pinyin", @"中文 26 键"], @[@"4", @"t26_en", @"英文 26 键"],
             @[@"1", @"t9_pinyin", @"拼音 9 键"], @[@"3", @"t9_number_26", @"数字页 · 26 键"],
             @[@"2", @"t9_number", @"数字页 · 9 键"], @[@"7", @"t26_cn_symbol", @"中文符号"],
             @[@"8", @"t26_en_symbol", @"英文符号"], @[@"9", @"full_symbol2", @"更多符号"],
             @[@"10", @"numpad", @"数字键盘"], @[@"6", @"handwriting", @"手写"],
             @[@"11", @"t26_wubi", @"五笔"], @[@"15", @"t9_stroke", @"笔画"]];
}

static NSBundle *WTPreviewKeyboardBundle(void) {
    NSURL *plugins = NSBundle.mainBundle.builtInPlugInsURL;
    if (!plugins) return nil;
    for (NSURL *url in [NSFileManager.defaultManager contentsOfDirectoryAtURL:plugins
                                                   includingPropertiesForKeys:nil options:0 error:nil]) {
        if (![url.pathExtension isEqual:@"appex"]) continue;
        NSBundle *bundle = [NSBundle bundleWithURL:url];
        if ([bundle.infoDictionary[@"NSExtension"][@"NSExtensionPointIdentifier"] isEqual:@"com.apple.keyboard-service"])
            return bundle;
    }
    return nil;
}

static NSString *WTTrimINI(NSString *value) {
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSDictionary *WTReadPreviewINI(NSBundle *bundle, NSString *name, NSUInteger depth) {
    if (!bundle || !name.length || depth > 5 || [name rangeOfCharacterFromSet:
        [[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789_"] invertedSet]].location != NSNotFound)
        return @{};
    NSURL *url = [bundle URLForResource:name withExtension:@"ini"];
    NSString *text = url ? [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil] : nil;
    NSMutableDictionary *values = [NSMutableDictionary new];
    __block NSMutableDictionary *section = nil;
    [text enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        (void)stop;
        NSString *trimmed = WTTrimINI(line);
        if ([trimmed hasPrefix:@"["] && [trimmed hasSuffix:@"]"] && trimmed.length > 2) {
            NSString *key = [trimmed substringWithRange:NSMakeRange(1, trimmed.length - 2)];
            section = values[key] ?: [NSMutableDictionary new];
            values[key] = section;
            return;
        }
        NSRange separator = [trimmed rangeOfString:@"="];
        if (!section || separator.location == NSNotFound || !separator.location) return;
        NSString *key = WTTrimINI([trimmed substringToIndex:separator.location]);
        section[key] = WTTrimINI([trimmed substringFromIndex:NSMaxRange(separator)]);
    }];
    NSDictionary *inherited = WTReadPreviewINI(bundle, values[@"PANEL"][@"INHERIT"], depth + 1);
    if (!inherited.count) return values;
    NSMutableDictionary *result = [inherited mutableCopy];
    for (NSString *key in values) {
        NSMutableDictionary *merged = [result[key] mutableCopy] ?: [NSMutableDictionary new];
        [merged addEntriesFromDictionary:values[key]];
        result[key] = merged;
    }
    return result;
}

static BOOL WTReadPreviewNumbers(NSString *string, CGFloat *values, NSUInteger count) {
    NSArray<NSString *> *parts = [string componentsSeparatedByString:@","];
    if (parts.count != count) return NO;
    for (NSUInteger i = 0; i < count; i++) {
        NSScanner *scanner = [NSScanner scannerWithString:parts[i]];
        double number = 0;
        if (![scanner scanDouble:&number] || !scanner.isAtEnd || !isfinite(number)) return NO;
        values[i] = number;
    }
    return YES;
}

static NSString *WTPreviewKeyLabel(NSString *key, NSString *label) {
    NSString *slot = WTKeyFunctionSlot(key);
    NSDictionary *roleLabels = @{@"language":@"中英", @"space":@"空格", @"return":@"回车", @"delete":@"删除",
        @"shift":@"大小写", @"emoji":@"表情", @"numbers":@"123", @"symbols":@"符号", @"back":@"返回",
        @"switch":@"切换键盘", @"letters":@"ABC", @"comma":@"，", @"at":@"@"};
    if (slot && roleLabels[slot]) return roleLabels[slot];
    if ([label isKindOfClass:NSString.class] && label.length && label.length <= 24) {
        if ([label hasPrefix:@"'"] && [label hasSuffix:@"'"] && label.length > 2)
            return [label substringWithRange:NSMakeRange(1, label.length - 2)];
        return label;
    }
    NSString *resource = WTResourceKeyID(key);
    return resource.length > 4 ? [resource substringFromIndex:4] : @"按键";
}

static NSDictionary *WTPreviewFromResources(NSString *name, NSBundle *bundle, NSDictionary *observed) {
    NSDictionary *ini = WTReadPreviewINI(bundle, name, 0);
    CGFloat base[2];
    if (!WTReadPreviewNumbers(ini[@"PANEL"][@"BASESIZE"], base, 2) || base[0] < 80 || base[1] < 60) return @{};
    NSMutableDictionary *nativeIDs = [NSMutableDictionary new];
    NSMutableSet *duplicate = [NSMutableSet new];
    for (NSString *key in observed[@"keys"]) {
        NSString *resource = WTResourceKeyID(key);
        if (!resource || [duplicate containsObject:resource]) continue;
        if (nativeIDs[resource]) {
            [duplicate addObject:resource];
            [nativeIDs removeObjectForKey:resource];
        } else nativeIDs[resource] = key;
    }
    NSMutableDictionary *keys = [NSMutableDictionary new], *frames = [NSMutableDictionary new];
    for (NSString *section in ini) {
        if (![section hasPrefix:@"KEY_"]) continue;
        NSDictionary *entry = ini[section];
        CGFloat rect[4];
        if (!WTReadPreviewNumbers(entry[@"RECT"], rect, 4) || rect[2] <= 0 || rect[3] <= 0) continue;
        CGRect clipped = CGRectIntersection(CGRectMake(rect[0], rect[1], rect[2], rect[3]), CGRectMake(0, 0, base[0], base[1]));
        if (CGRectIsEmpty(clipped)) continue;
        NSArray *box = WTKeyLayoutRectValues(CGRectMake(clipped.origin.x / base[0], clipped.origin.y / base[1],
                                                      clipped.size.width / base[0], clipped.size.height / base[1]));
        if (CGRectIsNull(WTKeyLayoutRect(box))) continue;
        NSString *resource = WTResourceKeyID(section);
        NSString *key = nativeIDs[resource] ?: resource;
        NSString *input = [entry[@"TITLE"] length] ? entry[@"TITLE"] : entry[@"INPUT"];
        if ([input hasPrefix:@"["]) input = nil;
        keys[key] = WTPreviewKeyLabel(key, input);
        frames[key] = box;
    }
    return @{@"keys":keys, @"frames":frames, @"aspect":@(base[0] / base[1])};
}

static NSDictionary *WTPreviewShadow(NSDictionary *settings, NSString *panel, NSString *key) {
    if (![settings[WTKeyShadowMode] boolValue]) return settings[WTGlobalKeyShadow];
    NSDictionary *keys = settings[WTKeyAppearance][panel];
    return keys[WTKeyShadowStorageKey(keys, key)][@"shadow"];
}

static UIColor *WTPreviewColor(NSDictionary *settings, NSString *panel, NSString *key, NSString *role, BOOL dark) {
    NSDictionary *colors = settings[WTCustomColors];
    NSString *slot = WTPanelFunctionSlot(panel, key);
    if ([settings[WTKeyColorMode] boolValue]) {
        NSString *code = WTResolvedKeyColorKey(colors, panel, key, dark, role);
        UIColor *chosen = WTColorFromComponents(colors[code]) ?: WTElementColor(settings, dark, slot, role);
        if (chosen) return chosen;
    }
    BOOL function = slot && ![slot isEqual:@"space"];
    NSString *paletteRole = [role isEqual:@"fill"] ? (function ? @"function" : @"letter") : [role isEqual:@"tint"] ? @"text" : role;
    UIColor *chosen = WTThemeColor(settings, dark, paletteRole);
    if (chosen) return chosen;
    if ([role isEqual:@"tint"]) return dark ? UIColor.whiteColor : UIColor.blackColor;
    if ([role isEqual:@"pressed"]) return [UIColor colorWithWhite:dark ? .50 : .72 alpha:1];
    CGFloat white = dark ? (function ? .25 : .37) : (function ? .83 : 1);
    return [UIColor colorWithWhite:white alpha:1];
}

@interface WTPreviewKeyButton : UIButton
@property(nonatomic, copy) NSString *keyID;
@property(nonatomic) CGRect normalizedFrame;
@property(nonatomic, copy) NSDictionary *shadowStyle;
@end
@implementation WTPreviewKeyButton
@end

@interface WTKeyPreviewCanvas : UIView
@property(nonatomic) CGFloat radius;
@property(nonatomic) CGFloat gap;
@end
@implementation WTKeyPreviewCanvas
- (void)layoutSubviews {
    [super layoutSubviews];
    for (WTPreviewKeyButton *button in self.subviews) {
        CGRect box = button.normalizedFrame;
        CGRect frame = CGRectMake(box.origin.x * self.bounds.size.width, box.origin.y * self.bounds.size.height,
                                  box.size.width * self.bounds.size.width, box.size.height * self.bounds.size.height);
        CGFloat gap = MIN(self.gap + 0.5, MIN(frame.size.width, frame.size.height) / 6);
        button.frame = CGRectInset(frame, gap, gap);
        CGFloat radius = MIN(self.radius, MIN(button.bounds.size.width, button.bounds.size.height) / 2);
        button.layer.cornerRadius = radius;
        NSDictionary *shadow = button.shadowStyle;
        CGFloat spread = [shadow[@"spread"] doubleValue];
        CGRect outline = CGRectInset(button.bounds, -spread, -spread);
        CGFloat corner = !shadow[@"followCorner"] || [shadow[@"followCorner"] boolValue] ? radius + spread : [(shadow[@"corner"] ?: @9) doubleValue];
        corner = MIN(corner, MIN(outline.size.width, outline.size.height) / 2);
        button.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:outline cornerRadius:corner].CGPath;
        button.layer.shadowColor = (WTColorFromComponents(shadow[@"color"]) ?: UIColor.blackColor).CGColor;
        button.layer.shadowOpacity = shadow.count ? [(shadow[@"opacity"] ?: @0.3) floatValue] : .12;
        button.layer.shadowRadius = [(shadow[@"radius"] ?: @2) doubleValue];
        button.layer.shadowOffset = CGSizeMake([shadow[@"x"] doubleValue], [(shadow[@"y"] ?: @1) doubleValue]);
    }
}
@end

@interface WTKeyAppearancePreviewPage : UIViewController
@property(nonatomic, copy) BOOL (^save)(NSDictionary *values);
@property(nonatomic, copy) NSArray<NSArray<NSString *> *> *modes;
@property(nonatomic, copy) NSDictionary *catalog;
@property(nonatomic, copy) NSDictionary *settings;
@property(nonatomic, copy) NSDictionary *display;
@property(nonatomic, copy) NSString *panel;
@property(nonatomic, strong) NSBundle *bundle;
@property(nonatomic, strong) UIButton *modeButton;
@property(nonatomic, strong) UISegmentedControl *pressState;
@property(nonatomic, copy) NSString *selectedKey;
@property(nonatomic, strong) UISegmentedControl *appearance;
@property(nonatomic, strong) UILabel *status;
@property(nonatomic, strong) WTKeyPreviewCanvas *canvas;
@property(nonatomic, strong) NSLayoutConstraint *canvasHeight;
@end

@implementation WTKeyAppearancePreviewPage

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"逐键配色与阴影";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.bundle = WTPreviewKeyboardBundle();
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    self.modeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.modeButton.configuration = [UIButtonConfiguration tintedButtonConfiguration];
    self.modeButton.showsMenuAsPrimaryAction = YES;
    self.modeButton.accessibilityHint = @"选择要编辑的键盘模式";
    self.appearance = [[UISegmentedControl alloc] initWithItems:@[@"浅色", @"深色"]];
    self.appearance.selectedSegmentIndex = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    self.appearance.accessibilityLabel = @"预览配色";
    [self.appearance addTarget:self action:@selector(renderPanel) forControlEvents:UIControlEventValueChanged];
    self.pressState = [[UISegmentedControl alloc] initWithItems:@[@"普通", @"按下"]];
    self.pressState.selectedSegmentIndex = 0;
    self.pressState.accessibilityLabel = @"按键状态";
    [self.pressState addTarget:self action:@selector(renderPanel) forControlEvents:UIControlEventValueChanged];
    UIStackView *options = [[UIStackView alloc] initWithArrangedSubviews:@[self.appearance, self.pressState]];
    options.distribution = UIStackViewDistributionFillEqually;
    options.spacing = 12;
    self.canvas = [WTKeyPreviewCanvas new];
    self.canvas.layer.cornerRadius = 14;
    self.canvas.layer.borderWidth = 1;
    self.canvas.layer.borderColor = UIColor.separatorColor.CGColor;
    self.canvas.accessibilityLabel = @"按键外观预览";
    self.status = [UILabel new];
    self.status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.status.adjustsFontForContentSizeCategory = YES;
    self.status.textColor = UIColor.secondaryLabelColor;
    self.status.numberOfLines = 0;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.modeButton, options, self.canvas, self.status]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    self.canvasHeight = [self.canvas.heightAnchor constraintEqualToAnchor:self.canvas.widthAnchor multiplier:.56];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-16],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:12],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-12],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-24],
        [self.modeButton.heightAnchor constraintGreaterThanOrEqualToConstant:44],
        [options.heightAnchor constraintGreaterThanOrEqualToConstant:44], self.canvasHeight
    ]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.settings = WTReadSettings();
    self.catalog = WTKeyAppearanceCatalog();
    NSMutableArray *modes = [WTPreviewModes() mutableCopy];
    NSMutableSet *known = [NSMutableSet new];
    for (NSArray *mode in modes) [known addObject:mode[0]];
    for (NSString *panel in [self.catalog.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
        if (![known containsObject:panel] && [self.catalog[panel][@"frames"] count])
            [modes addObject:@[panel, @"", [NSString stringWithFormat:@"面板 %@", panel]]];
    }
    self.modes = modes;
    if (!self.panel) self.panel = modes.firstObject[0];
    [self renderPanel];
}

- (void)renderPanel {
    NSString *title = nil, *resource = nil;
    NSMutableArray *actions = [NSMutableArray new];
    __weak WTKeyAppearancePreviewPage *weakSelf = self;
    for (NSArray *mode in self.modes) {
        BOOL active = [mode[0] isEqual:self.panel];
        if (active) { title = mode[2]; resource = mode[1]; }
        UIAction *item = [UIAction actionWithTitle:mode[2] image:nil identifier:nil handler:^(__unused UIAction *action) {
                WTKeyAppearancePreviewPage *page = weakSelf;
                page.panel = mode[0];
                page.selectedKey = nil;
                [page renderPanel];
            }];
        item.state = active ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:item];
    }
    self.modeButton.menu = [UIMenu menuWithChildren:actions];
    UIButtonConfiguration *configuration = self.modeButton.configuration;
    configuration.title = title;
    configuration.image = [UIImage systemImageNamed:@"chevron.down"];
    configuration.imagePlacement = NSDirectionalRectEdgeTrailing;
    configuration.imagePadding = 8;
    self.modeButton.configuration = configuration;

    NSDictionary *observed = self.catalog[self.panel];
    BOOL usesMeasuredFrames = [observed[@"frames"] count] > 0;
    NSDictionary *reference = WTPreviewFromResources(resource, self.bundle, observed);
    if (usesMeasuredFrames) {
        NSMutableDictionary *display = [observed mutableCopy];
        NSMutableDictionary *labels = [observed[@"keys"] mutableCopy] ?: [NSMutableDictionary new];
        for (NSString *key in observed[@"frames"]) {
            NSString *caption = reference[@"keys"][key];
            NSString *visible = labels[key];
            if (caption.length && (!visible.length || [visible isEqual:@"按键"] || [visible hasPrefix:@"KEY_"] || [visible hasPrefix:@"["]))
                labels[key] = caption;
        }
        display[@"keys"] = labels;
        self.display = display;
    } else self.display = reference;
    [self.canvas.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    BOOL dark = self.appearance.selectedSegmentIndex == 1;
    self.canvas.backgroundColor = WTThemeColor(self.settings, dark, @"background") ?: [UIColor colorWithWhite:dark ? .12 : .90 alpha:1];
    self.canvas.radius = [self.settings[WTRadius] doubleValue];
    self.canvas.gap = [self.settings[WTGap] doubleValue];
    [self renderKeysDark:dark];
    CGFloat aspect = [self.display[@"aspect"] doubleValue];
    self.canvasHeight.active = NO;
    self.canvasHeight = [self.canvas.heightAnchor constraintEqualToAnchor:self.canvas.widthAnchor
                                                multiplier:aspect > 0.8 && aspect < 5 ? 1 / aspect : .56];
    self.canvasHeight.active = YES;
    if (!self.canvas.subviews.count) self.status.text = @"这个模式还没有可用的布局。";
    else self.status.text = usesMeasuredFrames ? @"当前设备的键位。轻点按键修改配色和阴影。" :
                                                      @"当前显示安装包布局。使用过此模式后会更新为实际键位。";
}

- (void)renderKeysDark:(BOOL)dark {
    NSDictionary *frames = self.display[@"frames"], *keys = self.display[@"keys"];
    NSArray *ordered = [frames.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *first, NSString *second) {
        CGRect a = WTKeyLayoutRect(frames[first]), b = WTKeyLayoutRect(frames[second]);
        NSInteger rowA = lround(a.origin.y * 40), rowB = lround(b.origin.y * 40);
        if (rowA != rowB) return rowA < rowB ? NSOrderedAscending : NSOrderedDescending;
        return [@(a.origin.x) compare:@(b.origin.x)];
    }];
    NSString *fill = self.pressState.selectedSegmentIndex == 1 ? @"pressed" : @"fill";
    for (NSString *key in ordered) {
        CGRect normalized = WTKeyLayoutRect(frames[key]);
        if (CGRectIsNull(normalized)) continue;
        WTPreviewKeyButton *button = [WTPreviewKeyButton new];
        button.keyID = key;
        button.normalizedFrame = normalized;
        NSString *source = self.display[@"colors"][key] ?: key;
        NSString *caption = WTPreviewKeyLabel(key, keys[key]);
        NSString *text = self.settings[WTKeyReplacementText][self.panel][key];
        NSDictionary *replacement = self.settings[WTKeyAppearance][self.panel][key];
        text = replacement[@"caption"] ?: text;
        NSString *slot = WTPanelFunctionSlot(self.panel, key);
        if ([slot isEqual:@"language"]) caption = @"中英";
        NSDictionary *space = self.settings[WTSpaceKey];
        NSInteger spaceMode = [space[@"mode"] integerValue];
        BOOL spaceCaption = !text.length && [slot isEqual:@"space"] && (spaceMode == 1 || spaceMode == 2) &&
                            WTValidCaption(space[@"text"]);
        if (spaceCaption) text = space[@"text"];
        button.backgroundColor = WTPreviewColor(self.settings, self.panel, source, fill, dark);
        UIColor *tint = WTPreviewColor(self.settings, self.panel, source, @"tint", dark);
        [button setTitleColor:tint forState:UIControlStateNormal];
        NSString *iconSlot = [slot isEqual:@"shift"] ? @"shiftOff" : [slot isEqual:@"switch"] ? @"globe" : slot;
        UIImage *custom = text.length || !iconSlot ? nil : WTThemeImage(self.settings, iconSlot);
        NSDictionary *symbols = @{@"delete":@"delete.left", @"shift":@"shift", @"emoji":@"face.smiling", @"switch":@"globe"};
        NSString *symbol = slot ? symbols[slot] : nil;
        if (custom || (symbol && !text.length)) {
            UIImage *image = custom ?: [UIImage systemImageNamed:symbol];
            button.tintColor = tint;
            UIImageView *glyph = [[UIImageView alloc] initWithImage:image];
            glyph.translatesAutoresizingMaskIntoConstraints = NO;
            glyph.contentMode = UIViewContentModeScaleAspectFit;
            glyph.userInteractionEnabled = NO;
            [button addSubview:glyph];
            NSNumber *size = WTElementMetric(self.settings, iconSlot, @"iconSize");
            NSLayoutConstraint *height = size ? [glyph.heightAnchor constraintEqualToConstant:size.doubleValue] :
                                               [glyph.heightAnchor constraintEqualToAnchor:button.heightAnchor multiplier:.44];
            height.priority = UILayoutPriorityDefaultHigh;
            [NSLayoutConstraint activateConstraints:@[
                [glyph.centerXAnchor constraintEqualToAnchor:button.centerXAnchor],
                [glyph.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
                [glyph.heightAnchor constraintLessThanOrEqualToAnchor:button.heightAnchor multiplier:.84], height,
                [glyph.widthAnchor constraintEqualToAnchor:button.widthAnchor multiplier:.59]
            ]];
        } else {
            [button setTitle:text.length ? text : caption forState:UIControlStateNormal];
            NSString *role = WTKeySwapRole(key);
            NSString *glyph = role.length == 1 ? @"glyph.letter" : slot && ![slot isEqual:@"comma"] ? nil : @"glyph.symbol";
            NSNumber *size = glyph ? WTElementMetric(self.settings, glyph, @"textSize") : nil;
            if (spaceCaption) size = WTElementMetric(self.settings, @"space", @"textSize") ?: @12;
            UIFont *base = [UIFont systemFontOfSize:size ? size.doubleValue : caption.length > 2 ? 13 : 18
                                            weight:UIFontWeightMedium];
            button.titleLabel.font = spaceCaption ? WTThemeCaptionFont(self.settings, WTSpaceKey, base) :
                                                    WTThemeFont(self.settings, base);
            button.titleLabel.adjustsFontSizeToFitWidth = YES;
            button.titleLabel.minimumScaleFactor = .55;
        }
        if ([key isEqual:self.selectedKey]) {
            button.layer.borderWidth = 2;
            button.layer.borderColor = UIColor.systemBlueColor.CGColor;
            button.accessibilityTraits |= UIAccessibilityTraitSelected;
        }
        button.shadowStyle = WTPreviewShadow(self.settings, self.panel, key);
        button.accessibilityLabel = text.length ? text : caption;
        button.accessibilityHint = @"修改按键配色和阴影";
        [button addTarget:self action:@selector(selectKey:) forControlEvents:UIControlEventTouchUpInside];
        [self.canvas addSubview:button];
    }
    [self.canvas setNeedsLayout];
}

- (void)selectKey:(WTPreviewKeyButton *)button {
    NSString *key = button.keyID;
    self.selectedKey = key;
    NSString *source = self.display[@"colors"][key] ?: key;
    NSDictionary *selection = @{@"panel":self.panel, @"key":key, @"colorSource":source,
                                @"dark":@(self.appearance.selectedSegmentIndex == 1), @"caption":button.accessibilityLabel};
    [self.navigationController pushViewController:WTIndividualKeySettings(selection, self.save) animated:YES];
}

@end

UIViewController *WTKeyAppearancePreview(BOOL (^save)(NSDictionary *values)) {
    WTKeyAppearancePreviewPage *page = [WTKeyAppearancePreviewPage new];
    page.save = save;
    return page;
}

BOOL WTPageUsesEmbeddedKeyboardPreview(UIViewController *page) {
    return [page isKindOfClass:WTKeyAppearancePreviewPage.class];
}
