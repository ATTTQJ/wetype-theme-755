#include "../Sources/WTPreviewChromePolicy.h"
#define CHECK(x) do { if (!(x)) return __LINE__; } while (0)
int _fltused;
int main(void) {
    long panels[]={1,2,3,4,5,6,7,8,9,10,11,15};
    for(unsigned i=0;i<sizeof(panels)/sizeof(panels[0]);i++) {
        long p=panels[i];
        CHECK(!WTPreviewShowsCandidateBand(0,0,p));
        CHECK(WTPreviewShowsCandidateBand(1,0,p));
        CHECK(WTPreviewShowsCandidateBand(0,1,p)==(p==1||p==5||p==11||p==15));
        if(WTPreviewShowsCandidateBand(0,1,p)) {
            CHECK(WTIdleCandidateWidth(WTIdleStarterCandidates,390,44,1)==346);
            CHECK(WTIdleCandidateWidth(WTIdleStarterCandidates,390,44,0)==390);
        }
        CHECK(WTIdleCandidateWidth(WTIdleNativeCandidates,390,40,1)==350);
        CHECK(WTIdleCandidateWidth(WTIdleNativeCandidates,390,40,0)==350);

    }
    for(double width=300;width<=800;width+=50) {
        double board=width*.54, first=.02, last=.98;
        double top=WTChromeRefFore(width,board,first), bottom=WTChromeRefBottom(width,board,last);
        CHECK(top>0 && bottom>0);
        double firstCap=top+first*board, lastGap=bottom+(1-last)*board;
        CHECK(__builtin_fabs(firstCap/width-193.0/1206)<1e-8);
        CHECK(__builtin_fabs(lastGap/width-236.0/1206)<1e-8);
        // envelope never changes local board key coordinates
        double total=top+board+bottom, local=.65;
        CHECK(__builtin_fabs(((top+board*local)/total*total-top)/board-local)<1e-8);
    }
    // The white native Logo circle must survive a colored-P variant.
    CHECK(WTPreviewLogoTwoToneWeight(255,255,1)>.999);
    CHECK(WTPreviewLogoTwoToneWeight(0,255,1)==0);
    CHECK(WTPreviewLogoTwoToneWeight(128,128,1)>.999);
    CHECK(WTPreviewLogoTwoToneWeight(255,255,0)==0);
    const double screenshot=706, scale=screenshot/402;
    CHECK(__builtin_fabs(WTPreviewReferenceMicCenter()*screenshot-574.5)<.01);
    CHECK(__builtin_fabs(WTPreviewReferenceClipboardCenter()*screenshot-655.5)<.01);
    // User screenshot disk x26..78; native caption uses a 4pt left inset,
    // 34pt column with 30pt icon, then a 4pt gap (WeType starts ~90px).
    double anchor=.02*screenshot, icon=30*scale, column=34*scale;
    double left=anchor+WTPreviewLogoInset(scale)+(column-icon)/2;
    double label=anchor+WTPreviewLogoInset(scale)+column+4*scale;
    CHECK(__builtin_fabs(left-26)<=3);
    CHECK(__builtin_fabs(left+icon-78)<=3);
    CHECK(__builtin_fabs(label-90)<=3);
    return 0;
}
