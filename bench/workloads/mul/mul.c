/* BeebCC bench — M6-2 arithmetic workload: 16x16 multiply loop (PLAN §10).
 *
 * WB_ITER iterations of uint16_t a*b with a FIXED deterministic operand
 * pattern (meta WB_ITER): a = 7*i + 3, b = 13*i + 5 (uint16 wrapping —
 * explicit casts, no host-width promotion, §9). Accumulator: wrapping
 * uint16 sum of the products. The multiply is the compiler-generated
 * 16x16 routine (inline or runtime helper — recorded from the listing in
 * notes.md as the "helper bytes" metric).
 *
 * RESULT (notes.md): results = WB_ITER multiplies. Checksum = wrapping
 * uint16 accumulator, emitted OUTSIDE the bracket (D3).
 * Oracle: bench/workloads/mul/expected-gen.py (pure integer, explicit
 * & 0xFFFF masking — identical semantics).
 *
 * TIMING BOUNDARIES (D3): MUL16-BEGIN/DONE bracket the loop only.
 * OUTPUT: MUL16-BEGIN \r MUL16-DONE \r MUL16-CK=<hex4> \r (oswrch only).
 * COMPLETION GATE: &FEE2 write last (beebjit -test-map; inert elsewhere).
 * INTERRUPT POLICY: as MOS leaves them.
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_ITER
#define WB_ITER 256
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
    emit("MUL16-BEGIN\r");

    /* --- measured region (D3 bracket) --- */
    uint16_t acc = 0;
    for (uint16_t i = 0; i < WB_ITER; i++) {
        uint16_t a = (uint16_t) (i * 7 + 3);     /* fixed operand pattern */
        uint16_t b = (uint16_t) (i * 13 + 5);
        uint16_t p = (uint16_t) (a * b);         /* 16x16 multiply */
        acc = (uint16_t) (acc + p);
    }
    /* --- end of measured region --- */

    emit("MUL16-DONE\r");

    emit("MUL16-CK=");
    emit_hex4(acc);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;         /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}