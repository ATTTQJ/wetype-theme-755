#import "WTSkinEditorUI.h"
#import "WTSkinSurface.h"
#import "WTTheme.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <math.h>

@interface WTSkinLayerEditor () <UIDocumentPickerDelegate, UIColorPickerViewControllerDelegate, UIGestureRecognizerDelegate>
@property(nonatomic, copy) NSString *slot;
@property(nonatomic) NSInteger index;
@property(nonatomic, strong) UIButton *list;
@property(nonatomic, strong) UIStackView *addRow;
@property(nonatomic, strong) UIStackView *editRow;
@property(nonatomic, strong) UIStackView *orderRow;
@property(nonatomic, strong) UIBarButtonItem *undoButton;
@property(nonatomic, strong) UIBarButtonItem *redoButton;
@property(nonatomic, strong) UISegmentedControl *metric;
@property(nonatomic, strong) UISlider *slider;
@property(nonatomic, strong) UIStackView *metricRow;
@property(nonatomic, strong) UILabel *value;
@property(nonatomic, strong) NSMutableSet<UIGestureRecognizer *> *tracking;
@property(nonatomic, copy) NSDictionary *original;
@property(nonatomic) BOOL cancelled;
@property(nonatomic) BOOL importing;
@end

@implementation WTSkinLayerEditor
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"自由图层";
    self.index = -1;
    self.tracking = [NSMutableSet new];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.undoButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemUndo target:self action:@selector(history:)];
    self.redoButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRedo target:self action:@selector(history:)];
    self.navigationItem.rightBarButtonItems = @[self.redoButton, self.undoButton];
    self.canvas.multipleTouchEnabled = YES;
    self.canvas.imageDirectory = self.document.imageDirectory;
    self.contentStack.spacing = 10;
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(transformLayer:)];
    pan.maximumNumberOfTouches = 1;
    for (UIGestureRecognizer *gesture in @[pan,
        [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(transformLayer:)],
        [[UIRotationGestureRecognizer alloc] initWithTarget:self action:@selector(transformLayer:)],
        [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]]) {
        gesture.delegate = self;
        [self.canvas addGestureRecognizer:gesture];
    }
    UIScrollView *scroll = (UIScrollView *)self.contentStack.superview;
    if ([scroll isKindOfClass:UIScrollView.class]) [scroll.panGestureRecognizer requireGestureRecognizerToFail:pan];

    self.list = WTSkinButton(@"图层列表", self, nil);
    self.list.showsMenuAsPrimaryAction = YES;
    [self.contentStack addArrangedSubview:self.list];
    self.addRow = WTSkinRow(@[WTSkinButton(@"＋ 图片", self, @selector(addImage)),
                              WTSkinButton(@"＋ 文字", self, @selector(addText)),
                              WTSkinButton(@"复制", self, @selector(duplicate))]);
    [self.contentStack addArrangedSubview:self.addRow];
    self.orderRow = WTSkinRow(@[WTSkinButton(@"上移一层", self, @selector(raiseLayer)),
                                WTSkinButton(@"下移一层", self, @selector(lowerLayer)),
                                WTSkinButton(@"居中", self, @selector(centerLayer)),
                                WTSkinButton(@"删除", self, @selector(deleteLayer))]);
    [self.contentStack addArrangedSubview:self.orderRow];
    self.editRow = WTSkinRow(@[WTSkinButton(@"编辑文字", self, @selector(editText)),
                               WTSkinButton(@"文字颜色", self, @selector(chooseColor))]);
    [self.contentStack addArrangedSubview:self.editRow];
    self.metric = [[UISegmentedControl alloc] initWithItems:@[@"大小", @"旋转", @"不透明度", @"横向", @"纵向"]];
    self.metric.selectedSegmentIndex = 0;
    [self.metric addTarget:self action:@selector(syncMetric) forControlEvents:UIControlEventValueChanged];
    [self.contentStack addArrangedSubview:self.metric];
    self.value = [UILabel new];
    self.value.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightMedium];
    [self.value.widthAnchor constraintEqualToConstant:68].active = YES;
    self.slider = WTSkinSlider();
    [self.slider addTarget:self action:@selector(moveSlider) forControlEvents:UIControlEventValueChanged];
    [self.slider addTarget:self action:@selector(finishSlider) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    [self.slider addTarget:self action:@selector(syncLayers) forControlEvents:UIControlEventTouchCancel];
    UIStackView *row = WTSkinRow(@[self.value, self.slider]);
    row.distribution = UIStackViewDistributionFill;
    self.metricRow = WTSkinNumberRow(self, row, self.slider);
    [self.contentStack addArrangedSubview:self.metricRow];
    UILabel *note = [UILabel new];
    note.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    note.textColor = UIColor.secondaryLabelColor;
    note.numberOfLines = 0;
    note.text = @"图层叠在按键上方，每个面板的浅色和深色各可添加 12 层。拖动图层移动，双指缩放或旋转。已自动保存到草稿，返回后点「应用」更新键盘。";
    [self.contentStack addArrangedSubview:note];
}

