/* BeebCC FP §13.1 P1 — on-target differential fixture.
 *
 * Runs the ACTUAL libfp.a runtime (driver/build positions it at the user
 * link position) over the shared vector table (fp-vectors.h) and emits the
 * SAME KEY=VALUE table as the host delta model
 * (tests/host/fixtures/fp-delta-model.c) — byte-compared by
 * tests/fp/run-p1-diff.sh.
 *
 * Arithmetic/conversions go through C operators so -O0 clang emits the
 * frozen libcalls (volatile loads keep the vectors opaque under -O2/-flto);
 * the six cmp entries are called DIRECTLY (extern long — the Phase 0
 * cmpabi-measured 4-byte scalarized return form) to capture the raw
 * three-way sign per call.
 */
#include <bbc/mos.h>
#include "fp-vectors.h"

extern long __eqsf2(float, float);
extern long __nesf2(float, float);
extern long __ltsf2(float, float);
extern long __lesf2(float, float);
extern long __gtsf2(float, float);
extern long __gesf2(float, float);
/* conv entries: long = 32-bit on target — the scalarized 4-byte forms
 * (probe.s call sites: floatsisf arg = A/X + sign-ext rc2/rc3; fixsfsi
 * ret = A/X/rc2/rc3 with the C caller truncating to 16-bit int; direct
 * extern long captures the full 32-bit result). */
extern float __floatsisf(long);
extern float __floatunsisf(long);
extern long __fixsfsi(float);
extern long __fixunssfsi(float);

union bc { float f; unsigned long u; };
static volatile unsigned long av, bv;

static void pfx(const char *s) { while (*s) oswrch((uint8_t)*s++); }
static void phex(unsigned long v) {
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
static void hline(const char *tag, int i, unsigned long v) {
    pfx(tag); pfx(" "); pnum(i); pfx("="); phex(v); pfx("\n");
}
static void dline(const char *tag, int i, int v) {
    pfx(tag); pfx(" "); pnum(i); pfx("="); pdec(v); pfx("\n");
}

int main(void)
{
    int i;
    union bc a, b, r;

    pfx("<<<FPDIFF-BEGIN>>>\n");
    for (i = 0; i < FP_NBIN; i++) {
        av = FP_BA[i]; bv = FP_BB[i];
        a.u = av; b.u = bv;
        r.f = a.f + b.f; hline("ADD", i, r.u);
        r.f = a.f - b.f; hline("SUB", i, r.u);
        r.f = a.f * b.f; hline("MUL", i, r.u);
        r.f = a.f / b.f; hline("DIV", i, r.u);
        dline("EQ", i, (int)__eqsf2(a.f, b.f));
        dline("NE", i, (int)__nesf2(a.f, b.f));
        dline("LT", i, (int)__ltsf2(a.f, b.f));
        dline("LE", i, (int)__lesf2(a.f, b.f));
        dline("GT", i, (int)__gtsf2(a.f, b.f));
        dline("GE", i, (int)__gesf2(a.f, b.f));
    }
    for (i = 0; i < FP_NFIX; i++) {
        av = FP_FA[i];
        a.u = av;
        hline("FIXS", i, (unsigned long)__fixsfsi(a.f));
        hline("FIXU", i, (unsigned long)__fixunssfsi(a.f));
    }
    for (i = 0; i < FP_NTOF; i++) {
        av = FP_IA[i];
        a.u = av;
        r.f = __floatsisf((long)av);
        hline("TOFS", i, r.u);
        r.f = __floatunsisf((long)av);
        hline("TOFU", i, r.u);
    }
    pfx("<<<FPDIFF-END>>>\n");
    return 0;
}