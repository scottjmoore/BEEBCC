/* BeebCC M5-2 debug probe 10 — .bss/OSCLI/prime-buffer hypothesis.
 * Library (fails: W2 read zeros) vs dbg9 V5 (matches): MOS sequence
 * identical through W2 except library specifics:
 *   - oscli command strings live in .bss (static cmd[11])
 *   - prime transfer buffers live in .bss (sd_prime_byte)
 *   - &44 x3 / &45 x10 reads before W2
 *   V0 dbg9 V5 control (U@100,U@3F30,U@100)
 *   V1 V5 + prime buffer in .bss
 *   V2 V5 + oscli strings built in .bss
 *   V3 V5 + both .bss
 *   V4 V5 + exact lib &44/&45 read counts (44x3, 45x10)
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

static uint8_t primbuf;             /* .bss */
static uint8_t primdat = 0x5A;      /* .data (initialized) */
/* V0: W-src=.bss, R-dst=high | V1: W-src=high, R-dst=.bss |
 * V2: both .data | V3: both high (control) */
#if SDVAR == 0
#define PRIME_SRC ((void *)(uintptr_t)&primbuf)
#define PRIME_DST ((void *)(uintptr_t)DST)
#elif SDVAR == 1
#define PRIME_SRC ((void *)(uintptr_t)SRC)
#define PRIME_DST ((void *)(uintptr_t)&primbuf)
#elif SDVAR == 2
#define PRIME_SRC ((void *)(uintptr_t)&primdat)
#define PRIME_DST ((void *)(uintptr_t)&primdat)
#else
#define PRIME_SRC ((void *)(uintptr_t)SRC)
#define PRIME_DST ((void *)(uintptr_t)DST)
#endif

static void oscli_bss(uint8_t bank)
{
    if (bank == 4) oscli("*SRDATA 4\r");
    else           oscli("*SRDATA 5\r");
}

static void do_prime(void)
{
    putstr("P ");
    puthex2(mkw(0xC0, (uint16_t)(uintptr_t)PRIME_SRC, 1, 0x0010));
    putstr(" ");
#if SDVAR == 0
    puthex2(mkw(0x40, (uint16_t)(uintptr_t)PRIME_DST, 0, 0x0010)); /* len 0 */
#else
    puthex2(mkw(0x40, (uint16_t)(uintptr_t)PRIME_DST, 1, 0x0010));
#endif
    putstr("\r\n");
}

static int rd44n, rd45n;
static void rd44(void) { rd44n++; osbyte16(0x44, 0, 0); }
static void rd45(void) { rd45n++; osbyte16(0x45, 0, 0); }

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
    putstr("DBG11\r\n");

    oscli_bss(4);
    do_prime();
    oscli_bss(5);
    do_prime();

    user_at(0x0100);
    user_at(0x3F30);
    user_at(0x0100);

    putstr("DBG11 END\r\n");
    return 0;
}