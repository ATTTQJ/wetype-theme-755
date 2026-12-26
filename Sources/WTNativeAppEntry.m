// Only linked in the main-app and universal slices. WTInitialize has already
// verified the app executable UUID. No UIWindow overlays and no keyboard hooks.
#import "WTTheme.h"
#import <objc/runtime.h>
#import <math.h>
#import "WTAppEntryPolicy.h"

extern UINavigationController *WTCreatePluginSettingsNavigation(void);

static Class WTMainClass, WTRNScrollClass, WTRNTextClass;
static char WTRowKey, WTPendingKey, WTHostScrollKey, WTLastSizeKey, WTAboutItemKey, WTReportKey;
static NSHashTable<UIViewController *> *WTMainHosts;
static BOOL WTMatches(UIView *wrapper);
static void WTQueue(UIViewController *host);
static CGSize (*WTOriginalSize)(UIView *, SEL);
static void (*WTOriginalUpdate)(UIView *, SEL), (*WTOriginalMove)(UIView *, SEL);
static void (*WTMainAppearIMP)(UIViewController *, SEL, BOOL), (*WTAboutAppearIMP)(UIViewController *, SEL, BOOL);

static BOOL WTReady(UIViewController *host) {
    UIWindow *win = host.viewIfLoaded.window;
    return host && win && win.isKeyWindow && !win.hidden && host.viewIfLoaded.bounds.size.width > 0 &&
        win.windowScene.activationState == UISceneActivationStateForegroundActive &&
        !host.isBeingDismissed && !host.isMovingFromParentViewController &&
        !host.presentedViewController && !host.navigationController.presentedViewController &&
        (!host.navigationController || host.navigationController.visibleViewController == host);
}

static void WTOpen(UIViewController *host) {
    // UIKit sets presentedViewController synchronously. Never present from a
    // transient welcome/authorization window or during a navigation transition.
    if (!WTReady(host) || host.transitionCoordinator || host.navigationController.transitionCoordinator) return;
    UINavigationController *settings = WTCreatePluginSettingsNavigation();
    WTLog(@"插件设置：用户打开入口");
    [host presentViewController:settings animated:YES completion:^{ WTLog(@"插件设置：设置页已显示"); }];
    // The source row stays in the scroll hierarchy. No hide/show dismissal state.
}

@class WTPluginSettingsCard;
static BOOL WTCardStillValid(WTPluginSettingsCard *card);
static Class WTRNImageClass;
static Ivar WTRNTextStorage;

