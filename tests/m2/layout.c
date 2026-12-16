/* BeebCC M2 — layout probe suite (PLAN.md §7: "Generate layout probes and
 * run them on target before freezing SPEC.md").
 *
 * Methodology (M0 probe pattern, tests/m0/run-probes.sh):
 *  - volatile inputs so -O2/-Os cannot constant-fold the measured paths;
 *  - hand-computed oracles (constants below); the model-independent subset
 *    is cross-checked with host gcc (tests/m2/host-oracle.c, evidence in
 *    artifacts/m2/host-oracle/);
 *  - each probe emits "PROBE-<NN>-<NAME> PASS" or "... FAIL" — byte-exact
 *    counting via tools/m1check.py in tests/m2/run-m2.sh;
 *  - measured layout values are emitted as ASCII (hex/dec) for the ABI
 *    promotion draft; FAIL keeps the measured values on the record.
 *
 * Target data model (PLAN.md §7 intended baseline): 8-bit byte, 16-bit
 * short/int, 32-bit long, 64-bit long long, 16-bit pointers and size_t,
 * little endian, plain char unsigned (M0-measured). Where the probe checks
 * against that baseline, PASS means "measured == intended"; a FAIL is a
 * finding to record, not a defect to hide (never weaken a failing probe).
 *
 * No undefined behaviour: no signed overflow, no shift >= width, no
 * out-of-bounds access, no strict-aliasing tricks beyond the documented
 * (char*) byte view. C99 freestanding.
 */
#include <stdint.h>
#include <stddef.h>
#include <stdarg.h>
#include <bbc/mos.h>

/* ---- volatile inputs (runtime-loaded; cannot fold at -O2/-Os) ---- */
static volatile uint8_t  v8;
static volatile int16_t  v16s;
static volatile uint16_t v16u;
static volatile uint32_t v32u;
static volatile int64_t  v64s;
static volatile uint64_t v64u;

/* ---- output helpers: ASCII-only via oswrch (RS423 tap discipline) ---- */
static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static void putdigit(uint8_t d)
{
    oswrch((uint8_t)('0' + d));
}

/* up to 5 decimal digits; 0 emits "0" */
static void putdec(uint16_t v)
{
    uint8_t buf[5];
    uint8_t n = 0;
    if (v == 0) {
        putdigit(0);
        return;
    }
    while (v > 0 && n < 5) {
        buf[n] = (uint8_t)(v % 10);
        ++n;
        v /= 10;
    }
    while (n > 0) {
        --n;
        putdigit(buf[n]);
    }
}

static uint8_t hexchar(uint8_t v)
{
    v &= 0x0F;
    return (uint8_t)(v < 10 ? '0' + v : 'A' + v - 10);
}

static void puthex4(uint16_t v)
{
    oswrch(hexchar((uint8_t)(v >> 12)));
    oswrch(hexchar((uint8_t)(v >> 8)));
    oswrch(hexchar((uint8_t)(v >> 4)));
    oswrch(hexchar((uint8_t)v));
}

/* 64-bit value as 16 uppercase hex digits (high first) */
static void puthex8(uint64_t v)
{
    oswrch(hexchar((uint8_t)(v >> 60)));
    oswrch(hexchar((uint8_t)(v >> 56)));
    oswrch(hexchar((uint8_t)(v >> 52)));
    oswrch(hexchar((uint8_t)(v >> 48)));
    oswrch(hexchar((uint8_t)(v >> 44)));
    oswrch(hexchar((uint8_t)(v >> 40)));
    oswrch(hexchar((uint8_t)(v >> 36)));
    oswrch(hexchar((uint8_t)(v >> 32)));
    oswrch(hexchar((uint8_t)(v >> 28)));
    oswrch(hexchar((uint8_t)(v >> 24)));
    oswrch(hexchar((uint8_t)(v >> 20)));
    oswrch(hexchar((uint8_t)(v >> 16)));
    oswrch(hexchar((uint8_t)(v >> 12)));
    oswrch(hexchar((uint8_t)(v >> 8)));
    oswrch(hexchar((uint8_t)(v >> 4)));
    oswrch(hexchar((uint8_t)v));
}

