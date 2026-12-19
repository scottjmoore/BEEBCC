/* BeebCC FP §13.1 P1 — host delta model (ORACLE side of the differential).
 *
 * Mirrors the DECLARED semantics of lib/src/fp/ exactly (PLAN :481-484
 * deltas + each member's header):
 *   - denormal inputs flush to signed zero (unpair);
 *   - subnormal results flush to signed zero (packr);
 *   - NaN policy: quieted operand preferred (a first), inf-inf form ->
 *     canonical qNaN $7FC00000, inf x 0 -> qNaN, 0/0 and inf/inf -> qNaN;
 *   - cmp: raw three-way sign(a-b); NaN -> les-family +1 / ges-family -1;
 *     both-zero -> 0;
 *   - fix: exp<127 -> 0; exp>=159 -> clamp (signed: sign-bit clamp — NaN
 *     follows the sign per the fixsfsi IR; unsigned: $FFFFFFFF); truncate;
 *   - tofloat: exact normalization + RNE ties-to-even.
 * Normal-range arithmetic/rounding uses HOST IEEE (gcc RNE = the target
 * contract), so divergence from raw IEEE occurs only at the declared
 * delta points above.
 *
 * Output: the SAME KEY=VALUE table tests/fp/fp-target.c emits on-target
 * (hand-rolled hex/dec, '\n' line endings, no stdio formatting on either
 * side). Regression pin: tests/host/fixtures/fp-delta.expected.
 *
 * Build/run: gcc -O0 -Wall -Wextra -I tests/fp fp-delta-model.c -o m && ./m
 */
#include <stdint.h>
#include <string.h>
#include <stdio.h>
#include "fp-vectors.h"

static uint32_t B(unsigned long v) { return (uint32_t)v; }
static float F(uint32_t u) { float f; memcpy(&f, &u, 4); return f; }
static uint32_t U(float f) { uint32_t u; memcpy(&u, &f, 4); return u; }
static int is_nan(uint32_t u) { return ((u >> 23) & 0xFF) == 255 && (u & 0x7FFFFF); }
static int is_inf(uint32_t u) { return ((u >> 23) & 0xFF) == 255 && !(u & 0x7FFFFF); }
static int is_zero(uint32_t u) { return (u & 0x7FFFFFFF) == 0; }
static uint32_t flush_in(uint32_t u) {   /* denormal -> signed zero */
    return (((u >> 23) & 0xFF) == 0 && (u & 0x7FFFFF)) ? (u & 0x80000000) : u;
}
static uint32_t flush_res(uint32_t u) {  /* subnormal result -> signed zero */
    return (((u >> 23) & 0xFF) == 0 && (u & 0x7FFFFF)) ? (u & 0x80000000) : u;
}
static uint32_t quiet(uint32_t u) {   /* sign | exp255 | quiet bit | payload */
    return (u & 0x80000000u) | 0x7FC00000u | (u & 0x3FFFFFu);
}
#define INF_P 0x7F800000u
#define INF_M 0xFF800000u
#define QNAN  0x7FC00000u

