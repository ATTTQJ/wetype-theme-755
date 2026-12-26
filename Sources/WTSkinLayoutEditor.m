#import "WTSkinEditorUI.h"
#import "WTTheme.h"
#import "WTKeyLayout.h"
#import <math.h>

// The editor works in keyboard points. Convert only at the preview and storage boundaries.
@interface WTSkinLayoutEditor () <UIGestureRecognizerDelegate>
@property(nonatomic, strong) NSMutableOrderedSet<NSString *> *selection;
@property(nonatomic, copy) NSString *selectionPanel;
@property(nonatomic, copy) NSDictionary *base, *hitAreas;
@property(nonatomic, strong) UIButton *multi, *snap, *align, *reset, *removeKey, *recoverKey;
@property(nonatomic, strong) UISegmentedControl *mode;
@property(nonatomic, strong) UIBarButtonItem *undoButton, *redoButton;
@property(nonatomic, strong) UIPanGestureRecognizer *drag;
@property(nonatomic, strong) CAShapeLayer *hitOutline;
@property(nonatomic, strong) UILabel *note;
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *pending;
@property(nonatomic) CGRect board;
@end

@implementation WTSkinLayoutEditor

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"自由布局";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.canvas.imageDirectory = self.document.imageDirectory;
    self.selection = [NSMutableOrderedSet orderedSetWithArray:self.initialKeys ?: @[]];
    self.selectionPanel = self.panel;
    self.undoButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemUndo target:self action:@selector(undoEdit)];
    self.redoButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRedo target:self action:@selector(redoEdit)];
    self.navigationItem.rightBarButtonItems = @[self.redoButton, self.undoButton];
    self.contentStack.spacing = 10;
    self.mode = [[UISegmentedControl alloc] initWithItems:@[@"移动", @"缩放", @"移动热区", @"缩放热区"]];
    self.mode.selectedSegmentIndex = 0;
    [self.mode addTarget:self action:@selector(sync) forControlEvents:UIControlEventValueChanged];
    [self.contentStack addArrangedSubview:self.mode];
    self.multi = WTSkinButton(@"多选", self, @selector(toggleMulti));
    self.multi.selected = self.selection.count > 1;
    self.snap = WTSkinButton(@"吸附", self, @selector(toggleSnap));
    self.snap.selected = YES;
    self.align = WTSkinButton(@"对齐", nil, NULL);
    self.reset = WTSkinButton(@"还原", nil, NULL);
    self.align.showsMenuAsPrimaryAction = self.reset.showsMenuAsPrimaryAction = YES;
    [self.contentStack addArrangedSubview:WTSkinRow(@[self.multi, WTSkinButton(@"选同行", self, @selector(selectRow)),
        self.snap, self.align, self.reset])];
    self.removeKey = WTSkinButton(@"移除按键", nil, NULL);
    self.recoverKey = WTSkinButton(@"恢复按键", nil, NULL);
    self.removeKey.showsMenuAsPrimaryAction = self.recoverKey.showsMenuAsPrimaryAction = YES;
    [self.contentStack addArrangedSubview:WTSkinRow(@[self.removeKey, self.recoverKey])];
    NSMutableArray *arrows = [NSMutableArray new];
    NSArray *labels = @[@"左移或减宽", @"上移或减高", @"下移或增高", @"右移或增宽"];
    for (NSString *name in @[@"←", @"↑", @"↓", @"→"]) {
        UIButton *button = WTSkinButton(name, self, @selector(nudge:));
        button.tag = arrows.count;
        button.accessibilityLabel = labels[arrows.count];
        [arrows addObject:button];
    }
    [self.contentStack addArrangedSubview:WTSkinRow(arrows)];
    self.note = [UILabel new];
    self.note.numberOfLines = 0;
    self.note.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.note.textColor = UIColor.secondaryLabelColor;
    [self.contentStack addArrangedSubview:self.note];
    self.hitOutline = [CAShapeLayer layer];
    self.hitOutline.strokeColor = UIColor.systemOrangeColor.CGColor;
    self.hitOutline.fillColor = [UIColor.systemOrangeColor colorWithAlphaComponent:.15].CGColor;
    self.hitOutline.lineWidth = 1.5;
    self.hitOutline.zPosition = 100;
    [self.canvas.layer addSublayer:self.hitOutline];
    self.drag = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)];
    self.drag.maximumNumberOfTouches = 1;
    self.drag.delegate = self;
    [self.canvas addGestureRecognizer:self.drag];
    for (UIView *view = self.canvas.superview; view; view = view.superview) {
        if (![view isKindOfClass:UIScrollView.class]) continue;
        [[(UIScrollView *)view panGestureRecognizer] requireGestureRecognizerToFail:self.drag];
        break;
    }
    [self makeMenus];
}

