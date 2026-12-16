/* BeebCC M2 — BRK error-path probe P1 (IMPL#5b deliverable 1, the
 * headline): NO handler installed. Measures what actually happens when
 * a DFS file error fires from inside a running program.
 *
 * The call: brk_osfile5() (tests/m2/files-probes.S) — OSFILE A=5 (read
 * catalogue) against "NOFILE" (absent from the fixture disc). NAUG
 * §16.3.3 / mos-bindings.md D6: on DFS an OSFILE call for a missing
 * file "never returns values of 0 or 2; instead a 'File not found'
 * error is returned" — the mechanism (BRK? message? which vector?) is
 * undocumented; DFS's error helpers reportedly do not return cleanly
 * (NAUG §8.13: TXS + JMP reset), which would mean the error path does
 * NOT resume the program. This fixture measures the dynamic truth.
 *
 * EVIDENCE STRUCTURE (per the IMPL#5b brief): if the error path
 * terminates/resets the machine, the post-call tokens (OSF5 a=,
 * BRKP-ARET, BRKP-DONE) are ABSENT from the capture while the DFS
 * message ("File not found" — present in DFS-0.9.rom @ 0x142a and in
 * os12.rom @ 0x3676) may be visible; the runner derives the verdict
 * from token presence + message grep. A reset is NOT a crash: beebjit
 * keeps emulating to the cycle budget and exits 0.
 *
 * Also measured: the entry I-flag state (php/pla) — BRK traps only
 * when I=0, which frames P2's handler variant — and the default BRKV
 * value (&0202/&0203, the MOS-supplied handler address).
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   BRKP-BEGIN IFLAG=XX BRKV=XXXX
 *   [if OSFILE returned:]  OSF5 a=XX BRKP-ARET
 *   [if control returned:] BRKP-DONE
 * Verdict (runner-side): ARET+DONE present -> RESUMED-PLAIN (record
 * the a= value; a=00/02 would contradict NAUG:11680 outright);
 * ARET/DONE absent -> TERMINATED (message grep distinguishes
 * message-printed vs silent).
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Fixture-local probes — tests/m2/files-probes.S (separate TU). */
uint8_t brk_iflag(void);
uint8_t brk_osfile5(void);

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

    putstr("BRKP-BEGIN IFLAG=");
    puthex2(iflag0);
    putstr(" BRKV=");
    puthex4(brkv0);

    /* THE decisive call: OSFILE A=5 catalogue read of a missing file.
     * If the DFS error path does not return, nothing below executes
     * and the capture ends here (plus whatever message the error path
     * printed). r is only meaningful on the returned path. */
    r = brk_osfile5();

    putstr(" OSF5 a=");
    puthex2(r);
    putstr(" BRKP-ARET");
    putstr(" BRKP-DONE");
    return 0;
}