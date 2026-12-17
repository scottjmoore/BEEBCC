/* BeebCC M5-2 recon fixture v9 — pseudo boundary finals.
 *   M0 pseudo side=&3FEF len=1  (chunk FINAL byte; strict rule predicts rej)
 *   M1 pseudo side=&3FDF len=16 (ends &3FEE; strict rule predicts OK) + rb
 *   M2 pseudo side=&3FF0 len=16 rid=0 (bank-5 chunk start; H2 rej) ctrl
 *   M3 pseudo side=&3FF0 len=16 rid=1 (rid selects chunk?)
 */
#include <stdint.h>
#include <bbc/mos.h>

#define SRC 0x4000u
#define DST 0x4100u

#ifndef SDVAR
#define SDVAR 0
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

static void mark(const char *tag)
{
    putstr(tag);
    putstr("\r\n");
}

struct sd42 { uint8_t b[10]; };

static void fill_pat(uint16_t addr, uint16_t n)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
    uint16_t i;
    for (i = 0; i < n; ++i)
        p[i] = (uint8_t)(i ^ 0x5A);
}

static void mkblk(struct sd42 *b, uint8_t ctrl, uint16_t start,
                  uint16_t len, uint8_t rid, uint16_t side)
{
    b->b[0] = ctrl;
    b->b[1] = (uint8_t)(start & 0xFF);
    b->b[2] = (uint8_t)(start >> 8);
    b->b[3] = (uint8_t)(len & 0xFF);
    b->b[4] = (uint8_t)(len >> 8);
    b->b[5] = rid;
    b->b[6] = (uint8_t)(side & 0xFF);
    b->b[7] = (uint8_t)(side >> 8);
    b->b[8] = 0;
    b->b[9] = 0;
}

static void cmp_report(const char *tag, uint16_t n)
{
    volatile uint8_t *src = (volatile uint8_t *)(uintptr_t)SRC;
    volatile uint8_t *dst = (volatile uint8_t *)(uintptr_t)DST;
    uint16_t i;
    int ok = 1;
    for (i = 0; i < n; ++i)
        if (src[i] != dst[i]) {
            ok = 0;
            break;
        }
    putstr(tag);
    putstr(ok ? " MATCH\r\n" : " DIFF\r\n");
}

int main(void)
{
    struct sd42 w, r;
    uint8_t aw;
    uint16_t side;
    uint8_t rid = 0;
    uint16_t len = 16;

    mark("SDR V9");
    putstr("VAR=");
    puthex2(SDVAR);
    putstr("\r\n");
    oscli("*SRDATA 4\r");
    oscli("*SRDATA 5\r");

#if SDVAR == 0
    side = 0x3FEF; len = 1;
#elif SDVAR == 1
    side = 0x3FDF; len = 16;
#elif SDVAR == 2
    side = 0x3FF0; len = 16; rid = 0;
#else
    side = 0x3FF0; len = 16; rid = 1;
#endif

    fill_pat(SRC, len);
    mkblk(&w, 0xC0, SRC, len, rid, side);
    mark("W1");
    aw = osword(0x42, &w);
    putstr("W1 aw=");
    puthex2(aw);
    putstr("\r\n");

#if SDVAR == 1 || SDVAR == 3
    mkblk(&r, 0x40, DST, len, rid, side);
    mark("R1");
    aw = osword(0x42, &r);
    putstr("R1 aw=");
    puthex2(aw);
    putstr("\r\n");
    cmp_report("R1", len);
#endif

    mark("SDR END");
    return 0;
}
