#import "WTKeyLayout.h"
#import <TargetConditionals.h>
#import <math.h>
#if TARGET_OS_OSX
// Foundation exposes NSRect accessors on macOS, where the model tests run.
#define CGRectValue rectValue
#define valueWithCGRect valueWithRect
#else
#import <UIKit/UIKit.h>
#endif

CGRect WTKeyCapRectInCell(CGRect rect, CGFloat gap, CGFloat percent, CGRect cell) {
    if (CGRectIsEmpty(rect) || CGRectIsInfinite(rect)) return rect;
    if (!isfinite(percent) || percent < 50 || percent > 150) percent = 100;
    if (!isfinite(gap) || gap < 0) gap = 0;
    gap = MIN(gap, MIN(CGRectGetWidth(rect), CGRectGetHeight(rect)) / 6);
    CGRect visible = CGRectInset(rect, gap, gap);
    CGFloat w = CGRectGetWidth(visible) * percent / 200, h = CGRectGetHeight(visible) * percent / 200;
    CGFloat x = CGRectGetMidX(visible), y = CGRectGetMidY(visible);
    if (percent > 100) {
        // An enlargement may saturate independently in each axis. Keep the
        // original visible extent if a native irregular key crosses a divider.
        if (CGRectIsEmpty(cell) || CGRectIsInfinite(cell)) cell = rect;
        w = MAX(CGRectGetWidth(visible)/2, MIN(w, MIN(x-CGRectGetMinX(cell), CGRectGetMaxX(cell)-x)));
        h = MAX(CGRectGetHeight(visible)/2, MIN(h, MIN(y-CGRectGetMinY(cell), CGRectGetMaxY(cell)-y)));
    }
    return CGRectMake(x-w, y-h, 2*w, 2*h);
}

CGRect WTKeyCapRect(CGRect rect, CGFloat gap, CGFloat percent) {
    return WTKeyCapRectInCell(rect, gap, percent, rect);
}

// A pair of disjoint keys shares the gap along at least one axis. Split that
// gap at its midpoint. Diagonal neighbors choose a single, symmetric axis,
// so two simultaneously enlarged caps cannot claim the same corner.
NSDictionary<NSString *, NSValue *> *WTKeyCapCells(NSDictionary<NSString *, NSValue *> *frames, CGRect board) {
    if (!frames.count || CGRectIsEmpty(board)) return @{};
    NSArray<NSString *> *keys = frames.allKeys;
    // Keep the pairwise geometry unchanged but unpack each NSValue only once.
    // Typical boards fit the fixed local buffer; larger boards use scoped storage.
    CGRect local[96];
    __attribute__((objc_precise_lifetime)) NSMutableData *overflow = nil;
    CGRect *rects = local;
    if (keys.count > sizeof(local) / sizeof(*local)) {
        overflow = [NSMutableData dataWithLength:keys.count * sizeof(*rects)];
        rects = overflow.mutableBytes;
    }
    for (NSUInteger i = 0; i < keys.count; i++) rects[i] = frames[keys[i]].CGRectValue;
    NSMutableDictionary *cells = [NSMutableDictionary dictionaryWithCapacity:keys.count];
    for (NSUInteger i = 0; i < keys.count; i++) {
        CGRect own = rects[i];
        if (CGRectIsEmpty(own)) continue;
        CGFloat left = CGRectGetMinX(board), right = CGRectGetMaxX(board);
        CGFloat top = CGRectGetMinY(board), bottom = CGRectGetMaxY(board);
        CGFloat cx = CGRectGetMidX(own), cy = CGRectGetMidY(own);
        for (NSUInteger j = 0; j < keys.count; j++) {
            if (i == j) continue;
            CGRect next = rects[j];
            if (CGRectIsEmpty(next)) continue;
            CGFloat nx = CGRectGetMidX(next), ny = CGRectGetMidY(next);
            CGFloat dx = MAX(CGRectGetMinX(next) - CGRectGetMaxX(own), CGRectGetMinX(own) - CGRectGetMaxX(next));
            CGFloat dy = MAX(CGRectGetMinY(next) - CGRectGetMaxY(own), CGRectGetMinY(own) - CGRectGetMaxY(next));
            BOOL horizontal;
            if (dx >= 0 || dy >= 0) horizontal = dx >= dy;
            else {
                // Existing overlapping key frames can be intentional native hit
                // geometry. Never extend farther into an already occupied axis.
                if (cx == nx && cy == ny) {
                    left = MAX(left, CGRectGetMinX(own)); right = MIN(right, CGRectGetMaxX(own));
                    top = MAX(top, CGRectGetMinY(own)); bottom = MIN(bottom, CGRectGetMaxY(own));
                    continue;
                }
                CGFloat xr = fabs(nx-cx) / (CGRectGetWidth(own)+CGRectGetWidth(next));
                CGFloat yr = fabs(ny-cy) / (CGRectGetHeight(own)+CGRectGetHeight(next));
                horizontal = xr >= yr;
            }
            if (horizontal && nx != cx) {
                CGFloat divider = nx > cx ? (CGRectGetMaxX(own)+CGRectGetMinX(next))/2 :
                                             (CGRectGetMinX(own)+CGRectGetMaxX(next))/2;
                if (nx > cx) right = MIN(right, divider); else left = MAX(left, divider);
            } else if (ny != cy) {
                CGFloat divider = ny > cy ? (CGRectGetMaxY(own)+CGRectGetMinY(next))/2 :
                                             (CGRectGetMinY(own)+CGRectGetMaxY(next))/2;
                if (ny > cy) bottom = MIN(bottom, divider); else top = MAX(top, divider);
            }
        }
        cells[keys[i]] = [NSValue valueWithCGRect:right > left && bottom > top ? CGRectMake(left, top, right-left, bottom-top) : own];
    }
    return [cells copy];
}

