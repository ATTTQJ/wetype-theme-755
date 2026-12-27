#import "WTKeyLegends.h"
#import "WTTheme.h"
#import <objc/runtime.h>
#import <math.h>

NSDictionary *WTLegendDefaults(NSString *role) {
    static NSDictionary *defaults;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        defaults = @{@"main":@{@"x":@50, @"y":@50, @"size":@18},
                     @"hint":@{@"x":@75, @"y":@20, @"size":@9},
                     @"extra":@{@"x":@25, @"y":@80, @"size":@9}};
    });
    return defaults[role];
}

static UIFont *WTLegendFont(NSDictionary *settings, NSString *face, CGFloat size) {
    if ([face isEqual:@"mono"]) return [UIFont monospacedSystemFontOfSize:size weight:UIFontWeightMedium];
    if ([face isEqual:@"bold"]) return [UIFont boldSystemFontOfSize:size];
    if ([face isEqual:@"heavy"]) return [UIFont systemFontOfSize:size weight:UIFontWeightHeavy];
    UIFont *base = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    if ([face isEqual:@"rounded"]) return WTFontWithChoice(base, 2);
    return [face isEqual:@"system"] ? base : WTThemeFont(settings, base);
}

@interface WTLegendOverlay : UIView
@property(nonatomic, strong) NSMutableDictionary<NSString *, UILabel *> *labels;
@property(nonatomic, copy) NSArray *signature;
@property(nonatomic) WTLegendMask maskBits;
@end
@implementation WTLegendOverlay
@end

static BOOL WTDrawLegend(WTLegendOverlay *overlay, NSDictionary *settings, NSString *role,
                         NSDictionary *part, NSString *native, UIColor *ink, BOOL dark) {
    UILabel *label = overlay.labels[role];
    NSString *text = part[@"text"] ?: native;
    BOOL hide = [part[@"hidden"] boolValue];
    if (!part || hide || ![text isKindOfClass:NSString.class] || !text.length) {
        label.hidden = YES;
        return hide;
    }
    if ([part[@"case"] isEqual:@"upper"]) text = text.uppercaseString;
    if ([part[@"case"] isEqual:@"lower"]) text = text.lowercaseString;
    if (!label) {
        label = [UILabel new];
        label.isAccessibilityElement = NO;
        label.textAlignment = NSTextAlignmentCenter;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = .35;
        label.baselineAdjustment = UIBaselineAdjustmentAlignCenters;
        [overlay addSubview:label];
        overlay.labels[role] = label;
    }
    NSDictionary *defaults = WTLegendDefaults(role);
    CGSize size = overlay.bounds.size;
    CGFloat fontSize = [(part[@"size"] ?: defaults[@"size"]) doubleValue];
    label.font = WTLegendFont(settings, part[@"font"], MIN(fontSize, size.height * .82));
    label.text = text;
    label.hidden = NO;
    UIColor *color = WTColorFromComponents(part[dark ? @"dark" : @"light"]);
    label.textColor = color ?: ([role isEqual:@"main"] ? ink : [ink colorWithAlphaComponent:.55]);
    CGSize measured = label.intrinsicContentSize;
    CGFloat width = MIN(size.width, ceil(measured.width) + 2);
    CGFloat height = MIN(size.height, ceil(measured.height));
    CGFloat x = [(part[@"x"] ?: defaults[@"x"]) doubleValue] * size.width / 100;
    CGFloat y = [(part[@"y"] ?: defaults[@"y"]) doubleValue] * size.height / 100;
    label.frame = CGRectMake(MIN(MAX(x - width/2, 0), size.width - width),
                             MIN(MAX(y - height/2, 0), size.height - height), width, height);
    return YES;
}

static char WTLegendOverlayKey;

void WTSetLegendsHidden(UIView *host, BOOL hidden) {
    WTLegendOverlay *overlay = objc_getAssociatedObject(host, &WTLegendOverlayKey);
    if (overlay && overlay.hidden != hidden) overlay.hidden = hidden;
}

WTLegendMask WTUpdateKeyLegends(UIView *host, CGRect frame, NSDictionary *legend, NSDictionary *settings,
                                 NSString *main, NSString *hint, UIColor *tint, BOOL dark) {
    WTLegendOverlay *overlay = objc_getAssociatedObject(host, &WTLegendOverlayKey);
    if (!legend.count || frame.size.width < 4 || frame.size.height < 4) {
        if (overlay) {
            [overlay removeFromSuperview];
            objc_setAssociatedObject(host, &WTLegendOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return 0;
    }
    if (!overlay) {
        overlay = [WTLegendOverlay new];
        overlay.labels = [NSMutableDictionary new];
        overlay.userInteractionEnabled = NO;
        overlay.accessibilityElementsHidden = YES;
        overlay.clipsToBounds = YES;
        objc_setAssociatedObject(host, &WTLegendOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (overlay.superview != host) [host addSubview:overlay];
    if (!CGRectEqualToRect(overlay.frame, frame)) overlay.frame = frame;
    UIColor *ink = [tint isKindOfClass:UIColor.class] ? tint : (dark ? UIColor.whiteColor : UIColor.blackColor);
    // The native title can change with Shift or the active return-key state.
    NSArray *signature = @[legend, main ?: @"", hint ?: @"", ink, @(dark), [NSValue valueWithCGSize:frame.size],
                           settings[WTFont] ?: @0, settings[WTFontAsset] ?: @{}, settings[WTRevision] ?: @"",
                           @(WTThemeFontGeneration())];
    if ([overlay.signature isEqual:signature]) return overlay.maskBits;
    WTLegendMask mask = 0;
    if (WTDrawLegend(overlay, settings, @"main", legend[@"main"], main, ink, dark)) mask |= WTLegendMain;
    if (WTDrawLegend(overlay, settings, @"hint", legend[@"hint"], hint, ink, dark)) mask |= WTLegendHint;
    WTDrawLegend(overlay, settings, @"extra", legend[@"extra"], nil, ink, dark);
    overlay.signature = signature;
    overlay.maskBits = mask;
    return mask;
}
