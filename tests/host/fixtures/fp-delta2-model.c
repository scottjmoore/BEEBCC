/* BeebCC FP §13.1 P2 — host delta model (ORACLE side of the P2 differential).
 *
 * Sibling of fp-delta-model.c (P1, UNTOUCHED — its pin/runner stay intact).
 * Mirrors the DECLARED semantics of the double members of lib/src/fp/ exactly
 * (PLAN :481-484 deltas + each member's header):
 *   - denormal inputs flush to signed zero (dunpair);
 *   - subnormal results flush to signed zero (dpackr);
 *   - NaN policy: quieted operand preferred (a first), inf-inf form ->
 *     canonical qNaN $7FF8000000000000, inf x 0 -> qNaN, 0/0, inf/inf -> qNaN;
 *   - cmp: raw three-way sign(a-b); NaN -> les-family +1 / ges-family -1;
 *     both-zero -> 0;
 *   - fix: e<1023 -> 0; e >= 1023+W -> clamp (signed: sign-bit clamp — NaN
 *     follows the sign per the IR; unsigned: all-ones); truncate shifts;
 *   - tofloat: exact normalization for t <= 52 + RNE ties-to-even above;
 *   - extendsfdf2: exact re-bias; denormal/zero -> signed zero (flush);
 *     inf/NaN -> inf/quieted NaN (payload << 29);
 *   - truncdfsf2: RNE 53->24 bits; overflow -> inf; underflow -> signed zero
 *     (declared subnormal delta); inf/NaN -> inf/quieted NaN.
 * Normal-range arithmetic/rounding uses HOST IEEE (gcc RNE = the target
 * contract), so divergence from raw IEEE occurs only at the declared
 * delta points above.
 *
 * Output: the SAME KEY=VALUE table tests/fp/fp-target2.c emits on-target
 * (hand-rolled hex/dec, '\n' line endings, no stdio formatting). P2 pin:
 * tests/host/fixtures/fp-delta2.expected.
 *
 * Build/run: gcc -O0 -Wall -Wextra -I tests/fp fp-delta2-model.c -o m && ./m
 */
#include <stdint.h>
#include <string.h>
#include <stdio.h>
#include "fp-vectors.h"

static uint64_t B(unsigned long v) { return (uint64_t)v; }
static double F(uint64_t u) { double f; memcpy(&f, &u, 8); return f; }
static uint64_t U(double f) { uint64_t u; memcpy(&u, &f, 8); return u; }
static int is_nan(uint64_t u) { return ((u >> 52) & 0x7FF) == 0x7FF && (u & 0xFFFFFFFFFFFFFULL); }
static int is_inf(uint64_t u) { return ((u >> 52) & 0x7FF) == 0x7FF && !(u & 0xFFFFFFFFFFFFFULL); }
static int is_zero(uint64_t u) { return (u & 0x7FFFFFFFFFFFFFFFULL) == 0; }
static uint64_t flush_in(uint64_t u) {   /* denormal -> signed zero */
    return (((u >> 52) & 0x7FF) == 0 && (u & 0xFFFFFFFFFFFFFULL))
        ? (u & 0x8000000000000000ULL) : u;
}
static uint64_t flush_res(uint64_t u) {  /* subnormal result -> signed zero */
    return (((u >> 52) & 0x7FF) == 0 && (u & 0xFFFFFFFFFFFFFULL))
        ? (u & 0x8000000000000000ULL) : u;
}
static uint64_t quiet(uint64_t u) {   /* sign | exp2047 | quiet bit | payload */
    return (u & 0x8000000000000000ULL) | 0x7FF8000000000000ULL
        | (u & 0x0007FFFFFFFFFFFFULL);
}
#define INF_P 0x7FF0000000000000ULL
#define INF_M 0xFFF0000000000000ULL
#define QNAN  0x7FF8000000000000ULL

