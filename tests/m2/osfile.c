/* BeebCC M2 — OSFILE fixture (IMPL#5c deliverable 1 + D4/D5/D8; V13-V21
 * in mos-bindings.md §5). Binding: osfile in targets/platform/bbc/bbc.S
 * — &FFDD (FILEV &212, stub JMP ($0212), measured from os12.rom;
 * mos-bindings.md §5). 18-byte control block, D4-derived field map:
 * +0/+1 name pointer, +2..+5 load, +6..+9 exec, +10..+13 start/len,
 * +14..+17 end/attrs (attr byte at +14); 4-byte fields LSB first,
 * host addresses lo/hi + &FF &FF top bytes.
 *
 * WHAT IS MEASURED (ordering: ALL safe disc operations FIRST; then the
 * ARMED op-7 probe (CRA) — IMPL#5c2 moved it AHEAD of the WR/DL phases:
 * run-2 (bjj-osfile-O0-2) measured WR1 (locked re-save) as FATAL
 * ('File locked' + death — the D5-write verdict), which cut off the
 * armed D8 phase; banking CRA before the deliberately-fatal phases
 * measures D8 while preserving every run-2 verdict. Caveat: if the
 * op-7 BRK is rescued, DFS state may be dirty for WR/DL — their death
 * messages are recorded in the capture for attribution. Death points
 * are identified by the last token present):
 *   0. Vector state: FILEV &212 / FINDV &21C / GBPBV &21A / BYTEV
 *      &20A + BRKV &202 + IFLAG — the P1 attribution open question
 *      (who answers A=5: DFS vs MOS generic layer). Band comparison
 *      against BYTEV (MOS-owned, known) is the classification basis.
 *   1. SV0 — op 0 (save) of a known 64-byte buffer to OSFTST4 on the
 *      SCRATCH disc; the block dump AFTER the call is the D4
 *      measurement (which fields DFS updates: length? attributes?).
 *   2. LD0 — op 255 (load) back into rbuf with exec-lo = 0 (the
 *      ambiguous "if XY+6 contains 0, use specified address" rule,
 *      NAUG:11056/D4): R= verdict = rbuf-vs-sbuf pattern compare;
 *      block dump = post-load field updates. (Load target = rbuf in
 *      .bss — NEVER &1900: the running code lives there.)
 *   3. C5E — op 5 on the EXISTING file: documented A=1 (file found,
 *      NAUG table); block dump = catalogue-info field map (D4).
 *   4. C5M — op 5 on a MISSING name: 5b's plain-return measurement
 *      RE-CONFIRMED (a=00, no BRK — P1 precedent); the NAUG:11680
 *      "never returns 0 or 2" discrepancy stands (5b recorded it).
 *   5. EL6 — op 6 (delete) on OSFTST4: normal-case delete; A is
 *      undefined per NAUG (recorded, not interpreted).
 *   6. AT0/AT4/C5A — D5 (lock bit): create OSFTST5 (OSFIND 128 +
 *      close-all), op 4 attribute write with bit 3 set (0x08 — the
 *      NAUG table note "DFS only uses bit 3: file locked"), then
 *      op 5 catalogue read: does the attribute echo at +14?
 *   7. CRA — D8: op 7 (create empty file of defined size, "new to
 *      the Master series" NAUG:11062) on OSFTST7, size 512 in the
 *      +10..+13 field, via brk_osfile_op(7) ARMED (raw $FFDD +
 *      rescue protocol — the binding itself must not assume a
 *      return). IMPL#5c2: runs BEFORE the WR/DL phases (run-2
 *      measured WR1 fatal — it would cut this phase off).
 *      Verdicts: "CRA" = returned; "CRA CRA-BRK" = BRK fired
 *      + handler rescued; token ABSENT = the stream died at op 7
 *      (unsupported/death — the absence is the evidence).
 *   8. WR1/WR2 + DL1/DL2 — D5 semantics test: re-save (op 0) and
 *      delete (op 6) the attribute-written file. Outcomes: both
 *      tokens (bit 3 did NOT block — or the write didn't take),
 *      WR1 without WR2 (write to the locked file did not return —
 *      MEASURED run-2: 'File locked' + death), DL1 without DL2
 *      (same for delete; UNMEASURED — run-2 died at WR1 before
 *      DL1). UNARMED on purpose: the raw DFS behaviour IS the
 *      measurement (armed rescue would convert a death into a
 *      silent continue). LAST phases: the locked-write death is
 *      expected — everything after WR2 may be cut off by design.
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   OSF-BEGIN IFLAG=XX BRKV=XXXX FILEV=XXXX FINDV=XXXX GBPBV=XXXX BYTEV=XXXX
 *   SV0 a=XX B=<36hex> CL1 LD0 a=XX B=<36hex> R=XX CL2
 *   C5E a=XX B=<36hex> C5M a=XX EL6 a=XX AT0 h=XX AT4 C5A a=XX B=<36hex>
 *   CRA[ CRA-BRK] WR1 WR2 DL1 DL2 OSF-DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Fixture-local probes — tests/m2/files-probes.S (separate TU). */
