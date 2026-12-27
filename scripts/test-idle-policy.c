// cc -std=c11 scripts/test-idle-policy.c -o test-idle && ./test-idle
#include "../Sources/WTIdlePolicy.h"
#define CHECK(condition) do { if (!(condition)) return __LINE__; } while (0)
int main(void) {
    int free = WTIdleNativeFree(1,0,0,0), selecting = 0, commits = 0, feedback = 0;
    long boards[] = {1,5,11,15};
    for (int i=0; i<4; ++i) CHECK(WTIdleResolve(1,boards[i],1,0,free)==WTIdleStarterCandidates);
    CHECK(WTIdleResolve(0,1,1,0,free)==WTIdleHostHeader);
    CHECK(WTIdleResolve(1,-1,1,0,free)==WTIdleHostHeader);
    CHECK(WTIdleResolve(1,2,1,0,free)==WTIdleHostHeader);
    CHECK(WTIdleResolve(1,1,0,1,free)==WTIdleHostHeader); // editing, system panel or notice
    CHECK(WTIdleResolve(1,1,1,1,free)==WTIdleNativeCandidates); // native always wins
    CHECK(!WTIdleNativeFree(0,0,0,0));
    CHECK(!WTIdleNativeFree(1,1,0,0));
    CHECK(!WTIdleNativeFree(1,0,1,0));
    CHECK(!WTIdleNativeFree(1,0,0,1));
    for(int tap=0;tap<3;++tap) {
        CHECK(WTIdleResolve(1,1,1,0,free)==WTIdleStarterCandidates);
        CHECK(WTIdleBeginSelection(&selecting)); ++commits; ++feedback;
        CHECK(!WTIdleBeginSelection(&selecting));
        selecting=0;
    }
    CHECK(commits==3 && feedback==3);
    CHECK(WTIdleResolve(1,1,1,1,0)==WTIdleNativeCandidates); // association after starter commit
    CHECK(WTIdleResolve(1,1,1,0,0)==WTIdleHostHeader); // pending pinyin before results arrive
    CHECK(WTIdleResolve(1,1,1,1,0)==WTIdleNativeCandidates); // real pinyin results
    CHECK(WTIdleResolve(1,1,1,0,free)==WTIdleStarterCandidates); // results cleared, with/without text
    // Only the idle lane has a tools button. Native predictions retain their arrow.
    CHECK(WTIdleShowsTools(WTIdleStarterCandidates,1));
    CHECK(!WTIdleShowsTools(WTIdleStarterCandidates,0));
    CHECK(WTIdleCandidateWidth(WTIdleStarterCandidates,402,44,0)==402);
    CHECK(WTIdleCandidateWidth(WTIdleNativeCandidates,402,40,0)==362);
    CHECK(!WTIdleShowsTools(WTIdleNativeCandidates,1));
    CHECK(!WTIdleShowsTools(WTIdleHostHeader,1));
    // Shortcut-only down gesture thresholds. Diagonal/up/short movement
    // does not dispatch a second action or impersonate candidate pull-down.
    CHECK(WTIdleShortcutDown(2,24,20));
    CHECK(WTIdleShortcutDown(-8,24,20));
    CHECK(!WTIdleShortcutDown(24,20,20));
    CHECK(!WTIdleShortcutDown(0,-24,20));
    CHECK(!WTIdleShortcutDown(0,19,20));
    CHECK(!WTIdleShortcutDown(0,0,0));
    // Decide before the animation starts, even if dismissal never finishes.
    // A gesture may start with a logo only. Never depend on a right view.
    for (int logo=0; logo<=1; ++logo) for (int toolbar=0; toolbar<=1; ++toolbar) {
        CHECK(WTIdleSkipHeaderTransition(1,logo)==logo);
        CHECK(WTIdleSkipHeaderTransition(1,toolbar)==toolbar);
    }
    CHECK(!WTIdleSkipHeaderTransition(0,1)); // normal toolbar
    CHECK(!WTIdleSkipHeaderTransition(1,0)); // unrelated control or nil
    // Both long press -> clipboard -> logo and tap -> tools -> back cover
    // the header. When a paste produced predictions, keep those until empty.
    for (int i=0;i<4;i++) {
        CHECK(WTIdleResolve(1,boards[i],1,0,free)==WTIdleStarterCandidates);
        CHECK(WTIdleResolve(1,boards[i],1,1,0)==WTIdleNativeCandidates);
        CHECK(WTIdleResolve(1,boards[i],1,0,free)==WTIdleStarterCandidates);
        CHECK(WTIdleResolve(0,boards[i],1,0,free)==WTIdleHostHeader);
    }
    // Reattaching the native toolbar can restore alpha without any change
    // to the candidate mode. Only a return or an ownership change must resync.
    CHECK(WTIdleNeedsChromeSync(0,1,0));
    CHECK(WTIdleNeedsChromeSync(1,0,0));
    CHECK(!WTIdleNeedsChromeSync(1,1,0));
    CHECK(!WTIdleNeedsChromeSync(0,0,1)); // non-Chinese panel
    for (int cycle=0; cycle<4; ++cycle) {
        int owned = WTIdleResolve(1,5,1,0,free)==WTIdleStarterCandidates;
        int visible = 1; // reparented from control center with visible toolbar
        if (WTIdleNeedsChromeSync(owned,owned,1)) visible = !WTIdleHidesToolbar(owned,0);
        CHECK(!visible);
        CHECK(WTIdleShowsTools(WTIdleResolve(1,5,1,0,free),1));
    }
    CHECK(WTIdleHidesToolbar(1,0));
    CHECK(WTIdleHidesToolbar(1,1));
    CHECK(WTIdleHidesToolbar(0,1));
    CHECK(!WTIdleHidesToolbar(0,0));
    CHECK(WTIdleCandidateWidth(WTIdleHostHeader,390,40,1)==390);
    CHECK(WTIdleCandidateWidth(WTIdleStarterCandidates,402,44,1)==358);
    CHECK(!WTIdleShowsRightAction(WTIdleStarterCandidates));
    CHECK(WTIdleShowsRightAction(WTIdleNativeCandidates));
    CHECK(!WTIdleShowsRightAction(WTIdleHostHeader));
    CHECK(WTIdleCandidateWidth(WTIdleStarterCandidates,390,40,1)==350);
    CHECK(WTIdleCandidateWidth(WTIdleNativeCandidates,390,40,1)==350);
    CHECK(WTIdleCandidateWidth(WTIdleStarterCandidates,20,40,1)==0);
    CHECK(WTIdleCandidateWidth(WTIdleNativeCandidates,20,40,1)==0);
    CHECK(WTIdleWordLift(1,1)==3.5 && WTIdleWordLift(0,1)==0);
    CHECK(WTIdleGlyphOrigin(44,19,0)==12.5);
    CHECK(WTIdleGlyphOrigin(44,19,-WTIdleWordLift(1,1))==9);
    CHECK(WTIdleGlyphOrigin(44,19,-2)==10.5 && WTIdleGlyphOrigin(44,19,3)==15.5);
    for (int height=24; height<=64; ++height) {
        for (int size=8; size<=36; ++size) {
            int side = size < height ? size : height;
            for (int delta=-12; delta<=12; ++delta) {
                double x=WTIdleGlyphOrigin(44,side,delta);
                double y=WTIdleGlyphOrigin(height,side,delta-WTIdleWordLift(1,1));
                CHECK(x>=0 && x+side<=44 && y>=0 && y+side<=height);
                CHECK(WTIdleGlyphOrigin(height*.5,side*.5,delta*.5-WTIdleWordLift(1,.5))==y*.5);
            }
        }
    }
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
