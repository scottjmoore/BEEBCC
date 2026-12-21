/* BeebCC self-relocation probe 4 — page-one extent, MOS 1.20 vs 3.20.
 *
 * recon docs/hardware/self-relocation-recon.md §9-4 (closes §7-6: promote or
 * demote the §5 hypothesis "MOS 3.20 workspace uses more of page one than
 * MOS 1.20"; manifest note "MOS 3 workspace uses more of page one than
 * MOS 1.20" — ARM p77 records the page-0 &00D0-&00FF difference but the
 * page-1 extent delta is hypothesis-grade [H]).
 *
 * Method: the .init.040 helper (probe4-sp.S) runs at program entry BEFORE
 * crt0 — it captures the entry hardware SP (TSX) and snapshots pages
 * &0000-&00FF and &0100-&01FF into .noinit buffers. main() prints the
 * buffered snapshot: entry SP depth (page-1 usage at entry = &0200 - SP...
 * the stack grows down from the top of page 1, so a LOW SP = deep MOS/
 * caller stack usage) and the raw page contents for a byte-level diff
 * between MOS 1.20 (model-b build) and MOS 3.20 (master128 build).
 * Built twice: -mtarget=model-b (os12.rom) and -mtarget=master128
 * (mos3.20), same boot chain shape; the comparison is the measurement.
 *
 * Trailing boot command PRINT "RET-OK" proves return-to-BASIC health.
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Captured by probe4-sp.S at .init.040 (before crt0; .noinit survives). */
extern uint8_t p4_sp_save[2];
extern uint8_t p4_pg0_save[256];
extern uint8_t p4_pg1_save[256];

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

/* One page dump, teletext-safe: a header line (<= 32 cols) then 16 data
 * lines of EXACTLY 32 hex chars (16 bytes each). MODE 7 is 32 columns, so
 * no line may exceed 32 chars or the capture wraps and the byte diff breaks.
 * Rows are implicit in order (line 0 = lowest address of the page). */
static void dump_page(const char *tag, const uint8_t *buf)
{
    puts_(tag);
    puts_(" 00:\r\n");
    for (uint8_t row = 0; row < 16; ++row) {
        for (uint8_t col = 0; col < 16; ++col)
            hex2(buf[row * 16u + col]);
        puts_("\r\n");
    }
}

int main(void)
{
    puts_("P4-START\r\n");

    uint16_t sp = (uint16_t)p4_sp_save[0] | ((uint16_t)p4_sp_save[1] << 8);
    puts_("P4-SP=");
    hex4(sp);
    puts_(" P4-SP-DEPTH=");
    /* Page-1 bytes above SP are caller/MOS stack residue at entry: the
     * stack occupies &SP..&01FF region-wise; depth = &0200 - SP (0 if the
     * stack sits entirely below page 1 — e.g. SP < &0100). */
    if (sp >= 0x0200u)
        puts_("ABOVE-PG1");              /* stack entirely above page 1 */
    else if (sp >= 0x0100u)
        hex4((uint16_t)(0x0200u - sp));  /* page-1 bytes at/above SP */
    else
        puts_("BELOW-PG1");              /* stack entirely below page 1 */
    puts_("\r\n");

    dump_page("P4-0", p4_pg0_save);
    dump_page("P4-1", p4_pg1_save);

    puts_("P4-OK\r\n");
    return 0;
}