static uint32_t model_add(uint32_t ua, uint32_t ub) {
    int sa, sb, ea, eb;
    ua = flush_in(ua); ub = flush_in(ub);
    sa = (int)(ua >> 31); sb = (int)(ub >> 31);
    ea = (int)((ua >> 23) & 0xFF); eb = (int)((ub >> 23) & 0xFF);
    if (is_nan(ua)) return quiet(ua);
    if (is_nan(ub)) return quiet(ub);
    if (ea == 255 && eb == 255) {
        if (sa != sb) return QNAN;
        return sa ? INF_M : INF_P;
    }
    if (ea == 255) return sa ? INF_M : INF_P;
    if (eb == 255) return sb ? INF_M : INF_P;
    if (is_zero(ua) && is_zero(ub)) return (uint32_t)(sa & sb) << 31;
    if (is_zero(ua)) return ub;
    if (is_zero(ub)) return ua;
    return flush_res(U(F(ua) + F(ub)));
}
static uint32_t model_sub(uint32_t ua, uint32_t ub) {
    return model_add(ua, ub ^ 0x80000000u);   /* subsf3 tail-jmp mirror */
}
static uint32_t model_mul(uint32_t ua, uint32_t ub) {
    int sa, sb;
    ua = flush_in(ua); ub = flush_in(ub);
    sa = (int)(ua >> 31); sb = (int)(ub >> 31);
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
    if (is_zero(ua) || is_zero(ub)) return (uint32_t)(sa ^ sb) << 31;
    return flush_res(U(F(ua) * F(ub)));
}
static uint32_t model_div(uint32_t ua, uint32_t ub) {
    int sa, sb;
    ua = flush_in(ua); ub = flush_in(ub);
    sa = (int)(ua >> 31); sb = (int)(ub >> 31);
    if (is_nan(ua)) return quiet(ua);
    if (is_nan(ub)) return quiet(ub);
    if (is_inf(ua)) {
        if (is_zero(ub)) return (sa ^ sb) ? INF_M : INF_P;   /* inf/0 */
        if (is_inf(ub)) return QNAN;                         /* inf/inf */
        return (sa ^ sb) ? INF_M : INF_P;                    /* inf/x */
    }
    if (is_inf(ub)) return (uint32_t)(sa ^ sb) << 31;        /* x/inf */
    if (is_zero(ub)) {
        if (is_zero(ua)) return QNAN;                        /* 0/0 */
        return (sa ^ sb) ? INF_M : INF_P;                    /* x/0 */
    }
    if (is_zero(ua)) return (uint32_t)(sa ^ sb) << 31;       /* 0/x */
    return flush_res(U(F(ua) / F(ub)));
}
static int model_cmp(uint32_t ua, uint32_t ub, int family) {
    if (is_nan(ua) || is_nan(ub)) return family == 1 ? 1 : -1;
    if (is_zero(ua) && is_zero(ub)) return 0;
    {
        float fa = F(ua), fb = F(ub);
        if (fa < fb) return -1;
        if (fa > fb) return 1;
    }
    return 0;
}
static uint32_t model_fix(uint32_t uf, int smode) {
    int sa = (int)(uf >> 31), e = (int)((uf >> 23) & 0xFF);
    uint32_t m = uf & 0x7FFFFFu;
    uint32_t mant, v;
    if (e < 127) return 0;
    if (e >= 159) {
        if (!smode) return 0xFFFFFFFFu;
        return sa ? 0x80000000u : 0x7FFFFFFFu;   /* NaN: sign-bit clamp (IR) */
    }
    mant = m | 0x800000u;
    v = (e < 150) ? (mant >> (150 - e)) : (mant << (e - 150));
    if (smode && sa) v = (uint32_t)(0u - v);     /* 32-bit wrap negate */
    return v;
}
static uint32_t model_tof(uint32_t uv, int smode) {
    uint32_t m = uv, sign = 0, x;
    int t = 0, s, e;
    uint32_t kept, rest;
    int g, sticky;
    if (smode && (uv >> 31)) {
        sign = 0x80000000u;
        m = (uint32_t)(0u - uv);                 /* INT_MIN wraps */
    }
    if (m == 0) return 0;
    x = m;
    while (x >>= 1) t++;                         /* t = top-bit index */
    e = 127 + t;
    if (t <= 23) {
        kept = m << (23 - t);                    /* exact */
    } else {
        s = t - 23;                              /* 1..8 */
        rest = m & ((1u << s) - 1u);
        kept = m >> s;
        g = (int)((rest >> (s - 1)) & 1u);
        sticky = (s > 1) ? ((rest & ((1u << (s - 1)) - 1u)) != 0) : 0;
        if (g && (sticky || (kept & 1u))) {
            kept += 1;
            if (kept > 0xFFFFFFu) { kept = 0x800000u; e += 1; }
        }
    }
    return sign | ((uint32_t)e << 23) | (kept & 0x7FFFFFu);
}

/* ---- output (hand-rolled; byte-identical to the target fixture) ---- */
static void pfx(const char *s) { while (*s) putchar((int)(unsigned char)*s++); }
static void phex(uint32_t v) {
    static const char H[] = "0123456789ABCDEF";
    int i;
    for (i = 28; i >= 0; i -= 4) putchar(H[(v >> i) & 15]);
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
static void hline(const char *tag, int i, uint32_t v) {
    pfx(tag); pfx(" "); pnum(i); pfx("="); phex(v); pfx("\n");
}
static void dline(const char *tag, int i, int v) {
    pfx(tag); pfx(" "); pnum(i); pfx("="); pdec(v); pfx("\n");
}

int main(void) {
    int i;
    pfx("<<<FPDIFF-BEGIN>>>\n");
    for (i = 0; i < FP_NBIN; i++) {
        uint32_t ua = B(FP_BA[i]), ub = B(FP_BB[i]);
        hline("ADD", i, model_add(ua, ub));
        hline("SUB", i, model_sub(ua, ub));
        hline("MUL", i, model_mul(ua, ub));
        hline("DIV", i, model_div(ua, ub));
        dline("EQ", i, model_cmp(ua, ub, 1));
        dline("NE", i, model_cmp(ua, ub, 1));
        dline("LT", i, model_cmp(ua, ub, 1));
        dline("LE", i, model_cmp(ua, ub, 1));
        dline("GT", i, model_cmp(ua, ub, 2));
        dline("GE", i, model_cmp(ua, ub, 2));
    }
    for (i = 0; i < FP_NFIX; i++) {
        uint32_t uf = B(FP_FA[i]);
        hline("FIXS", i, model_fix(uf, 1));
        hline("FIXU", i, model_fix(uf, 0));
    }
    for (i = 0; i < FP_NTOF; i++) {
        uint32_t ui = B(FP_IA[i]);
        hline("TOFS", i, model_tof(ui, 1));
        hline("TOFU", i, model_tof(ui, 0));
    }
    pfx("<<<FPDIFF-END>>>\n");
    return 0;
}