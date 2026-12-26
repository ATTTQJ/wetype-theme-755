#import "WTSkinSurface.h"
#import "WTTheme.h"
#import <objc/runtime.h>
#import <math.h>

static char WTSurfaceLayerKey, WTSurfaceSpecKey;
static NSCache *WTImageCache;
static NSCache *WTRenderCache;
static char WTMaterialKey, WTMaterialSpecKey;

void WTPurgeSkinImages(void) {
    [WTImageCache removeAllObjects];
    [WTRenderCache removeAllObjects];
}

void WTTrimSkinRendersOnHide(void) {
    [WTRenderCache removeAllObjects];
}

static UIImage *WTSurfaceImage(NSDictionary *spec, NSURL *directory) {
    NSString *name = WTAssetFileName(spec);
    if (!name) return nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        WTImageCache = [NSCache new];
        WTImageCache.totalCostLimit = 10 * 1024 * 1024;
        WTImageCache.countLimit = 64;
    });
    UIImage *cached = [WTImageCache objectForKey:name];
    if (cached) return cached;
    UIImage *image = directory ? [UIImage imageWithContentsOfFile:[directory URLByAppendingPathComponent:name].path] : nil;
    if (!image) {
        NSURL *shared = WTAssetURL(spec);
        if (shared) image = [UIImage imageWithContentsOfFile:shared.path];
    }
    CGImageRef cg = image.CGImage;
    if (!cg || CGImageGetWidth(cg) > 1440 || CGImageGetHeight(cg) > 1440) return nil;
    [WTImageCache setObject:image forKey:name cost:CGImageGetBytesPerRow(cg)*CGImageGetHeight(cg)];
    return image;
}

// Render each distinct material once per size. A row of matching keys shares one CGImage.
// Glass is always a UIKit effect underneath this transparent edge/texture layer.
static UIImage *WTRenderDetail(NSArray *identity, CGSize size, void (^draw)(CGContextRef, CGRect)) {
    if (!isfinite(size.width) || !isfinite(size.height) || size.width < 1 || size.height < 1 ||
        size.width > 2048 || size.height > 2048) return nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        WTRenderCache = [NSCache new];
        WTRenderCache.countLimit = 96;
        WTRenderCache.totalCostLimit = 6 * 1024 * 1024;
    });
    CGFloat scale = MIN(UIScreen.mainScreen.scale, 1440 / MAX(size.width, size.height));
    NSArray *key = @[identity, @(size.width), @(size.height), @(scale)];
    UIImage *cached = [WTRenderCache objectForKey:key];
    if (cached) return cached;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    format.scale = scale;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        draw(ctx.CGContext, (CGRect){CGPointZero, size});
    }];
    CGImageRef bitmap = image.CGImage;
    if (bitmap) [WTRenderCache setObject:image forKey:key cost:CGImageGetBytesPerRow(bitmap) * CGImageGetHeight(bitmap)];
    return image;
}

static UIImage *WTTiledSurface(NSDictionary *spec, NSURL *directory, CGSize size) {
    UIImage *source = WTSurfaceImage(spec, directory);
    if (!source || source.size.width < 1 || source.size.height < 1) return nil;
    CGFloat width = [spec[@"tileWidth"] doubleValue];
    return WTRenderDetail(@[@"tile", spec[@"file"], @(width)], size, ^(CGContextRef ctx, CGRect bounds) {
        CGFloat factor = width / source.size.width;
        // Avoid pathological sub-pixel repeats for extremely wide source strips.
        CGFloat vertical = MAX(factor, 1 / source.size.height);
        CGContextScaleCTM(ctx, factor, vertical);
        [source drawAsPatternInRect:CGRectMake(0, 0, bounds.size.width / factor, bounds.size.height / vertical)];
    });
}

