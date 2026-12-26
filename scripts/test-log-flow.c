// Production queue budget and retry policy (no Apple frameworks required).
#include "../Sources/WTLogFlowPolicy.h"
#define CHECK(c) do { if (!(c)) return __LINE__; } while (0)
int main(void) {
    atomic_size_t bytes;
    atomic_init(&bytes,0);
    CHECK(WTLogIngressCost(0)==WTLogRecordOverhead);
    CHECK(WTLogIngressCost(500000)==0);
    CHECK(!WTLogReserveIngress(&bytes,0));
    CHECK(!WTLogReserveIngress(&bytes,WTLogIngressBudget+1));
    size_t cost = WTLogIngressCost(1), items=0;
    for (unsigned i=0;i<10000;i++) if(WTLogReserveIngress(&bytes,cost))items++;
    CHECK(items==WTLogIngressBudget/cost);
    CHECK(atomic_load(&bytes)<=WTLogIngressBudget);
    atomic_fetch_sub(&bytes,cost);
    CHECK(WTLogReserveIngress(&bytes,cost));
    CHECK(!WTLogReserveIngress(&bytes,cost));
    CHECK(WTLogBatchFits(64,64,128));
    CHECK(!WTLogBatchFits(65,64,128));
    CHECK(!WTLogBatchFits(0,129,128));
    CHECK(WTLogMayRetry(0) && WTLogMayRetry(2) && !WTLogMayRetry(3));
    return 0;
}
