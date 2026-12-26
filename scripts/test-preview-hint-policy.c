#include "../Sources/WTPreviewHintPolicy.h"

#define CHECK(test) do { if (!(test)) return __LINE__; } while(0)

int main(void) {
    // Missing/old schema, and old states after an official settings or build change.
    CHECK(!WTPreviewHintObservationCurrent(0, true, true, 0, true, 0));
    CHECK(!WTPreviewHintObservationCurrent(1, false, true, 0, true, 0));
    CHECK(!WTPreviewHintObservationCurrent(1, true, true, 0, false, 0));
    CHECK(!WTPreviewHintObservationCurrent(1, true, false, 0, true, 0));
    CHECK(!WTPreviewHintObservationCurrent(1, true, true, 0, true, 3));
    CHECK(!WTPreviewHintObservationCurrent(1, true, true, 3, true, 0));
    CHECK(WTPreviewHintObservationCurrent(1, true, true, 0, true, 0));
    CHECK(WTPreviewHintObservationCurrent(1, true, true, 3, true, 3));
    CHECK(WTPreviewHintObservationCurrent(1, true, false, 0, false, 0));
    // Same observation is used in both appearance previews; switching to a
    // separate panel with no captured status does not inherit the previous panel.
    for (int dark = 0; dark < 2; ++dark) {
        CHECK(!WTPreviewDrawNativeHint(1, WTPreviewHintHidden, true, false));
        CHECK(WTPreviewDrawNativeHint(1, WTPreviewHintVisible, true, false));
        CHECK(!WTPreviewDrawNativeHint(1, WTPreviewHintUnknown, true, false));
        CHECK(!WTPreviewDrawNativeHint(0, WTPreviewHintVisible, true, false));
        CHECK(!WTPreviewDrawNativeHint(999, WTPreviewHintVisible, true, false));
        CHECK(!WTPreviewDrawNativeHint(1, WTPreviewHintVisible, false, false));
        CHECK(!WTPreviewDrawNativeHint(1, WTPreviewHintVisible, true, true));
    }
    return 0;
}