static UIImage *WTMaterialImage(NSDictionary *spec, CGSize size, CGFloat radius) {
    return WTRenderDetail(@[@"material", spec, @(radius)], size, ^(CGContextRef ctx, CGRect bounds) {
        UIBezierPath *outline = [UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:radius];
        [outline addClip];
        NSDictionary *lines = spec[@"lines"];
        if (lines) {
            CGFloat pitch = [lines[@"size"] doubleValue];
            CGContextSetStrokeColorWithColor(ctx, WTColorFromComponents(lines[@"color"]).CGColor);
            CGContextSetLineWidth(ctx, MIN(1, pitch / 5));
            for (CGFloat x = -size.height; x <= size.width; x += pitch) {
                CGContextMoveToPoint(ctx, x, size.height);
                CGContextAddLineToPoint(ctx, x + size.height, 0);
            }
            CGContextStrokePath(ctx);
        }
        NSDictionary *light = spec[@"light"];
        if (light) {
            UIColor *color = WTColorFromComponents(light[@"color"]);
            NSArray *colors = @[(__bridge id)color.CGColor, (__bridge id)[color colorWithAlphaComponent:0].CGColor];
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
            if (gradient) {
                CGPoint end = CGPointMake(0, size.height * [light[@"size"] doubleValue] / 100);
                CGContextDrawLinearGradient(ctx, gradient, CGPointZero, end, 0);
                CGGradientRelease(gradient);
            }
            CGColorSpaceRelease(space);
        }
        NSDictionary *shade = spec[@"shade"];
        if (shade) {
            CGFloat blur = [shade[@"size"] doubleValue], y = [shade[@"y"] doubleValue];
            CGFloat pad = 3 * blur + fabs(y) + 2;
            UIBezierPath *ring = [UIBezierPath bezierPathWithRect:CGRectInset(bounds, -pad, -pad)];
            [ring appendPath:outline];
            ring.usesEvenOddFillRule = YES;
            CGContextSaveGState(ctx);
            CGContextSetShadowWithColor(ctx, CGSizeMake(0, y), blur, WTColorFromComponents(shade[@"color"]).CGColor);
            [UIColor.blackColor setFill];
            [ring fill];
            CGContextRestoreGState(ctx);
        }
        NSDictionary *stroke = spec[@"stroke"];
        if (stroke) {
            outline.lineWidth = 2 * [stroke[@"size"] doubleValue];
            [WTColorFromComponents(stroke[@"color"]) setStroke];
            [outline stroke];
        }
    });
}

