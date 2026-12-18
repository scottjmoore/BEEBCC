/* BeebCC bench — M6-4a platform workload: MOS character output (PLAN §10,
 * docs/m6-plan.md D2 "MOS character output", D3 protocol).
 *
 * N characters via OSWRCH (oswrch -> VDU driver + RS423 under the harness
 * *FX2,1/*FX3,5 bootstrap). Fixed N via -DWB_N (meta WB_DEFS; default 4096).
 * PATTERN: pat(i) = 33 + ((i + (i >> 6)) & 0x3F) — deterministic,
 * PRINTABLE ASCII only (33..96); WIDTH-EXPLICIT (shift/add/AND only —
 * see pat() comment): keeps the captured stdout clean (no NUL/control
 * bytes — grep-binary-safe, RS423 verbatim; M6-2 grep carry-forward).
 *
 * METRIC: cycles per character. The measured window is the pure OSWRCH
 * emission loop — NO accumulator/store inside it (the loop cost IS the
 * MOS-character-output surface: VDU driver + RS423 transmit wait states,
 * both REAL guest cycles under -accurate — recorded in notes.md, like the
 * dfsread disc wait states).
 *
 * SETUP OVERHEAD (D3, brief): cycles before the first payload char =
 * C(BEGIN) - C(SETUP). MOSOUT-SETUP is emitted at program entry;
 * MOSOUT-BEGIN immediately before the loop. For this workload setup is
 * near-zero by design (OSWRCH path is established by the MOS boot chain —
 * outside every window); reported by the runner separately.
 *
 * CHECKSUM (oracle, brief: "fixed byte pattern; checksum = sum"): the
 * wrapping uint16 sum of pat(i) over i in 0..N-1, computed OUTSIDE the
 * bracket (D3) and emitted as MOSOUT-CK=<hex4>. expected-gen.py computes
 * the same value OFF-TARGET from the pattern definition (independent code
 * path; the guest never recomputes an expectation — it recomputes the
 * OBSERVED sum of its own emission formula). Byte-level emission fidelity
 * is verified runner-side: the payload captured between the BEGIN/DONE
 * markers in stdout is byte-summed independently (notes.md §5).
 *
 * WIDTHS (§9): uint16_t index/accumulator (native 6502 width, explicit
 * casts); uint8_t payload bytes.
 *
 * TIMING BOUNDARIES (D3): MOSOUT-SETUP (entry) / MOSOUT-BEGIN (pre-loop) /
 * MOSOUT-DONE (post-loop); window = C(DONE) - C(BEGIN) excludes boot, disc
 * I/O, setup markers and checksum output.
 * OUTPUT (oswrch only): MOSOUT-SETUP\r <N payload bytes> MOSOUT-DONE\r
 * MOSOUT-CK=<hex4>\r — COMPLETION GATE: &FEE2 write last (beebjit
 * -test-map; inert elsewhere; correctness does NOT depend on it).
 * INTERRUPT POLICY: as MOS leaves them (no bench-generated interrupts).
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_N
#define WB_N 4096
#endif

/* Deterministic printable-ASCII pattern (fixture definition — mirrored by
 * expected-gen.py; changes here REQUIRE regenerating the oracle).
 * WIDTH-EXPLICIT (M6-4a MEASURED lesson): the driver's unsigned-int
 * arithmetic wraps at 16 bits on model-b — the FIRST formulation
 * (33 + (37i mod 94)) mismatched the exact-arithmetic oracle from
 * i=1772, the first index where 37i exceeds 65535 (observed CK F7DE vs
 * oracle F834; wrap-mod-65536 recomputation reproduced F7DE exactly).
 * This pattern uses ONLY shift/add/AND — identical at every integer
 * width (max intermediate i + (i >> 6) = 4158 < 32767) and cheap on the
 * 6502: the measured window stays dominated by the OSWRCH/RS423 output
 * path, not by pattern arithmetic. */
static uint8_t pat(uint16_t i)
{
    return (uint8_t)(33u + ((uint16_t)(i + (uint16_t)(i >> 6)) & 0x3Fu));
}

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
    uint16_t i;
    uint16_t sum;

    emit("MOSOUT-SETUP\r");
    /* Setup: nothing beyond entry + marker. The OSWRCH path (VDU + RS423)
     * is MOS-established at boot — no per-workload I/O setup exists for
     * character output; setup_cyc = C(BEGIN) - C(SETUP) is reported
     * separately (near-zero by design). */

    emit("MOSOUT-BEGIN\r");

    /* --- measured region (D3 bracket): pure OSWRCH emission --- */
    for (i = 0; i < WB_N; i++) {
        oswrch(pat(i));
    }
    /* --- end of measured region --- */

    emit("MOSOUT-DONE\r");

    /* Checksum OUTSIDE the bracket (D3): wrapping uint16 sum of the
     * emitted pattern (observed value — runner compares vs oracle). */
    sum = 0;
    for (i = 0; i < WB_N; i++) {
        sum = (uint16_t) (sum + pat(i));
    }
    emit("MOSOUT-CK=");
    emit_hex4(sum);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;      /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}