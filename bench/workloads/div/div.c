/* BeebCC bench — M6-2 arithmetic workload: 16/8 divide loop (PLAN §10).
 *
 * WB_ITER iterations of uint16 dividend / uint8 divisor with a FIXED
 * deterministic pattern (meta WB_ITER): a = 37*i + 11 (uint16 wrapping),
 * b = i + 1 (divisor 1..WB_ITER — never zero, no extra hidden divide op).
 * Each iteration computes BOTH q = a/b and r = a%b (the compiler may share
 * one helper call — recorded from the listing). Accumulator: wrapping
 * uint16 sum of q + r.
 *
 * WIDTHS (§9): uint16 dividend/quotient/remainder — q fits uint16 because
 * a <= 0xFFFF and b >= 1. Explicit casts everywhere.
 *
 * RESULT (notes.md): results = WB_ITER divides (one (q,r) pair each).
 * Checksum = wrapping uint16 accumulator, OUTSIDE the bracket (D3).
 * Oracle: bench/workloads/div/expected-gen.py.
 *
 * TIMING BOUNDARIES (D3): DIV16-BEGIN/DONE bracket the loop only.
 * OUTPUT: DIV16-BEGIN \r DIV16-DONE \r DIV16-CK=<hex4> \r (oswrch only).
 * COMPLETION GATE: &FEE2 write last (beebjit -test-map; inert elsewhere).
 * INTERRUPT POLICY: as MOS leaves them.
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_ITER
#define WB_ITER 200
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
    emit("DIV16-BEGIN\r");

    /* --- measured region (D3 bracket) --- */
    uint16_t acc = 0;
    for (uint16_t i = 0; i < WB_ITER; i++) {
        uint16_t a = (uint16_t) (i * 37 + 11);   /* fixed dividend pattern */
        uint16_t b = (uint16_t) (i + 1);         /* divisor 1..WB_ITER, never 0 */
        uint16_t q = (uint16_t) (a / b);         /* 16/8-style divide */
        uint16_t r = (uint16_t) (a % b);
        acc = (uint16_t) (acc + q + r);
    }
    /* --- end of measured region --- */

    emit("DIV16-DONE\r");

    emit("DIV16-CK=");
    emit_hex4(acc);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;         /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}