#import "WTGlass.h"
#import "WTKeyLegends.h"
#import "WTKeyAppearancePreview.h"
#import "WTSkinSurface.h"
#import "WTSkinMotion.h"
#import "WTTheme.h"
#import "WTKeyLayout.h"
#import "WTPreviewHintPolicy.h"
#import "WTPreviewChromePolicy.h"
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
        NSRange end = [trimmed rangeOfString:@"]"];
        if ([trimmed hasPrefix:@"["] && end.location != NSNotFound && end.location > 1) {
            // Shipped style.ini annotates section headers with trailing ; comments.
            NSString *key = [trimmed substringWithRange:NSMakeRange(1, end.location - 1)];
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

// Consume only static presentation data from the installed extension. State
// expressions, dynamic input and candidate content are not executed or sampled.
static NSDictionary *WTPreviewStyle(NSDictionary *styles, NSString *name, NSUInteger depth) {
    if (!name.length || depth > 5) return @{};
    NSDictionary *entry = styles[name];
    if (!entry) return @{};
    NSString *base = entry[@"INHERIT"] ?: entry[@"STY"];
    if (!base.length) return entry;
    NSMutableDictionary *result = [WTPreviewStyle(styles, base, depth+1) mutableCopy];
    [result addEntriesFromDictionary:entry];
    return result;
}

static NSString *WTPreviewLiteral(NSString *raw) {
    if (![raw isKindOfClass:NSString.class] || !raw.length || raw.length > 64 ||
        [raw hasPrefix:@"["] || [raw isEqual:@"dynamic"]) return nil;
    if ([raw hasPrefix:@"'"] && [raw hasSuffix:@"'"] && raw.length >= 2)
        raw = [raw substringWithRange:NSMakeRange(1, raw.length-2)];
    return raw.length ? raw : nil;
}

static UIColor *WTPreviewINIColor(NSString *pair, BOOL dark) {
    NSArray *parts = [pair componentsSeparatedByString:@","];
    NSString *hex = parts.count == 2 && dark ? parts.lastObject : parts.firstObject;
    if (![hex hasPrefix:@"#"] || (hex.length != 7 && hex.length != 9)) return nil;
    unsigned int rgba = 0;
    NSScanner *scan = [NSScanner scannerWithString:[hex substringFromIndex:1]];
    if (![scan scanHexInt:&rgba] || !scan.isAtEnd) return nil;
    if (hex.length == 7) rgba = (rgba << 8) | 255;
    return [UIColor colorWithRed:((rgba>>24)&255)/255.0 green:((rgba>>16)&255)/255.0
                            blue:((rgba>>8)&255)/255.0 alpha:(rgba&255)/255.0];
}

static NSDictionary *WTPreviewFromResources(NSString *name, NSBundle *bundle, NSDictionary *observed, NSDictionary *styles) {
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
    NSMutableDictionary *hints = [NSMutableDictionary new], *art = [NSMutableDictionary new];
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
        NSString *styleName = [entry[@"STY"] componentsSeparatedByString:@","].firstObject ?: @"STYLE_NORMAL";
        NSMutableDictionary *spec = [WTPreviewStyle(styles, styleName, 0) mutableCopy];
        [spec addEntriesFromDictionary:entry];
        art[key] = [spec copy];
        NSString *input = WTPreviewLiteral(spec[@"TITLE"]) ?: WTPreviewLiteral(spec[@"INPUT"]);
        keys[key] = [spec[@"INPUT"] isEqual:@"dynamic"] ? @"…" : WTPreviewKeyLabel(key, input);
        NSString *up = entry[@"UPTITLE"] ?: entry[@"UPINPUT"];
        up = WTPreviewLiteral(up);
        if (WTValidLegendText(up) && !(up.length > 1 && [up hasPrefix:@"("])) hints[key] = up;
        frames[key] = box;
    }
    return @{@"keys":keys, @"hints":hints, @"art":art, @"frames":frames, @"aspect":@(base[0] / base[1]),
             @"size":@[@(base[0]), @(base[1])]};
}

// Resolve the same base rectangles, linked offsets and swaps as the keyboard.
// Before 0.4.8 the catalog contained only already-adjusted frames.
NSDictionary *WTPreviewGeometry(NSDictionary *source, NSString *panel, NSDictionary *settings) {
    NSDictionary *base = source[@"native"];
    if (![base isKindOfClass:NSDictionary.class] || !base.count) return source;
    NSArray *size = source[@"size"];
    if (![size isKindOfClass:NSArray.class] || size.count != 2 ||
        ![size[0] isKindOfClass:NSNumber.class] || ![size[1] isKindOfClass:NSNumber.class]) return source;
    CGRect bounds = CGRectMake(0, 0, [size[0] doubleValue], [size[1] doubleValue]);
    if (CGRectIsEmpty(bounds) || !isfinite(bounds.size.width) || !isfinite(bounds.size.height)) return source;
    NSMutableDictionary *native = [NSMutableDictionary new];
    for (NSString *key in base) {
        CGRect rect = WTKeyLayoutRect(base[key]);
        if (!CGRectIsNull(rect)) native[key] = [NSValue valueWithCGRect:WTLayoutScale(rect, bounds)];
    }
    NSMutableDictionary *colors = [NSMutableDictionary new], *sources = [NSMutableDictionary new];
    NSDictionary *removed = WTLocalRemovals(settings[WTKeyRemovals][panel], native.allKeys);
    NSDictionary<NSString *, NSValue *> *resolved = WTVisibleKeyGeometry(bounds, panel, native,
        settings[WTKeyLayouts][panel], settings[WTLinkedKeyLayouts], settings[WTKeySwaps], nil, sources, colors, removed);
    NSMutableDictionary *result = [source mutableCopy];
    NSMutableDictionary *frames = [NSMutableDictionary new];
    for (NSString *key in resolved)
        frames[key] = WTKeyLayoutRectValues(WTLayoutNormalize(resolved[key].CGRectValue, bounds));
    result[@"geometryOK"] = @(resolved != nil);
    result[@"frames"] = resolved ? [frames copy] : base;
    result[@"colors"] = resolved ? [colors copy] : @{};
    result[@"sources"] = resolved ? [sources copy] : @{};
    return [result copy];
}

static NSDictionary *WTPreviewShadow(NSDictionary *settings, NSString *panel, NSString *key) {
    if (![settings[WTKeyShadowMode] boolValue]) return settings[WTGlobalKeyShadow];
    NSDictionary *keys = settings[WTKeyAppearance][panel];
    return keys[WTKeyShadowStorageKey(keys, key)][@"shadow"];
}

static UIColor *WTPreviewColorUsing(NSDictionary *settings, NSString *panel, NSString *key, NSString *role, BOOL dark, UIColor *native) {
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
    if (native) return native;
    if ([role isEqual:@"tint"]) return dark ? UIColor.whiteColor : UIColor.blackColor;
    if ([role isEqual:@"pressed"]) return [UIColor colorWithWhite:dark ? .50 : .72 alpha:1];
    CGFloat white = dark ? (function ? .25 : .37) : (function ? .83 : 1);
    return [UIColor colorWithWhite:white alpha:1];
}

UIColor *WTPreviewColor(NSDictionary *settings, NSString *panel, NSString *key, NSString *role, BOOL dark) {
    return WTPreviewColorUsing(settings, panel, key, role, dark, nil);
}

@class WTKeyboardPreviewEnvelope;
@interface WTKeyPreviewCanvas ()
@property(nonatomic) CGFloat sourcePointWidth;
@property(nonatomic,weak) WTKeyboardPreviewEnvelope *envelope;
@property(nonatomic, weak) NSLayoutConstraint *boardHeight;
- (void)invalidateKeyGeometry;
@end

// Full keyboard shell is a separate view. The draggable key/layer editor
// still owns exactly the old board coordinate space in WTKeyPreviewCanvas.
@interface WTKeyboardPreviewEnvelope : UIView
@property(nonatomic,strong) WTKeyPreviewCanvas *board;
@property(nonatomic,strong) UIView *mainHost;
@property(nonatomic,strong) UIView *header;
@property(nonatomic,copy) NSDictionary *geometry;
@property(nonatomic,copy) NSDictionary *settings;
@property(nonatomic,copy) NSDictionary *regions;
@property(nonatomic,strong) NSBundle *resourceBundle;
@property(nonatomic,copy) NSString *panelID;
@property(nonatomic) BOOL dark, activeCandidates;
@property(nonatomic) BOOL incompleteTools;
- (void)paintBackdrop;
- (void)reloadHeader;
@end

static CGRect WTChromeFrame(NSDictionary *geometry, NSString *key, CGRect bounds) {
    CGRect r = WTKeyLayoutRect(geometry[key]);
    return CGRectIsNull(r) ? CGRectZero : WTLayoutScale(r,bounds);
}

static NSDictionary *WTScaledRegion(NSDictionary *spec, CGFloat unit) {
    NSMutableDictionary *copy = [spec mutableCopy] ?: [NSMutableDictionary new];
    for (NSString *k in @[@"radius",@"inset",@"top",@"height",@"border"])
        if (copy[k]) copy[k] = @([copy[k] doubleValue] * unit);
    return copy;
}

