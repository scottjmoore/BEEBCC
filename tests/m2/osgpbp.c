/* BeebCC M2 — OSGBPB fixture (IMPL#5c deliverable 2 + D10 + the 5b
 * CLS1 close-specific gap; V22-V29 in mos-bindings.md §6). Binding:
 * osgpbp/osgpbp_ex in targets/platform/bbc/bbc.S — &FFD1 (GBPBV
 * &21A, stub JMP ($021A), measured from os12.rom; mos-bindings.md
 * §6). 13-byte control block: +0 HANDLE (from OSFIND — NOT a
 * register, NAUG:11184), +1..+4 memory address, +5..+8 byte count,
 * +9..+12 sequential pointer (4-byte fields LSB first; host
 * addresses lo/hi + &FF &FF). Carry visibility: osgpbp_ex (C ->
 * high byte of the uint16_t return — osrdch_ex precedent); C=1
 * "incomplete" is a REAL result (short/EOF transfers), not an error
 * per se (D10).
 *
 * WHAT IS MEASURED (ordering: safe phases banked first; the risky
 * closed-handle read CRH is LAST and UNARMED — raw DFS behaviour is
 * the measurement; death points identified by the last token):
 *   1. W0/W1 — create OSGBP1 (OSFIND 128), op 1 (write at specified
 *      pointer 0) of 8 bytes from wbuf; S = carry; block dump after
 *      (does DFS update count/addr/ptr on a COMPLETE transfer? the
 *      documented update is specified for C=1 only — measured here).
 *   2. R0/R3 — close-all, reopen input (64), op 3 (read from
 *      specified position 0): S + R2 = read-back-vs-written compare.
 *   3. E0..E3 — D10 (C=1 EOF-vs-error): reopen (position resets to
 *      0); E1 = op 4 (read from CURRENT position) count 8; E2 = op 4
 *      AGAIN (position now 8 — EOF if the file length is 8); E3 = op
 *      3 at pointer 8 (AT the EOF exactly — disambiguator: run 1 died
 *      on op 3 at ptr 0x4000, FAR past EOF, with 'File read only' +
 *      'Bad program' + death — is at-EOF clean via op 3 too?). Each:
 *      S + block dump — the C=1 update fields (+5..+8 not-transferred,
 *      +1..+4 next address, +9..+12 next pointer) resolve D10 + the
 *      file-length semantics (8 written vs 16K create-default).
 *      RUN-1 RESULTS (bjj-osgbp-O0): W1 S=0 + pointer field advanced
 *      0->8 on a COMPLETE write (count field zeroed — measured); R3
 *      R2=01 round-trip; E1 S=0; E2 S=1 with not-transferred=8,
 *      next-ptr=8 (file length = 8, NOT the 16K default) — EOF is a
 *      clean C=1 + block update.
 *   4. C0/CS/RO — THE 5b CLS1 GAP: create OSGBP2, close-SPECIFIC
 *      (osfind_close(h)), then REOPEN the same name: reopen OK
 *      (h != 0) = the handle WAS released; reopen death (RO absent —
 *      the double-open "File open" run-1/5b mechanism) = close-
 *      specific did NOT release. UNARMED on purpose: the raw
 *      behaviour resolves the gap either way.
 *   5. RW/RR — I/O on the NEW handle proves the release functionally.
 *   6. CRH/CR2 — op 4 read on the CLOSED handle (unarmed; run-3
 *      MEASURED FATAL: 'Channel' + 'Bad program' + death — CRH
 *      present, CR2 absent; ordering: EFA now precedes CRH):
 *      returned (S recorded — error vs EOF semantics) vs did not
 *      return (fatal — token pair WR-style absence is the verdict).
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   OGP-BEGIN IFLAG=XX GBPBV=XXXX
 *   W0 h=XX W1 S=X B=<26hex> CL1 R0 h=XX R3 S=X R2=X CL2 E0 h=XX
 *   E1 S=X B=<26hex> E2 S=X B=<26hex> E3 S=X B=<26hex>
 *   C0 h=XX CS h=XX RO h=XX RW S=X RR S=X PB a=XX
 *   EFA[ EFB S=X] CRH[ CR2 S=X B=<26hex>] CL4 OGP-DONE
 *
 * Phase ordering rationale (run 1 lesson + IMPL#5c2 iterations): the
 * required close-specific (C0/CS/RO) and functional-proof (RW/RR/PB)
 * phases come BEFORE the risky probes; E3 (op 3 AT EOF) disambiguates
 * D10 (run 1 died on op 3 FAR past EOF — 'File read only' + death);
 * EFA (op 3 at ptr=0x4000, far past EOF — run 1's fatal input) comes
 * BEFORE CRH (closed handle — run-3 measured FATAL: 'Channel' +
 * death): BOTH probes are deliberately unarmed, so only ONE fatal
 * probe can complete per run; run-3 banked the CRH verdict, run-4
 * re-confirms EFA. CL3 (close-all between E and C phases) was DROPPED
 * so the E0 handle stays live for EFA — CL4 does the end-of-run
 * hygiene.
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Fixture-local probe — tests/m2/files-probes.S (separate TU). */
uint8_t brk_iflag(void);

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

