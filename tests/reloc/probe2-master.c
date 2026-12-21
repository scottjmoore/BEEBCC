/* BeebCC self-relocation probe 2 — Master 128 &0400-&0D7F clobber probe.
 *
 * recon docs/hardware/self-relocation-recon.md §9-2 (closes §7-7: "MOS stays
 * healthy after a standalone program clobbers &0400-&07FF ... NOT established
 * by recorded evidence") + the §9-2 discriminators (&0D80-&0D91 recorded
 * available vs &0D9F-&0DEF recorded extended vectors).
 *
 * Method: load at &E00 (above the clobber region), fill &0400-&0D7F with an
 * address-derived pattern, read back per 256-byte interval without MOS calls
 * in between, then restore the saved &0900-&09FF channel slice (Master
 * RS423 o/p buffer &0900-&09BF + speech/cassette o/p; the page slice covers
 * it) and emit the report. Discriminators and the risky EVS phase run LAST
 * (a MOS break there ends the run; everything reportable is already out).
 *
 * ORDERING IS EVIDENCE-CRITICAL: the full report (intervals + D80 + EVS1)
 * is emitted BEFORE the risky HA/EVS phases.
 *
 * Phases after the report:
 *   HA  — re-pattern the channel slice, emit under the FULL clobber
 *         (output-path health probe; loss = measurement).
 *   D80 — &0D80-&0D91 (18 bytes, ARM p79 "available for user programs")
 *         fill + read back — expect survival (recorded release).
 *   RISKY — emit P2-RISKY (last safe marker), clobber &0D9F-&0DEF (81 bytes,
 *         extended vector address set, ARM p79), then OSBYTE 168 (EVS start
 *         read — return-register semantics NOT documented in the available
 *         ARM excerpt; recorded raw lo/hi, caveat in verdict), then a full
 *         health burst (OSWRCH + OSBYTE &83). If MOS dies, output ends at
 *         or before P2-RISKY and the run's rc/timeout is the evidence that
 *         the region is live (rc=124 = hung-MOS evidence, never a pass).
 *
 * Trailing boot command PRINT "RET-OK" proves return-to-BASIC + MOS 3.20
 * health after exit (m5-1 precedent; boot chain carries *FX2,1/*FX3,5
 * because beebjit does NOT patch MOS 3.20).
 */
#include <stdint.h>
#include <bbc/mos.h>

#define FILL_LO 0x0400u
#define FILL_HI 0x0D7Fu
#define CH_LO   0x0900u   /* measurement-channel slice */
#define CH_HI   0x09FFu
#define D80_LO  0x0D80u
#define D80_HI  0x0D91u
#define EVS_LO  0x0D9Fu
#define EVS_HI  0x0DEFu

#define N_IV 10           /* &04 .. &0D (the &0D interval is partial: &0D00-&0D7F) */

static uint8_t ch_save[CH_HI - CH_LO + 1];
static uint16_t mism[N_IV];  /* uint16: full 256-byte clobber = 0x0100, uint8 would
                              * wrap to 0 = false "survived" */
static uint8_t first_off[N_IV];
static uint8_t d80_m;      /* mismatch count for &0D80-&0D91 (18 bytes, uint8 safe) */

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
    puts_("P2-START\r\n");

    uint16_t oshwm1 = osbyte16(0x83, 0, 0);
    puts_("P2-OSHWM1="); hex4(oshwm1); puts_("\r\n");

    for (uint16_t a = CH_LO; a <= CH_HI; ++a)
        ch_save[a - CH_LO] = *(uint8_t *)a;

    /* Fill &0400-&0D7F — no MOS calls in the loop. */
    for (uint16_t a = FILL_LO; a <= FILL_HI; ++a)
        *(uint8_t *)a = pat(a);

    /* Read back per interval, no MOS in between. The &0D interval covers
     * only the clobbered half &0D00-&0D7F (128 bytes). */
    for (uint16_t i = 0; i < N_IV; ++i) {
        uint16_t base = (uint16_t)(0x0400u + i * 0x100u);
        uint16_t len = (i == N_IV - 1) ? 0x80u : 0x100u; /* last = &0D00-&0D7F */
        uint16_t m = 0;
        uint8_t fo = 0;
        uint8_t have_fo = 0;
        for (uint16_t j = 0; j < len; ++j) {
            uint16_t a = (uint16_t)(base + j);
            if (*(uint8_t *)a != pat(a)) {
                ++m;
                if (!have_fo) { fo = (uint8_t)j; have_fo = 1; }
            }
        }
        mism[i] = m;
        first_off[i] = have_fo ? fo : 0;
    }

    /* Discriminator A: &0D80-&0D91 (recorded available) — fill + read back
     * (RAM only; reported after the channel restore). */
    {
        uint8_t m = 0;
        for (uint16_t a = D80_LO; a <= D80_HI; ++a)
            *(uint8_t *)a = pat(a);
        for (uint16_t a = D80_LO; a <= D80_HI; ++a)
            if (*(uint8_t *)a != pat(a)) ++m;
        d80_m = m;
    }

    /* Restore the channel, then emit the FULL report — evidence-critical. */
    for (uint16_t a = CH_LO; a <= CH_HI; ++a)
        *(uint8_t *)a = ch_save[a - CH_LO];
    puts_("P2-CH\r\n");

    for (uint16_t i = 0; i < N_IV; ++i) {
        uint16_t base = (uint16_t)(0x0400u + i * 0x100u);
        puts_("P2 I");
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

    puts_("P2-D80 m=");
    hex2(d80_m);
    puts_("\r\n");

    uint16_t oshwm2 = osbyte16(0x83, 0, 0);
    puts_("P2-OSHWM2="); hex4(oshwm2); puts_("\r\n");

    /* EVS start BEFORE the extended-vector clobber (OSBYTE 168 — return
     * register semantics undocumented in the available ARM excerpt; the
     * raw lo/hi pair is recorded, before-vs-after is the signal). */
    uint16_t evs1 = osbyte16(168, 0, 0);
    puts_("P2-EVS1="); hex4(evs1); puts_("\r\n");
    puts_("P2-REP-OK\r\n");

    /* --- risky phase 1: output-path health under the FULL clobber. --- */
    for (uint16_t a = CH_LO; a <= CH_HI; ++a)
        *(uint8_t *)a = pat(a);
    puts_("P2-HA\r\n");
    for (uint16_t a = CH_LO; a <= CH_HI; ++a)
        *(uint8_t *)a = ch_save[a - CH_LO];

    /* --- risky phase 2: last safe marker, then the EVS clobber. --- */
    puts_("P2-RISKY\r\n");
    for (uint16_t a = EVS_LO; a <= EVS_HI; ++a)
        *(uint8_t *)a = pat(a);

    uint16_t evs2 = osbyte16(168, 0, 0);
    puts_("P2-EVS2="); hex4(evs2); puts_("\r\n");

    /* Full health burst: OSWRCH (already proven by the line above) +
     * OSBYTE &83 (MOS variable read). */
    uint16_t oshwm3 = osbyte16(0x83, 0, 0);
    puts_("P2-HB OSHWM3="); hex4(oshwm3); puts_("\r\n");
    puts_("P2-OK\r\n");
    return 0;
}