/* BeebCC M2 — escape fixture (P4-8): the keyboard-free &7D route on the
 * EXIT path (OSWORD2 cross-reference — landed measurements, NOT re-derived).
 *
 * OSWORD2 A6 (landed, run-5/6 — cited): OSBYTE &7D SETS the visible flag
 * (&FF.7=80) and OSWORD &00 HONOURS it WITHOUT a key press: C=1, y=00,
 * buffer untouched, no input consumed — NAUG §10.2 confirmed; the
 * keyboard-free escape measurement route WORKS (mos-bindings.md §8:
 * &7D is the keyboard-free route). This fixture uses that route for the
 * exit/BRK escape test (design decision 6): escape condition -> &00 exits
 * C=1 -> the fixture HANDLES it -> CLEAN NORMAL EXIT (return 0). The
 * keyboard path stays a documented gap (EMU#3b: synthetic X events dead).
 * A5 cross-ref (cited, not re-measured): RS423-received &1B is stored as
 * DATA by &00 (no termination; keyboard-only escape path).
 *
 * &7C anomaly (OSWORD2 open question): after a C=1 exit, &7C returned
 * CLRX=00 ("nothing to clear") while the flag read 80 — recorded
 * UNRESOLVED. This fixture measures &7C after the C=1 exit + the flag
 * state after &7C AND after &7E (clear+effects per mos-bindings §8) and
 * records all readings honestly (if the anomaly reproduces, it banks;
 * if not, the divergence is recorded — ADR 0003 both sides).
 *
 * Stream:
 *   ESC-BEGIN IFLAG=XX BRKV=XXXX E1 CLRX=XX FFPRE=XX E2 FFSET=XX
 *   E3 c=XX FFPOST=XX B=<16hex> E4 CLRAFTER=XX FF7C=XX E5 FF7E=XX ESC-DONE
 *
 * Y dimension: NOT part of the osword_ex C contract (mos.h — line length
 * must be captured by a fixture-local probe). OSWORD2 A6 measured y=00 on
 * the C=1 exit — CROSS-REFERENCED, not re-measured here (the fixture's
 * added value is the route + the clean-exit handling).
 */
#include <stdint.h>
#include <bbc/mos.h>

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
    uint8_t i;
    for (i = 0; i < 4; ++i) {
        uint8_t nib = (uint8_t)((v >> (12 - 4 * i)) & 0x0F);
        oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    }
}

static uint8_t *const escflag = (uint8_t *)0x00FF;   /* &FF, bit 7 = escape */

static uint8_t buf[8];
static uint8_t blk[5];              /* &00 block — osword.c layout:
                                     * +0/+1 buffer ptr, +2 max, +3 0, +4 &FF */

int main(void)
{
    uint8_t iflag0;
    uint8_t i;
    uint8_t c;
    uint16_t brkv0;
    uint16_t f;
    uint8_t *const brkv = (uint8_t *)0x0202;

    iflag0 = brk_iflag();
    brkv0 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);
    putstr("ESC-BEGIN IFLAG=");
    puthex2(iflag0);
    putstr(" BRKV=");
    puthex4(brkv0);

    /* E1: baseline — clear the escape condition, record the flag. */
    f = osbyte16(0x7C, 0, 0);
    putstr(" E1 CLRX=");
    puthex2((uint8_t)(f & 0xFF));
    putstr(" FFPRE=");
    puthex2((uint8_t)(*escflag & 0x80));

    /* E2: &7D SIMULATION (no key press) — set the visible flag. */
    (void)osbyte(0x7D, 0, 0);
    putstr(" E2 FFSET=");
    puthex2((uint8_t)(*escflag & 0x80));

    /* E3: &00 must HONOUR the simulated condition: C=1, y=00, buffer
     * untouched (EE-filled), no input consumed. */
    for (i = 0; i < 8; ++i)
        buf[i] = 0xEE;
    blk[0] = (uint8_t)((uint16_t)buf & 0xFF);
    blk[1] = (uint8_t)((uint16_t)buf >> 8);
    blk[2] = 8;                      /* max = 8 (OSWORD2 A4 semantics: DATA chars) */
    blk[3] = 0;
    blk[4] = 0xFF;
    f = osword_ex(0, blk);           /* hi = carry conversion (mos.h) */
    c = (uint8_t)((f >> 8) & 0x01);
    putstr(" E3 c=");
    puthex2(c);
    putstr(" FFPOST=");
    puthex2((uint8_t)(*escflag & 0x80));
    putstr(" B=");
    for (i = 0; i < 8; ++i)
        puthex2(buf[i]);

    /* E4: the OSWORD2 anomaly window — &7C after a C=1 exit. */
    f = osbyte16(0x7C, 0, 0);
    putstr(" E4 CLRAFTER=");
    puthex2((uint8_t)(f & 0xFF));
    putstr(" FF7C=");
    puthex2((uint8_t)(*escflag & 0x80));

    /* E5: &7E (clear + effects) — record the flag after it, then exit
     * cleanly (the escape handled on the exit path: return 0). */
    (void)osbyte(0x7E, 0, 0);
    putstr(" E5 FF7E=");
    puthex2((uint8_t)(*escflag & 0x80));
    putstr(" ESC-DONE");
    return 0;
}