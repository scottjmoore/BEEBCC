/* BeebCC M2 — wider-arithmetic fixture (P6, PLAN §7 "Optional facilities:
 * ... wider arithmetic" + §9 "Wider arithmetic" row: boundary vectors,
 * seeded random cases, independently computed fixed-width answers).
 *
 * WHAT IS MEASURED: 64-bit add/sub/mul/div (signed + unsigned) on target.
 * The availability audit (runner section I) records the pulled helpers
 * (__muldi3 / __divdi3 / __udivdi3 — measured cost driver); this fixture
 * tests the RESULTS.
 *
 * Defined-behaviour discipline (PLAN §9: avoid undefined signed overflow,
 * invalid shifts, host-width assumptions):
 *   - signed add/sub operands restricted to a ±2^38 window (sums/differences
 *     cannot overflow 64-bit);
 *   - signed mul operands restricted to a ±2^20 window (products < 2^42);
 *   - signed div: divisor forced odd and non-zero; the INT64_MIN/-1 pair
 *     (overflow) is NEVER generated;
 *   - unsigned wraps are DEFINED (two's-complement wrap) and are tested
 *     as wraps.
 *
 * TWO INDEPENDENT ORACLES:
 *   1. Boundary vectors carry FIXTURE-EMBEDDED expected hex strings
 *      (hand-computed on the host; recorded in the runner summary).
 *   2. Seeded-random cases emit operands + result as tokens
 *      "Wnn a=<16hex> b=<16hex> r=<16hex>"; the runner's HOST oracle
 *      (Python, native 64-bit) recomputes the answers independently and
 *      compares (C division truncates toward zero — the oracle implements
 *      truncation, not Python floor division).
 *
 * PRNG: xorshift32, FIXED SEED 0xDEADBEEF; 64-bit values = two draws.
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   <<<RTWIDE-BEGIN>>> WVEC-OK|FAIL[d=HHHH] <random-case tokens...>
 *   WORA-DONE <<<RTWIDE-END>>>
 */
#include <stdint.h>
#include <stddef.h>
#include <bbc/mos.h>

static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static void puthex2(uint8_t v)
{
    static const char hx[] = "0123456789ABCDEF";
    oswrch((uint8_t)hx[v >> 4]);
    oswrch((uint8_t)hx[v & 0x0F]);
}

/* 64-bit as 16 uppercase hex chars — ONE char per nibble */
static void puthex16(uint64_t v)
{
    int i;
    static const char hx[] = "0123456789ABCDEF";
    for (i = 15; i >= 0; --i)
        oswrch((uint8_t)hx[(v >> (4 * i)) & 0xF]);
}

/* xorshift32, fixed seed (§9 seed field = in-source seed) */
static uint32_t prs = 0xDEADBEEFu;
static uint32_t rnd32(void)
{
    prs ^= prs << 13;
    prs ^= prs >> 17;
    prs ^= prs << 5;
    return prs;
}
static uint64_t rnd64(void)
{
    return ((uint64_t)rnd32() << 32) | (uint64_t)rnd32();
}

/* Signed window [-2^38, 2^38) with DEFINED ops only: 38-bit magnitude
 * converts EXACTLY to int64 (m < 2^38 < INT64_MAX), explicit sign flip.
 * (An earlier (rnd64() >> 25) - 2^39 form always yielded negatives and
 * relied on implementation-defined conversions — replaced.) */
static int64_t win38(void)
{
    uint64_t m = rnd64() & 0x3FFFFFFFFFULL;   /* 38 bits (2^38 - 1 mask) */
    int64_t v = (int64_t)m;                   /* exact, defined */
    if (rnd64() & 1u)
        v = -v;                               /* defined */
    return v;
}

static uint16_t digest;
static uint8_t vec_fail;

static void vbad(uint64_t a, uint64_t b)
{
    vec_fail = 1;
    digest ^= (uint16_t)a ^ (uint16_t)(b >> 32);
}

/* compare a computed 64-bit result against an embedded expected hex string
 * (16 chars, uppercase); returns 1 on match */
static int hexmatch(uint64_t got, const char *want)
{
    int i;
    static const char hx[] = "0123456789ABCDEF";
    for (i = 0; i < 16; ++i) {
        uint64_t nib = (got >> (4 * (15 - i))) & 0xF;
        if ((char)hx[nib] != want[i])
            return 0;
    }
    return 1;
}

