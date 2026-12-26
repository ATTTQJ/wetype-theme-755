#import "WTGlass.h"
#import <objc/message.h>
#import <objc/runtime.h>

// Resolve the public UIKit factory at runtime for builds using pre-26 SDKs.
static Class WTGlassClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (![NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion){26, 0, 0}]) return;
        Class candidate = NSClassFromString(@"UIGlassEffect");
        if ([candidate isSubclassOfClass:UIVisualEffect.class] &&
            [candidate respondsToSelector:NSSelectorFromString(@"effectWithStyle:")]) cls = candidate;
    });
    return cls;
}

BOOL WTSystemGlassAvailable(void) {
    return WTGlassClass() && !UIAccessibilityIsReduceTransparencyEnabled();
}

NSInteger WTKeyGlassMode(NSDictionary *glass, NSString *slot) {
    return [glass[slot && ![slot isEqual:@"space"] ? @"function" : @"keys"] integerValue];
}

static BOOL WTGlassHostSupported(UIView *view) {
    // UIKit disallows masks on ancestors of a visual effect view.
    for (; view; view = view.superview) if (view.layer.mask) return NO;
    return YES;
}

CALayer *WTUpdateGlass(UIView *host, NSInteger mode, CGRect frame, CGFloat radius, CALayer *backdrop) {
    static char token, styleToken;
    UIVisualEffectView *glass = objc_getAssociatedObject(host, &token);
    if (!mode && !glass) return nil;
    if (mode < 1 || mode > 2 || CGRectIsEmpty(frame) || !WTSystemGlassAvailable() || !WTGlassHostSupported(host)) {
        if (glass) {
            [glass removeFromSuperview];
            objc_setAssociatedObject(host, &token, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return nil;
    }
    if (!glass || [objc_getAssociatedObject(glass, &styleToken) integerValue] != mode) {
        SEL factory = NSSelectorFromString(@"effectWithStyle:");
        UIVisualEffect *effect = ((id (*)(id, SEL, NSInteger))objc_msgSend)(WTGlassClass(), factory, mode - 1);
        if (![effect isKindOfClass:UIVisualEffect.class]) return nil;
        if (!glass) {
            glass = [[UIVisualEffectView alloc] initWithEffect:effect];
            glass.userInteractionEnabled = NO;
            glass.accessibilityElementsHidden = YES;
            glass.clipsToBounds = YES;
            glass.layer.cornerCurve = kCACornerCurveContinuous;
            objc_setAssociatedObject(host, &token, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else glass.effect = effect;
        objc_setAssociatedObject(glass, &styleToken, @(mode), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!CGRectEqualToRect(glass.frame, frame)) glass.frame = frame;
    CGFloat corner = MIN(radius, MIN(frame.size.width, frame.size.height) / 2);
    if (glass.layer.cornerRadius != corner) glass.layer.cornerRadius = corner;
    if (glass.superview != host) [host insertSubview:glass atIndex:0];
    // Keep native labels and icon views above the effect, the fill below it.
    if (backdrop && backdrop.superlayer == host.layer) {
        NSArray *siblings = host.layer.sublayers;
        if ([siblings indexOfObjectIdenticalTo:glass.layer] < [siblings indexOfObjectIdenticalTo:backdrop])
            [host.layer insertSublayer:glass.layer above:backdrop];
    }
    return glass.layer;
}
