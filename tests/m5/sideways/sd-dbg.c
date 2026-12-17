/* BeebCC M5-2 debug probe — W3 mismatch at side &0100 (sd-bound W1-W3:
 * write/read returned OK but data mismatched; &3F3F len-1 round trip OK;
 * v7 H0 &0010 len-16 round trip OK). Dump both buffers in hex; compare
 * sides &0010 / &0100 / &0200.
 */
#include <stdint.h>
#include <bbc/mos.h>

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
    b.b[0] = ctrl;
    b.b[1] = (uint8_t)(start & 0xFF); b.b[2] = (uint8_t)(start >> 8);
    b.b[3] = (uint8_t)(len & 0xFF);   b.b[4] = (uint8_t)(len >> 8);
    b.b[5] = 0;
    b.b[6] = (uint8_t)(side & 0xFF);  b.b[7] = (uint8_t)(side >> 8);
    b.b[8] = 0; b.b[9] = 0;
    uint8_t aw = osword(0x42, &b);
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
    putstr("DBG\r\n");
    oscli("*SRDATA 4\r");

    mkw(0xC0, SRC, 16, 0x0010); putstr(" W10\r\n");
    mkw(0x40, DST, 16, 0x0010); putstr(" R10\r\n");
    dump("S:", SRC, 16);
    dump("D:", DST, 16);

    mkw(0xC0, SRC, 16, 0x0100); putstr(" W100\r\n");
    mkw(0x40, DST, 16, 0x0100); putstr(" R100\r\n");
    dump("S:", SRC, 16);
    dump("D:", DST, 16);

    mkw(0xC0, SRC, 16, 0x0200); putstr(" W200\r\n");
    mkw(0x40, DST, 16, 0x0200); putstr(" R200\r\n");
    dump("S:", SRC, 16);
    dump("D:", DST, 16);
    putstr("DBG END\r\n");
    return 0;
}