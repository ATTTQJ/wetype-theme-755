#include "../Sources/WTTopGapPolicy.h"
#define CHECK(x) do { if (!(x)) return __LINE__; } while (0)
int main(void) {
    double number = -1;
    CHECK(WTParseTopGapDecimal("0",&number) && number==0);
    CHECK(WTParseTopGapDecimal("8.5",&number) && number==8.5);
    CHECK(WTParseTopGapDecimal("17.0",&number) && number==17);
    CHECK(WTParseTopGapDecimal("0.1",&number) && number==.1);
    CHECK(!WTParseTopGapDecimal("17.1",&number));
    CHECK(!WTParseTopGapDecimal("-1",&number));
    CHECK(!WTParseTopGapDecimal("NaN",&number));
    CHECK(!WTParseTopGapDecimal("8.25",&number));
    CHECK(!WTParseTopGapDecimal("8.",&number));
    CHECK(!WTParseTopGapDecimal("8e0",&number));
    CHECK(!WTParseTopGapDecimal("008",&number));
    CHECK(!WTParseTopGapDecimal("8 x",&number));
    CHECK(!WTParseTopGapDecimal("",&number));
    CHECK(!WTParseTopGapDecimal(0,&number));
    CHECK(!WTParseTopGapDecimal("8",0));
    const double b=247.25;
    CHECK(WTTopGapCappedHeight(b+17,b,-1)==b+17);
    CHECK(WTTopGapCappedHeight(b+17,b,17)==b+17);
    CHECK(WTTopGapCappedHeight(b+17,b,0)==b);
    CHECK(WTTopGapCappedHeight(b+17,b,7.125)==b+7.125);
    CHECK(WTTopGapCappedHeight(b+3,b,12)==b+3); // no synthetic forehead
    CHECK(WTTopGapCappedHeight(b-17,b,0)==b-17); // native external correction
    CHECK(WTTopGapCappedHeight(b+18,b,0)==b+18); // unexpected native geometry
    CHECK(WTTopGapCappedHeight(251,0,0)==251);
    CHECK(WTTopGapCappedHeight(b+7,b,100)==b+7);
    for (int content=100;content<=600;content+=5)
        for (int i=0;i<=68;i++) for (int j=0;j<=68;j++) {
            double native=content+i*.25, cap=j*.25;
            double h=WTTopGapCappedHeight(native,content,cap);
            CHECK(h>=content && h<=native && h<=content+cap);
            CHECK(WTTopGapCappedHeight(h,content,cap)==h);
        }
    CHECK(WTParseTopGapValue("48.0",48,&number) && number==48);
    CHECK(!WTParseTopGapValue("48.1",48,&number));
    CHECK(!WTParseTopGapValue("0e0",48,&number));
    CHECK(WTTopGapTargetHeight(247,247,30)==277); // ordinary no-top-band path
    CHECK(WTTopGapTargetHeight(264,247,30)==277); // do not stack old 17pt band
    CHECK(WTTopGapTargetHeight(240,247,0)==240); // no fight with native compensation
    CHECK(WTTopGapTargetHeight(270,247,20)==270); // unexpected geometry: untouched
    CHECK(WTTopGapTargetHeight(247,247,49)==247);
    CHECK(WTTopGapGranted(247,247,48)==0); // denied, no content loss
    CHECK(WTTopGapGranted(258.25,247,48)==11.25);
    CHECK(WTTopGapGranted(300,247,24)==24); // only reserve what was requested
    for (int i=0;i<=96;i++) for (int a=0;a<=288;a++) {
        double target=i*.5, allocated=247-24+a*.25;
        double r=WTTopGapGranted(allocated,247,target);
        CHECK(r>=0 && r<=target && (r==0 || allocated-r>=247));
        CHECK(WTTopGapGranted(247+target,247,target)==target);
    }
    return 0;
}
