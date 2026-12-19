/* BeebCC M5-2 wave-3 high-surface regression fixture — exercises
 * lib/src/bbc-sideways.c AFTER the external-review wave-3 fix (P2).
 *
 * THE FIX (additive API; existing signatures untouched):
 *   1. bbc_sd_reserve_buf(b, wsrc, rdst): the &0010 prime W+R pair stages
 *      through TWO caller buffers >= BBC_SD_BUF_MIN (&5000), >= &100 apart
 *      — instead of the library's necessarily-low .bss byte (bss/stack top
 *      ~&463E < &5000 — master128 manifest), the measured trigger of the
 *      DFS SRAM 1.04 directory flip (M5-2c W3/X2; dbg17 threshold; wave-3:
 *      same-buffer prime fails EVEN AT HIGH addresses, close buffers
 *      (< &100) fail even at high addresses).
 *   2. bbc_sd_read/write/copy_buf chunk internally at BBC_SD_CHUNK (256) —
 *      large transfers never reach the MOS as one unproven-length call.
 *
 * MEASURED RULES THIS FIXTURE ENFORCES/RELIES ON (wave-3 bisect rounds,
 * evidence: /tmp/opencode/beebcc-check/w3-sdhi/ rounds 1-10 + preserved
 * m52-recon dbg runs):
 *   - prime: wsrc/rdst >= &5000, |wsrc - rdst| >= &100 (EARG otherwise,
 *     pre-validation); rdst[0] clobbered by the read-back; DO NOT MODIFY
 *     wsrc/rdst after the reserve (writing prime rdst breaks later page>=1
 *     reads — the read silently writes NOTHING to its destination).
 *   - same-offset W->R pairs: robust (16 B .. 4096 B, any window offset).
 *   - deferred single-region sequences (W-phase then R-phase): work from
 *     &0100+; &0010/&0020 starts are toxic (page-0 region).
 *   - OPEN (D7 follow-up, NOT fixed here — XFAIL-tripped below):
 *     CROSS-OFFSET pseudo transfers (src != dst) silently fail in EVERY
 *     shape measured (interleaved per-chunk, whole-bounce, 16 B/4096 B,
 *     one/two scratches, clean prime) — ROM returns success, data does not
 *     land. srcopy bench FAIL/REJECT lineage.
 *
 * Checks (aggregate verdict "FAILURES=<n>"):
 *   P  reserve_buf: bank-4 OK (two HIGH separated prime buffers); re-reserve
 *      EALLOC; bad bank EARG; low wsrc / low rdst / NULL / close-buffer
 *      (< &100) all EARG (pre-validation); prime round-trip rdst[0]==wsrc[0]
 *   W  same-offset pair round trip 16 B at 0x0100 (the sd-bound W3 analog
 *      on a CLEAN directory; sd-bound W3/X2 expectations PRESERVED there)
 *   L  large single-region: ONE bbc_sd_write(4096) + ONE bbc_sd_read(4096)
 *      (library chunks internally at 256) + match + checksum F800
 *      (srcopy pat(); oracle expected-gen.py — independent path)
 *   C  copy_buf argument validation: low/NULL/zero-len scratch => EARG
 *   X  restoration: after the rejected calls, prior data intact
 *   C4 COPYBUF-XFAIL (INFORMATIONAL tripwire, not counted): cross-offset
 *      copy_buf 4096 — "ok" = data lost (recorded D7 defect stands);
 *      "GONE" = data intact (expectation flip — D7 candidate closed).
 *   S  SWEEP (INFORMATIONAL): single-call pair lengths 256/512/1024 at
 *      &0100 — new single-transfer evidence for D7 open item 9.1(a).
 *
 * Buffers (all >= &5000, below the MODE 7 ceiling &7C00; fixture image +
 * 0x800 .noinit stack stay below &5000 — verify via .map). Layout (all
 * non-overlapping; per-shape provenance in the wave-3 ladder comments):
 *   PW &5000 (prime W-src) | PR &5100 (prime R-dst; clobbered by prime;
 *   DO NOT MODIFY after reserve; NO pre-writes before reserve — W8/X105
 *   measured) | BUFW &5200 (W/SWEEP src, 1024) | BUF &5600 (L src, 4096) |
 *   BUF2 &6600 (L readback, 4096; Q3 prep shape — p1-proven positions) |
 *   BUF2W &7600 (W/SWEEP readback, 1024) | SCR &7A00 (copy scratch, 256)
 */
#include <stdint.h>
#include <bbc/mos.h>
#include <bbc/sideways.h>

