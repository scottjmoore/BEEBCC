/* BeebCC bench — M6-1 measurement-chain probe (bench/README.md §2, §4).
 *
 * Trivial deterministic workload: a fixed-count 16-bit accumulate loop
 * (acc += i for i in 0..WB_ITER-1; uint16_t — native width, no divide
 * helpers, no heap). Purpose: validate the measurement chain END-TO-END
 * (build -> disc -> beebjit -> bracketed cycle window -> checksum verdict),
 * NOT to produce a meaningful performance number.
 *
 * TIMING BOUNDARIES (D3): PROBE-BEGIN is emitted immediately before the
 * measured region; PROBE-DONE immediately after. The runner cycle-measures
 * each marker independently via the -cycles budget surface; the measured
 * window = C(DONE) - C(BEGIN) excludes MOS boot, disc I/O and startup.
 *
 * OUTPUT (ASCII-only via oswrch — mos.h convention; no stdio):
 *   PROBE-BEGIN
 *   PROBE-DONE
 *   PROBE-CK=<hex4 checksum>
 * Checksum for WB_ITER=100: sum(0..99) = 4950 = 0x1356 (meta: WB_CKS_EXPECT).
 * ORDER MATTERS (D3): the checksum is emitted AFTER PROBE-DONE so it sits
 * OUTSIDE the measured bracket — the window C(DONE)-C(BEGIN) covers the
 * loop plus the fixed marker-emit overhead only, no payload I/O.
 *
 * COMPLETION GATE (README §3.2, beebjit -test-map only): the LAST action
 * writes 0xA5 to &FEE2 -> beebjit exits with value 0x434241; the runner
 * validates with `-test-map -expect 434241`. On any other platform the
 * write is inert (undecoded address); the trailing infinite loop is stopped
 * by the -cycles budget, so the probe never hangs. NOTE: &FEE2 is an
 * emulator instrumentation surface — NOT a real-hardware contract; M6-2/3
 * workloads must not depend on it for correctness, only for the gate.
 *
 * INTERRUPT POLICY: as MOS leaves them (no CLI changing IRQ state; no
 * bench-generated interrupts) — bench/README.md §2.5.
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_ITER
#define WB_ITER 100
#endif

static void emit(const char *s)
{
    while (*s) { oswrch((uint8_t) *s++); }
}

static void emit_hex4(uint16_t v)
{
    static const char H[] = "0123456789ABCDEF";
    oswrch((uint8_t) H[(v >> 12) & 0x0F]);
    oswrch((uint8_t) H[(v >> 8) & 0x0F]);
    oswrch((uint8_t) H[(v >> 4) & 0x0F]);
    oswrch((uint8_t) H[ v & 0x0F]);
}

int main(void)
{
    emit("PROBE-BEGIN\r");

    /* --- measured region (D3 bracket) --- */
    uint16_t acc = 0;
    for (uint16_t i = 0; i < WB_ITER; i++) {
        acc += i;                     /* 16-bit add: native, no helper */
    }
    /* --- end of measured region --- */

    emit("PROBE-DONE\r");

    /* Checksum OUTSIDE the bracket (D3: computation separate from I/O). */
    emit("PROBE-CK=");
    emit_hex4(acc);
    emit("\r");

    /* Completion gate (beebjit -test-map; inert elsewhere). */
    *(volatile uint8_t *) 0xFEE2 = 0xA5;

    /* Reached only if the gate is inert: -cycles budget stops the run. */
    for (;;) { }
    return 0;
}