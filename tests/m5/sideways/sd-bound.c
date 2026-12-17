/* BeebCC M5-2 boundary fixture — exercises lib/src/bbc-sideways.c against
 * the measured DFS SRAM 1.04 / MOS 3.20 contract (PLAN §8 M5 notes 3-5).
 *
 * Checks (all via the public API; aggregate verdict "FAILURES=<n>"):
 *   D  discovery: &44 == 0x0F, &45 == 0x00 at power-up (beebjit -master)
 *   R  reserve: bank 4 OK; re-reserve EALLOC (re-issue would be FATAL);
 *      bad bank EARG; bank 5 OK; &45 == 0x03
 *   Z  zero length: write/read len 0 => OK (nothing touched)
 *   W  round trip 16 B at 0x0100
 *   F  final usable byte: 0x3F3F len 1 (measured window max)
 *   H  header region: 0x0000 / 0x000F => EOVER
 *   O  overflow: 0x3F30+32, 0x3F40+1, 0x3F00+0x140, 0x3FF0+16 => EOVER
 *   B  banks: 5 => EBUSY (multi-bank pseudo broken); 8/0 => EARG; NULL => EARG
 *   C  copy: 0x100 -> 0x200 OK; overflow EOVER; header dst EOVER; bank 5 EBUSY
 *   X  restoration: after all rejected calls, prior data intact + new
 *      round trip OK (pre-validation => MOS never saw a bad request)
 *
 * B-Em breakpoint marker: sd_bound_done (infinite loop after output).
 */
#include <stdint.h>
#include <bbc/mos.h>
#include <bbc/sideways.h>

/* Buffers live ABOVE the .noinit stack (image ~9 KB + 0x800 stack => top
 * ~&463E; verify via .map after any lib change) and BELOW the MODE 7
 * screen (&7C00): &5000/&5010/&5100/&5110. */
#define SRC  0x5000u
#define SRC2 0x5010u
#define DST  0x5100u
#define DST2 0x5110u

volatile uint8_t sd_bound_spin;
void sd_bound_done(void)
{
    sd_bound_spin = 1;
    while (sd_bound_spin) { }
}

static uint16_t nfail;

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

static void putdec(uint16_t v)
{
    char buf[6];
    int i = 5;
    buf[5] = '\0';
    if (v == 0)
        buf[--i] = '0';
    while (v) {
        buf[--i] = (char)('0' + (v % 10u));
        v /= 10u;
    }
    putstr(&buf[i]);
}

static void dump_hex(const char *tag, uint16_t addr, uint16_t n)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
    uint16_t i;
    putstr(tag);
    for (i = 0; i < n; ++i)
        puthex2(p[i]);
    putstr("\r\n");
}

static void chk(const char *name, int got, int want)
{
    putstr(name);
    putstr(" rc=");
    putdec((uint16_t)got);
    putstr(" want=");
    putdec((uint16_t)want);
    if (got != want) {
        nfail++;
        putstr(" BAD");
    }
    putstr("\r\n");
}

static void fill_pat(uint16_t addr, uint16_t n)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
    uint16_t i;
    for (i = 0; i < n; ++i)
        p[i] = (uint8_t)(i ^ 0x5Au);
}

static int match(uint16_t a, uint16_t b, uint16_t n)
{
    volatile uint8_t *x = (volatile uint8_t *)(uintptr_t)a;
    volatile uint8_t *y = (volatile uint8_t *)(uintptr_t)b;
    uint16_t i;
    for (i = 0; i < n; ++i)
        if (x[i] != y[i])
            return 0;
    return 1;
}

