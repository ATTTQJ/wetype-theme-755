// cc -std=c11 scripts/test-idle-policy.c -o test-idle && ./test-idle
#include "../Sources/WTIdlePolicy.h"
#define CHECK(condition) do { if (!(condition)) return __LINE__; } while (0)
int main(void) {
    int free = WTIdleNativeFree(1,0,0,0), selecting = 0, commits = 0, feedback = 0;
    long boards[] = {1,5,11,15};
    for (int i=0; i<4; ++i) CHECK(WTIdleResolve(1,boards[i],1,0,free,0)==WTIdleStarterCandidates);
    CHECK(WTIdleResolve(0,1,1,0,free,0)==WTIdleHostHeader);
    CHECK(WTIdleResolve(1,-1,1,0,free,0)==WTIdleHostHeader);
    CHECK(WTIdleResolve(1,2,1,0,free,0)==WTIdleHostHeader);
    CHECK(WTIdleResolve(1,1,0,1,free,0)==WTIdleHostHeader); // editing, system panel or notice
    CHECK(WTIdleResolve(1,1,1,1,free,0)==WTIdleNativeCandidates); // native always wins
    CHECK(WTIdleResolve(1,1,1,0,free,1)==WTIdleHostHeader); // explicit tool access
    CHECK(WTIdleResolve(1,1,1,1,0,1)==WTIdleNativeCandidates);
    CHECK(!WTIdleNativeFree(0,0,0,0));
    CHECK(!WTIdleNativeFree(1,1,0,0));
    CHECK(!WTIdleNativeFree(1,0,1,0));
    CHECK(!WTIdleNativeFree(1,0,0,1));
    for(int tap=0;tap<3;++tap) {
        CHECK(WTIdleResolve(1,1,1,0,free,0)==WTIdleStarterCandidates);
        CHECK(WTIdleBeginSelection(&selecting)); ++commits; ++feedback;
        CHECK(!WTIdleBeginSelection(&selecting));
        selecting=0;
    }
    CHECK(commits==3 && feedback==3);
    CHECK(WTIdleResolve(1,1,1,1,0,0)==WTIdleNativeCandidates); // association after starter commit
    CHECK(WTIdleResolve(1,1,1,0,0,0)==WTIdleHostHeader); // pending pinyin before results arrive
    CHECK(WTIdleResolve(1,1,1,1,0,0)==WTIdleNativeCandidates); // real pinyin results
    CHECK(WTIdleResolve(1,1,1,0,free,0)==WTIdleStarterCandidates); // results cleared, with/without text
    // Idle fixed words use all horizontal space, while composition and real
    // predictions retain their original action/close region.
    CHECK(!WTIdleShowsRightAction(WTIdleStarterCandidates));
    CHECK(WTIdleShowsRightAction(WTIdleNativeCandidates));
    CHECK(!WTIdleShowsRightAction(WTIdleHostHeader));
    CHECK(WTIdleCandidateWidth(WTIdleStarterCandidates,390,40)==390);
    CHECK(WTIdleCandidateWidth(WTIdleNativeCandidates,390,40)==350);
    CHECK(WTIdleCandidateWidth(WTIdleStarterCandidates,20,40)==20);
    CHECK(WTIdleCandidateWidth(WTIdleNativeCandidates,20,40)==0);
    CHECK(WTIdleScrollContentWidth(390,21,32)==672); // horizontally reachable extras
    CHECK(WTIdleScrollContentWidth(390,3,32)==390);
    CHECK(WTIdleRenderedIndex(20,21,1)); // swipe to the final additional word
    CHECK(!WTIdleRenderedIndex(21,21,1));
    // Native empty/no-pending geometry and fallback on too-short or stale layout.
    CHECK(WTIdleNativeTop(50,0)==11);
    CHECK(WTIdleNativeTop(55,22)==20);
    CHECK(WTIdleNativeTop(40,35)==0);
    CHECK(WTIdleNativeTop(50,75)==0);
    CHECK(WTIdleNativeTop(0,0)==0);
    CHECK(WTIdleRenderedIndex(0,10,1));
    CHECK(WTIdleRenderedIndex(9,10,1));
    CHECK(!WTIdleRenderedIndex(-1,10,1));
    CHECK(!WTIdleRenderedIndex(10,10,1));
    CHECK(!WTIdleRenderedIndex(0,10,0)); // stale/mismatched display word
    CHECK(WTIdleMayDiscardCache(0,1,0,0,0,1));
    CHECK(!WTIdleMayDiscardCache(1,1,0,0,0,1));
    CHECK(!WTIdleMayDiscardCache(0,0,0,0,0,1));
    CHECK(!WTIdleMayDiscardCache(0,1,1,0,0,1));
    CHECK(!WTIdleMayDiscardCache(0,1,0,1,0,1));
    CHECK(!WTIdleMayDiscardCache(0,1,0,0,1,1));
    CHECK(!WTIdleMayDiscardCache(0,1,0,0,0,0));
    return 0;
}
