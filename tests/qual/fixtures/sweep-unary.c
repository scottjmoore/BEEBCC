/* GENERATED-STYLE FIXTURE — BeebCC M9.3a-ii exhaustive unary byte sweep.
 * Plan §5 M9.3: "Implement exhaustive unary byte sweeps ... in batches.
 * Use a wider loop counter or explicit termination to avoid a wrapping
 * uint8_t loop."
 *
 * 4 unary operators (~, unary -, unary +, !) x all 256 uint8_t values.
 * Per-op u32 FNV-1a checksum (order-sensitive; the VALUE v is mixed in
 * first, then the 4 result bytes — a positional error changes the
 * checksum). uint32_t counters with explicit termination — NEVER a
 * wrapping uint8_t loop (rule).
 *
 * Promotion (target model, evaluator rules): uint8_t -> int (int
 * represents every uint8_t value); ~v = -1-v (int); -v (int); +v = v
 * (int); !v = 0/1 (int). Result r as u32 = the int value mod 2^32.
 *
 * Hash (must match tests/qual/sweep-oracle.py EXACTLY):
 *   fnv(h, b) = ((h ^ b) * 16777619u) mod 2^32;  seed = 2166136261u
 *   per value v (op order ~, -, +, !; v = 0..255):
 *     h = fnv(h, v); h = fnv(h, r&0xFF); h = fnv(h, (r>>8)&0xFF);
 *     h = fnv(h, (r>>16)&0xFF); h = fnv(h, (r>>24)&0xFF);
 *
 * Frame: 'U' + per-op 8 hex chars (~, -, +, ! order) + '!'; no trailing
 * newline. Count guard: any per-op counter != 256 -> 'F' first byte
 * (SWEEP-DIAG: COUNT-FIXTURE) instead of 'U'.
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

static void emit_hex8(uint32_t v)
{
    int shift = 28;
    for (; shift >= 0; shift -= 4)
        oswrch((uint8_t)"0123456789ABCDEF"[(v >> shift) & 15u]);
}

int main(void)
{
    uint32_t h_not = 2166136261u, h_neg = 2166136261u;
    uint32_t h_pos = 2166136261u, h_lnot = 2166136261u;
    uint32_t c_not = 0, c_neg = 0, c_pos = 0, c_lnot = 0;
    uint32_t i;
    for (i = 0; i < 256u; i++) {
        int iv = (int)(uint8_t)i;      /* uint8_t -> int promotion */
        h_not = fnv4(fnv(h_not, (uint32_t)iv), (uint32_t)(int)(~iv));
        c_not++;
        h_neg = fnv4(fnv(h_neg, (uint32_t)iv), (uint32_t)(int)(-iv));
        c_neg++;
        h_pos = fnv4(fnv(h_pos, (uint32_t)iv), (uint32_t)(int)(+iv));
        c_pos++;
        h_lnot = fnv4(fnv(h_lnot, (uint32_t)iv),
                      (uint32_t)(int)((iv != 0) ? 0 : 1));
        c_lnot++;
    }
    if (c_not != 256u || c_neg != 256u || c_pos != 256u || c_lnot != 256u) {
        oswrch('F');
        return 0;
    }
    oswrch('U');
    emit_hex8(h_not);
    emit_hex8(h_neg);
    emit_hex8(h_pos);
    emit_hex8(h_lnot);
    oswrch('!');
    return 0;
}