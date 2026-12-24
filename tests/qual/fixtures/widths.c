/* BeebCC M9.1 — Appendix A pilot fixture (BEEBCC-Development-Plan.md App. A).
 *
 * Three target-width expressions with VOLATILE operands (limits constant
 * folding — every operand is re-read at runtime), emitted as 4 hex digits
 * each via oswrch, framed Q....! — 14 ASCII bytes, NO trailing newline:
 *
 *   Q 1170 0000 0100 !
 *
 * Independent derivations (tests/qual/oracle.py carries the same table
 * OUTSIDE this program — the expected stream is never inside the code
 * under test):
 *
 *   (uint16_t)(a + b)   a=60000 u16, b=10000 u16. Both promote to int
 *                      (16-bit); int cannot represent every uint16_t
 *                      value, so the addition stays 16-bit unsigned:
 *                      70000 mod 65536 = 4464 = 0x1170.
 *   (uint16_t)(neg < one)  neg is int16_t -1, one is uint16_t 1. Same
 *                      rank (16-bit); one operand unsigned -> signed
 *                      converts to unsigned: -1 -> 65535. 65535 < 1 is
 *                      false -> 0 = 0x0000.
 *   (uint16_t)(byte + 1)  byte is uint8_t 255. uint8_t promotes to int
 *                      (16-bit int represents every uint8_t value), so
 *                      255 + 1 = 256 as int; cast to uint16_t keeps
 *                      256 = 0x0100.
 *
 * Termination: main returns 0 through the documented exit path; the CPU
 * adapter stops at the __after_main symbol recorded from the linked ELF
 * (the .after_main fall-through after `jsr main` returns).
 *
 * Prototype provenance: this source is the Appendix A prototype VERBATIM
 * (built in a scratch directory during plan preparation; payload sizes
 * 559/569/448/448/535/535 B re-verified against the live tree 2026-12-24
 * — exact match, no divergence; see tests/qual/README.md).
 */
#include <stdint.h>
#include <bbc/mos.h>

static volatile uint16_t a = 60000u, b = 10000u, one = 1u;
static volatile int16_t neg = -1;
static volatile uint8_t byte = 255u;
static void emit(uint16_t x) {
    for (int shift = 12; shift >= 0; shift -= 4)
        oswrch((uint8_t)"0123456789ABCDEF"[(x >> shift) & 15u]);
}
int main(void) {
    oswrch('Q');
    emit((uint16_t)(a + b));
    emit((uint16_t)(neg < one));
    emit((uint16_t)(byte + 1));
    oswrch('!');
    return 0;
}