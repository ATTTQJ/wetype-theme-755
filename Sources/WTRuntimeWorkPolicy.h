#pragma once
#include <stddef.h>
#include <stdbool.h>

// The panel may use the fast path only immediately after native layout when
// we just measured its on-screen frames, and there is no custom work to undo.
static inline bool WTPanelNeedsFramePass(bool fresh, bool stillNative, bool hasRemovals, bool removalChanged) {
    return !fresh || !stillNative || hasRemovals || removalChanged;
}

enum { WTPreviewPanelLimit = 48 };
typedef enum { WTPreviewIgnore, WTPreviewReplacePending, WTPreviewScheduleWriter } WTPreviewOffer;
static inline WTPreviewOffer WTPlanPreviewOffer(bool same, bool remembered, size_t rememberedCount,
                                                bool pending, size_t pendingCount, bool queued) {
    if (same || (!remembered && rememberedCount >= WTPreviewPanelLimit) ||
        (!pending && pendingCount >= WTPreviewPanelLimit)) return WTPreviewIgnore;
    return queued ? WTPreviewReplacePending : WTPreviewScheduleWriter;
}
