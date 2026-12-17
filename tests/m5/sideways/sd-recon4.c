/* BeebCC M5-2 recon fixture v4 — &42 variant bisection (one variant per
 * run; compile-time -DSDVAR=n). Errors are FATAL (program does not
 * resume — runs 3/3b), so variants cannot share a run. Each variant
 * makes ONE &42 write call (pattern at SRC, len 16), prints aw+block if
 * it returns, then a read-back + compare.
 *
 *   SDVAR 0: manual layout, start=LE32(lo,hi,0,0),  romid=&10, side=&0000
 *   SDVAR 1: manual layout, start=LE32,             romid=&10, side=&8000  (=run3b C1, control)
 *   SDVAR 2: 2-byte fields: +1/+2 start, +3/+4 len, +5 rid, +6/+7 side,
 *            +8/+9 zero (manual-numbering-artifact hypothesis), rid=&10, side=&0000
 *   SDVAR 3: as 2 but side=&8000
 *   SDVAR 4: manual layout, start=(lo,0,0,hi),      romid=&10, side=&8000
 *   SDVAR 5: manual layout, start=ditto(lo,lo,lo,hi), romid=&10, side=&8000
 *   SDVAR 6: manual layout, READ direction ctrl=0,  start=LE32(DST), rid=&10, side=&8000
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

static void puthex16(uint16_t v)
{
    puthex2((uint8_t)(v >> 8));
    puthex2((uint8_t)v);
}

static void mark(const char *tag)
{
    putstr(tag);
    putstr("\r\n");
}

struct sd42 {
    uint8_t b[10];
};

static void fill_pat(uint16_t addr, uint16_t n)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
    uint16_t i;
    for (i = 0; i < n; ++i)
        p[i] = (uint8_t)(i ^ 0x5A);
}

int main(void)
{
    struct sd42 w, r;
    uint8_t aw;
    volatile uint8_t *src = (volatile uint8_t *)(uintptr_t)SRC;
    volatile uint8_t *dst = (volatile uint8_t *)(uintptr_t)DST;
    uint16_t i;
    int ok = 1;

    mark("SDR V4");
    putstr("VAR=");
    puthex2(SDVAR);
    putstr("\r\n");
    oscli("*SRDATA 4\r");
    oscli("*SRDATA 5\r");

    /* write block */
#if SDVAR == 0
    { const uint8_t t[] = {0x80,0x00,0x40,0x00,0x00,0x10,0x00,0x10,0x00,0x00};
      for (i=0;i<10;++i) w.b[i]=t[i]; }
#elif SDVAR == 1
    { const uint8_t t[] = {0x80,0x00,0x40,0x00,0x00,0x10,0x00,0x10,0x00,0x80};
      for (i=0;i<10;++i) w.b[i]=t[i]; }
#elif SDVAR == 2
    { const uint8_t t[] = {0x80,0x00,0x40,0x10,0x00,0x10,0x00,0x00,0x00,0x00};
      for (i=0;i<10;++i) w.b[i]=t[i]; }
#elif SDVAR == 3
    { const uint8_t t[] = {0x80,0x00,0x40,0x10,0x00,0x10,0x00,0x80,0x00,0x00};
      for (i=0;i<10;++i) w.b[i]=t[i]; }
#elif SDVAR == 4
    /* start=&4001: (lo,0,0,hi) — lo=01 distinguishes from SDVAR 5 */
    { const uint8_t t[] = {0x80,0x01,0x00,0x00,0x40,0x10,0x00,0x10,0x00,0x80};
      for (i=0;i<10;++i) w.b[i]=t[i]; }
#elif SDVAR == 5
    /* start=&4001: ditto (lo,lo,lo,hi) */
    { const uint8_t t[] = {0x80,0x01,0x01,0x01,0x40,0x10,0x00,0x10,0x00,0x80};
      for (i=0;i<10;++i) w.b[i]=t[i]; }
#else /* SDVAR == 6: read direction */
    { const uint8_t t[] = {0x00,0x00,0x41,0x00,0x00,0x10,0x00,0x10,0x00,0x80};
      for (i=0;i<10;++i) w.b[i]=t[i]; }
#endif

    fill_pat(SRC, 16);
    mark("W1");
    aw = osword(0x42, &w);
    putstr("W1 aw=");
    puthex2(aw);
    putstr(" blk=");
    for (i = 0; i < 10; ++i)
        puthex2(w.b[i]);
    putstr("\r\n");

#if SDVAR != 6
    /* read-back block (same addressing, read direction) */
    r = w;
#if SDVAR == 2 || SDVAR == 3
    r.b[0] = 0x00;                       /* ctrl: read */
    r.b[1] = (uint8_t)(DST & 0xFF);
    r.b[2] = (uint8_t)(DST >> 8);
    r.b[3] = 0x10; r.b[4] = 0x00;        /* len */
    r.b[5] = 0x10;                       /* rid */
    r.b[6] = w.b[6]; r.b[7] = w.b[7];    /* side */
#elif SDVAR == 4
    r.b[0] = (uint8_t)(w.b[0] & 0x7F);
    r.b[1] = (uint8_t)(DST & 0xFF);
    r.b[2] = 0; r.b[3] = 0;
    r.b[4] = (uint8_t)(DST >> 8);
#elif SDVAR == 5
    r.b[0] = (uint8_t)(w.b[0] & 0x7F);
    r.b[1] = r.b[2] = r.b[3] = (uint8_t)(DST & 0xFF);
    r.b[4] = (uint8_t)(DST >> 8);
#else
    r.b[0] = (uint8_t)(w.b[0] & 0x7F);   /* clear bit7: read */
    r.b[1] = (uint8_t)(DST & 0xFF);
    r.b[2] = (uint8_t)(DST >> 8);
#endif
    mark("R1");
    aw = osword(0x42, &r);
    putstr("R1 aw=");
    puthex2(aw);
    putstr("\r\n");
    for (i = 0; i < 16; ++i)
        if (src[i] != dst[i]) {
            ok = 0;
            break;
        }
    putstr(ok ? "MATCH\r\n" : "DIFF\r\n");
#else
    mark("R1 (read-direction variant: compare via prior write absent)");
#endif

    mark("SDR END");
    return 0;
}
