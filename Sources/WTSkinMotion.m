#import "WTSkinMotion.h"
#import "WTTheme.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <math.h>

static NSString *const WTMotionKey = @"WeTypeTheme.keyPress";
static char WTHeldKey, WTPulseKey;
static NSHashTable<UIView *> *WTPlaying, *WTHeld;

@interface WTKeyPulse : NSObject
@property(nonatomic, weak) CAShapeLayer *accent;
@property(nonatomic, weak) CALayer *artwork;
@end
@implementation WTKeyPulse
@end

static void WTEndPulse(UIView *key, WTKeyPulse *pulse) {
    if (!key || !pulse || objc_getAssociatedObject(key, &WTPulseKey) != pulse) return;
    objc_setAssociatedObject(key, &WTPulseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [WTPlaying removeObject:key];
    [pulse.artwork removeAnimationForKey:WTMotionKey];
    [pulse.accent removeFromSuperlayer];
}

void WTStopAllKeyMotion(void) {
    for (UIView *key in WTPlaying.allObjects)
        WTEndPulse(key, objc_getAssociatedObject(key, &WTPulseKey));
    for (UIView *key in WTHeld.allObjects)
        objc_setAssociatedObject(key, &WTHeldKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [WTHeld removeAllObjects];
}

static void WTAnimatePress(CALayer *layer, NSString *press, CGFloat amount, CFTimeInterval duration) {
    if ([press isEqual:@"none"]) return;
    BOOL lift = [press isEqual:@"lift"];
    BOOL spring = [press isEqual:@"spring"];
    CGFloat depth = MIN(4, CGRectGetHeight(layer.bounds)*.09) * amount;
    CGFloat scale = 1 - (spring ? .135 : .105)*amount;
    CATransform3D peak = lift ? CATransform3DMakeTranslation(0, -depth, 0) : CATransform3DMakeScale(scale, scale, 1);
    CATransform3D rebound = lift ? CATransform3DMakeTranslation(0, depth*.12, 0) :
        CATransform3DMakeScale(1+.048*amount, 1+.048*amount, 1);
    NSValue *rest = [NSValue valueWithCATransform3D:CATransform3DIdentity];
    NSValue *down = [NSValue valueWithCATransform3D:peak];
    CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    animation.additive = YES;
    if (spring || lift) {
        animation.keyTimes = @[@0, @.24, @.61, @1];
        animation.values = @[rest, down, [NSValue valueWithCATransform3D:rebound], rest];
    } else {
        animation.keyTimes = @[@0, @.32, @1];
        animation.values = @[rest, down, rest];
    }
    CAMediaTimingFunction *ease = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    animation.timingFunctions = spring || lift ? @[ease, ease, ease] : @[ease, ease];
    animation.duration = duration;
    [layer addAnimation:animation forKey:WTMotionKey];
}

// All rays share one path. No particle emitters, display links or repeated raster snapshots.
static CAShapeLayer *WTAccent(CALayer *host, NSDictionary *motion, CGFloat strength, CFTimeInterval duration) {
    NSString *effect = motion[@"effect"];
    if ([effect isEqual:@"none"]) return nil;
    BOOL flash = [effect isEqual:@"flash"];
    BOOL rays = [effect isEqual:@"rays"];
    CAShapeLayer *layer = [CAShapeLayer layer];
    layer.frame = host.bounds;
    layer.opacity = 0;
    layer.zPosition = 2;
    UIColor *color = WTColorFromComponents(motion[@"color"]) ?: UIColor.whiteColor;
    CGFloat w = CGRectGetWidth(layer.bounds), h = CGRectGetHeight(layer.bounds);
    CGPoint mid = CGPointMake(w/2, h/2);
    CGFloat r = MIN(w,h)*.43;
    UIBezierPath *path;
    if (flash) {
        path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(layer.bounds, 2, 2) cornerRadius:MIN(r, 9)];
    } else if (rays) {
        path = [UIBezierPath bezierPath];
        for (int i = 0; i < 8; i++) {
            CGFloat dx = r*cos(i*M_PI_4), dy = r*sin(i*M_PI_4);
            [path moveToPoint:CGPointMake(mid.x+dx*.63, mid.y+dy*.63)];
            [path addLineToPoint:CGPointMake(mid.x+dx, mid.y+dy)];
        }
        layer.lineCap = kCALineCapRound;
    } else {
        path = [UIBezierPath bezierPathWithArcCenter:mid radius:r startAngle:0 endAngle:2*M_PI clockwise:YES];
    }
    layer.path = path.CGPath;
    layer.fillColor = flash ? color.CGColor : NULL;
    layer.strokeColor = flash ? NULL : color.CGColor;
    layer.lineWidth = 1 + strength*1.3;
    [host addSublayer:layer];
    CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    fade.values = @[@0, @(strength*(flash ? .45 : .95)), @0];
    fade.keyTimes = @[@0, @.18, @1];
    fade.duration = duration;
    [layer addAnimation:fade forKey:@"fade"];
    if (!flash) {
        CABasicAnimation *expand = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        expand.fromValue = rays ? @.52 : @.16;
        expand.toValue = @1;
        expand.duration = duration;
        expand.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [layer addAnimation:expand forKey:@"expand"];
    }
    return layer;
}

static void WTPerformKeyMotion(UIView *key, NSDictionary *motion, BOOL preview) {
    if (!motion.count || !key.window || key.hidden || MIN(key.bounds.size.width, key.bounds.size.height) < 8 ||
        UIAccessibilityIsReduceMotionEnabled()) return;
    if (!WTPlaying) WTPlaying = [NSHashTable weakObjectsHashTable];
    WTEndPulse(key, objc_getAssociatedObject(key, &WTPulseKey));
    if (WTPlaying.count >= 8) return;
    [WTPlaying addObject:key];
    WTKeyPulse *pulse = [WTKeyPulse new];
    objc_setAssociatedObject(key, &WTPulseKey, pulse, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat amount = [motion[@"strength"] doubleValue];
    CFTimeInterval duration = [motion[@"duration"] doubleValue]/1000;
    __weak UIView *weakKey = key;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [CATransaction setCompletionBlock:^{
        // A rapid second tap may already own the same key.
        WTEndPulse(weakKey, pulse);
    }];
    // Never animate the key UIView's backing transform: presentation geometry
    // belongs to the touch/drag recognizer. Only animate a purely decorative
    // CALayer directly owned by the key; a view-backed layer is not safe.
    CALayer *art = preview ? key.layer : WTObject(key, NSSelectorFromString(@"backgroundLayer"));
    BOOL backedByView = [art isKindOfClass:CALayer.class] &&
        [art.delegate isKindOfClass:UIView.class] && ((UIView *)art.delegate).layer == art;
    if ([art isKindOfClass:CALayer.class] && (preview || (art.superlayer == key.layer && !backedByView))) {
        pulse.artwork = art;
        WTAnimatePress(art, motion[@"press"], amount, duration);
    }
    pulse.accent = WTAccent(key.layer, motion, amount, duration);
    [CATransaction commit];
}

void WTPlayKeyMotion(UIView *key, NSDictionary *motion) { WTPerformKeyMotion(key,motion,YES); }

void WTKeyMotionHighlight(UIView *key, NSDictionary *motion, BOOL down) {
    BOOL held = objc_getAssociatedObject(key, &WTHeldKey) != nil;
    if (!down || !motion.count) {
        if (held) {
            [WTHeld removeObject:key];
            objc_setAssociatedObject(key, &WTHeldKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (held || !key.window || key.hidden) return;
    if (!WTHeld) WTHeld = [NSHashTable weakObjectsHashTable];
    [WTHeld addObject:key];
    objc_setAssociatedObject(key, &WTHeldKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTPerformKeyMotion(key, motion, NO);
}
