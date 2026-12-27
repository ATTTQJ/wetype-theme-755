// This is the production scheduling/clean-layout policy, not a timing model.
#include "../Sources/WTRuntimeWorkPolicy.h"
#define CHECK(c) do { if (!(c)) return __LINE__; } while(0)
int main(void) {
    for (unsigned mask=0; mask<16; ++mask) {
        bool fresh=mask&1, native=mask&2, removed=mask&4, restore=mask&8;
        CHECK(WTPanelNeedsFramePass(fresh,native,removed,restore) == (mask != 3));
    }
    // Normal -> space drag -> release -> repeated drag -> cancel.
    for (int step=0; step<5; ++step) {
        bool dragging = step & 1;
        WTKeyInkPolicy letter=WTKeyInk(false,dragging,false,true,true);
        CHECK(!letter.hideKey && letter.hideOverlay==dragging && letter.maskMain && letter.maskHint);
        WTKeyInkPolicy language=WTKeyInk(true,dragging,false,false,false);
        CHECK(language.hideKey && language.hideOverlay);
        WTKeyInkPolicy replacement=WTKeyInk(false,dragging,true,false,false);
        CHECK(replacement.hideOverlay==dragging && replacement.maskMain && replacement.maskHint);
        WTKeyInkPolicy hint=WTKeyInk(false,dragging,false,false,true);
        CHECK(!hint.maskMain && hint.maskHint);
        WTKeyInkPolicy main=WTKeyInk(false,dragging,false,true,false);
        CHECK(main.maskMain && !main.maskHint);
    }
    WTKeyInkPolicy restored=WTKeyInk(false,false,false,false,false);
    CHECK(!restored.hideKey && !restored.hideOverlay && !restored.maskMain && !restored.maskHint);
    unsigned jobs=0, last=0;
    bool queued=false, known=false, pending=false;
    for (unsigned i=0; i<1000; ++i) { // one panel; worker paused
        WTPreviewOffer offer=WTPlanPreviewOffer(false,known,known,pending,pending,queued);
        CHECK(offer != WTPreviewIgnore);
        if (offer==WTPreviewScheduleWriter) {jobs++; queued=true;}
        known=pending=true; last=i;
    }
    CHECK(jobs==1 && last==999);
    CHECK(WTPlanPreviewOffer(true,true,1,false,0,false)==WTPreviewIgnore);
    CHECK(WTPlanPreviewOffer(false,false,48,false,0,false)==WTPreviewIgnore);
    CHECK(WTPlanPreviewOffer(false,false,0,false,48,false)==WTPreviewIgnore);
    CHECK(WTPlanPreviewOffer(false,true,48,true,48,false)==WTPreviewScheduleWriter);
    CHECK(WTPlanPreviewOffer(false,true,48,true,48,true)==WTPreviewReplacePending);
    CHECK(WTPlanPreviewOffer(false,false,0,true,48,false)==WTPreviewScheduleWriter);
    return 0;
}
