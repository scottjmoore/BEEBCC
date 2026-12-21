/* BeebCC bbc_reset() direct-call fixture — owner library addition
 * 2026-12-21 ("add a reset function to the library ... that jumps to
 * the machine's reset vector").
 *
 * NON-relocated build (lib convention: lib/src/bbc-reset.S compiled
 * into the link explicitly, as for bbc-lib.c/bbc-shadow.c). The program
 * prints markers, then calls bbc_reset() — jmp ($FFFC), the reset-vector
 * fetch. The machine MUST re-boot (MOS reset handler = clean
 * re-initialisation): the boot chain re-runs, *RUN echo count >= 2.
 *
 * Verdict: R2-START + R2-CALLING present; R2-DONE (after the call)
 * NEVER present — the call does not return. R2-DONE present = FAIL
 * (the reset vector did not transfer control).
 */
#include <stdint.h>
#include <bbc/mos.h>
#include <bbc/lib.h>

static void puts_(const char *s)
{
    while (*s)
        oswrch((uint8_t)*s++);
}

int main(void)
{
    puts_("R2-START ");
    puts_("R2-CALLING ");
    /* DRAIN DELAY (measured 2026-12-21, v3/v4 vs v6 probes): the reset
     * transition discards PENDING VDU output — markers emitted right
     * before bbc_reset() arrive truncated (5-6 chars) in the capture.
     * A short delay lets the output pipeline drain first. Program logic
     * is unaffected; this is a capture-fixture necessity, recorded. */
    for (volatile uint32_t i = 0; i < 20000u; ++i)
        ;
    bbc_reset();
    puts_("R2-DONE");   /* never reached */
    return 0;
}
