/* BeebCC M2 — restore-obligation consequence test (P2-6).
 *
 * Design decision 2: an UNRESTORED handler contaminates everything after
 * it — the obligation is real, not ceremonial. This fixture demonstrates
 * the consequence on the SAME input (a bare BRK) with the ONLY variable
 * being the handler state:
 *
 *   Phase A (ARMED double-open, clean name — CLOSE measured DP-RET on
 *     pristine state): create OSCTST2 (128) -> close-all -> input-open
 *     (64) -> armed second open (192, raw probe, brk_armed=1 during the
 *     call). DOA-BRK vs DOA-RET recorded (CLOSE: DP-RET deterministic).
 *   Phase B (DELIBERATELY UNRESTORED): the handler stays installed at
 *     BRKV; brk_armed=0. A bare BRK now takes the handler's pass-through
 *     path (pla/tay/pla/RTI) -> control resumes at brk_bare_after ->
 *     the program SURVIVES (BRSK-SURVIVED present). On the PRISTINE
 *     machine the same bare BRK dies ("Bad program" — brkmos.c, P2-4).
 *     SAME INPUT, DIFFERENT OUTCOME = the contamination.
 *   Phase C (RESTORED): BRKV + I state restored and verified (CSQ-REST-OK),
 *     then a bare BRK again -> the MOS default handler -> "Bad program"
 *     -> death (BRSK2-SURVIVED ABSENT — the MOS error path never
 *     returns). This proves the restore actually reverted the machine.
 *
 * Verdict logic (runner): the obligation is REAL iff BRSK-SURVIVED is
 * present (unrestored pass-through) AND 'Bad program' is present AND
 * BRSK2-SURVIVED is absent (restored -> pristine fatal behavior).
 *
 * Stream (phase C death expected at the second brk_bare()):
 *   CSQ-BEGIN IFLAG=XX BRKV=XXXX DP1 h=XX DP2 h=XX DOA h=XX
 *   [DOA-BRK|DOA-RET] BRSK-FIRE BRSK-SURVIVED CSQ-REST BRKV=XXXX
 *   [CSQ-REST-OK|CSQ-REST-BAD] BRSK2-FIRE [BRSK2-SURVIVED — absent]
 *   [CSQ-DONE — absent]
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Established probes/data (tests/m2/files-probes.S) + new (exitbrk-probes.S). */
uint8_t brk_iflag(void);
void brk_cli(void);
void brk_sei(void);
void brk_handler(void);
uint8_t brk_osfind_name(uint8_t op);
void brk_bare(void);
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

static const char name_dp[] = "OSCTST2\r";

int main(void)
{
    uint8_t iflag0;
    uint8_t hit_pre;
    uint8_t hit_post;
    uint8_t h;
    uint16_t brkv0;
    uint16_t brkv1;
    uint16_t haddr;
    uint8_t *const brkv = (uint8_t *)0x0202;

    iflag0 = brk_iflag();
    brkv0 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);
    putstr("CSQ-BEGIN IFLAG=");
    puthex2(iflag0);
    putstr(" BRKV=");
    puthex4(brkv0);

    /* Phase A: arm + double-open (armed, clean name, pristine state). */
    haddr = (uint16_t)brk_handler;
    brkv[0] = (uint8_t)(haddr & 0xFF);
    brkv[1] = (uint8_t)(haddr >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_cli();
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
    h = brk_osfind_name(192);     /* the armed double-open input */
    brk_armed = 0;
    hit_post = brk_hit;
    putstr(" DOA h=");
    puthex2(h);
    if (hit_post != hit_pre)
        putstr(" DOA-BRK");
    else
        putstr(" DOA-RET");

    /* Phase B: DELIBERATELY UNRESTORED. Handler still at BRKV,
     * brk_armed=0 -> bare BRK pass-through RTI -> SURVIVES. */
    putstr(" BRSK-FIRE");
    brk_bare();
    putstr(" BRSK-SURVIVED");

    /* Phase C: RESTORE + verify + bare BRK -> MOS default handler -> death.
     * ABSOLUTE I restore (same lesson as exitfini run-1: the armed
     * handler's SEI is a claim; restore I to the entry value
     * unconditionally). Run-1 (bjj-bcsq-O0) passed with the conditional
     * gate only because DOA-RET fired no BRK (no handler SEI) — a
     * DOA-BRK outcome would have left I=1 and masked the phase-C BRK. */
    brkv[0] = (uint8_t)(brkv0 & 0xFF);
    brkv[1] = (uint8_t)(brkv0 >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_sei();
    else
        brk_cli();
    brkv1 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);
    putstr(" CSQ-REST BRKV=");
    puthex4(brkv1);
    putstr(brkv1 == brkv0 ? " CSQ-REST-OK" : " CSQ-REST-BAD");
    putstr(" BRSK2-FIRE");
    brk_bare();                   /* MOS handler — death expected here */
    putstr(" BRSK2-SURVIVED");    /* ABSENT = the MOS error path never returns */
    putstr(" CSQ-DONE");
    return 0;
}