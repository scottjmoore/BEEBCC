/* BeebCC bench — M6-3a data-movement workload: block copy (memcpy-style) (PLAN §10).
 *
 * Byte-copy loop over a fixed WB_BSZ-byte source buffer (bss), filled at
 * startup OUTSIDE the measured window with the crc16-pattern fixture:
 *   src[i] = (uint8_t)((0x5C + 13*i + 7*(i>>8)) & 0xFF)
 * Low-byte wrap-invariance: intermediate uint16 wraps (13*i overflows for
 * i > 5040) CANNOT change the low byte (65536 % 256 == 0), so the guest
 * expression and the off-target oracle agree exactly. Recorded in notes.md.
 *
 * ALIGNMENT VARIANTS (§10 alignment sensitivity): both buffers are accessed
 * at base + WB_OFF (WB_OFF via -DWB_OFF; meta WB_DEFS). WB_OFF=0 is the
 * aligned variant; 1 and 3 are the offset variants. Relative src/dst
 * alignment is preserved; the ABSOLUTE page phase changes; -O2 may select
 * different addressing shapes per variant — the sensitivity is MEASURED
 * (cycle deltas between variants under identical settings), never assumed.
 *
 * WIDTHS (§9): uint16_t indices/accumulator (native 6502 width, explicit
 * casts — no host-width promotion); uint8_t buffer bytes.
 *
 * RESULTS (notes.md): results = WB_BSZ bytes copied.
 * CHECKSUM: wrapping uint16 sum of dst[off..off+BSZ-1] AFTER the copy,
 * emitted OUTSIDE the bracket (D3). Multiset/count/value fidelity verified;
 * intra-region position fidelity rests on the deterministic loop + oracle
 * (sum alone is position-blind — recorded honestly, notes.md).
 *
 * TIMING BOUNDARIES (D3): COPY0-BEGIN immediately before the copy loop,
 * COPY0-DONE immediately after; window excludes boot, disc I/O, startup
 * fixture fill, bss zeroing and checksum output.
 *
 * OUTPUT (oswrch only): COPY0-BEGIN \r COPY0-DONE \r COPY0-CK=<hex4> \r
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

static uint8_t src[WB_BSZ + 4];   /* bss; fixture filled at startup */
static uint8_t dst[WB_BSZ + 4];   /* bss; zeroed at startup; copy target */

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

/* Startup fixture fill — NOT part of the measured computation (D3). */
static void fill_src(void)
{
    for (uint16_t i = 0; i < WB_BSZ + 4; i++) {
        src[i] = (uint8_t) ((0x5C + 13 * i + 7 * (i >> 8)) & 0xFF);
    }
}

int main(void)
{
    fill_src();                               /* fixture setup: startup */
    emit("COPY0-BEGIN\r");

    /* --- measured region (D3 bracket) --- */
    for (uint16_t i = 0; i < WB_BSZ; i++) {
        dst[WB_OFF + i] = src[WB_OFF + i];    /* memcpy-style byte copy */
    }
    /* --- end of measured region --- */

    emit("COPY0-DONE\r");

    /* Checksum OUTSIDE the bracket (D3): sum of the copied dst bytes. */
    uint16_t sum = 0;
    for (uint16_t i = 0; i < WB_BSZ; i++) {
        sum = (uint16_t) (sum + dst[WB_OFF + i]);
    }
    emit("COPY0-CK=");
    emit_hex4(sum);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;      /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}
