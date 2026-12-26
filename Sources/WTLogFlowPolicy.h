#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdatomic.h>

// Charge dispatch overhead even for short records. Bound retained UTF-16
// messages before queue submission, independently of the disk batch limit.
enum { WTLogIngressBudget = 64 * 1024, WTLogRecordOverhead = 256, WTLogRetryLimit = 3 };
static inline size_t WTLogIngressCost(size_t utf16Length) {
    if (utf16Length > (WTLogIngressBudget - WTLogRecordOverhead) / 2) return 0;
    return WTLogRecordOverhead + 2 * utf16Length;
}
static inline bool WTLogReserveIngress(atomic_size_t *inFlight, size_t cost) {
    if (!cost || cost > WTLogIngressBudget) return false;
    size_t observed = atomic_load_explicit(inFlight, memory_order_relaxed);
    while (observed <= WTLogIngressBudget - cost) {
        if (atomic_compare_exchange_weak_explicit(inFlight, &observed, observed + cost,
             memory_order_relaxed, memory_order_relaxed)) return true;
    }
    return false;
}
static inline bool WTLogBatchFits(size_t buffered, size_t next, size_t limit) {
    return next <= limit && buffered <= limit - next;
}
static inline bool WTLogMayRetry(unsigned attempts) { return attempts < WTLogRetryLimit; }