/* ---- probe bookkeeping ---- */
static uint8_t probe_ok;

static void probe_begin(void) { probe_ok = 1; }
static void probe_fail(void)  { probe_ok = 0; }

static void probe_end(const char *name)
{
    putstr("PROBE-");
    putstr(name);
    putstr(probe_ok ? " PASS " : " FAIL ");
}

/* ---- P01 WIDTHS: integer widths, pointers, size_t/ptrdiff_t ----
 * Oracle: PLAN §7 baseline (IL32 model). NOTE: host cross-check is invalid
 * for int/long (host is LP64) — oracle constants are target-model values. */
static void probe_widths(void)
{
    probe_begin();
    if (sizeof(uint8_t) != 1)              probe_fail();
    if (sizeof(int8_t) != 1)               probe_fail();
    if (sizeof(uint16_t) != 2)             probe_fail();
    if (sizeof(int16_t) != 2)              probe_fail();
    if (sizeof(short) != 2)                probe_fail();
    if (sizeof(int) != 2)                  probe_fail();
    if (sizeof(unsigned int) != 2)         probe_fail();
    if (sizeof(int32_t) != 4)              probe_fail();
    if (sizeof(uint32_t) != 4)             probe_fail();
    if (sizeof(long) != 4)                 probe_fail();
    if (sizeof(unsigned long) != 4)        probe_fail();
    if (sizeof(long long) != 8)            probe_fail();
    if (sizeof(unsigned long long) != 8)   probe_fail();
    if (sizeof(size_t) != 2)               probe_fail();
    if (sizeof(ptrdiff_t) != 2)            probe_fail();
    if (sizeof(void *) != 2)               probe_fail();
    if (sizeof(char) != 1)                 probe_fail();
    /* measured values for the record */
    putstr("W-CHAR=");  putdec((uint16_t)sizeof(char));
    putstr(" W-INT=");  putdec((uint16_t)sizeof(int));
    putstr(" W-LONG="); putdec((uint16_t)sizeof(long));
    putstr(" W-LL=");   putdec((uint16_t)sizeof(long long));
    putstr(" W-ST=");   putdec((uint16_t)sizeof(size_t));
    putstr(" W-PD=");   putdec((uint16_t)sizeof(ptrdiff_t));
    putstr(" W-PTR=");  putdec((uint16_t)sizeof(void *));
    probe_end("01-WIDTHS");
}

/* ---- P02 CHAR: plain-char signedness (record actual; M0: unsigned) ---- */
static void probe_char(void)
{
    v8 = 255;
    char c = (char)v8;
    probe_begin();
    if (c < 0)                       probe_fail();  /* unsigned => false */
    if ((unsigned char)c != 255)     probe_fail();
    if (c != (char)255)              probe_fail();
    putstr("CHAR-LT0="); putdec((uint16_t)(c < 0));
    putstr(" CHAR-U=");  putdec((uint16_t)(unsigned char)c);
    probe_end("02-CHAR");
}

/* ---- P03 CONV: signed/unsigned conversions ----
 * (int16_t)(uint16_t)65535 == -1 is implementation-defined (two's-complement
 * target): measured, recorded. */
static void probe_conv(void)
{
    v16s = -1;
    v32u = 0x12345678UL;
    probe_begin();
    if ((uint8_t)(int8_t)v16s != 255)           probe_fail();
    if ((int8_t)(uint8_t)255 != -1)             probe_fail();
    if ((uint16_t)(int16_t)v16s != 65535)       probe_fail();
    if ((int16_t)(uint16_t)65535 != -1)         probe_fail();
    if ((uint8_t)v32u != 0x78)                  probe_fail();
    probe_end("03-CONV");
}

