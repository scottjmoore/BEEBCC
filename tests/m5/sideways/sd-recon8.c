/* BeebCC M5-2 recon fixture v8 — absolute-read final test + pseudo
 * boundary behaviour.
 *   K0 absolute write+read rid=04 side=&0100 -> compare (all prior
 *      absolute reads used rid=&10; MRM: rid 4-7 Master-specific)
 *   K1 pseudo write side=&3FE0 len=32 (crosses &3FEF/&3FF0 chunk
 *      boundary) -> record rejection
 *   K2 pseudo write side=&3FD0 len=32 (ends exactly at &3FEF = bank-4
 *      chunk FINAL byte) + read back -> compare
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

    mark("SDR V8");
    putstr("VAR=");
    puthex2(SDVAR);
    putstr("\r\n");
    oscli("*SRDATA 4\r");
    oscli("*SRDATA 5\r");

#if SDVAR == 0
    /* K0: absolute, rid=04 */
    fill_pat(SRC, 16);
    mkblk(&w, 0x80, SRC, 16, 0x04, 0x0100);
    mark("W1");
    aw = osword(0x42, &w);
    putstr("W1 aw=");
    puthex2(aw);
    putstr("\r\n");
    mkblk(&r, 0x00, DST, 16, 0x04, 0x0100);
    mark("R1");
    aw = osword(0x42, &r);
    putstr("R1 aw=");
    puthex2(aw);
    putstr("\r\n");
    cmp_report("R1", 16);
#elif SDVAR == 1
    /* K1: pseudo crossing chunk boundary */
    fill_pat(SRC, 32);
    mkblk(&w, 0xC0, SRC, 32, 0, 0x3FE0);
    mark("W1");
    aw = osword(0x42, &w);
    putstr("W1 aw=");
    puthex2(aw);
    putstr("\r\n");
#elif SDVAR == 2
    /* K2: pseudo final-byte boundary (ends at &3FEF) */
    fill_pat(SRC, 32);
    mkblk(&w, 0xC0, SRC, 32, 0, 0x3FD0);
    mark("W1");
    aw = osword(0x42, &w);
    putstr("W1 aw=");
    puthex2(aw);
    putstr("\r\n");
    mkblk(&r, 0x40, DST, 32, 0, 0x3FD0);
    mark("R1");
    aw = osword(0x42, &r);
    putstr("R1 aw=");
    puthex2(aw);
    putstr("\r\n");
    cmp_report("R1", 32);
#endif

    mark("SDR END");
    return 0;
}
