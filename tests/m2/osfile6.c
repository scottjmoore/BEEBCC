/* BeebCC M2 — D5-delete + D8-depth (M2 close-out, P3).
 *
 * WHAT IS MEASURED (companion to 5c's osfile.c; both phases on the
 * FRESH scratch disc, safe phases first — the expected-fatal D5-delete
 * is LAST so everything before it banks):
 *   1. CR7 — D8-depth: op 7 (create-defined-size, size 512 in the
 *      +10..+13 field — SAME block setup as 5c's CRA, blk_addr(10,512))
 *      on OSFTST8 via brk_osfile_op(7) ARMED (raw $FFDD + rescue
 *      protocol; the binding must not assume a return). The A value is
 *      EMITTED ("CR7 a=XX") — meaningful on a plain return, UNRELIABLE
 *      after a BRK rescue (documented rescue semantics; the BRK flag
 *      disambiguates). Post-call block dump (" B=") records what DFS
 *      wrote back. 5c measured op 7 RETURNED with no A-value verdict
 *      (NAUG: A undefined for op 7 — "new to the Master series"); this
 *      fixture measures the actual returned A.
 *   2. C8 — D8-depth catalogue check: op 5 read of OSFTST8 AFTER the
 *      op-7 create: was the file created at all? Does the catalogue
 *      report the defined size (512 = &0200 in the +10..+13 field) or
 *      something else? Block dump recorded (a= + B=).
 *   3. AT0/AT4/C5A — D5-delete prep: create OSFTST6 (op 128 +
 *      close-all), op 4 attribute write bit 3 (0x08 — the NAUG-table
 *      lock bit; 5c convention), op 5 catalogue echo check — the lock
 *      MUST be confirmed applied before the delete verdict (if the
 *      attribute write did not take, the delete outcome is ambiguous).
 *   4. DL1/DL2 — D5-delete: op 6 delete of the attribute-written file,
 *      UNARMED on purpose (raw DFS behaviour IS the measurement — 5c's
 *      WR/DL convention; armed rescue would convert a death into a
 *      silent continue). 5c measured D5-write FATAL ('File locked' +
 *      death) but delete UNMEASURED (stream died at WR1/WR2 before
 *      DL1). Verdicts: DL1+DL2 = delete returned (lock not honoured by
 *      delete, or attribute write did not take — C5A disambiguates);
 *      DL1 without DL2 = delete died (lock enforced — 'File locked'
 *      message recorded for attribution); absent = stream died earlier.
 *   5. DLC — post-delete catalogue check: op 5 on OSFTST6 after the
 *      delete attempt. Reached only if the delete RETURNED (DL2);
 *      a=00 (C5M precedent: missing name returns plain 00) with the
 *      file gone vs a catalogue hit with the file still present
 *      distinguishes "delete removed it" from "delete returned without
 *      removing".
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   OSF6-BEGIN IFLAG=XX BRKV=XXXX CR7 a=XX[ CR7-BRK] B=<36hex>
 *   C8 a=XX B=<36hex> AT0 h=XX AT4 C5A a=XX B=<36hex>
 *   DL1 DL2 DLC a=XX OSF6-DONE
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

/* The 18-byte control block + field setters (D4-derived layout,
 * identical to tests/m2/osfile.c). */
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

int main(void)
{
    uint8_t iflag0;
    uint8_t h;
    uint8_t hit_pre;
    uint8_t hit_post;
    uint16_t brkv0;
    uint16_t haddr;
    uint8_t *const brkv = (uint8_t *)0x0202;   /* BRKV vector (RAM) */

    /* CR-terminated DFS names (<=7 characters, uppercase). */
    static const char name_d8[] = "OSFTST8\r";
    static const char name_lock[] = "OSFTST6\r";

    iflag0 = brk_iflag();
    brkv0 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);

    putstr("OSF6-BEGIN IFLAG=");
    puthex2(iflag0);
    putstr(" BRKV=");
    puthex4(brkv0);

    /* --- 1. CR7: D8-depth — op 7 create-defined-size, ARMED.
     * Block setup IDENTICAL to 5c's CRA (blk_addr(10, 512)) so the
     * depth measurement is comparable to 5c's RETURNED verdict. --- */
    haddr = (uint16_t)brk_handler;
    brkv[0] = (uint8_t)(haddr & 0xFF);
    brkv[1] = (uint8_t)(haddr >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_cli();

    blk_ptr((uint16_t)name_d8);
    blk_zero();
    blk_addr(10, 512);              /* defined size (the +10 field for op 7) */
    hit_pre = brk_hit;
    brk_of_blk = (uint16_t)blk;
    brk_armed = 1;
    h = brk_osfile_op(7);           /* A value — meaningful only on plain return */
    brk_armed = 0;
    hit_post = brk_hit;

    /* Restore BRKV + I state before the (unarmed) catalogue read. */
    brkv[0] = (uint8_t)(brkv0 & 0xFF);
    brkv[1] = (uint8_t)(brkv0 >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_sei();

    putstr(" CR7 a=");
    puthex2(h);
    if (hit_post != hit_pre)
        putstr(" CR7-BRK");         /* A unreliable after rescue (documented) */
    putstr(" B=");
    dumpblk();                      /* post-call block state */

    /* --- 2. C8: catalogue check of OSFTST8 — created? at defined size? --- */
    blk_ptr((uint16_t)name_d8);
    blk_zero();
    h = osfile(5, blk);
    putstr(" C8 a=");
    puthex2(h);
    putstr(" B=");
    dumpblk();

    /* --- 3. D5-delete prep: create OSFTST6, lock (op 4 bit 3), echo --- */
    h = osfind(128, name_lock);
    osfind_close(0);
    putstr(" AT0 h=");
    puthex2(h);
    blk_ptr((uint16_t)name_lock);
    blk_zero();
    blk_attr(0x08);                 /* bit 3 = the NAUG-table lock bit */
    osfile(4, blk);
    putstr(" AT4");
    blk_ptr((uint16_t)name_lock);
    blk_zero();
    h = osfile(5, blk);             /* echo check — lock applied? */
    putstr(" C5A a=");
    puthex2(h);
    putstr(" B=");
    dumpblk();

    /* --- 4. DL1/DL2: the delete attempt, UNARMED (raw DFS behaviour
     * IS the measurement). LAST disc phases — the locked-delete death
     * is expected (5c's D5-write verdict); DLC/OSF6-DONE may be cut
     * off; the absence is the verdict. --- */
    putstr(" DL1");
    blk_ptr((uint16_t)name_lock);
    blk_zero();
    osfile(6, blk);
    putstr(" DL2");

    /* --- 5. DLC: post-delete catalogue check (reached only if the
     * delete returned). a=00 = missing (C5M precedent); a hit = the
     * file is STILL in the catalogue. --- */
    blk_ptr((uint16_t)name_lock);
    blk_zero();
    h = osfile(5, blk);
    putstr(" DLC a=");
    puthex2(h);

    putstr(" OSF6-DONE");
    return 0;
}