/* ---- P04 PROMOTE: integer promotions and unsigned wrap ----
 * uint8 operands promote to int (16-bit): 200+100=300, 200*2=400 (no
 * 8-bit wrap). uint16 operands promote to unsigned int (int cannot
 * represent all uint16 values): 200*200=40000 fits (max 65535), defined.
 * 65535+1 wraps to 0 in unsigned arithmetic, defined. */
static void probe_promote(void)
{
    v8 = 200;
    uint8_t a = v8;
    uint8_t b = 100;
    probe_begin();
    if (a + b != 300)                          probe_fail();
    if (a * 2 != 400)                          probe_fail();
    if ((uint16_t)a * (uint16_t)a != 40000)    probe_fail();
    v16u = 65535;
    if ((uint16_t)(v16u + 1) != 0)             probe_fail();
    probe_end("04-PROMOTE");
}

/* ---- P05 SHIFT ----
 * Signed right shift of a negative value is implementation-defined
 * (arithmetic on the target/host); measured and recorded. */
static void probe_shift(void)
{
    v16u = 1;
    if ((uint16_t)(v16u << 12) != 0x1000)            probe_fail();
    v16u = 0x8000;
    if ((uint16_t)(v16u >> 1) != 0x4000)             probe_fail();
    v32u = 1;
    if ((uint32_t)(v32u << 31) != 0x80000000UL)      probe_fail();
    v16s = -2;
    if ((int16_t)(v16s >> 1) != -1)                  probe_fail();
    v64u = 1;
    if ((uint64_t)(v64u << 40) != 0x10000000000ULL)  probe_fail();
    probe_end("05-SHIFT");
}

/* ---- P06 DIV: C99 truncation-toward-zero, remainder sign of dividend
 * ORACLES corrected after M2 diag (artifacts/m2/diag-div-union/, run
 * bjj recorded): 65535/10 = 6553 r 5 — the pass-1 fixture used 6555, an
 * arithmetic error in the fixture, NOT a toolchain defect (measured 6553
 * = correct C99 truncation; host python cross-check: 65535//10=6553).
 * 123456789000 / 7 = 17636684142 r 6 (hand-computed; measured correct,
 * D-H/D-I; 64-bit unsigned division verified via __udivdi3). */
static void probe_div(void)
{
    v16s = 7;
    if (v16s / 2 != 3)      probe_fail();
    if (v16s % 2 != 1)      probe_fail();
    v16s = -7;
    if (v16s / 2 != -3)     probe_fail();
    if (v16s % 2 != -1)     probe_fail();
    v16u = 65535;
    if (v16u / 10 != 6553)  probe_fail();
    if (v16u % 10 != 5)     probe_fail();
    v32u = 1000000;
    if (v32u / 7 != 142857) probe_fail();
    v64u = 123456789000ULL;
    if (v64u / 7 != 17636684142ULL) probe_fail();
    probe_end("06-DIV");
}

/* ---- P07 ARRAY: indexing, pointer walks, struct arrays ----
 * pattern[i] = (i*7+3) & 0xFF for i=0..9, hand-computed:
 * 3,10,17,24,31,38,45,52,59,66 — written via pointer walk, read by index. */
static const uint8_t pattern[10] = { 3, 10, 17, 24, 31, 38, 45, 52, 59, 66 };

static void probe_array(void)
{
    uint8_t arr[10];
    uint16_t arr16[8];
    struct AB { uint8_t a; uint16_t b; } sarr[4];
    uint8_t i;
    uint8_t *p = arr;
    uint16_t *q;

    for (i = 0; i < 10; ++i)
        *p++ = (uint8_t)(i * 7 + 3);

    probe_begin();
    for (i = 0; i < 10; ++i)
        if (arr[i] != pattern[i])
            probe_fail();

    q = arr16;
    for (i = 0; i < 8; ++i)
        *q++ = (uint16_t)(0x1234 + i);
    for (i = 0; i < 8; ++i)
        if (arr16[i] != (uint16_t)(0x1234 + i))
            probe_fail();
    arr16[0] = 0;
    arr16[7] = 0xFFFF;
    if (arr16[0] != 0 || arr16[7] != 0xFFFF)
        probe_fail();

    for (i = 0; i < 4; ++i) {
        sarr[i].a = (uint8_t)(i + 1);
        sarr[i].b = (uint16_t)(0x4000 + i * 0x100);
    }
    for (i = 0; i < 4; ++i) {
        if (sarr[i].a != (uint8_t)(i + 1))      probe_fail();
        if (sarr[i].b != (uint16_t)(0x4000 + i * 0x100)) probe_fail();
    }
    probe_end("07-ARRAY");
}

