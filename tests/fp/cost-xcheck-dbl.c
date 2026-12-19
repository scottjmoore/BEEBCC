/* FP Phase 0 — cross-check probe vs the 13,423 B double-only baseline
 * (feature-table method: double add+mul, O0-fno-lto). THROWAWAY. */
volatile double da, db, dsink;
int main(void) {
    dsink = da + db; dsink = da * db;
    return 0;
}
