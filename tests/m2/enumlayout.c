/* BeebCC M2 — enum layout probe suite (freeze-prep P3; ABI §1 enum
 * representation row; PLAN §7 "Generate layout probes and run them on
 * target before freezing SPEC.md").
 *
 * C99 leaves the enum compatible type IMPLEMENTATION-DEFINED — the probe
 * records what this toolchain actually does (ADR 0003: measurement beats
 * reference; both sides recorded).
 *
 * Host-side discovery (recorded by the runner; canary matrix in
 * tests/m2/enumcontrol.c is the PROOF — the -v flag line cannot show
 * compiler defaults):
 *   default flags (effective target behavior): enum{0..3}/{-1,0,1}/{0,255}
 *     = 1 byte; {0,256}/{-300,300}/{0,65535} = 2 bytes; {0,65536}/
 *     {INT_MIN,INT_MAX} = 4 bytes — smallest-type-fits, i.e. the
 *     -fshort-enums behavior (compiler default on the mos target; NOT in
 *     targets/platform/bbc/clang.cfg).
 *   -fno-short-enums: small enums = 2 bytes (target int is 16-bit);
 *     >16-bit values stay 4.
 *
 * Methodology (layout.c pattern):
 *  - volatile inputs so -O2/-Os cannot constant-fold the measured paths;
 *  - hand-computed oracles from the PACKED data model (alignment 1,
 *    ABI §5 [M] — layout.c P09 measured the packed model);
 *  - round-trips prove the UNDERLYING-TYPE SIGNEDNESS behaviorally:
 *    -1 surviving the enum->int16 round-trip proves a signed underlying;
 *    255 surviving proves an unsigned-capable underlying (255 does not
 *    fit int8).
 *  - each probe emits "PROBE-<NN>-<NAME> PASS/FAIL" — byte-exact
 *    counting via tools/m1check.py; measured values emitted ASCII.
 *
 * Probes:
 *   E01 SMALL    — enum{0,1,2,3}: size == 1
 *   E02 SIGNED   — enum{-1,0,1}: size == 1; -1 round-trips as -1
 *                  (signed underlying proven behaviorally)
 *   E03 UPPER255 — enum{0,255}: size == 1; 255 round-trips as 255
 *                  (unsigned-capable underlying proven)
 *   E04 OVER255  — enum{0,256}: size == 2; 256 round-trips
 *   E05 RT16     — enum{-300,300}: size == 2; both round-trip through
 *                  volatile int16
 *   E06 STRUCT   — struct{enum E1; char; enum E3; enum E4}: packed
 *                  offsets 0/1/2/3, sizeof 5 (hand-computed, alignment 1)
 *   E07 ARRAY    — enum array stride == sizeof(enum) == 1
 *   E08 CONV     — volatile-loaded enum -> int16 -> enum round-trip
 *                  preserves the value
 *   E09 WIDE     — enum{0,65536}: size == 4 (the 32-bit rung of the
 *                  size ladder; value round-trips through uint32)
 *
 * Stream (single line group; ASCII-only oswrch — no osnewl, M0 finding):
 *   ENUM-BEGIN S1=1 S2=1 S3=1 S4=2 S5=2 S9=4
 *   PROBE-E01-SMALL .. PROBE-E09-WIDE PASS/FAIL (9 lines)
 *   RTN=FFFF RTU=00FF RT256=0100 RTM300=FED4 RTP300=012C RTW=00010000
 *   OF1=0 OFC=1 OF3=2 OF4=3 SZS=5 ARR=1 CONVOK=1
 *   ENUM-DONE
 * (round-trips emitted as the uint16 view, puthex4 — the runner decodes
 * two's complement; RTW is the 32-bit view, puthex8.)
 */
#include <stdint.h>
#include <bbc/mos.h>

/* ---- volatile inputs (runtime-loaded; cannot fold at -O2/-Os) ---- */
static volatile uint8_t  v8;
static volatile int16_t  v16s;
static volatile uint16_t v16u;
static volatile uint32_t v32u;

/* ---- probe enums (the measured types) ---- */
enum E1 { A1, B1, C1, D1 };              /* 0..3    -> 1 B expected */
enum E2 { A2 = -1, B2 = 0, C2 = 1 };     /* signed  -> 1 B expected */
enum E3 { A3 = 0, B3 = 255 };            /* 0..255  -> 1 B expected */
enum E4 { A4 = 0, B4 = 256 };            /* 0..256  -> 2 B expected */
enum E5 { A5 = -300, B5 = 300 };         /* 16-bit  -> 2 B expected */
enum E9 { A9 = 0, B9 = 65536 };          /* 32-bit  -> 4 B expected */

struct S { enum E1 a; char c; enum E3 b; enum E4 d; };

/* ---- output helpers: ASCII-only via oswrch ---- */
static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static void putdec(uint16_t v)
{
    uint8_t buf[5];
    uint8_t n = 0;
    if (v == 0) {
        oswrch('0');
        return;
    }
    while (v > 0 && n < 5) {
        buf[n] = (uint8_t)(v % 10);
        ++n;
        v = (uint16_t)(v / 10);
    }
    while (n > 0) {
        --n;
        oswrch((uint8_t)('0' + buf[n]));
    }
}

static void puthex4(uint16_t v)
{
    uint8_t i;
    for (i = 0; i < 4; ++i) {
        uint8_t nib = (uint8_t)((v >> (12 - 4 * i)) & 0x0F);
        oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    }
}