int main(void)
{
    uint8_t i;
    putstr("<<<RTWIDE-BEGIN>>> ");

    /* ---- boundary vectors (fixture-embedded expected, host-computed) ---- */
    {
        /* INT64_MAX by construction (2^63-1): exact conversion, no digit-
         * counting hazard in hex literals. INT64_MIN = -MAX-1 (defined). */
        const int64_t MAX = (int64_t)((uint64_t)~0ULL >> 1);
        const int64_t MIN = (-MAX - 1);
        /* signed add/sub — windows that cannot overflow */
        if (!hexmatch((uint64_t)(0 + 0), "0000000000000000")) vbad(0, 0);
        if (!hexmatch((uint64_t)(MAX + 0), "7FFFFFFFFFFFFFFF")) vbad(MAX, 0);
        if (!hexmatch((uint64_t)(MAX + -1), "7FFFFFFFFFFFFFFE")) vbad(MAX, -1);
        if (!hexmatch((uint64_t)(MIN + 1), "8000000000000001")) vbad(MIN, 1);
        if (!hexmatch((uint64_t)(MIN - -1), "8000000000000001")) vbad(MIN, -1);
        if (!hexmatch((uint64_t)(1 + 1), "0000000000000002")) vbad(1, 2);
        if (!hexmatch((uint64_t)(-1 - 1), "FFFFFFFFFFFFFFFE")) vbad(-1, -2);
        /* signed mul — windows that cannot overflow. The shifts are int64
         * (int is 16-bit on this target; 1 << 20 in int would be UB). */
        if (!hexmatch((uint64_t)(MAX * 1), "7FFFFFFFFFFFFFFF")) vbad(MAX, 1);
        if (!hexmatch((uint64_t)(((int64_t)1 << 20) * ((int64_t)1 << 20)), "0000010000000000")) vbad(1, 1);
        if (!hexmatch((uint64_t)((-((int64_t)1 << 20)) * ((int64_t)1 << 20)), "FFFFFF0000000000")) vbad(-1, 1);
        /* signed div — truncation toward zero; MIN/-1 pair excluded */
        if (!hexmatch((uint64_t)(MAX / 1), "7FFFFFFFFFFFFFFF")) vbad(MAX, 1);
        if (!hexmatch((uint64_t)(MAX / -1), "8000000000000001")) vbad(MAX, -1);
        if (!hexmatch((uint64_t)(MIN / 1), "8000000000000000")) vbad(MIN, 1);
        if (!hexmatch((uint64_t)(MIN / 2), "C000000000000000")) vbad(MIN, 2);
        if (!hexmatch((uint64_t)((-7) / 2), "FFFFFFFFFFFFFFFD")) vbad(-7, 2);
        if (!hexmatch((uint64_t)(7 / -2), "FFFFFFFFFFFFFFFD")) vbad(7, -2);
        /* unsigned — defined wraps */
        if (!hexmatch((uint64_t)((uint64_t)-1 + 1), "0000000000000000")) vbad(0, 0);
        if (!hexmatch((uint64_t)((uint64_t)-1 * 2), "FFFFFFFFFFFFFFFE")) vbad(0, 0);
        if (!hexmatch((uint64_t)((uint64_t)-1 / 2), "7FFFFFFFFFFFFFFF")) vbad(0, 0);
        if (!hexmatch((uint64_t)((uint64_t)-1 / 3), "5555555555555555")) vbad(0, 0);
    }
    if (!vec_fail)
        putstr("WVEC-OK ");
    else {
        putstr("WVEC-FAIL d=");
        puthex2((uint8_t)(digest >> 8));
        puthex2((uint8_t)digest);
        putstr(" ");
    }

    /* ---- seeded-random cases: emit operands + result for the host oracle ----
     * Windows (defined behaviour only):
     *   signed add/sub: operands in [-2^39, 2^39)  -> sum/diff cannot overflow
     *   signed mul:     operands in [-2^20, 2^20)  -> product < 2^42
     *   signed div:     divisor odd, |b| < 2^20, b > 0 always (MIN/-1 impossible)
     *   unsigned:       any 64-bit; wraps are defined
     * The (int64_t)1 << N shifts are int64-domain (int is 16-bit here). */
    for (i = 0; i < 24; ++i) {
        uint64_t a, b, r;
        const char *op;
        switch (i % 6) {
        case 0:   /* signed add: win38 operands -> sum cannot overflow */
            a = (uint64_t)win38();
            b = (uint64_t)win38();
            r = (uint64_t)((int64_t)a + (int64_t)b);
            op = "add";
            break;
        case 1:   /* signed sub: win38 operands -> difference cannot overflow */
            a = (uint64_t)win38();
            b = (uint64_t)win38();
            r = (uint64_t)((int64_t)a - (int64_t)b);
            op = "sub";
            break;
        case 2:   /* signed mul: ±2^20 window -> product < 2^42 */
            a = (uint64_t)((int64_t)(rnd32() & 0x1FFFFFU) - ((int64_t)1 << 20));
            b = (uint64_t)((int64_t)(rnd32() & 0x1FFFFFU) - ((int64_t)1 << 20));
            r = (uint64_t)((int64_t)a * (int64_t)b);
            op = "mul";
            break;
        case 3:   /* signed div: win38 dividend, odd POSITIVE divisor < 2^20
                   * (INT64_MIN/-1 overflow pair impossible) */
            a = (uint64_t)win38();
            b = (uint64_t)(int64_t)((rnd32() & 0xFFFFFU) | 1u);
            r = (uint64_t)((int64_t)a / (int64_t)b);
            op = "div";
            break;
        case 4:   /* unsigned add (defined wrap) */
            a = rnd64();
            b = rnd64();
            r = a + b;
            op = "uadd";
            break;
        default:  /* unsigned mul + div (divisor forced odd => non-zero).
                   * Selector (i/6)&1 alternates udiv/umul across the four
                   * i%6==5 cases (i/6 is 0,1,2,3 — i itself is always odd
                   * there, so i%2 would NEVER select udiv). */
            a = rnd64();
            b = rnd64() | 1ULL;
            r = ((i / 6) & 1) ? (a * b) : (a / b);
            op = ((i / 6) & 1) ? "umul" : "udiv";
            break;
        }
        /* token: "Wnn a=<16hex> b=<16hex> r=<16hex> op=<op>" */
        putstr("W");
        puthex2(i);
        putstr(" a=");
        puthex16(a);
        putstr(" b=");
        puthex16(b);
        putstr(" r=");
        puthex16(r);
        putstr(" op=");
        putstr(op);
        putstr(" ");
    }

    putstr("WORA-DONE <<<RTWIDE-END>>>");
    return 0;
}