/* BeebCC self-relocation probe 1 — BBC B &0800-&18FF clobber probe.
 *
 * recon docs/hardware/self-relocation-recon.md §9-1 (closes §7-2: "BBC B
 * has NO recorded release for &0800-&18FF ... must be MEASURED").
 *
 * Method (standalone-mode shape, per §9-1): load at &1900 (above the fill
 * region), fill &0800-&18FF with an address-derived pattern, read the
 * pattern back per 256-byte interval WITHOUT any MOS call in between
 * (pure C — survival is measured before any post-fill MOS activity), then
 * exercise the MOS output path with the FULL clobber still in place
 * ("P1-HA" burst — the &0900-&09FF RS423 o/p buffer slice — no recorded
 * release per recon §3 — is the measurement channel itself; it is saved,
 * temporarily restored for the report, and re-patterned for the HA probe).
 *
 * ORDERING IS EVIDENCE-CRITICAL: the full per-interval report is emitted
 * BEFORE the risky HA probe, so even if the HA probe hangs or is dropped
 * (MOS output path broken by the clobber), the interval-survival data is
 * already out. Then: restore the channel, P1-END proves output recovery,
 * return to BASIC -> PRINT "RET-OK" proves MOS/BASIC health after exit.
 *
 * Verdicts: INERT (all intervals survive + output path survived the full
 * clobber) / CLOBBERED (intervals rewritten — per-interval accounting) /
 * MOS-HEALTH-BROKEN (output lost or hung under clobber, or return path
 * broken) / UNAVAILABLE (run produced no measurable stream — never a pass).
 *
 * NMOS-6502 only (manifest cpu.rules); ASCII-only output via oswrch.
 */
#include <stdint.h>
#include <bbc/mos.h>

#define FILL_LO 0x0800u
#define FILL_HI 0x18FFu
#define CH_LO   0x0900u   /* measurement-channel slice (CFS/RS423 o/p buf) */
#define CH_HI   0x09FFu

#define N_IV 17           /* &08 .. &18 inclusive */

/* .bss — program RAM (&1900+), above the fill region; zeroed by crt0. */
static uint8_t ch_save[CH_HI - CH_LO + 1];
static uint16_t mism[N_IV];       /* mismatched-byte count per interval (uint16:
                                   * a FULL 256-byte-interval clobber = 256 = 0x0100,
                                   * which a uint8 would wrap to 0 = false "survived") */
static uint8_t first_off[N_IV];   /* first mismatch offset within interval */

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

static uint8_t pat(uint16_t a) { return (uint8_t)(a ^ 0x5Au); }

int main(void)
{
    puts_("P1-START\r\n");

    uint16_t oshwm1 = osbyte16(0x83, 0, 0);
    puts_("P1-OSHWM1="); hex4(oshwm1); puts_("\r\n");

    /* Save the measurement-channel slice before the fill. */
    for (uint16_t a = CH_LO; a <= CH_HI; ++a)
        ch_save[a - CH_LO] = *(uint8_t *)a;

    /* Fill the whole gap — no MOS calls in the fill loop. */
    for (uint16_t a = FILL_LO; a <= FILL_HI; ++a)
        *(uint8_t *)a = pat(a);

    /* Read back per 256-byte interval BEFORE any post-fill MOS call or
     * emit: survival data is captured with nothing having rewritten it
     * and no emit at risk (the channel slice is still patterned). */
    for (uint16_t i = 0; i < N_IV; ++i) {
        uint16_t base = (uint16_t)(0x0800u + i * 0x100u);
        uint16_t m = 0;
        uint8_t fo = 0;
        uint8_t have_fo = 0;
        for (uint16_t j = 0; j < 0x100u; ++j) {
            uint16_t a = (uint16_t)(base + j);
            if (*(uint8_t *)a != pat(a)) {
                ++m;
                if (!have_fo) { fo = (uint8_t)j; have_fo = 1; }
            }
        }
        mism[i] = m;
        first_off[i] = have_fo ? fo : 0;
    }

    /* Restore the measurement channel, then emit the FULL report — this
     * is the evidence-critical block; it must survive even if the HA
     * probe below breaks the output path. */
    for (uint16_t a = CH_LO; a <= CH_HI; ++a)
        *(uint8_t *)a = ch_save[a - CH_LO];
    puts_("P1-CH\r\n");

    for (uint16_t i = 0; i < N_IV; ++i) {
        uint16_t base = (uint16_t)(0x0800u + i * 0x100u);
        puts_("P1 I");
        hex2((uint8_t)(base >> 8));
        puts_(" m=");
        hex4(mism[i]);
        puts_(" f=");
        if (mism[i] == 0) {
            puts_("--");
        } else {
            hex2(first_off[i]);
        }
        puts_("\r\n");
    }

    uint16_t oshwm2 = osbyte16(0x83, 0, 0);
    puts_("P1-OSHWM2="); hex4(oshwm2); puts_("\r\n");
    puts_("P1-REP-OK\r\n");

    /* --- risky phase: full clobber is STILL in place (only the channel
     * slice was temporarily restored). Re-pattern it, then probe the MOS
     * output path under the clobber. If this hangs or is dropped, the
     * report above is already captured; the loss IS the measurement. --- */
    for (uint16_t a = CH_LO; a <= CH_HI; ++a)
        *(uint8_t *)a = pat(a);
    puts_("P1-HA\r\n");

    /* Restore the channel again; P1-END proves the output path recovered
     * (or that HA arrived — absence of both with rc=124 = hung MOS). */
    for (uint16_t a = CH_LO; a <= CH_HI; ++a)
        *(uint8_t *)a = ch_save[a - CH_LO];
    puts_("P1-END\r\n");
    return 0;
}