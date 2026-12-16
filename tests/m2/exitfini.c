/* BeebCC M2 — cleanup-convention fixture (P1-3, `_fini`/restore obligation).
 *
 * Convention (design decision 1): a caller that CLAIMS vectors/workspace
 * must RESTORE them (BRKV + I state) BEFORE the RTS of the exit path.
 * The platform claims NOTHING (settled — no platform edit needed; the
 * convention is fixture-observable, which the design prefers). This
 * fixture claims BRKV (installs the candidate handler) + I (CLI gate),
 * exercises an armed phase, then restores + VERIFIES before returning.
 *
 * Armed phase: the empty-name OSFIND probe (brk_osfind_name(64) with a
 * CR-only name) — the 5c syn1rep measured 4/5 BRK+rescue (deterministic
 * rate data, cited; the hit count here is recorded, not asserted).
 *
 * Restore verification: read BRKV back (must equal the entry value —
 * measured default &B402 on a fresh boot) and re-read IFLAG (bit 2 must
 * match entry). FINI-OK/FINI-BAD is the verdict token; FINI-DONE + clean
 * return 0 follows either way (the runner asserts FINI-OK specifically).
 *
 * Stream:
 *   FINI-BEGIN IFLAG=XX BRKV=XXXX FINI-HIT=N FINI-REST BRKV=XXXX
 *   [FINI-OK|FINI-BAD] FINI-DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Established probes/data (tests/m2/files-probes.S — linked in, unchanged). */
uint8_t brk_iflag(void);
void brk_cli(void);
void brk_sei(void);
void brk_handler(void);
uint8_t brk_osfind_name(uint8_t op);
extern uint8_t brk_armed;
extern uint8_t brk_hit;
extern uint16_t brk_syn_name;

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

static const char name_empty[] = "\r";   /* CR-only: the 5c empty-name BRK candidate */

int main(void)
{
    uint8_t iflag0;
    uint8_t iflag1;
    uint8_t hit_pre;
    uint8_t hit_post;
    uint8_t h;
    uint8_t ok;
    uint16_t brkv0;
    uint16_t brkv1;
    uint16_t haddr;
    uint8_t *const brkv = (uint8_t *)0x0202;   /* BRKV vector (RAM) */

    iflag0 = brk_iflag();
    brkv0 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);

    putstr("FINI-BEGIN IFLAG=");
    puthex2(iflag0);
    putstr(" BRKV=");
    puthex4(brkv0);

    /* CLAIM: install the candidate handler + arm (BRK traps only when
     * I=0; entry measured I=0, gate kept for correctness either way). */
    haddr = (uint16_t)brk_handler;
    brkv[0] = (uint8_t)(haddr & 0xFF);
    brkv[1] = (uint8_t)(haddr >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_cli();

    /* EXERCISE: armed empty-name probe (hit count recorded, not asserted —
     * 5c measured the 4/5 rate on 5 runs; this is one run). */
    hit_pre = brk_hit;
    brk_syn_name = (uint16_t)name_empty;
    brk_armed = 1;
    h = brk_osfind_name(64);
    brk_armed = 0;
    hit_post = brk_hit;
    putstr(" FINI-HIT=");
    puthex2((uint8_t)(hit_post - hit_pre));

    /* RESTORE BEFORE RTS: BRKV + I state — ABSOLUTE restore to the entry
     * values. The armed handler's rescue protocol does SEI (mos.h
     * ERROR-PATH CONTRACT: "SEI; count; TXS; JMP") — that SEI is itself
     * a claim on the I state. RUN-1 FINDING (bjj-efi-O0, summary-1):
     * FINI-HIT=01 + entry I=0 + a CONDITIONAL (entry-gated) restore left
     * I=1 -> FINI-BAD — the fixture caught the defect: the restore must
     * undo the handler's SEI unconditionally (CLI when entry I=0). */
    brkv[0] = (uint8_t)(brkv0 & 0xFF);
    brkv[1] = (uint8_t)(brkv0 >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_sei();
    else
        brk_cli();          /* absolute restore: entry I=0 -> restore I=0 */

    /* VERIFY: both claims actually reverted. */
    brkv1 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);
    iflag1 = brk_iflag();
    ok = (brkv1 == brkv0) && ((iflag1 & 0x04) == (iflag0 & 0x04));
    putstr(" FINI-REST BRKV=");
    puthex4(brkv1);
    putstr(ok ? " FINI-OK" : " FINI-BAD");
    putstr(" FINI-DONE");
    return 0;
}