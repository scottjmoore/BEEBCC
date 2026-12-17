/* BeebCC M5-2 recon fixture v11 — pseudo boundary surface mapping.
 * Parameterised via -DSIDE / -DNLEN (pseudo write only, len>=16 also
 * reads back). Evidence so far:
 *   len=1 : side &3F11/&3F20/&3F30/&3F3F/&3F40/&3F60 OK; &3F80/&3FE0/
 *           &3FEF REJ
 *   len=16: side &3F10 OK (end &3F20); &3F40 (end &3F50) REJ
 *   len=17/32: &3FD0 REJ
 * Hypothesis: len>=16 -> side+len <= ~&3F4F; len<16 -> side <= ~&3F7F.
 *   T-probes below discriminate.
 */
#include <stdint.h>
#include <bbc/mos.h>

#define SRC 0x4000u
#define DST 0x4100u

#ifndef SIDE
#define SIDE 0
#endif
#ifndef NLEN
#define NLEN 16
#endif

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

int main(void)
{
    struct sd42 w, r;
    uint8_t aw;
    uint16_t side = SIDE;
    uint16_t len = NLEN;

    putstr("N side=");
    puthex2((uint8_t)(side >> 8));
    puthex2((uint8_t)side);
    putstr(" len=");
    puthex2((uint8_t)(len & 0xFF));
    putstr("\r\n");
    oscli("*SRDATA 4\r");

    w.b[0] = 0xC0;
    w.b[1] = 0x00; w.b[2] = 0x40;
    w.b[3] = (uint8_t)(len & 0xFF); w.b[4] = (uint8_t)(len >> 8);
    w.b[5] = 0x00;
    w.b[6] = (uint8_t)(side & 0xFF); w.b[7] = (uint8_t)(side >> 8);
    w.b[8] = 0; w.b[9] = 0;
    aw = osword(0x42, &w);
    putstr("N aw=");
    puthex2(aw);
    putstr(" OK\r\n");

#if NLEN >= 16
    r.b[0] = 0x40;
    r.b[1] = 0x00; r.b[2] = 0x41;
    r.b[3] = (uint8_t)(len & 0xFF); r.b[4] = (uint8_t)(len >> 8);
    r.b[5] = 0x00;
    r.b[6] = (uint8_t)(side & 0xFF); r.b[7] = (uint8_t)(side >> 8);
    r.b[8] = 0; r.b[9] = 0;
    aw = osword(0x43 == 0 ? 0x42 : 0x40, &r); /* pseudo read */
    putstr("R aw=");
    puthex2(aw);
    putstr("\r\n");
#endif
    return 0;
}