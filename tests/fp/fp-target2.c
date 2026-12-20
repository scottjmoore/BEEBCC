/* BeebCC FP §13.1 P2 — on-target differential fixture (double + xconv).
 *
 * Runs the ACTUAL libfp.a double members (driver/build positions libfp.a at
 * the user link position) over the shared P2 vector table (fp-vectors.h) and
 * emits the SAME KEY=VALUE table as the host delta model
 * (tests/host/fixtures/fp-delta2-model.c) — byte-compared by
 * tests/fp/run-p2-diff.sh. P1 fixture/pin stay untouched (regression guard).
 *
 * Arithmetic goes through C operators so the compiler emits the frozen
 * libcalls (volatile loads keep the vectors opaque under -O2/-flto); cmp
 * entries are called DIRECTLY (extern long — Phase 0 cmpabi-measured 4-byte
 * scalarized return) to capture the raw three-way sign per call; conv/xconv
 * entries likewise (di = long long, 32-bit ret = unsigned long zero-extended
 * to 64 for the table — mirrors the model's W=32 zero-extension).
 */
#include <bbc/mos.h>
#include "fp-vectors.h"

extern long __eqdf2(double, double);
extern long __nedf2(double, double);
extern long __ltdf2(double, double);
extern long __ledf2(double, double);
extern long __gtdf2(double, double);
extern long __gedf2(double, double);
extern unsigned long __fixdfsi(double);
extern unsigned long __fixunsdfsi(double);
extern long long __fixdfdi(double);
extern long long __fixunsdfdi(double);
extern double __floatsidf(long);
extern double __floatunsidf(long);
extern double __floatdidf(long long);
extern double __floatundidf(unsigned long long);
extern double __extendsfdf2(float);
extern float __truncdfsf2(double);

union bd { double d; unsigned long long u; };
union bf { float f; unsigned long u; };
static volatile unsigned long long av, bv;
static volatile unsigned long fv;

static void pfx(const char *s) { while (*s) oswrch((uint8_t)*s++); }
static void phex64(unsigned long long v) {
    static const char H[] = "0123456789ABCDEF";
    int i;
    for (i = 60; i >= 0; i -= 4) oswrch((uint8_t)H[(v >> i) & 15]);
}
static void phex32(unsigned long v) {
    static const char H[] = "0123456789ABCDEF";
    int i;
    for (i = 28; i >= 0; i -= 4) oswrch((uint8_t)H[(v >> i) & 15]);
}
static void pdec(int v) {
    if (v < 0) { oswrch((uint8_t)'-'); v = -v; }
    if (v >= 10) pdec(v / 10);
    oswrch((uint8_t)('0' + v % 10));
}
static void pnum(int i) {
    if (i >= 10) oswrch((uint8_t)('0' + i / 10));
    oswrch((uint8_t)('0' + i % 10));
}
static void hline(const char *tag, int i, unsigned long long v) {
    pfx(tag); pfx(" "); pnum(i); pfx("="); phex64(v); pfx("\n");
}
static void hline32(const char *tag, int i, unsigned long v) {
    pfx(tag); pfx(" "); pnum(i); pfx("="); phex32(v); pfx("\n");
}
static void dline(const char *tag, int i, int v) {
    pfx(tag); pfx(" "); pnum(i); pfx("="); pdec(v); pfx("\n");
}

int main(void)
{
    int i;
    union bd a, b, r;
    union bf g;

    pfx("<<<FPDIFF2-BEGIN>>>\n");
    for (i = 0; i < FP_NDBIN; i++) {
        av = FP_DBA[i]; bv = FP_DBB[i];
        a.u = av; b.u = bv;
        r.d = a.d + b.d; hline("DADD", i, r.u);
        r.d = a.d - b.d; hline("DSUB", i, r.u);
        r.d = a.d * b.d; hline("DMUL", i, r.u);
        r.d = a.d / b.d; hline("DDIV", i, r.u);
        dline("DEQ", i, (int)__eqdf2(a.d, b.d));
        dline("DNE", i, (int)__nedf2(a.d, b.d));
        dline("DLT", i, (int)__ltdf2(a.d, b.d));
        dline("DLE", i, (int)__ledf2(a.d, b.d));
        dline("DGT", i, (int)__gtdf2(a.d, b.d));
        dline("DGE", i, (int)__gedf2(a.d, b.d));
    }
    for (i = 0; i < FP_NDFIX; i++) {
        av = FP_DFA[i];
        a.u = av;
        hline("FIX3S", i, (unsigned long long)__fixdfsi(a.d));
        hline("FIX3U", i, (unsigned long long)__fixunsdfsi(a.d));
        hline("FIX6S", i, (unsigned long long)__fixdfdi(a.d));
        hline("FIX6U", i, (unsigned long long)__fixunsdfdi(a.d));
    }
    for (i = 0; i < FP_NDTOF; i++) {
        av = FP_DIA[i];
        r.d = __floatsidf((long)av);                  /* int32 view */
        hline("D3TS", i, r.u);
        r.d = __floatunsidf((long)av);
        hline("D3TU", i, r.u);
        r.d = __floatdidf((long long)av);
        hline("D6TS", i, r.u);
        r.d = __floatundidf((unsigned long long)av);
        hline("D6TU", i, r.u);
    }
    for (i = 0; i < FP_NEXT; i++) {
        fv = (unsigned long)FP_EFA[i];
        g.u = fv;
        r.d = __extendsfdf2(g.f);
        hline("XEXT", i, r.u);
    }
    for (i = 0; i < FP_NXTRU; i++) {
        av = FP_TDA[i];
        a.u = av;
        g.f = __truncdfsf2(a.d);
        hline32("XTRU", i, g.u);
    }
    pfx("<<<FPDIFF2-END>>>\n");
    return 0;
}