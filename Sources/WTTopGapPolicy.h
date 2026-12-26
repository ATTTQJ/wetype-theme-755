#ifndef WT_TOP_GAP_POLICY_H
#define WT_TOP_GAP_POLICY_H
// Build 759's native content is bottom-aligned. Only lower the space strictly
// above *all* native content; the toolbar/candidates and keys are part of content.
// On stale/unknown geometry return the exact unmodified value, including NaN.
static inline double WTTopGapCappedHeight(double requested, double content, double cap) {
    if (!(content > 0 && content <= 2048 && requested > content &&
          requested <= content + 17 && cap >= 0 && cap <= 17)) return requested;
    return requested > content + cap ? content + cap : requested;
}
// 759: boundingHeight describes the entire native keyboard content. A *target*
// requests sufficient space for that content plus the requested extension-owned
// padding, even when WeType did not enable its optional system top-band path.
// Native compensation may make the unmodified request up to 17pt shorter or
// taller than the content; never stack an unknown height override or force a
// smaller-than-native keyboard when the user requests zero.
static inline int WTTopGapTargetOK(double requested, double content, double target) {
    return content >= 72 && content <= 1024 && requested >= content-17.01 &&
           requested <= content+17.01 && target >= 0 && target <= 48;
}
static inline double WTTopGapTargetHeight(double requested, double content, double target) {
    if (!WTTopGapTargetOK(requested,content,target)) return requested;
    return target == 0 && requested < content ? requested : content+target;
}
// Reserve only the height actually allocated *in excess of* all native
// content. A denied/partial request never clips, scales or transforms any key.
static inline double WTTopGapGranted(double allocated, double content, double target) {
    if (!(allocated > content && allocated <= content+65.01 &&
          content >= 72 && content <= 1024 && target > 0 && target <= 48)) return 0;
    double freeSpace = allocated-content;
    return freeSpace < target ? freeSpace : target;
}
// The settings UI normalizes its locale's decimal separator and trims spaces.
// Accept only 0–17 with at most one decimal place, not scanner prefixes/exponents.
static inline int WTParseTopGapValue(const char *text, unsigned maximum, double *result) {
    if (!text || !result || text[0] < '0' || text[0] > '9') return 0;
    unsigned value = (unsigned)(text[0] - '0');
    const char *p = text + 1;
    if ('0' <= *p && *p <= '9') value = value*10 + (unsigned)(*p++ - '0');
    unsigned tenth = 0;
    if (*p == '.') {
        p++;
        if (*p < '0' || *p > '9') return 0;
        tenth = (unsigned)(*p++ - '0');
    }
    unsigned deci = value*10 + tenth;
    if (*p || maximum > 48 || deci > maximum*10) return 0;
    *result = deci / 10.0;
    return 1;
}
static inline int WTParseTopGapDecimal(const char *text, double *result) { return WTParseTopGapValue(text,17,result); }
#endif
