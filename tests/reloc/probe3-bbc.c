/* BeebCC self-relocation probe 3 — BBC B &0F00-&18FF content probe.
 *
 * recon docs/hardware/self-relocation-recon.md §9-3 (closes §7-5: "BBC B
 * &0F00-&18FF contents UNAVAILABLE ... identify what OSHWM=&1900 actually
 * covers ... &1900 may be state-dependent").
 *
 * Method: stock boot (imploded font state expected), load at &1900.
 *   1. OSHWM via OSBYTE &83 (expect &1900), explosion state via OSBYTE
 *      &B6 (BBC B: state returned in X; NAUG §13.1.6 — on Master &B6 is
 *      reallocated, so this read is model-b only).
 *   2. Per-page digest of &0F00-&18FF (10 pages: sum, nonzero count,
 *      first/last byte) — identifies whether the region is empty or holds
 *      content on a stock boot.
 *   3. SAFETY GATE before any explode: OSBYTE &B4 writes OSHWM (NAUG:
 *      <NEW>=(<OLD> AND Y) EOR X; value = MSB of a page-aligned address).
 *      Set the high byte to GATE_HI (&2c -> &2c00) and VERIFY via &83.
 *      Rationale: OSBYTE &14 explode allocates font data UPWARD FROM OSHWM
 *      (NAUG §6.6.3 table + "memory starting at OSHWM"), so exploding at
 *      stock OSHWM=&1900 would clobber this very program (loaded at &1900,
 *      extent incl. the 2 KiB .noinit software stack reaches ~&2be6 — measured
 *      via llvm-nm __stack in the ELF/map; the original ~&2400 estimate was
 *      too low and collided with the program's own stack reserve). The gate
 *      raises OSHWM to &2c00, the first page boundary clear of __stack, so
 *      the font zone starts above the program. GATE FAIL (readback < &2c00)
 *      -> explode phase recorded UNAVAILABLE, never attempted.
 *   4. Explode groups X=1..6 in sequence (each call's exit X = new OSHWM
 *      high byte, recorded per call), re-read OSHWM + &B6, re-digest
 *      &0F00-&18FF, and digest the new font zone (GATE_HI<<8 .. OSHWM3-1)
 *      to confirm font data landed at/above the raised OSHWM and NOT in
 *      &0F00-&18FF.
 * Trailing boot command PRINT "RET-"+"OK" -> RET-OK proves return + MOS health.
 */
#include <stdint.h>
#include <bbc/mos.h>

#define GATE_HI 0x2cu   /* OSHWM target high byte -> &2c00; VERIFY extent in
                        * the ELF/map before the run (font zone starts here).
                        * &2c00 = first page boundary ABOVE the program's
                        * __stack (~&2be6 incl. the fixed 2 KiB .noinit reserve)
                        * so the exploded font zone starts clear of program RAM. */
#define GATE_MIN 0x2c00u

static void puts_(const char *s) { while (*s) oswrch((uint8_t)*s++); }

static void hex2(uint8_t v)
{
    static const char H[] = "0123456789ABCDEF";
    oswrch((uint8_t)H[v >> 4]);
    oswrch((uint8_t)H[v & 0x0Fu]);
}

static void hex4(uint16_t v)
{
    hex2((uint8_t)(v >> 8));
    hex2((uint8_t)v);
}

/* One 256-byte page digest line: "<tag> <pg> s=<sum16> n=<nonzero> f=<first> l=<last>" */
static void digest_page(const char *tag, uint16_t base)
{
    uint16_t sum = 0;
    uint16_t nz = 0;
    uint8_t first = *(uint8_t *)base;
    uint8_t last = *(uint8_t *)(base + 0xFFu);
    for (uint16_t j = 0; j < 0x100u; ++j) {
        uint8_t b = *(uint8_t *)(base + j);
        sum = (uint16_t)(sum + b);
        if (b != 0) ++nz;
    }
    puts_(tag);
    puts_(" ");
    hex2((uint8_t)(base >> 8));
    puts_(" s=");
    hex4(sum);
    puts_(" n=");
    hex2((uint8_t)(nz >> 8));
    hex2((uint8_t)nz);
    puts_(" f=");
    hex2(first);
    puts_(" l=");
    hex2(last);
    puts_("\r\n");
}

int main(void)
{
    puts_("P3-START\r\n");

    uint16_t oshwm1 = osbyte16(0x83, 0, 0);
    puts_("P3-OSHWM1="); hex4(oshwm1); puts_("\r\n");

    /* Explosion state (read: X=0, Y=&FF -> value preserved; X out = state). */
    uint16_t st1 = osbyte16(0xB6, 0x00, 0xFF);
    puts_("P3-STATE="); hex2((uint8_t)st1); puts_("\r\n");

    /* Pre-explode digest of &0F00-&18FF (10 pages). */
    for (uint16_t p = 0; p < 10; ++p)
        digest_page("P3", (uint16_t)(0x0F00u + p * 0x100u));

    /* SAFETY GATE: raise OSHWM to &GATE_MIN via &B4, verify via &83. */
    osbyte(0xB4, (uint8_t)GATE_HI, 0x00);
    uint16_t oshwm2 = osbyte16(0x83, 0, 0);
    puts_("P3-GATE="); hex4(oshwm2);
    if ((uint16_t)oshwm2 >= (uint16_t)GATE_MIN) {
        puts_(" P3-GATE-OK\r\n");
    } else {
        puts_(" P3-GATE-FAIL\r\n");
        puts_("P3-OK\r\n");   /* explode phase UNAVAILABLE — not attempted */
        return 0;
    }

    /* Explode groups X=1..6; record each call's new-OSHWM-high-byte exit. */
    for (uint8_t x = 1; x <= 6; ++x) {
        uint16_t r = osbyte16(0x14, x, 0x00);
        puts_("P3-X");
        hex2(x);
        puts_("hi=");
        hex2((uint8_t)r);       /* low byte of result = X = new OSHWM hi */
        puts_("\r\n");
    }

    uint16_t oshwm3 = osbyte16(0x83, 0, 0);
    puts_("P3-OSHWM3="); hex4(oshwm3); puts_("\r\n");
    uint16_t st2 = osbyte16(0xB6, 0x00, 0xFF);
    puts_("P3-STATE2="); hex2((uint8_t)st2); puts_("\r\n");

    /* Post-explode re-digest of &0F00-&18FF — unchanged => the region is
     * NOT the explode font zone (font data went to/above the raised OSHWM). */
    for (uint16_t p = 0; p < 10; ++p)
        digest_page("P3B", (uint16_t)(0x0F00u + p * 0x100u));

    /* Digest the new font zone: GATE_MIN .. oshwm3-1 (whole pages). */
    {
        uint16_t fb = (uint16_t)GATE_MIN;
        while (fb < oshwm3) {
            digest_page("P3F", fb);
            fb = (uint16_t)(fb + 0x100u);
        }
        if (fb == (uint16_t)GATE_MIN) {
            puts_("P3F-NONE\r\n");   /* OSHWM3 did not rise — anomaly */
        }
    }

    puts_("P3-OK\r\n");
    return 0;
}