/* BeebCC M5-2 dbg12 — absorb-strategy discrimination for the low-prime
 * quirk (W3/X2 fix attempt). Harness: A4+A5 alloc, LOW prime (W1+R1 at
 * &0010, .bss buffers), then ABSORB variant, then U0100/U3F30/U0100.
 *   A0 absorb = W1+R1 at &0010 (second page-0 pair)
 *   A1 absorb = W16+R16 at &0100 (16B disarm, low scratch)
 *   A2 absorb = R1 at &0100 (read-only, low)
 *   A3 absorb = W1+R1 at &0100 (1B page-1 pair, low)
 *   A4 no absorb (control — expect U0100 fail)
 *   A5 high prime (control — expect all pass)
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef SDVAR
#define SDVAR 0
#endif
#define SRC 0x5000u
#define DST 0x5100u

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

static uint8_t mkw(uint8_t ctrl, uint16_t start, uint16_t len, uint16_t side)
{
    struct sd42 b;
    uint8_t aw;
    b.b[0] = ctrl;
    b.b[1] = (uint8_t)(start & 0xFF); b.b[2] = (uint8_t)(start >> 8);
    b.b[3] = (uint8_t)(len & 0xFF);   b.b[4] = (uint8_t)(len >> 8);
    b.b[5] = 0;
    b.b[6] = (uint8_t)(side & 0xFF);  b.b[7] = (uint8_t)(side >> 8);
    b.b[8] = 0; b.b[9] = 0;
    aw = osword(0x42, &b);
    return aw;
}

static uint8_t scr16[16];            /* .bss scratch (low) */

static void rt(uint16_t off, uint16_t len, void *buf)
{
    putstr("A");
    puthex2((uint8_t)(off >> 8));
    puthex2((uint8_t)off);
    putstr(" ");
    puthex2(mkw(0xC0, (uint16_t)(uintptr_t)buf, len, off));
    putstr(" ");
    puthex2(mkw(0x40, (uint16_t)(uintptr_t)buf, len, off));
    putstr("\r\n");
}

static void user_at(uint16_t off)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)SRC;
    volatile uint8_t *q = (volatile uint8_t *)(uintptr_t)DST;
    uint16_t i;
    int ok = 1;
    putstr("U");
    puthex2((uint8_t)(off >> 8));
    puthex2((uint8_t)off);
    puthex2(mkw(0xC0, SRC, 16, off));
    putstr(" ");
    puthex2(mkw(0x40, DST, 16, off));
    putstr(" ");
    for (i = 0; i < 16; ++i)
        if (p[i] != q[i]) { ok = 0; break; }
    putstr(ok ? "MATCH\r\n" : "MISMATCH\r\n");
}

int main(void)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)SRC;
    uint16_t i;

    for (i = 0; i < 64; ++i)
        p[i] = (uint8_t)(i ^ 0x5Au);
    putstr("DBG13\r\n");
    oscli("*SRDATA 4\r");
    oscli("*SRDATA 5\r");

    /* prime */
#if SDVAR == 5
    rt(0x0010, 1, (void *)(uintptr_t)SRC);      /* HIGH prime (control) */
#else
    rt(0x0010, 1, (void *)(uintptr_t)scr16);    /* LOW prime */
#endif

    /* absorb */
#if SDVAR == 0
    putstr("B0 ");
    puthex2(mkw(0x40, (uint16_t)(uintptr_t)scr16, 1, 0x0010));
    putstr("\r\n");
#elif SDVAR == 1
    putstr("B1 ");
    puthex2(mkw(0x40, (uint16_t)(uintptr_t)scr16, 16, 0x0010));
    putstr("\r\n");
#endif

#if SDVAR == 2
    /* B2: double-read user transfer at &0100 */
    {
        volatile uint8_t *q2 = (volatile uint8_t *)(uintptr_t)DST;
        uint16_t i2;
        int ok2 = 1;
        putstr("B2 ");
        puthex2(mkw(0xC0, SRC, 16, 0x0100));
        putstr(" ");
        puthex2(mkw(0x40, (uint16_t)(uintptr_t)DST, 16, 0x0100)); /* 1st (stale?) */
        putstr(" ");
        puthex2(mkw(0x40, (uint16_t)(uintptr_t)DST, 16, 0x0100)); /* 2nd */
        putstr("\r\n");
        for (i2 = 0; i2 < 16; ++i2)
            if (p[i2] != q2[i2]) { ok2 = 0; break; }
        putstr(ok2 ? "MATCH\r\n" : "MISMATCH\r\n");
    }
#else
    user_at(0x0100);
    user_at(0x3F30);
    user_at(0x0100);
#endif
    putstr("DBG13 END\r\n");
    return 0;
}