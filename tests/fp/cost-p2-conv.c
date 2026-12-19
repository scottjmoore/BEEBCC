/* FP Phase 0 — P2 double<->int cost probe (THROWAWAY). */
volatile double da; volatile int ia; volatile long la; volatile long long lla;
volatile unsigned long long llu;
volatile int isink; volatile long lsink; volatile long long llsink;
volatile unsigned long long llusink;
int main(void) {
    isink = (int)da; lsink = (long)da; llsink = (long long)da;
    llusink = (unsigned long long)da;
    { volatile double d = (double)ia; (void)d; }
    { volatile double d = (double)la; (void)d; }
    { volatile double d = (double)lla; (void)d; }
    { volatile double d = (double)llu; (void)d; }
    return 0;
}
