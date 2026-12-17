/* BeebCC M5-2 recon fixture v10 — pseudo-limit discrimination + command
 * cross-check. Established: pseudo write OK side<=&3F3F (len=1) and
 * side=&3F10 len=16; REJ side=&3F40 len=16, &3FEF len=1, &3FF0 len=16.
 *   Q0 pseudo side=&3F40 len=1   -> side-only limit?
 *   Q1 pseudo side=&3F60 len=1
 *   Q2 pseudo side=&3F80 len=1
 *   Q3 pseudo side=&4000 len=16  -> bank-5 pseudo region (both banks
 *      allocated via *SRDATA 4/5)?
 *   Q4 *SRWRITE &4000+&10 &0010 + *SRREAD &4200+&10 &0010 -> compare
 *   Q5 *SRWRITE &4000+10 &0010 (decimal length syntax)
 */
#include <stdint.h>
#include <bbc/mos.h>

#define SRC 0x4000u
#define DST 0x4100u
#define DST2 0x4200u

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

static void cmp_report(const char *tag, uint16_t src, uint16_t dst,
                       uint16_t n)
{
    volatile uint8_t *a = (volatile uint8_t *)(uintptr_t)src;
    volatile uint8_t *b = (volatile uint8_t *)(uintptr_t)dst;
    uint16_t i;
    int ok = 1;
    for (i = 0; i < n; ++i)
        if (a[i] != b[i]) {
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
    uint16_t side = 0x3F40;
    uint16_t len = 1;

    mark("SDR V10");
    putstr("VAR=");
    puthex2(SDVAR);
    putstr("\r\n");
    oscli("*SRDATA 4\r");
    oscli("*SRDATA 5\r");

#if SDVAR == 0
    side = 0x3F40; len = 1;
#elif SDVAR == 1
    side = 0x3F60; len = 1;
#elif SDVAR == 2
    side = 0x3F80; len = 1;
#elif SDVAR == 3
    side = 0x4000; len = 16;
#endif

#if SDVAR <= 3
    fill_pat(SRC, len);
    mkblk(&w, 0xC0, SRC, len, 0, side);
    mark("W1");
    aw = osword(0x42, &w);
    putstr("W1 aw=");
    puthex2(aw);
    putstr("\r\n");
    if (len >= 16) {
        mkblk(&r, 0x40, DST, len, 0, side);
        mark("R1");
        aw = osword(0x42, &r);
        putstr("R1 aw=");
        puthex2(aw);
        putstr("\r\n");
        cmp_report("R1", SRC, DST, len);
    }
#elif SDVAR == 4
    fill_pat(SRC, 16);
    mark("X1");
    oscli("*SRWRITE &4000+&10 &0010\r");
    mark("X2");
    oscli("*SRREAD &4200+&10 &0010\r");
    cmp_report("X", SRC, DST2, 16);
#else
    fill_pat(SRC, 16);
    mark("X1");
    oscli("*SRWRITE &4000+10 &0010\r");
    mark("SDR END");
    return 0;
#endif

    mark("SDR END");
    return 0;
}