static uint64_t model_dadd(uint64_t ua, uint64_t ub) {
    int sa, sb, ea, eb;
    ua = flush_in(ua); ub = flush_in(ub);
    sa = (int)(ua >> 63); sb = (int)(ub >> 63);
    ea = (int)((ua >> 52) & 0x7FF); eb = (int)((ub >> 52) & 0x7FF);
    if (is_nan(ua)) return quiet(ua);
    if (is_nan(ub)) return quiet(ub);
    if (ea == 0x7FF && eb == 0x7FF) {
        if (sa != sb) return QNAN;
        return sa ? INF_M : INF_P;
    }
    if (ea == 0x7FF) return sa ? INF_M : INF_P;
    if (eb == 0x7FF) return sb ? INF_M : INF_P;
    if (is_zero(ua) && is_zero(ub)) return (uint64_t)(sa & sb) << 63;
    if (is_zero(ua)) return ub;
    if (is_zero(ub)) return ua;
    return flush_res(U(F(ua) + F(ub)));
}
static uint64_t model_dsub(uint64_t ua, uint64_t ub) {
    return model_dadd(ua, ub ^ 0x8000000000000000ULL);   /* dsubdf3 tail-jmp mirror */
}
static uint64_t model_dmul(uint64_t ua, uint64_t ub) {
    int sa, sb;
    ua = flush_in(ua); ub = flush_in(ub);
    sa = (int)(ua >> 63); sb = (int)(ub >> 63);
    if (is_nan(ua)) return quiet(ua);
    if (is_nan(ub)) return quiet(ub);
    if (is_inf(ua)) {
        if (is_zero(ub)) return QNAN;
        return (sa ^ sb) ? INF_M : INF_P;
    }
    if (is_inf(ub)) {
        if (is_zero(ua)) return QNAN;
        return (sa ^ sb) ? INF_M : INF_P;
    }
    if (is_zero(ua) || is_zero(ub)) return (uint64_t)(sa ^ sb) << 63;
    return flush_res(U(F(ua) * F(ub)));
}
static uint64_t model_ddiv(uint64_t ua, uint64_t ub) {
    int sa, sb;
    ua = flush_in(ua); ub = flush_in(ub);
    sa = (int)(ua >> 63); sb = (int)(ub >> 63);
    if (is_nan(ua)) return quiet(ua);
    if (is_nan(ub)) return quiet(ub);
    if (is_inf(ua)) {
        if (is_zero(ub)) return (sa ^ sb) ? INF_M : INF_P;   /* inf/0 */
        if (is_inf(ub)) return QNAN;                         /* inf/inf */
        return (sa ^ sb) ? INF_M : INF_P;                    /* inf/x */
    }
    if (is_inf(ub)) return (uint64_t)(sa ^ sb) << 63;        /* x/inf */
    if (is_zero(ub)) {
        if (is_zero(ua)) return QNAN;                        /* 0/0 */
        return (sa ^ sb) ? INF_M : INF_P;                    /* x/0 */
    }
    if (is_zero(ua)) return (uint64_t)(sa ^ sb) << 63;       /* 0/x */
    return flush_res(U(F(ua) / F(ub)));
}
static int model_dcmp(uint64_t ua, uint64_t ub, int family) {
    if (is_nan(ua) || is_nan(ub)) return family == 1 ? 1 : -1;
    if (is_zero(ua) && is_zero(ub)) return 0;
    {
        double fa = F(ua), fb = F(ub);
        if (fa < fb) return -1;
        if (fa > fb) return 1;
    }
    return 0;
}
/* double -> int (W = 32/64 bits, smode = signed): truncate + clamp */
static uint64_t model_fixd(uint64_t ud, int W, int smode) {
    uint64_t sa = (ud >> 63) & 1;   /* double sign bit (bit63), both W */
    int e = (int)((ud >> 52) & 0x7FF);
    uint64_t m = ud & 0xFFFFFFFFFFFFFULL;
    uint64_t mant, v;
    if (e < 1023) return 0;
    if (e >= 1023 + W) {
        if (!smode) return (W == 32) ? 0xFFFFFFFFULL : 0xFFFFFFFFFFFFFFFFULL;
        return sa ? ((uint64_t)1 << (W - 1)) : (((uint64_t)1 << (W - 1)) - 1);
    }
    mant = m | 0x10000000000000ULL;
    v = (e < 1075) ? (mant >> (1075 - e)) : (mant << (e - 1075));
    if (W == 32) v &= 0xFFFFFFFFULL;
    if (smode && sa) {
        uint64_t mask = (W == 32) ? 0xFFFFFFFFULL : 0xFFFFFFFFFFFFFFFFULL;
        v = (uint64_t)(0ULL - (v & mask)) & mask;     /* W-bit wrap negate */
    }
    return v;
}
/* int -> double (W = 32/64 bits): exact t<=52, RNE ties-to-even above */
static uint64_t model_tofd(uint64_t uv, int W, int smode) {
    uint64_t m, sign = 0;
    int t = 0, s, e;
    uint64_t kept, rest;
    int g, sticky;
    if (W == 32) uv &= 0xFFFFFFFFULL;                 /* int32 view */
    m = uv;
    if (smode && (uv >> (W - 1))) {
        sign = 0x8000000000000000ULL;
        m = (uint64_t)(0ULL - uv);                    /* wraps at W bits */
        if (W == 32) m &= 0xFFFFFFFFULL;
    }
    if (m == 0) return 0;
    { uint64_t x = m; while (x >>= 1) t++; }          /* t = top-bit index */
    e = 1023 + t;
    if (t <= 52) {
        kept = m << (52 - t);                         /* exact */
    } else {
        s = t - 52;                                   /* 1..11 */
        rest = m & ((s == 64) ? ~0ULL : ((1ULL << s) - 1ULL));
        kept = m >> s;
        g = (int)((rest >> (s - 1)) & 1ULL);
        sticky = (s > 1) && ((rest & ((1ULL << (s - 1)) - 1ULL)) != 0);
        if (g && (sticky || (kept & 1ULL))) {
            kept += 1;
            if (kept > 0x1FFFFFFFFFFFFFULL) { kept = 0x10000000000000ULL; e += 1; }
        }
    }
    return sign | ((uint64_t)e << 52) | (kept & 0xFFFFFFFFFFFFFULL);
}
/* float -> double: exact re-bias + declared flush/specials */
static uint64_t model_extendsf(uint32_t uf) {
    uint64_t s = (uint64_t)(uf >> 31) << 63;
    int e = (int)((uf >> 23) & 0xFF);
    uint32_t m = uf & 0x7FFFFFu;
    if (e == 0) return s;                             /* zero/denormal -> ±0 */
    if (e == 255) {
        if (!m) return s | INF_P;
        return s | QNAN | ((uint64_t)(m << 29) & 0x0007FFFFFFFFFFFFULL);
    }
    return s | ((uint64_t)(e + 896) << 52) | ((uint64_t)m << 29);
}
/* double -> float: RNE 53->24 + overflow inf + underflow flush + specials */
static uint32_t model_truncdf(uint64_t ud) {
    uint32_t s = (uint32_t)(ud >> 63) << 31;
    int e = (int)((ud >> 52) & 0x7FF);
    uint64_t m = ud & 0xFFFFFFFFFFFFFULL;
    int ef, kept, g, res;
    if (e == 0) return s;                             /* zero/denormal -> ±0 */
    if (e == 0x7FF) {
        if (!m) return s | 0x7F800000u;
        return s | 0x7FC00000u | (uint32_t)((m >> 29) & 0x3FFFFFu);
    }
    ef = e - 896;
    if (ef >= 255) return s | 0x7F800000u;            /* overflow -> inf */
    if (ef <= 0) return s;                            /* underflow -> ±0 */
    {
        uint64_t mant = m | 0x10000000000000ULL;
        kept = (int)(mant >> 29);                     /* 24 bits, bit23=1 */
        g = (int)((mant >> 28) & 1);
        res = (int)(mant & 0xFFFFFFFull);
        if (g && (res || (kept & 1))) {
            kept += 1;
            if (kept > 0xFFFFFF) { kept = 0x800000; ef += 1; }
        }
        if (ef >= 255) return s | 0x7F800000u;        /* round-up overflow */
    }
    return s | ((uint32_t)ef << 23) | (uint32_t)(kept & 0x7FFFFFu);
}

