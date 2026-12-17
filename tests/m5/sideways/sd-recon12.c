/* BeebCC M5-2 recon fixture v12 — absolute mode on ROM-allocated banks.
 * All prior absolute-read attempts ran on *SRDATA-allocated (pseudo)
 * banks. MRM: *SRDATA = pseudo use, *SRROM = absolute use; banks are
 * ROM/absolute at power-up. Hypothesis: absolute transfers require the
 * bank to be in absolute (ROM) mode.
 *   V0 no alloc; write+read rid=04 side=&0000 len=16 -> compare
 *   V1 no alloc; write+read rid=04 side=&8000 len=16 -> compare
 *   V2 no alloc; write+read rid=&10 (W) side=&0000
 *   V3 no alloc; write+read rid=&11 (X) side=&8000
 *   V4 *SRDATA 4 then *SRROM 4 (mode switch — may kill guest) then
 *      write+read rid=04 side=&0000
 */
#include <stdint.h>
#include <bbc/mos.h>

#define SRC 0x4000u
#define DST 0x4100u
#define LEN 16u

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
    uint8_t rid = 0x04;
    uint16_t side = 0x0000;

    mark("SDR V12");
    putstr("VAR=");
    puthex2(SDVAR);
    putstr("\r\n");
    putstr("pres=");
    puthex2(osbyte(0x44, 0, 0));
    putstr(" use=");
    puthex2(osbyte(0x45, 0, 0));
    putstr("\r\n");

#if SDVAR == 0
    rid = 0x04; side = 0x0000;
#elif SDVAR == 1
    rid = 0x04; side = 0x8000;
#elif SDVAR == 2
    rid = 0x10; side = 0x0000;
#elif SDVAR == 3
    rid = 0x11; side = 0x8000;
#elif SDVAR == 4
    rid = 0x04; side = 0x0000;
    oscli("*SRDATA 4\r");
    oscli("*SRROM 4\r");
#endif

    fill_pat(SRC, LEN);
    mkblk(&w, 0x80, SRC, LEN, rid, side);
    mark("W1");
    aw = osword(0x42, &w);
    putstr("W1 aw=");
    puthex2(aw);
    putstr("\r\n");
    mkblk(&r, 0x00, DST, LEN, rid, side);
    mark("R1");
    aw = osword(0x42, &r);
    putstr("R1 aw=");
    puthex2(aw);
    putstr("\r\n");
    cmp_report("R1", LEN);
    mark("SDR END");
    return 0;
}