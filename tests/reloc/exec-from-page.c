/* BeebCC Phase-2 execution probe — JSR INTO a safe page, clean return.
 *
 * Companion to reprobe-page.c (clobber+survival). This proves code PLACED in a
 * selected safe page can actually be executed: a benign 6502 routine
 * (LDA #$2A; RTS — 3 bytes, position-independent, clobbers only caller-saved A)
 * is copied to EXEC_PAGE and JSR'd into via a function pointer. The routine RTS-es
 * back to the caller; main then returns via the standard entry/exit contract
 * (crt0 .after_main __exit_return -> RTS to the *RUN caller). NO MOS service calls.
 *
 * Success signal (same as the sweep): boot-chain RET-OK present + single boot.
 * If the JSR into EXEC_PAGE lands on garbage or faults, the RTS goes somewhere
 * bad -> no RET-OK. RET-OK present == execution-from-page round-trip worked.
 *
 * EXEC_PAGE baked via -DEXEC_PAGE=0xNN00. Footprint stays at the load base
 * (above the sweep region); only the 3-byte routine is copied into EXEC_PAGE.
 */
#include <stdint.h>

#ifndef EXEC_PAGE
#error "exec-from-page.c must be built with -DEXEC_PAGE=0xNN00"
#endif

/* Benign routine: LDA #$2A; RTS. Position-independent; no absolute refs. */
static const uint8_t routine[3] = { 0xA9, 0x2A, 0x60 };

/* volatile sink forces the readback to be real (not optimised out). */
volatile uint8_t sink;

int main(void) {
    /* Copy the routine into EXEC_PAGE (volatile target => writes land). */
    volatile uint8_t *tp = (volatile uint8_t *)EXEC_PAGE;
    for (int i = 0; i < 3; i++) {
        tp[i] = routine[i];
    }
    /* Read it back into a volatile sink (verify the copy landed). */
    uint8_t sum = 0;
    for (int i = 0; i < 3; i++) {
        sum ^= tp[i];
    }
    sink = sum;
    /* JSR into the page via a function pointer; the routine RTS-es back. */
    void (*fp)(void) = (void (*)(void))EXEC_PAGE;
    fp();
    /* Clean RTS-exit via the standard contract -> RET-OK. No MOS call. */
    return 0;
}