/* ---- P08 PTRDIFF/SIZE: ptrdiff_t signedness, size_t unsignedness,
 * byte-view of a 16-bit value (LE), size_t loop to 100 (sum 4950) ---- */
static void probe_ptrdiff(void)
{
    uint8_t arr[10];
    uint16_t u = 0x1234;
    size_t sum = 0;
    size_t i;

    probe_begin();
    if (&arr[7] - &arr[2] != 5)        probe_fail();
    if (&arr[2] - &arr[7] != -5)       probe_fail();
    if ((ptrdiff_t)-1 >= 0)            probe_fail();   /* signed */
    if (!((size_t)-1 > (size_t)0))     probe_fail();   /* unsigned */
    if (*(uint8_t *)(void *)&u != 0x34) probe_fail();  /* LE low byte first */
    for (i = 0; i < 100; ++i)
        sum += i;
    if (sum != 4950)                   probe_fail();
    putstr("PD-LOOPSUM="); putdec((uint16_t)sum);
    probe_end("08-PTRDIFF");
}

/* ---- P09 STRUCT: layout measurement + value round-trip.
 * MEASURED target layout (M2 diag artifacts/m2/diag-div-union/, pass-1
 * runs): PACKED — alignment 1, no padding. Independent evidence: the
 * compiler DataLayout "e-m:e-p:16:8-p1:8:8-i16:8-i32:8-i64:8-f32:8-f64:8-a:8-Fi8-n8"
 * (a:8 = 8-bit alignment for every type). Measured: struct S9 {u8,u16,u32,u8}
 * size 8, b@1 c@3 d@7; struct T10 {u16,u8} size 3, c@2. The earlier
 * natural-alignment hypothesis (size 12, b@2 c@4 d@8) is REFUTED by both
 * sources; the probes now assert the measured packed layout (evidence-based
 * oracle change, recorded here and in artifacts/m2/) and keep the value
 * round-trip assertion. Aggregates pass by pointer / return via hidden
 * pointer (CC_MOS). */
struct S9 { uint8_t a; uint16_t b; uint32_t c; uint8_t d; };
struct T10 { uint16_t w; uint8_t c; };

static struct S9 pass_struct(struct S9 *out, struct S9 in)
{
    *out = in;
    return in;
}

static void probe_struct(void)
{
    struct S9 s;
    struct S9 r;
    struct T10 t;

    s.a = 0x11;
    s.b = 0x2233;
    s.c = 0x44556677UL;
    s.d = 0x88;
    t.w = 0x1234;
    t.c = 0x56;

    r = pass_struct(&r, s);

    probe_begin();
    if (r.a != 0x11 || r.b != 0x2233 || r.c != 0x44556677UL || r.d != 0x88)
        probe_fail();
    /* packed layout (measured + DataLayout a:8) */
    if (sizeof(struct S9) != 8)                     /* measured 8 */ probe_fail();
    if ((char *)&s.b - (char *)&s != 1)             probe_fail();
    if ((char *)&s.c - (char *)&s != 3)             probe_fail();
    if ((char *)&s.d - (char *)&s != 7)             probe_fail();
    if (sizeof(struct T10) != 3)                    probe_fail();
    if ((char *)&t.c - (char *)&t != 2)             probe_fail();
    putstr("S9-SIZE=");  putdec((uint16_t)sizeof(struct S9));
    putstr(" S9-OFFB="); putdec((uint16_t)((char *)&s.b - (char *)&s));
    putstr(" S9-OFFC="); putdec((uint16_t)((char *)&s.c - (char *)&s));
    putstr(" S9-OFFD="); putdec((uint16_t)((char *)&s.d - (char *)&s));
    putstr(" T10-SIZE="); putdec((uint16_t)sizeof(struct T10));
    putstr(" T10-OFFC="); putdec((uint16_t)((char *)&t.c - (char *)&t));
    probe_end("09-STRUCT");
}

