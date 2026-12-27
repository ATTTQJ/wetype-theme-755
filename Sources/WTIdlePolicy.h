#ifndef WT_IDLE_POLICY_H
#define WT_IDLE_POLICY_H

// The host owns composition, real predictions and non-keyboard panels.
// Neither document.hasText nor a prior commit is evidence of composition.
typedef enum { WTIdleHostHeader, WTIdleNativeCandidates, WTIdleStarterCandidates } WTIdleMode;

static inline int WTIdleChineseBoard(long panel) {
    return panel == 1 || panel == 5 || panel == 11 || panel == 15;
}
static inline int WTIdleNativeFree(int knownEmpty, int pending, int words, int occupied) {
    return knownEmpty && !pending && !words && !occupied;
}
static inline WTIdleMode WTIdleResolve(int enabled, long panel, int headerAvailable, int nativeVisible,
                                      int knownFree) {
    if (!enabled || !headerAvailable || !WTIdleChineseBoard(panel)) return WTIdleHostHeader;
    if (nativeVisible) return WTIdleNativeCandidates;
    if (knownFree) return WTIdleStarterCandidates;
    return WTIdleHostHeader;
}
// An idle tool switch is distinct from the native expand arrow.
static inline int WTIdleShowsTools(WTIdleMode mode, int visible) {
    return visible && mode == WTIdleStarterCandidates;
}
// A downward gesture beginning inside the shortcut key is independent of
// candidate-lane pull-down. Do not handle drags sideways, up, or short flicks.
static inline int WTIdleShortcutDown(double x, double y, double threshold) {
    if (x < 0) x = -x;
    return y >= threshold && y > x * 1.2;
}
// Keep only the hidden keyboard logo and toolbar out of transitions.
// The panel's own back button and controls are independent.
static inline int WTIdleSkipHeaderTransition(int ownsHeader, int sameView) {
    return ownsHeader && sameView;
}
// Closing the native panel puts its transition views back in the header.
// Ownership may be unchanged even though the views and their alpha changed.
static inline int WTIdleNeedsChromeSync(int wasOwned, int owned, int panelReturned) {
    return wasOwned != owned || (panelReturned && owned);
}
static inline int WTIdleHidesToolbar(int candidates, int themeHidden) {
    return candidates || themeHidden;
}
static inline int WTIdleShowsRightAction(WTIdleMode mode) {
    return mode == WTIdleNativeCandidates;
}
static inline double WTIdleCandidateWidth(WTIdleMode mode, double width, double rightActionWidth, int toolsVisible) {
    if (!(width > 0)) return 0;
    if ((!WTIdleShowsRightAction(mode) && !WTIdleShowsTools(mode, toolsVisible)) || !(rightActionWidth > 0)) return width;
    return width > rightActionWidth ? width-rightActionWidth : 0;
}
// Native candidate cells place the visible characters about 3.5 pt above
// the band midpoint. Local fallback buttons center their titles instead.
static inline double WTIdleWordLift(int nativeRow, double unit) {
    return nativeRow ? 3.5 * unit : 0;
}
static inline double WTIdleGlyphOrigin(double extent, double side, double shift) {
    double room = extent - side;
    if (!(room > 0)) return 0;
    double origin = room / 2 + shift;
    return origin < 0 ? 0 : origin > room ? room : origin;
}
static inline double WTIdleScrollContentWidth(double available, unsigned long long wordCount, double wordWidth) {
    double required = wordCount * wordWidth;
    return required > available ? required : available;
}
// WBTopBar candidate-band position in host builds 755/759, without pending view.
// Keep at least a usable row; reject unknown/extreme geometry rather than covering keys.
static inline double WTIdleNativeTop(double height, double keyboardTopInBar) {
    if (!(height >= 35 && height <= 512) || !(keyboardTopInBar >= -height && keyboardTopInBar <= height)) return 0;
    double y = keyboardTopInBar - 2;
    if (y < 11) y = 11;
    return height - y >= 24 ? y : 0;
}
static inline int WTIdleRenderedIndex(long long index, unsigned long long count, int matchesWord) {
    return index >= 0 && (unsigned long long)index < count && matchesWord;
}
// Reentrant actions (e.g. synchronous document callbacks) cannot double-commit.
// Another actual tap, including one on the same word, is allowed immediately after return.
static inline int WTIdleBeginSelection(int *selecting) {
    if (*selecting) return 0;
    *selecting = 1;
    return 1;
}
// Resource pressure cleanup is not an input-mode transition. Only an already
// hidden and disabled cache, on a verified non-composing host, may go away.
static inline int WTIdleMayDiscardCache(int active, int hidden, int interactive,
                                         int selecting, int tracking, int nativeFree) {
    return !active && hidden && !interactive && !selecting && !tracking && nativeFree;
}
#endif
