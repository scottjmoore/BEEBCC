/* BeebCC M4 example — deterministic batch MODE 7 file utility (D5).
 *
 * Round trip on a fresh disc: catalogue the target name (expected
 * missing), save a fixed 64-byte pattern file, catalogue it again
 * (expected found), load it back into .bss, byte-compare verdict.
 * Built from the M2-proven OSFILE control-block patterns (filedemo.c /
 * tests/m2/osfile.c): blk field setters, CR-terminated <=7-uppercase
 * DFS name, osfind_close(0) hygiene between ops, WELL-FORMED op
 * sequence only (LOAD-class ops can terminate on malformed input per
 * SPEC §5 / bbc/mos.h ERROR-PATH CONTRACT — not used here).
 *
 * Output: ASCII-only single line via oswrch (M1-proven; no osnewl —
 * CR/LF are VDU cursor commands on the RS423 tap, M0 capture finding).
 * Streamcheck-capturable: asserted stream wrapped in
 * <<<BC-START>>>/<<<BC-END>>> markers (tools/streamcheck.py). The only
 * asserted hex values are the documented OSFILE op-5 returns (0 = not
 * found, 1 = found) and the compare verdict R=01; ops whose A is
 * undefined (save, load — NAUG:11064-11074) emit NO value.
 *
 * Disc contract: run from a FRESH disc that does not yet contain
 * PATTERN (CAT-MISS a=00 depends on it; the save creates the file).
 * DFS names (<=7 uppercase + CR): the PROGRAM file is FILEUTL (the
 * !Boot *RUN target); the pattern file is PATTERN — they MUST differ:
 * a same-name save would overwrite the running program's own disc
 * entry and the pre-save catalogue would find it (measured: first
 * M4-2a beebjit run, CAT-MISS a=01 — the collision, recorded).
 * Load/exec base &1900.
 */
#include <stdint.h>
#include <bbc/mos.h>

/* B-Em break marker for the dual-emulator leg (non-static so it
 * survives as an ELF symbol; M2 launcher/filedemo convention). */
void fileutil_end(void) {}

/* 18-byte OSFILE control block + field setters (osfile.c-derived
 * layout; tests/m2/osfile.c is the proven precedent). */
static uint8_t blk[18];

static void blk_ptr(uint16_t p)               /* +0/+1: plain LE word */
{
    blk[0] = (uint8_t)(p & 0xFF);
    blk[1] = (uint8_t)(p >> 8);
}

static void blk_addr(uint8_t off, uint16_t v) /* 4-byte host field */
{
    blk[off]     = (uint8_t)(v & 0xFF);
    blk[off + 1] = (uint8_t)(v >> 8);
    blk[off + 2] = 0xFF;
    blk[off + 3] = 0xFF;
}

static void blk_zero(void)                    /* clear fields +2..+17 */
{
    uint8_t i;
    for (i = 2; i < 18; ++i)
        blk[i] = 0;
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

static uint8_t sbuf[64];
static uint8_t rbuf[64];

int main(void)
{
    uint8_t i;
    uint8_t h;
    uint8_t ok;
    /* CR-terminated DFS name: <=7 characters, uppercase convention.
     * PATTERN, NOT FILEUTL — the program file owns that disc name. */
    static const char name[] = "PATTERN\r";

    putstr("<<<BC-START>>> FILEUTIL MODE 7 ");

    /* Deterministic pattern: sbuf = save source; rbuf = load target
     * (.bss, NEVER &1900 — the running code lives there). */
    for (i = 0; i < 64; ++i)
        sbuf[i] = (uint8_t)('Z' - (i % 26));
    for (i = 0; i < 64; ++i)
        rbuf[i] = 0;

    /* --- CAT-MISS: op 5 catalogue of the name BEFORE the save.
     * Documented return: 0 = not found (fresh-disc contract). --- */
    blk_ptr((uint16_t)name);
    blk_zero();
    h = osfile(5, blk);
    putstr("CAT-MISS a=");
    puthex2(h);

    osfind_close(0);                          /* hygiene: close all */

    /* --- SAVE: op 0 save of [sbuf, sbuf+64) to FILEUTL
     * (filedemo SV0 field form). A is UNDEFINED after op 0 — no
     * value emitted. --- */
    blk_ptr((uint16_t)name);
    blk_addr(2, (uint16_t)rbuf);              /* load address (catalogue) */
    blk_addr(6, 0);                           /* exec = 0 */
    blk_addr(10, (uint16_t)sbuf);             /* start */
    blk_addr(14, (uint16_t)((uint16_t)sbuf + 64)); /* end = start+64 */
    (void)osfile(0, blk);
    putstr(" SAVE PATTERN");

    osfind_close(0);

    /* --- CAT-HIT: op 5 catalogue of the EXISTING file.
     * Documented return: 1 = found. --- */
    blk_ptr((uint16_t)name);
    blk_zero();
    h = osfile(5, blk);
    putstr(" CAT-HIT a=");
    puthex2(h);

    osfind_close(0);

    /* --- LOAD: op 255 load back into rbuf; exec field stays 0 ->
     * "use specified address" rule active (filedemo LD0 form). --- */
    blk_ptr((uint16_t)name);
    blk_zero();
    blk_addr(2, (uint16_t)rbuf);              /* load target: .bss */
    blk_addr(10, 0);                          /* start/len: host zero */
    blk_addr(14, (uint16_t)((uint16_t)rbuf + 64)); /* end field safe */
    (void)osfile(255, blk);
    putstr(" LOAD PATTERN");

    ok = 1;
    for (i = 0; i < 64; ++i) {
        if (rbuf[i] != sbuf[i])
            ok = 0;
    }
    putstr(" CMP R=");
    puthex2(ok);

    osfind_close(0);

    putstr(" DONE <<<BC-END>>>");
    fileutil_end();                           /* B-Em break point */
    return 0;
}