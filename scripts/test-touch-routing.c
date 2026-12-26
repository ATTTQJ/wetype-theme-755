// cc -std=c11 scripts/test-touch-routing.c -o test-touch && ./test-touch
#include "../Sources/WTTouchRoutingPolicy.h"
#define CHECK(c) do{if(!(c))return __LINE__;}while(0)
int main(void) {
    // Native arbitration wins physical overlaps, including stock geometry.
    CHECK(WTTouchRouteForHit(WTNativeHitPhysical,true,true,false)==WTKeepNativeHit);
    CHECK(WTTouchRouteForHit(WTNativeHitFuzzy,true,false,false)==WTKeepNativeHit);
    CHECK(WTTouchRouteForHit(WTNativeHitNone,true,false,false)==WTKeepNativeHit);
    CHECK(WTTouchRouteForHit(WTNativeHitUntracked,true,true,true)==WTKeepNativeHit);
    // A moved/swapped/replacement key may explicitly claim a native gap.
    CHECK(WTTouchRouteForHit(WTNativeHitFuzzy,true,true,false)==WTUsePhysicalHit);
    CHECK(WTTouchRouteForHit(WTNativeHitNone,true,true,false)==WTUsePhysicalHit);
    // Disabled native result is not restored; only a legitimate visible neighbor.
    CHECK(WTTouchRouteForHit(WTNativeHitBlocked,true,false,false)==WTUsePhysicalHit);
    CHECK(WTTouchRouteForHit(WTNativeHitBlocked,false,false,false)==WTBlankHit);
    CHECK(WTTouchRouteForHit(WTNativeHitFuzzy,false,false,true)==WTBlankHit);
    CHECK(WTTouchRouteForHit(WTNativeHitMovedEdge,false,false,false)==WTKeepNativeHit);
    CHECK(WTTouchRouteForHit(WTNativeHitMovedEdge,true,false,false)==WTUsePhysicalHit);
    CHECK(WTAllowMovedNativeEdge(4,0,false));
    CHECK(WTAllowMovedNativeEdge(2,2,false));
    CHECK(!WTAllowMovedNativeEdge(4,1,false));
    CHECK(!WTAllowMovedNativeEdge(0,0,true));
    CHECK(!WTAllowMovedNativeEdge(-1,1,false));
    return 0;
}