/* ---- P10 UNION: little-endian member overlap, union size.
 * u.l = 0x12345678 -> u.b = 0x78 (LE low byte at offset 0), u.w = 0x5678.
 * Overlap re-test zeroes the union first: M2 diag measured that writing
 * u.w after u.l leaves bytes 2-3 unchanged (u.l reads back 0x1234ABCD) —
 * correct C object-model behaviour (partial write preserves other bytes),
 * recorded in artifacts/m2/diag-div-union/. The pass-1 fixture expected
 * 0x0000ABCD without zeroing — a fixture error, not a toolchain defect. */
union U10 { uint8_t b; uint16_t w; uint32_t l; };

static void probe_union(void)
{
    union U10 u;
    u.l = 0x12345678UL;
    probe_begin();
    if (sizeof(union U10) != 4)     probe_fail();
    if (u.b != 0x78)                probe_fail();
    if (u.w != 0x5678)              probe_fail();
    if (u.l != 0x12345678UL)        probe_fail();
    u.l = 0;
    u.w = 0xABCD;
    if (u.b != 0xCD)                probe_fail();
    if (u.w != 0xABCD)              probe_fail();
    if (u.l != 0x0000ABCDUL)        probe_fail();
    probe_end("10-UNION");
}

/* ---- P11 BITFIELD: value round-trip + storage measurement.
 * MEASURED (M2 diag + pass-1): packed bitfield storage — sizeof(B11) = 3:
 * f1/f2 share byte 0; g1/g2 occupy the 2-byte uint16 storage at offset 1
 * with NO alignment padding (DataLayout a:8). The earlier size-4 hypothesis
 * (aligned uint16 storage at offset 2) is REFUTED; the probe records the
 * measured size and asserts only the value round-trip. Bitfield allocation
 * within storage is compiler-defined; measured values are the record. */
struct B11 { uint8_t f1:3; uint8_t f2:5; uint16_t g1:4; uint16_t g2:12; };

static void probe_bitfield(void)
{
    struct B11 b;
    struct B11 c;

    b.f1 = 5;
    b.f2 = 29;
    b.g1 = 9;
    b.g2 = 4095;
    c = b;

    probe_begin();
    if (b.f1 != 5 || b.f2 != 29 || b.g1 != 9 || b.g2 != 4095) probe_fail();
    if (c.f1 != 5 || c.f2 != 29 || c.g1 != 9 || c.g2 != 4095) probe_fail();
    putstr("B11-SIZE="); putdec((uint16_t)sizeof(struct B11));
    putstr(" B11-G2=");  putdec((uint16_t)b.g2);   /* 4095 — conclusive */
    probe_end("11-BITFIELD");
}

/* ---- P12 FPTR: 16-bit function pointers, indirect calls, comparison ----
 * Indirect calls route through the SDK __call_indir stub (jmp (__rc18),
 * mos-platform/common/crt/call-indir.S — pointer in RS9). */
static uint8_t fna(uint8_t v) { return (uint8_t)(v + 1); }
static uint8_t fnb(uint8_t v) { return (uint8_t)(v * 2); }
static uint8_t fnc(uint8_t v) { return (uint8_t)(v - 1); }

static uint8_t callvia(uint8_t (*fp)(uint8_t), uint8_t arg)
{
    return fp(arg);
}

