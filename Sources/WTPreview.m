#import "WTTheme.h"

static UIButton *WTPreviewKey(NSDictionary *settings, BOOL dark, NSString *label,
                              NSString *slot, BOOL function) {
    UIButton *key = [UIButton buttonWithType:UIButtonTypeSystem];
    NSString *symbol = nil;
    for (NSArray *item in WTIconSlots()) {
        if ([item[0] isEqual:slot]) { symbol = item[2]; break; }
    }
    UIImage *image = WTThemeImage(settings, slot) ?: (symbol ? [UIImage systemImageNamed:symbol] : nil);
    if (image && !image.isSymbolImage) {
        CGSize fit = CGSizeMake(18, 18);
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:fit];
        image = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
            CGFloat ratio = MIN(fit.width / image.size.width, fit.height / image.size.height);
            CGSize scaled = CGSizeMake(image.size.width * ratio, image.size.height * ratio);
            [image drawInRect:CGRectMake((fit.width - scaled.width) / 2, (fit.height - scaled.height) / 2,
                                         scaled.width, scaled.height)];
        }];
    }
    UIColor *foreground = WTThemeColor(settings, dark, @"text");
    CGFloat radius = [settings[WTRadius] doubleValue];
    UIFont *font = WTThemeFont(settings, [UIFont systemFontOfSize:function ? 13 : 17 weight:UIFontWeightMedium]);
    key.accessibilityLabel = label;
    [key.heightAnchor constraintGreaterThanOrEqualToConstant:38].active = YES;
    key.configurationUpdateHandler = ^(UIButton *button) {
        UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
        UIBackgroundConfiguration *background = UIBackgroundConfiguration.clearConfiguration;
        background.cornerRadius = radius;
        background.backgroundColor = WTThemeColor(settings, dark, button.highlighted ? @"pressed" :
                                                   function ? @"function" : @"letter");
        config.background = background;
        config.contentInsets = NSDirectionalEdgeInsetsMake(0, 1, 0, 1);
        config.baseForegroundColor = foreground;
        if (image) {
            config.image = image;
            config.preferredSymbolConfigurationForImage =
                [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium];
        } else {
            config.title = label;
            config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
                NSMutableDictionary *updated = [attributes mutableCopy];
                updated[NSFontAttributeName] = font;
                return updated;
            };
        }
        button.configuration = config;
    };
    [key setNeedsUpdateConfiguration];
    return key;
}

static void WTPreviewAddRow(UIStackView *board, NSDictionary *settings, BOOL dark, NSArray *items) {
    UIStackView *row = [UIStackView new];
    row.distribution = UIStackViewDistributionFill;
    row.spacing = 3 + [settings[WTGap] doubleValue];
    UIButton *reference = nil;
    CGFloat referenceWeight = 1;
    for (id item in items) {
        NSString *label = [item isKindOfClass:NSString.class] ? item : item[0];
        NSString *slot = [item isKindOfClass:NSArray.class] ? item[1] : nil;
        CGFloat weight = [item isKindOfClass:NSArray.class] ? [item[2] doubleValue] : 1;
        UIButton *key = WTPreviewKey(settings, dark, label, slot, slot != nil);
        [row addArrangedSubview:key];
        if (reference) {
            [key.widthAnchor constraintEqualToAnchor:reference.widthAnchor
                                         multiplier:weight / referenceWeight].active = YES;
        } else {
            reference = key;
            referenceWeight = weight;
        }
    }
    [board addArrangedSubview:row];
}

UIView *WTKeyboardPreview(NSDictionary *settings, BOOL dark, BOOL nineKey) {
    UIStackView *board = [UIStackView new];
    board.axis = UILayoutConstraintAxisVertical;
    board.spacing = 4 + [settings[WTGap] doubleValue];
    board.layoutMarginsRelativeArrangement = YES;
    board.layoutMargins = UIEdgeInsetsMake(7, 6, 7, 6);
    board.layer.cornerRadius = 15;
    board.backgroundColor = WTThemeColor(settings, dark, @"background");
    NSArray *toolbar = @[@[@"品牌", @"brand", @1], @[@"候选词", @"", @4],
                        @[@"语音", @"voice", @1], @[@"剪贴板", @"clipboard", @1]];
    WTPreviewAddRow(board, settings, dark, toolbar);
    if (nineKey) {
        WTPreviewAddRow(board, settings, dark, @[@"1", @"2 ABC", @"3 DEF", @[@"删除", @"delete", @1]]);
        WTPreviewAddRow(board, settings, dark, @[@"4 GHI", @"5 JKL", @"6 MNO", @[@"确认", @"", @1]]);
        WTPreviewAddRow(board, settings, dark, @[@"7 PQRS", @"8 TUV", @"9 WXYZ", @[@"表情", @"emoji", @1]]);
    } else {
        WTPreviewAddRow(board, settings, dark, @[@"Q",@"W",@"E",@"R",@"T",@"Y",@"U",@"I",@"O",@"P"]);
        WTPreviewAddRow(board, settings, dark, @[@"A",@"S",@"D",@"F",@"G",@"H",@"J",@"K",@"L"]);
        WTPreviewAddRow(board, settings, dark, @[@[@"大小写",@"shiftOff",@1.4],@"Z",@"X",@"C",@"V",
                                                @"B",@"N",@"M",@[@"删除",@"delete",@1.4]]);
    }
    WTPreviewAddRow(board, settings, dark, @[@[@"123",@"",@1.25],@[@"表情",@"emoji",@1],
                                          @"，",@[@"空格",@"",@3.5],@[@"中英",@"language",@1.1],
                                          @[@"换行",@"",@1.6]]);
    return board;
}
