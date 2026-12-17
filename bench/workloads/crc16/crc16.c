/* BeebCC bench — M6-2 arithmetic workload: CRC16 over a fixed buffer (PLAN §10).
 *
 * CRC-16/CCITT-FALSE: polynomial 0x1021 (MSB-first), init 0xFFFF, no
 * reflection, no final XOR. Recorded in meta + notes.md.
 *
 * INPUT (D3): fixed WB_N-byte buffer in main RAM (bss), filled at startup
 * by an EXPLICIT deterministic pattern BEFORE the measured window (fixture
 * setup = startup, outside the bracket): buf[i] = (0x5C + 13*i + 7*(i>>8))
 * & 0xFF. The same formula (with explicit target-width masking) is the
 * off-target oracle: bench/workloads/crc16/expected-gen.py.
 *
 * WIDTHS (§9): uint16_t CRC state, uint8_t buffer — every operation carries
 * explicit uint16_t casts; no host-width promotion assumptions. (crc ^
 * (byte << 8): byte <= 0xFF so the shifted value <= 0xFF00, fits uint16.)
 *
 * RESULT (notes.md): results = bytes processed (WB_N). Checksum = final
 * CRC uint16, emitted OUTSIDE the bracket (D3).
 *
 * TIMING BOUNDARIES (D3): CRC16-BEGIN before the CRC pass, CRC16-DONE
 * after; window excludes boot, disc I/O, startup (buffer fill) and output.
 *
 * OUTPUT: CRC16-BEGIN \r CRC16-DONE \r CRC16-CK=<hex4> \r (oswrch only).
 * COMPLETION GATE: &FEE2 write last (beebjit -test-map; inert elsewhere).
 * INTERRUPT POLICY: as MOS leaves them.
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_N
#define WB_N 1024
#endif

static uint8_t buf[WB_N];   /* bss; filled at startup (outside the bracket) */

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
static void fill(void)
{
    for (uint16_t i = 0; i < WB_N; i++) {
        buf[i] = (uint8_t) ((0x5C + 13 * i + 7 * (i >> 8)) & 0xFF);
    }
}

static uint16_t crc16_calc(const uint8_t *p, uint16_t n)
{
    uint16_t crc = 0xFFFF;                    /* CRC-16/CCITT-FALSE init */
    for (uint16_t i = 0; i < n; i++) {
        crc = (uint16_t) (crc ^ ((uint16_t) p[i] << 8));
        for (uint8_t b = 0; b < 8; b++) {
            if (crc & 0x8000) {
                crc = (uint16_t) ((crc << 1) ^ 0x1021);
            } else {
                crc = (uint16_t) (crc << 1);
            }
        }
    }
    return crc;
}

int main(void)
{
    fill();                                   /* fixture setup: startup */
    emit("CRC16-BEGIN\r");

    /* --- measured region (D3 bracket) --- */
    uint16_t crc = crc16_calc(buf, WB_N);
    /* --- end of measured region --- */

    emit("CRC16-DONE\r");

    /* Checksum OUTSIDE the bracket (D3). */
    emit("CRC16-CK=");
    emit_hex4(crc);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;      /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}