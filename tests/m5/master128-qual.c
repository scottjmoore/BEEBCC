/* BeebCC M5-1 — master128 NMOS-subset qualification program (D8 / PLAN §8
 * notes 1). Flat Model-B-compatible code on the Master: runs under MOS 3.20
 * on BOTH emulators (beebjit -master + B-Em model_10/-m10; run-m5-1.sh).
 *
 * Qualification coverage here:
 *   - short-branch range: sb_backward/sb_forward (shortbranch-probe.S) place
 *     backward/forward branches at the exact -128/+127 NMOS boundaries.
 *   - NMOS fallback: fallback_sum() uses zero-store + decrement loop
 *     patterns a CMOS compiler would encode with CMOS-only instructions
 *     (stz / bra family); on this NMOS-subset target the backend must fall
 *     back to legal NMOS equivalents — run-m5-1.sh's allowlist scan proves
 *     no CMOS mnemonics in the linked image.
 * Token contract: exactly one line, "M5-1 QUAL OK" (pass) or
 * "M5-1 QUAL FAIL" (any check failed), via oswrch/osnewl.
 */
#include <stdint.h>
#include <bbc/mos.h>

/* .S probe (shortbranch-probe.S): boundary branches + B-Em marker. */
extern uint8_t sb_backward(void);
extern uint8_t sb_forward(void);
extern void qual_done(void);

static uint8_t buf[16];

/* NMOS fallback patterns: zero-store loop + decrement loop. Expected
 * result: sum of 1..16 = 136 (buf holds 16..1 after the second loop). */
static uint8_t fallback_sum(void)
{
    uint8_t i;
    uint8_t s = 0;
    for (i = 0; i < 16; ++i)
        buf[i] = 0;              /* zero-store pattern (CMOS: stz family) */
    for (i = 16; i > 0; --i) {   /* decrement pattern (CMOS: bra family) */
        buf[i - 1] = i;
        s = (uint8_t)(s + buf[i - 1]);
    }
    return s;
}

int main(void)
{
    static const char ok[]  = "M5-1 QUAL OK";
    static const char bad[] = "M5-1 QUAL FAIL";
    const char *m;
    uint8_t s = fallback_sum();
    uint8_t b1 = sb_backward();
    uint8_t b2 = sb_forward();

    m = (s == 136 && b1 == 0 && b2 == 0) ? ok : bad;

    for (uint8_t i = 0; m[i] != '\0'; ++i)
        oswrch((uint8_t)m[i]);
    osnewl();

    qual_done();   /* B-Em marker: every output token already emitted */
    return 0;
}