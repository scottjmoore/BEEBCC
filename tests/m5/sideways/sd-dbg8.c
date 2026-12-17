/* BeebCC M5-2 debug probe 8 — sd-bound sequence discrimination.
 * dbg7 T5 (A4,A5,prime,U16@&0100) MATCHES but sd-bound W3 (lib: A4+prime,
 * A5+re-prime, U16@&0100) FAILED. Prime = 1-byte W+R at &0010.
 *   V0 A4,P,A5,P,U16@100          (exact sd-bound, prime val 0x5A)
 *   V1 A4,P,A5,U16@100            (no re-prime after A5)
 *   V2 A4,P,A5,P,U16@100          (prime val 0)
 *   V3 A4,A5,P,U16@100            (T5 sanity)
 *   V4 A4,P,A5,P,U@100,U@200      (multi after double prime)
 *   V5 A4,P,A5,P,U@100,U@100      (repeat)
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

static void user_at(uint16_t off)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)SRC;
    volatile uint8_t *q = (volatile uint8_t *)(uintptr_t)DST;
    uint16_t i;
    int ok = 1;
    putstr("U");
    puthex2((uint8_t)(off >> 8));
    putstr(mkw(0xC0, SRC, 16, off) == 0x42 ? "w" : "!");
    puthex2(mkw(0x40, DST, 16, off));
    putstr(" ");
    for (i = 0; i < 16; ++i)
        if (p[i] != q[i]) { ok = 0; break; }
    putstr(ok ? "MATCH\r\n" : "MISMATCH\r\n");
}

int main(void)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)SRC;
    uint8_t prime_val = 0x5A;
    uint16_t i;

#if SDVAR == 2
    prime_val = 0x00;
#endif
    for (i = 0; i < 64; ++i)
        p[i] = (uint8_t)(i ^ 0x5Au);
    p[0] = prime_val;

    putstr("DBG8\r\n");

#if SDVAR == 1
    oscli("*SRDATA 4\r");
    do_prime();
    oscli("*SRDATA 5\r");
    user_at(0x0100);
#elif SDVAR == 3
    oscli("*SRDATA 4\r");
    oscli("*SRDATA 5\r");
    do_prime();
    user_at(0x0100);
#elif SDVAR == 4
    oscli("*SRDATA 4\r");
    do_prime();
    oscli("*SRDATA 5\r");
    do_prime();
    user_at(0x0100);
    user_at(0x0200);
#elif SDVAR == 5
    oscli("*SRDATA 4\r");
    do_prime();
    oscli("*SRDATA 5\r");
    do_prime();
    user_at(0x0100);
    user_at(0x0100);
#else
    oscli("*SRDATA 4\r");
    do_prime();
    oscli("*SRDATA 5\r");
    do_prime();
    user_at(0x0100);
#endif

    putstr("DBG8 END\r\n");
    return 0;
}