/* BeebCC M2 — D7 disc-full fill-loop fixture (P3; design decision 5).
 *
 * Recipe: scratch disc (102,400 B: 40 tracks x 10 sectors x 256 B,
 * docs/hardware/dfs-geometry.md) written via OSFILE op-0 saves of
 * DISTINCT names (<=7 uppercase) until DFS reports full. Control save
 * first (baseline + attribution), then up to 30 fill saves of 4096 B
 * (16 sectors) each.
 *
 * WHY 4096-B FILES: the DFS catalogue holds at most 31 file entries
 * (dfs-geometry.md §2) — with 256-B (1-sector) files the CATALOGUE
 * limit would hit before the data area. 16-sector files: the data area
 * (400 - 2 catalogue - 12 boot/!Boot sectors used at build = 387 free)
 * fills at ~24 saves — disc-full arrives before the catalogue limit.
 *
 * CATALOG ATTRIBUTION (run-2 revision — the run-1 lesson): run-1
 * (bjj-dfl-O0, summary-1) broke the loop on `a != ctl` and measured
 * a stop at F04 (a=0D) after only ~90 sectors — but the build-time
 * catalogue (mkssd read-back) shows ~387 free sectors, and the op-0
 * A convention is UNDOCUMENTED (NAUG; mos-bindings.md D6 context:
 * "Disc full: NAUG does not document the return convention for a full
 * disc"). So a=0D may be an undefined return, not an error — the A-based
 * break is attribution-INVALID. Ground truth = the CATALOGUE: after
 * each save, op 5 (measured plain path: a=01 found / a=00 missing) on
 * the same name. The loop continues while the catalogue confirms the
 * file (C=1) and stops at the first C=0 (DFS did not commit the file =
 * the DFS-full/failed condition). A values are still RECORDED per save
 * (recorded, not interpreted).
 *
 * Error path measured: message + return/BRK/fatal? — a graceful stop
 * emits DFL-FULL + DFL-DONE; a death ends the stream (absence is the
 * evidence, IMPL#5b/5c convention).
 *
 * Stream:
 *   DFL-BEGIN DFL-CTL a=XX C=XX F00 a=XX C=XX F01 a=XX C=XX ...
 *   [DFL-FULL] DFL-DONE n=XX   (n = catalogue-confirmed fill saves, hex;
 *                               bytes = n * 4096)
 */
#include <stdint.h>
#include <bbc/mos.h>

static uint8_t fbuf[4096];       /* save source region (.bss — SV0 precedent) */
static uint8_t blk[18];

static void blk_ptr(uint16_t p)          /* +0/+1: plain LE word */
{
    blk[0] = (uint8_t)(p & 0xFF);
    blk[1] = (uint8_t)(p >> 8);
}

static void blk_addr(uint8_t off, uint16_t v)  /* 4-byte host field (osfile.c D4) */
{
    blk[off]     = (uint8_t)(v & 0xFF);
    blk[off + 1] = (uint8_t)(v >> 8);
    blk[off + 2] = 0xFF;
    blk[off + 3] = 0xFF;
}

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

static uint8_t save4k(const char *name)
{
    blk_ptr((uint16_t)name);
    blk_addr(2, (uint16_t)fbuf);            /* load address (catalogue) */
    blk_addr(6, 0);                         /* exec = 0 */
    blk_addr(10, (uint16_t)fbuf);           /* start = memory start */
    blk_addr(14, (uint16_t)((uint16_t)fbuf + 4096));  /* end = start+4096 */
    return osfile(0, blk);                  /* op 0 = save [start, end) */
}

/* Catalogue attribution: op 5 (measured plain path — C5E/C5M: a=01
 * found, a=00 missing). Returns 1 = the file IS in the catalogue. */
static uint8_t catfound(const char *name)
{
    uint8_t i;
    blk_ptr((uint16_t)name);
    for (i = 2; i < 18; ++i)
        blk[i] = 0;
    return (osfile(5, blk) == 1) ? 1 : 0;
}

int main(void)
{
    uint8_t i;
    uint8_t a;
    uint8_t c;
    uint8_t ctl;
    uint8_t n;
    char nm[8];

    putstr("DFL-BEGIN");

    /* Control save + catalogue attribution (baseline + first proof). */
    ctl = save4k("DFLCTL\r");
    c = catfound("DFLCTL\r");
    putstr(" DFL-CTL a=");
    puthex2(ctl);
    putstr(" C=");
    puthex2(c);

    /* Fill loop: distinct names DFLL00..DFLL29, 4096 B each. Continue
     * while the CATALOGUE confirms the save (C=1); stop at the first
     * C=0 (DFS did not commit the file). A values recorded per save,
     * not interpreted (op-0 A convention undocumented). A death skips
     * the stop logic (absence is the evidence). */
    n = 30;                              /* default: the loop completed */
    for (i = 0; i < 30; ++i) {
        nm[0] = 'D'; nm[1] = 'F'; nm[2] = 'L'; nm[3] = 'L';
        nm[4] = (char)('0' + (i / 10));
        nm[5] = (char)('0' + (i % 10));
        nm[6] = '\r';
        nm[7] = '\0';
        a = save4k(nm);
        c = catfound(nm);
        putstr(" F");
        puthex2(i);
        putstr(" a=");
        puthex2(a);
        putstr(" C=");
        puthex2(c);
        if (c != 1) {
            n = i;                       /* confirmed fills: F00..F(i-1) */
            putstr(" DFL-FULL");
            break;
        }
    }

    putstr(" DFL-DONE n=");
    puthex2(n);
    return 0;
}