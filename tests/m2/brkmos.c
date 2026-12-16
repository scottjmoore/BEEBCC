/* BeebCC M2 — MOS BRK, unarmed (P2-4).
 *
 * Expectation (measured map, cited): a bare BRK with the DEFAULT handler
 * (BRKV=&B402; the platform installs NO handler) -> "Bad program"
 * termination — the MOS error path never returns; the post-BRK tokens
 * (BM-AFTER/BM-DONE) are ABSENT from the capture (the absence is the
 * evidence, IMPL#5b/5c convention). The machine survives in the command
 * loop (beebjit exits 0 at the cycle cap; the osf6 tail shows '>' after
 * 'Bad program').
 *
 * &B402 attribution: OPTIONAL per design decision 3 — SKIPPED
 * (skip-sanctioned); this fixture records the observed behavior only.
 * Entry state is recorded (IFLAG + BRKV) so the run proves NO handler was
 * installed at entry (BRKV=02B4 expected on a fresh boot; the measured
 * default).
 *
 * Stream (death expected at brk_bare()):
 *   BM-BEGIN IFLAG=XX BRKV=XXXX BM-FIRE [BM-AFTER BM-DONE — absent]
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Established probes (tests/m2/files-probes.S) + new (tests/m2/exitbrk-probes.S). */
uint8_t brk_iflag(void);
void brk_cli(void);
void brk_bare(void);

static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static void puthex2(uint8_t v)
{
    uint8_t nib;
    nib = (uint8_t)((v >> 4) & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    nib = (uint8_t)(v & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
}

static void puthex4(uint16_t v)
{
    uint8_t i;
    for (i = 0; i < 4; ++i) {
        uint8_t nib = (uint8_t)((v >> (12 - 4 * i)) & 0x0F);
        oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    }
}

int main(void)
{
    uint8_t iflag0;
    uint16_t brkv0;
    uint8_t *const brkv = (uint8_t *)0x0202;

    iflag0 = brk_iflag();
    brkv0 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);
    putstr("BM-BEGIN IFLAG=");
    puthex2(iflag0);
    putstr(" BRKV=");
    puthex4(brkv0);
    if ((iflag0 & 0x04) != 0)
        brk_cli();                    /* arm gate: BRK traps only when I=0 */
    putstr(" BM-FIRE");
    brk_bare();                       /* bare BRK, default handler — death expected */
    putstr(" BM-AFTER");              /* ABSENT = the MOS error path never returns */
    putstr(" BM-DONE");
    return 0;
}