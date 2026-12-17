/* BeebCC M5-2 recon fixture v5 — read-mode + sideways-address bisection.
 * v4 established: 2-byte field layout (+0 ctrl, +1/+2 start, +3/+4 len,
 * +5 romid, +6/+7 sideways, +8/+9 unused) ACCEPTED for write with
 * rid=&10, side=&0000 (VAR 2, aw=0x42, block unchanged); side=&8000
 * REJECTED (VAR 3 "Illegal parameter"); read with side=&0000 REJECTED
 * (VAR 2 R1 "Illegal address").
 *
 * Each variant: write (pattern SRC, 16 B) with variant params, then read
 * back (DST) with the same addressing, then compare. Params per SDVAR:
 *   F1 read-side=&8000 | F2 read-side=&0010 | F3 write-side=&0010
 *   F4 write-side=&3FF0 | F5 write-side=&4000 (past bank — expect rej)
 *   F6 write rid=04 | F7 write len=0 (zero-length)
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

int main(void)
{
    struct sd42 w, r;
    uint8_t aw;
    volatile uint8_t *src = (volatile uint8_t *)(uintptr_t)SRC;
    volatile uint8_t *dst = (volatile uint8_t *)(uintptr_t)DST;
    uint16_t i;
    int ok = 1;
    uint8_t wctrl = 0x80, rctrl = 0x00;
    uint8_t rid = 0x10;
    uint16_t wlen = LEN, rlen = LEN, wside = 0x0000, rside = 0x0000;

    mark("SDR V5");
    putstr("VAR=");
    puthex2(SDVAR);
    putstr("\r\n");
    oscli("*SRDATA 4\r");
    oscli("*SRDATA 5\r");

#if SDVAR == 1
    rside = 0x8000;
#elif SDVAR == 2
    wside = 0x0010; rside = 0x0010;   /* matching offsets: read-validity test */
#elif SDVAR == 3
    wside = 0x0010;
#elif SDVAR == 4
    wside = 0x3FF0;
#elif SDVAR == 5
    wside = 0x4000;
#elif SDVAR == 6
    rid = 0x04;
#elif SDVAR == 7
    wlen = 0; rlen = 0;
#endif

    fill_pat(SRC, wlen);
    mkblk(&w, wctrl, SRC, wlen, rid, wside);
    mark("W1");
    aw = osword(0x42, &w);
    putstr("W1 aw=");
    puthex2(aw);
    putstr("\r\n");

    if (wlen != 0) {
        mkblk(&r, rctrl, DST, rlen, rid, rside);
        mark("R1");
        aw = osword(0x42, &r);
        putstr("R1 aw=");
        puthex2(aw);
        putstr("\r\n");
        for (i = 0; i < LEN; ++i)
            if (src[i] != dst[i]) {
                ok = 0;
                break;
            }
        putstr(ok ? "MATCH\r\n" : "DIFF\r\n");
    }

    mark("SDR END");
    return 0;
}
