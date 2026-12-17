/* BeebCC bench — M6-3a data-movement workload: insertion sort (PLAN §10).
 *
 * Insertion sort over WB_N=64 uint16 elements. INPUT: deterministic
 * guest-side LCG (seed LCG_SEED=0x1234, x = (x * LCG_A + LCG_C) & 0xFFFF
 * with LCG_A=3141, LCG_C=1597) filled at startup OUTSIDE the measured
 * window; the off-target oracle (expected-gen.py) reproduces it EXACTLY
 * (same seed, same constants, same uint16 masking).
 *
 * COUNTING: the sort loop is restructured (explicit while + break) so the
 * off-target oracle mirrors the comparison/swap counts EXACTLY:
 *   cmp = element-vs-key comparisons performed (each iteration of the shift
 *         loop, including the final failing one; j==0 exits WITHOUT a value
 *         comparison — mirrored)
 *   swp = element shifts performed
 * The counters are workload properties (the checksum metric requires them)
 * and are deterministic; their small per-iteration cost is part of the
 * measured window — recorded, not subtracted.
 *
 * WIDTHS (§9): uint16_t elements/indices/counter (native 6502 width,
 * explicit casts — no host-width promotion); LCG intermediate wraps mod
 * 2^16 with EXPLICIT & 0xFFFF (oracle-identical).
 *
 * RESULTS (notes.md): results = WB_N elements sorted.
 * CHECKSUM: hex8 TWO-FIELD token — (cmp hex4)(swp hex4) after SORT-CK=.
 * The runner grep "SORT-CK=<WB_CKS_EXPECT>" stays EXACT (emitted token is
 * exactly the prefix + 8 hex digits + \r). Both fields are order-sensitive:
 * a broken sort changes the counts -> REJECT (§10 incorrect results). The
 * oracle additionally asserts the result is sorted.
 *
 * TIMING BOUNDARIES (D3): SORT-BEGIN immediately before the sort, SORT-DONE
 * immediately after; window excludes boot, disc I/O, startup LCG fill and
 * checksum output.
 *
 * OUTPUT (oswrch only): SORT-BEGIN \r SORT-DONE \r SORT-CK=<hex8> \r
 * COMPLETION GATE: &FEE2 write last (beebjit -test-map; inert elsewhere —
 * correctness does NOT depend on it).
 * INTERRUPT POLICY: as MOS leaves them (no bench-generated interrupts).
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_N
#define WB_N 64
#endif

#define LCG_SEED 0x1234   /* recorded seed — oracle mirrors EXACTLY */
#define LCG_A    3141
#define LCG_C    1597

static uint16_t arr[WB_N];   /* bss; LCG-filled at startup */

static void emit(const char *s)
{
    while (*s) { oswrch((uint8_t) *s++); }
}

static void emit_hex4(uint16_t v)
{
    static const char H[] = "0123456789ABCDEF";
    oswrch((uint8_t) H[(v >> 12) & 0x0F]);
    oswrch((uint8_t) H[(v >> 8) & 0x0F]);
    oswrch((uint8_t) H[(v >> 4) & 0x0F]);
    oswrch((uint8_t) H[ v & 0x0F]);
}

/* Startup fixture fill — NOT part of the measured computation (D3). */
static void fill_arr(void)
{
    uint16_t x = LCG_SEED;
    for (uint16_t i = 0; i < WB_N; i++) {
        x = (uint16_t) ((x * LCG_A + LCG_C) & 0xFFFF);
        arr[i] = x;
    }
}

int main(void)
{
    fill_arr();                                   /* fixture setup: startup */
    emit("SORT-BEGIN\r");

    /* --- measured region (D3 bracket): insertion sort with exact counts --- */
    uint16_t cmp = 0, swp = 0;
    for (uint16_t i = 1; i < WB_N; i++) {
        uint16_t key = arr[i];
        uint16_t j = i;
        while (j > 0) {
            cmp++;                          /* value comparison performed */
            if (arr[j - 1] > key) {
                arr[j] = arr[j - 1];        /* shift element right */
                j--;
                swp++;
            } else {
                break;                      /* j==0 exit carries NO cmp */
            }
        }
        arr[j] = key;
    }
    /* --- end of measured region --- */

    emit("SORT-DONE\r");

    /* Checksum OUTSIDE the bracket (D3): hex8 two-field (cmp)(swp). */
    emit("SORT-CK=");
    emit_hex4(cmp);
    emit_hex4(swp);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;      /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}
