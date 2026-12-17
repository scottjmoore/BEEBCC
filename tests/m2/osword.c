/* BeebCC M2 — OSWORD binding + measurement fixture (IMPL#OSWORD — the
 * sixth and final §7 binding). Sources: docs/hardware/mos-bindings.md
 * §7/§8; NAUG §6.2.8 (4276-4311, &00 read line), §6.3.2 (4493-4521,
 * general OSWORD), §10.1-10.2 (escape condition &7C/&7D).
 *
 * HARNESS FACT: beebjit -terminal stdin rides the RS423/serial-ULA path
 * (IMPL#4 D3/V6, serial_ula.c source-verified) — the ONLY verified
 * input route in this harness (bem-headless.md item 7; keyboard
 * injection DEAD per EMU#3b). OSWORD &00 "takes a specified number of
 * characters from the currently selected input stream" (NAUG:4282ff) —
 * the fixture selects RS423 explicitly (OSBYTE &02 X=1, osrdch.c
 * precedent) and the runner paces the input lines from ONE CLI arg
 * (bem-headless item 7 discipline: trimnl strips trailing CR/LF on the
 * B-Em console path; octal printf escapes carry CR/DEL/CTRL-U/ESC;
 * MOS-direct boot avoids the *BASIC first-char drop).
 *
 * PHASES
 *   S   header: &B1 identity read at boot (INFLAG0), explicit &02 X=1
 *       selection (INFLAG_R), flush + CNPV count (QA) — proves the
 *       queue is empty before the paced lines arrive.
 *   A1  &00 round-trip: "HELLO"+CR — buffer content, Y (incl. the CR
 *       rule), C=0 (RETURN termination), in-place update (the 0xEE
 *       pre-fill proves the write extent). Block: +0/+1 buf, +2 max 16,
 *       +3 min 0, +4 max-char &FF (accept-all range).
 *   A2  DELETE (&7F) editing: "AB"+DEL+"CDE"+CR -> "ACDE".
 *   A3  CTRL-U (&15): CTRL-U+"XY"+CR -> "XY" (whole-line delete).
 *   A5  RS423 ESC route: "E"+ESC+"X"+CR — does the RECEIVED &1B
 *       terminate the line (C=1) or pass through as data (C=0, &1B in
 *       the buffer)? &FF.7 escape-flag state recorded before/after
 *       (did the received ESC set the condition?). If RS423 ESC does
 *       NOT terminate, that is the verdict: keyboard-only path, gap
 *       recorded per EMU#3b.
 *   P1-P3 register preservation (the ABI §1 feed) — &00 across the RAW
 *       entry (P1), the osword wrapper (P2) and the osword_ex wrapper
 *       (P3): A/X/Y/carry recorded (undocumented — NAUG:4508-4509; the
 *       MRM "preserved registers all" claim is the 80186
 *       second-processor call, NOT transferred). Each probe consumes a
 *       paced "PRES"+CR line into wrd_buf; the PnB dumps prove the
 *       in-place block update through the probe/wrapper pointers.
 *       P3 byte1 = the wrapper's carry conversion — the runner checks
 *       byte1 == byte3 (conversion consistency).
 *   A4  true-overlong (max=8): "ABCDEFGHI"+CR (9 data chars — TRULY
 *       overlong; the freeze-prep revision replaced the old boundary
 *       feed "ABCDEFGH" = exactly max, which never exercised the
 *       overlong path — OSWORD2 open question 4) then "XYZ"+CR.
 *       NAUG §6.2.8 reading (mos-bindings.md §7): "overlong input
 *       ignored with BEL" — the measured branches (truncate-to-max
 *       +/- BEL, reject-and-reprompt, full reject) decide the verdict;
 *       ADR 0003: measurement beats reference, both sides recorded.
 *       LAST input-consuming phase: residual-queue safety — "XYZ"
 *       stays pending for A6 (or is consumed by a reprompt); A6's
 *       hedged "SIM" line makes every A6 outcome derivable anyway.
 *   A6  ESCAPE simulation (OSBYTE &7D — labelled SIMULATION: no key
 *       press, per mos-bindings.md §8 "&7D is the keyboard-free
 *       measurement route"): &7C clear baseline (A6PRE_CLRX, expect 00),
 *       &7D set (SIMULATION), &FF.7 read (A6SIMFF — does &7D set the
 *       visible flag?), then &00 — C=1 expected if the escape condition
 *       is honoured. Hedged input "SIM"+CR at the END of the queue: if
 *       the call blocks on input despite the flag, it consumes it and
 *       the verdict is still derivable; if it terminates immediately,
 *       the residual line is never consumed (A6 is the last phase).
 *       A6FFPOST/A6POST_CLRX record the flag state after the call
 *       (FF = the call left it set; 00 = consumed/cleared). Cleanup:
 *       &7C clear before exit.
 *
 * The fixture emits ASCII-only tokens through oswrch (no osnewl — tap
 * newline artifacts, M0 finding; hex as characters, never raw control
 * bytes); the runner (run-m2-osword.sh) extracts values and derives the
 * verdicts (§9-honest: timeout/crash/missing output fail the run).
 *
 * Stream (single line):
 *   OSWORD-BEGIN INFLAG0=XX INFLAG_R=XX QA=XX
 *   A1 c=XX y=XX B=<32hex> A2 c=XX y=XX B=<32hex> A3 ...
 *   A5FFPRE=XX A5 c=XX y=XX B=<32hex> A5FFPOST=XX
 *   BADDR=XXXX P1 a=XX x=XX y=XX c=XX XPRES|XCLOB YPRES|YCLOB P1B=<32hex>
 *   P2 ... P3 ...
 *   A4 c=XX y=XX B=<32hex>
 *   A6PRE_CLRX=XX A6SIMFF=XX A6 c=XX y=XX B=<32hex> A6FFPOST=XX
 *   A6POST_CLRX=XX OWDONE
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Fixture-local probes — tests/m2/osword-probes.S (separate TU). */
uint16_t wrd_cnpv(uint8_t id);
uint16_t wrd_osword_cy(uint8_t op, uint8_t blo, uint8_t bhi);
uint32_t wrd_osword_raw(uint8_t op);
uint32_t wrd_osword_wrk(uint8_t op);
uint32_t wrd_osword_exw(uint8_t op);
extern uint8_t wrd_buf[16];
extern uint8_t wrd_blk[5];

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

