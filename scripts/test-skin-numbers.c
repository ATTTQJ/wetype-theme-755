#include "../Sources/WTSkinNumberPolicy.h"

#define REQUIRE(x) do { if (!(x)) return __LINE__; } while (0)
int main(void) {
    double out = 987;
    REQUIRE(WTSkinParseNumber("0", 0, 4, .25, &out) && out == 0);
    REQUIRE(WTSkinParseNumber("4", 0, 4, .25, &out) && out == 4);
    REQUIRE(WTSkinParseNumber("1.75", 0, 4, .25, &out) && out == 1.75);
    REQUIRE(WTSkinParseNumber(",25", 0, 4, .25, &out) && out == .25);
    REQUIRE(WTSkinParseNumber("+100", 50, 150, 1, &out) && out == 100);
    REQUIRE(WTSkinParseNumber("-180", -180, 180, 1, &out) && out == -180);
    REQUIRE(WTSkinParseNumber("180", -180, 180, 1, &out) && out == 180);
    const char *bad[] = {"", "-", "+", ".", ",", "1..0", "1,2.0", "nan", "inf", "12pt", "50%", "2e0",
                         " 1", "1 2", "-1", "4.01", "2.12", "3.333", "1.0002", "99999999999999999999999999999"};
    for (unsigned i = 0; i < sizeof bad / sizeof *bad; ++i) {
        out = 555; REQUIRE(!WTSkinParseNumber(bad[i],0,4,.25,&out)); REQUIRE(out == 555);
    }
    REQUIRE(!WTSkinParseNumber("151",50,150,1,&out));
    REQUIRE(!WTSkinParseNumber("49",50,150,1,&out));
    REQUIRE(!WTSkinParseNumber("333.5",100,500,1,&out));
    REQUIRE(!WTSkinParseNumber("90",-60,60,1,&out));
    REQUIRE(!WTSkinParseNumber(0,0,4,.25,&out));
    REQUIRE(!WTSkinParseNumber("0",0,4,0,&out));
    return 0;
}
