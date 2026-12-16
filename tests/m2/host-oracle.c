/* BeebCC M2 — host-oracle cross-check (tests/m2/host-oracle.c).
 *
 * Computes the oracle values used by tests/m2/layout.c with explicit
 * fixed-width types and C99 semantics, compiled with HOST gcc and run on
 * the host. Valid subset: every expression whose value is target-model-
 * independent (fixed-width arithmetic, C99 division/remainder rules,
 * shift values, conversion round-trips, hand-computed sums).
 * INVALID subset (NOT checked here, recorded separately): sizeof(int/long/
 * size_t) — host is LP64; plain-char signedness — host is signed; struct/
 * bitfield layout — host alignment differs; the (int16_t)(uint16_t)65535
 * and negative-shift cases are implementation-defined (layout.c records
 * the measured target values either way).
 *
 * Run: gcc -O2 -Wall -Wextra -o host-oracle host-oracle.c && ./host-oracle
 * Evidence: artifacts/m2/host-oracle/.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdarg.h>

/* NOTE (M2 fix): the host reads ellipsis arguments with va_arg(ap, int),
 * NOT va_arg(ap, uint16_t) — host gcc warns that uint16_t through '...' is
 * UB (default argument promotion makes the passed object an int) and the
 * pass-1 host binary crashed with SIGILL. The TARGET path (layout.c P15)
 * uses uint16_t and is measured on-target (the bjj-layout run dirs, m1check).
 * Values below are identical for the small positive test arguments. */
static uint32_t vsum(int n, ...)
{
    va_list ap;
    uint32_t s = 0;
    int i;
    va_start(ap, n);
    for (i = 0; i < n; ++i)
        s += (uint32_t)va_arg(ap, int);
    va_end(ap);
    return s;
}

int main(void)
{
    /* P04 promotions (fixed-width operands only) */
    uint8_t a = 200, b = 100;
    printf("P04 a+b=%u a*2=%u u16mul=%u wrap=%u\n",
           (unsigned)(a + b), (unsigned)(a * 2),
           (unsigned)(uint16_t)a * (uint16_t)a,
           (unsigned)(uint16_t)((uint16_t)65535 + 1));

    /* P05 shifts */
    printf("P05 s1=%x s2=%x s3=%08x s5=%016llx\n",
           (unsigned)(uint16_t)((uint16_t)1 << 12),
           (unsigned)(uint16_t)((uint16_t)0x8000 >> 1),
           (unsigned)(uint32_t)((uint32_t)1 << 31),
           (unsigned long long)((uint64_t)1 << 40));
    /* implementation-defined: arithmetic shift of -2 (host x86 = -1) */
    printf("P05 sr-impl=%d\n", (int)(int16_t)((int16_t)-2 >> 1));

    /* P06 division (C99 rules) */
    printf("P06 7/2=%d 7%%2=%d -7/2=%d -7%%2=%d u16=%u/%u u32=%u u64=%llu\n",
           7 / 2, 7 % 2, -7 / 2, -7 % 2,
           (unsigned)(65535 / 10), (unsigned)(65535 % 10),
           (unsigned)(1000000 / 7),
           (unsigned long long)(123456789000ULL / 7));

    /* P07 pattern */
    printf("P07 pattern=");
    for (int i = 0; i < 10; ++i)
        printf("%u,", (unsigned)((i * 7 + 3) & 0xFF));
    printf(" structarr-b0=%04x b3=%04x\n",
           (unsigned)(uint16_t)(0x4000 + 0 * 0x100),
           (unsigned)(uint16_t)(0x4000 + 3 * 0x100));

    /* P08 loop sum */
    unsigned long sum = 0;
    for (unsigned long i = 0; i < 100; ++i)
        sum += i;
    printf("P08 loopsum=%lu\n", sum);

    /* P03 conversions */
    printf("P03 c1=%u c2=%d c3=%u c5=%02x\n",
           (unsigned)(uint8_t)(int8_t)(-1),
           (int)(int8_t)(uint8_t)255,
           (unsigned)(uint16_t)(int16_t)(-1),
           (unsigned)((uint8_t)0x12345678));
    /* implementation-defined: (int16_t)(uint16_t)65535 (host = -1) */
    printf("P03 c4-impl=%d\n", (int)(int16_t)(uint16_t)65535);

    /* P14 wider */
    printf("P14 prod=%llu wrap=%llu sh62=%016llx narrow=%08x\n",
           (unsigned long long)(100000ULL * 100000ULL),
           (unsigned long long)(0xFFFFFFFFFFFFFFFFULL + 1),
           (unsigned long long)((uint64_t)1 << 62),
           (unsigned)((uint32_t)0x1122334455667788ULL));

    /* P15 varargs */
    printf("P15 vsum3=%u vsum5=%u\n",
           (unsigned)vsum(3, 100, 200, 300),
           (unsigned)vsum(5, 1, 2, 3, 4, 5));

    /* P10 union LE layout (host LE — same expectation as target) */
    union { uint8_t b; uint16_t w; uint32_t l; } u;
    u.l = 0x12345678;
    printf("P10 b=%02x w=%04x\n", (unsigned)u.b, (unsigned)u.w);
    return 0;
}