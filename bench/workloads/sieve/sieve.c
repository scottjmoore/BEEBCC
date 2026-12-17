/* BeebCC bench — M6-2 arithmetic workload: Eratosthenes sieve (PLAN §10).
 *
 * Sieve of Eratosthenes over a WB_N-byte flag array in main RAM (bss;
 * zeroed at startup by .init.200 zero-bss — OUTSIDE the measured window).
 * Size parameter: WB_N via -DWB_N (meta WB_DEFS). Deterministic fixture;
 * no host input, no randomness.
 *
 * WIDTHS (§9): uint16_t loop variables / accumulator (native 6502 width,
 * explicit casts — no host-width promotion); uint8_t flags. The marking
 * inner loop is guarded by p < 256 so p*p can never wrap uint16 (p <= 255
 * -> p*p <= 65025); for p >= 256 no marking is correct anyway (p*p >= N
 * once N <= 65025). Inner index m stays < N + p < 4096 for WB_N = 2048 —
 * no uint16 wrap in m + p. Oracle: bench/workloads/sieve/expected-gen.py.
 *
 * RESULT (notes.md): results = number of primes found in [2, WB_N-1].
 * Checksum = wrapping uint16 sum of the primes found (explicit & 0xFFFF
 * semantics; emitted OUTSIDE the bracket, D3).
 *
 * TIMING BOUNDARIES (D3): SIEVE-BEGIN emitted immediately before the sieve,
 * SIEVE-DONE immediately after; window = C(DONE) - C(BEGIN) excludes MOS
 * boot, disc I/O, startup (bss zeroing) and checksum output I/O.
 *
 * OUTPUT (ASCII-only via oswrch — mos.h convention; no stdio):
 *   SIEVE-BEGIN \r SIEVE-DONE \r SIEVE-CK=<hex4> \r
 *
 * COMPLETION GATE (beebjit -test-map only; inert elsewhere — README §3.2):
 * last action writes 0xA5 to &FEE2; correctness does NOT depend on it.
 * INTERRUPT POLICY: as MOS leaves them (no bench-generated interrupts).
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_N
#define WB_N 2048
#endif

static uint8_t flags[WB_N];   /* bss: 0 = prime candidate, 1 = composite */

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
    emit("SIEVE-BEGIN\r");

    /* --- measured region (D3 bracket) --- */
    uint16_t primes = 0;
    uint16_t sum = 0;
    for (uint16_t p = 2; p < WB_N; p++) {
        if (flags[p]) { continue; }
        primes++;
        sum = (uint16_t) (sum + p);          /* uint16 wrap — explicit */
        if (p < 256) {                        /* p*p cannot wrap uint16 */
            uint16_t sq = (uint16_t) (p * p);
            if (sq < WB_N) {
                for (uint16_t m = sq; m < WB_N; m = (uint16_t) (m + p)) {
                    flags[m] = 1;
                }
            }
        }
    }
    /* --- end of measured region --- */

    emit("SIEVE-DONE\r");

    /* Checksum OUTSIDE the bracket (D3): wrapping sum of primes found. */
    emit("SIEVE-CK=");
    emit_hex4(sum);
    emit("\r");

    /* Completion gate (beebjit -test-map; inert elsewhere). */
    *(volatile uint8_t *) 0xFEE2 = 0xA5;

    /* Reached only if the gate is inert: -cycles budget stops the run. */
    for (;;) { }
    return 0;
}