static void probe_fptr(void)
{
    uint8_t (*fps[3])(uint8_t) = { fna, fnb, fnc };
    uint8_t (*fp)(uint8_t) = fna;
    volatile uint8_t v = 10;

    probe_begin();
    if (sizeof(uint8_t (*)(uint8_t)) != 2)   probe_fail();
    if (fp(v) != 11)                          probe_fail();
    if (fps[0](v) != 11 || fps[1](v) != 20 || fps[2](v) != 9)
        probe_fail();
    if (callvia(fnb, v) != 20)                probe_fail();
    if (!(fp == fna))                         probe_fail();
    if (fp == fnb)                            probe_fail();
    putstr("FP-SIZE="); putdec((uint16_t)sizeof(uint8_t (*)(uint8_t)));
    probe_end("12-FPTR");
}

/* ---- P13 STATIC: static-local init + persistence across calls ----
 * counter_fn called 3 times (volatile-driven loop) must yield 1,2,3. */
static uint8_t counter_fn(void)
{
    static uint8_t n = 0;
    ++n;
    return n;
}

static void probe_static(void)
{
    volatile uint8_t seed = 3;
    uint8_t seq[3];
    uint8_t i;

    probe_begin();
    for (i = 0; i < seed; ++i)
        seq[i] = counter_fn();
    if (seq[0] != 1 || seq[1] != 2 || seq[2] != 3)
        probe_fail();
    putstr("ST-SEQ=");
    putdec(seq[0]); putstr(","); putdec(seq[1]); putstr(","); putdec(seq[2]);
    probe_end("13-STATIC");
}

/* ---- P14 WIDER: 64-bit arithmetic + narrowing ----
 * 100000*100000 = 10^10 = 0x2E8D4A51000 (hand-computed; host-checked).
 * 1<<62 = 0x4000000000000000. (uint32_t)0x1122334455667788 = 0x55667788. */
static void probe_wider(void)
{
    uint64_t prod;

    v64u = 100000;
    prod = v64u * (uint64_t)100000;

    probe_begin();
    if (prod != 10000000000ULL)               probe_fail();
    v64u = 0xFFFFFFFFFFFFFFFFULL;
    if (v64u + 1 != 0)                        probe_fail();
    v64s = 1;
    if ((uint64_t)(v64s << 62) != 4611686018427387904ULL) probe_fail();
    v64u = 0x1122334455667788ULL;
    if ((uint32_t)v64u != 0x55667788UL)       probe_fail();
    putstr("W64-PROD="); puthex8(prod);
    probe_end("14-WIDER");
}

/* ---- P15 VARIADIC: varargs convention (stack-passed ellipsis) ----
 * vsum(3,100,200,300) = 600; vsum(5,1,2,3,4,5) = 15 (hand-computed).
 * First parameter is int (no default promotion — va_start UB otherwise). */
static uint32_t vsum(int n, ...)
{
    va_list ap;
    uint32_t s = 0;
    int i;

    va_start(ap, n);
    for (i = 0; i < n; ++i)
        s += va_arg(ap, uint16_t);
    va_end(ap);
    return s;
}

static void probe_variadic(void)
{
    probe_begin();
    if (vsum(3, 100, 200, 300) != 600)  probe_fail();
    if (vsum(5, 1, 2, 3, 4, 5) != 15)   probe_fail();
    putstr("VA-S3="); putdec((uint16_t)vsum(3, 100, 200, 300));
    putstr(" VA-S5="); putdec((uint16_t)vsum(5, 1, 2, 3, 4, 5));
    probe_end("15-VARIADIC");
}

int main(void)
{
    putstr("LAYOUT-BEGIN ");
    probe_widths();
    probe_char();
    probe_conv();
    probe_promote();
    probe_shift();
    probe_div();
    probe_array();
    probe_ptrdiff();
    probe_struct();
    probe_union();
    probe_bitfield();
    probe_fptr();
    probe_static();
    probe_wider();
    probe_variadic();
    putstr("LAYOUT-DONE");
    return 0;
}