CGRect WTLayoutScale(CGRect rect, CGRect bounds) {
    return CGRectMake(bounds.origin.x + rect.origin.x * bounds.size.width,
                      bounds.origin.y + rect.origin.y * bounds.size.height,
                      rect.size.width * bounds.size.width, rect.size.height * bounds.size.height);
}

CGRect WTLayoutNormalize(CGRect frame, CGRect bounds) {
    return CGRectMake((frame.origin.x - bounds.origin.x) / bounds.size.width,
                      (frame.origin.y - bounds.origin.y) / bounds.size.height,
                      frame.size.width / bounds.size.width, frame.size.height / bounds.size.height);
}

// The editor publishes normalized LEFT/TOP/RIGHT/BOTTOM at 4 decimals. A
// catalog round trip must not mark an unchanged native key as physically moved
// and turn the native keyboard's fuzzy gap hit into a strict frame miss.
// Match the serialized rectangle itself, not a tolerance in typing points.
CGRect WTCanonicalCatalogFrame(CGRect target, CGRect native, CGRect bounds) {
    if (CGRectEqualToRect(target, native)) return native;
    if (CGRectIsEmpty(bounds) || CGRectIsEmpty(native) || CGRectIsEmpty(target)) return target;
    CGRect n = WTLayoutNormalize(native, bounds);
    CGFloat l = round(CGRectGetMinX(n)*10000)/10000, t = round(CGRectGetMinY(n)*10000)/10000;
    CGFloat r = round(CGRectGetMaxX(n)*10000)/10000, b = round(CGRectGetMaxY(n)*10000)/10000;
    CGRect catalog = WTLayoutScale(CGRectMake(l, t, r-l, b-t), bounds);
    // 1e-7 pt covers only floating-point add/subtract and normalized round trip.
    for (NSUInteger i = 0; i < 2; i++) {
        CGRect candidate = i ? catalog : native;
        if (fabs(CGRectGetMinX(target)-CGRectGetMinX(candidate)) <= 1e-7 &&
            fabs(CGRectGetMaxX(target)-CGRectGetMaxX(candidate)) <= 1e-7 &&
            fabs(CGRectGetMinY(target)-CGRectGetMinY(candidate)) <= 1e-7 &&
            fabs(CGRectGetMaxY(target)-CGRectGetMaxY(candidate)) <= 1e-7) return native;
    }
    return target;
}