static void dump16(const uint8_t *b)
{
    uint8_t i;
    for (i = 0; i < 16; ++i)
        puthex2(b[i]);
}

static void fill16(uint8_t *b)
{
    uint8_t i;
    for (i = 0; i < 16; ++i)
        b[i] = 0xEE;
}

/* Build the &00 block (mos-bindings.md §7): +0/+1 buffer address (LSB
 * first), +2 max line length, +3 min acceptable char, +4 max acceptable
 * char. min=0/max=&FF accepts every character (NAUG:4294ff "Only
 * characters greater or equal to XY+3 and less than or equal to XY+4
 * will be accepted") — the editing keys (&7F/&15) are in range. */
static void blkset(uint8_t *blk, const uint8_t *buf, uint8_t max)
{
    blk[0] = (uint8_t)((uint16_t)buf & 0xFF);
    blk[1] = (uint8_t)((uint16_t)buf >> 8);
    blk[2] = max;
    blk[3] = 0;
    blk[4] = 0xFF;
}

/* One &00 call through the osword_ex wrapper (via wrd_osword_cy) + the
 * standard c/y/B token emission. Returns nothing — the tokens carry the
 * measurement. */
static void readline(uint8_t max, uint8_t *buf, const char *tag)
{
    uint8_t blk[5];
    uint16_t r;
    fill16(buf);
    blkset(blk, buf, max);
    /* DIRECTOR FIX (OSWORD run-2 root cause, trace-proven): NAUG §6.2.8 —
     * X,Y = the PARAMETER BLOCK address; the previous call passed
     * blk[0]/blk[1] (the buffer-pointer field stored INSIDE the block),
     * so MOS read its "block" from the &EE-filled buffer (max/min/max
     * all &EE → only &EE chars accepted → Y=0, C=0). Trace: X=48/Y=29 =
     * &2948 (buffer) instead of the block — artifacts/m2
     * m2-diag-osword-trace-excerpt.txt. */
    r = wrd_osword_cy(0, (uint8_t)((uint16_t)blk & 0xFF),
                          (uint8_t)((uint16_t)blk >> 8));
    putstr(tag);
    putstr(" c=");
    puthex2((uint8_t)(r >> 8));      /* hi = carry conversion */
    putstr(" y=");
    puthex2((uint8_t)(r & 0xFF));    /* lo = Y_left (line length) */
    putstr(" B=");
    dump16(buf);
}