/* ---- output (hand-rolled; byte-identical to the target fixture) ---- */
static void pfx(const char *s) { while (*s) putchar((int)(unsigned char)*s++); }
static void phex(uint32_t v) {
    static const char H[] = "0123456789ABCDEF";
    int i;
    for (i = 28; i >= 0; i -= 4) putchar(H[(v >> i) & 15]);
}
static void phex64(uint64_t v) {
    static const char H[] = "0123456789ABCDEF";
    int i;
    for (i = 60; i >= 0; i -= 4) putchar(H[(v >> i) & 15]);
}
static void pdec(int v) {
    if (v < 0) { putchar('-'); v = -v; }
    if (v >= 10) pdec(v / 10);
    putchar((char)('0' + v % 10));
}
static void pnum(int i) {
    if (i >= 10) putchar((char)('0' + i / 10));
    putchar((char)('0' + i % 10));
}
static void hline(const char *tag, int i, uint64_t v) {
    pfx(tag); pfx(" "); pnum(i); pfx("="); phex64(v); pfx("\n");
}
static void hline32(const char *tag, int i, uint32_t v) {
    pfx(tag); pfx(" "); pnum(i); pfx("="); phex(v); pfx("\n");
}
static void dline(const char *tag, int i, int v) {
    pfx(tag); pfx(" "); pnum(i); pfx("="); pdec(v); pfx("\n");
}

