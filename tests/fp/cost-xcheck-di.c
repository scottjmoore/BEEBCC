/* FP Phase 0 — cross-check probe vs the 2,888 B wider-arith di baseline
 * (feature-table: long long mul/div). THROWAWAY. */
volatile long long lla, llb, llsink;
int main(void) {
    llsink = lla * llb; llsink = lla / llb;
    return 0;
}