- (void)renderPanel {
    [self.tracking removeAllObjects];
    self.original = nil;
    self.settings = WTSkinMergedSettings(self.settings ?: WTDefaults(), self.document.style) ?: self.document.style;
    self.parentEditor.panel = self.panel;
    self.parentEditor.appearance.selectedSegmentIndex = self.appearance.selectedSegmentIndex;
    self.parentEditor.pressState.selectedSegmentIndex = self.pressState.selectedSegmentIndex;
    [super renderPanel];
    for (UIView *key in self.canvas.keyButtons) key.userInteractionEnabled = NO;
    NSString *slot = WTLayerSlot(self.panel, self.appearance.selectedSegmentIndex == 1);
    if (![slot isEqual:self.slot]) self.index = -1;
    self.slot = slot;
    [self syncLayers];
}

- (NSDictionary *)selectedItem {
    return (NSUInteger)self.index < self.canvas.decorations.count ? self.canvas.decorations[self.index] : nil;
}

- (void)syncLayers {
    NSArray *items = self.document.style[WTSkinLayers][self.slot] ?: @[];
    self.canvas.decorations = items;
    if ((NSUInteger)self.index >= items.count) self.index = (NSInteger)items.count - 1;
    self.canvas.selectedDecoration = @(self.index);
    [self.canvas setNeedsLayout];
    BOOL active = self.index >= 0;
    self.undoButton.enabled = !self.importing && self.document.canUndo;
    self.redoButton.enabled = !self.importing && self.document.canRedo;
    self.editRow.hidden = !self.selectedItem[@"text"];
    self.orderRow.hidden = !active;
    self.metric.hidden = self.metricRow.hidden = !active;
    for (UIButton *button in self.addRow.arrangedSubviews)
        button.enabled = items.count < WTSkinLayerLimit && (active || button != self.addRow.arrangedSubviews.lastObject);
    ((UIButton *)self.orderRow.arrangedSubviews[0]).enabled = self.index + 1 < (NSInteger)items.count;
    ((UIButton *)self.orderRow.arrangedSubviews[1]).enabled = self.index > 0;
    self.status.text = self.importing ? @"正在导入图片…" : active ?
        [NSString stringWithFormat:@"已选第 %ld 层，共 %lu 层。可从列表选择被遮挡的图层。", (long)self.index+1, (unsigned long)items.count] :
        @"添加图片或文字，在键盘上布置装饰。";
    __weak typeof(self) owner = self;
    NSMutableArray *actions = [NSMutableArray new];
    UIButtonConfiguration *config = self.list.configuration;
    for (NSInteger i = (NSInteger)items.count - 1; i >= 0; i--) {
        NSString *name = items[i][@"text"] ?: @"图片";
        NSString *title = [NSString stringWithFormat:@"%ld · %@", (long)i+1, name];
        UIAction *action = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(__unused UIAction *sender) {
            owner.index = i;
            [owner syncLayers];
        }];
        if (self.index == i) {
            action.state = UIMenuElementStateOn;
            config.title = title;
        }
        [actions addObject:action];
    }
    config.titleLineBreakMode = NSLineBreakByTruncatingTail;
    config.image = [UIImage systemImageNamed:@"chevron.down"];
    config.imagePadding = 8;
    config.imagePlacement = NSDirectionalRectEdgeTrailing;
    self.list.configuration = config;
    self.list.menu = [UIMenu menuWithTitle:@"从上到下" children:actions];
    self.list.hidden = !active;
    [self syncMetric];
}

- (BOOL)saveItems:(NSArray *)items select:(NSInteger)index {
    NSError *error = nil;
    BOOL ok = [self.document setLayers:items forSlot:self.slot error:&error];
    if (ok) self.index = index;
    [self syncLayers];
    if (!ok) WTSkinMessage(self, @"图层未保存", error.localizedDescription);
    return ok;
}

- (void)history:(UIBarButtonItem *)sender {
    NSError *error = nil;
    BOOL ok = sender == self.undoButton ? [self.document undo:&error] : [self.document redo:&error];
    [self renderPanel];
    if (!ok) WTSkinMessage(self, @"无法更新草稿", error.localizedDescription);
}

- (void)previewChanges:(NSDictionary *)changes {
    if (!self.selectedItem) return;
    NSMutableDictionary *item = [self.selectedItem mutableCopy];
    [item addEntriesFromDictionary:changes];
    NSMutableArray *items = [self.canvas.decorations mutableCopy];
    items[self.index] = [item copy];
    self.canvas.decorations = items;
    WTUpdateSkinLayers(self.canvas.layer, items, self.canvas.imageDirectory, self.index);
}