int main(void) {
    int i;
    pfx("<<<FPDIFF2-BEGIN>>>\n");
    for (i = 0; i < FP_NDBIN; i++) {
        uint64_t ua = B(FP_DBA[i]), ub = B(FP_DBB[i]);
        hline("DADD", i, model_dadd(ua, ub));
        hline("DSUB", i, model_dsub(ua, ub));
        hline("DMUL", i, model_dmul(ua, ub));
        hline("DDIV", i, model_ddiv(ua, ub));
        dline("DEQ", i, model_dcmp(ua, ub, 1));
        dline("DNE", i, model_dcmp(ua, ub, 1));
        dline("DLT", i, model_dcmp(ua, ub, 1));
        dline("DLE", i, model_dcmp(ua, ub, 1));
        dline("DGT", i, model_dcmp(ua, ub, 2));
        dline("DGE", i, model_dcmp(ua, ub, 2));
    }
    for (i = 0; i < FP_NDFIX; i++) {
        uint64_t ud = B(FP_DFA[i]);
        hline("FIX3S", i, model_fixd(ud, 32, 1));
        hline("FIX3U", i, model_fixd(ud, 32, 0));
        hline("FIX6S", i, model_fixd(ud, 64, 1));
        hline("FIX6U", i, model_fixd(ud, 64, 0));
    }
    for (i = 0; i < FP_NDTOF; i++) {
        uint64_t ui = B(FP_DIA[i]);
        hline("D3TS", i, model_tofd(ui, 32, 1));
        hline("D3TU", i, model_tofd(ui, 32, 0));
        hline("D6TS", i, model_tofd(ui, 64, 1));
        hline("D6TU", i, model_tofd(ui, 64, 0));
    }
    for (i = 0; i < FP_NEXT; i++)
        hline("XEXT", i, model_extendsf((uint32_t)B(FP_EFA[i])));
    for (i = 0; i < FP_NXTRU; i++)
        hline32("XTRU", i, model_truncdf(B(FP_TDA[i])));
    pfx("<<<FPDIFF2-END>>>\n");
    return 0;
}
