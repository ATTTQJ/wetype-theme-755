#pragma once
#include <float.h>

// Two different official menu entries are required to avoid attaching on an unrelated route.
static inline int WTAppEntryMatchesMask(unsigned long mask) {
    mask &= 7UL;
    return (mask & (mask - 1UL)) != 0;
}
typedef struct { double x, y, w, h; } WTEntryBox;
static inline double WTEntryMax(double a, double b) { return a > b ? a : b; }
static inline double WTEntryAbs(double a) { return a < 0 ? -a : a; }
static inline int WTEntryFinite(double v) { return v >= -DBL_MAX && v <= DBL_MAX; }
static inline int WTEntryValid(WTEntryBox r) {
    return WTEntryFinite(r.x) && WTEntryFinite(r.y) && WTEntryFinite(r.w) &&
           WTEntryFinite(r.h) && r.w > 0 && r.h > 0;
}
// A native pair must be of nearly equal size, aligned horizontally and occupy
// two distinct columns of the same scroll content (not a coincidental label).
static inline int WTEntryValidGrid(WTEntryBox left, WTEntryBox right, double width) {
    if (!WTEntryValid(left) || !WTEntryValid(right) || !WTEntryFinite(width) || width < 200) return 0;
    double gap = right.x - left.x - left.w;
    return left.x >= -1 && right.x + right.w <= width + 1 &&
        left.w >= width*.28 && left.w <= width*.55 &&
        right.w >= width*.28 && right.w <= width*.55 &&
        gap >= 4 && gap <= width*.15 && left.h >= 44 && right.h >= 44 &&
        WTEntryAbs(left.y-right.y) <= 4 &&
        WTEntryAbs(left.w-right.w) <= WTEntryMax(4, width*.035) &&
        WTEntryAbs(left.h-right.h) <= 6;
}
// Same-column single card, before the lower menu pair. The caller must also
// check the target slot contains no real native view.
static inline int WTEntryVacantSlot(WTEntryBox first, WTEntryBox left, WTEntryBox right,
                                    double width, WTEntryBox *out) {
    if (!WTEntryValidGrid(left,right,width) || !WTEntryValid(first) ||
        WTEntryAbs(first.x-left.x)>5 || WTEntryAbs(first.w-left.w)>WTEntryMax(5,width*.035) ||
        first.h<44 || first.h>220 || first.y<0 || first.y+first.h>left.y-2) return 0;
    if (out) *out = (WTEntryBox){ right.x, first.y, right.w, first.h };
    return 1;
}
// Keep appended content and any unaccounted bottom safe area inside real
// scrolling range. Inline card keeps native content extent unchanged.
// base is always RN's original size, never last cycle's expanded size.
static inline double WTAppEntryRequiredHeight(double base, double bottom, double uncoveredSafeArea, int appended) {
    if (!WTEntryFinite(base) || base<0 || !appended || !WTEntryFinite(bottom) || bottom<0) return base;
    if (!WTEntryFinite(uncoveredSafeArea) || uncoveredSafeArea<0) uncoveredSafeArea=0;
    return WTEntryMax(base, bottom + 16 + uncoveredSafeArea);
}
