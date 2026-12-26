#pragma once
#include <stdbool.h>

// Native owns prediction and fuzzy boundaries. Custom geometry only changes
// explicit conflicting input regions; ordinary visual styling never opts in.
typedef enum { WTNativeHitNone, WTNativeHitUntracked, WTNativeHitPhysical,
               WTNativeHitFuzzy, WTNativeHitMovedEdge, WTNativeHitBlocked } WTNativeHit;
typedef enum { WTKeepNativeHit, WTUsePhysicalHit, WTBlankHit } WTTouchRoute;
static inline WTTouchRoute WTTouchRouteForHit(WTNativeHit native, bool physicallyClaimed,
                                              bool claimCustomized, bool explicitlyBlank) {
    if (native == WTNativeHitUntracked) return WTKeepNativeHit;
    if (explicitlyBlank && !physicallyClaimed) return WTBlankHit;
    if (native == WTNativeHitPhysical) return WTKeepNativeHit;
    // Native deliberately rejected the ordinary key: do not synthesize it.
    if (physicallyClaimed && (claimCustomized || native == WTNativeHitBlocked ||
                              native == WTNativeHitMovedEdge)) return WTUsePhysicalHit;
    if (native == WTNativeHitBlocked) return WTBlankHit;
    return WTKeepNativeHit;
}

// Permit a narrow, noncompeting native fuzzy result only when a moved key
// has NO explicit hit-area crop. Never enlarge a requested custom hot zone.
static inline bool WTAllowMovedNativeEdge(double dx, double dy, bool trimmed) {
    return !trimmed && dx >= 0 && dy >= 0 && dx*dx + dy*dy <= 16.0;
}
