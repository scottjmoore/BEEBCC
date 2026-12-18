/* BeebCC bench — M6-4b D9 SCALED hardware-timing variant: div x100.
 *
 * IDENTICAL algorithm/widths to bench/workloads/div/div.c (same fixture
 * pattern, same uint16 widths, same accumulator); only WB_ITER is scaled
 * 200 -> 20000 so the bracketed window is ~20M cycles (~20 s at the
 * nominal 1 MHz — docs/m6-plan.md D9). Markers DIVHW-BEGIN/DIVHW-DONE.
 *
 * NOTE (recorded honestly): at WB_ITER=20000 the divisor b = i+1 reaches
 * 20000 (> 255), so later iterations exercise the 16-bit-divisor path —
 * the per-iteration cost is a workload property, deterministic for the
 * fixed fixture; the oracle mirrors the exact C semantics.
 *
 * WIDTHS (§9): uint16 dividend/quotient/remainder; explicit casts.
 * TIMING BOUNDARIES (D3): DIVHW-BEGIN/DONE bracket the loop only.
 * OUTPUT: DIVHW-BEGIN \r DIVHW-DONE \r DIVHW-CK=<hex4> \r (oswrch only).
 * COMPLETION GATE: &FEE2 write last. INTERRUPT POLICY: as MOS leaves them.
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_ITER
#define WB_ITER 20000
#endif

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

int main(void)
{
    emit("DIVHW-BEGIN\r");

    /* --- measured region (D3 bracket) --- */
    uint16_t acc = 0;
    for (uint16_t i = 0; i < WB_ITER; i++) {
        uint16_t a = (uint16_t) (i * 37 + 11);   /* fixed dividend pattern */
        uint16_t b = (uint16_t) (i + 1);         /* divisor 1..WB_ITER, never 0 */
        uint16_t q = (uint16_t) (a / b);
        uint16_t r = (uint16_t) (a % b);
        acc = (uint16_t) (acc + q + r);
    }
    /* --- end of measured region --- */

    emit("DIVHW-DONE\r");

    emit("DIVHW-CK=");
    emit_hex4(acc);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;         /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}