/* BeebCC bench — M6-2 arithmetic workload: fixed-point Mandelbrot (PLAN §10).
 *
 * FIXED-POINT CHOICE (recorded, D3/§10 like-for-like): 8.8 — coordinates
 * are int16_t in 1/256 units (value V represents V/256); squares and
 * products use EXPLICIT int32_t intermediates (a square of a coordinate
 * near the escape radius cannot fit 16 bits; the 32-bit width is part of
 * the workload definition and is mirrored by the oracle). Escape radius:
 * |z|^2 > 4.0 — in product units (1/65536) that is 262144 = 4 << 16.
 *
 * INPUT (D3): fixed GRID_N x GRID_N grid (WB_GRID per side) over the real
 * and imaginary ranges [-2.0, 1.5] step 0.5 (cx_i = -512 + 128*i,
 * cy_j = -512 + 128*j in 8.8 units); MAXIT = WB_MAXIT iterations cap.
 * Deterministic; pure integer arithmetic (no floats anywhere).
 *
 * WIDTHS (§9): int16_t coordinates, int32_t intermediates, uint16_t
 * iteration counter/checksum. Signed right-shifts are ARITHMETIC (llvm
 * on 6502 emits asr; Python >> floors — identical semantics, recorded).
 * Bounds: at the escape check s2 <= 262144 => |x|,|y| <= 512; after an
 * update |x| <= 512^2>>8 + 512 = 1536 => squares <= 2,359,296 < 2^31 —
 * no int32 overflow (oracle asserts the same bound).
 *
 * RESULT (notes.md): results = WB_GRID^2 grid points. Checksum = wrapping
 * uint16 sum of per-point iteration counts, OUTSIDE the bracket (D3).
 * Oracle: bench/workloads/mandel/expected-gen.py (mirrors this loop
 * exactly, including the break-before-increment escape check).
 *
 * TIMING BOUNDARIES (D3): MANDEL-BEGIN/DONE bracket the grid loop only.
 * OUTPUT: MANDEL-BEGIN \r MANDEL-DONE \r MANDEL-CK=<hex4> \r (oswrch only).
 * COMPLETION GATE: &FEE2 write last (beebjit -test-map; inert elsewhere).
 * INTERRUPT POLICY: as MOS leaves them.
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_GRID
#define WB_GRID 8
#endif
#ifndef WB_MAXIT
#define WB_MAXIT 16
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
    emit("MANDEL-BEGIN\r");

    /* --- measured region (D3 bracket) --- */
    uint16_t total = 0;
    for (uint8_t j = 0; j < WB_GRID; j++) {
        for (uint8_t i = 0; i < WB_GRID; i++) {
            int16_t cx = (int16_t) (-512 + 128 * i);   /* -2.00 .. 1.50 */
            int16_t cy = (int16_t) (-512 + 128 * j);
            int16_t x = 0, y = 0;                      /* 8.8 coords */
            uint16_t it = 0;
            while (it < WB_MAXIT) {
                int32_t x2 = (int32_t) x * (int32_t) x;
                int32_t y2 = (int32_t) y * (int32_t) y;
                if (x2 + y2 > 262144) { break; }       /* |z|^2 > 4.0 (4<<16) */
                it++;
                int32_t xy = (int32_t) x * (int32_t) y;
                x = (int16_t) (((x2 - y2) >> 8) + cx); /* 8.8 update */
                y = (int16_t) (((xy >> 7) + cy));      /* 2xy >> 8 == xy >> 7 */
            }
            total = (uint16_t) (total + it);
        }
    }
    /* --- end of measured region --- */

    emit("MANDEL-DONE\r");

    emit("MANDEL-CK=");
    emit_hex4(total);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;               /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}