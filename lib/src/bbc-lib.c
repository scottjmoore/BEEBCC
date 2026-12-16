/* BeebCC — lib/ gap-fill implementation (PLAN §7:188; see lib/include/bbc/lib.h
 * for the gap rationale and conventions).
 *
 * Fixed-width integer formatting without the printf machinery. Measured
 * cost attribution (O0-fno-lto, runner §IV): utoa delta ≈ 2,399 B, itoa
 * delta ≈ 2,775 B, combined 3,903 B — of which the shared 32-bit division
 * infrastructure (__udivsi3/__umodsi3 + __memset) is ≈ 1,028 B and any
 * 32-bit / or % user pulls anyway; the helpers themselves ≈ 1.4-1.7 KB
 * each on the NMOS 6502. Compare the printf family: ≈ 4,830 B delta.
 *
 * No libc dependency beyond <stdint.h>/<stddef.h> types; no heap; no
 * stdio. 32-bit domain only (the 64-bit division helpers are a measured
 * cost driver — wider-arithmetic feature-table row).
 *
 * Digit extraction uses unsigned 32-bit division. On the NMOS 6502 the
 * backend provides 16-bit division natively (M0 step 3); 32-bit division
 * goes through the compiler's helper — the runner records the pulled
 * helper names and the image cost.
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

size_t utoa(uint32_t value, char *out, unsigned base)
{
    char tmp[33];                 /* base 2: 32 digits max */
    size_t n = 0;
    uint32_t v;

    if (base < 2u || base > 36u)
        return 0;                 /* documented: invalid base -> nothing written */

    v = value;
    do {
        uint32_t d = v % base;
        tmp[n++] = (char)(d < 10u ? (char)('0' + d) : (char)('a' + (d - 10u)));
        v /= base;
    } while (v != 0u);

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

    do {
        uint32_t d = v % 10u;
        tmp[nd++] = (char)('0' + d);
        v /= 10u;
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