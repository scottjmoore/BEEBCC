/* BeebCC M5-2 debug probe 9 — OSBYTE &45 side-effect hypothesis.
 * sd-bound (lib: &44/&45 reads interleaved via reserve+sd_check) fails
 * first &0100 read (zeros); dbg8 V0 (same MOS sequence, NO &45 reads)
 * matches. Hypothesis: OSBYTE &45 (pseudo-use test) perturbs the DFS
 * 1.04 pseudo window.
 *   V0 A4,P,A5,P,&45,U16@100
 *   V1 A4,P,A5,P,&45 x4,U16@100
 *   V2 A4,P,A5,P,&44,&45,U16@100
 *   V3 A4,P,A5,P,U@100,U@3F30   (second page transfer)
 *   V4 A4,P,A5,P,&45,U@100,&45,U@3F3F
 *   V5 A4,P,A5,P,U@100,U@3F3F,U@100 (interleave pages)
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

static void do_prime(void)
{
    putstr("P ");
    puthex2(mkw(0xC0, SRC, 1, 0x0010));
    putstr(" ");
    puthex2(mkw(0x40, DST, 1, 0x0010));
    putstr("\r\n");
}

static void rd45(void)
{
    putstr("45=");
    puthex2((uint8_t)(osbyte16(0x45, 0, 0) & 0xFF));
    putstr(" ");
}

static void rd44(void)
{
    putstr("44=");
    puthex2((uint8_t)(osbyte16(0x44, 0, 0) & 0xFF));
    putstr(" ");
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
    putstr("DBG9\r\n");
    oscli("*SRDATA 4\r");
    do_prime();
    oscli("*SRDATA 5\r");
    do_prime();

#if SDVAR == 0
    rd45();
    user_at(0x0100);
#elif SDVAR == 1
    rd45(); rd45(); rd45(); rd45();
    user_at(0x0100);
#elif SDVAR == 2
    rd44(); rd45();
    user_at(0x0100);
#elif SDVAR == 3
    user_at(0x0100);
    user_at(0x3F30);
#elif SDVAR == 4
    rd45();
    user_at(0x0100);
    rd45();
    user_at(0x3F30);
#else
    user_at(0x0100);
    user_at(0x3F30);
    user_at(0x0100);
#endif

    putstr("DBG9 END\r\n");
    return 0;
}