int main(void)
{
    static uint8_t buf[16];
    uint16_t f;
    uint16_t qa;
    uint32_t p;
    uint8_t *const escflag = (uint8_t *)0x00FF;   /* &FF, bit 7 = escape */

    /* --- Phase S: input-source identity + explicit selection + QA --- */
    f = osbyte16(0xB1, 0, 0xFF);         /* identity read (osrdch.c form) */
    putstr("OSWORD-BEGIN INFLAG0=");
    puthex2((uint8_t)(f & 0xFF));

    osbyte(0x02, 1, 0);                  /* RS423 selected+enabled — the
                                          * harness's live input path */
    f = osbyte16(0xB1, 0, 0xFF);
    putstr(" INFLAG_R=");
    puthex2((uint8_t)(f & 0xFF));

    osbyte(0x0F, 1, 0);                  /* flush input buffers (X<>0 =
                                          * input class only, NAUG §9.6) */
    qa = wrd_cnpv(1);                    /* RS423 input buffer contents */
    putstr(" QA=");
    puthex2((uint8_t)(qa & 0xFF));

    /* --- A1: round-trip "HELLO"+CR (paced at wall t=12s) --- */
    readline(16, buf, " A1");

    /* --- A2: DELETE editing "AB"+DEL+"CDE"+CR (t=16s) --- */
    readline(16, buf, " A2");

    /* --- A3: CTRL-U whole-line delete, then "XY"+CR (t=20s) --- */
    readline(16, buf, " A3");

    /* --- A5: RS423 ESC route "E"+ESC+"X"+CR (t=24s) --- */
    putstr(" A5FFPRE=");
    puthex2((uint8_t)(*escflag & 0x80));
    readline(16, buf, " A5");
    putstr(" A5FFPOST=");
    puthex2((uint8_t)(*escflag & 0x80));

    /* --- P1-P3: register preservation across &00 (the ABI §1 feed) ---
     * Each probe consumes a paced "PRES"+CR line into wrd_buf; the
     * PnB dumps prove the in-place block update through the probe /
     * wrapper pointers. Entry baseline: X/Y = lo/hi(wrd_blk) — the
     * block pointer the &00 entry REQUIRES (no arbitrary sentinels
     * possible; fixture compares exit vs entry). */
    putstr(" BADDR=");
    puthex4((uint16_t)wrd_blk);

    p = wrd_osword_raw(0);
    putstr(" P1 a=");
    puthex2((uint8_t)(p & 0xFF));
    putstr(" x=");
    puthex2((uint8_t)((p >> 8) & 0xFF));
    putstr(" y=");
    puthex2((uint8_t)((p >> 16) & 0xFF));
    putstr(" c=");
    puthex2((uint8_t)((p >> 24) & 0xFF));
    putstr((uint8_t)((p >> 8) & 0xFF) == (uint8_t)((uint16_t)wrd_blk & 0xFF)
            ? " XPRES" : " XCLOB");
    putstr((uint8_t)((p >> 16) & 0xFF) == (uint8_t)((uint16_t)wrd_blk >> 8)
            ? " YPRES" : " YCLOB");
    putstr(" P1B=");
    dump16(wrd_buf);

    p = wrd_osword_wrk(0);
    putstr(" P2 a=");
    puthex2((uint8_t)(p & 0xFF));
    putstr(" x=");
    puthex2((uint8_t)((p >> 8) & 0xFF));
    putstr(" y=");
    puthex2((uint8_t)((p >> 16) & 0xFF));
    putstr(" c=");
    puthex2((uint8_t)((p >> 24) & 0xFF));
    putstr((uint8_t)((p >> 8) & 0xFF) == (uint8_t)((uint16_t)wrd_blk & 0xFF)
            ? " XPRES" : " XCLOB");
    putstr((uint8_t)((p >> 16) & 0xFF) == (uint8_t)((uint16_t)wrd_blk >> 8)
            ? " YPRES" : " YCLOB");
    putstr(" P2B=");
    dump16(wrd_buf);

    p = wrd_osword_exw(0);
    putstr(" P3 a=");
    puthex2((uint8_t)(p & 0xFF));
    putstr(" x=");                       /* the wrapper's carry conversion
                                          * (0/1) — runner checks x == c */
    puthex2((uint8_t)((p >> 8) & 0xFF));
    putstr(" y=");
    puthex2((uint8_t)((p >> 16) & 0xFF));
    putstr(" c=");
    puthex2((uint8_t)((p >> 24) & 0xFF));
    putstr((uint8_t)((p >> 16) & 0xFF) == (uint8_t)((uint16_t)wrd_blk >> 8)
            ? " YPRES" : " YCLOB");
    putstr(" P3B=");
    dump16(wrd_buf);

    /* --- A4: TRUE-OVERLONG line, max=8 (t=40s "ABCDEFGHI"+CR — 9 data
     * chars, freeze-prep revision; t=44s "XYZ"+CR) — LAST input-consuming
     * phase (residual-queue safety). The runner's verdict adapts to the
     * measured overlong handling (ADR 0003: both sides recorded). */
    readline(8, buf, " A4");

    /* --- A6: ESCAPE simulation (OSBYTE &7D — SIMULATION, no key
     * press); hedged line "SIM"+CR at t=48s. LAST phase. --- */
    f = osbyte16(0x7C, 0, 0);            /* clear escape condition (baseline) */
    putstr(" A6PRE_CLRX=");
    puthex2((uint8_t)(f & 0xFF));        /* 00: none pending; FF: cleared */

    osbyte(0x7D, 0, 0);                  /* SIMULATION: set the escape
                                          * condition (mos-bindings §8) */
    putstr(" A6SIMFF=");
    puthex2((uint8_t)(*escflag & 0x80)); /* does &7D set the visible flag? */

    readline(16, buf, " A6");

    putstr(" A6FFPOST=");
    puthex2((uint8_t)(*escflag & 0x80));
    f = osbyte16(0x7C, 0, 0);            /* cleanup: clear the condition */
    putstr(" A6POST_CLRX=");
    puthex2((uint8_t)(f & 0xFF));        /* FF: the call left it set;
                                          * 00: consumed/cleared */

    putstr(" OWDONE");
    return 0;
}