#ifndef WTPreviewHintPolicy_h
#define WTPreviewHintPolicy_h

#include <stdbool.h>

enum {
    WTPreviewHintSchemaVersion = 1,
    WTPreviewHintUnknown = 0,
    WTPreviewHintHidden = 1,
    WTPreviewHintVisible = 2
};

// A flag stamp is optional on versions without the verified settings getter.
// If one side has a stamp and the other does not, or the flags changed, a
// previous sample cannot establish current native visibility.
static inline bool WTPreviewHintObservationCurrent(int version, bool sameHost,
    bool currentKnown, int current, bool savedKnown, int saved) {
    return version == WTPreviewHintSchemaVersion && sameHost &&
        currentKnown == savedKnown && (!currentKnown || current == saved);
}

// Ink must have real native evidence. A resource UPINPUT is not display
// permission; user-created legends are rendered by the separate legend layer.
static inline bool WTPreviewDrawNativeHint(int version, int state, bool hasStaticText, bool blocked) {
    return version == WTPreviewHintSchemaVersion && state == WTPreviewHintVisible &&
           hasStaticText && !blocked;
}
#endif
