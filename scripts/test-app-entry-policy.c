#define CHECK(x) do { if (!(x)) return __LINE__; } while (0)
#include "../Sources/WTAppEntryPolicy.h"
int main(void) {
    for (unsigned long m=0; m<8; ++m) {
        int count=!!(m&1)+!!(m&2)+!!(m&4);
        CHECK((!!WTAppEntryMatchesMask(m)) == (count>=2));
    }
    CHECK(!WTAppEntryMatchesMask(8|2));
    // iPhone, based on the actual two-column layout. Points, not pixels.
    WTEntryBox left={20,560,173,93}, right={207,560,173,93};
    WTEntryBox migration={20,341,173,133}, slot={0};
    CHECK(WTEntryValidGrid(left,right,400));
    CHECK(WTEntryVacantSlot(migration,left,right,400,&slot));
    CHECK(slot.x==207 && slot.y==341 && slot.w==173 && slot.h==133);
    CHECK(!WTEntryVacantSlot((WTEntryBox){10,341,183,133},left,right,400,&slot));
    CHECK(!WTEntryVacantSlot((WTEntryBox){207,341,173,133},left,right,400,&slot));
    CHECK(!WTEntryValidGrid(left,(WTEntryBox){20,560,173,93},400));
    CHECK(!WTEntryValidGrid(left,(WTEntryBox){207,550,173,93},400));
    CHECK(!WTEntryValidGrid(left,right,365));
    CHECK(WTAppEntryRequiredHeight(700,474,34,0)==700); // inline changes nothing
    CHECK(WTAppEntryRequiredHeight(700,804,34,1)==854); // appended + home indicator
    CHECK(WTAppEntryRequiredHeight(700,804,0,1)==820); // inset already accounted for
    CHECK(WTAppEntryRequiredHeight(1000,804,34,1)==1000); // no compounding
    CHECK(WTAppEntryRequiredHeight(700,-1,34,1)==700);
    CHECK(WTAppEntryRequiredHeight(-4,804,34,1)==-4);
    return 0;
}
