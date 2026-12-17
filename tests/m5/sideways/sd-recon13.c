/* BeebCC M5-2 recon fixture v13 — pseudo-window bank binding.
 * Q3 showed pseudo &4000 write OK/read DIFF with banks 4+5; boundary
 * data confines clean pseudo I/O to side <= &3F3F (len>1). Question:
 * is the pseudo window hardwired to bank 4, or does it follow the
 * *SRDATA allocation? Also: osbyte results live in X/Y (A echoes the
 * call number) — verify &44/&45 via osbyte16.
 *   X0 *SRDATA 5 only; &44/&45 dump; pseudo &0010 round trip
 *   X1 *SRDATA 5 then *SRDATA 4; &45 dump; pseudo &0010 round trip
 *   X2 *SRDATA 4 only; &44/&45 dump; pseudo &0010 round trip (base)
 *   X3 *SRDATA 6 only; pseudo &0010 round trip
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

    mark("SDR V13");
    putstr("VAR=");
    puthex2(SDVAR);
    putstr("\r\n");
    putstr("pres=");
    puthex2((uint8_t)(osbyte16(0x44, 0, 0) & 0xFF));
    putstr(" use=");
    puthex2((uint8_t)(osbyte16(0x45, 0, 0) & 0xFF));
    putstr("\r\n");

#if SDVAR == 0
    oscli("*SRDATA 5\r");
#elif SDVAR == 1
    oscli("*SRDATA 5\r");
    oscli("*SRDATA 4\r");
#elif SDVAR == 2
    oscli("*SRDATA 4\r");
#elif SDVAR == 3
    oscli("*SRDATA 6\r");
#endif

    putstr("use2=");
    puthex2((uint8_t)(osbyte16(0x45, 0, 0) & 0xFF));
    putstr("\r\n");

    fill_pat(SRC, LEN);
    mkblk(&w, 0xC0, SRC, LEN, 0, 0x0010);
    mark("W1");
    aw = osword(0x42, &w);
    putstr("W1 aw=");
    puthex2(aw);
    putstr("\r\n");
    mkblk(&r, 0x40, DST, LEN, 0, 0x0010);
    mark("R1");
    aw = osword(0x42, &r);
    putstr("R1 aw=");
    puthex2(aw);
    putstr("\r\n");
    cmp_report("R1", LEN);
    mark("SDR END");
    return 0;
}