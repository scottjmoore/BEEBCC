/* BeebCC M2 — SYN2 + DP ARMED re-measurement (M2 close-out, P1).
 *
 * WHY THIS FIXTURE EXISTS: 5b's SYN/DP measurements (tests/m2/osfind.c
 * via brk_osfind_syntax) were NAME-POINTER-CONTAMINATED — defect D1
 * (QA#7-audited): brk_osfind_syntax loaded X/Y from brk_syn_name and
 * then called `jsr osfind`, but the osfind WRAPPER overwrites X/Y from
 * __rc2/__rc3 before the MOS call, so OSFIND never saw the fixture's
 * name. 5b's verdict-line attributions built on that probe do NOT
 * stand (raw data intact; attribution wrong):
 *   - "VERDICT O-DP: the fatal double-open input executed a BRK that
 *     the candidate handler RESCUED" — the DP call's name pointer was
 *     stale residue, so the observed BRK cannot be attributed to the
 *     double-open condition. The ARMED double-open behaviour was
 *     UNMEASURED by 5b (run 1's UNARMED FATAL "File open" verdict
 *     STANDS — clean direct wrapper calls, default BRKV).
 *   - "SYN2(1ABC) CONFIRMED+RESCUED" — same contamination.
 * The D1 fix (this dispatch) corrected brk_osfind_syntax in place to
 * the raw-entry pattern; this fixture measures both conditions CLEANLY
 * through brk_osfind_name (5c's proven raw-entry probe — jsr $FFCE,
 * X/Y from brk_syn_name, never through a wrapper).
 *
 * WHAT IS MEASURED (handler ARMED per the brk_handler pattern: BRKV
 * installed, SP saved at probe entry, resume addr = post-call label,
 * I=0 gate — BRK traps only when I=0; 5b measured entry IFLAG=30):
 *   Phase A — DP, the run-1 FATAL input reproduced CLEANLY with the
 *     handler armed, as the FIRST disc phase of the run (pristine
 *     state — the faithful reproduction of 5b run 1's clean input
 *     shape, differing only by the installed handler): create OSFTST9
 *     (op 128 via the plain osfind WRAPPER — the designed C-call path,
 *     NOT the clobbered probe), close-all, input-open (op 64) — clean
 *     single-live-handle state — then the SECOND open (op 192) of the
 *     file with a live handle via brk_osfind_name with the fixture's
 *     OWN name pointer. Verdicts: "DP-BRK" = the double-open error
 *     path IS a trapable BRK (handler rescues); "DP-RET" = returned
 *     plain with our handler installed; token absent / stream died =
 *     FATAL even armed (not BRK-rescuable — the absence is the
 *     evidence, per the 5b/5c convention).
 *   Phase B — SYN2, digit-initial name "1ABC\r", op 64 input-open,
 *     3 iterations, each independently armed (rate + BRK flag; the
 *     post-rescue h value is UNRELIABLE by documented rescue
 *     semantics — only the BRK flag counts). Supersedes 5b's
 *     contaminated SYN2 (bjj-osfind-O0-2/-O0-3). The digit phase does
 *     NOT require clean state (syn1rep precedent: consecutive armed
 *     iterations on dirty state still rate correctly).
 *   Empty-name armed: NOT re-proved here — 5c syn1rep (artifacts/m2/
 *   bjj-syn1rep-O0*, summaries 2-4) measured it CLEAN: 4/5 BRK+
 *   rescue, deterministic (cited, not re-run, per the close-out brief).
 *
 * Ordering (CLOSE-OUT run-2 change): DP FIRST. Run 1 (bjj-syn2dp-O0,
 * m2-closeout-summary.txt) ran the digit phase first and measured DP
 * on the state the digit phase left (DP1 h=13 instead of 12 — the
 * digit-name handle was still live; DP plain-returned h=12 with no
 * error message) — a state-contaminated DP measurement, NOT a clean
 * answer to "is the double-open error path trapable". Run 2 reorders
 * so the DP measurement runs on the pristine machine; run 1's evidence
 * is KEPT and its DP result is recorded as dirty-state-conditional
 * (superseded by run 2's clean measurement).
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   SDP-BEGIN IFLAG=XX DP1 h=XX DP2 h=XX DP h=XX[ DP-BRK|DP-RET]
 *   D01 h=XX[ BRK] D02 h=XX[ BRK] D03 h=XX[ BRK] SDP-DONE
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

    /* CR-terminated DFS names (<=7 characters, uppercase convention). */
    static const char name_dp[] = "OSFTST9\r";
    static const char syn_digit[] = "1ABC\r";

    iflag0 = brk_iflag();
    brkv0 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);

    putstr("SDP-BEGIN IFLAG=");
    puthex2(iflag0);

    /* Install the candidate handler + make BRK trapable (BRK traps
     * only when I=0; the gate keeps the fixture correct either way). */
    haddr = (uint16_t)brk_handler;
    brkv[0] = (uint8_t)(haddr & 0xFF);
    brkv[1] = (uint8_t)(haddr >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_cli();

    /* --- Phase A: DP double-open ARMED on PRISTINE state (first disc
     * phase — the faithful clean reproduction of 5b run 1's input
     * shape). Prep via the PLAIN wrapper calls (designed C-call path):
     * create, close-all, input-open. --- */
    h = osfind(128, name_dp);
    putstr(" DP1 h=");
    puthex2(h);
    osfind_close(0);
    h = osfind(64, name_dp);
    putstr(" DP2 h=");
    puthex2(h);
    hit_pre = brk_hit;
    brk_syn_name = (uint16_t)name_dp;
    brk_armed = 1;
    h = brk_osfind_name(192);     /* THE double-open input, armed, CLEAN */
    brk_armed = 0;
    hit_post = brk_hit;
    putstr(" DP h=");
    puthex2(h);
    if (hit_post != hit_pre)
        putstr(" DP-BRK");        /* BRK fired + handler rescued */
    else
        putstr(" DP-RET");        /* returned plain with handler installed */

    /* --- Phase B: SYN2 digit-initial name, 3 armed iterations.
     * A rescue may leave DFS state dirty — that is part of the rate
     * data (repeated attempts in one run), recorded as measured. --- */
    for (i = 1; i <= 3; ++i) {
        hit_pre = brk_hit;
        brk_syn_name = (uint16_t)syn_digit;
        brk_armed = 1;
        h = brk_osfind_name(64);
        brk_armed = 0;
        hit_post = brk_hit;
        putstr(" D");
        puthex2(i);
        putstr(" h=");
        puthex2(h);
        if (hit_post != hit_pre)
            putstr(" BRK");
    }

    /* Restore BRKV + I state. No disc operations after the armed
     * phases (a rescue may have left DFS state dirty). */
    brkv[0] = (uint8_t)(brkv0 & 0xFF);
    brkv[1] = (uint8_t)(brkv0 >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_sei();

    putstr(" SDP-DONE");
    return 0;
}