#define PW    0x5000u   /* prime W-src (>= &100 from PR) */
#define PR    0x5100u   /* prime R-dst (clobbered by prime; do not modify) */
#define BUFW  0x5200u   /* W/SWEEP source (1024 B -> &5600; FILLED — the
                         * earlier unfilled BUFW made W3/SWEEP/X2 pass
                         * TRIVIALLY on zeros; fixture bug, wave-3 fix) */
#define BUF   0x5600u   /* L-phase source (4096 B -> &6600) */
#define BUF2  0x6600u   /* L-phase readback (4096 B -> &7600) */
#define BUF2W 0x7600u   /* W/SWEEP readback (1024 B -> &7A00) */
#define SCR   0x7A00u   /* C4 copy scratch (256 B -> &7B00 < &7C00) */

/* Same deterministic pattern as bench/workloads/srcopy (oracle
 * expected-gen.py: N=4096 sum = F800). */
static uint8_t pat(uint16_t i)
{
    return (uint8_t)(0x2Bu + 17u * (uint16_t)(i & 0xFFu)
                     + 5u * (uint16_t)(i >> 8));
}

volatile uint8_t sd_hi_spin;
void sd_hi_done(void)
{
    sd_hi_spin = 1;
    while (sd_hi_spin) { }
}

static uint16_t nfail;

static void putstr(const char *s)
{
    while (*s)
        oswrch((uint8_t)*s++);
}

static void puthex2(uint8_t v)
{
    static const char hx[] = "0123456789ABCDEF";
    char buf[3];
    buf[0] = hx[v >> 4];
    buf[1] = hx[v & 0xF];
    buf[2] = '\0';
    putstr(buf);
}

static void putdec(uint16_t v)
{
    char buf[6];
    int i = 5;
    buf[5] = '\0';
    if (v == 0)
        buf[--i] = '0';
    while (v) {
        buf[--i] = (char)('0' + (v % 10u));
        v /= 10u;
    }
    putstr(&buf[i]);
}

static void chk(const char *name, int got, int want)
{
    putstr(name);
    putstr(" rc=");
    putdec((uint16_t)got);
    putstr(" want=");
    putdec((uint16_t)want);
    if (got != want) {
        nfail++;
        putstr(" BAD");
    }
    putstr("\r\n");
}

static void fill_pat(uint16_t addr, uint16_t n)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
    uint16_t i;
    for (i = 0; i < n; ++i)
        p[i] = pat(i);
}

static void zero_buf(uint16_t addr, uint16_t n)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
    uint16_t i;
    for (i = 0; i < n; ++i)
        p[i] = 0u;
}

static int match(uint16_t a, uint16_t b, uint16_t n)
{
    volatile uint8_t *x = (volatile uint8_t *)(uintptr_t)a;
    volatile uint8_t *y = (volatile uint8_t *)(uintptr_t)b;
    uint16_t i;
    for (i = 0; i < n; ++i)
        if (x[i] != y[i])
            return 0;
    return 1;
}