/* The 13-byte control block + field setters. */
static uint8_t gblk[13];

static void gblk_handle(uint8_t h)      /* +0: handle — from OSFIND */
{
    gblk[0] = h;
}

static void gblk_addr(uint16_t v)       /* +1..+4: 4-byte host address */
{
    gblk[1] = (uint8_t)(v & 0xFF);
    gblk[2] = (uint8_t)(v >> 8);
    gblk[3] = 0xFF;
    gblk[4] = 0xFF;
}

static void gblk_cnt(uint16_t v)        /* +5..+8: count (top bytes 0) */
{
    gblk[5] = (uint8_t)(v & 0xFF);
    gblk[6] = (uint8_t)(v >> 8);
    gblk[7] = 0;
    gblk[8] = 0;
}

static void gblk_ptr(uint16_t v)        /* +9..+12: seq pointer (top 0) */
{
    gblk[9] = (uint8_t)(v & 0xFF);
    gblk[10] = (uint8_t)(v >> 8);
    gblk[11] = 0;
    gblk[12] = 0;
}

static void dumpgblk(void)
{
    uint8_t i;
    for (i = 0; i < 13; ++i)
        puthex2(gblk[i]);
}

static uint8_t wbuf[8];
static uint8_t rbuf[8];

static uint8_t carry_of(uint16_t st)    /* osgpbp_ex: hi byte = C */
{
    return (uint8_t)(st >> 8);
}