- (void)viewWillAppear:(BOOL)animated {
    self.base = WTReadSettings() ?: WTDefaults();
    [super viewWillAppear:animated];
}

- (BOOL)touchMode { return self.mode.selectedSegmentIndex >= 2; }
- (BOOL)resizing { return self.mode.selectedSegmentIndex % 2 == 1; }

- (void)makeMenus {
    __weak typeof(self) owner = self;
    NSMutableArray *items = [NSMutableArray new];
    NSArray *names = @[@"左对齐", @"水平居中", @"右对齐", @"顶对齐", @"垂直居中", @"底对齐",
                       @"等宽", @"等高", @"等尺寸", @"水平等间距", @"垂直等间距"];
    for (NSInteger index = 0; index < (NSInteger)names.count; index++) {
        [items addObject:[UIAction actionWithTitle:names[index] image:nil identifier:nil handler:^(__unused UIAction *item) {
            [owner alignSelection:index];
        }]];
    }
    self.align.menu = [UIMenu menuWithTitle:@"以第一个选中的按键为基准" children:items];
    self.reset.menu = [UIMenu menuWithChildren:@[
        [UIAction actionWithTitle:@"还原选中键的位置与尺寸" image:nil identifier:nil handler:^(__unused UIAction *item) {
            [owner resetKind:0];
        }],
        [UIAction actionWithTitle:@"还原选中键的触摸区域" image:nil identifier:nil handler:^(__unused UIAction *item) {
            [owner resetKind:1];
        }],
        [UIAction actionWithTitle:@"还原本面板的布局、热区和已移除按键" image:nil identifier:nil handler:^(__unused UIAction *item) {
            [owner resetKind:2];
        }],
        [UIAction actionWithTitle:@"移除皮肤中的布局组件" image:nil identifier:nil handler:^(__unused UIAction *item) {
            [owner resetKind:3];
        }]
    ]];
}

- (void)renderPanel {
    self.pending = nil;
    if (![self.panel isEqual:self.selectionPanel]) {
        [self.selection removeAllObjects];
        self.selectionPanel = self.panel;
    }
    self.settings = WTSkinMergedSettings(self.base, self.document.style) ?: self.document.style;
    self.parentEditor.panel = self.panel;
    self.parentEditor.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    [super renderPanel];
    NSArray *keys = [self.display[@"frames"] allKeys] ?: @[];
    [self.selection intersectSet:[NSSet setWithArray:keys]];
    [self.selection minusSet:[NSSet setWithArray:WTLocalRemovals(self.settings[WTKeyRemovals][self.panel], keys).allKeys]];
    NSArray *size = self.display[@"size"];
    self.board = self.display[@"geometryOK"] ? CGRectMake(0, 0, [size[0] doubleValue], [size[1] doubleValue]) : CGRectZero;
    self.hitAreas = WTLocalKeyMap(self.settings[WTKeyHitAreas][self.panel], keys);
    for (WTPreviewKeyButton *button in self.canvas.keyButtons) {
        button.motion = nil;
        button.accessibilityHint = @"轻点选择，拖动调整布局";
    }
    [self sync];
}

- (CGRect)frameFor:(NSString *)key {
    if (!key || CGRectIsEmpty(self.board)) return CGRectZero;
    return WTLayoutScale(WTKeyLayoutRect(self.display[@"frames"][key]), self.board);
}

- (CGRect)targetFor:(NSString *)key {
    CGRect frame = [self frameFor:key];
    return self.touchMode ? WTKeyTouchFrame(frame, self.hitAreas[key]) : frame;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateOutline];
}