uint8_t brk_iflag(void);
void brk_cli(void);
void brk_sei(void);
void brk_handler(void);
uint8_t brk_osfile_op(uint8_t op);
extern uint8_t brk_armed;
extern uint8_t brk_hit;
extern uint16_t brk_sp_saved;
extern uint16_t brk_resume_addr;
extern uint16_t brk_of_blk;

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
    puthex2((uint8_t)(v >> 8));
    puthex2((uint8_t)(v & 0xFF));
}

/* The 18-byte control block + field setters (D4-derived layout). */
static uint8_t blk[18];

static void blk_ptr(uint16_t p)          /* +0/+1: plain LE word */
{
    blk[0] = (uint8_t)(p & 0xFF);
    blk[1] = (uint8_t)(p >> 8);
}

static void blk_addr(uint8_t off, uint16_t v)  /* 4-byte host field */
{
    blk[off]     = (uint8_t)(v & 0xFF);
    blk[off + 1] = (uint8_t)(v >> 8);
    blk[off + 2] = 0xFF;
    blk[off + 3] = 0xFF;
}

static void blk_attr(uint8_t a)          /* +14..+17: attr byte + zeros */
{
    blk[14] = a;
    blk[15] = 0;
    blk[16] = 0;
    blk[17] = 0;
}

static void blk_zero(void)               /* clear fields +2..+17 */
{
    uint8_t i;
    for (i = 2; i < 18; ++i)
        blk[i] = 0;
}

static void dumpblk(void)
{
    uint8_t i;
    for (i = 0; i < 18; ++i)
        puthex2(blk[i]);
}

static uint8_t sbuf[64];
static uint8_t rbuf[64];

