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

#if SDVAR == 1 || SDVAR == 3
static uint8_t primbuf;            /* .bss prime buffer */
#define PRIME_SRC (&primbuf)
#define PRIME_DST (&primbuf)
#else
#define PRIME_SRC ((void *)(uintptr_t)SRC)
#define PRIME_DST ((void *)(uintptr_t)DST)
#endif

#if SDVAR == 2 || SDVAR == 3
static char cmd[11];               /* .bss command string */
static void oscli_bss(uint8_t bank)
{
    cmd[0] = '*'; cmd[1] = 'S'; cmd[2] = 'R'; cmd[3] = 'D';
    cmd[4] = 'A'; cmd[5] = 'T'; cmd[6] = 'A'; cmd[7] = ' ';
    cmd[8] = (char)('0' + bank);
    cmd[9] = '\r';
    cmd[10] = '\0';
    oscli(cmd);
}
#else
static void oscli_bss(uint8_t bank)
{
    if (bank == 4) oscli("*SRDATA 4\r");
    else           oscli("*SRDATA 5\r");
}
#endif

static void do_prime(void)
{
    putstr("P ");
    puthex2(mkw(0xC0, (uint16_t)(uintptr_t)PRIME_SRC, 1, 0x0010));
    putstr(" ");
    puthex2(mkw(0x40, (uint16_t)(uintptr_t)PRIME_DST, 1, 0x0010));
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
    if (SDVAR == 4) { rd44(); rd45(); }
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
    putstr("DBG10\r\n");

    oscli_bss(4);
    do_prime();
    oscli_bss(5);
    do_prime();

#if SDVAR == 4
    /* lib counts before first user transfer: 44 x1 (D1), 45 x9;
     * user_at adds 44+45 per call => first call: 44 x2, 45 x10 */
    rd44();
    for (i = 0; i < 9; ++i)
        rd45();
#endif

    user_at(0x0100);
    user_at(0x3F30);
    user_at(0x0100);

    putstr("DBG10 END\r\n");
    return 0;
}