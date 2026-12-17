/* BeebCC M5-2 debug probe 5 — prime-size discrimination.
 * sd-bound with the lib's 1-byte &0010 prime: W3 (&0100 round trip)
 * MISMATCH; dbg2/dbg3 (16-byte &0010 write first): all OK.
 *   P0 1-byte prime (val 0), then &0100 round trip
 *   P1 1-byte prime (val 0x5A), then &0100 round trip
 *   P2 16-byte write &0010 (pattern), then &0100 round trip
 *   P3 1-byte prime, 16-byte write &0010, then &0100 round trip
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef SDVAR
#define SDVAR 0
#endif
#define SRC 0x4500u
#define DST 0x4600u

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

struct sd42 { uint8_t b[10]; };

static uint8_t mkw(uint8_t ctrl, uint16_t start, uint16_t len, uint16_t side)
{
    struct sd42 b;
    uint8_t aw;
    b.b[0] = ctrl;
    b.b[1] = (uint8_t)(start & 0xFF); b.b[2] = (uint8_t)(start >> 8);
    b.b[3] = (uint8_t)(len & 0xFF);   b.b[4] = (uint8_t)(len >> 8);
    b.b[5] = 0;
    b.b[6] = (uint8_t)(side & 0xFF);  b.b[7] = (uint8_t)(side >> 8);
    b.b[8] = 0; b.b[9] = 0;
    aw = osword(0x42, &b);
    return aw;
}

int main(void)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)SRC;
    volatile uint8_t *q = (volatile uint8_t *)(uintptr_t)DST;
    uint16_t i;
    uint8_t aw;
    int ok;
    for (i = 0; i < 16; ++i)
        p[i] = (uint8_t)(i ^ 0x5Au);
    putstr("DBG5\r\n");
    oscli("*SRDATA 4\r");
#if SDVAR != 1
    oscli("*SRDATA 5\r");
#endif

#if SDVAR == 0
    /* Q0: banks 4+5; 1B W+R prime at &0010; then &0100 16B round trip */
    aw = mkw(0xC0, SRC, 1, 0x0010); putstr("Q0 W1 aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0x40, DST, 1, 0x0010); putstr("Q0 R1 aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0xC0, SRC, 16, 0x0100); putstr("Q0 W16 aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0x40, DST, 16, 0x0100); putstr("Q0 R16 aw="); puthex2(aw); putstr("\r\n");
#elif SDVAR == 1
    /* Q1: bank-4 only; 1B W+R prime; then &0100 16B round trip */
    aw = mkw(0xC0, SRC, 1, 0x0010); putstr("Q1 W1 aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0x40, DST, 1, 0x0010); putstr("Q1 R1 aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0xC0, SRC, 16, 0x0100); putstr("Q1 W16 aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0x40, DST, 16, 0x0100); putstr("Q1 R16 aw="); puthex2(aw); putstr("\r\n");
#elif SDVAR == 2
    /* Q2: banks 4+5; 1B W+R prime; 16B W+R at &0010; then &0100 */
    aw = mkw(0xC0, SRC, 1, 0x0010); putstr("Q2 a aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0x40, DST, 1, 0x0010); putstr("Q2 b aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0xC0, SRC, 16, 0x0010); putstr("Q2 c aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0x40, DST, 16, 0x0010); putstr("Q2 d aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0xC0, SRC, 16, 0x0100); putstr("Q2 e aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0x40, DST, 16, 0x0100); putstr("Q2 f aw="); puthex2(aw); putstr("\r\n");
#else
    /* Q3: banks 4+5; 1B W+R prime; then &0200 1B round trip */
    aw = mkw(0xC0, SRC, 1, 0x0010); putstr("Q3 a aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0x40, DST, 1, 0x0010); putstr("Q3 b aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0xC0, SRC, 1, 0x0200); putstr("Q3 c aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0x40, DST, 1, 0x0200); putstr("Q3 d aw="); puthex2(aw); putstr("\r\n");
    ok = (p[0] == q[0]);
    putstr(ok ? "MATCH\r\n" : "MISMATCH\r\n");
    putstr("DBG5 END\r\n");
    return 0;
#endif

    putstr("DBG5 END\r\n");
    return 0;
}