static NSString *WTViewText(UIView *view) {
    if (![view isKindOfClass:WTRNTextClass] && ![view isKindOfClass:UILabel.class]) return nil;
    if ([view isKindOfClass:UILabel.class]) return ((UILabel *)view).text;
    return view.accessibilityLabel;
}
static NSDictionary *WTTextAttributes(UIView *view) {
    if ([view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        return @{NSFontAttributeName:label.font ?: [UIFont systemFontOfSize:15],
                 NSForegroundColorAttributeName:label.textColor ?: UIColor.labelColor};
    }
    // Verified in the supplied 755/759 executable metadata as an object ivar
    // of type NSTextStorage. The optional read affects style only, never logic.
    if (WTRNTextStorage && [view isKindOfClass:WTRNTextClass]) {
        id text = object_getIvar(view, WTRNTextStorage);
        if ([text isKindOfClass:NSTextStorage.class] && [text length])
            return [text attributesAtIndex:0 effectiveRange:NULL];
    }
    return @{};
}
static UIColor *WTColor(id value, UIColor *fallback) {
    if (![value isKindOfClass:UIColor.class]) return fallback;
    UIColor *color = value;
    return CGColorGetAlpha(color.CGColor) >= .05 ? color : fallback;
}
static CGFloat WTCorner(UIView *view) {
    CGFloat radius = view.layer.cornerRadius;
    SEL selector = NSSelectorFromString(@"borderRadius");
    Method method = class_getInstanceMethod(object_getClass(view), selector);
    if (method && method_getNumberOfArguments(method)==2) {
        char type[8] = {};
        method_getReturnType(method,type,sizeof type);
        if (strcmp(type,@encode(CGFloat))==0) {
            CGFloat (*get)(id,SEL) = (void *)method_getImplementation(method);
            CGFloat value = get(view,selector);
            if (isfinite(value)) radius = MAX(radius,value);
        }
    }
    return radius;
}

@interface WTPluginSettingsCard : UIControl
@property(nonatomic, weak) UIViewController *hostPage;
@property(nonatomic, weak) UIView *hostWrapper;
@property(nonatomic) BOOL appended;
@property(nonatomic) CGFloat requiredBottom;
@property(nonatomic, strong) UIImageView *symbol;
@property(nonatomic, strong) UILabel *nameLabel, *detailLabel;
@property(nonatomic) CGRect iconRect, titleRect, subtitleRect;
@end
@implementation WTPluginSettingsCard
- (instancetype)init {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.symbol = [UIImageView new];
        self.symbol.userInteractionEnabled = NO;
        self.symbol.contentMode = UIViewContentModeScaleAspectFit;
        self.nameLabel = [UILabel new];
        self.nameLabel.text = @"插件设置";
        self.nameLabel.userInteractionEnabled = NO;
        self.nameLabel.adjustsFontSizeToFitWidth = YES;
        self.nameLabel.minimumScaleFactor = .75;
        self.detailLabel = [UILabel new];
        self.detailLabel.text = @"键盘外观与功能";
        self.detailLabel.numberOfLines = 2;
        self.detailLabel.userInteractionEnabled = NO;
        self.detailLabel.adjustsFontSizeToFitWidth = YES;
        self.detailLabel.minimumScaleFactor = .75;
        [self addSubview:self.symbol];
        [self addSubview:self.nameLabel];
        [self addSubview:self.detailLabel];
        self.clipsToBounds = YES;
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = @"插件设置";
        self.accessibilityHint = @"调整键盘外观和功能";
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.accessibilityIdentifier = @"wetype.theme.settings.card";
        [self addTarget:self action:@selector(openCard) forControlEvents:UIControlEventTouchUpInside];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.symbol.frame = self.iconRect;
    self.nameLabel.frame = self.titleRect;
    self.detailLabel.frame = self.subtitleRect;
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? .7 : 1;
}
- (void)openCard {
    if (WTCardStillValid(self)) WTOpen(self.hostPage);
    else WTQueue(self.hostPage);
}
- (void)traitCollectionDidChange:(UITraitCollection *)old {
    [super traitCollectionDidChange:old];
    if (!old || [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:old] ||
        ![self.traitCollection.preferredContentSizeCategory isEqual:old.preferredContentSizeCategory])
        WTQueue(self.hostPage);
}
- (BOOL)accessibilityActivate {
    [self openCard];
    return YES;
}
@end

static NSUInteger WTMarker(UIView *view) {
    NSString *s = WTViewText(view);
    if ([s isEqual:@"关于"] || [s isEqual:@"關於"] || [s isEqual:@"About"]) return 1;
    if ([s isEqual:@"帮助与反馈"] || [s isEqual:@"幫助與回饋"] || [s isEqual:@"Help and Feedback"] || [s isEqual:@"Help & Feedback"]) return 2;
    if ([s isEqual:@"隐私与权限"] || [s isEqual:@"隱私與權限"] || [s isEqual:@"Privacy & Permissions"] || [s isEqual:@"Privacy and Permissions"]) return 4;
    if ([s isEqual:@"换机助手"] || [s isEqual:@"換機助手"] || [s isEqual:@"Migration Assistant"]) return 8;
    if ([s isEqual:@"电脑版"] || [s isEqual:@"電腦版"] || [s isEqual:@"Desktop"] || [s isEqual:@"Desktop Version"]) return 16;
    return 0;
}

static NSUInteger WTMenuLabels(UIView *view, NSUInteger mask) {
    if (!view || view.hidden || view.alpha < 0.01 || [view isKindOfClass:WTRNScrollClass] ||
        [view isKindOfClass:WTPluginSettingsCard.class]) return mask;
    mask |= WTMarker(view);
    for (UIView *child in view.subviews) {
        if (WTAppEntryMatchesMask(mask)) break;
        mask = WTMenuLabels(child, mask);
    }
    return mask;
}

static UIScrollView *WTNativeScroll(UIView *wrapper) {
    id scroll = WTObject(wrapper, NSSelectorFromString(@"scrollView"));
    return [scroll isKindOfClass:UIScrollView.class] && [scroll isDescendantOfView:wrapper] ? scroll : nil;
}
static BOOL WTMatches(UIView *wrapper) {
    UIScrollView *scroll = WTNativeScroll(wrapper);
    id content = WTObject(wrapper, NSSelectorFromString(@"contentView"));
    if (!scroll || ![content isKindOfClass:UIView.class] || ![content isDescendantOfView:scroll]) return NO;
    return WTAppEntryMatchesMask(WTMenuLabels(content, 0));
}
static UIView *WTFindMenu(UIView *view, UIView *root) {
    if (!view || view.hidden || view.alpha < 0.01 || [view isKindOfClass:WTPluginSettingsCard.class]) return nil;
    if ([view isKindOfClass:WTRNScrollClass] && CGRectIntersectsRect([view convertRect:view.bounds toView:root], root.bounds) && WTMatches(view)) return view;
    for (UIView *child in view.subviews) {
        UIView *found = WTFindMenu(child, root);
        if (found) return found;
    }
    return nil;
}
static WTEntryBox WTBox(CGRect r) { return (WTEntryBox){r.origin.x,r.origin.y,r.size.width,r.size.height}; }
static CGRect WTRect(WTEntryBox r) { return CGRectMake(r.x,r.y,r.w,r.h); }
static BOOL WTSkip(UIView *v) {
    return !v || v.hidden || v.alpha < .01 || [v isKindOfClass:WTPluginSettingsCard.class];
}
static void WTCollectLabels(UIView *v, NSMutableDictionary<NSNumber *,UIView *> *result) {
    if (WTSkip(v) || [v isKindOfClass:WTRNScrollClass]) return;
    NSUInteger marker = WTMarker(v);
    if (marker && !result[@(marker)]) result[@(marker)] = v;
    for (UIView *child in v.subviews) WTCollectLabels(child,result);
}
// Choose the actual colored, rounded card ancestor, not the full RN row or
// text node. Prefer native outer card geometry to interior padding wrappers.
static UIView *WTCardForLabel(UIView *label, UIView *content, UIScrollView *scroll) {
    if (!label) return nil;
    UIView *best = nil;
    CGFloat score = -1;
    CGFloat width = scroll.bounds.size.width;
    for (UIView *v=label.superview; v && v!=content && v!=scroll; v=v.superview) {
        CGRect rect = [v convertRect:v.bounds toView:scroll];
        CGFloat w = CGRectGetWidth(rect), h = CGRectGetHeight(rect);
        if (w<width*.28 || w>width*.57 || h<44 || h>220 || WTSkip(v)) continue;
        CGFloat radius=WTCorner(v);
        BOOL filled=WTColor(v.backgroundColor,nil) != nil;
        CGFloat rank=(filled ? 3 : 0)+(radius>=5 ? 4 : 0)+(w/width)+(h/220);
        if (rank>score) { score=rank; best=v; }
    }
    return best;
}
static BOOL WTSlotOccupied(UIView *v, UIView *content, UIScrollView *scroll, CGRect slot) {
    if (WTSkip(v) || [v isKindOfClass:WTRNScrollClass]) return NO;
    CGRect frame = [v convertRect:v.bounds toView:scroll];
    if (!CGRectIntersectsRect(frame,slot)) return NO;
    CGRect overlap = CGRectIntersection(frame,slot);
    if (CGRectGetWidth(overlap)<1 || CGRectGetHeight(overlap)<1) return NO;
    if (v!=content) {
        BOOL leafContent=WTViewText(v).length || [v isKindOfClass:UIImageView.class] || [v isKindOfClass:WTRNImageClass];
        BOOL coloredCard=CGRectGetWidth(frame)>=CGRectGetWidth(slot)*.45 &&
                         CGRectGetWidth(frame)<=CGRectGetWidth(slot)*1.22 &&
                         CGRectGetHeight(frame)>=44 &&
                         (WTCorner(v)>=4 || WTColor(v.backgroundColor,nil));
        if (leafContent || coloredCard || [v isKindOfClass:UIControl.class]) return YES;
    }
    for (UIView *child in v.subviews)
        if (WTSlotOccupied(child,content,scroll,slot)) return YES;
    return NO;
}
static BOOL WTCardStillValid(WTPluginSettingsCard *tile) {
    UIView *wrapper=tile.hostWrapper;
    if (!wrapper || tile.hidden || !tile.window || !WTMatches(wrapper)) return NO;
    UIScrollView *scroll=WTNativeScroll(wrapper);
    if (tile.superview!=scroll) return NO;
    if (tile.appended) {
        CGSize base=WTOriginalSize(wrapper,@selector(contentSize));
        return CGRectGetMinY(tile.frame)>=base.height-1;
    }
    UIView *content=WTObject(wrapper,NSSelectorFromString(@"contentView"));
    return !WTSlotOccupied(content,content,scroll,CGRectInset(tile.frame,2,2));
}
static void WTCollectStyleViews(UIView *v, UIView *card, UIView *label, CGRect title,
                                UIView **iconOut, UIView **subtitleOut) {
    if (WTSkip(v)) return;
    CGRect frame=[v convertRect:v.bounds toView:card];
    if (v != label && !*subtitleOut && WTViewText(v).length &&
        CGRectGetMinY(frame)>=CGRectGetMaxY(title)-1 && CGRectGetHeight(frame)>4) *subtitleOut=v;
    if (!*iconOut && ([v isKindOfClass:UIImageView.class] || [v isKindOfClass:WTRNImageClass]) &&
        CGRectGetWidth(frame)>=12 && CGRectGetWidth(frame)<=48 &&
        CGRectGetHeight(frame)>=12 && CGRectGetHeight(frame)<=48 &&
        CGRectGetMaxY(frame)<=CGRectGetMinY(title)+2) *iconOut=v;
    for (UIView *sub in v.subviews) WTCollectStyleViews(sub,card,label,title,iconOut,subtitleOut);
}
static CGRect WTLabelBox(CGRect rect, CGFloat fallbackX, CGFloat fallbackY, CGFloat fallbackH, CGFloat width,
                         CGFloat height, CGFloat padding) {
    if (CGRectIsEmpty(rect) || !WTEntryValid(WTBox(rect)) || CGRectGetMinX(rect)<0 ||
        CGRectGetMinY(rect)<0 || CGRectGetMinX(rect)>=width-8 || CGRectGetMinY(rect)>=height-4)
        rect=CGRectMake(fallbackX,fallbackY,width-fallbackX-padding,fallbackH);
    rect.size.width=MAX(0,width-rect.origin.x-padding);
    rect.size.height=MIN(rect.size.height,height-rect.origin.y);
    return rect;
}
static void WTStyleCard(WTPluginSettingsCard *tile, UIView *sample, UIView *label, BOOL detail, CGRect frame) {
    CGFloat width=CGRectGetWidth(frame), height=CGRectGetHeight(frame);
    CGFloat padding=16;
    CGRect title=label&&sample ? [label convertRect:label.bounds toView:sample] : CGRectZero;
    CGRect icon=CGRectZero, subtitle=CGRectZero;
    UIView *iconSample=nil,*subtitleSample=nil;
    if (sample && label) WTCollectStyleViews(sample,sample,label,title,&iconSample,&subtitleSample);
    if (iconSample) icon=[iconSample convertRect:iconSample.bounds toView:sample];
    if (subtitleSample) subtitle=[subtitleSample convertRect:subtitleSample.bounds toView:sample];
    if (label && CGRectGetMinX(title)>=8 && CGRectGetMinX(title)<=32) padding=CGRectGetMinX(title);
    if (!WTEntryValid(WTBox(icon)) || CGRectGetMaxX(icon)>width || CGRectGetMaxY(icon)>height)
        icon=CGRectMake(padding,MIN(16,height*.17),22,22);
    UIFont *fallbackTitle=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    NSDictionary *titleStyle=WTTextAttributes(label);
    id titleFont=titleStyle[NSFontAttributeName];
    tile.nameLabel.font=[titleFont isKindOfClass:UIFont.class] ? titleFont : fallbackTitle;
    tile.nameLabel.textColor=WTColor(titleStyle[NSForegroundColorAttributeName], UIColor.labelColor);
    CGFloat titleHeight=ceil(tile.nameLabel.font.lineHeight)+2;
    CGFloat titleY=detail ? MAX(CGRectGetMaxY(icon)+12,height*.43) : height-titleHeight-padding;
    title=WTLabelBox(title,padding,titleY,titleHeight,width,height,padding);
    title.size.height=MIN(height-title.origin.y,MAX(title.size.height,titleHeight));
    NSDictionary *subtitleStyle=WTTextAttributes(subtitleSample);
    id subtitleFont=subtitleStyle[NSFontAttributeName];
    tile.detailLabel.font=[subtitleFont isKindOfClass:UIFont.class] ? subtitleFont : [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    tile.detailLabel.textColor=WTColor(subtitleStyle[NSForegroundColorAttributeName],UIColor.secondaryLabelColor);
    CGFloat subtitleY=CGRectGetMaxY(title)+5;
    CGFloat remaining=height-subtitleY-padding*.45;
    tile.detailLabel.hidden=!detail || remaining<ceil(tile.detailLabel.font.lineHeight);
    subtitle=WTLabelBox(subtitle,padding,subtitleY,MAX(0,MIN(ceil(tile.detailLabel.font.lineHeight)*2+2,remaining)),width,height,padding);
    subtitle.origin.y=MAX(subtitle.origin.y,subtitleY);
    subtitle.size.height=MAX(0,MIN(subtitle.size.height,height-subtitle.origin.y-3));
    tile.symbol.tintColor=tile.nameLabel.textColor;
    UIImageSymbolConfiguration *config=[UIImageSymbolConfiguration configurationWithPointSize:MAX(16,MIN(CGRectGetWidth(icon),CGRectGetHeight(icon))*.93)
                                                                                       weight:UIImageSymbolWeightMedium];
    tile.symbol.image=[UIImage systemImageNamed:@"slider.horizontal.3" withConfiguration:config];
    tile.backgroundColor=WTColor(sample.backgroundColor,UIColor.secondarySystemGroupedBackgroundColor);
    CGFloat radius=sample ? WTCorner(sample) : 0;
    tile.layer.cornerRadius=radius>=5 ? MIN(radius,height*.25) : 12;
    tile.iconRect=icon; tile.titleRect=title; tile.subtitleRect=subtitle;
    tile.frame=frame;
    [tile setNeedsLayout];
    [tile layoutIfNeeded];
}
static CGFloat WTUncoveredBottom(UIViewController *host, UIScrollView *scroll) {
    CGRect safe=host.viewIfLoaded.safeAreaLayoutGuide.layoutFrame;
    CGRect viewport=[scroll convertRect:scroll.bounds toView:host.viewIfLoaded];
    CGFloat belowSafe=MAX(0,CGRectGetMaxY(viewport)-CGRectGetMaxY(safe));
    // adjustedContentInset already reserves some or all of this space.
    return MAX(0,belowSafe-MAX(0,scroll.adjustedContentInset.bottom));
}

static CGSize WTContentSize(UIView *wrapper, SEL sel) {
    CGSize size=WTOriginalSize(wrapper,sel);
    WTPluginSettingsCard *tile=objc_getAssociatedObject(wrapper,&WTRowKey);
    if (tile && tile.hostPage && tile.superview && tile.appended && !tile.hidden) {
        CGFloat uncovered=WTUncoveredBottom(tile.hostPage,(UIScrollView *)tile.superview);
        size.height=WTAppEntryRequiredHeight(size.height,tile.requiredBottom,uncovered,1);
    }
    return size;
}
static void WTRefresh(UIView *wrapper) {
    if (wrapper && WTOriginalUpdate) WTOriginalUpdate(wrapper, NSSelectorFromString(@"updateContentSizeIfNeeded"));
}
static void WTDetach(UIView *wrapper) {
    if (!wrapper) return;
    WTPluginSettingsCard *row = objc_getAssociatedObject(wrapper, &WTRowKey);
    if (!row) return;
    [row removeFromSuperview];
    objc_setAssociatedObject(wrapper, &WTRowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTRefresh(wrapper);
}
static void WTReconcile(UIViewController *host) {
    if (!WTRNScrollClass || !WTOriginalUpdate || !WTOriginalSize || !WTReady(host)) return;
    UIView *root=host.viewIfLoaded;
    UIView *found=WTFindMenu(root,root);
    NSHashTable<UIView *> *box=objc_getAssociatedObject(host,&WTHostScrollKey);
    UIView *old=box.anyObject;
    if (old!=found) {
        WTDetach(old);
        [box removeAllObjects];
    }
    if (!found) {
        if (!objc_getAssociatedObject(host,&WTReportKey)) {
            objc_setAssociatedObject(host,&WTReportKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            WTLog(@"插件设置：尚未匹配首页设置列表；关于页原生入口可按条件启用");
        }
        return;
    }
    UIScrollView *scroll=WTNativeScroll(found);
    UIView *content=WTObject(found,NSSelectorFromString(@"contentView"));
    CGSize base=WTOriginalSize(found,@selector(contentSize));
    CGFloat viewportWidth=scroll.bounds.size.width;
    if (!scroll || ![content isKindOfClass:UIView.class] || !isfinite(base.height) ||
        base.height<=0 || viewportWidth<200) {
        WTDetach(found);
        return;
    }
    if (!box) {
        box=[NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(host,&WTHostScrollKey,box,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [box addObject:found];
    NSMutableDictionary<NSNumber *,UIView *> *labels=[NSMutableDictionary dictionary];
    WTCollectLabels(content,labels);
    UIView *leftLabel=labels[@1], *rightLabel=labels[@2], *singleLabel=labels[@8];
    UIView *lef=WTCardForLabel(leftLabel,content,scroll), *rig=WTCardForLabel(rightLabel,content,scroll);
    if (!lef || !rig || !WTEntryValidGrid(WTBox([lef convertRect:lef.bounds toView:scroll]),
                                         WTBox([rig convertRect:rig.bounds toView:scroll]),viewportWidth)) {
        // Other known pair in More, same grid. Both labels lie in the matched menu.
        leftLabel=labels[@4]; rightLabel=labels[@16];
        lef=WTCardForLabel(leftLabel,content,scroll); rig=WTCardForLabel(rightLabel,content,scroll);
    }
    CGRect left=lef ? [lef convertRect:lef.bounds toView:scroll] : CGRectZero;
    CGRect right=rig ? [rig convertRect:rig.bounds toView:scroll] : CGRectZero;
    BOOL grid=WTEntryValidGrid(WTBox(left),WTBox(right),viewportWidth);
    UIView *single=WTCardForLabel(singleLabel,content,scroll);
    WTEntryBox vacant={0};
    BOOL inlineCard=grid && single && WTEntryVacantSlot(WTBox([single convertRect:single.bounds toView:scroll]),
                        WTBox(left),WTBox(right),viewportWidth,&vacant);
    CGRect slot=WTRect(vacant);
    if (inlineCard) {
        // A right-hand slot is accepted only if no rendered native content
        // occupies it. In particular do not duplicate a second feature in
        // that row when the app receives a different configuration.
        CGRect padded=CGRectInset(slot,2,2);
        inlineCard=CGRectGetMaxY(slot)<=base.height+.5 && !WTSlotOccupied(content,content,scroll,padded);
    }
    UIView *sample=inlineCard ? single : (grid ? lef : nil);
    UIView *label=inlineCard ? singleLabel : (grid ? leftLabel : nil);
    CGRect target=slot;
    if (!inlineCard) {
        CGFloat margin=grid ? CGRectGetMinX(left) : MAX(16,viewportWidth*.05);
        CGFloat gap=grid ? CGRectGetMinX(right)-CGRectGetMaxX(left) : MAX(10,viewportWidth*.035);
        CGFloat width=grid ? CGRectGetWidth(left) : (viewportWidth-2*margin-gap)*.5;
        CGFloat height=grid ? CGRectGetHeight(left) : 94;
        // Real lower content row. Do not rely on old UI clipping at base.height
        // or replace RN's contentSize with appended height on repeated passes.
        CGFloat spacing=MAX(10,MIN(20,gap));
        target=CGRectMake(margin,base.height+spacing,width,height);
    }
    if (!WTEntryValid(WTBox(target)) || CGRectGetMaxX(target)>viewportWidth+1) {
        WTDetach(found);
        return;
    }
    WTPluginSettingsCard *tile=objc_getAssociatedObject(found,&WTRowKey);
    BOOL changed=!tile || tile.appended==inlineCard;
    if (!tile) {
        tile=[WTPluginSettingsCard new];
        objc_setAssociatedObject(found,&WTRowKey,tile,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    tile.hostPage=host;
    tile.hostWrapper=found;
    tile.appended=!inlineCard;
    tile.requiredBottom=CGRectGetMaxY(target);
    WTStyleCard(tile,sample,label,inlineCard,target);
    // This is an unmanaged UIKit leaf in scroll CONTENT coordinates, not a
    // window/screen overlay. RN retains its own content and layout unchanged.
    if (tile.superview!=scroll) [scroll addSubview:tile];
    else if (scroll.subviews.lastObject!=tile) [scroll bringSubviewToFront:tile];
    tile.hidden=NO;
    WTRefresh(found);
    if (changed) WTLog(@"插件设置：首页%@", inlineCard ? @"双列空位卡片" : @"双列尾部卡片");
}
static void WTQueueAfter(UIViewController *host, int64_t delay) {
    if (!host || objc_getAssociatedObject(host, &WTPendingKey)) return;
    objc_setAssociatedObject(host, &WTPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIViewController *weak = host;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay), dispatch_get_main_queue(), ^{
        UIViewController *h = weak;
        if (!h) return;
        objc_setAssociatedObject(h, &WTPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        WTReconcile(h);
    });
}
static void WTQueue(UIViewController *host) { WTQueueAfter(host, 100 * NSEC_PER_MSEC); }
static UIViewController *WTHostForView(UIView *view) {
    for (UIResponder *r = view; r; r = r.nextResponder) {
        if ([r isKindOfClass:WTMainClass]) return (UIViewController *)r;
    }
    return nil;
}
static void WTScrollUpdate(UIView *wrapper, SEL sel) {
    WTPluginSettingsCard *tile=objc_getAssociatedObject(wrapper,&WTRowKey);
    if (tile && !tile.hidden && tile.superview && tile.appended) {
        CGSize base=WTOriginalSize(wrapper,@selector(contentSize));
        if (base.height>CGRectGetMinY(tile.frame)) tile.hidden=YES;
    }
    WTOriginalUpdate(wrapper, sel);
    if (!wrapper.window) return;
    UIViewController *host = WTHostForView(wrapper);
    if (!host) return;
    CGRect bounds = wrapper.bounds;
    CGSize size = WTOriginalSize(wrapper, @selector(contentSize));
    CGRect geometry = (CGRect){CGPointMake(bounds.size.width, bounds.size.height), size};
    NSValue *last = objc_getAssociatedObject(wrapper, &WTLastSizeKey);
    if (last && CGRectEqualToRect(geometry, last.CGRectValue)) {
        // An RN route can reuse the wrapper with different children at exactly
        // the same size. Its next transaction must revalidate the menu too.
        // Coalesce; do not attach to scrollViewDidScroll: or the keyboard.
        if (bounds.size.width >= CGRectGetWidth(host.viewIfLoaded.bounds)*0.8 && bounds.size.height >= 120)
            WTQueueAfter(host, 450 * NSEC_PER_MSEC);
        return;
    }
    objc_setAssociatedObject(wrapper, &WTLastSizeKey, [NSValue valueWithCGRect:geometry], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTQueue(host);
}
static void WTScrollMoved(UIView *wrapper, SEL sel) {
    WTOriginalMove(wrapper, sel);
    if (!wrapper.window) {
        if (objc_getAssociatedObject(wrapper, &WTRowKey)) WTDetach(wrapper);
        return;
    }
    WTQueue(WTHostForView(wrapper));
}
static void WTMainAppeared(UIViewController *host, SEL sel, BOOL animated) {
    WTMainAppearIMP(host, sel, animated);
    [WTMainHosts addObject:host];
    WTQueue(host);
    // Initial JS layout may finish after the UIKit appearance transition.
    __weak UIViewController *weak = host;
    for (NSNumber *delay in @[@0.6,@2.0,@5.0])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue*NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ WTQueue(weak); });
}
static void WTAboutAppeared(UIViewController *host, SEL sel, BOOL animated) {
    WTAboutAppearIMP(host, sel, animated);
    UINavigationController *nav = host.navigationController;
    if (!nav || nav.navigationBarHidden || nav.topViewController != host) return;
    UIBarButtonItem *item = objc_getAssociatedObject(host, &WTAboutItemKey);
    // If the normal menu has a mounted row, do not add a second entry.
    BOOL found = NO;
    for (UIViewController *page in nav.viewControllers) {
        if (![page isKindOfClass:WTMainClass]) continue;
        NSHashTable *box = objc_getAssociatedObject(page, &WTHostScrollKey);
        UIView *wrapper = box.anyObject;
        found = wrapper && objc_getAssociatedObject(wrapper, &WTRowKey);
        if (found) break;
    }
    NSMutableArray *items = [host.navigationItem.rightBarButtonItems mutableCopy] ?: [NSMutableArray array];
    if (found) {
        if (item && [items containsObject:item]) {
            [items removeObjectIdenticalTo:item];
            host.navigationItem.rightBarButtonItems = items;
        }
        return;
    }
    if (!item) {
        __weak UIViewController *weak = host;
        UIAction *action = [UIAction actionWithTitle:@"插件设置" image:nil identifier:nil handler:^(__unused UIAction *a) {
            WTOpen(weak);
        }];
        item = [[UIBarButtonItem alloc] initWithPrimaryAction:action];
        objc_setAssociatedObject(host, &WTAboutItemKey, item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![items containsObject:item]) {
        [items addObject:item];
        host.navigationItem.rightBarButtonItems = items;
        WTLog(@"插件设置：已启用关于页原生导航入口");
    }
}
static BOOL WTMethod(Class cls, SEL sel, const char *ret) {
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m || method_getNumberOfArguments(m) != 2) return NO;
    char type[128] = {};
    method_getReturnType(m, type, sizeof(type));
    return strcmp(type,ret)==0;
}
void WTInstallAppEntry(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        WTMainHosts = [NSHashTable weakObjectsHashTable];
        WTMainClass = NSClassFromString(@"WBMainRNViewController");
        Class about = NSClassFromString(@"WBAboutViewController");
        WTAboutAppearIMP = (void *)WTReplaceMethod(about,@selector(viewDidAppear:),(IMP)WTAboutAppeared,'v',3);
        WTRNTextClass = NSClassFromString(@"RCTTextView");
        WTRNImageClass = NSClassFromString(@"RCTImageView");
        Ivar textStorage = WTRNTextClass ? class_getInstanceVariable(WTRNTextClass,"_textStorage") : NULL;
        if (textStorage && strcmp(ivar_getTypeEncoding(textStorage),"@\"NSTextStorage\"")==0)
            WTRNTextStorage = textStorage;
        Class rn = NSClassFromString(@"RCTScrollView");
        SEL update = NSSelectorFromString(@"updateContentSizeIfNeeded");
        if (WTMainClass && WTRNTextClass && WTMethod(rn,@selector(contentSize),@encode(CGSize)) &&
            WTMethod(rn,update,@encode(void)) && WTMethod(rn,@selector(didMoveToWindow),@encode(void)) &&
            WTMethod(rn,NSSelectorFromString(@"scrollView"),@encode(id)) &&
            WTMethod(rn,NSSelectorFromString(@"contentView"),@encode(id))) {
            WTRNScrollClass = rn;
            WTOriginalSize = (void *)WTReplaceMethod(rn,@selector(contentSize),(IMP)WTContentSize,'{',2);
            WTOriginalUpdate = (void *)WTReplaceMethod(rn,update,(IMP)WTScrollUpdate,'v',2);
            WTOriginalMove = (void *)WTReplaceMethod(rn,@selector(didMoveToWindow),(IMP)WTScrollMoved,'v',2);
            WTMainAppearIMP = (void *)WTReplaceMethod(WTMainClass,@selector(viewDidAppear:),(IMP)WTMainAppeared,'v',3);
        }
        // A first-run system sheet may keep the app inactive past the initial
        // probes. Only recheck already-known pages; never attach to a window.
        if (WTMainAppearIMP) {
            NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
            for (NSString *event in @[UIWindowDidBecomeKeyNotification, UISceneDidActivateNotification,
                                      @"RCTContentDidAppearNotification"]) {
                [center addObserverForName:event object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
                    for (UIViewController *page in WTMainHosts.allObjects) {
                        UIWindow *window = page.viewIfLoaded.window;
                        if (!window) continue;
                        if ([n.name isEqual:UIWindowDidBecomeKeyNotification] && window != n.object) continue;
                        if ([n.name isEqual:UISceneDidActivateNotification] && window.windowScene != n.object) continue;
                        WTQueue(page);
                    }
                }];
            }
        }
        WTLog(@"插件设置入口：列表 ABI=%d 关于 ABI=%d", WTMainAppearIMP != NULL, WTAboutAppearIMP != NULL);
    });
}
