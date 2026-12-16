/* BeebCC M2 — BRK error-path probe P3 (IMPL#5b deliverable 1): the
 * LOAD variant. P1/P2 measured OSFILE A=5 (read catalogue) on a missing
 * name; the IMPL#5b brief asks for a "load/open op on a MISSING
 * filename" — this fixture measures A=255 (load named file), the
 * operation real programs hit, with the same no-handler structure as
 * P1. The "open" half of the brief's phrasing is covered by the osfind
 * fixture's MISS phase (OSFIND 64 on a missing name — documented A=0).
 *
 * Call: brk_osfile255() (files-probes.S) — OSFILE A=255 against the
 * same control block ("NOFILE", absent). If the load path takes the
 * fatal DFS error route (NAUG §8.13 story), the post-call tokens are
 * ABSENT and the capture's message line is the evidence; if it returns
 * like A=5 did in run 1, the a= value is recorded (00/02 would
 * contradict NAUG:11680-11681 outright).
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   BRK3-BEGIN IFLAG=XX BRKV=XXXX
 *   [if OSFILE returned:]  OSF255 a=XX BRK3-ARET
 *   [if control returned:] BRK3-DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Fixture-local probes — tests/m2/files-probes.S (separate TU). */
uint8_t brk_iflag(void);
uint8_t brk_osfile255(void);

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
    uint8_t nib;
    nib = (uint8_t)((v >> 12) & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    nib = (uint8_t)((v >> 8) & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    nib = (uint8_t)((v >> 4) & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    nib = (uint8_t)(v & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
}

int main(void)
{
    uint8_t iflag0;
    uint8_t r;
    uint16_t brkv0;
    uint8_t *const brkv = (uint8_t *)0x0202;   /* BRKV vector (RAM) */

    iflag0 = brk_iflag();
    brkv0 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);

    putstr("BRK3-BEGIN IFLAG=");
    puthex2(iflag0);
    putstr(" BRKV=");
    puthex4(brkv0);

    /* THE decisive call: OSFILE A=255 (load) of a missing file. */
    r = brk_osfile255();

    putstr(" OSF255 a=");
    puthex2(r);
    putstr(" BRK3-ARET");
    putstr(" BRK3-DONE");
    return 0;
}