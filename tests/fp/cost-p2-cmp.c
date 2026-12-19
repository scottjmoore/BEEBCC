/* FP Phase 0 — P2 double comparison cost probe (THROWAWAY). */
volatile double da, db; volatile int isink;
int main(void) {
    isink = da == db; isink = da != db; isink = da < db;
    isink = da <= db; isink = da > db; isink = da >= db;
    return 0;
}
