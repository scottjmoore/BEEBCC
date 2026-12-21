/* BeebCC page-sweep probe — MOS-free clobber+survival test for ONE 256-byte page.
 *
 * Owner window decision (2026-12-21, EXPANDED scope): sweep every 256-byte page
 * from &0400 up to below each machine's default base (BBC B &1900 -> pages
 * &0400..&1800; Master &0E00 -> pages &0400..&0D00), testing whether each page
 * is inert for a contract-compliant standalone program. This supersedes the
 * narrower &0400-&06FF re-probe (cancelled by the owner same day).
 *
 * CONTRACT (the reason this re-probe exists): NO MOS service calls in the probe
 * at all — the prior wave's probe1/probe2 used OSWRCH to report, which made the
 * crash "clobber + output" and could not isolate the window itself. Here the
 * boot chain's trailing PRINT "RET-"+"OK" is the SOLE observation. The probe
 * clobbers page [SWEEP_PAGE, SWEEP_PAGE+0xFF], reads it back (verify writes
 * landed + memory readable), then RTS-exits via the standard entry/exit
 * contract (crt0 .after_main __exit_return: RTS to the *RUN caller — a plain
 * `return 0` from main, NOT a service call).
 *
 * SWEEP_PAGE is baked at compile time via -DSWEEP_PAGE=0xNN00 (one source,
 * per-page builds; driver passes -D through — verified). The probe's own
 * footprint stays at its load base (BBC B &1900 / Master &0E00), ABOVE the
 * sweep region; the runner verifies extent before launch.
 *
 * Verdict rests on SURVIVAL: RET-OK present + single boot (*RUN echo count 1)
 * = SAFE; re-boot (*RUN echo count >= 2) or missing RET-OK = LIVE/UNAVAILABLE.
 * The readback is INTERNAL (no MOS output channel to report it) — it exists to
 * force real memory access: a volatile target pointer + a volatile checksum
 * sink defeat compiler elimination of the clobber, so every page is genuinely
 * written and read. Structural caveats: NMI not exercised (no Break during the
 * run); a page that is ROM/hardware-mapped may survive a clobber that does not
 * land — the runner cross-references the recon memory map so "survived" is not
 * silently read as "writable RAM".
 */
#include <stdint.h>

#ifndef SWEEP_PAGE
#error "reprobe-page.c must be built with -DSWEEP_PAGE=0xNN00"
#endif

/* volatile target: writes/reads through it are never eliminated. */
volatile uint8_t *const tp = (volatile uint8_t *)SWEEP_PAGE;

/* volatile sink: forces the readback checksum to be computed and kept. */
volatile uint8_t sink;

int main(void) {
    /* Clobber the page with a non-trivial pattern (0xA5 ^ i varies per byte). */
    for (int i = 0; i < 256; i++) {
        tp[i] = (uint8_t)(0xA5 ^ (uint8_t)i);
    }
    /* Read the page back (all 256 bytes) — verify writes landed + readable.
     * Accumulate into a volatile sink so the reads are real, not optimised out.
     * No reporting: the verdict rests on survival (RET-OK from the boot chain). */
    uint8_t sum = 0;
    for (int i = 0; i < 256; i++) {
        sum ^= tp[i];
    }
    sink = sum;
    /* RTS-exit via the standard contract: return from main -> crt0
     * __exit_return -> RTS to the *RUN caller. No MOS service call. */
    return 0;
}