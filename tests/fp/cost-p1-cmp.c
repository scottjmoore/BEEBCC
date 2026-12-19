/* FP Phase 0 — P1 float comparison cost probe (THROWAWAY). */
volatile float fa, fb; volatile int isink;
int main(void) {
    isink = fa == fb; isink = fa != fb; isink = fa < fb;
    isink = fa <= fb; isink = fa > fb; isink = fa >= fb;
    return 0;
}
