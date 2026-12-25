/* GENERATED-STYLE FIXTURE — BeebCC M9.3a-ii selected 65,536-pair sweep.
 * Plan §5 M9.3: "selected 65,536-pair sweeps in batches ... Checksum
 * batches for speed, then rerun mismatches with full tuples. Retain
 * enough data to reveal swapped rows or compensating errors."
 *
 * All 65,536 uint8_t x uint8_t pairs for ops +, *, & (fixed order).
 * uint32_t row/loop counters with explicit termination — NEVER a
 * wrapping uint8_t loop (rule). Row hashes live in STATIC arrays
 * (.bss) — the 2 KiB software stack never holds sweep state.
 *
 * WIDENING (plan boundary, M9.2 deck item 10): uint8*uint8 promotes to
 * int (16-bit) and 255*255 = 65025 is UNREPRESENTABLE there (UB class —
 * excluded from the numerical oracle corpus). The * sweep therefore
 * exercises the MANDATED explicitly-widened alternative: operands cast
 * to uint16_t (promotes to unsigned int on this target — 65025 fits);
 * + (max 510) and & (max 255) are exact in int.
 *
 * Checksum mode (default): per-ROW (x) u32 row hash + per-OP u32 total
 * hash over the row-hash sequence (order-sensitive: swapped rows change
 * BOTH the row hashes and the total; compensating errors inside a row
 * change the accumulators).
 *
 * Per-pair accumulation (SHIFT-1 chains — 32-bit barrel shifts are the
 * NMOS cost driver, ~400 instrs per FNV round: measured 2026-12-25,
 * >130M steps for per-pair FNV):
 *   a = (a * 2 + y) mod 2^32      (positional y stream)
 *   b = (b * 2 + r) mod 2^32      (positional result stream)
 *   per row end: rh = fnv4(fnv4(SEED, a), b);  ot = fnv4(ot, rh)
 *   fnv(h, b) = ((h ^ b) * 16777619u) mod 2^32;  SEED = 2166136261u
 *   fnv4 = fnv over the 4 bytes of its argument, low first.
 * Detection: every row is distinguished by its r stream (x+y, x*y,
 * x&y are row-injective for y in 0..255), so row swaps change rh AND
 * the ordered total; any single-pair error changes a/b (2-adic
 * positional weights make the change propagate).
 *   r (u32): + -> (uint32_t)(int)((uint8_t)x + (uint8_t)y)
 *            * -> (uint32_t)((uint16_t)x * (uint16_t)y)   [widened]
 *            & -> (uint32_t)(int)((uint8_t)x & (uint8_t)y)
 *
 * Frame (checksum): 'P' + per op (+, *, &): 256 row hashes (8 hex each)
 * + op total (8 hex) + '!'  => 1 + 3*(2048+8) + 1 = 6170 chars.
 * Count guard: any op counter != 65536 -> 'F' first byte
 * (SWEEP-DIAG: COUNT-FIXTURE) instead of 'P'.
 *
 * Tuple mode (-DPAIRS_TUPLE_OP=1|2|3  — 1='+', 2='*', 3='&'): 'T' +
 * per pair (x asc, y asc) the result r as 4 hex chars + '!'
 * => 262146 chars. Used by run-sweeps.sh to rerun a mismatched op with
 * full tuples.
 * Expected values live OUTSIDE (tests/qual/sweep-oracle.py).
 */
#include <stdint.h>
#include <bbc/mos.h>

static uint32_t fnv_mul(uint32_t h)
{
    /* h * 16777619 (0x01000193) mod 2^32 via shift-add decomposition:
       16777619 = 2^24 + 2^8 + 147, 147 = 128+16+2+1. NMOS has no
       multiplier — the generic 32x32 routine costs ~200 instrs; this
       is ~70 (MEASURED 2026-12-25). Identity verified mod 2^32. */
    return (h << 24) + (h << 8) + (h << 7) + (h << 4) + (h << 1) + h;
}

static uint32_t fnv(uint32_t h, uint32_t b)
{
    return fnv_mul(h ^ b);
}

static uint32_t fnv4(uint32_t h, uint32_t r)
{
    h = fnv(h, r & 0xFFu);
    h = fnv(h, (r >> 8) & 0xFFu);
    h = fnv(h, (r >> 16) & 0xFFu);
    h = fnv(h, (r >> 24) & 0xFFu);
    return h;
}

static void emit_hex(uint32_t v, int nbytes)
{
    int shift = (nbytes * 2 - 1) * 4;
    for (; shift >= 0; shift -= 4)
        oswrch((uint8_t)"0123456789ABCDEF"[(v >> shift) & 15u]);
}

#ifdef PAIRS_TUPLE_OP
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
    if (count != 65536u) {          /* frame becomes T...F! — invalid */
        oswrch('F');
        return 0;
    }
    oswrch('!');
    return 0;
}
#else
static uint32_t row_add[256], row_mul[256], row_and[256];

int main(void)
{
    uint32_t h_add = 2166136261u, h_mul = 2166136261u,
             h_and = 2166136261u;
    uint32_t c_add = 0, c_mul = 0, c_and = 0;
    uint32_t x, y, k;
    for (x = 0; x < 256u; x++) {
        uint32_t acc[3][2];        /* [op][a|b] shift-1 accumulators */
        uint32_t rh_add, rh_mul, rh_and;
        acc[0][0] = acc[0][1] = acc[1][0] = acc[1][1] = 2166136261u;
        acc[2][0] = acc[2][1] = 2166136261u;
        for (y = 0; y < 256u; y++) {
            uint32_t r_add = (uint32_t)(int)((uint8_t)x + (uint8_t)y);
            uint32_t r_mul = (uint32_t)((uint16_t)x * (uint16_t)y);
            uint32_t r_and = (uint32_t)(int)((uint8_t)x & (uint8_t)y);
            acc[0][0] = (acc[0][0] << 1) + y;
            acc[0][1] = (acc[0][1] << 1) + r_add;
            acc[1][0] = (acc[1][0] << 1) + y;
            acc[1][1] = (acc[1][1] << 1) + r_mul;
            acc[2][0] = (acc[2][0] << 1) + y;
            acc[2][1] = (acc[2][1] << 1) + r_and;
            c_add++;
            c_mul++;
            c_and++;
        }
        rh_add = fnv4(fnv4(2166136261u, acc[0][0]), acc[0][1]);
        rh_mul = fnv4(fnv4(2166136261u, acc[1][0]), acc[1][1]);
        rh_and = fnv4(fnv4(2166136261u, acc[2][0]), acc[2][1]);
        row_add[x] = rh_add;
        row_mul[x] = rh_mul;
        row_and[x] = rh_and;
        h_add = fnv4(h_add, rh_add);
        h_mul = fnv4(h_mul, rh_mul);
        h_and = fnv4(h_and, rh_and);
    }
    if (c_add != 65536u || c_mul != 65536u || c_and != 65536u) {
        oswrch('F');
        return 0;
    }
    oswrch('P');
    for (k = 0; k < 256u; k++)
        emit_hex(row_add[k], 4);
    emit_hex(h_add, 4);
    for (k = 0; k < 256u; k++)
        emit_hex(row_mul[k], 4);
    emit_hex(h_mul, 4);
    for (k = 0; k < 256u; k++)
        emit_hex(row_and[k], 4);
    emit_hex(h_and, 4);
    oswrch('!');
    return 0;
}
#endif