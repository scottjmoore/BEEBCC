/* FP Phase 0 — float<->long long (di-mode) shared helper probe (THROWAWAY). */
volatile float fa; volatile long long lla;
volatile float fsink; volatile long long llsink;
int main(void) {
    fsink = (float)lla;    /* __floatdisf */
    llsink = (long long)fa; /* __fixsfdi */
    return 0;
}
