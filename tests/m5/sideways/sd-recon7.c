/* BeebCC M5-2 recon fixture v7 — pseudo-mode round trip + command
 * cross-check. Absolute-mode reads remain unexplained (v5/v6); banks
 * are *SRDATA-allocated = PSEUDO mode per MRM — pseudo transfer
 * (ctrl bit6=1) is the matching mode.
 *
 *   H0 pseudo write (ctrl=0xC0, side=pseudo &0010) + pseudo read
 *      (ctrl=0x40) round trip -> compare
 *   H1 pseudo write + *SRREAD COMMAND cross-check (oscli +<length>
 *      form, pseudo sidestart, no rom id) -> compare
 *   H2 pseudo write side=&3FF0 (bank-4 chunk FINAL byte) + read back
 *   H3 pseudo write side=&0000 (chunk start = header-excluded?)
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
    uint16_t side = 0x0010;

    mark("SDR V7");
    putstr("VAR=");
    puthex2(SDVAR);
    putstr("\r\n");
    oscli("*SRDATA 4\r");
    oscli("*SRDATA 5\r");

#if SDVAR == 1
    side = 0x0010;
#elif SDVAR == 2
    side = 0x3FF0;
#elif SDVAR == 3
    side = 0x0000;
#endif

    fill_pat(SRC, LEN);

    /* pseudo write: ctrl = 0xC0 (bit7 write-to-side, bit6 pseudo) */
    mkblk(&w, 0xC0, SRC, LEN, 0, side);
    mark("W1");
    aw = osword(0x42, &w);
    putstr("W1 aw=");
    puthex2(aw);
    putstr("\r\n");

#if SDVAR == 1
    /* command cross-check: *SRREAD <dst>+<len> <pseudo sidestart> */
    mark("X1");
    oscli("*SRREAD &4100+10 &0010\r");
    cmp_report("X1", LEN);
#else
    /* pseudo read-back: ctrl = 0x40 (bit7 clear read, bit6 pseudo) */
    mkblk(&r, 0x40, DST, LEN, 0, side);
    mark("R1");
    aw = osword(0x42, &r);
    putstr("R1 aw=");
    puthex2(aw);
    putstr("\r\n");
    cmp_report("R1", LEN);
#endif

    mark("SDR END");
    return 0;
}
