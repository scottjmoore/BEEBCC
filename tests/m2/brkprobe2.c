/* BeebCC M2 — BRK error-path probe P2 (IMPL#5b deliverable 1c): the
 * candidate-handler variant. Same decisive call as brkprobe.c (P1:
 * OSFILE A=5 catalogue read of "NOFILE"), but a candidate BRK handler
 * is installed and BRK is made trapable, measuring:
 *   (a) whether the DFS error path executes a BRK at all;
 *   (b) whether a naive longjmp-style handler can RESCUE control back
 *       into the program (the IMPL#5c OSFILE-binding design input:
 *       handler feasibility vs. "the error path owns the machine").
 *
 * Mechanism (tests/m2/files-probes.S):
 *   - brk_handler installed at BRKV (&0202/&0203); the default vector
 *     value is recorded first and restored afterwards.
 *   - BRK traps only when I=0: the entry I-flag is measured (php/pla);
 *     if it was 1, CLI is executed around the armed call and SEI
 *     restores the entry state afterwards. (Harness note: beebjit
 *     generates no unrelated interrupt sources in this configuration,
 *     so clearing I only exposes the fixture's own BRK.)
 *   - brk_armed=1 around the call only; brk_hit counts handler
 *     takes. On a take, the handler restores SP to the probe-entry
 *     value and JMPs (brk_resume_addr) — the probe's post-call point —
 *     so the probe's RTS returns to main with the stack balanced.
 *     A/X/Y are NOT preserved on rescue (documented; never inspected).
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   BRKP2-BEGIN IFLAG=XX BRKV=XXXX HIT0=XX
 *   [if control returned:] HIT=XX BRKP2-RET BRKP2-DONE
 * Verdict (runner-side):
 *   RET present + HIT=01 -> BRK path CONFIRMED and rescue FEASIBLE
 *       (the error path executes a BRK; a handler can resume the
 *       program — 5c may design an OSFILE error contract on it).
 *   RET present + HIT=00 -> DFS returned WITHOUT any BRK (the error
 *       is reportable by plain return after all).
 *   RET absent -> NOT-RESCUED: the fatal path is not a trapable BRK
 *       (or the handler failed) — consistent with P1's NAUG §8.13
 *       TXS+JMP-reset story; an OSFILE binding cannot rely on return.
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Fixture-local probes — tests/m2/files-probes.S (separate TU). */
uint8_t brk_iflag(void);
uint8_t brk_osfile5(void);
void brk_cli(void);
void brk_sei(void);
void brk_handler(void);
extern uint8_t brk_armed;
extern uint8_t brk_hit;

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
    uint16_t brkv0;
    uint16_t haddr;
    uint8_t *const brkv = (uint8_t *)0x0202;   /* BRKV vector (RAM) */

    iflag0 = brk_iflag();
    brkv0 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);
    haddr = (uint16_t)brk_handler;

    putstr("BRKP2-BEGIN IFLAG=");
    puthex2(iflag0);
    putstr(" BRKV=");
    puthex4(brkv0);
    putstr(" HIT0=");
    puthex2(brk_hit);

    /* Install the candidate handler + make BRK trapable. */
    brkv[0] = (uint8_t)(haddr & 0xFF);
    brkv[1] = (uint8_t)(haddr >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_cli();              /* entry I=1: clear so a BRK can trap */

    brk_armed = 1;
    brk_osfile5();              /* THE decisive call; result discarded:
                                 * on rescue, A is handler residue. */
    brk_armed = 0;

    /* Restore BRKV + I state (best effort — reached only if control
     * returned, i.e. the handler rescued or DFS returned plainly). */
    brkv[0] = (uint8_t)(brkv0 & 0xFF);
    brkv[1] = (uint8_t)(brkv0 >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_sei();

    putstr(" HIT=");
    puthex2(brk_hit);
    putstr(" BRKP2-RET");
    putstr(" BRKP2-DONE");
    return 0;
}