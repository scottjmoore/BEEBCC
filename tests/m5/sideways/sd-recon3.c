/* BeebCC M5-2 recon fixture v3 — &42 "Illegal parameter" bisection.
 * v2 confirmed: &44/&45 + *SRDATA allocation + *ROMS "RAM FF"; &42
 * REJECTED the documented-layout block (T1: le32 start, romid=4,
 * side=&0000). One field family varied at a time; each probe has its
 * own marker (BRK/error isolation). C0 = all-zero baseline.
 */
#include <stdint.h>
#include <bbc/mos.h>

#define SRC 0x4000u
#define DST 0x4100u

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

struct sd42 {
    uint8_t ctrl, sa0, sa1, sa2, sa3, len0, len1, romid, sd0, sd1;
};

static void blk_dump(const struct sd42 *b)
{
    const uint8_t *p = (const uint8_t *)b;
    int i;
    putstr(" blk=");
    for (i = 0; i < 10; ++i)
        puthex2(p[i]);
}

static void fill_pat(uint16_t addr, uint16_t n)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
    uint16_t i;
    for (i = 0; i < n; ++i)
        p[i] = (uint8_t)(i ^ 0x5A);
}

int main(void)
{
    struct sd42 b;
    uint8_t aw;
    volatile uint8_t *src = (volatile uint8_t *)(uintptr_t)SRC;
    volatile uint8_t *dst = (volatile uint8_t *)(uintptr_t)DST;
    uint16_t i;

    mark("SDR V3");
    (void)osbyte16(0x45, 0, 0);
    oscli("*SRDATA 4\r");
    oscli("*SRDATA 5\r");

    /* C0 (all-zero block) REMOVED after run3: "Illegal address" is FATAL
     * (program does not resume) — evidence kept in run3 capture. One
     * fatal variant per run from here on. */

    /* C1: romid=&10, side=&8000, start=LE32 */
    mark("C1 rid10-side8000");
    b.ctrl = 0x80; b.sa0 = 0x00; b.sa1 = 0x40; b.sa2 = 0; b.sa3 = 0;
    b.len0 = 0x10; b.len1 = 0; b.romid = 0x10; b.sd0 = 0x00; b.sd1 = 0x80;
    fill_pat(SRC, 16);
    aw = osword(0x42, &b);
    putstr("C1 aw=");
    puthex2(aw);
    blk_dump(&b);
    putstr("\r\n");

    /* C2: romid=4, side=&8000 */
    mark("C2 rid4-side8000");
    b.romid = 4;
    aw = osword(0x42, &b);
    putstr("C2 aw=");
    puthex2(aw);
    putstr("\r\n");

    /* C3: start=(lo,0,0,hi), romid=&10, side=&8000 */
    mark("C3 lohi4");
    b.romid = 0x10;
    b.sa1 = 0; b.sa2 = 0; b.sa3 = 0x40;
    aw = osword(0x42, &b);
    putstr("C3 aw=");
    puthex2(aw);
    putstr("\r\n");

    /* C4: start=LE32, romid=&10, side=&0000 */
    mark("C4 side0000");
    b.sa1 = 0x40; b.sa2 = 0; b.sa3 = 0;
    b.sd1 = 0x00;
    aw = osword(0x42, &b);
    putstr("C4 aw=");
    puthex2(aw);
    putstr("\r\n");

    /* C5: READ direction (ctrl=0x00) after a successful write? —
     * if C1-C4 all failed this probes read-mode validation alone. */
    mark("C5 read-mode");
    b.ctrl = 0x00; b.sd1 = 0x80;
    aw = osword(0x42, &b);
    putstr("C5 aw=");
    puthex2(aw);
    putstr("\r\n");

    /* C6: ditto start encoding (lo,lo,lo,hi), romid=&10, side=&8000 */
    mark("C6 ditto");
    b.ctrl = 0x80;
    b.sa0 = 0x00; b.sa1 = 0x00; b.sa2 = 0x00; b.sa3 = 0x40;
    aw = osword(0x42, &b);
    putstr("C6 aw=");
    puthex2(aw);
    putstr("\r\n");

    /* C7: pseudo mode (ctrl=0x40|0x80=0xC0), start=LE32, side=pseudo
     * &0000, romid=0 */
    mark("C7 pseudo");
    b.ctrl = 0xC0;
    b.sa0 = 0x00; b.sa1 = 0x40; b.sa2 = 0; b.sa3 = 0;
    b.romid = 0;
    b.sd0 = 0x00; b.sd1 = 0x00;
    aw = osword(0x42, &b);
    putstr("C7 aw=");
    puthex2(aw);
    putstr("\r\n");

    /* If a write succeeded anywhere, verify with a read-back + compare */
    mark("V1 verify");
    fill_pat(SRC, 16);
    (void)osword(0x42, &b); /* re-run last config */
    b.ctrl = 0x40;          /* read variant of C7 */
    b.sa0 = 0x00; b.sa1 = (uint8_t)(DST & 0xFF); b.sa2 = 0; b.sa3 = 0;
    b.sd0 = 0x00; b.sd1 = 0x00;
    aw = osword(0x42, &b);
    putstr("V1 aw=");
    puthex2(aw);
    for (i = 0; i < 16; ++i)
        if (src[i] != dst[i])
            break;
    putstr(i == 16 ? " MATCH\r\n" : " DIFF\r\n");

    mark("SDR END");
    return 0;
}
