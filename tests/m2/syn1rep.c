/* BeebCC M2 — SYN1 rate fixture (IMPL#5c deliverable 4).
 *
 * WHY THIS FIXTURE EXISTS: 5b's SYN1 measurement (empty-name OSFIND,
 * bad-syntax BRK candidate NAUG:11278-11281) was NAME-POINTER-
 * CONTAMINATED — IMPL#5c finding: brk_osfind_syntax (files-probes.S,
 * committed 2f60ab6) loads X/Y from brk_syn_name and then calls
 * `jsr osfind`, but the osfind WRAPPER overwrites X/Y from
 * __rc2/__rc3 (measured pointer rule), so the probe's name setup is
 * DEAD and OSFIND received a stale __rc2/__rc3-derived pointer. The
 * observed run-to-run instability (bjj-osfind-O0-2: "SYN1 h=01
 * SYN1-BRK" vs bjj-osfind-O0-3: "SYN1 h=11" plain) is consistent
 * with an unpredictable name pointer, not with DFS nondeterminism.
 * 5b's committed probe/fixture are LEFT UNTOUCHED (QA#7 audits them
 * concurrently; the director owns the fix decision) — this fixture
 * uses the CORRECTED raw-entry probe brk_osfind_name (files-probes.S,
 * IMPL#5c addition: jsr $FFCE direct, X/Y from brk_syn_name, no
 * wrapper, no clobber) and repeats the empty-name open 5 times in
 * ONE run to establish the rate.
 *
 * RESCUE SEMANTICS (documented, files-probes.S item 4): after a
 * fired+armed BRK the handler longjmps with SP at probe entry;
 * A/X/Y are NOT preserved — the post-call h value is UNRELIABLE
 * after a rescue. Only two things are measured per iteration:
 *   - BRK flag (brk_hit delta — the hit counter IS preserved), and
 *   - plain-return vs BRK (the rate).
 * h values are emitted for the record but must not be interpreted
 * on BRK iterations.
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   S1R-BEGIN IFLAG=XX T01 h=XX[ BRK] T02 h=XX[ BRK] ... T05 h=XX[ BRK]
 *   S1R-DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Fixture-local probes — tests/m2/files-probes.S (separate TU). */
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

int main(void)
{
    uint8_t iflag0;
    uint8_t i;
    uint8_t h;
    uint8_t hit_pre;
    uint8_t hit_post;
    uint16_t brkv0;
    uint16_t haddr;
    uint8_t *const brkv = (uint8_t *)0x0202;   /* BRKV vector (RAM) */

    static const char syn_empty[] = "\r";      /* the SYN1 candidate */

    iflag0 = brk_iflag();
    brkv0 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);

    putstr("S1R-BEGIN IFLAG=");
    puthex2(iflag0);

    /* Install the candidate handler + make BRK trapable (BRK traps
     * only when I=0). 5b measured entry IFLAG=30 (I=0) on this
     * stack; the gate keeps the fixture correct either way. */
    haddr = (uint16_t)brk_handler;
    brkv[0] = (uint8_t)(haddr & 0xFF);
    brkv[1] = (uint8_t)(haddr >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_cli();

    /* 5 iterations of the empty-name open, each independently armed.
     * A rescue may leave DFS state dirty — that is part of the rate
     * data (repeated attempts in one run), recorded as measured. */
    for (i = 1; i <= 5; ++i) {
        hit_pre = brk_hit;
        brk_syn_name = (uint16_t)syn_empty;
        brk_armed = 1;
        h = brk_osfind_name(64);
        brk_armed = 0;
        hit_post = brk_hit;
        putstr(" T");
        puthex2(i);
        putstr(" h=");
        puthex2(h);
        if (hit_post != hit_pre)
            putstr(" BRK");
    }

    /* Restore BRKV + I state. No further disc operations. */
    brkv[0] = (uint8_t)(brkv0 & 0xFF);
    brkv[1] = (uint8_t)(brkv0 >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_sei();

    putstr(" S1R-DONE");
    return 0;
}