- (void)updateOutline {
    UIBezierPath *path = [UIBezierPath bezierPath];
    if (self.touchMode && !CGRectIsEmpty(self.board)) {
        for (NSString *key in self.selection) {
            CGRect frame = self.pending[key] ? self.pending[key].CGRectValue : [self targetFor:key];
            CGRect rect = WTLayoutScale(WTLayoutNormalize(frame, self.board), self.canvas.bounds);
            [path appendPath:[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:4]];
        }
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.hitOutline.frame = self.canvas.bounds;
    self.hitOutline.path = path.CGPath;
    [CATransaction commit];
}

- (void)showFrame:(CGRect)rect {
    self.status.text = [NSString stringWithFormat:@"%@ · %lu 键 · X %.1f  Y %.1f · %.1f × %.1f pt",
        self.touchMode ? @"热区" : [self.display[@"reference"] boolValue] ? @"参考" : @"键位",
        (unsigned long)self.selection.count, rect.origin.x, rect.origin.y, rect.size.width, rect.size.height];
}

- (void)changeRemoval:(NSString *)mode restoring:(NSString *)stored {
    NSMutableDictionary *layout = [WTSkinCapturePart(@"layout", self.settings) mutableCopy];
    NSMutableDictionary *panels = [layout[WTKeyRemovals] mutableCopy] ?: [NSMutableDictionary new];
    NSMutableDictionary *entries = [panels[self.panel] mutableCopy] ?: [NSMutableDictionary new];
    if (mode) {
        if (!self.selection.count || self.selection.count >= self.canvas.keyButtons.count) {
            self.status.text = @"请至少保留一个按键。";
            return;
        }
        for (NSString *key in self.selection) entries[key] = mode;
    } else if (stored) [entries removeObjectForKey:stored];
    else [entries removeAllObjects];
    panels[self.panel] = entries.count ? [entries copy] : nil;
    layout[WTKeyRemovals] = panels.count ? [panels copy] : nil;
    if (![WTSkinCapturePart(@"layout", layout) isEqual:layout]) {
        self.status.text = @"无法保存这些按键，请重新选择。";
        return;
    }
    if ([self.display[@"geometryOK"] boolValue] && ![WTPreviewGeometry(self.display, self.panel, layout)[@"geometryOK"] boolValue]) {
        self.status.text = @"原位置已被占用。请移开相邻键，或还原本面板布局。";
        return;
    }
    [self storeLayout:[layout copy]];
}

- (void)updateRemovalMenus {
    __weak typeof(self) owner = self;
    self.removeKey.enabled = self.selection.count > 0 && self.selection.count < self.canvas.keyButtons.count;
    NSMutableArray *actions = [NSMutableArray new];
    if (self.selection.count == 1 && [WTPanelFunctionSlot(self.panel, self.selection.firstObject) isEqual:@"language"]) {
        [actions addObject:[UIAction actionWithTitle:@"移除中英键，让相邻空格补位" image:nil identifier:nil
            handler:^(__unused UIAction *item) { [owner changeRemoval:@"space" restoring:nil]; }]];
    }
    [actions addObject:[UIAction actionWithTitle:@"移除并留空" image:nil identifier:nil handler:^(__unused UIAction *item) {
        [owner changeRemoval:@"gap" restoring:nil];
    }]];
    self.removeKey.menu = [UIMenu menuWithTitle:@"仅影响当前面板。按键和触摸区域一起移除。" children:actions];
    NSDictionary *removed = self.settings[WTKeyRemovals][self.panel];
    self.recoverKey.enabled = removed.count > 0;
    NSMutableArray *restore = [NSMutableArray new];
    for (NSString *key in [removed.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *name = [WTPanelFunctionSlot(self.panel, key) isEqual:@"language"] ? @"中英" :
            self.display[@"keys"][key] ?: key;
        if (!name.length) name = key;
        [restore addObject:[UIAction actionWithTitle:[NSString stringWithFormat:@"恢复 %@ · %@", name, key]
            image:nil identifier:nil handler:^(__unused UIAction *item) { [owner changeRemoval:nil restoring:key]; }]];
    }
    if (restore.count > 1) [restore addObject:[UIAction actionWithTitle:@"恢复本面板所有按键" image:nil identifier:nil
        handler:^(__unused UIAction *item) { [owner changeRemoval:nil restoring:nil]; }]];
    self.recoverKey.menu = [UIMenu menuWithChildren:restore];
}

- (void)sync {
    [self updateRemovalMenus];
    self.undoButton.enabled = self.document.canUndo;
    self.redoButton.enabled = self.document.canRedo;
    self.align.enabled = !self.touchMode && self.selection.count > 1 && !CGRectIsEmpty(self.board);
    self.snap.enabled = !self.touchMode;
    for (UIButton *button in @[self.multi, self.snap]) {
        UIButtonConfiguration *config = button.configuration;
        NSString *label = button == self.multi ? @"多选" : @"吸附";
        config.title = button.selected ? [label stringByAppendingString:@" ✓"] : label;
        button.configuration = config;
    }
    for (WTPreviewKeyButton *button in self.canvas.keyButtons) {
        BOOL selected = [self.selection containsObject:button.keyID];
        button.layer.borderWidth = selected ? 2 : 0;
        button.layer.borderColor = [button.keyID isEqual:self.selection.firstObject] ?
            UIColor.systemIndigoColor.CGColor : UIColor.systemBlueColor.CGColor;
    }
    if (CGRectIsEmpty(self.board)) self.status.text = @"暂无原始键位，请用新版键盘打开该面板后重试。";
    else if (![self.display[@"geometryOK"] boolValue]) self.status.text = @"布局冲突，已显示原始键位。请还原本面板或调整冲突键。";
    else if (!self.selection.count) self.status.text = @"轻点选键或直接拖动。多选后可批量调整。";
    else [self showFrame:[self targetFor:self.selection.firstObject]];
    self.note.text = self.touchMode ? @"橙色为有效触摸区域。先缩小再移动，范围限制在本键内。替换键沿用原有点击逻辑。" :
        @"拖动调整，方向键每次 1 pt。可跨行、跨列延伸到空位。首次修改会收录当前布局与换位，点「应用」才会更新键盘。";
    [self updateOutline];
}

- (void)selectKey:(WTPreviewKeyButton *)button {
    if (!self.multi.selected) [self.selection removeAllObjects];
    if ([self.selection containsObject:button.keyID]) [self.selection removeObject:button.keyID];
    else [self.selection addObject:button.keyID];
    [self sync];
}

- (void)toggleMulti {
    self.multi.selected = !self.multi.selected;
    if (!self.multi.selected && self.selection.count > 1)
        self.selection = [NSMutableOrderedSet orderedSetWithObject:self.selection.lastObject];
    [self sync];
}
- (void)toggleSnap { self.snap.selected = !self.snap.selected; [self sync]; }
- (void)selectRow {
    NSString *key = self.selection.firstObject;
    if (!key || CGRectIsEmpty(self.board)) { self.status.text = @"请先选择这一行中的一个按键。"; return; }
    CGRect anchor = [self frameFor:key];
    self.selection = [NSMutableOrderedSet orderedSetWithObject:key];
    for (WTPreviewKeyButton *button in self.canvas.keyButtons) {
        CGRect box = [self frameFor:button.keyID];
        if (fabs(CGRectGetMidY(box) - CGRectGetMidY(anchor)) <= MIN(box.size.height, anchor.size.height) * .35)
            [self.selection addObject:button.keyID];
    }
    self.multi.selected = YES;
    [self sync];
}

- (void)storeLayout:(NSDictionary *)layout {
    NSMutableDictionary *style = [self.document.style mutableCopy];
    NSMutableDictionary *parts = [style[WTSkinParts] mutableCopy];
    parts[@"layout"] = layout;
    style[WTSkinParts] = [parts copy];
    NSError *error = nil;
    BOOL ok = [self.document edit:[style copy] error:&error];
    [self renderPanel];
    if (!ok) WTSkinMessage(self, @"布局未保存", error.localizedDescription);
}

- (void)undoEdit {
    NSError *error = nil;
    if (![self.document undo:&error]) WTSkinMessage(self, @"无法撤销", error.localizedDescription);
    [self renderPanel];
}
- (void)redoEdit {
    NSError *error = nil;
    if (![self.document redo:&error]) WTSkinMessage(self, @"无法重做", error.localizedDescription);
    [self renderPanel];
}

- (void)reject:(NSString *)message {
    [self renderPanel];
    self.status.text = message;
}

// Frames in the editor are post-swap. Store pre-swap positions so a saved swap is
// applied exactly once. Hit areas follow the actual input key, independently.
- (NSDictionary *)layoutWithChanges:(NSDictionary<NSString *, NSValue *> *)changes touch:(BOOL)touch whole:(BOOL)whole {
    NSMutableDictionary *component = [WTSkinCapturePart(@"layout", self.settings) mutableCopy];
    NSString *field = touch ? WTKeyHitAreas : WTKeyLayouts;
    NSMutableDictionary *panels = [component[field] mutableCopy] ?: [NSMutableDictionary new];
    NSMutableDictionary *entries = [panels[self.panel] mutableCopy] ?: [NSMutableDictionary new];
    NSArray *keys = [self.display[@"frames"] allKeys];
    if (whole) [entries removeAllObjects];
    else for (NSString *key in self.selection) {
        NSString *storage = touch ? key : self.display[@"sources"][key] ?: key;
        for (NSString *old in entries.allKeys)
            if ([WTLiveKey(old, keys) isEqual:storage]) [entries removeObjectForKey:old];
        if (!changes[key]) continue;
        CGRect bounds = touch ? [self frameFor:key] : self.board;
        CGRect rect = WTLayoutNormalize(changes[key].CGRectValue, bounds);
        CGFloat x = MAX(0, rect.origin.x), y = MAX(0, rect.origin.y);
        if (rect.origin.x < -.000001 || rect.origin.y < -.000001) return nil;
        rect.origin = CGPointMake(x, y);
        NSArray *values = WTKeyLayoutRectValues(rect);
        if (CGRectIsNull(WTKeyLayoutRect(values))) return nil;
        if (touch && CGRectEqualToRect(bounds, changes[key].CGRectValue)) continue;
        entries[storage] = values;
    }
    panels[self.panel] = entries.count ? [entries copy] : nil;
    component[field] = (panels.count || !touch) ? [panels copy] : nil;
    return [component copy];
}

- (void)resetKind:(NSInteger)kind {
    if (kind == 3) { [self storeLayout:nil]; return; }
    if (kind != 2 && !self.selection.count) { self.status.text = @"请先选择按键。"; return; }
    NSDictionary *layout = [self layoutWithChanges:nil touch:kind == 1 whole:kind == 2];
    if (kind == 2) {
        NSMutableDictionary *next = [layout mutableCopy];
        NSMutableDictionary *hits = [next[WTKeyHitAreas] mutableCopy];
        [hits removeObjectForKey:self.panel];
        next[WTKeyHitAreas] = hits.count ? [hits copy] : nil;
        NSMutableDictionary *removed = [next[WTKeyRemovals] mutableCopy];
        [removed removeObjectForKey:self.panel];
        next[WTKeyRemovals] = removed.count ? [removed copy] : nil;
        layout = next;
    }
    if (layout && kind == 0 && [self.display[@"geometryOK"] boolValue] &&
        ![WTPreviewGeometry(self.display, self.panel, layout)[@"geometryOK"] boolValue]) {
        [self reject:@"还原后会与其他键重叠。请同时选择相关按键，或还原本面板。"];
        return;
    }
    if (layout) [self storeLayout:layout];
}

- (void)commitFrames:(NSDictionary<NSString *, NSValue *> *)changes {
    if (!changes.count || CGRectIsEmpty(self.board)) return;
    BOOL changed = NO;
    for (NSString *key in changes) {
        if (!CGRectEqualToRect(changes[key].CGRectValue, [self targetFor:key])) { changed = YES; break; }
    }
    if (!changed) { [self renderPanel]; return; }
    if (self.touchMode) {
        for (NSString *key in changes)
            if (self.settings[WTKeyReplacementText][self.panel][key] || self.settings[WTKeyAppearance][self.panel][key][@"action"]) {
                [self reject:@"选区含替换键，不能单独修改其触摸区域。"];
                return;
            }
    }
    NSDictionary *layout = [self layoutWithChanges:changes touch:self.touchMode whole:NO];
    if (!layout || ![WTSkinCapturePart(@"layout", layout) isEqual:layout]) {
        [self reject:@"调整超出范围，已保留原布局。"];
        return;
    }
    if (!self.touchMode) {
        NSDictionary *resolved = WTPreviewGeometry(self.display, self.panel, layout);
        if (![resolved[@"geometryOK"] boolValue]) {
            [self reject:@"按键重叠、越界或尺寸过小。请先腾出空间再调整。"];
            return;
        }
        for (NSString *key in changes) {
            CGRect actual = WTLayoutScale(WTKeyLayoutRect(resolved[@"frames"][key]), self.board);
            CGRect wanted = changes[key].CGRectValue;
            if (fabs(actual.origin.x - wanted.origin.x) > .01 || fabs(actual.origin.y - wanted.origin.y) > .01 ||
                fabs(actual.size.width - wanted.size.width) > .01 || fabs(actual.size.height - wanted.size.height) > .01) {
                [self reject:@"调整与已设置的换位冲突，已保留原布局。"];
                return;
            }
        }
    }
    [self storeLayout:layout];
}

- (void)alignSelection:(NSInteger)index {
    if (self.selection.count < 2 || self.touchMode || CGRectIsEmpty(self.board)) return;
    CGRect anchor = [self frameFor:self.selection.firstObject];
    NSMutableDictionary *changes = [NSMutableDictionary new];
    if (index >= 9) {
        if (self.selection.count < 3) { self.status.text = @"等间距至少需要三个键。"; return; }
        BOOL vertical = index == 10;
        NSArray *keys = [self.selection.array sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
            CGRect left = [self frameFor:a], right = [self frameFor:b];
            return [@(vertical ? left.origin.y : left.origin.x) compare:@(vertical ? right.origin.y : right.origin.x)];
        }];
        CGRect first = [self frameFor:keys.firstObject], last = [self frameFor:keys.lastObject];
        CGFloat start = vertical ? first.origin.y : first.origin.x;
        CGFloat room = (vertical ? CGRectGetMaxY(last) : CGRectGetMaxX(last)) - start;
        for (NSString *key in keys) {
            CGRect frame = [self frameFor:key];
            room -= vertical ? frame.size.height : frame.size.width;
        }
        CGFloat spacing = room / (keys.count - 1);
        if (spacing < -.01) { self.status.text = @"空间不足，请先缩小选中键。"; return; }
        for (NSString *key in keys) {
            CGRect rect = [self frameFor:key];
            if (vertical) rect.origin.y = start; else rect.origin.x = start;
            changes[key] = [NSValue valueWithCGRect:rect];
            start += (vertical ? rect.size.height : rect.size.width) + spacing;
        }
    } else for (NSString *key in self.selection) {
        CGRect rect = [self frameFor:key];
        switch (index) {
            case 0: rect.origin.x = anchor.origin.x; break;
            case 1: rect.origin.x = CGRectGetMidX(anchor) - rect.size.width/2; break;
            case 2: rect.origin.x = CGRectGetMaxX(anchor) - rect.size.width; break;
            case 3: rect.origin.y = anchor.origin.y; break;
            case 4: rect.origin.y = CGRectGetMidY(anchor) - rect.size.height/2; break;
            case 5: rect.origin.y = CGRectGetMaxY(anchor) - rect.size.height; break;
            case 6: rect.size.width = anchor.size.width; break;
            case 7: rect.size.height = anchor.size.height; break;
            case 8: rect.size = anchor.size; break;
        }
        changes[key] = [NSValue valueWithCGRect:rect];
    }
    [self commitFrames:changes];
}

static CGFloat WTSnapOffset(CGFloat current, CGFloat target, CGFloat best) {
    CGFloat shift = target - current;
    return fabs(shift) < fabs(best) ? shift : best;
}

- (CGPoint)snapDelta:(CGPoint)delta {
    CGRect box = CGRectNull;
    for (NSString *name in self.selection) box = CGRectUnion(box, [self frameFor:name]);
    CGFloat dx = 3.01, dy = 3.01;
    for (NSString *key in [self.display[@"frames"] allKeys]) {
        if ([self.selection containsObject:key]) continue;
        CGRect other = [self frameFor:key];
        CGFloat xs[] = {CGRectGetMinX(other), CGRectGetMidX(other), CGRectGetMaxX(other)};
        CGFloat ys[] = {CGRectGetMinY(other), CGRectGetMidY(other), CGRectGetMaxY(other)};
        for (int i = 0; i < 3; i++) {
            dx = WTSnapOffset(CGRectGetMaxX(box)+delta.x, xs[i], dx);
            dy = WTSnapOffset(CGRectGetMaxY(box)+delta.y, ys[i], dy);
            if (!self.resizing) {
                dx = WTSnapOffset(box.origin.x+delta.x, xs[i], dx);
                dy = WTSnapOffset(box.origin.y+delta.y, ys[i], dy);
            }
        }
    }
    if (fabs(dx) <= 3 && fabs(delta.x) > .01) delta.x += dx;
    if (fabs(dy) <= 3 && fabs(delta.y) > .01) delta.y += dy;
    return delta;
}

- (NSDictionary *)moved:(CGPoint)delta snap:(BOOL)snap {
    if (CGRectIsEmpty(self.board) || !self.selection.count) return @{};
    if (snap && self.snap.selected && !self.touchMode) delta = [self snapDelta:delta];
    if (!self.touchMode) {
        CGRect group = CGRectNull;
        for (NSString *key in self.selection) group = CGRectUnion(group, [self frameFor:key]);
        delta.x = MIN(delta.x, self.board.size.width - CGRectGetMaxX(group));
        delta.y = MIN(delta.y, self.board.size.height - CGRectGetMaxY(group));
        if (!self.resizing) {
            delta.x = MAX(delta.x, -group.origin.x);
            delta.y = MAX(delta.y, -group.origin.y);
        }
    }
    NSMutableDictionary *frames = [NSMutableDictionary new];
    for (NSString *key in self.selection) {
        CGRect rect = [self targetFor:key];
        if (self.resizing) {
            rect.size.width += delta.x;
            rect.size.height += delta.y;
            if (self.touchMode) {
                CGRect keyFrame = [self frameFor:key];
                rect.size.width = MIN(keyFrame.size.width, MAX(rect.size.width, MAX(18, keyFrame.size.width/2)));
                rect.size.height = MIN(keyFrame.size.height, MAX(rect.size.height, MAX(22, keyFrame.size.height/2)));
                CGRect old = [self targetFor:key];
                rect.origin = CGPointMake(CGRectGetMidX(old)-rect.size.width/2, CGRectGetMidY(old)-rect.size.height/2);
            } else {
                rect.size.width = MAX(18, rect.size.width);
                rect.size.height = MAX(22, rect.size.height);
            }
        } else rect = CGRectOffset(rect, delta.x, delta.y);
        if (self.touchMode) {
            CGRect bounds = [self frameFor:key];
            rect.origin.x = MAX(bounds.origin.x, MIN(rect.origin.x, CGRectGetMaxX(bounds)-rect.size.width));
            rect.origin.y = MAX(bounds.origin.y, MIN(rect.origin.y, CGRectGetMaxY(bounds)-rect.size.height));
        }
        frames[key] = [NSValue valueWithCGRect:rect];
    }
    return [frames copy];
}

- (void)nudge:(UIButton *)sender {
    if (!self.selection.count) { self.status.text = @"请先选择按键。"; return; }
    CGPoint delta = CGPointMake(sender.tag == 0 ? -1 : sender.tag == 3 ? 1 : 0,
                                sender.tag == 1 ? -1 : sender.tag == 2 ? 1 : 0);
    [self commitFrames:[self moved:delta snap:NO]];
}

- (WTPreviewKeyButton *)draggedKey {
    CGPoint p = [self.drag locationInView:self.canvas];
    CGPoint motion = [self.drag translationInView:self.canvas];
    p.x -= motion.x;
    p.y -= motion.y;
    for (WTPreviewKeyButton *key in self.canvas.keyButtons)
        if (CGRectContainsPoint(key.frame, p)) return key;
    return nil;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    return gesture != self.drag || (!CGRectIsEmpty(self.board) && self.draggedKey != nil);
}

- (void)pan:(UIPanGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateCancelled || gesture.state == UIGestureRecognizerStateFailed) {
        [self renderPanel];
        return;
    }
    if (gesture.state == UIGestureRecognizerStateBegan) {
        NSString *key = self.draggedKey.keyID;
        if (!key) return;
        if (![self.selection containsObject:key]) {
            if (!self.multi.selected) [self.selection removeAllObjects];
            [self.selection addObject:key];
        }
        [self sync];
    }
    CGSize size = self.canvas.bounds.size;
    if (size.width <= 0 || size.height <= 0) return;
    CGPoint delta = [gesture translationInView:self.canvas];
    delta.x *= self.board.size.width / size.width;
    delta.y *= self.board.size.height / size.height;
    self.pending = [self moved:delta snap:YES];
    if (gesture.state == UIGestureRecognizerStateEnded) {
        [self commitFrames:self.pending];
        return;
    }
    if (self.touchMode) [self updateOutline];
    else {
        for (WTPreviewKeyButton *button in self.canvas.keyButtons) {
            NSValue *value = self.pending[button.keyID];
            if (value) button.normalizedFrame = WTLayoutNormalize(value.CGRectValue, self.board);
        }
        [self.canvas setNeedsLayout];
    }
    if (self.selection.count) [self showFrame:self.pending[self.selection.firstObject].CGRectValue];
}
@end
