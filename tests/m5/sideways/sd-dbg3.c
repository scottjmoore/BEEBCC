/* BeebCC M5-2 debug probe 3 — multi-bank pseudo first-transfer quirk.
 * dbg2 established: banks 4+5 allocated, FIRST transfer at &0100 =>
 * read returns ZEROS; &0010 first => &0100 works. Bank-4-only: all OK.
 *   V0 first transfer at &0200
 *   V1 sequence &0010, &0200, &0100
 *   V2 &0100 twice (self-heal?)
 *   V3 &0100 len=1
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

static void mkw(uint8_t ctrl, uint16_t start, uint16_t len, uint16_t side)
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
    putstr(" aw=");
    puthex2(aw);
}

static void dump(const char *tag, uint16_t addr, uint16_t n)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
    uint16_t i;
    putstr(tag);
    for (i = 0; i < n; ++i)
        puthex2(p[i]);
    putstr("\r\n");
}

int main(void)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)SRC;
    uint16_t i;
    for (i = 0; i < 16; ++i)
        p[i] = (uint8_t)(i ^ 0x5Au);
    putstr("DBG3\r\n");
    oscli("*SRDATA 4\r");
    oscli("*SRDATA 5\r");

#if SDVAR == 0
    mkw(0xC0, SRC, 16, 0x0200); putstr(" W200\r\n");
    mkw(0x40, DST, 16, 0x0200); putstr(" R200\r\n");
    dump("D:", DST, 16);
#elif SDVAR == 1
    mkw(0xC0, SRC, 16, 0x0010); putstr(" W010\r\n");
    mkw(0x40, DST, 16, 0x0010); putstr(" R010\r\n");
    dump("D:", DST, 16);
    mkw(0xC0, SRC, 16, 0x0200); putstr(" W200\r\n");
    mkw(0x40, DST, 16, 0x0200); putstr(" R200\r\n");
    dump("D:", DST, 16);
    mkw(0xC0, SRC, 16, 0x0100); putstr(" W100\r\n");
    mkw(0x40, DST, 16, 0x0100); putstr(" R100\r\n");
    dump("D:", DST, 16);
#elif SDVAR == 2
    mkw(0xC0, SRC, 16, 0x0100); putstr(" W1a\r\n");
    mkw(0x40, DST, 16, 0x0100); putstr(" R1a\r\n");
    dump("D:", DST, 16);
    mkw(0xC0, SRC, 16, 0x0100); putstr(" W2a\r\n");
    mkw(0x40, DST, 16, 0x0100); putstr(" R2a\r\n");
    dump("D:", DST, 16);
#else
    mkw(0xC0, SRC, 1, 0x0100); putstr(" W101\r\n");
    mkw(0x40, DST, 1, 0x0100); putstr(" R101\r\n");
    dump("D:", DST, 1);
#endif
    putstr("DBG3 END\r\n");
    return 0;
}