// This is the production scheduling/clean-layout policy, not a timing model.
#include "../Sources/WTRuntimeWorkPolicy.h"
#define CHECK(c) do { if (!(c)) return __LINE__; } while(0)
int main(void) {
    for (unsigned mask=0; mask<16; ++mask) {
        bool fresh=mask&1, native=mask&2, removed=mask&4, restore=mask&8;
        CHECK(WTPanelNeedsFramePass(fresh,native,removed,restore) == (mask != 3));
    }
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