- (void)commitPreview {
    [self saveItems:self.canvas.decorations select:self.index];
}

- (NSString *)metricName {
    return @[@"size", @"angle", @"opacity", @"x", @"y"][self.metric.selectedSegmentIndex];
}

- (void)syncMetric {
    if (!self.selectedItem) return;
    NSInteger index = self.metric.selectedSegmentIndex;
    self.slider.accessibilityLabel = [self.metric titleForSegmentAtIndex:index];
    self.slider.minimumValue = index == 1 ? -180 : index == 0 ? 4 : 0;
    self.slider.maximumValue = index == 1 ? 180 : index == 0 ? 150 : 100;
    self.slider.value = [self.selectedItem[self.metricName] doubleValue] * (index == 1 ? 1 : 100);
    WTSkinNumberSpec(self.slider, index == 1 ? @"°" : @"%", @[@"28%", @"0°", @"100%", @"50%", @"50%"][index], 1);
    self.value.text = [NSString stringWithFormat:@"%.0f%@", self.slider.value, index == 1 ? @"°" : @"%"];
}

- (void)finishSlider {
    CGFloat amount = round(self.slider.value);
    [self previewChanges:@{self.metricName:@(self.metric.selectedSegmentIndex == 1 ? amount : amount/100)}];
    [self commitPreview];
}
- (void)moveSlider {
    CGFloat amount = round(self.slider.value);
    BOOL angle = self.metric.selectedSegmentIndex == 1;
    self.value.text = [NSString stringWithFormat:@"%.0f%@", amount, angle ? @"°" : @"%"];
    if (!WTSkinPreviewTick(self.slider)) return;
    [self previewChanges:@{self.metricName:@(angle ? amount : amount/100)}];
    if (!self.slider.tracking) [self commitPreview];
}

- (void)tap:(UITapGestureRecognizer *)tap {
    NSInteger hit = WTSkinLayerAtPoint(self.canvas.layer, [tap locationInView:self.canvas], -1);
    if (hit >= 0) { self.index = hit; [self syncLayers]; }
}

- (NSInteger)panTarget:(UIPanGestureRecognizer *)pan {
    CGPoint point = [pan locationInView:self.canvas], delta = [pan translationInView:self.canvas];
    return WTSkinLayerAtPoint(self.canvas.layer, CGPointMake(point.x - delta.x, point.y - delta.y), self.index);
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (!self.selectedItem || self.slider.tracking || self.importing) return NO;
    if ([gesture isKindOfClass:UIPanGestureRecognizer.class])
        return [self panTarget:(UIPanGestureRecognizer *)gesture] >= 0;
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return gesture.view == self.canvas && other.view == self.canvas &&
        (([gesture isKindOfClass:UIPinchGestureRecognizer.class] && [other isKindOfClass:UIRotationGestureRecognizer.class]) ||
         ([gesture isKindOfClass:UIRotationGestureRecognizer.class] && [other isKindOfClass:UIPinchGestureRecognizer.class]));
}

// Simultaneous pinch and rotation produce a single undo entry. Never persist intermediate frames.
- (void)transformLayer:(UIGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        if (!self.tracking.count) {
            if ([gesture isKindOfClass:UIPanGestureRecognizer.class]) {
                NSInteger hit = [self panTarget:(UIPanGestureRecognizer *)gesture];
                if (hit < 0) return;
                self.index = hit;
                [self syncLayers];
            }
            self.original = self.selectedItem;
            self.cancelled = NO;
        }
        [self.tracking addObject:gesture];
    }
    if (![self.tracking containsObject:gesture]) return;
    if (gesture.state == UIGestureRecognizerStateCancelled || gesture.state == UIGestureRecognizerStateFailed) {
        self.cancelled = YES;
    } else if (!self.cancelled) {
        if ([gesture isKindOfClass:UIPanGestureRecognizer.class]) {
            CGPoint delta = [(UIPanGestureRecognizer *)gesture translationInView:self.canvas];
            CGSize size = self.canvas.bounds.size;
            CGFloat x = [self.original[@"x"] doubleValue] + delta.x/MAX(1, size.width);
            CGFloat y = [self.original[@"y"] doubleValue] + delta.y/MAX(1, size.height);
            [self previewChanges:@{@"x":@(MIN(1, MAX(0, x))), @"y":@(MIN(1, MAX(0, y)))}];
        } else if ([gesture isKindOfClass:UIPinchGestureRecognizer.class]) {
            CGFloat size = [self.original[@"size"] doubleValue] * ((UIPinchGestureRecognizer *)gesture).scale;
            [self previewChanges:@{@"size":@(MIN(1.5, MAX(.04, size)))}];
        } else {
            CGFloat angle = [self.original[@"angle"] doubleValue] + ((UIRotationGestureRecognizer *)gesture).rotation * 180/M_PI;
            [self previewChanges:@{@"angle":@(remainder(angle, 360))}];
        }
        [self syncMetric];
    }
    if (gesture.state >= UIGestureRecognizerStateEnded) {
        [self.tracking removeObject:gesture];
        if (!self.tracking.count) {
            self.original = nil;
            if (self.cancelled) [self syncLayers];
            else [self commitPreview];
        }
    }
}