static BOOL WTFramesFit(NSDictionary<NSString *, NSValue *> *frames, NSDictionary<NSString *, NSValue *> *native,
                        NSSet<NSString *> *changed, CGRect bounds) {
    CGRect tolerance = CGRectInset(bounds, -.01, -.01);
    for (NSString *key in changed) {
        CGRect rect = frames[key].CGRectValue;
        if (rect.size.width < 18 || rect.size.height < 22 || !CGRectContainsRect(tolerance, rect)) return NO;
        CGRect nativeRect = native[key].CGRectValue;
        for (NSString *other in frames) {
            if ([other isEqual:key]) continue;
            if (!WTKeyOverlapAllowed(rect, frames[other].CGRectValue, nativeRect, native[other].CGRectValue)) return NO;
        }
    }
    return YES;
}

static void WTExchange(NSMutableDictionary *values, NSString *left, NSString *right) {
    id previous = values[left];
    values[left] = values[right];
    values[right] = previous;
}

NSDictionary<NSString *, NSValue *> *WTResolveKeyGeometry(CGRect bounds, NSString *identifier,
    NSDictionary<NSString *, NSValue *> *native, NSDictionary *layout, NSDictionary *linked,
    NSArray<NSDictionary *> *swaps, NSDictionary *requiredSwap, NSMutableDictionary *frameSources, NSMutableDictionary *colorSources) {
    if (!native.count || CGRectIsEmpty(bounds)) return nil;
    if (!layout.count && !linked.count && !swaps.count) return [native copy];
    NSArray *keys = native.allKeys;
    layout = WTLocalKeyMap(layout, keys);
    if (!layout.count && !linked.count && !swaps.count) return [native copy];
    NSMutableDictionary *frames = [native mutableCopy];
    NSMutableSet *changed = [NSMutableSet new];
    for (NSString *key in native) {
        CGRect rect = WTKeyLayoutRect(layout[key]);
        if (CGRectIsNull(rect)) continue;
        CGRect frame = WTCanonicalCatalogFrame(WTLayoutScale(rect, bounds), native[key].CGRectValue, bounds);
        frames[key] = [NSValue valueWithCGRect:frame];
        [changed addObject:key];
    }
    if (!WTFramesFit(frames, native, changed, bounds)) return nil;
    NSDictionary *roles = swaps.count ? WTQWERTYKeyRoles(keys) : nil;
    if (linked.count) {
        NSMutableSet *paired = [NSMutableSet new];
        for (NSDictionary *swap in swaps) {
            NSArray *pair = WTKeySwapPair(swap, identifier, keys, roles);
            if (pair) [paired addObjectsFromArray:pair];
        }
        NSMutableSet *inherited = [NSMutableSet new];
        for (NSString *key in [keys sortedArrayUsingSelector:@selector(compare:)]) {
            if ([changed containsObject:key] || [paired containsObject:key]) continue;
            NSString *name = WTLinkedKeyName(key);
            NSArray *delta = name ? linked[name] : nil;
            if (!delta || [inherited containsObject:name]) continue;
            CGRect base = WTLayoutNormalize(native[key].CGRectValue, bounds);
            CGRect rect = CGRectMake(base.origin.x + [delta[0] doubleValue], base.origin.y + [delta[1] doubleValue],
                                    base.size.width + [delta[2] doubleValue], base.size.height + [delta[3] doubleValue]);
            if (CGRectIsNull(WTKeyLayoutRect(WTKeyLayoutRectValues(rect)))) continue;
            NSValue *previous = frames[key];
            CGRect frame = WTCanonicalCatalogFrame(WTLayoutScale(rect, bounds), native[key].CGRectValue, bounds);
            frames[key] = [NSValue valueWithCGRect:frame];
            if (WTFramesFit(frames, native, [NSSet setWithObject:key], bounds)) [inherited addObject:name];
            else frames[key] = previous;
        }
    }
    if (!swaps.count) return [frames copy];
    NSMutableDictionary *reference = [native mutableCopy];
    for (NSDictionary *swap in swaps) {
        NSArray *pair = WTKeySwapPair(swap, identifier, keys, roles);
        if (!pair) {
            if (swap == requiredSwap && [swap[@"panel"] isEqual:identifier]) return nil;
            continue;
        }
        NSString *left = pair.firstObject, *right = pair.lastObject;
        WTExchange(frames, left, right);
        WTExchange(reference, left, right);
        if (!WTFramesFit(frames, reference, [NSSet setWithArray:pair], bounds)) {
            if (swap == requiredSwap) return nil;
            WTExchange(frames, left, right);
            WTExchange(reference, left, right);
            continue;
        }
        if (!frameSources[left]) frameSources[left] = left;
        if (!frameSources[right]) frameSources[right] = right;
        WTExchange(frameSources, left, right);
        if ([swap[@"keepColors"] boolValue]) {
            if (!colorSources[left]) colorSources[left] = left;
            if (!colorSources[right]) colorSources[right] = right;
            WTExchange(colorSources, left, right);
        }
    }
    return [frames copy];
}

