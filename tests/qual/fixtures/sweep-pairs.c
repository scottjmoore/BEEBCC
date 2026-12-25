/* GENERATED-STYLE FIXTURE — BeebCC M9.3a-ii selected 65,536-pair sweep.
 * Plan §5 M9.3: "selected 65,536-pair sweeps ... Retain enough data to
 * reveal swapped rows or compensating errors."
 *
 * M9 CORRECTIVE F01 (2026-12-26, v1.0.27): the previous shift-1
 * checksum accumulator (b = (b << 1) + r mod 2^32) left a 224-position
 * dead window per row (y_i * 2^(255-i) == 0 mod 2^32 for i <= 223) and
 * the oracle mirrored the same lossy spec. REMOVED — verification is
 * now EXACT TUPLE-BY-TUPLE: every result is emitted and compared
 * individually against the independent oracle (tests/qual/sweep-oracle.py,
 * expected values derived from C/target semantics, NOT from this file).
 * A full 65,536-tuple stream reveals ANY single-pair error, row swap and
 * compensating error by construction — no aggregation, no dead window.
 *
 * All 65,536 uint8_t x uint8_t pairs for ops +, *, & (fixed order via
 * -DPAIRS_TUPLE_OP=1|2|3; default 1 = '+' so direct builds run a legal
 * program). uint32_t loop counters with explicit termination — NEVER a
 * wrapping uint8_t loop (rule). No sweep state in RAM: the frame is
 * streamed straight out of OSWRCH (the 2 KiB software stack is never
 * touched by sweep state).
 *
 * WIDENING (plan boundary, M9.2 deck item 10): uint8*uint8 promotes to
 * int (16-bit) and 255*255 = 65025 is UNREPRESENTABLE there (UB class —
 * excluded from the numerical oracle corpus). The * sweep therefore
 * exercises the MANDATED explicitly-widened alternative: operands cast
 * to uint16_t (promotes to unsigned int on this target — 65025 fits);
 * + (max 510) and & (max 255) are exact in int.
 *
 * Frame: 'T' + per pair (x asc, y asc) the result r as 4 hex chars + '!'
 * => 262146 chars. Expected values live OUTSIDE (sweep-oracle.py).
 * Count guard: counter != 65536 -> 'F' instead of '!' (invalid frame —
 * the runner/oracle reject the length).
 */
#include <stdint.h>
#include <bbc/mos.h>

static void emit_hex(uint32_t v, int nbytes)
{
    int shift = (nbytes * 2 - 1) * 4;
    for (; shift >= 0; shift -= 4)
        oswrch((uint8_t)"0123456789ABCDEF"[(v >> shift) & 15u]);
}

#ifndef PAIRS_TUPLE_OP
#define PAIRS_TUPLE_OP 1   /* default op '+' for direct builds */
#endif
#if PAIRS_TUPLE_OP != 1 && PAIRS_TUPLE_OP != 2 && PAIRS_TUPLE_OP != 3
#error "PAIRS_TUPLE_OP must be 1 (+), 2 (*) or 3 (&)"
#endif

int main(void)
{
    uint32_t x, y;
    uint32_t count = 0;
    oswrch('T');
    for (x = 0; x < 256u; x++) {
        for (y = 0; y < 256u; y++) {
            uint32_t r;
#if PAIRS_TUPLE_OP == 1
            r = (uint32_t)(int)((uint8_t)x + (uint8_t)y);
#elif PAIRS_TUPLE_OP == 2
            r = (uint32_t)((uint16_t)x * (uint16_t)y);
#else
            r = (uint32_t)(int)((uint8_t)x & (uint8_t)y);
#endif
            emit_hex(r, 2);
            count++;
        }
    }
    if (count != 65536u) {          /* frame becomes T...F — invalid */
        oswrch('F');
        return 0;
    }
    oswrch('!');
    return 0;
}