static void puthex8(uint32_t v)
{
    uint8_t i;
    for (i = 0; i < 8; ++i) {
        uint8_t nib = (uint8_t)((v >> (28 - 4 * i)) & 0x0F);
        oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    }
}

static uint8_t probe_ok;
static void probe_begin(void) { probe_ok = 1; }
static void probe_fail(void)  { probe_ok = 0; }
static void probe_end(const char *name)
{
    putstr("PROBE-");
    putstr(name);
    putstr(probe_ok ? " PASS " : " FAIL ");
}

int main(void)
{
    enum E2 e2;
    enum E3 e3;
    enum E4 e4;
    enum E5 e5;
    enum E1 e1;
    enum E9 e9;
    int16_t b2, b5a, b5b, conv;
    uint16_t b3, b4, stride;
    uint32_t b9;
    struct S s;
    enum E1 arr[4];
    uint16_t of1, ofc, of3, of4;

    putstr("ENUM-BEGIN");

    /* sizes (compile-time; printed for the record) */
    putstr(" S1="); putdec((uint16_t)sizeof(enum E1));
    putstr(" S2="); putdec((uint16_t)sizeof(enum E2));
    putstr(" S3="); putdec((uint16_t)sizeof(enum E3));
    putstr(" S4="); putdec((uint16_t)sizeof(enum E4));
    putstr(" S5="); putdec((uint16_t)sizeof(enum E5));
    putstr(" S9="); putdec((uint16_t)sizeof(enum E9));

    /* E01 SMALL */
    probe_begin();
    if (sizeof(enum E1) != 1) probe_fail();
    probe_end("E01-SMALL");

    /* E02 SIGNED: -1 through volatile int16 -> enum -> int16 */
    v16s = -1;
    e2 = (enum E2)v16s;
    b2 = (int16_t)e2;
    probe_begin();
    if (sizeof(enum E2) != 1 || b2 != -1) probe_fail();
    probe_end("E02-SIGNED");

    /* E03 UPPER255: 255 through volatile uint16 -> enum -> uint16 */
    v16u = 255;
    e3 = (enum E3)v16u;
    b3 = (uint16_t)e3;
    probe_begin();
    if (sizeof(enum E3) != 1 || b3 != 255) probe_fail();
    probe_end("E03-UPPER255");

    /* E04 OVER255 */
    v16u = 256;
    e4 = (enum E4)v16u;
    b4 = (uint16_t)e4;
    probe_begin();
    if (sizeof(enum E4) != 2 || b4 != 256) probe_fail();
    probe_end("E04-OVER255");

    /* E05 RT16: -300 and 300 through volatile int16 */
    v16s = -300;
    e5 = (enum E5)v16s;
    b5a = (int16_t)e5;
    v16s = 300;
    e5 = (enum E5)v16s;
    b5b = (int16_t)e5;
    probe_begin();
    if (sizeof(enum E5) != 2 || b5a != -300 || b5b != 300) probe_fail();
    probe_end("E05-RT16");

    /* E06 STRUCT: packed offsets + sizeof (hand-computed oracle) */
    of1 = (uint16_t)((char *)&s.a - (char *)&s);
    ofc = (uint16_t)((char *)&s.c - (char *)&s);
    of3 = (uint16_t)((char *)&s.b - (char *)&s);
    of4 = (uint16_t)((char *)&s.d - (char *)&s);
    probe_begin();
    if (of1 != 0 || ofc != 1 || of3 != 2 || of4 != 3 ||
        sizeof(struct S) != 5) probe_fail();
    probe_end("E06-STRUCT");

    /* E07 ARRAY: stride == sizeof(enum E1) == 1 */
    stride = (uint16_t)((char *)&arr[1] - (char *)&arr[0]);
    probe_begin();
    if (stride != 1 || stride != sizeof(enum E1)) probe_fail();
    probe_end("E07-ARRAY");

    /* E08 CONV: volatile-loaded enum -> int16 -> enum preserves value */
    v8 = 3;
    e1 = (enum E1)v8;
    conv = (int16_t)e1;
    e1 = (enum E1)conv;
    probe_begin();
    if (conv != 3 || (int16_t)e1 != 3) probe_fail();
    probe_end("E08-CONV");

    /* E09 WIDE: 65536 through volatile uint32 -> enum -> uint32 */
    v32u = 65536;
    e9 = (enum E9)v32u;
    b9 = (uint32_t)e9;
    probe_begin();
    if (sizeof(enum E9) != 4 || b9 != 65536) probe_fail();
    probe_end("E09-WIDE");

    /* measured values (uint16 view; runner decodes two's complement) */
    putstr(" RTN="); puthex4((uint16_t)b2);
    putstr(" RTU="); puthex4(b3);
    putstr(" RT256="); puthex4(b4);
    putstr(" RTM300="); puthex4((uint16_t)b5a);
    putstr(" RTP300="); puthex4((uint16_t)b5b);
    putstr(" RTW="); puthex8(b9);
    putstr(" OF1="); putdec(of1);
    putstr(" OFC="); putdec(ofc);
    putstr(" OF3="); putdec(of3);
    putstr(" OF4="); putdec(of4);
    putstr(" SZS="); putdec((uint16_t)sizeof(struct S));
    putstr(" ARR="); putdec(stride);
    putstr(" CONVOK="); putdec((uint8_t)(conv == 3));

    putstr(" ENUM-DONE");
    return 0;
}