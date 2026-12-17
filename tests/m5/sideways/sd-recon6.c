/* BeebCC M5-2 recon fixture v6 — read-mode range discrimination.
 * v5 established: WRITE side=&0000 OK (rid 4 or &10), side=&3FF0/&4000/
 * &8000 rejected ("Illegal parameter" — overflow/range), len=0 OK,
 * side=&0010 write => OUTPUT CORRUPTION (0x85 flood — recorded, avoid).
 * READ: side=&0000 => "Illegal address"; side=&8000 => "Illegal
 * parameter". Hypothesis: read excludes the 16-byte ROM header
 * (side must be &0010-&3FFF); write to header region corrupts.
 *
 *   G0 write side=&0010 rid=&10, read side=&0010 -> compare (header-edge)
 *   G1 write side=&0100 rid=&10, read side=&0100 -> compare (clean base)
 *   G2 write side=&0010 rid=04           -> corruption isolation (rid?)
 *   G3 write side=&0000 rid=04 len=16, read side=&0010 -> header/write
 *      offset relation (does a &0000 write land at &0010?)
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

static uint8_t do42(struct sd42 *b)
{
    return osword(0x42, b);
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
    uint8_t rid = 0x10;
    uint16_t wside = 0x0010, rside = 0x0010;
    uint16_t wlen = LEN;

    mark("SDR V6");
    putstr("VAR=");
    puthex2(SDVAR);
    putstr("\r\n");
    oscli("*SRDATA 4\r");
    oscli("*SRDATA 5\r");

#if SDVAR == 0
    wside = 0x0010; rside = 0x0010; rid = 0x10;
#elif SDVAR == 1
    wside = 0x0100; rside = 0x0100; rid = 0x10;
#elif SDVAR == 2
    wside = 0x0010; rid = 0x04;          /* write-only corruption test */
#elif SDVAR == 3
    wside = 0x0000; rside = 0x0010; rid = 0x04;
#endif

    fill_pat(SRC, wlen);
    mkblk(&w, 0x80, SRC, wlen, rid, wside);
    mark("W1");
    aw = do42(&w);
    putstr("W1 aw=");
    puthex2(aw);
    putstr("\r\n");

#if SDVAR != 2
    mkblk(&r, 0x00, DST, LEN, rid, rside);
    mark("R1");
    aw = do42(&r);
    putstr("R1 aw=");
    puthex2(aw);
    putstr("\r\n");
    cmp_report("R1", LEN);
#endif

    mark("SDR END");
    return 0;
}
