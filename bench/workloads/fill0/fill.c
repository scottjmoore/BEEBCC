/* BeebCC bench — M6-3a data-movement workload: block fill (memset-style) (PLAN §10).
 *
 * Constant-store loop over a fixed WB_BSZ-byte destination buffer (bss,
 * zeroed at startup by .init.200 — OUTSIDE the measured window):
 *   dst[off + i] = FILLVAL (0xA5) for i in 0..WB_BSZ-1.
 * memset semantics = constant value; the value is fixed, recorded here and
 * in meta/notes (no input fixture needed — dst starts zeroed).
 *
 * ALIGNMENT VARIANTS (§10 alignment sensitivity): the destination is
 * accessed at base + WB_OFF (WB_OFF via -DWB_OFF; meta WB_DEFS). WB_OFF=0
 * is the aligned variant; 1 is the offset variant. The ABSOLUTE page phase
 * changes; -O2 may select different addressing shapes — the sensitivity is
 * MEASURED (cycle delta between variants under identical settings), never
 * assumed.
 *
 * WIDTHS (§9): uint16_t index (native 6502 width, explicit casts — no
 * host-width promotion); uint8_t buffer bytes; uint16_t checksum accumulator.
 *
 * RESULTS (notes.md): results = WB_BSZ stores.
 * CHECKSUM: wrapping uint16 sum of dst[off..off+BSZ-1] AFTER the fill,
 * emitted OUTSIDE the bracket (D3) = (BSZ * FILLVAL) & 0xFFFF. For a
 * UNIFORM fill the sum verifies count/value, not exact positions (recorded
 * honestly, notes.md); position fidelity rests on the deterministic loop +
 * oracle. A broken/no-op fill yields sum 0 -> REJECT.
 *
 * TIMING BOUNDARIES (D3): FILL0-BEGIN immediately before the fill loop,
 * FILL0-DONE immediately after; window excludes boot, disc I/O, startup
 * bss zeroing and checksum output.
 *
 * OUTPUT (oswrch only): FILL0-BEGIN \r FILL0-DONE \r FILL0-CK=<hex4> \r
 * COMPLETION GATE: &FEE2 write last (beebjit -test-map; inert elsewhere —
 * correctness does NOT depend on it).
 * INTERRUPT POLICY: as MOS leaves them (no bench-generated interrupts).
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_BSZ
#define WB_BSZ 8192
#endif
#ifndef WB_OFF
#define WB_OFF 0
#endif

#define FILLVAL 0xA5   /* recorded constant — memset-style fill value */

static uint8_t dst[WB_BSZ + 4];   /* bss; zeroed at startup; fill target */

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
    emit("FILL0-BEGIN\r");

    /* --- measured region (D3 bracket) --- */
    for (uint16_t i = 0; i < WB_BSZ; i++) {
        dst[WB_OFF + i] = FILLVAL;           /* memset-style constant store */
    }
    /* --- end of measured region --- */

    emit("FILL0-DONE\r");

    /* Checksum OUTSIDE the bracket (D3): sum of the filled dst bytes. */
    uint16_t sum = 0;
    for (uint16_t i = 0; i < WB_BSZ; i++) {
        sum = (uint16_t) (sum + dst[WB_OFF + i]);
    }
    emit("FILL0-CK=");
    emit_hex4(sum);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;      /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}
