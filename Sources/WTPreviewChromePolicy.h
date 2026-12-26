#ifndef WTPreviewChromePolicy_h
#define WTPreviewChromePolicy_h
#include "WTIdlePolicy.h"

static inline int WTPreviewShowsCandidateBand(int explicitlyActive, int idlePreference, long panel) {
    return explicitlyActive || (idlePreference && WTIdleChineseBoard(panel));
}
static inline double WTChromeRefFore(double width, double boardHeight, double firstKeyY) {
    double value=width*(193.0/1206)-firstKeyY*boardHeight;
    return value>width*.11 ? value : width*.11;
}
static inline double WTChromeRefBottom(double width, double boardHeight, double lastKeyY) {
    double value=width*(236.0/1206)-(1-lastKeyY)*boardHeight;
    return value>width*.10 ? value : width*.10;
}
// Calibrated to the user's 706px screenshot; only used as explicitly
// labelled reference until actual toolbar geometry is captured.
static inline double WTPreviewReferenceMicCenter(void) { return 574.5/706.0; }
static inline double WTPreviewReferenceClipboardCenter(void) { return 655.5/706.0; }
static inline double WTPreviewLogoInset(double scale) { return 4*scale; }
// Keep the white/light circle in the actual two-tone brand art independent
// of the selected colored P. Match the native premultiplied-alpha transform.
static inline double WTPreviewLogoTwoToneWeight(unsigned minRGB,unsigned alpha,int colored) {
    if (!colored || !alpha) return 0;
    double w=((double)minRGB/alpha-.2)/.8;
    return w<0?0:w>1?1:w;
}
#endif