void WTUpdateSkinMaterial(CALayer *host, NSDictionary *spec, CGRect frame, CGFloat radius, CALayer *underlay) {
    CALayer *layer = objc_getAssociatedObject(host, &WTMaterialKey);
    if (!spec.count || CGRectIsEmpty(frame)) {
        if (layer) {
            [layer removeFromSuperlayer];
            objc_setAssociatedObject(host, &WTMaterialKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    radius = MIN(radius, MIN(frame.size.width, frame.size.height) / 2);
    BOOL current = layer && CGSizeEqualToSize(frame.size, layer.bounds.size) &&
        layer.cornerRadius == radius && [spec isEqual:objc_getAssociatedObject(layer, &WTMaterialSpecKey)];
    BOOL hasUnderlay = underlay && underlay.superlayer == host;
    BOOL install = layer.superlayer != host;
    if (!install && hasUnderlay) {
        NSArray *siblings = host.sublayers;
        install = [siblings indexOfObjectIdenticalTo:layer] < [siblings indexOfObjectIdenticalTo:underlay];
    }
    if (current && !install && CGRectEqualToRect(layer.frame, frame)) return;
    if (!layer) {
        layer = [CALayer layer];
        objc_setAssociatedObject(host, &WTMaterialKey, layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!current) {
        UIImage *image = WTMaterialImage(spec, frame.size, radius);
        layer.contents = (__bridge id)image.CGImage;
        layer.cornerRadius = radius;
        objc_setAssociatedObject(layer, &WTMaterialSpecKey, spec, OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    if (!CGRectEqualToRect(layer.frame, frame)) layer.frame = frame;
    if (install && hasUnderlay) [host insertSublayer:layer above:underlay];
    else if (install) [host insertSublayer:layer atIndex:0];
    [CATransaction commit];
}

// Keep native shadows, text, icons and hit testing on the original view.
CALayer *WTUpdateSkinSurface(CALayer *host, NSDictionary *spec, CGRect frame, CGFloat radius, NSURL *directory) {
    if (!host) return nil;
    CALayer *layer = objc_getAssociatedObject(host, &WTSurfaceLayerKey);
    if (!spec && !layer) return nil;
    BOOL same = layer && [spec isEqual:objc_getAssociatedObject(layer, &WTSurfaceSpecKey)];
    if (same && layer.superlayer == host && CGRectEqualToRect(layer.frame, frame) && layer.cornerRadius == radius) return layer;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!same) {
        [layer removeFromSuperlayer];
        layer = nil;
        if (spec[@"file"]) {
            BOOL tile = [spec[@"mode"] isEqual:@"tile"];
            UIImage *image = tile ? WTTiledSurface(spec, directory, frame.size) : WTSurfaceImage(spec, directory);
            if (image) {
                layer = [CALayer layer];
                layer.contents = (__bridge id)image.CGImage;
                NSString *mode = spec[@"mode"];
                layer.contentsGravity = [mode isEqual:@"fit"] ? kCAGravityResizeAspect :
                    [mode isEqual:@"cover"] ? kCAGravityResizeAspectFill : kCAGravityResize;
            }
        } else if (spec) {
            CAGradientLayer *gradient = [CAGradientLayer layer];
            gradient.colors = @[(__bridge id)WTColorFromComponents(spec[@"from"]).CGColor,
                                (__bridge id)WTColorFromComponents(spec[@"to"]).CGColor];
            CGFloat angle = [spec[@"angle"] doubleValue] * M_PI / 180;
            CGFloat dx = cos(angle), dy = sin(angle);
            CGFloat scale = .5 / MAX(fabs(dx), fabs(dy));
            gradient.startPoint = CGPointMake(.5-dx*scale, .5-dy*scale);
            gradient.endPoint = CGPointMake(.5+dx*scale, .5+dy*scale);
            layer = gradient;
        }
        if (layer) {
            layer.opacity = [spec[@"opacity"] floatValue];
            layer.masksToBounds = YES;
            objc_setAssociatedObject(layer, &WTSurfaceSpecKey, spec, OBJC_ASSOCIATION_COPY_NONATOMIC);
        }
        objc_setAssociatedObject(host, &WTSurfaceLayerKey, layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (layer) {
        if (layer.superlayer != host) [host insertSublayer:layer atIndex:0];
        if (same && [spec[@"mode"] isEqual:@"tile"] && !CGSizeEqualToSize(layer.bounds.size, frame.size))
            layer.contents = (__bridge id)WTTiledSurface(spec, directory, frame.size).CGImage;
        layer.frame = frame;
        layer.cornerRadius = radius;
        if ([spec[@"mode"] isEqual:@"slice"]) {
            CGFloat inset = [spec[@"inset"] doubleValue]/100;
            CGImageRef image = (__bridge CGImageRef)layer.contents;
            // Keep both edge pairs inside narrow keys even for large source images.
            CGFloat ratio = MAX(CGImageGetWidth(image)/MAX(1, frame.size.width),
                                CGImageGetHeight(image)/MAX(1, frame.size.height));
            layer.contentsScale = MAX(UIScreen.mainScreen.scale, ratio*inset*2 + .01);
            layer.contentsCenter = CGRectInset(CGRectMake(0, 0, 1, 1), inset, inset);
        }
    }
    [CATransaction commit];
    return layer;
}

static char WTDecorationsKey, WTLayerItemsKey, WTLayerSelectionKey;

static void WTConfigureDecorationContent(CALayer *layer, NSDictionary *item, CGSize panel, NSURL *directory) {
    CGFloat width = panel.width * [item[@"size"] doubleValue];
    CGFloat height = width;
    if (item[@"file"]) {
        UIImage *image = WTSurfaceImage(item, directory);
        layer.contents = (__bridge id)image.CGImage;
        layer.contentsGravity = kCAGravityResizeAspect;
        if (image) {
            CGFloat ratio = image.size.width / MAX(1, image.size.height);
            if (ratio > 1) height /= ratio;
            else width *= ratio;
        }
    } else {
        NSString *text = item[@"text"];
        CATextLayer *label = (CATextLayer *)layer;
        UIFont *base = [UIFont systemFontOfSize:32 weight:UIFontWeightSemibold];
        CGSize natural = [text sizeWithAttributes:@{NSFontAttributeName:base}];
        CGFloat size = MIN(panel.height, 32 * width / MAX(natural.width, natural.height));
        UIFont *font = [base fontWithSize:MAX(2, size)];
        UIColor *ink = WTColorFromComponents(item[@"color"]) ?: UIColor.labelColor;
        NSAttributedString *caption = [[NSAttributedString alloc] initWithString:text
            attributes:@{NSFontAttributeName:font, NSForegroundColorAttributeName:ink}];
        label.contentsScale = UIScreen.mainScreen.scale;
        label.alignmentMode = kCAAlignmentCenter;
        label.string = caption;
        width = ceil(caption.size.width) + 4;
        height = ceil(caption.size.height) + 2;
    }
    layer.bounds = CGRectMake(0, 0, width, height);
}

static void WTPositionDecoration(CALayer *layer, NSDictionary *item, CGSize panel) {
    layer.position = CGPointMake(panel.width * [item[@"x"] doubleValue], panel.height * [item[@"y"] doubleValue]);
    layer.affineTransform = CGAffineTransformMakeRotation([item[@"angle"] doubleValue] * M_PI / 180);
    layer.opacity = [item[@"opacity"] floatValue];
}

void WTUpdateSkinLayers(CALayer *host, NSArray *items, NSURL *directory, NSInteger selection) {
    CALayer *plane = objc_getAssociatedObject(host, &WTDecorationsKey);
    if (!items.count || CGRectIsEmpty(host.bounds)) {
        if (plane) {
            [plane removeFromSuperlayer];
            objc_setAssociatedObject(host, &WTDecorationsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    NSArray *previous = objc_getAssociatedObject(plane, &WTLayerItemsKey);
    NSNumber *selected = objc_getAssociatedObject(plane, &WTLayerSelectionKey);
    BOOL resized = !plane || !CGRectEqualToRect(plane.frame, host.bounds);
    if (!resized && plane.superlayer == host && [previous isEqual:items] && selected.integerValue == selection) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!plane) {
        plane = [CALayer layer];
        plane.masksToBounds = YES;
        plane.zPosition = 1;
        objc_setAssociatedObject(host, &WTDecorationsKey, plane, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (plane.superlayer != host) [host addSublayer:plane];
    plane.frame = host.bounds;
    plane.cornerRadius = host.cornerRadius;
    // Reuse unchanged sublayers while the selected item is being dragged.
    NSArray<CALayer *> *old = plane.sublayers;
    NSMutableArray *layers = [NSMutableArray new];
    for (NSUInteger i = 0; i < items.count; i++) {
        NSDictionary *item = items[i];
        CALayer *layer = i < previous.count && i < old.count ? old[i] : nil;
        if (layer && [layer isKindOfClass:CATextLayer.class] != (item[@"text"] != nil)) layer = nil;
        NSDictionary *prior = layer ? previous[i] : nil;
        if (!layer || resized || ![prior isEqual:item]) {
            BOOL sameContents = item[@"file"] ? [item[@"file"] isEqual:prior[@"file"]] :
                [item[@"text"] isEqual:prior[@"text"]] && [item[@"color"] isEqual:prior[@"color"]];
            if (!layer) layer = item[@"text"] ? [CATextLayer layer] : [CALayer layer];
            if (resized || !sameContents || ![prior[@"size"] isEqual:item[@"size"]])
                WTConfigureDecorationContent(layer, item, host.bounds.size, directory);
            WTPositionDecoration(layer, item, host.bounds.size);
        }
        [layers addObject:layer];
    }
    if (selection >= 0 && (NSUInteger)selection < layers.count) {
        CALayer *source = layers[selection];
        CALayer *outline = old.count > previous.count ? old.lastObject : [CALayer layer];
        outline.bounds = CGRectInset(source.bounds, -3, -3);
        outline.position = source.position;
        outline.affineTransform = source.affineTransform;
        outline.borderColor = UIColor.systemBlueColor.CGColor;
        outline.borderWidth = 2;
        outline.cornerRadius = 4;
        [layers addObject:outline];
    }
    if (![old isEqualToArray:layers]) plane.sublayers = layers;
    objc_setAssociatedObject(plane, &WTLayerItemsKey, items, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(plane, &WTLayerSelectionKey, @(selection), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [CATransaction commit];
}

static BOOL WTHitsDecoration(CALayer *layer, CALayer *host, CGPoint point) {
    CGRect box = layer.bounds;
    CGRect hit = CGRectInset(box, MIN(0, (box.size.width - 28)/2), MIN(0, (box.size.height - 28)/2));
    return CGRectContainsPoint(hit, [layer convertPoint:point fromLayer:host]);
}

NSInteger WTSkinLayerAtPoint(CALayer *host, CGPoint point, NSInteger preferred) {
    CALayer *plane = objc_getAssociatedObject(host, &WTDecorationsKey);
    if (!plane) return -1;
    NSArray *items = objc_getAssociatedObject(plane, &WTLayerItemsKey);
    NSArray<CALayer *> *layers = plane.sublayers;
    NSUInteger count = MIN(items.count, layers.count);
    if ((NSUInteger)preferred < count && WTHitsDecoration(layers[preferred], host, point)) return preferred;
    for (NSInteger i = (NSInteger)count - 1; i >= 0; i--)
        if (WTHitsDecoration(layers[i], host, point)) return i;
    return -1;
}

CGRect WTRegionRect(CGRect bounds, NSDictionary *spec, BOOL panel) {
    if (!spec.count || CGRectIsEmpty(bounds)) return bounds;
    CGFloat dx = MIN([spec[@"inset"] doubleValue], MAX(0, (bounds.size.width - 1) / 2));
    CGFloat dy = panel ? MIN([spec[@"top"] doubleValue], MAX(0, bounds.size.height - 1)) :
        spec[@"height"] ? MAX(0, (bounds.size.height - [spec[@"height"] doubleValue]) / 2) : 0;
    return CGRectMake(bounds.origin.x + dx, bounds.origin.y + dy, bounds.size.width - 2 * dx,
                      bounds.size.height - (panel ? dy : 2 * dy));
}

UIColor *WTRegionColor(NSDictionary *spec, BOOL dark, NSString *role) {
    if (!spec.count) return nil;
    return WTColorFromComponents(spec[[(dark ? @"dark" : @"light") stringByAppendingString:role]]);
}

static char WTAmbientKey, WTAmbientSpecKey;

void WTRegionBorder(CALayer *host, NSDictionary *spec, BOOL dark, CGRect frame, CGFloat radius, CALayer *base) {
    static char token;
    CALayer *ring = objc_getAssociatedObject(host, &token);
    CGFloat width = [spec[@"border"] doubleValue];
    if (!width || CGRectIsEmpty(frame)) {
        if (ring) {
            [ring removeFromSuperlayer];
            objc_setAssociatedObject(host, &token, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!ring) {
        ring = [CALayer layer];
        ring.cornerCurve = kCACornerCurveContinuous;
        objc_setAssociatedObject(host, &token, ring, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CALayer *below = objc_getAssociatedObject(host, &WTAmbientKey) ?: objc_getAssociatedObject(host, &WTMaterialKey) ?: base;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    ring.frame = frame;
    ring.cornerRadius = MIN(radius, MIN(frame.size.width, frame.size.height) / 2);
    ring.borderWidth = width;
    ring.borderColor = (WTRegionColor(spec, dark, @"Stroke") ?: [UIColor colorWithWhite:dark alpha:.26]).CGColor;
    if (below && below.superlayer == host) {
        if (ring.superlayer != host || [host.sublayers indexOfObjectIdenticalTo:ring] < [host.sublayers indexOfObjectIdenticalTo:below])
            [host insertSublayer:ring above:below];
    } else if (!ring.superlayer) [host insertSublayer:ring atIndex:0];
    [CATransaction commit];
}

// The render server drives one gradient and one bounded emitter per visible panel.
BOOL WTAmbientAllowed(void) {
    return !UIAccessibilityIsReduceMotionEnabled() && !NSProcessInfo.processInfo.lowPowerModeEnabled;
}

void WTStopAmbient(CALayer *host) {
    CALayer *current = objc_getAssociatedObject(host, &WTAmbientKey);
    if (!current) return;
    [current removeFromSuperlayer];
    objc_setAssociatedObject(host, &WTAmbientKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WTFlow(CALayer *layer, NSDictionary *spec, UIColor *color) {
    NSString *mode = spec[@"flow"];
    if ([mode isEqual:@"none"]) return;
    BOOL drift = [mode isEqual:@"drift"];
    CAGradientLayer *glow = [CAGradientLayer layer];
    glow.frame = layer.bounds;
    glow.startPoint = CGPointMake(.05, .1);
    glow.endPoint = CGPointMake(.95, .9);
    UIColor *clear = [color colorWithAlphaComponent:0];
    glow.colors = @[(__bridge id)clear.CGColor, (__bridge id)color.CGColor, (__bridge id)clear.CGColor];
    glow.locations = @[@0, @.5, @1];
    glow.opacity = .48;
    [layer addSublayer:glow];
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:drift ? @"locations" : @"opacity"];
    animation.fromValue = drift ? @[@(-.45), @.04, @.53] : @.06;
    animation.toValue = drift ? @[@.47, @.96, @1.45] : @.52;
    animation.autoreverses = YES;
    animation.duration = (drift ? 6.5 : 3.5) / [spec[@"speed"] doubleValue];
    animation.repeatCount = HUGE_VALF;
    animation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [glow addAnimation:animation forKey:@"wt.flow"];
}

static UIImage *WTParticleShape(BOOL star) {
    // Small white alpha masks, tinted by the cell. No per-frame bitmap generation.
    static UIImage *dot, *spark;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        format.scale = 1;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24,24) format:format];
        dot = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
            [UIColor.whiteColor setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(2,2,20,20)] fill];
        }];
        spark = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
            UIBezierPath *path = [UIBezierPath bezierPath];
            for (int i = 0; i < 8; i++) {
                CGFloat r = i % 2 ? 3.2 : 11.5;
                CGPoint point = CGPointMake(12+r*cos(i*M_PI_4), 12+r*sin(i*M_PI_4));
                if (i) [path addLineToPoint:point]; else [path moveToPoint:point];
            }
            [path closePath];
            [UIColor.whiteColor setFill];
            [path fill];
        }];
    });
    return star ? spark : dot;
}

static void WTParticles(CALayer *layer, NSDictionary *spec, UIColor *color) {
    NSString *mode = spec[@"particles"];
    if ([mode isEqual:@"none"]) return;
    BOOL snow = [mode isEqual:@"snow"], star = [mode isEqual:@"stars"];
    CGSize size = layer.bounds.size;
    CAEmitterLayer *emitter = [CAEmitterLayer layer];
    emitter.frame = layer.bounds;
    emitter.emitterShape = snow ? kCAEmitterLayerLine : kCAEmitterLayerRectangle;
    emitter.emitterMode = kCAEmitterLayerVolume;
    emitter.emitterPosition = CGPointMake(size.width / 2, snow ? -4 : size.height / 2);
    emitter.emitterSize = CGSizeMake(size.width, snow ? 0 : size.height);
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    cell.contents = (__bridge id)WTParticleShape(star).CGImage;
    cell.color = color.CGColor;
    cell.scale = star ? .44 : snow ? .21 : .14;
    cell.scaleRange = cell.scale * .48;
    cell.spinRange = star ? 1.2 : 0;
    cell.lifetime = snow ? 7 : star ? 2.8 : 5;
    // Playback speed scales the timebase, not the maximum particle count.
    cell.birthRate = (4 + 28 * [spec[@"density"] doubleValue]) / cell.lifetime;
    cell.velocity = snow ? (size.height + 12) / 5.5 : star ? 3 : 10;
    cell.velocityRange = cell.velocity * .22;
    cell.emissionLongitude = snow ? M_PI_2 : -M_PI_2;
    cell.emissionRange = snow ? .4 : 1;
    cell.alphaSpeed = -CGColorGetAlpha(color.CGColor) * (snow ? .5 : 1) / cell.lifetime;
    emitter.emitterCells = @[cell];
    emitter.beginTime = [layer convertTime:CACurrentMediaTime() fromLayer:nil];
    emitter.speed = [spec[@"speed"] floatValue];
    [layer addSublayer:emitter];
}

void WTUpdateAmbient(CALayer *host, NSDictionary *spec, CGRect frame, CGFloat radius, CALayer *base) {
    CALayer *layer = objc_getAssociatedObject(host, &WTAmbientKey);
    if (!spec.count || CGRectIsEmpty(frame) || !WTAmbientAllowed()) {
        if (layer) WTStopAmbient(host);
        return;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!layer || !CGSizeEqualToSize(layer.bounds.size, frame.size) ||
        ![spec isEqual:objc_getAssociatedObject(layer, &WTAmbientSpecKey)]) {
        [layer removeFromSuperlayer];
        layer = [CALayer layer];
        layer.frame = frame;
        layer.cornerCurve = kCACornerCurveContinuous;
        layer.masksToBounds = YES;
        layer.opacity = [spec[@"strength"] floatValue];
        objc_setAssociatedObject(host, &WTAmbientKey, layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(layer, &WTAmbientSpecKey, spec, OBJC_ASSOCIATION_COPY_NONATOMIC);
        UIColor *color = WTColorFromComponents(spec[@"color"]);
        WTFlow(layer, spec, color);
        WTParticles(layer, spec, color);
    }
    if (!CGRectEqualToRect(layer.frame, frame)) layer.frame = frame;
    layer.cornerRadius = MIN(radius, MIN(frame.size.width, frame.size.height)/2);
    CALayer *below = objc_getAssociatedObject(host, &WTMaterialKey) ?: base;
    if (below && below.superlayer == host) {
        if (layer.superlayer != host || [host.sublayers indexOfObjectIdenticalTo:layer] < [host.sublayers indexOfObjectIdenticalTo:below])
            [host insertSublayer:layer above:below];
    } else if (!layer.superlayer) [host insertSublayer:layer atIndex:0];
    [CATransaction commit];
}