// Keep the original entries for restoration and the catalog, but release their
// space for collision checks. Never silently rebind a removed swap endpoint.
NSDictionary<NSString *, NSValue *> *WTVisibleKeyGeometry(CGRect bounds, NSString *identifier,
    NSDictionary<NSString *, NSValue *> *native, NSDictionary *layout, NSDictionary *linked,
    NSArray<NSDictionary *> *swaps, NSDictionary *requiredSwap, NSMutableDictionary *frameSources,
    NSMutableDictionary *colorSources, NSDictionary *removed) {
    if (!removed.count) return WTResolveKeyGeometry(bounds, identifier, native, layout, linked, swaps,
                                                    requiredSwap, frameSources, colorSources);
    NSArray *keys = native.allKeys, *removedKeys = removed.allKeys;
    NSMutableDictionary *visible = [native mutableCopy];
    [visible removeObjectsForKeys:removedKeys];
    NSMutableDictionary *local = [WTLocalKeyMap(layout, keys) mutableCopy];
    [local removeObjectsForKeys:removedKeys];
    NSDictionary *roles = swaps.count ? WTQWERTYKeyRoles(keys) : nil;
    NSMutableArray *active = [NSMutableArray new];
    for (NSDictionary *swap in swaps) {
        NSArray *pair = WTKeySwapPair(swap, identifier, keys, roles);
        if (pair.count && (removed[pair.firstObject] || removed[pair.lastObject])) {
            if (swap == requiredSwap) return nil;
            continue;
        }
        [active addObject:swap];
    }
    NSMutableDictionary<NSString *, NSValue *> *frames = [WTResolveKeyGeometry(bounds, identifier, visible,
        local, linked, active, requiredSwap, frameSources, colorSources) mutableCopy];
    if (!frames) return nil;
    NSString *space = WTLiveKey(@"ini:SPACE", visible.allKeys);
    if (space && !local[space] && !frameSources[space]) {
        for (NSString *key in removed) {
            if (![removed[key] isEqual:@"space"]) continue;
            CGRect a = frames[space].CGRectValue, b = native[key].CGRectValue;
            if (fabs(CGRectGetMidY(a)-CGRectGetMidY(b)) > 3 ||
                MIN(fabs(CGRectGetMaxX(a)-CGRectGetMinX(b)), fabs(CGRectGetMaxX(b)-CGRectGetMinX(a))) > 14) continue;
            CGRect span = CGRectUnion(a, b);
            span.origin.y = a.origin.y;
            span.size.height = a.size.height;
            frames[space] = [NSValue valueWithCGRect:span];
            if (!WTFramesFit(frames, visible, [NSSet setWithObject:space], bounds))
                frames[space] = [NSValue valueWithCGRect:a];
            break;
        }
    }
    for (NSString *key in removed) frames[key] = native[key];
    return [frames copy];
}