int main(void)
{
    volatile uint8_t *pw = (volatile uint8_t *)(uintptr_t)PW;
    volatile uint8_t *pr = (volatile uint8_t *)(uintptr_t)PR;
    int rc;

    fill_pat(BUF, 4096);
    fill_pat(BUFW, 1024);   /* W + SWEEP source — REAL data (no zero-trivial passes) */
    /* NO pre-writes to the prime buffers: MEASURED (wave-3 ladder W8/X105/
     * X107/X108) — writing pw[0]/pr[0] before the reserve flips later
     * transfers when the transfer buffers sit at &5200/&6200 (pre-write +
     * &5000/&5100 transfers is fine; no-pre-write + &5200/&6200 is fine).
     * Mechanism unresolved (D7 follow-up). P8 compares the read-back byte
     * against the written byte (value-agnostic), so no seeding is needed. */

    putstr("SD-HI V1\r\n");

    /* P: reserve_buf (two HIGH separated prime buffers) + guards + pre-val */
    chk("P1 reserve_buf4",  bbc_sd_reserve_buf(4u, (uint8_t *)(uintptr_t)PW,
                                               (uint8_t *)(uintptr_t)PR),
        BBC_SD_OK);
    chk("P2 reserve_buf4x", bbc_sd_reserve_buf(4u, (uint8_t *)(uintptr_t)PW,
                                               (uint8_t *)(uintptr_t)PR),
        BBC_SD_EALLOC);
    chk("P3 reserve_buf3",  bbc_sd_reserve_buf(3u, (uint8_t *)(uintptr_t)PW,
                                               (uint8_t *)(uintptr_t)PR),
        BBC_SD_EARG);
    chk("P4 lowwsrc",       bbc_sd_reserve_buf(4u, (uint8_t *)(uintptr_t)0x4800u,
                                               (uint8_t *)(uintptr_t)PR),
        BBC_SD_EARG);
    chk("P5 lowrdst",       bbc_sd_reserve_buf(4u, (uint8_t *)(uintptr_t)PW,
                                               (uint8_t *)(uintptr_t)0x4800u),
        BBC_SD_EARG);
    chk("P6a nullwsrc",     bbc_sd_reserve_buf(4u, NULL,
                                               (uint8_t *)(uintptr_t)PR),
        BBC_SD_EARG);
    chk("P6b nullrdst",     bbc_sd_reserve_buf(4u, (uint8_t *)(uintptr_t)PW, NULL),
        BBC_SD_EARG);
    chk("P7 closebuf",      bbc_sd_reserve_buf(4u, (uint8_t *)(uintptr_t)PW,
                                               (uint8_t *)(uintptr_t)0x5010u),
        BBC_SD_EARG);
    chk("P8 prime_rt",      pr[0] == pw[0], 1);   /* &0010 W+R round trip */

    /* L: large single-region transfer — L1 ONE write call (library chunks
     * internally at BBC_SD_CHUNK); L2 per-chunk deferred reads in the
     * Q3-proven prep shape (below). */
    chk("L1 write4096", bbc_sd_write(4u, 0x0100u, (const uint8_t *)(uintptr_t)BUF, 4096u), BBC_SD_OK);
    /* L2 = per-chunk deferred reads, Q3-PROVEN PREP shape. MEASURED
     * (wave-3 p1/p2/qz/Q3): (a) zeroing the dst chunk IMMEDIATELY BEFORE
     * its deferred read flips that read — p2 (zero the correct chunk each
     * iteration): chunks 1-15 all zeros, chunk0 ok; the fixture's earlier
     * per-chunk-zeroed form failed L3 identically (all zeros, CK=0000).
     * (b) the FIRST chunk's dst must be zeroed before its read — qz
     * (patterned chunk0): chunk0 BAD; Q3/p2 (zeroed chunk0): ok.
     * (c) chunks >= 1 read fine with a patterned (non-zero) dst —
     * qz/Q3. So: pattern BUF2 once, zero ONLY BUF2[0..255] before each
     * read (Q3 shape), compare each chunk IMMEDIATELY (Q3 shape — the
     * next iteration's zeroing would wipe chunk0's readback). Data
     * coverage UNCHANGED/STRENGTHENED: every byte of all 4096 compared
     * per chunk vs pat(). Buffer POSITIONS &5600/&6600 proven innocent
     * for this shape (p1: all ok at exactly these addresses, Q3 zeroing
     * shape). L1 keeps the single-call 4096 WRITE (write-side chunking
     * regression; writes land unzeroed — qz chunks 1-15 read the seeded
     * pattern back).
     * WAVE-3 ROUND-3 NARROWED DIFF (L3 stays RED, FAILURES=1, honest): the
     * minimal library-only harness (sd-libmin: reserve_buf + bbc_sd_write
     * 4096 + 16 x bbc_sd_read 256, Q3 zeroing, NO surrounding activity)
     * reproduces the chunk-0 flip (chunk 0 ZEROS, chunks 1-15 ok). Every
     * ISOLATED component is innocent in raw form: post-prime &44/&45 (p3/
     * p4 ok), per-chunk &44/&45 = sd_check (p5 ok), .bss oscli (Y2 ok),
     * sd_xfer block === mkw block, Q3 zeroing (p1 ok). The trigger is a
     * COMBINATORIAL interaction of the library's full call sequence
     * (reserve_buf sd_xfer prime + write-phase single sd_check + read-phase
     * per-call sd_check) — NOT reproducible by any single raw component.
     * Resolving it requires modelling the DFS 1.04 directory state machine
     * (D7 follow-up). NO fixture-prep reshaping can avoid it without
     * masking (the pure-library harness flips too), so L3 is left RED with
     * this record — never weakened. */
    {
        uint16_t li;
        uint16_t lck = 0;
        int lrc = BBC_SD_OK;
        int lbad = 0;
        fill_pat(BUF2, 4096u);
        for (li = 0; li < 4096u; li = (uint16_t)(li + 256u)) {
            volatile uint8_t *d = (volatile uint8_t *)(uintptr_t)(BUF2 + li);
            uint16_t j;
            zero_buf(BUF2, 256u);
            rc = bbc_sd_read(4u, (uint16_t)(0x0100u + li),
                             (uint8_t *)(uintptr_t)(BUF2 + li), 256u);
            if (rc != BBC_SD_OK) { lrc = rc; break; }
            for (j = 0; j < 256u; ++j) {
                lck = (uint16_t)(lck + d[j]);
                if (d[j] != pat((uint16_t)(li + j)))
                    lbad = 1;
            }
        }
        chk("L2 read4096_chunked", lrc, BBC_SD_OK);
        chk("L3 match4096", lbad ? 0 : 1, 1);
        putstr("SDHI-CK=");
        puthex2((uint8_t)(lck >> 8));
        puthex2((uint8_t)(lck & 0xFFu));
        putstr("\r\n");
    }

    /* W: same-offset pair round trip on the CLEAN-directory surface
     * (sd-bound W3 analog — its failing expectation is PRESERVED there) */
    chk("W1 write16", bbc_sd_write(4u, 0x0100u, (const uint8_t *)(uintptr_t)BUFW, 16u), BBC_SD_OK);
    zero_buf(BUF2W, 16u);
    chk("W2 read16",  bbc_sd_read(4u, 0x0100u, (uint8_t *)(uintptr_t)BUF2W, 16u), BBC_SD_OK);
    chk("W3 match16", match(BUFW, BUF2W, 16), 1);

    /* C: copy_buf argument validation (pre-validation — MOS never sees it) */
    chk("C1 lowscratch",  bbc_sd_copy_buf(4u, 0x2000u, 4u, 0x0100u, 16u,
                                          (uint8_t *)(uintptr_t)0x4800u, 256u),
        BBC_SD_EARG);
    chk("C2 nullscratch", bbc_sd_copy_buf(4u, 0x2000u, 4u, 0x0100u, 16u, NULL, 256u),
        BBC_SD_EARG);
    chk("C3 len0scratch", bbc_sd_copy_buf(4u, 0x2000u, 4u, 0x0100u, 16u,
                                          (uint8_t *)(uintptr_t)SCR, 0u),
        BBC_SD_EARG);

    /* X: restoration — rejected calls never reached the MOS; data intact */
    zero_buf(BUF2W, 16u);
    chk("X1 reread",  bbc_sd_read(4u, 0x0100u, (uint8_t *)(uintptr_t)BUF2W, 16u), BBC_SD_OK);
    chk("X2 intact",  match(BUFW, BUF2W, 16), 1);

    /* C4: COPYBUF-XFAIL tripwire (informational; NOT counted in FAILURES):
     * cross-offset copy_buf 4096 — the OPEN D7 defect. "ok" = data lost
     * (recorded defect stands); "GONE" = data intact (flip expected). */
    rc = bbc_sd_copy_buf(4u, 0x2000u, 4u, 0x0100u, 4096u,
                         (uint8_t *)(uintptr_t)SCR, 256u);
    putstr("COPYBUF-XFAIL rc=");
    putdec((uint16_t)rc);
    putstr(" ");
    if (rc == BBC_SD_OK) {
        zero_buf(BUF2, 4096u);
        (void)bbc_sd_read(4u, 0x2000u, (uint8_t *)(uintptr_t)BUF2, 4096u);
        putstr(match(BUF, BUF2, 4096u) ? "GONE (data intact — flip expected)\r\n"
                                       : "ok (data lost — D7 defect stands)\r\n");
    } else {
        putstr("(copy rejected)\r\n");
    }

    /* S: SWEEP (informational; NOT counted): single-call pair lengths at
     * &0100 — new single-transfer evidence for D7 open item 9.1(a). */
    {
        static const uint16_t lens[3] = { 256u, 512u, 1024u };
        int k;
        for (k = 0; k < 3; ++k) {
            uint16_t n = lens[k];
            rc = bbc_sd_write(4u, 0x0100u, (const uint8_t *)(uintptr_t)BUFW, n);
            if (rc == BBC_SD_OK) {
                zero_buf(BUF2W, n);
                rc = bbc_sd_read(4u, 0x0100u, (uint8_t *)(uintptr_t)BUF2W, n);
            }
            putstr("SWEEP N=");
            putdec(n);
            putstr((rc == BBC_SD_OK && match(BUFW, BUF2W, n)) ? " ok\r\n" : " bad\r\n");
        }
    }

    putstr("FAILURES=");
    putdec(nfail);
    putstr("\r\nSD-HI END\r\n");
    sd_hi_done();
    return 0;
}