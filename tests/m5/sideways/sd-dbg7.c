/* BeebCC M5-2 debug probe 7 — prime-length rule.
 * Matrix so far (alloc 4+5):
 *   W16+R16@&0010 prime, W16+R16@&0100 -> OK   [dbg2 V2]
 *   W1+R1@&0010 prime,  W1+R1@&0200   -> OK    [dbg6 Q3]
 *   W1+R1@&0010 prime,  W16+R16@&0100 -> FAIL  [sd-bound W3]
 *   W16@&0010 only,     W16+R16@&0100 -> FAIL  [dbg5 P2]
 * Theory: prime transfer length >= first user transfer length?
 *   T0 prime16, user 1@&0100      -> OK predicted
 *   T1 prime1,  user 16@&0200     -> FAIL predicted (Q3 was user 1)
 *   T2 prime1,  user 2@&0100      -> FAIL predicted
 *   T3 prime2,  user 16@&0100     -> FAIL predicted
 *   T4 prime16, user 64@&0100     -> FAIL predicted (strict theory)
 *   T5 prime1,  user 16@&0100 + DST hex dump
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

static uint16_t prime_len;
static uint16_t user_off;
static uint16_t user_len;

int main(void)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)SRC;
    volatile uint8_t *q = (volatile uint8_t *)(uintptr_t)DST;
    uint16_t i;
    uint8_t aw;
    int ok;

    prime_len = 1; user_off = 0x0100; user_len = 16;
#if SDVAR == 0
    prime_len = 16; user_len = 1;
#elif SDVAR == 1
    prime_len = 1; user_off = 0x0200; user_len = 16;
#elif SDVAR == 2
    prime_len = 1; user_len = 2;
#elif SDVAR == 3
    prime_len = 2; user_len = 16;
#elif SDVAR == 4
    prime_len = 16; user_len = 64;
#endif

    for (i = 0; i < 64; ++i)
        p[i] = (uint8_t)(i ^ 0x5Au);
    putstr("DBG7\r\n");
    oscli("*SRDATA 4\r");
    oscli("*SRDATA 5\r");

    aw = mkw(0xC0, SRC, prime_len, 0x0010);
    putstr("P W aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0x40, DST, prime_len, 0x0010);
    putstr("P R aw="); puthex2(aw); putstr("\r\n");

    aw = mkw(0xC0, SRC, user_len, user_off);
    putstr("U W aw="); puthex2(aw); putstr("\r\n");
    aw = mkw(0x40, DST, user_len, user_off);
    putstr("U R aw="); puthex2(aw); putstr("\r\n");

    ok = 1;
    for (i = 0; i < user_len; ++i)
        if (p[i] != q[i]) { ok = 0; break; }
    if (SDVAR == 5) {
        putstr("DST:");
        for (i = 0; i < 16; ++i)
            puthex2(q[i]);
        putstr("\r\n");
    }
    putstr(ok ? "MATCH\r\n" : "MISMATCH\r\n");
    putstr("DBG7 END\r\n");
    return 0;
}