// The native P artwork is two-tone (white/gray circle and colored glyph).
// Reproduce the keyboard's WTTintedLogo, never template the whole disk.
static UIImage *WTPreviewTintedLogo(UIImage *source,UIColor *tint) {
    if (!source || !tint) return source;
    CGImageRef cg=source.CGImage;
    size_t w=cg?CGImageGetWidth(cg):0,h=cg?CGImageGetHeight(cg):0;
    CGFloat r,g,b,a;
    if (!w || !h || w>512 || h>512 || ![tint getRed:&r green:&g blue:&b alpha:&a])
        return [source imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(NULL,w,h,8,4*w,cs,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return source;
    CGContextDrawImage(ctx,CGRectMake(0,0,w,h),cg);
    uint8_t *pixels=CGBitmapContextGetData(ctx);
    BOOL colored=NO;
    for (size_t i=0;i<w*h;i++) {
        uint8_t *p=pixels+i*4;
        if (p[3]>200 && MAX(p[0],MAX(p[1],p[2]))-MIN(p[0],MIN(p[1],p[2]))>40) { colored=YES; break; }
    }
    CGFloat ink=.299*r+.587*g+.114*b>.72?.12:1;
    for (size_t i=0;i<w*h;i++) {
        uint8_t *p=pixels+i*4; if (!p[3]) continue;
        CGFloat white=WTPreviewLogoTwoToneWeight(MIN(p[0],MIN(p[1],p[2])),p[3],colored);
        p[3]=(uint8_t)round(p[3]*a);
        p[0]=(uint8_t)round(p[3]*((1-white)*r+white*ink));
        p[1]=(uint8_t)round(p[3]*((1-white)*g+white*ink));
        p[2]=(uint8_t)round(p[3]*((1-white)*b+white*ink));
    }
    CGImageRef output=CGBitmapContextCreateImage(ctx);
    UIImage *image=output?[UIImage imageWithCGImage:output scale:source.scale orientation:source.imageOrientation]:source;
    if (output) CGImageRelease(output);
    CGContextRelease(ctx);
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static NSDictionary *WTReferenceChrome(NSDictionary *display, NSString *panel) {
    // Explicit fallback from the user's 1206x996 phone screenshot. These are
    // reference proportions, NOT a system height request or a measured device.
    NSArray *size = display[@"size"];
    CGFloat w = [size isKindOfClass:NSArray.class] && size.count == 2 && [size[0] isKindOfClass:NSNumber.class] ? [size[0] doubleValue] : 402;
    if (!isfinite(w) || w < 180 || w > 1200) w = 402;
    CGFloat ratio = [display[@"aspect"] doubleValue];
    if (!isfinite(ratio) || ratio < .8 || ratio > 5) ratio = 1/.56;
    CGFloat boardHeight = w/ratio;
    CGRect keysExtent = CGRectNull;
    for (id value in [display[@"frames"] allValues]) {
        CGRect r = WTKeyLayoutRect(value);
        if (!CGRectIsNull(r)) keysExtent = CGRectIsNull(keysExtent) ? r : CGRectUnion(keysExtent,r);
    }
    CGFloat fore=WTChromeRefFore(w,boardHeight,CGRectIsNull(keysExtent)?0:CGRectGetMinY(keysExtent));
    CGFloat bottom=WTChromeRefBottom(w,boardHeight,CGRectIsNull(keysExtent)?1:CGRectGetMaxY(keysExtent));
    CGFloat height = fore+boardHeight+bottom;
    CGFloat rowTop = MIN(fore*.35, 11*w/402), rowHeight = MAX(0,fore-rowTop);
    NSMutableDictionary *chrome = [@{@"size":@[@(w),@(height)],@"keys":@[@0,@(fore/height),@1,@(boardHeight/height)],
        @"main":@[@0,@0,@1,@1],@"header":@[@0,@0,@1,@(fore/height)],
        @"candidate":@[@0,@(rowTop/height),@1,@(rowHeight/height)],@"reference":@YES} mutableCopy];
    // Only the three tools actually visible in this supplied Chinese 26-key
    // screenshot. Other modes stay unobserved until the real keyboard opens.
    if ([panel isEqual:@"5"]) {
        CGFloat h = 34*w/402, y = MAX(0, MIN(fore-h, 34*w/402-h/2));
        chrome[@"tools"] = @[@{@"slot":@"brand",@"frame":@[@(.02),@(y/height),@(.13),@(h/height)]},
            @{@"slot":@"voice",@"frame":@[@(WTPreviewReferenceMicCenter()-.06),@(y/height),@(.12),@(h/height)]},
            @{@"slot":@"clipboard",@"frame":@[@(WTPreviewReferenceClipboardCenter()-.06),@(y/height),@(.12),@(h/height)]}];
    }
    return chrome;
}

@implementation WTKeyboardPreviewEnvelope {
    CALayer *_plate;
    NSArray *_backdropStamp, *_headerStamp;
    NSMutableArray<UIView *> *_headerViews;
    NSUInteger _headerCursor;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = .6;
        self.clipsToBounds = YES;
        _mainHost = [UIView new];
        _mainHost.userInteractionEnabled = NO;
        [self addSubview:_mainHost];
        _header = [UIView new]; _header.userInteractionEnabled = NO; _headerViews=[NSMutableArray new];
        [self addSubview:_header];
    }
    return self;
}
- (void)setBoard:(WTKeyPreviewCanvas *)board {
    _board = board; board.envelope = self;
    board.regionHeader = self.header; // compatibility: legacy background editor sees an external header
    board.backgroundColor = UIColor.clearColor;
    board.layer.cornerRadius = 0; board.layer.borderWidth = 0;
    [self insertSubview:board belowSubview:self.header];
}
- (CGFloat)unit {
    NSArray *size = self.geometry[@"size"];
    CGFloat width = size.count == 2 ? [size[0] doubleValue] : 0;
    return width > 0 && self.bounds.size.width > 0 ? self.bounds.size.width/width : 1;
}
- (void)didMoveToWindow {
    [super didMoveToWindow]; _backdropStamp=nil;
    if (!self.window) WTStopAmbient(self.mainHost.layer); else [self setNeedsLayout];
}
- (void)paintBackdrop {
    WTKeyPreviewCanvas *board = self.board;
    CGFloat unit = [self unit], radius = [(board.regionPanel[@"radius"] ?: @24) doubleValue]*unit;
    NSArray *stamp = @[[NSValue valueWithCGRect:self.mainHost.bounds],@(unit),@(self.dark),
        board.regionColor ?: NSNull.null, board.regionPanel ?: NSNull.null,
        board.surface ?: NSNull.null,board.material ?: NSNull.null,board.ambient ?: NSNull.null,
        board.imageDirectory ?: NSNull.null,@(board.glassMode),@(self.window != nil),
        @(UIAccessibilityIsReduceMotionEnabled()),@(UIAccessibilityIsReduceTransparencyEnabled()),
        @(NSProcessInfo.processInfo.lowPowerModeEnabled)];
    if ([_backdropStamp isEqual:stamp]) return;
    _backdropStamp=stamp;
    CGRect rect = WTRegionRect(self.mainHost.bounds,WTScaledRegion(board.regionPanel,unit),YES);
    radius = MIN(radius,MIN(rect.size.width,rect.size.height)/2);
    if (!_plate) { _plate=[CALayer layer]; _plate.cornerCurve=kCACornerCurveContinuous; [self.mainHost.layer insertSublayer:_plate atIndex:0]; }
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _plate.frame=rect; _plate.cornerRadius=radius; _plate.backgroundColor=board.regionColor.CGColor;
    [CATransaction commit];
    WTUpdateSkinSurface(_plate,board.surface,_plate.bounds,radius,board.imageDirectory);
    CALayer *effect=WTUpdateGlass(self.mainHost,board.glassMode,rect,radius,_plate);
    WTUpdateSkinMaterial(self.mainHost.layer,board.material,rect,radius,effect ?: _plate);
    WTUpdateAmbient(self.mainHost.layer,self.window ? board.ambient : nil,rect,radius,effect ?: _plate);
    WTRegionBorder(self.mainHost.layer,WTScaledRegion(board.regionPanel,unit),self.dark,rect,radius,effect ?: _plate);
}
- (NSDictionary *)assetSettings {
    if (!self.board.imageDirectory) return self.settings;
    NSMutableDictionary *settings=[self.settings mutableCopy] ?: [NSMutableDictionary new];
    settings[@"WTPreviewAssetDirectory"]=self.board.imageDirectory;
    return settings;
}
- (UIImage *)nativeIcon:(NSString *)name {
    return name.length && self.resourceBundle ? [UIImage imageNamed:name inBundle:self.resourceBundle compatibleWithTraitCollection:self.traitCollection] : nil;
}
- (UIView *)headerSubview:(Class)cls parent:(UIView *)parent frame:(CGRect)frame {
    NSUInteger index=_headerCursor++;
    UIView *view=index<_headerViews.count ? _headerViews[index] : nil;
    if (view && view.class != cls) { [view removeFromSuperview]; view=nil; }
    if (!view) {
        view=[cls new];
        view.userInteractionEnabled=NO;
        if (index<_headerViews.count) _headerViews[index]=view; else [_headerViews addObject:view];
    }
    if (view.superview!=parent) [parent addSubview:view]; else [parent bringSubviewToFront:view];
    view.hidden=NO; view.frame=frame; view.backgroundColor=UIColor.clearColor;
    view.layer.cornerRadius=0; view.clipsToBounds=NO;
    return view;
}
- (UIImageView *)iconView:(UIImage *)icon ink:(UIColor *)ink frame:(CGRect)frame {
    if (!icon) return nil;
    UIImageView *view=(id)[self headerSubview:UIImageView.class parent:self.header frame:frame];
    view.image=[icon imageWithRenderingMode:ink?UIImageRenderingModeAlwaysTemplate:UIImageRenderingModeAlwaysOriginal];
    view.contentMode=UIViewContentModeScaleAspectFit;
    view.tintColor=ink;
    return view;
}
- (void)reloadHeader {
    NSArray *stamp=@[[NSValue valueWithCGRect:self.bounds],self.geometry ?: NSNull.null,self.settings ?: NSNull.null,
        self.regions[@"toolbar"] ?: NSNull.null,self.regions[@"candidate"] ?: NSNull.null,
        self.board.imageDirectory ?: NSNull.null,@(self.dark),@(self.activeCandidates),self.panelID ?: @"",@(WTThemeFontGeneration())];
    if ([_headerStamp isEqual:stamp]) return;
    _headerStamp=stamp; _headerCursor=0;
    [self populateHeader];
    for (NSUInteger i=_headerCursor;i<_headerViews.count;i++) _headerViews[i].hidden=YES;
}
- (UIImage *)toolbarNativeImage:(NSString *)name logo:(BOOL)logo {
    if (logo && ([name hasPrefix:@"logo_white"] || [name hasPrefix:@"logo_grey"])) {
        NSString *root=[name hasPrefix:@"logo_grey"]?@"logo_grey":@"logo_white";
        name=self.dark?[root stringByAppendingString:@"_dark"]:root;
    }
    return [self nativeIcon:name];
}
- (UIView *)toolbarPlate:(CGRect)rect color:(UIColor *)color radius:(CGFloat)radius {
    if (CGRectIsEmpty(rect) || !color) return nil;
    UIView *disk=[self headerSubview:UIView.class parent:self.header frame:rect];
    disk.backgroundColor=color; disk.layer.cornerCurve=kCACornerCurveContinuous;
    disk.layer.cornerRadius=MIN(MIN(rect.size.width,rect.size.height)/2,MAX(0,radius));
    return disk;
}
- (BOOL)renderMeasuredToolbar:(NSDictionary *)appearance item:(NSDictionary *)item prefs:(NSDictionary *)prefs
                       custom:(UIImage *)custom ink:(UIColor *)explicitInk image:(UIImage *)nativeImage {
    if (![appearance[@"version"] isEqual:@2]) return NO;
    NSString *slot=item[@"slot"]; BOOL logo=[slot isEqual:@"brand"];
    NSDictionary *style=logo?prefs[WTLogoKey]:@{};
    NSDictionary *signature=WTPreviewToolbarSignature(prefs,slot,self.dark), *observed=appearance[@"signature"];
    BOOL layoutSame=[signature[@"layout"] isEqual:observed[@"layout"]];
    if (!layoutSame) return NO; // explicit draft geometry uses the real button anchor and native formula below
    BOOL darkSame=[appearance[@"dark"] boolValue]==self.dark;
    BOOL assetSame=[signature[@"asset"] isEqual:observed[@"asset"]];
    BOOL inkSame=darkSame && [signature[@"ink"] isEqual:observed[@"ink"]];
    BOOL plateSame=darkSame && [signature[@"plate"] isEqual:observed[@"plate"]];
    CGFloat unit=[self unit], plateRadius=[appearance[@"plateRadius"] doubleValue]*unit;
    CGRect plate=WTChromeFrame(appearance,@"plateFrame",self.bounds);
    if ([prefs[WTToolbarBackgroundVisible] boolValue]) {
        if (plateSame) {
            if ([appearance[@"plateVisible"] boolValue])
                [self toolbarPlate:plate color:WTColorFromComponents(appearance[@"plateColor"]) radius:plateRadius];
        } else if (logo && [appearance[@"captionVisible"] boolValue] && [style[@"background"] boolValue]) {
            CGRect overlay=WTChromeFrame(appearance,@"overlayFrame",self.bounds);
            CGFloat w=MIN(overlay.size.width+8*unit,[(WTElementMetric(prefs,@"logoText",@"backgroundWidth") ?: @92) doubleValue]*unit);
            CGFloat h=MIN(overlay.size.height,[(WTElementMetric(prefs,@"logoText",@"backgroundHeight") ?: @30) doubleValue]*unit);
            [self toolbarPlate:CGRectMake(CGRectGetMinX(overlay)-4*unit,CGRectGetMidY(overlay)-h/2,w,h)
                color:WTElementColor(prefs,self.dark,@"logoText",@"fill") ?: UIColor.tertiarySystemFillColor
                radius:[(WTElementMetric(prefs,@"logoText",@"radius") ?: @10) doubleValue]*unit];
        } else if (!logo || ![appearance[@"managedLogo"] boolValue]) {
            CGRect anchor=WTChromeFrame(item,@"frame",self.bounds);
            NSNumber *dw=WTElementMetric(prefs,slot,@"backgroundWidth") ?: WTElementMetric(prefs,slot,@"size") ?: WTElementMetric(prefs,@"toolbarAll",@"backgroundWidth");
            NSNumber *dh=WTElementMetric(prefs,slot,@"backgroundHeight") ?: WTElementMetric(prefs,slot,@"size") ?: WTElementMetric(prefs,@"toolbarAll",@"backgroundHeight");
            NSNumber *radius=WTElementMetric(prefs,slot,@"radius") ?: WTElementMetric(prefs,@"toolbarAll",@"radius");
            UIColor *fill=WTElementColor(prefs,self.dark,slot,@"fill") ?: WTElementColor(prefs,self.dark,@"toolbarAll",@"fill");
            if (fill || dw || dh || radius) {
                CGFloat w=dw?MIN(anchor.size.width,dw.doubleValue*unit):MIN(anchor.size.width,anchor.size.height);
                CGFloat h=dh?MIN(anchor.size.height,dh.doubleValue*unit):MIN(anchor.size.width,anchor.size.height);
                [self toolbarPlate:CGRectMake(CGRectGetMidX(anchor)-w/2,CGRectGetMidY(anchor)-h/2,w,h)
                    color:fill ?: UIColor.tertiarySystemFillColor radius:radius?radius.doubleValue*unit:MIN(w,h)/2];
            }
        }
    }
    if ([appearance[@"iconVisible"] boolValue]) {
        CGRect rect=WTChromeFrame(appearance,@"iconFrame",self.bounds);
        UIImage *image=assetSame && inkSame && !custom && [appearance[@"staticIconPNG"] isKindOfClass:NSData.class] &&
            [appearance[@"staticIconPNG"] length] <= 12*1024 ? [UIImage imageWithData:appearance[@"staticIconPNG"]] : nil;
        UIColor *templateInk=nil;
        if (image) {
            if ([appearance[@"template"] boolValue]) templateInk=WTColorFromComponents(appearance[@"iconTint"]);
        } else {
            image=custom ?: nativeImage;
            if (explicitInk && logo && !custom) image=WTPreviewTintedLogo(image,explicitInk);
            else if (explicitInk) templateInk=explicitInk;
            else if ([appearance[@"template"] boolValue]) templateInk=darkSame ?
                WTColorFromComponents(appearance[@"iconTint"]) : (self.dark?UIColor.lightGrayColor:UIColor.grayColor);
        }
        if (image && !CGRectIsEmpty(rect)) [self iconView:image ink:templateInk frame:rect];
        else self.incompleteTools=YES;
    }
    // An explicitly authored caption remains independent of native image ink.
    if (logo && [appearance[@"captionVisible"] boolValue] &&
        ([style[@"mode"] integerValue]==1 || [style[@"mode"] integerValue]==2) && WTValidCaption(style[@"text"])) {
        CGRect rect=WTChromeFrame(appearance,@"captionFrame",self.bounds);
        CGFloat pt=[appearance[@"fontSize"] doubleValue]*unit;
        UIFont *font=WTThemeCaptionFont(prefs,WTLogoKey,[UIFont systemFontOfSize:MAX(1,pt) weight:UIFontWeightMedium]);
        NSString *name=appearance[@"fontName"];
        if ([name isKindOfClass:NSString.class] && name.length) font=[UIFont fontWithName:name size:MAX(1,pt)] ?: font;
        if (!CGRectIsEmpty(rect)) {
            UILabel *label=(id)[self headerSubview:UILabel.class parent:self.header frame:rect];
            label.attributedText=nil; label.text=style[@"text"]; label.textAlignment=NSTextAlignmentLeft;
            label.font=font; label.adjustsFontSizeToFitWidth=YES; label.minimumScaleFactor=.6;
            label.lineBreakMode=NSLineBreakByTruncatingTail;
            label.textColor=(inkSame ? WTColorFromComponents(appearance[@"captionColor"]) : nil) ?:
                WTElementColor(prefs,self.dark,@"brand",@"textTint") ?: WTThemeColor(prefs,self.dark,@"text") ?:
                (self.dark?UIColor.whiteColor:UIColor.blackColor);
        }
    }
    return YES;
}

- (void)populateHeader {
    self.incompleteTools=NO;
    CGFloat unit=[self unit];
    NSDictionary *prefs=[self assetSettings], *toolbar=self.regions[@"toolbar"], *candidate=self.regions[@"candidate"];
    BOOL words=WTPreviewShowsCandidateBand(self.activeCandidates,[toolbar[@"idle"] boolValue],self.panelID.integerValue);
    CGRect top=WTChromeFrame(self.geometry,@"header",self.bounds), keys=WTChromeFrame(self.geometry,@"keys",self.bounds);
    if (CGRectIsEmpty(top) && CGRectGetMinY(keys)>0) top=CGRectMake(0,0,self.bounds.size.width,CGRectGetMinY(keys));
    if (CGRectIsEmpty(top)) return;
    if (words) {
        CGRect row=WTChromeFrame(self.geometry,@"candidate",self.bounds);
        if (CGRectIsEmpty(row)) {
            CGFloat y=MIN(MAX(11*unit,top.size.height*.20),MAX(0,top.size.height-24*unit));
            row=CGRectMake(top.origin.x,top.origin.y+y,top.size.width,top.size.height-y);
        }
        if (CGRectIsEmpty(row)) return;
        NSMutableDictionary *spec=[candidate mutableCopy] ?: [NSMutableDictionary new];
        for (NSString *k in @[@"height",@"radius"]) if (!spec[k]) spec[k]=WTElementMetric(prefs,@"candidateBar",k);
        CGRect plate=WTRegionRect(row,WTScaledRegion(spec,unit),NO);
        UIColor *fill=WTRegionColor(spec,self.dark,@"Fill") ?: WTElementColor(prefs,self.dark,@"candidateBar",@"fill");
        if ([prefs[WTCandidateBackgroundVisible] boolValue] && fill) {
            UIView *bg=[self headerSubview:UIView.class parent:self.header frame:plate]; bg.backgroundColor=fill;
            bg.layer.cornerRadius=MIN([(spec[@"radius"] ?: @8) doubleValue]*unit,plate.size.height/2);
        }
        UIColor *ink=WTRegionColor(spec,self.dark,@"Ink") ?: WTElementColor(prefs,self.dark,@"candidateBar",@"tint") ?:
            (self.dark ? UIColor.whiteColor : UIColor.blackColor);
        CGFloat pt=[(spec[@"size"] ?: WTElementMetric(prefs,@"candidateBar",@"textSize") ?: WTDefaultMetric(@"candidateBar",@"textSize") ?: @18) doubleValue]*unit;
        NSArray *sample=self.activeCandidates ? @[@"今天",@"今年",@"金",@"近",@"进",@"今",@"紧",@"锦"] : WTStarterWords();
        WTIdleMode mode=self.activeCandidates ? WTIdleNativeCandidates : WTIdleStarterCandidates;
        BOOL toolsVisible = ![prefs[WTIdleToolsVisible] isEqual:@NO];
        CGFloat available=WTIdleCandidateWidth(mode,row.size.width,(self.activeCandidates ? 40 : 44)*unit,toolsVisible);
        CGFloat arrow=row.size.width-available;
        CGFloat lift=WTIdleWordLift(mode == WTIdleStarterCandidates,unit);
        CGFloat minimum=MAX(32*unit,ceil(pt)+12*unit);
        CGFloat cell=MAX(minimum,available/MAX(sample.count,1u));
        UIView *strip=[self headerSubview:UIView.class parent:self.header
            frame:CGRectMake(row.origin.x,row.origin.y,available,row.size.height)];
        strip.clipsToBounds=YES;
        for (NSUInteger i=0;i<sample.count && i*cell<available;i++) {
            UILabel *label=(id)[self headerSubview:UILabel.class parent:strip frame:CGRectMake(i*cell,-lift,cell,row.size.height)];
            label.font=WTThemeFont(prefs,[UIFont systemFontOfSize:pt weight:UIFontWeightRegular]);
            label.textAlignment=NSTextAlignmentCenter; label.textColor=ink; label.adjustsFontSizeToFitWidth=NO;
            label.text = sample[i];
            label.textColor=ink;
            if (self.activeCandidates && i==0) {
                label.textColor=WTRegionColor(spec,self.dark,@"Accent") ?: WTElementColor(prefs,self.dark,@"candidateFocus",@"tint") ?: ink;
                label.backgroundColor=WTRegionColor(spec,self.dark,@"Focus") ?: WTElementColor(prefs,self.dark,@"candidateFocus",@"fill") ?: UIColor.tertiarySystemFillColor;
                label.layer.cornerRadius=MIN(8*unit,row.size.height/2); label.clipsToBounds=YES;
            }
        }
        if (WTIdleShowsTools(mode,toolsVisible)) {
            CGFloat pt = [(WTElementMetric(prefs, @"idleTools", @"iconSize") ?:
                           WTDefaultMetric(@"idleTools", @"iconSize")) doubleValue];
            CGFloat icon = MIN(MIN(row.size.height,arrow), pt * unit);
            CGFloat dx = [WTElementMetric(prefs, @"idleTools", @"shiftX") doubleValue]*unit;
            CGFloat dy = [WTElementMetric(prefs, @"idleTools", @"shiftY") doubleValue]*unit;
            CGFloat x = CGRectGetMaxX(row)-arrow + WTIdleGlyphOrigin(arrow, icon, dx);
            CGFloat y = CGRectGetMinY(row) + WTIdleGlyphOrigin(row.size.height, icon, dy-lift);
            UIImage *custom = WTThemeImage(prefs, @"idleTools");
            [self iconView:custom ?: ([UIImage systemImageNamed:WTIdleShortcutSymbol(prefs)] ?: [UIImage systemImageNamed:@"square.grid.2x2"]) ink:custom ? nil : ink
                     frame:CGRectMake(x,y,icon,icon)];
        } else if (WTIdleShowsRightAction(mode)) {
            UIImage *image=WTThemeImage(prefs,@"candidateExpand") ?: [self nativeIcon:@"icon_candidate_arrow"];
            CGFloat icon=MIN(row.size.height,[(WTElementMetric(prefs,@"candidateExpand",@"iconSize") ?: @16) doubleValue]*unit);
            [self iconView:image ink:ink frame:CGRectMake(CGRectGetMaxX(row)-arrow/2-icon/2,CGRectGetMidY(row)-icon/2,icon,icon)];
        }
        return;
    }
    if (![toolbar[@"hidden"] boolValue] && [prefs[WTToolbarBackgroundVisible] boolValue]) {
        UIColor *fill=WTRegionColor(toolbar,self.dark,@"Fill");
        if (!fill && (toolbar[@"height"] || toolbar[@"radius"] || toolbar[@"inset"])) fill=UIColor.tertiarySystemFillColor;
        if (fill) {
            CGRect frame=WTRegionRect(top,WTScaledRegion(toolbar,unit),NO);
            UIView *plate=[self headerSubview:UIView.class parent:self.header frame:frame]; plate.backgroundColor=fill;
            plate.layer.cornerRadius=MIN([(toolbar[@"radius"] ?: @14) doubleValue]*unit,frame.size.height/2);
        }
    }
    NSArray *tools=self.geometry[@"tools"];
    if (![tools isKindOfClass:NSArray.class]) { self.incompleteTools=YES; return; }
    for (NSUInteger i=0;i<tools.count;i++) {
        NSDictionary *item=tools[i]; if (![item isKindOfClass:NSDictionary.class]) continue;
        NSString *slot=item[@"slot"]; if (![slot isKindOfClass:NSString.class]) continue;
        BOOL logo=[slot isEqual:@"brand"];
        if (logo ? [toolbar[@"logoHidden"] boolValue] : [toolbar[@"hidden"] boolValue]) continue;
        CGRect r=WTChromeFrame(item,@"frame",self.bounds);
        if (CGRectIsEmpty(r) || CGRectGetMidY(r)>=CGRectGetMinY(keys)) continue;
        UIColor *ink=WTRegionColor(toolbar,self.dark,@"Ink") ?: WTElementColor(prefs,self.dark,slot,@"tint");
        NSDictionary *appearance=[item[@"appearance"] isKindOfClass:NSDictionary.class]?item[@"appearance"]:nil;
        BOOL actualArt=[appearance[@"version"] isEqual:@2];
        NSString *name=actualArt?appearance[@"nativeAsset"]:(logo?@"logo_white":
            [slot isEqual:@"voice"]?@"icon_bar_voice_24":[slot isEqual:@"clipboard"]?@"icon_keybar_clipboard_24":nil);
        UIImage *stock=[self toolbarNativeImage:name logo:logo];
        UIImage *custom=WTThemeImage(prefs,slot);
        if (logo && [prefs[WTIconAssets][@"brand"][@"hidden"] boolValue]) custom=nil;
        if (logo && ([prefs[WTLogoKey][@"mode"] integerValue]==3 ||
            (![prefs[WTLogoKey][@"mode"] integerValue] && [prefs[WTIconAssets][@"brand"][@"hidden"] boolValue]))) continue;
        if ([self renderMeasuredToolbar:appearance item:item prefs:prefs custom:custom ink:ink image:stock]) continue;
        UIImage *image=custom ?: stock;
        // An observed but invisible native image stays absent unless the user
        // explicitly changed the skin icon/mode since that observation.
        if (actualArt && ![appearance[@"iconVisible"] boolValue] && !custom &&
            [WTPreviewToolbarSignature(prefs,slot,self.dark)[@"asset"] isEqual:appearance[@"signature"][@"asset"]]) image=nil;
        if (logo && image && ink && !custom) { image=WTPreviewTintedLogo(image,ink); ink=nil; }
        if (logo) {
            NSDictionary *style=prefs[WTLogoKey];
            NSInteger mode=[style[@"mode"] integerValue];
            if (mode==3 || (!mode && [prefs[WTIconAssets][@"brand"][@"hidden"] boolValue])) continue;
            if (mode==1) image=nil;
            if ((mode==1 || mode==2) && WTValidCaption(style[@"text"])) {
                CGFloat right=CGRectGetMaxX(top);
                if (i+1<tools.count) right=MIN(right,CGRectGetMinX(WTChromeFrame(tools[i+1],@"frame",self.bounds)));
                CGFloat h=r.size.height;
                CGFloat pt=MIN(h/1.2,[(WTElementMetric(prefs,@"brand",@"textSize") ?: @12) doubleValue]*unit);
                UIFont *font=WTThemeCaptionFont(prefs,WTLogoKey,[UIFont systemFontOfSize:MAX(1,pt) weight:UIFontWeightMedium]);
                CGFloat iconSize=image?MIN(h,[(WTElementMetric(prefs,@"brand",@"iconSize") ?: @18) doubleValue]*unit):0;
                CGFloat gap=image?[(WTElementMetric(prefs,@"brand",@"gap") ?: @4) doubleValue]*unit:0;
                CGFloat column=image?MAX(iconSize,h):0;
                NSString *caption=style[@"text"];
                CGFloat minX=CGRectGetMinX(self.bounds), maxX=MAX(CGRectGetMaxX(r),right-5*unit);
                BOOL backdrop=[style[@"background"] boolValue] && [prefs[WTToolbarBackgroundVisible] boolValue];
                CGFloat bgWidth=backdrop?[(WTElementMetric(prefs,@"logoText",@"backgroundWidth") ?: @92) doubleValue]*unit:0;
                CGFloat width=MIN(MAX(column+gap+ceil([caption sizeWithAttributes:@{NSFontAttributeName:font}].width)+8*unit,bgWidth),maxX-minX);
                CGFloat anchor=MIN(MAX(minX,r.origin.x+[WTElementMetric(prefs,@"brand",@"offsetX") doubleValue]*unit),maxX-width);
                CGFloat pad=MAX(0,(h-MAX(iconSize,ceil(font.lineHeight)))/2);
                CGFloat y=r.origin.y+MIN(pad,MAX(-pad,[WTElementMetric(prefs,@"brand",@"offsetY") doubleValue]*unit));
                CGFloat x=anchor+WTPreviewLogoInset(unit);
                width=MAX(0,width-8*unit);
                if ([style[@"background"] boolValue] && [prefs[WTToolbarBackgroundVisible] boolValue]) {
                    CGFloat bgHeight=MIN(h,[(WTElementMetric(prefs,@"logoText",@"backgroundHeight") ?: @30) doubleValue]*unit);
                    CGFloat plateWidth=MIN(width+8*unit,bgWidth);
                    UIView *bg=[self headerSubview:UIView.class parent:self.header frame:CGRectMake(anchor,y+(h-bgHeight)/2,plateWidth,bgHeight)];
                    bg.backgroundColor=WTElementColor(prefs,self.dark,@"logoText",@"fill") ?: UIColor.tertiarySystemFillColor;
                    bg.layer.cornerRadius=MIN(bgHeight/2,[(WTElementMetric(prefs,@"logoText",@"radius") ?: @10) doubleValue]*unit);
                }
                CGFloat shown=MIN(iconSize,MIN(column,width));
                [self iconView:image ink:custom ? ink : nil frame:CGRectMake(x+(column-shown)/2,y+(h-shown)/2,shown,shown)];
                UILabel *label=(id)[self headerSubview:UILabel.class parent:self.header frame:CGRectMake(x+column+gap,y,MAX(0,width-column-gap),h)];
                label.attributedText=nil; label.text=caption; label.font=font; label.adjustsFontSizeToFitWidth=YES;
                label.minimumScaleFactor=.6; label.textAlignment=NSTextAlignmentLeft; label.lineBreakMode=NSLineBreakByTruncatingTail;
                label.textColor=WTElementColor(prefs,self.dark,@"brand",@"textTint") ?: WTThemeColor(prefs,self.dark,@"text") ?: (self.dark?UIColor.whiteColor:UIColor.blackColor);
                continue;
            }
        }
        if (!image) { self.incompleteTools=YES; continue; }
        if ([prefs[WTToolbarBackgroundVisible] boolValue]) {
            NSNumber *dw=WTElementMetric(prefs,slot,@"backgroundWidth") ?: WTElementMetric(prefs,slot,@"size") ?: WTElementMetric(prefs,@"toolbarAll",@"backgroundWidth");
            NSNumber *dh=WTElementMetric(prefs,slot,@"backgroundHeight") ?: WTElementMetric(prefs,slot,@"size") ?: WTElementMetric(prefs,@"toolbarAll",@"backgroundHeight");
            NSNumber *rad=WTElementMetric(prefs,slot,@"radius") ?: WTElementMetric(prefs,@"toolbarAll",@"radius");
            UIColor *fill=WTElementColor(prefs,self.dark,slot,@"fill") ?: WTElementColor(prefs,self.dark,@"toolbarAll",@"fill");
            if (fill || dw || dh || rad) {
                CGFloat w=dw ? MIN(r.size.width,dw.doubleValue*unit) : MIN(r.size.width,r.size.height);
                CGFloat h=dh ? MIN(r.size.height,dh.doubleValue*unit) : MIN(r.size.width,r.size.height);
                UIView *disk=[self headerSubview:UIView.class parent:self.header frame:CGRectMake(CGRectGetMidX(r)-w/2,CGRectGetMidY(r)-h/2,w,h)];
                disk.backgroundColor=fill ?: UIColor.tertiarySystemFillColor;
                disk.layer.cornerRadius=MIN(MIN(w,h)/2,rad ? rad.doubleValue*unit : MIN(w,h)/2);
            }
        }
        if (!custom && !ink && !logo) ink=self.dark?UIColor.lightGrayColor:UIColor.grayColor;
        CGFloat natural=MAX(image.size.width,image.size.height);
        NSNumber *size=WTElementMetric(prefs,slot,@"iconSize");
        if (!size) size=logo ? @(custom?18:MAX(8,natural)) : @(natural>0?natural:24);
        CGFloat d=MIN(MIN(r.size.width,r.size.height),[(size ?: @18) doubleValue]*unit);
        [self iconView:image ink:ink frame:CGRectMake(CGRectGetMidX(r)-d/2,CGRectGetMidY(r)-d/2,d,d)];
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat unit=[self unit];
    self.layer.cornerRadius=[(self.geometry[@"corner"] ?: @24) doubleValue]*unit;
    self.layer.borderColor=[UIColor.separatorColor resolvedColorWithTraitCollection:self.traitCollection].CGColor;
    CGRect main=WTChromeFrame(self.geometry,@"main",self.bounds);
    if (!CGRectEqualToRect(self.mainHost.frame,main)) self.mainHost.frame=main;
    CGRect keys=WTChromeFrame(self.geometry,@"keys",self.bounds);
    if (!CGRectEqualToRect(self.board.frame,keys)) self.board.frame=keys;
    self.header.frame=self.bounds;
    // Extension-only shell: a neutral system-like fill behind any lower band
    // outside the themed main input view. Never claim an OS wrapper screenshot.
    self.backgroundColor=CGRectEqualToRect(main,self.bounds) ? UIColor.clearColor :
        [UIColor colorWithWhite:self.dark ? .13 : .88 alpha:1];
    [self paintBackdrop]; [self reloadHeader];
}
@end

@interface WTPreviewKeyButton ()
@property(nonatomic, strong) UILabel *hintView;
@property(nonatomic, strong) NSLayoutConstraint *glyphHeight;
@property(nonatomic) CGFloat nativeGlyphHeight;
@property(nonatomic) BOOL customSpace;
@property(nonatomic) CGFloat spaceGap;
@property(nonatomic) CGPoint spaceOffset;
- (void)setPreviewPointScale:(CGFloat)unit;
- (void)applyPreviewRadius:(CGFloat)radius directory:(NSURL *)directory;
@end

@implementation WTPreviewKeyButton {
    BOOL _painted;
    CGRect _paintBounds;
    CGFloat _paintRadius;
    NSDictionary *_paintSurface, *_paintMaterial, *_paintShadow;
    NSInteger _paintGlass;
    NSURL *_paintDirectory;
    CGFloat _pointScale, _paintScale, _legendScale;
    UIFont *_mainFont, *_hintFont;
    NSDictionary *_legendSource, *_fittedLegend;
}

// Map physical keyboard points (font size, gap, corner and shadow) to the
// width of the in-app card. Percentage geometry is mapped independently.
- (void)setPreviewPointScale:(CGFloat)unit {
    if (_pointScale == unit) return;
    if (!_pointScale) { _mainFont = self.titleLabel.font; _hintFont = self.hintView.font; }
    _pointScale = unit;
    if (_mainFont && [self titleForState:UIControlStateNormal])
        self.titleLabel.font = [_mainFont fontWithSize:_mainFont.pointSize * unit];
    if (_hintFont) self.hintView.font = [_hintFont fontWithSize:_hintFont.pointSize * unit];
    if (self.glyphHeight) self.glyphHeight.constant = self.nativeGlyphHeight * unit;
}

- (NSDictionary *)legendAtPreviewScale {
    CGFloat unit = _pointScale ?: 1;
    if (!self.legend.count || unit == 1) return self.legend;
    if (_legendSource == self.legend && _legendScale == unit) return _fittedLegend;
    NSMutableDictionary *scaled = [self.legend mutableCopy];
    for (NSString *role in @[@"main", @"hint", @"extra"]) {
        NSMutableDictionary *part = [self.legend[role] mutableCopy];
        if (!part) continue;
        part[@"size"] = @([(part[@"size"] ?: WTLegendDefaults(role)[@"size"]) doubleValue] * unit);
        scaled[role] = part;
    }
    _legendSource = self.legend; _legendScale = unit;
    return _fittedLegend = [scaled copy];
}

- (void)setNormalizedFrame:(CGRect)rect {
    if (CGRectEqualToRect(_normalizedFrame, rect)) return;
    _normalizedFrame = rect;
    if ([self.superview isKindOfClass:WTKeyPreviewCanvas.class])
        [(WTKeyPreviewCanvas *)self.superview invalidateKeyGeometry];
}

- (void)setTitleColor:(UIColor *)color forState:(UIControlState)state {
    [super setTitleColor:color forState:state];
    if (state == UIControlStateNormal) {
        self.hintView.textColor = [color colorWithAlphaComponent:(color ? CGColorGetAlpha(color.CGColor)*.40 : 0)];
        if (_painted && self.legend.count) [self refreshLegend];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.customSpace) {
        CGFloat unit = _pointScale ?: 1;
        CGRect box = CGRectInset(self.bounds, MIN(4*unit, self.bounds.size.width*.20), MIN(2*unit, self.bounds.size.height*.20));
        CGFloat icon = self.glyphView ? MIN(self.nativeGlyphHeight*unit, MIN(box.size.width, box.size.height)) : 0;
        CGFloat gap = icon && self.titleLabel.text.length ? MIN(self.spaceGap*unit, box.size.width-icon) : 0;
        CGFloat width = MIN(MAX(0, box.size.width-icon-gap), ceil(self.titleLabel.intrinsicContentSize.width));
        width = MAX(0, width);
        CGFloat total = icon + gap + width;
        CGFloat height = MIN(box.size.height, MAX(icon, self.titleLabel.text.length ? self.titleLabel.font.lineHeight : 0));
        CGFloat left = MIN(MAX(CGRectGetMidX(box)-total/2+self.spaceOffset.x*unit, CGRectGetMinX(box)), CGRectGetMaxX(box)-total);
        CGFloat top = MIN(MAX(CGRectGetMidY(box)-height/2+self.spaceOffset.y*unit, CGRectGetMinY(box)), CGRectGetMaxY(box)-height);
        self.glyphView.frame = CGRectMake(left, top+(height-icon)/2, icon, icon);
        self.titleLabel.frame = CGRectMake(left+icon+gap, top, width, height);
    }
    if (!self.hintView) return;
    CGSize fit = self.hintView.intrinsicContentSize;
    CGFloat side = MIN(3, CGRectGetWidth(self.bounds) * .09);
    self.hintView.frame = CGRectMake(side, 0, MAX(0, MIN(ceil(fit.width)+1, CGRectGetWidth(self.bounds)-2*side)),
                                    MIN(ceil(fit.height), CGRectGetHeight(self.bounds)*.42));
}

- (void)applyPreviewRadius:(CGFloat)radius directory:(NSURL *)directory {
    CGRect bounds = self.bounds;
    BOOL box = !_painted || !CGRectEqualToRect(bounds, _paintBounds);
    CGFloat unit = _pointScale ?: 1;
    BOOL shape = box || _paintRadius != radius || _paintScale != unit;
    if (shape || _paintSurface != self.surface || _paintMaterial != self.material ||
        _paintGlass != self.glassMode || _paintDirectory != directory) {
        self.layer.cornerRadius = radius;
        CALayer *cap = WTUpdateSkinSurface(self.layer, self.surface, bounds, radius, directory);
        CALayer *effect = WTUpdateGlass(self, self.glassMode, bounds, radius, cap);
        WTUpdateSkinMaterial(self.layer, self.material, bounds, radius, effect ?: cap);
    }
    if (box || _paintScale != unit) [self refreshLegend];
    NSDictionary *shadow = self.shadowStyle;
    if (shape || _paintShadow != shadow) {
        if (shadow.count) {
            CGFloat spread = [shadow[@"spread"] doubleValue] * unit;
            CGRect outline = CGRectInset(bounds, -spread, -spread);
            CGFloat corner = !shadow[@"followCorner"] || [shadow[@"followCorner"] boolValue] ?
                MAX(0, radius + spread) : [(shadow[@"corner"] ?: @9) doubleValue] * unit;
            corner = MIN(corner, MAX(0, MIN(outline.size.width, outline.size.height)/2));
            self.layer.shadowPath = CGRectIsEmpty(outline) ? nil : [UIBezierPath bezierPathWithRoundedRect:outline cornerRadius:corner].CGPath;
            self.layer.shadowColor = (WTColorFromComponents(shadow[@"color"]) ?: UIColor.blackColor).CGColor;
            self.layer.shadowOpacity = [(shadow[@"opacity"] ?: @.3) floatValue];
            self.layer.shadowRadius = [(shadow[@"radius"] ?: @2) doubleValue] * unit;
            self.layer.shadowOffset = CGSizeMake([shadow[@"x"] doubleValue] * unit, [(shadow[@"y"] ?: @2) doubleValue] * unit);
        } else if (_paintShadow || self.layer.shadowOpacity) {
            self.layer.shadowOpacity = 0;
            self.layer.shadowPath = nil;
        }
    }
    _painted = YES; _paintBounds = bounds; _paintRadius = radius; _paintScale = unit;
    _paintGlass = self.glassMode; _paintDirectory = directory;
    _paintSurface = self.surface; _paintMaterial = self.material; _paintShadow = shadow;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    // Smaller keycaps must not make editing targets harder to select.
    return CGRectIsEmpty(self.capInteractionBounds) ? [super pointInside:point withEvent:event] :
           CGRectContainsPoint(self.capInteractionBounds, point);
}
- (void)refreshLegend {
    if (!self.legendSettings) return;
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    WTLegendMask mask = WTUpdateKeyLegends(self, self.bounds, self.legendsBlocked ? nil : [self legendAtPreviewScale],
        self.legendSettings, [self titleForState:UIControlStateNormal], self.nativeHint,
        [self titleColorForState:UIControlStateNormal], dark);
    self.titleLabel.alpha = (mask & WTLegendMain) ? 0 : 1;
    self.glyphView.hidden = (mask & WTLegendMain) != 0;
    self.hintView.hidden = self.legendsBlocked || (mask & WTLegendHint) != 0;
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (self.motion.count) WTKeyMotionHighlight(self, self.motion, highlighted);
}
@end

@implementation WTKeyPreviewCanvas {
    CALayer *_regionBackdrop;
    NSArray<WTPreviewKeyButton *> *_orderedKeys;
    NSDictionary<NSString *, NSValue *> *_nativeFrames, *_safeCells;
    CGRect _keyArea;
    NSArray *_panelStamp;
}
- (void)invalidateKeyGeometry {
    _nativeFrames = nil; _safeCells = nil;
    [self setNeedsLayout];
}
- (void)setHeaderReduction:(CGFloat)reduction {
    if (_headerReduction == reduction) return;
    _headerReduction = reduction;
    if (!self.envelope && self.regionHeader) self.boardHeight.constant = MAX(0, 46 - reduction);
    [self setNeedsLayout];
}
- (void)didAddSubview:(UIView *)view {
    [super didAddSubview:view];
    if ([view isKindOfClass:WTPreviewKeyButton.class]) { _orderedKeys = nil; [self invalidateKeyGeometry]; }
}
- (void)willRemoveSubview:(UIView *)view {
    [super willRemoveSubview:view];
    if ([view isKindOfClass:WTPreviewKeyButton.class]) { _orderedKeys = nil; [self invalidateKeyGeometry]; }
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    _panelStamp = nil;
    if (!self.window) WTStopAmbient(self.layer);
    else if (self.ambient.count) [self setNeedsLayout];
}

- (NSArray<WTPreviewKeyButton *> *)keyButtons {
    if (_orderedKeys) return _orderedKeys;
    NSMutableArray *keys = [NSMutableArray new];
    for (UIView *view in self.subviews) if ([view isKindOfClass:WTPreviewKeyButton.class]) [keys addObject:view];
    _orderedKeys = [keys copy];
    return _orderedKeys;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect keys = self.bounds;
    CGRect panel = self.bounds;
    CGFloat cornerRadius = self.layer.cornerRadius;
    NSArray *stamp = @[[NSValue valueWithCGRect:panel], @(cornerRadius), @(self.glassMode),
        @(self.overrideUserInterfaceStyle), self.regionHeader ?: NSNull.null, self.regionPanel ?: NSNull.null,
        self.regionColor ?: NSNull.null, self.ambient ?: NSNull.null, self.material ?: NSNull.null,
        self.surface ?: NSNull.null, self.imageDirectory ?: NSNull.null, self.decorations ?: NSNull.null,
        self.selectedDecoration ?: @(-1), @(NSProcessInfo.processInfo.lowPowerModeEnabled),
        @(UIAccessibilityIsReduceMotionEnabled()), @(UIAccessibilityIsReduceTransparencyEnabled())];
    if (!self.envelope && self.regionHeader) {
        CGRect header;
        CGRectDivide(self.bounds, &header, &keys, 46 - self.headerReduction, CGRectMinYEdge);
        self.regionHeader.frame = header;
    }
    if (![_panelStamp isEqual:stamp]) {
        _panelStamp = stamp;
        if (self.envelope) {
            [self.envelope paintBackdrop];
            WTUpdateSkinLayers(self.layer, self.decorations, self.imageDirectory,
                               self.selectedDecoration ? self.selectedDecoration.integerValue : -1);
        } else {
        CALayer *background;
        if (self.regionHeader) {
            panel = WTRegionRect(self.bounds, self.regionPanel, YES);
            cornerRadius = [(self.regionPanel[@"radius"] ?: @24) doubleValue];
            if (!_regionBackdrop) {
                _regionBackdrop = [CALayer layer];
                _regionBackdrop.cornerCurve = kCACornerCurveContinuous;
                [self.layer insertSublayer:_regionBackdrop atIndex:0];
            }
            background = _regionBackdrop;
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            background.frame = panel;
            background.cornerRadius = cornerRadius;
            background.backgroundColor = self.regionColor.CGColor;
            [CATransaction commit];
            WTUpdateSkinSurface(background, self.surface, background.bounds, cornerRadius, self.imageDirectory);
        } else {
            background = WTUpdateSkinSurface(self.layer, self.surface, panel, cornerRadius, self.imageDirectory);
        }
        CALayer *glass = WTUpdateGlass(self, self.glassMode, panel, cornerRadius, background);
        WTUpdateSkinMaterial(self.layer, self.material, panel, cornerRadius, glass ?: background);
        WTUpdateAmbient(self.layer, self.window ? self.ambient : nil, panel, cornerRadius, glass ?: background);
        if (self.regionHeader) WTRegionBorder(self.layer, self.regionPanel, self.overrideUserInterfaceStyle == UIUserInterfaceStyleDark,
                                              panel, cornerRadius, glass ?: background);
        WTUpdateSkinLayers(self.layer, self.decorations, self.imageDirectory,
                           self.selectedDecoration ? self.selectedDecoration.integerValue : -1);
        }
    }
    NSArray<WTPreviewKeyButton *> *buttons = self.keyButtons;
    if (!_nativeFrames || !CGRectEqualToRect(keys, _keyArea)) {
        NSMutableDictionary *frames = [NSMutableDictionary new];
        for (WTPreviewKeyButton *button in buttons) {
            if (button.keyID) frames[button.keyID] = [NSValue valueWithCGRect:WTLayoutScale(button.normalizedFrame, keys)];
        }
        _nativeFrames = [frames copy]; _safeCells = nil; _keyArea = keys;
    }
    CGFloat unit = self.sourcePointWidth > 0 && keys.size.width > 0 ? keys.size.width / self.sourcePointWidth : 1;
    if (!isfinite(unit) || unit <= 0) unit = 1;
    BOOL expanding = self.letterCapScale > 100 || self.functionCapScale > 100 || self.spaceCapScale > 100;
    if (!expanding) for (NSString *key in self.capOverrides) if (self.capOverrides[key].doubleValue > 100) { expanding = YES; break; }
    if (expanding && !_safeCells) _safeCells = WTKeyCapCells(_nativeFrames, keys);
    for (WTPreviewKeyButton *button in buttons) {
        CGRect frame = _nativeFrames[button.keyID].CGRectValue;
        CGFloat scale = [button.capGroup isEqual:WTSpaceKeyCapScale] ? self.spaceCapScale :
            [button.capGroup isEqual:WTFunctionKeyCapScale] ? self.functionCapScale : self.letterCapScale;
        NSNumber *override = self.capOverrides[button.keyID];
        if (override) scale = override.doubleValue;
        NSValue *safe = scale > 100 ? _safeCells[button.keyID] : nil;
        CGRect visible = WTKeyCapRectInCell(frame, self.gap * unit, scale, safe ? safe.CGRectValue : frame);
        if (!CGRectEqualToRect(button.frame, visible)) button.frame = visible;
        // The editor selects the physical key, not just the shrunken artwork.
        button.capInteractionBounds = CGRectOffset(frame, -visible.origin.x, -visible.origin.y);
        [button setPreviewPointScale:unit];
        CGFloat radius = MIN((button.customRadius ? button.customRadius.doubleValue : self.radius) * unit,
                             MIN(button.bounds.size.width, button.bounds.size.height) / 2);
        [button applyPreviewRadius:radius directory:self.imageDirectory];
    }
}
@end

@implementation WTKeyAppearancePreviewPage {
    UILabel *_sourceNote;
    WTKeyboardPreviewEnvelope *_envelope;
    NSDictionary *_resourceStyles, *_reference, *_referenceObservation;
    NSString *_referenceName;
    BOOL _refreshAfterKeyboardHide;
}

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
    _envelope = [WTKeyboardPreviewEnvelope new];
    _envelope.board = self.canvas;
    for (NSString *name in @[UIKeyboardDidShowNotification, UIKeyboardDidHideNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(wtKeyboardVisibilityChanged:)
            name:name object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(wtTransparencyChanged:)
        name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    for (NSString *name in @[UIAccessibilityReduceMotionStatusDidChangeNotification, NSProcessInfoPowerStateDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(wtAmbientChanged:) name:name object:nil];

    self.canvas.accessibilityLabel = @"按键外观预览";
    self.status = [UILabel new];
    self.status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.status.adjustsFontForContentSizeCategory = YES;
    self.status.textColor = UIColor.secondaryLabelColor;
    self.status.numberOfLines = 0;
    _sourceNote = [UILabel new];
    _sourceNote.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption2];
    _sourceNote.adjustsFontForContentSizeCategory = YES;
    _sourceNote.textColor = UIColor.secondaryLabelColor;
    _sourceNote.numberOfLines = 0;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.modeButton, options, _envelope, _sourceNote, self.status]];
    [stack setCustomSpacing:4 afterView:_envelope];
    self.contentStack = stack;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    self.canvasHeight = [_envelope.heightAnchor constraintEqualToAnchor:_envelope.widthAnchor multiplier:.83];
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

- (void)wtAmbientChanged:(NSNotification *)note {
    if (self.viewIfLoaded.window && self.canvas.ambient.count) [self renderPanel];
}

- (void)wtTransparencyChanged:(NSNotification *)note {
    if (self.viewIfLoaded.window) [self renderPanel];
}

- (void)wtKeyboardVisibilityChanged:(NSNotification *)note {
    if (_refreshAfterKeyboardHide || !self.viewIfLoaded.window) return;
    _refreshAfterKeyboardHide = YES;
    __weak typeof(self) weakSelf = self;
    // The extension flushes its catalog on hide, with a bounded 150ms wait.
    // Refresh only changed data when the trial field shows or hides the real keyboard.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        WTKeyAppearancePreviewPage *page = weakSelf;
        if (!page) return;
        page->_refreshAfterKeyboardHide = NO;
        if (!page.viewIfLoaded.window ||
            (page.navigationController && page.navigationController.topViewController != page)) return;
        NSDictionary *latest = WTKeyAppearanceCatalog();
        BOOL currentChanged = ![latest[page.panel ?: @""] isEqual:page.catalog[page.panel ?: @""]] &&
            (latest[page.panel ?: @""] || page.catalog[page.panel ?: @""]);
        page.catalog = latest;
        if (currentChanged) [page renderPanel];
    });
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
    if (!_reference || ![_referenceName isEqual:(resource ?: @"")] || observed != _referenceObservation) {
        if (!_resourceStyles) _resourceStyles = WTReadPreviewINI(self.bundle, @"style", 0);
        _reference = WTPreviewFromResources(resource, self.bundle, observed, _resourceStyles);
        _referenceName = [resource copy] ?: @"";
        _referenceObservation = observed;
    }
    NSDictionary *reference = _reference;
    if (usesMeasuredFrames) {
        NSMutableDictionary *display = [observed mutableCopy];
        NSMutableDictionary *labels = [observed[@"keys"] mutableCopy] ?: [NSMutableDictionary new];
        for (NSString *key in observed[@"frames"]) {
            NSString *caption = reference[@"keys"][key];
            NSString *visible = labels[key];
            NSString *raw = WTResourceKeyID(key);
            NSString *identifierLabel = raw.length > 4 ? [raw substringFromIndex:4] : nil;
            // The runtime records real case for A-Z. Other IDs (e.g. 2 on
            // Pinyin 9-key) identify slots; they are not displayed legends.
            BOOL identifierOnly = [visible isEqual:identifierLabel] &&
                !(identifierLabel.length == 1 && [identifierLabel characterAtIndex:0] >= 'A' &&
                  [identifierLabel characterAtIndex:0] <= 'Z');
            if (caption.length && (!visible.length || identifierOnly || [visible isEqual:@"按键"] || [visible hasPrefix:@"KEY_"] || [visible hasPrefix:@"["]))
                labels[key] = caption;
        }
        display[@"keys"] = labels;
        display[@"hints"] = reference[@"hints"];
        display[@"art"] = reference[@"art"];
        self.display = display;
    } else self.display = reference;
    if (self.canvas.imageDirectory || observed[@"native"]) {
        if (!observed[@"native"] && [reference[@"frames"] count]) {
            NSMutableDictionary *fallback = [reference mutableCopy];
            fallback[@"native"] = reference[@"frames"];
            fallback[@"reference"] = @YES;
            self.display = fallback;
            usesMeasuredFrames = NO;
        }
        self.display = WTPreviewGeometry(self.display, self.panel, self.settings);
    }
    // Keep resource up-input text as an editor preset only. Native hint ink
    // needs actual visibility evidence from this panel under current settings.
    NSDictionary *visibility = observed[@"hintVisibility"];
    NSNumber *currentFlags = WTPreviewNativeHintFlags(), *savedFlags = observed[@"hintSettingsStamp"];
    NSNumber *version = observed[@"hintVisibilityVersion"];
    NSDictionary *host = self.bundle.infoDictionary;
    NSString *build = host[@"CFBundleVersion"], *release = host[@"CFBundleShortVersionString"];
    BOOL sameHost = [release isKindOfClass:NSString.class] && [build isKindOfClass:NSString.class] &&
        [observed[@"hintHost"] isEqual:@[release, build]];
    BOOL savedKnown = [savedFlags isKindOfClass:NSNumber.class];
    BOOL validObservation = [version isEqual:@(WTPreviewHintSchemaVersion)] &&
        [visibility isKindOfClass:NSDictionary.class] &&
        WTPreviewHintObservationCurrent(version.intValue, sameHost, currentFlags != nil,
            currentFlags.intValue, savedKnown, savedKnown ? savedFlags.intValue : 0);
    NSMutableDictionary *display = [self.display mutableCopy] ?: [NSMutableDictionary new];
    display[@"nativeHintVisibility"] = validObservation ?
        WTLocalKeyMap(visibility, [self.display[@"frames"] allKeys] ?: @[]) : @{};
    self.display = display;
    [self.canvas.keyButtons makeObjectsPerformSelector:@selector(removeFromSuperview)];
    BOOL dark = self.appearance.selectedSegmentIndex == 1;
    self.canvas.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    self.canvas.glassMode = [self.settings[WTSkinGlass][@"panel"] integerValue];
    UIColor *base = WTThemeColor(self.settings, dark, @"background") ?: [UIColor colorWithWhite:dark ? .12 : .90 alpha:1];
    self.canvas.backgroundColor = self.canvas.regionHeader ? UIColor.clearColor : base;
    self.canvas.regionColor = base;
    self.canvas.ambient = self.canvas.imageDirectory ? self.settings[WTSkinAmbient][dark ? @"dark" : @"light"] : nil;
    self.canvas.decorations = self.settings[WTSkinLayers][WTLayerSlot(self.panel, dark)];
    self.canvas.material = self.settings[WTSkinMaterials][dark ? @"dark.background" : @"light.background"];
    self.canvas.surface = self.settings[WTSkinSurfaces][dark ? @"dark.background" : @"light.background"];
    [self.canvas setNeedsLayout];
    self.canvas.radius = [self.settings[WTRadius] doubleValue];
    self.canvas.gap = [self.settings[WTGap] doubleValue];
    self.canvas.letterCapScale = [self.settings[WTLetterKeyCapScale] doubleValue];
    self.canvas.functionCapScale = [self.settings[WTFunctionKeyCapScale] doubleValue];
    self.canvas.spaceCapScale = [self.settings[WTSpaceKeyCapScale] doubleValue];
    self.canvas.capOverrides = WTLocalKeyMap(self.settings[WTKeyCapOverrides][self.panel], [self.display[@"frames"] allKeys] ?: @[]);
    [self renderKeysDark:dark];
    NSDictionary *chrome=[observed[@"chrome"] isKindOfClass:NSDictionary.class] ? observed[@"chrome"] : nil;
    NSArray *outerSize=chrome[@"size"];
    BOOL fullMeasured=usesMeasuredFrames && [chrome[@"version"] isEqual:@1] && sameHost && [outerSize isKindOfClass:NSArray.class] &&
        outerSize.count==2 && [outerSize[0] isKindOfClass:NSNumber.class] && [outerSize[1] isKindOfClass:NSNumber.class] &&
        [outerSize[0] doubleValue]>=180 && [outerSize[1] doubleValue]>=100 &&
        !CGRectIsNull(WTKeyLayoutRect(chrome[@"keys"])) && !CGRectIsNull(WTKeyLayoutRect(chrome[@"main"]));
    if (!fullMeasured) chrome=WTReferenceChrome(self.display,self.panel);
    _envelope.geometry=chrome; _envelope.panelID=self.panel; _envelope.dark=dark;
    _envelope.resourceBundle=self.bundle; _envelope.settings=self.settings;
    _envelope.regions=self.settings[WTSkinRegions]; _envelope.activeCandidates=NO;
    self.canvas.regionPanel=self.settings[WTSkinRegions][@"panel"];
    _envelope.overrideUserInterfaceStyle=dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    NSArray *fullSize=chrome[@"size"];
    CGFloat ratio=[fullSize[1] doubleValue]/[fullSize[0] doubleValue];
    if (!isfinite(ratio) || ratio<.3 || ratio>1.6) ratio=.83;
    if (fabs(self.canvasHeight.multiplier-ratio)>.000001) {
        self.canvasHeight.active=NO;
        self.canvasHeight=[_envelope.heightAnchor constraintEqualToAnchor:_envelope.widthAnchor multiplier:ratio];
    }
    self.canvasHeight.constant=0;
    NSArray *sourceSize=self.display[@"size"];
    self.canvas.sourcePointWidth=[sourceSize isKindOfClass:NSArray.class] && sourceSize.count==2 &&
        [sourceSize[0] isKindOfClass:NSNumber.class] ? [sourceSize[0] doubleValue] : 0;
    [_envelope setNeedsLayout];
    self.canvasHeight.active = YES;
    _sourceNote.hidden = !self.canvas.keyButtons.count;
    NSString *provenance = usesMeasuredFrames ? @"本机实测键位" : @"安装包参考键位";
    _sourceNote.text=[provenance stringByAppendingString:fullMeasured ?
        @" · 外框与上下留白为本机采集，系统合成以真键盘为准" :
        @" · 未采集完整外框，额头与底部显示截图参考比例"];
    BOOL idleWords=WTPreviewShowsCandidateBand(NO,[self.settings[WTSkinRegions][@"toolbar"][@"idle"] boolValue],self.panel.integerValue);
    if (!idleWords) {
        if (!chrome[@"tools"]) _sourceNote.text=[_sourceNote.text stringByAppendingString:@" · 工具栏待采集"];
        else if (!fullMeasured) _sourceNote.text=[_sourceNote.text stringByAppendingString:@" · 工具栏为截图参考"];
        else for (NSDictionary *item in chrome[@"tools"]) {
            NSString *slot=item[@"slot"];
            NSDictionary *art=item[@"appearance"];
            if (![art[@"version"] isEqual:@2]) {
                _sourceNote.text=[_sourceNote.text stringByAppendingString:@" · Logo/工具样式待试打采集"]; break;
            }
            if ([art[@"iconVisible"] boolValue] && !art[@"nativeAsset"] && !self.settings[WTIconAssets][slot]) {
                _sourceNote.text=[_sourceNote.text stringByAppendingString:@" · 部分实际工具图标待识别"]; break;
            }
        }
    }
    BOOL hintsIncomplete = !validObservation;
    if (!hintsIncomplete) for (NSString *key in display[@"frames"]) {
        if (display[@"hints"][key] && !display[@"nativeHintVisibility"][key]) { hintsIncomplete = YES; break; }
    }
    if (hintsIncomplete)
        _sourceNote.text = [_sourceNote.text stringByAppendingString:@" · 未采集上标暂不显示，试打此模式后刷新"];
    if (!self.canvas.keyButtons.count) self.status.text = @"这个模式还没有可用的布局。";
    else self.status.text = usesMeasuredFrames ? @"轻点按键修改配色和阴影。" :
        @"打开真实键盘的此模式后，这里会改用本机实测键位。";
}

- (void)updatePreviewChromeWithRegions:(NSDictionary *)regions activeCandidates:(BOOL)active {
    _envelope.regions=WTRegionsKeepingLocalBehavior(regions ?: @{},self.settings[WTSkinRegions]) ?: regions;
    _envelope.activeCandidates=active;
    self.canvas.regionPanel=_envelope.regions[@"panel"];
    [self.canvas setNeedsLayout]; [_envelope setNeedsLayout];
}

- (void)renderKeysDark:(BOOL)dark {
    NSDictionary *displaySettings = self.settings;
    if (self.canvas.imageDirectory) {
        NSMutableDictionary *preview = [self.settings mutableCopy];
        preview[@"WTPreviewAssetDirectory"] = self.canvas.imageDirectory;
        displaySettings = preview;
    }
    NSDictionary *frames = self.display[@"frames"], *keys = self.display[@"keys"];
    NSArray *ordered = [frames.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *first, NSString *second) {
        CGRect a = WTKeyLayoutRect(frames[first]), b = WTKeyLayoutRect(frames[second]);
        NSInteger rowA = lround(a.origin.y * 40), rowB = lround(b.origin.y * 40);
        if (rowA != rowB) return rowA < rowB ? NSOrderedAscending : NSOrderedDescending;
        return [@(a.origin.x) compare:@(b.origin.x)];
    }];
    NSString *fill = self.pressState.selectedSegmentIndex == 1 ? @"pressed" : @"fill";
    NSDictionary *removed = WTLocalRemovals(self.settings[WTKeyRemovals][self.panel], ordered);
    for (NSString *key in ordered) {
        if (removed[key]) continue;
        CGRect normalized = WTKeyLayoutRect(frames[key]);
        if (CGRectIsNull(normalized)) continue;
        WTPreviewKeyButton *button = [WTPreviewKeyButton new];
        button.keyID = key;
        button.capGroup = WTKeyCapGroupForKey(self.panel, key);
        button.motion = self.settings[WTSkinMotion];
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
        UIImage *spaceGlyph = !text.length && [slot isEqual:@"space"] && (spaceMode == 2 || spaceMode == 3) ?
            WTThemeImage(displaySettings, @"spaceContent") : nil;
        if (spaceCaption) text = space[@"text"];
        button.customSpace = spaceCaption || spaceGlyph != nil;
        // Return is host-state-dependent: preview only the base newline state.
        NSString *returnState = [slot isEqual:@"return"] && [[WTResourceKeyID(key) substringFromIndex:4] isEqual:@"RETURN"] ? @"newline" : nil;
        NSDictionary *returnPrefs = returnState ? WTReturnPreferences(self.settings, returnState) : nil;
        if (!text.length && [returnPrefs[@"mode"] integerValue] == WTReturnCustomText && WTValidCaption(returnPrefs[@"text"]))
            text = returnPrefs[@"text"];
        button.legendsBlocked = text.length || replacement[@"action"] || (spaceMode && [slot isEqual:@"space"]);
        NSDictionary *entries = self.settings[WTSkinLegends][self.panel];
        button.legend = entries.count ? entries[WTLegendStorageKey(entries, key)] : nil;
        NSString *resourceHint = self.display[@"hints"][key];
        NSNumber *state = self.display[@"nativeHintVisibility"][key];
        if ([state isEqual:@(WTPreviewHintVisible)] && WTPreviewDrawNativeHint(WTPreviewHintSchemaVersion,
            state.intValue, resourceHint.length > 0, button.legendsBlocked))
            button.nativeHint = resourceHint;
        // An explicit custom upper legend is drawn separately by refreshLegend.
        // Presets author their own text from display[@"hints"]; styling alone
        // must not revive an absent native sublabel.
        button.legendSettings = displaySettings;
        NSDictionary *surfaces = self.settings[WTSkinSurfaces];
        if (surfaces.count) {
            button.surface = surfaces[WTResolvedKeyColorKey(surfaces, self.panel, source, dark, fill)];
            if (!button.surface && [fill isEqual:@"pressed"])
                button.surface = surfaces[WTResolvedKeyColorKey(surfaces, self.panel, source, dark, @"fill")];
        }
        NSDictionary *materials = self.settings[WTSkinMaterials];
        if (materials.count) {
            button.material = materials[WTResolvedKeyColorKey(materials, self.panel, source, dark, fill)];
            if (!button.material && [fill isEqual:@"pressed"])
                button.material = materials[WTResolvedKeyColorKey(materials, self.panel, source, dark, @"fill")];
        }
        button.glassMode = WTKeyGlassMode(self.settings[WTSkinGlass], WTPanelFunctionSlot(self.panel, source));
        NSDictionary *art = self.display[@"art"][key], *sourceArt = self.display[@"art"][source] ?: art;
        BOOL pressed = [fill isEqual:@"pressed"];
        UIColor *baseFill = WTPreviewINIColor(sourceArt[pressed ? @"HLBG" : @"BG"], dark);
        UIColor *baseInk = (pressed ? WTPreviewINIColor(sourceArt[@"HLTINT"], dark) : nil) ?: WTPreviewINIColor(sourceArt[@"TINT"], dark);
        button.backgroundColor = WTPreviewColorUsing(self.settings, self.panel, source, fill, dark, baseFill);
        UIColor *tint = WTPreviewColorUsing(self.settings, self.panel, source, @"tint", dark, baseInk);
        [button setTitleColor:tint forState:UIControlStateNormal];
        NSString *iconSlot = [slot isEqual:@"shift"] ? @"shiftOff" : [slot isEqual:@"switch"] ? @"globe" : slot;
        if (returnState) iconSlot = [returnPrefs[@"mode"] integerValue] == WTReturnCustomImage ?
            WTReturnIconSlot(self.settings, returnState) : nil;
        UIImage *custom = text.length || !iconSlot || [slot isEqual:@"space"] ? nil : WTThemeImage(displaySettings, iconSlot);
        NSDictionary *symbols = @{@"delete":@"delete.left", @"shift":@"shift", @"emoji":@"face.smiling", @"switch":@"globe", @"back":@"arrow.left"};
        NSString *symbol = slot ? symbols[slot] : nil;
        if ([slot isEqual:@"back"] && [self.panel isEqual:@"2"]) symbol = nil;
        NSString *asset = (pressed ? WTPreviewLiteral(art[@"HLIMG"]) : nil) ?: WTPreviewLiteral(art[@"IMG"]);
        BOOL nativeLanguage = [slot isEqual:@"language"] && ([@[@"4", @"5", @"11"] containsObject:self.panel]);
        if (!asset && [slot isEqual:@"shift"] && [art[@"IMG"] containsString:@"icon_keys_outlinedcapslock"])
            asset = @"icon_keys_outlinedcapslock";
        if (!asset && nativeLanguage && [art[@"IMG"] hasPrefix:@"["])
            asset = [self.panel isEqual:@"4"] ? (dark ? @"icon_keys_english_dark" : @"icon_keys_switch_en") :
                [self.panel isEqual:@"11"] ? (dark ? @"icon_keys_switch_zh_wubi_dark" : @"icon_keys_switch_zh_wubi") :
                (dark ? @"icon_keys_switch_zh_dark" : @"icon_keys_switch_zh");
        // Only named bundled art. Leave unresolved/state-dependent entries
        // alone rather than inventing a keyboard state or executing INI rules.
        UIImage *native = nil;
        if (!custom && !text.length && self.bundle && [asset hasPrefix:@"icon_keys_"] && [asset.lastPathComponent isEqual:asset]) {
            native = [UIImage imageNamed:asset inBundle:self.bundle compatibleWithTraitCollection:self.canvas.traitCollection];
            if (native && !nativeLanguage) native = [native imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        }
        if (button.customSpace) {
            button.spaceGap = [(WTElementMetric(self.settings, @"space", @"gap") ?: @4) doubleValue];
            button.spaceOffset = CGPointMake([WTElementMetric(self.settings, @"space", @"offsetX") doubleValue],
                                              [WTElementMetric(self.settings, @"space", @"offsetY") doubleValue]);
            button.nativeGlyphHeight = [(WTElementMetric(self.settings, @"space", @"iconSize") ?: @18) doubleValue];
            if (spaceGlyph) {
                UIImageView *artView = [[UIImageView alloc] initWithImage:spaceGlyph];
                UIColor *ink = WTElementColor(self.settings, dark, @"spaceContent", @"tint");
                if (ink) artView.image = [spaceGlyph imageWithTintColor:ink renderingMode:UIImageRenderingModeAlwaysOriginal];
                artView.contentMode = UIViewContentModeScaleAspectFit;
                artView.userInteractionEnabled = NO;
                [button addSubview:artView];
                button.glyphView = artView;
            }
            if (spaceCaption) {
                [button setTitle:text forState:UIControlStateNormal];
                [button setTitleColor:WTElementColor(self.settings, dark, @"spaceContent", @"textTint") ?: tint forState:UIControlStateNormal];
                CGFloat pt = [(WTElementMetric(self.settings, @"space", @"textSize") ?: @12) doubleValue];
                button.titleLabel.font = WTThemeCaptionFont(displaySettings, WTSpaceKey, [UIFont systemFontOfSize:pt weight:UIFontWeightMedium]);
                button.titleLabel.adjustsFontSizeToFitWidth = YES;
                button.titleLabel.minimumScaleFactor = .55;
            }
        } else if (custom || native || (symbol && !text.length)) {
            UIImage *image = custom ?: native ?: [UIImage systemImageNamed:symbol];
            button.tintColor = tint;
            UIImageView *glyph = [[UIImageView alloc] initWithImage:image];
            glyph.translatesAutoresizingMaskIntoConstraints = NO;
            glyph.contentMode = UIViewContentModeScaleAspectFit;
            glyph.userInteractionEnabled = NO;
            [button addSubview:glyph];
            button.glyphView = glyph;
            NSNumber *size = WTElementMetric(self.settings, iconSlot, @"iconSize");
            if (!size && native.size.height > 0) size = @(native.size.height);
            NSLayoutConstraint *height = size ? [glyph.heightAnchor constraintEqualToConstant:size.doubleValue] :
                                               [glyph.heightAnchor constraintEqualToAnchor:button.heightAnchor multiplier:.44];
            if (size) { button.glyphHeight = height; button.nativeGlyphHeight = size.doubleValue; }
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
            BOOL letter = role.length == 1 && [role.uppercaseString characterAtIndex:0] >= 'A' && [role.uppercaseString characterAtIndex:0] <= 'Z';
            NSString *glyph = letter ? @"glyph.letter" : slot && ![slot isEqual:@"comma"] ? nil : @"glyph.symbol";
            NSNumber *size = glyph ? WTElementMetric(self.settings, glyph, @"textSize") ?: WTDefaultMetric(glyph, @"textSize") : nil;
            CGFloat iniSize = [WTPreviewLiteral(art[@"FONT"]) doubleValue];
            if (!size && iniSize >= 5 && iniSize <= 64) size = @(iniSize);
            if (returnState) size = WTElementMetric(self.settings, @"return.newline", @"textSize") ?: WTDefaultMetric(@"return.newline", @"textSize") ?: size;
            UIFont *base = [UIFont systemFontOfSize:size ? size.doubleValue : caption.length > 2 ? 13 : 18
                                            weight:UIFontWeightMedium];
            NSInteger returnFont = [returnPrefs[@"font"] integerValue];
            button.titleLabel.font = returnFont >= 1 && returnFont <= 3 ? WTFontWithChoice(base, returnFont-1) : WTThemeFont(displaySettings, base);
            button.titleLabel.adjustsFontSizeToFitWidth = YES;
            button.titleLabel.minimumScaleFactor = .55;
        }
        if (button.nativeHint.length && !button.legendsBlocked) {
            UILabel *hint = [UILabel new];
            hint.text = button.nativeHint;
            hint.isAccessibilityElement = NO;
            hint.adjustsFontSizeToFitWidth = YES;
            hint.minimumScaleFactor = .65;
            NSNumber *hintSize = WTElementMetric(self.settings, @"glyph.hint", @"textSize") ?: WTDefaultMetric(@"glyph.hint", @"textSize");
            CGFloat fallback = [WTPreviewLiteral(art[@"UPFONT"]) doubleValue];
            CGFloat pt = hintSize ? hintSize.doubleValue : (fallback >= 5 && fallback <= 34 ? fallback : 9);
            hint.font = WTThemeFont(displaySettings, [UIFont systemFontOfSize:pt]);
            hint.textColor = [tint colorWithAlphaComponent:CGColorGetAlpha(tint.CGColor)*.4];
            [button addSubview:hint];
            button.hintView = hint;
        }
        if ([key isEqual:self.selectedKey]) {
            button.layer.borderWidth = 2;
            button.layer.borderColor = UIColor.systemBlueColor.CGColor;
            button.accessibilityTraits |= UIAccessibilityTraitSelected;
        }
        button.customRadius = WTKeyRadiusOverride(self.settings[WTKeyAppearance][self.panel], key);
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
    // The dedicated studio also uses the navigation bar's real keyboard trial field.
    return [page isMemberOfClass:WTKeyAppearancePreviewPage.class];
}