int main(void)
{
    fill_pat(SRC, 16);
    fill_pat(SRC2, 16);

    putstr("SD-BOUND V2\r\n");

    /* D: discovery at power-up */
    chk("D1 present=0F", bbc_sd_present() == 0x0Fu, 1);
    chk("D2 alloc=00",   bbc_sd_alloc()   == 0x00u, 1);

    /* R: reserve */
    chk("R1 reserve4",   bbc_sd_reserve(4u), BBC_SD_OK);
    chk("R2 reserve4x",  bbc_sd_reserve(4u), BBC_SD_EALLOC);
    chk("R3 reserve3",   bbc_sd_reserve(3u), BBC_SD_EARG);
    chk("R3b reserve8",  bbc_sd_reserve(8u), BBC_SD_EARG);
    chk("R4 reserve5",   bbc_sd_reserve(5u), BBC_SD_OK);
    chk("R5 alloc=03",   bbc_sd_alloc() == 0x03u, 1);

    /* Z: zero length */
    chk("Z1 write0", bbc_sd_write(4u, 0x0100u, (const uint8_t *)(uintptr_t)SRC, 0u), BBC_SD_OK);
    chk("Z2 read0",  bbc_sd_read(4u, 0x0100u, (uint8_t *)(uintptr_t)DST, 0u),  BBC_SD_OK);

    /* W: round trip */
    chk("W1 write", bbc_sd_write(4u, 0x0100u, (const uint8_t *)(uintptr_t)SRC, 16u), BBC_SD_OK);
    chk("W2 read",  bbc_sd_read(4u, 0x0100u, (uint8_t *)(uintptr_t)DST, 16u),  BBC_SD_OK);
    chk("W3 match", match(SRC, DST, 16), 1);
    if (nfail > 0) {
        dump_hex("W3 SRC:", SRC, 16);
        dump_hex("W3 DST:", DST, 16);
    }

    /* F: final usable byte (measured window max) */
    chk("F1 final", bbc_sd_write(4u, 0x3F3Fu, (const uint8_t *)(uintptr_t)SRC, 1u), BBC_SD_OK);
    chk("F2 back",  bbc_sd_read(4u, 0x3F3Fu, (uint8_t *)(uintptr_t)DST, 1u),  BBC_SD_OK);
    chk("F3 match", match(SRC, DST, 1), 1);

    /* H: header region rejected */
    chk("H1 hdr0",  bbc_sd_write(4u, 0x0000u, (const uint8_t *)(uintptr_t)SRC, 1u), BBC_SD_EOVER);
    chk("H2 hdrF",  bbc_sd_write(4u, 0x000Fu, (const uint8_t *)(uintptr_t)SRC, 1u), BBC_SD_EOVER);

    /* O: overflow / crossing rejected */
    chk("O1 3F30+32", bbc_sd_write(4u, 0x3F30u, (const uint8_t *)(uintptr_t)SRC, 32u), BBC_SD_EOVER);
    chk("O2 3F40+1",  bbc_sd_write(4u, 0x3F40u, (const uint8_t *)(uintptr_t)SRC, 1u),  BBC_SD_EOVER);
    chk("O3 3F00+140",bbc_sd_write(4u, 0x3F00u, (const uint8_t *)(uintptr_t)SRC, 0x140u), BBC_SD_EOVER);
    chk("O4 3FF0+16", bbc_sd_write(4u, 0x3FF0u, (const uint8_t *)(uintptr_t)SRC, 16u), BBC_SD_EOVER);

    /* B: bank/arg errors (no MOS call — pre-validation) */
    chk("B1 read5",  bbc_sd_read(5u, 0x0100u, (uint8_t *)(uintptr_t)DST, 16u),  BBC_SD_EBUSY);
    chk("B2 write5", bbc_sd_write(5u, 0x0100u, (const uint8_t *)(uintptr_t)SRC, 16u), BBC_SD_EBUSY);
    chk("B3 read8",  bbc_sd_read(8u, 0x0100u, (uint8_t *)(uintptr_t)DST, 16u),  BBC_SD_EARG);
    chk("B4 read0",  bbc_sd_read(0u, 0x0100u, (uint8_t *)(uintptr_t)DST, 16u),  BBC_SD_EARG);
    chk("B5 null",   bbc_sd_read(4u, 0x0100u, NULL, 16u), BBC_SD_EARG);

    /* C: copy */
    fill_pat(SRC2, 16);
    chk("C1 setup",  bbc_sd_write(4u, 0x0200u, (const uint8_t *)(uintptr_t)SRC2, 16u), BBC_SD_OK);
    chk("C2 copy",   bbc_sd_copy(4u, 0x0200u, 4u, 0x0100u, 16u), BBC_SD_OK);
    chk("C2r src",   bbc_sd_read(4u, 0x0100u, (uint8_t *)(uintptr_t)DST, 16u),  BBC_SD_OK);
    chk("C2r dst",   bbc_sd_read(4u, 0x0200u, (uint8_t *)(uintptr_t)DST2, 16u), BBC_SD_OK);
    chk("C3 dst==src", match(DST, DST2, 16), 1);
    chk("C4 copyovf", bbc_sd_copy(4u, 0x3F30u, 4u, 0x0100u, 32u), BBC_SD_EOVER);
    chk("C5 cpypsrc", bbc_sd_copy(4u, 0x0200u, 4u, 0x000Fu, 1u),  BBC_SD_EOVER);
    chk("C6 copy5",   bbc_sd_copy(5u, 0x0200u, 4u, 0x0100u, 16u), BBC_SD_EBUSY);

    /* X: restoration — rejected calls never reached the MOS; data intact */
    chk("X0r 0100",  bbc_sd_read(4u, 0x0100u, (uint8_t *)(uintptr_t)DST, 16u),  BBC_SD_OK);
    chk("X1 0100 intact", match(SRC, DST, 16), 1);
    chk("X0r 3F3F",  bbc_sd_read(4u, 0x3F3Fu, (uint8_t *)(uintptr_t)DST, 1u),  BBC_SD_OK);
    chk("X2 3F3F intact", match(SRC, DST, 1), 1);
    chk("X3 rt2 w", bbc_sd_write(4u, 0x0150u, (const uint8_t *)(uintptr_t)SRC, 16u), BBC_SD_OK);
    chk("X4 rt2 r", bbc_sd_read(4u, 0x0150u, (uint8_t *)(uintptr_t)DST, 16u),  BBC_SD_OK);
    chk("X5 rt2 m", match(SRC, DST, 16), 1);

    putstr("FAILURES=");
    putdec(nfail);
    putstr("\r\nSD-BOUND END\r\n");
    sd_bound_done();
    return 0;
}