int main(void)
{
    uint8_t iflag0;
    uint8_t i;
    uint8_t h;
    uint8_t hit_pre;
    uint8_t hit_post;
    uint8_t ok;
    uint16_t brkv0;
    uint16_t haddr;
    uint8_t *const brkv = (uint8_t *)0x0202;   /* BRKV vector (RAM) */

    /* CR-terminated DFS names (<=7 characters, uppercase). */
    static const char name_tst4[] = "OSFTST4\r";
    static const char name_tst5[] = "OSFTST5\r";
    static const char name_tst7[] = "OSFTST7\r";
    static const char name_miss[] = "NOFILE\r";

    iflag0 = brk_iflag();
    brkv0 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);

    for (i = 0; i < 64; ++i)
        sbuf[i] = (uint8_t)('A' + (i % 26));
    for (i = 0; i < 64; ++i)
        rbuf[i] = 0;

    putstr("OSF-BEGIN IFLAG=");
    puthex2(iflag0);
    putstr(" BRKV=");
    puthex4(brkv0);
    putstr(" FILEV=");
    puthex4((uint16_t)((uint8_t *)0x0212)[0] | ((uint16_t)((uint8_t *)0x0212)[1] << 8));
    putstr(" FINDV=");
    puthex4((uint16_t)((uint8_t *)0x021C)[0] | ((uint16_t)((uint8_t *)0x021C)[1] << 8));
    putstr(" GBPBV=");
    puthex4((uint16_t)((uint8_t *)0x021A)[0] | ((uint16_t)((uint8_t *)0x021A)[1] << 8));
    putstr(" BYTEV=");
    puthex4((uint16_t)((uint8_t *)0x020A)[0] | ((uint16_t)((uint8_t *)0x020A)[1] << 8));

    /* --- 1. SV0: op 0 save of sbuf -> OSFTST4 (scratch disc).
     * D4 field hypothesis under test (run 1 died silently with
     * end=0000): op 0 saves the range [start, end) — +10..+13 =
     * start (4-byte host), +14..+17 = END (4-byte host; the
     * "attribute byte at +14" applies to attribute ops, and the
     * save OUTPUT length/attributes land wherever DFS writes them —
     * the dump measures it). --- */
    blk_ptr((uint16_t)name_tst4);
    blk_addr(2, (uint16_t)rbuf);       /* load address (catalogue) */
    blk_addr(6, 0);                    /* exec = 0 */
    blk_addr(10, (uint16_t)sbuf);      /* start = memory start */
    blk_addr(14, (uint16_t)((uint16_t)sbuf + 64));   /* end = start+64 */
    h = osfile(0, blk);
    putstr(" SV0 a=");
    puthex2(h);
    putstr(" B=");
    dumpblk();

    /* --- hygiene --- */
    osfind_close(0);
    putstr(" CL1");

    /* --- 2. LD0: op 255 load back; exec-lo = 0 rule; R verdict --- */
    blk_ptr((uint16_t)name_tst4);
    blk_zero();                     /* everything below +2 starts zero */
    blk_addr(2, (uint16_t)rbuf);    /* load target: .bss, NEVER &1900 */
                                  /* exec field stays 00 00 00 00: XY+6=0
                                   -> "use specified address" rule active */
    blk_addr(10, 0);               /* start/len field: host-style zero */
    blk_addr(14, (uint16_t)((uint16_t)rbuf + 64));   /* end field safe */
    for (i = 0; i < 64; ++i)
        rbuf[i] = 0;
    h = osfile(255, blk);
    putstr(" LD0 a=");
    puthex2(h);
    putstr(" B=");
    dumpblk();
    ok = 1;
    for (i = 0; i < 64; ++i) {
        if (rbuf[i] != sbuf[i])
            ok = 0;
    }
    putstr(" R=");
    puthex2(ok);

    /* --- hygiene --- */
    osfind_close(0);
    putstr(" CL2");

    /* --- 3. C5E: op 5 on the EXISTING file — expect documented A=1 --- */
    blk_ptr((uint16_t)name_tst4);
    blk_zero();
    h = osfile(5, blk);
    putstr(" C5E a=");
    puthex2(h);
    putstr(" B=");
    dumpblk();

    /* --- 4. C5M: op 5 on a MISSING name — 5b's plain-return re-check --- */
    blk_ptr((uint16_t)name_miss);
    blk_zero();
    h = osfile(5, blk);
    putstr(" C5M a=");
    puthex2(h);

    /* --- 5. EL6: op 6 delete of OSFTST4 (normal case) --- */
    blk_ptr((uint16_t)name_tst4);
    blk_zero();
    h = osfile(6, blk);
    putstr(" EL6 a=");
    puthex2(h);

    /* --- 6. D5 prep: create OSFTST5, then op 4 attribute write bit 3 --- */
    h = osfind(128, name_tst5);
    osfind_close(0);
    putstr(" AT0 h=");
    puthex2(h);
    blk_ptr((uint16_t)name_tst5);
    blk_zero();
    blk_attr(0x08);                 /* bit 3 = the NAUG-table lock bit */
    osfile(4, blk);
    putstr(" AT4");

    /* --- 6b. C5A: catalogue read — does the attribute echo? --- */
    blk_ptr((uint16_t)name_tst5);
    blk_zero();
    h = osfile(5, blk);
    putstr(" C5A a=");
    puthex2(h);
    putstr(" B=");
    dumpblk();

    /* --- 7. CRA: D8 — op 7 create-defined-size, ARMED (rescue
     * protocol; the binding must not assume a return). IMPL#5c2:
     * MOVED AHEAD of the WR/DL phases — run-2 (bjj-osfile-O0-2)
     * measured WR1 (locked re-save) as FATAL ('File locked' +
     * death — the D5-write verdict), which cut this phase off.
     * OSFTST7 is a separate file: no interaction with the locked
     * OSFTST5. --- */
    haddr = (uint16_t)brk_handler;
    brkv[0] = (uint8_t)(haddr & 0xFF);
    brkv[1] = (uint8_t)(haddr >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_cli();

    blk_ptr((uint16_t)name_tst7);
    blk_zero();
    blk_addr(10, 512);              /* defined size (the +10 field for op 7) */
    hit_pre = brk_hit;
    brk_of_blk = (uint16_t)blk;
    brk_armed = 1;
    brk_osfile_op(7);
    brk_armed = 0;
    hit_post = brk_hit;

    putstr(" CRA");
    if (hit_post != hit_pre)
        putstr(" CRA-BRK");

    /* Restore BRKV + I state. IMPL#5c2 caveat: WR/DL now FOLLOW the
     * armed phase — if the op-7 BRK was rescued, DFS state may be
     * dirty; WR/DL death messages are recorded in the capture for
     * attribution (the D5-write verdict was already banked by
     * run-2's clean 'File locked' death). */
    brkv[0] = (uint8_t)(brkv0 & 0xFF);
    brkv[1] = (uint8_t)(brkv0 >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_sei();

    /* --- 8. D5 semantics: re-save + delete the attribute-written
     * file. UNARMED on purpose — raw DFS behaviour is the
     * measurement. LAST phases: the locked-write death is expected
     * (run-2 measured it) — DL1/DL2/OSF-DONE after WR2 may be cut
     * off; the absence is the verdict. --- */
    putstr(" WR1");
    blk_ptr((uint16_t)name_tst5);
    blk_addr(2, (uint16_t)rbuf);
    blk_addr(6, 0);
    blk_addr(10, (uint16_t)sbuf);
    blk_addr(14, (uint16_t)((uint16_t)sbuf + 64));   /* end = start+64 */
    osfile(0, blk);
    putstr(" WR2");

    putstr(" DL1");
    blk_ptr((uint16_t)name_tst5);
    blk_zero();
    osfile(6, blk);
    putstr(" DL2");

    putstr(" OSF-DONE");
    return 0;
}