int main(void)
{
    uint8_t iflag0;
    uint8_t i;
    uint8_t h;
    uint8_t h1;
    uint8_t hcs;
    uint8_t ok;
    uint16_t st;
    static const char name_1[] = "OSGBP1\r";   /* <=7 chars, uppercase */
    static const char name_2[] = "OSGBP2\r";

    iflag0 = brk_iflag();

    for (i = 0; i < 8; ++i)
        wbuf[i] = (uint8_t)('B' + i);
    for (i = 0; i < 8; ++i)
        rbuf[i] = 0;

    putstr("OGP-BEGIN IFLAG=");
    puthex2(iflag0);
    putstr(" GBPBV=");
    puthex4((uint16_t)((uint8_t *)0x021A)[0] | ((uint16_t)((uint8_t *)0x021A)[1] << 8));

    /* --- 1. W0/W1: create + op 1 write at pointer 0 --- */
    h = osfind(128, name_1);
    putstr(" W0 h=");
    puthex2(h);
    gblk_handle(h);
    gblk_addr((uint16_t)wbuf);
    gblk_cnt(8);
    gblk_ptr(0);
    st = osgpbp_ex(1, gblk);
    putstr(" W1 S=");
    puthex2(carry_of(st));
    putstr(" B=");
    dumpgblk();

    /* --- hygiene --- */
    osfind_close(0);
    putstr(" CL1");

    /* --- 2. R0/R3: reopen input; op 3 read at position 0 --- */
    h = osfind(64, name_1);
    putstr(" R0 h=");
    puthex2(h);
    gblk_handle(h);
    gblk_addr((uint16_t)rbuf);
    gblk_cnt(8);
    gblk_ptr(0);
    st = osgpbp_ex(3, gblk);
    putstr(" R3 S=");
    puthex2(carry_of(st));
    ok = 1;
    for (i = 0; i < 8; ++i) {
        if (rbuf[i] != wbuf[i])
            ok = 0;
    }
    putstr(" R2=");
    puthex2(ok);

    /* --- hygiene --- */
    osfind_close(0);
    putstr(" CL2");

    /* --- 3. E0..E3: D10 — position-based reads to/beyond EOF --- */
    h = osfind(64, name_1);
    h1 = h;                           /* kept for EFA (far-past-EOF) */
    putstr(" E0 h=");
    puthex2(h);
    gblk_handle(h);
    gblk_addr((uint16_t)rbuf);
    gblk_cnt(8);
    gblk_ptr(0);
    st = osgpbp_ex(4, gblk);            /* read at current position 0 */
    putstr(" E1 S=");
    puthex2(carry_of(st));
    putstr(" B=");
    dumpgblk();

    gblk_handle(h);
    gblk_addr((uint16_t)rbuf);
    gblk_cnt(8);
    gblk_ptr(0);
    st = osgpbp_ex(4, gblk);            /* position now 8 — EOF if len 8 */
    putstr(" E2 S=");
    puthex2(carry_of(st));
    putstr(" B=");
    dumpgblk();

    /* --- 3b. E3: op 3 at ptr=8 — AT the EOF exactly. D10
     * disambiguation: run 1 died ('File read only' + 'Bad program')
     * on op 3 at ptr=0x4000 (FAR past EOF) — is an at-EOF op-3 read
     * a clean C=1 like op 4 (E2), or fatal too? --- */
    gblk_handle(h);
    gblk_addr((uint16_t)rbuf);
    gblk_cnt(8);
    gblk_ptr(8);
    st = osgpbp_ex(3, gblk);
    putstr(" E3 S=");
    puthex2(carry_of(st));
    putstr(" B=");
    dumpgblk();

    /* NOTE: no close-all here — the E0 OSGBP1 handle stays open for
     * EFA (closing it would turn EFA into a second closed-handle test);
     * CL4 at the end does the hygiene. */

    /* --- 4. C0/CS/RO: THE 5b CLS1 GAP — close-specific + reopen --- */
    hcs = osfind(128, name_2);
    putstr(" C0 h=");
    puthex2(hcs);
    osfind_close(hcs);                  /* close-SPECIFIC (Y = handle) */
    putstr(" CS h=");
    puthex2(hcs);
    h = osfind(192, name_2);            /* reopen: OK = released;
                                         * death (RO absent) = the
                                         * double-open mechanism (not
                                         * released) — run-1/5b.
                                         * IMPL#5c2: 192 (random
                                         * access, NAUG:11267-11272
                                         * via mos-bindings.md), NOT
                                         * 64 — run-2 (bjj-osgbp-O0-2)
                                         * measured: a 64 (input)
                                         * reopen leaves the handle
                                         * read-only, so the RW op-1
                                         * write died 'File read
                                         * only'. The release proof
                                         * is unchanged: an
                                         * unreleased handle still
                                         * hits the double-open
                                         * 'File open' path. */
    putstr(" RO h=");
    puthex2(h);

    /* --- 5. RW/RR: functional proof on the NEW handle --- */
    gblk_handle(h);
    gblk_addr((uint16_t)wbuf);
    gblk_cnt(8);
    gblk_ptr(0);
    st = osgpbp_ex(1, gblk);
    putstr(" RW S=");
    puthex2(carry_of(st));
    gblk_handle(h);
    gblk_addr((uint16_t)rbuf);
    gblk_cnt(8);
    gblk_ptr(0);
    st = osgpbp_ex(3, gblk);
    putstr(" RR S=");
    puthex2(carry_of(st));

    /* --- 5b. PB: plain-binding proof — A PRESERVATION (NAUG:11227-
     * 11230): the plain osgpbp form returns the preserved A = the
     * action number (NOT a result); expect a=03 for op 3. Also keeps
     * the plain wrapper referenced (linker proof). --- */
    gblk_handle(h);
    gblk_addr((uint16_t)rbuf);
    gblk_cnt(8);
    gblk_ptr(0);
    st = osgpbp(3, gblk);
    putstr(" PB a=");
    puthex2((uint8_t)st);

    /* --- 6. EFA: op 3 at ptr=0x4000 — FAR past EOF. Run 1 measured
     * DFS 'File read only' + 'Bad program' + death (unarmed) on this
     * input. IMPL#5c2: MOVED AHEAD of CRH — run-3 (bjj-osgbp-O0-3)
     * measured the CRH closed-handle read as FATAL ('Channel' +
     * 'Bad program' + death), which cut this re-confirmation off;
     * BOTH probes are deliberately unarmed (raw behaviour IS the
     * verdict) so only ONE fatal probe can complete per run — the
     * CRH verdict is banked by run-3, this run re-confirms EFA. The
     * OSGBP1 handle (h1, open since E0) is still live — CL3 was
     * deliberately dropped so EFA tests far-past-EOF, not a second
     * closed-handle case. EFA present + EFB absent = the verdict
     * re-confirms in this run's state sequence; EFA absent = the
     * stream died earlier (PB or before). --- */
    putstr(" EFA");
    gblk_handle(h1);
    gblk_addr((uint16_t)rbuf);
    gblk_cnt(8);
    gblk_ptr(0x4000);
    st = osgpbp_ex(3, gblk);
    putstr(" EFB S=");
    puthex2(carry_of(st));

    /* --- 7. CRH: op 4 read on the CLOSED handle — UNARMED (raw
     * behaviour is the measurement). IMPL#5c2: close the REOPENED
     * handle first — run-2 (bjj-osgbp-O0-2) measured handle REUSE
     * (C0 h=12, CS, RO h=12): without this close, hcs's old value
     * aliases the LIVE reopened handle and CRH would read a live
     * handle, not a closed one. Guarded h != 0 (the RO-plain-0
     * ambiguity case must not turn this into a close-all).
     * RUN-3 MEASUREMENT (bjj-osgbp-O0-3): FATAL — 'Channel' +
     * 'Bad program' + death (CRH present, CR2 absent). --- */
    if (h != 0)
        osfind_close(h);
    putstr(" CRH");
    gblk_handle(hcs);
    gblk_addr((uint16_t)rbuf);
    gblk_cnt(8);
    gblk_ptr(0);
    st = osgpbp_ex(4, gblk);
    putstr(" CR2 S=");
    puthex2(carry_of(st));
    putstr(" B=");
    dumpgblk();

    /* --- hygiene + done (reached only if the stream survived) --- */
    osfind_close(0);
    putstr(" CL4 OGP-DONE");
    return 0;
}