/* FP Phase 0 — P1 float arithmetic cost probe (THROWAWAY). */
volatile float fa, fb, fsink;
int main(void) {
    fsink = fa + fb; fsink = fa - fb;
    fsink = fa * fb; fsink = fa / fb;
    return 0;
}
