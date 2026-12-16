/* BeebCC — minimal file example (P5; PLAN §7:188 "a minimal file
 * example"; design decision: the OSFILE control-block pattern proven by
 * tests/m2/osfile.c — blk_ptr/blk_addr field setters, CR-terminated
 * <=7-uppercase DFS name, osfind_close(0) hygiene between ops).
 *
 * ROUND TRIP: op 0 save of a 64-byte pattern buffer -> op 5 catalogue
 * of the existing file -> op 255 load back into a .bss buffer (exec
 * field 0 -> the "use specified address" rule, osfile.c LD0 precedent)
 * -> byte-compare verdict R=01/00.
 *
 * ERROR-PATH CONTRACT (bbc/mos.h): well-formed ops on an existing file
 * DO return (osfile.c SV0/LD0/C5E/EL6 measurements); LOAD-class ops can
 * terminate on malformed input — this fixture uses the well-formed
 * sequence only. If a token is missing from the capture, the run died
 * (recorded as FAIL, never reinterpreted).
 *
 * B-EM NOTE: the first debugger dump line (&7C00-&7C0F) is lost (glued
 * to the break-disassembly line, M1 caveat) — a 48-byte filler prefix
 * guarantees every asserted token starts at display byte >= 48, beyond
 * the lost line. filedemo_end() is the non-static B-Em break symbol
 * (reaches ELF as a T symbol at -O0 -fno-lto).
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   <48-byte filler><<<FILE-BEGIN>>> SV a=XX CL1 CT a=XX CL2 LD a=XX
 *   R=XX CL3 FD-DONE <<<FILE-END>>>
 * Asserted tokens (runner): the structural literals + " R=01" verdict;
 * the a= hex values are RECORDED (DFS-dependent, not contract).
 */
#include <stdint.h>
#include <bbc/mos.h>

/* B-Em break marker — non-static so it survives as an ELF symbol at
 * -O0 -fno-lto (launcher run_bem_case marker convention). */
void filedemo_end(void) {}

/* The 18-byte control block + field setters (osfile.c D4-derived
 * layout; tests/m2/osfile.c is the proven precedent). */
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

static void blk_zero(void)               /* clear fields +2..+17 */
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
    /* CR-terminated DFS name: <=7 characters, uppercase convention. */
    static const char name_fd[] = "FILEDEM\r";

    /* 48-byte filler (B-Em lost-first-line guard — see header). */
    putstr("0123456789ABCDEF0123456789ABCDEF01234567");

    putstr("<<<FILE-BEGIN>>> ");

    /* Pattern buffers: sbuf = source pattern; rbuf = load target (.bss,
     * NEVER &1900 — the running code lives there). */
    for (i = 0; i < 64; ++i)
        sbuf[i] = (uint8_t)('F' + (i % 26));
    for (i = 0; i < 64; ++i)
        rbuf[i] = 0;

    /* --- SV: op 0 save [sbuf, sbuf+64) to FILEDEM (osfile.c SV0 form) --- */
    blk_ptr((uint16_t)name_fd);
    blk_addr(2, (uint16_t)rbuf);         /* load address (catalogue) */
    blk_addr(6, 0);                      /* exec = 0 */
    blk_addr(10, (uint16_t)sbuf);        /* start = memory start */
    blk_addr(14, (uint16_t)((uint16_t)sbuf + 64));  /* end = start+64 */
    h = osfile(0, blk);
    putstr("SV a=");
    puthex2(h);

    osfind_close(0);                     /* hygiene: close all handles */
    putstr(" CL1");

    /* --- CT: op 5 catalogue of the EXISTING file (osfile.c C5E form;
     * documented A=1 per NAUG — recorded, not asserted) --- */
    blk_ptr((uint16_t)name_fd);
    blk_zero();
    h = osfile(5, blk);
    putstr(" CT a=");
    puthex2(h);

    osfind_close(0);
    putstr(" CL2");

    /* --- LD: op 255 load back into rbuf; exec field stays 0 ->
     * "use specified address" rule active (osfile.c LD0 form) --- */
    blk_ptr((uint16_t)name_fd);
    blk_zero();
    blk_addr(2, (uint16_t)rbuf);         /* load target: .bss */
    blk_addr(10, 0);                     /* start/len field: host-style zero */
    blk_addr(14, (uint16_t)((uint16_t)rbuf + 64));  /* end field safe */
    h = osfile(255, blk);
    putstr(" LD a=");
    puthex2(h);
    ok = 1;
    for (i = 0; i < 64; ++i) {
        if (rbuf[i] != sbuf[i])
            ok = 0;
    }
    putstr(" R=");
    puthex2(ok);

    osfind_close(0);
    putstr(" CL3");

    putstr(" FD-DONE <<<FILE-END>>>");
    filedemo_end();                      /* B-Em break point (end of work) */
    return 0;
}