- (BOOL)append:(NSDictionary *)content {
    if (self.canvas.decorations.count >= WTSkinLayerLimit) return NO;
    NSMutableDictionary *item = [@{@"x":@.5, @"y":@.5, @"size":@.28, @"angle":@0, @"opacity":@1} mutableCopy];
    [item addEntriesFromDictionary:content];
    NSArray *items = [self.canvas.decorations arrayByAddingObject:[item copy]];
    return [self saveItems:items select:(NSInteger)items.count - 1];
}

- (void)duplicate {
    NSMutableDictionary *item = [self.selectedItem mutableCopy];
    if (!item) return;
    for (NSString *key in @[@"x", @"y"]) {
        double pos = [item[key] doubleValue];
        item[key] = @(pos > .9 ? pos-.05 : pos+.05);
    }
    [self append:item];
}

- (void)reorder:(NSInteger)offset {
    NSMutableArray *items = [self.canvas.decorations mutableCopy];
    NSInteger target = self.index + offset;
    if (!self.selectedItem || (NSUInteger)target >= items.count) return;
    [items exchangeObjectAtIndex:self.index withObjectAtIndex:target];
    [self saveItems:items select:target];
}

- (void)raiseLayer { [self reorder:1]; }
- (void)lowerLayer { [self reorder:-1]; }
- (void)centerLayer { [self previewChanges:@{@"x":@.5, @"y":@.5}]; [self commitPreview]; }
- (void)deleteLayer {
    if (!self.selectedItem) return;
    NSMutableArray *items = [self.canvas.decorations mutableCopy];
    [items removeObjectAtIndex:self.index];
    [self saveItems:items select:self.index];
}

- (void)addImage {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *source = urls.firstObject;
    if (!source || self.importing) return;
    NSURL *directory = self.document.imageDirectory;
    NSString *slot = self.slot;
    self.importing = YES;
    self.view.userInteractionEnabled = NO;
    [self syncLayers];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSDictionary *asset = WTImportSkinImage(source, NO, directory, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.importing = NO;
            self.view.userInteractionEnabled = YES;
            BOOL visible = self.navigationController.topViewController == self && [self.slot isEqual:slot];
            if (visible) [self syncLayers];
            if (!asset) {
                if (visible) WTSkinMessage(self, @"无法添加图片", error.localizedDescription);
                return;
            }
            if (!visible || ![self append:@{@"file":asset[@"file"]}])
                [NSFileManager.defaultManager removeItemAtURL:[directory URLByAppendingPathComponent:asset[@"file"]] error:NULL];
        });
    });
}

- (void)addText { [self promptText:NO]; }
- (void)editText { [self promptText:YES]; }

- (void)promptText:(BOOL)edit {
    UIAlertController *dialog = [UIAlertController alertControllerWithTitle:edit ? @"编辑文字" : @"添加文字"
        message:@"请输入 1 到 64 个字符" preferredStyle:UIAlertControllerStyleAlert];
    [dialog addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"图层文字";
        if (edit) field.text = self.selectedItem[@"text"];
    }];
    [dialog addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakDialog = dialog;
    [dialog addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *text = [weakDialog.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!WTValidCaption(text)) {
            self.status.text = @"文字未保存，请输入 1 到 64 个字符。";
            return;
        }
        if (edit) {
            [self previewChanges:@{@"text":text}];
            [self commitPreview];
        } else {
            NSArray *ink = self.appearance.selectedSegmentIndex ? @[@1,@1,@1,@1] : @[@.08,@.15,@.22,@1];
            [self append:@{@"text":text, @"color":ink}];
        }
    }]];
    [self presentViewController:dialog animated:YES completion:nil];
}

- (void)chooseColor {
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.selectedColor = WTColorFromComponents(self.selectedItem[@"color"]) ?: UIColor.blackColor;
    picker.supportsAlpha = NO;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    NSArray *color = WTSkinRGBA(picker.selectedColor);
    if (self.selectedItem[@"text"] && color) {
        [self previewChanges:@{@"color":color}];
        [self commitPreview];
    }
}
@end
