/* FP Phase 0 — P2 float<->double conversion cost probe (THROWAWAY). */
volatile float fa; volatile double da;
volatile float fsink; volatile double dsink;
int main(void) {
    dsink = (double)fa;   /* __extendsfdf2 */
    fsink = (float)da;    /* __truncdfsf2 */
    return 0;
}
