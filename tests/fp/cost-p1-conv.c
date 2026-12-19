/* FP Phase 0 — P1 float<->int cost probe (THROWAWAY). */
volatile float fa; volatile int ia; volatile unsigned iu; volatile long la;
volatile int isink; volatile unsigned iusink; volatile long lsink;
int main(void) {
    isink = (int)fa; iusink = (unsigned)fa; lsink = (long)fa;
    { volatile float f = (float)ia; (void)f; }
    { volatile float f = (float)iu; (void)f; }
    { volatile float f = (float)la; (void)f; }
    return 0;
}
