/* BeebCC M5-2 recon fixture v1 — sideways DISCOVERY + window + *SR* commands.
 * EXPERIMENTAL mapping evidence (recon §3 gap closure, PLAN §8 note 4).
 * RS423 output via *FX2,1/*FX3,5 boot chain (M5-1 pattern).
 *
 * Phases (each prints a marker BEFORE the risky part):
 *   P1 runtime vectors &0208/&020A/&020C (OSCLI/OSBYTE/OSWORD dispatch)
 *   P2 OSBYTE &44 (bank presence) + &45 (allocation) — NAUG §6.3.1
 *   P3 ROMSEL/ACCCON latch reads + window peeks &8000-&BFFF
 *   P4 *SR* commands: registration probe, SRDATA/SRROM, SRWRITE/SRREAD
 *      round-trip with known patterns (end-addr syntax: &hex, +len form)
 * OSWORD &42 probing is v2 (separate run — possible BRK isolation).
 */
#include <stdint.h>
#include <bbc/mos.h>

static void putstr(const char *s)
{
    while (*s)
        oswrch((uint8_t)*s++);
}

static void puthex(uint16_t v)
{
    static const char hx[] = "0123456789ABCDEF";
    char buf[5];
    int i;
    for (i = 0; i < 4; ++i)
        buf[i] = hx[(v >> (12 - 4 * i)) & 0xF];
    buf[4] = '\0';
    putstr(buf);
}

static void peek_dump(const char *tag, uint16_t addr, uint16_t n)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
    uint16_t i;
    putstr(tag);
    puthex(addr);
    putstr(":");
    for (i = 0; i < n; ++i) {
        putstr(" ");
        puthex(p[i]);
    }
    putstr("\r\n");
}

static uint16_t peek16(uint16_t addr)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
    return (uint16_t)(p[0] | ((uint16_t)p[1] << 8));
}

int main(void)
{
    uint8_t b44, b45;
    uint16_t sel;

    putstr("SDR V1\r\n");

    /* P1: runtime dispatch vectors */
    putstr("P1 VEC 0208=");
    puthex(peek16(0x0208));
    putstr(" 020A=");
    puthex(peek16(0x020A));
    putstr(" 020C=");
    puthex(peek16(0x020C));
    putstr("\r\n");

    /* P2: OSBYTE &44 / &45 (osbyte16: X = low byte of the result) */
    b44 = (uint8_t)osbyte16(0x44, 0, 0);
    b45 = (uint8_t)osbyte16(0x45, 0, 0);
    putstr("P2 PRES=");
    puthex(b44);
    putstr(" ALLOC=");
    puthex(b45);
    putstr("\r\n");

    /* P3: latch state + window peeks (reads only — safe) */
    sel = (uint16_t)(*(volatile uint8_t *)(uintptr_t)0xFE30);
    putstr("P3 SEL=");
    puthex(sel);
    putstr(" ACCCON=");
    puthex(*(volatile uint8_t *)(uintptr_t)0xFE34);
    putstr("\r\n");
    peek_dump("P3 WIN ", 0x8000, 8);
    peek_dump("P3 WIN ", 0x9000, 8);
    peek_dump("P3 WIN ", 0xA000, 8);
    peek_dump("P3 WIN ", 0xB000, 8);

    /* P4: *SR* commands. Markers before each (OSCLI exit caveat). */
    putstr("P4 CMD SRDATA4\r\n");
    oscli("*SRDATA 4\r");
    putstr("P4 CMD SRDATA5\r\n");
    oscli("*SRDATA 5\r");
    putstr("P4 CMD SRROM4\r\n");
    oscli("*SRROM 4\r");
    putstr("P4 CMD SRDATA4B\r\n");
    oscli("*SRDATA 4\r");

    /* Round-trip: pattern at &2000 (256 B), write to bank 4 @0, read back
     * to &2100, compare. Syntax per DFS help: end addrs may be +<length>. */
    {
        volatile uint8_t *src = (volatile uint8_t *)(uintptr_t)0x2000;
        volatile uint8_t *dst = (volatile uint8_t *)(uintptr_t)0x2100;
        uint16_t i;
        uint16_t cks = 0, ckd = 0, mism = 0;
        for (i = 0; i < 256; ++i)
            src[i] = (uint8_t)(i ^ 0x5A);
        putstr("P4 CMD SRWRITE\r\n");
        oscli("*SRWRITE &2000 +FF &0000 4\r");
        putstr("P4 CMD SRREAD\r\n");
        oscli("*SRREAD &2100 +FF &0000 4\r");
        for (i = 0; i < 256; ++i) {
            cks = (uint16_t)(cks + src[i]);
            ckd = (uint16_t)(ckd + dst[i]);
            if (src[i] != dst[i])
                ++mism;
        }
        putstr("P4 RT cks=");
        puthex(cks);
        putstr(" rds=");
        puthex(ckd);
        putstr(" mism=");
        puthex(mism);
        putstr("\r\n");
    }

    /* P5: bank presence re-check after *SR* churn (state restored?) */
    b44 = (uint8_t)osbyte16(0x44, 0, 0);
    b45 = (uint8_t)osbyte16(0x45, 0, 0);
    putstr("P5 PRES=");
    puthex(b44);
    putstr(" ALLOC=");
    puthex(b45);
    putstr("\r\n");
    putstr("SDR END\r\n");
    return 0;
}
