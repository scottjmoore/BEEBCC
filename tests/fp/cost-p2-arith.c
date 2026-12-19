/* FP Phase 0 — P2 double arithmetic cost probe (THROWAWAY). */
volatile double da, db, dsink;
int main(void) {
    dsink = da + db; dsink = da - db;
    dsink = da * db; dsink = da / db;
    return 0;
}
