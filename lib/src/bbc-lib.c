/* BeebCC — lib/ gap-fill implementation (PLAN §7:188; see lib/include/bbc/lib.h
 * for the gap rationale and conventions).
 *
 * Fixed-width integer formatting without the printf machinery.
 *
 * Division-free digit extraction (review wave 3, 2026-12-19). The previous
 * % base / base form kept __udivsi3/__umodsi3 (O0) / __udivmodsi4 (Os)
 * alive for EVERY utoa/itoa caller: base is a runtime argument, so the
 * division branch lives in this TU and is always emitted — even a
 * base-16-only program pulled both helpers (measured git HEAD, O0-fno-lto:
 * dec probe img 4,010 B / delta 3,914 B; hex-only 2,504 B / delta 2,408 B;
 * division infra ≈ 876-1,028 B, ADR 0003). Design now: base 2/16
 * mask+shift special cases; every other base (incl. 10) via one shared
 * exact bit-by-bit long-division routine (shift-subtract, 32 fixed
 * iterations, 16-bit remainder domain r < 2*base+1 <= 73). No division
 * helper is referenced by ANY path; programs using 32-bit / or % elsewhere
 * still pull the infra.
 *
 * Size/speed trade-off (PLAN §10, documented): the director's prep design
 * kept a % / fallback for general bases and a powers-of-10 subtraction
 * table for base 10. Evidence adjusted both: (a) the fallback CANNOT
 * dead-strip — a single TU always emits it (measured: special-case build
 * still referenced __udivsi3/__umodsi3 from a base-16-only probe); (b)
 * routing base 10 through the shared divmod routine (instead of a separate
 * table loop) is SMALLER at the shipping -Os config — dec probe delta
 * 1,765 -> 1,549 B (-216), hex-only 1,168 -> 819 B (-349) — and removes
 * one algorithm from the correctness surface. Cost: decimal extraction is
 * ~32 shift-subtract iterations per digit instead of <= 9 subtractions
 * (no bench workload measures utoa/itoa cycles; runner §IV records the
 * linked cost). O0-fno-lto images grow vs the division-based form
 * (dec 3,914 -> 4,671; hex-only 2,408 -> 3,239): the 6502 backend's O0
 * emits ~2.5x the Os code and the O0 division infra is only ~715 B —
 * flagged per §10, structural, not a regression of the shipping config.
 *
 * No libc dependency beyond <stdint.h>/<stddef.h> types; no heap; no
 * stdio. 32-bit domain only (the 64-bit division helpers are a measured
 * cost driver — wider-arithmetic feature-table row).
 */
#include <bbc/lib.h>

/* Internal: reverse-copy the digit stack (built low-digit-first) into out,
 * NUL-terminate, return the character count (excluding the NUL). */
static size_t emit_digits(const char *tmp, size_t n, char *out)
{
    size_t i;
    for (i = 0; i < n; ++i)
        out[i] = tmp[n - 1 - i];
    out[n] = '\0';
    return n;
}

/* Internal: exact quotient/remainder for 2 <= base <= 36 WITHOUT division —
 * bit-by-bit long division (shift-subtract), 32 fixed iterations. Returns
 * v / base; *rem receives v % base. The remainder r stays < 2*base + 1
 * <= 73, so it fits the 16-bit int domain; q accumulates the bit mask. */
static uint32_t divmod_small(uint32_t v, uint32_t base, uint32_t *rem)
{
    uint32_t q = 0;
    uint32_t bit = 0x80000000u;
    unsigned r = 0;

    do {
        r = (r << 1) | ((v & bit) != 0u ? 1u : 0u);
        if (r >= base) {
            r -= base;
            q |= bit;
        }
        bit >>= 1;
    } while (bit != 0u);
    *rem = r;
    return q;
}

size_t utoa(uint32_t value, char *out, unsigned base)
{
    char tmp[33];                 /* base 2: 32 digits max */
    size_t n = 0;
    uint32_t v;

    if (base < 2u || base > 36u)
        return 0;                 /* documented: invalid base -> nothing written */

    v = value;
    if (base == 16u) {
        do {                      /* hex: mask+shift, no division */
            unsigned d = v & 0xFu;
            tmp[n++] = (char)(d < 10u ? (char)('0' + d) : (char)('a' + (d - 10u)));
            v >>= 4;
        } while (v != 0u);
    } else if (base == 2u) {
        do {                      /* binary: mask+shift, no division */
            tmp[n++] = (char)('0' + (v & 1u));
            v >>= 1;
        } while (v != 0u);
    } else {
        do {                      /* general base (incl. 10): long division,
                                   * no helper (see header trade-off note) */
            uint32_t d;
            v = divmod_small(v, base, &d);
            tmp[n++] = (char)(d < 10u ? (char)('0' + d) : (char)('a' + (d - 10u)));
        } while (v != 0u);
    }

    return emit_digits(tmp, n, out);
}

size_t itoa(int32_t value, char *out)
{
    char tmp[11];                 /* 10 digits max (int32) */
    size_t nd = 0;                /* digit count, sign kept separate */
    uint32_t v;
    int neg = 0;
    size_t i;

    if (value < 0) {
        neg = 1;
        /* Unsigned-domain magnitude: 0u - (uint32_t)value is defined for
         * every int32_t (wraps), so INT32_MIN (0x80000000 -> unsigned
         * 0x80000000 = 2147483648) needs no signed overflow (PLAN §9). */
        v = 0u - (uint32_t)value;
    } else {
        v = (uint32_t)value;
    }

    do {                          /* decimal: shared long division, no helper */
        uint32_t d;
        v = divmod_small(v, 10u, &d);
        tmp[nd++] = (char)('0' + d);
    } while (v != 0u);

    if (neg) {
        out[0] = '-';
        for (i = 0; i < nd; ++i)
            out[1 + i] = tmp[nd - 1 - i];
        out[nd + 1] = '\0';
        return nd + 1;
    }
    return emit_digits(tmp, nd, out);
}
