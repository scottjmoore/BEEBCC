/* BeebCC review wave 3 — exhaustive host cross-check of lib/src/bbc-lib.c
 * (the division-free utoa/itoa rewrite). Same pattern as host-rtfmt-stub.c:
 * the ACTUAL lib/ sources are #included READ-ONLY; an INDEPENDENT
 * reference (host-native 64-bit division) pins the documented contract:
 *   - bases 2..36 x boundary values + deterministic LCG fuzz,
 *   - itoa boundaries incl. INT32_MIN/INT32_MAX + fuzz,
 *   - invalid-base contract (base < 2 or > 36: return 0, write NOTHING),
 *   - return length == strlen, NUL termination.
 * Host validity: fixed-width uint32/int32 arithmetic only (LP64-safe,
 * same subset rule as host-rtfmt-stub.c); no target-width assertion.
 * Expected stream: FMTX-OK (byte-exact, no trailing newline).
 * NOTE: wired via ho_case_bytes with the stub passed as both STUB and
 * FIXTURE (single self-contained file; the fixture arg only locates the
 * include dir). */
#include <stdio.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>

#include "../../lib/src/bbc-lib.c"

static unsigned char buf[64];
static unsigned fails;

/* ---- independent reference: host-native 64-bit division ---- */
static void ref_utoa(uint32_t value, char *out, unsigned base)
{
    char tmp[33];
    size_t n = 0;
    uint64_t v = value;
    uint64_t b = base;
    size_t i;

    if (base < 2u || base > 36u)
        return;                   /* reference mirrors: nothing written */
    do {
        uint64_t d = v % b;
        tmp[n++] = (char)(d < 10u ? (char)('0' + (char)d)
                                  : (char)('a' + (char)(d - 10u)));
        v /= b;
    } while (v != 0u);
    for (i = 0; i < n; ++i)
        out[i] = tmp[n - 1 - i];
    out[n] = '\0';
}

static void ref_itoa(int32_t value, char *out)
{
    char tmp[12];
    size_t n = 0;
    uint64_t v;
    int neg = (value < 0);
    size_t i;

    /* 64-bit domain: negation of INT32_MIN cannot overflow here */
    v = neg ? (uint64_t)(-(int64_t)value) : (uint64_t)value;
    do {
        tmp[n++] = (char)('0' + (char)(v % 10u));
        v /= 10u;
    } while (v != 0u);
    if (neg) {
        out[0] = '-';
        for (i = 0; i < n; ++i)
            out[1 + i] = tmp[n - 1 - i];
        out[n + 1] = '\0';
    } else {
        for (i = 0; i < n; ++i)
            out[i] = tmp[n - 1 - i];
        out[n] = '\0';
    }
}

/* ---- comparison helpers (impl vs reference; length + bytes + NUL) ---- */
static void cmp_utoa(uint32_t v, unsigned base)
{
    char a[64], b[64];
    size_t r;

    memset(a, 0x7E, sizeof a);
    memset(b, 0x7E, sizeof b);
    r = utoa(v, a, base);
    ref_utoa(v, b, base);
    if (r != strlen(b) || strcmp(a, b) != 0 || a[strlen(b)] != '\0')
        ++fails;
}

static void cmp_itoa(int32_t v)
{
    char a[64], b[64];
    size_t r;

    memset(a, 0x7E, sizeof a);
    memset(b, 0x7E, sizeof b);
    r = itoa(v, a);
    ref_itoa(v, b);
    if (r != strlen(b) || strcmp(a, b) != 0 || a[strlen(b)] != '\0')
        ++fails;
}

static void cmp_badbase(unsigned base)
{
    size_t i;

    memset(buf, 0x7E, sizeof buf);
    if (utoa(12345u, (char *)buf, base) != 0)
        ++fails;
    for (i = 0; i < sizeof buf; ++i)
        if (buf[i] != 0x7E) {
            ++fails;
            break;
        }
}

int main(void)
{
    static const uint32_t bounds[] = {
        0u, 1u, 2u, 3u, 9u, 10u, 35u, 36u, 255u, 256u,
        65535u, 65536u, 999999999u, 1000000000u, 2147483647u,
        2147483648u, 4294967294u, 4294967295u
    };
    static const int32_t ibounds[] = {
        0, 1, -1, 9, -9, 10, -10, 42, -42, 999, -999,
        999999999, -999999999, 2147483647, -2147483647 - 1
    };
    unsigned base, i;
    uint32_t s = 12345u;          /* deterministic LCG seed */

    for (base = 2; base <= 36; ++base) {
        for (i = 0; i < sizeof bounds / sizeof bounds[0]; ++i)
            cmp_utoa(bounds[i], base);
        for (i = 0; i < 200; ++i) {
            s = s * 1664525u + 1013904223u;
            cmp_utoa(s, base);
        }
    }
    for (i = 0; i < sizeof ibounds / sizeof ibounds[0]; ++i)
        cmp_itoa(ibounds[i]);
    for (i = 0; i < 500; ++i) {
        s = s * 1664525u + 1013904223u;
        cmp_itoa((int32_t)s);
    }
    cmp_badbase(0u);
    cmp_badbase(1u);
    cmp_badbase(37u);
    cmp_badbase(255u);

    if (fails == 0)
        printf("FMTX-OK");
    else
        printf("FMTX-FAIL %u", fails);
    return fails != 0;
}
