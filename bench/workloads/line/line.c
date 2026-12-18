/* BeebCC bench — M6-3b graphics workload: MODE 2 1bpp Bresenham line drawing.
 *
 * KIND OF WORK: a fixed set of lines (predefined endpoints, all octants /
 * slopes) drawn with integer Bresenham into a 640x256 1bpp framebuffer, for
 * WB_FRAMES frames. The measured window is the per-frame line-drawing loop.
 * Direct screen-RAM writes; hardware pixel packing / VDU rendering NOT
 * claimed — the bit order within each byte is WORKLOAD-DEFINED (sprite/tile
 * precedent: direct RAM writes, not PLOT).
 *
 * MODE 2 geometry (derived, see notes.md): screen base &3000, 80 B/row,
 * 256 rows, 20,480 B total (PLAN §6 ceiling &3000 = first excluded address;
 * &8000-&3000 = 0x5000 = 20,480; b-em screenlen 0x5000 cross-check; sprite
 * workload PASS independently validates &3000/80/256). Pixel grid 640x256:
 * each screen byte holds 8 horizontal pixels (x>>3 = byte col, x&7 = bit).
 * Program self-switches to MODE 2 via VDU 22,2 BEFORE the BEGIN bracket.
 *
 * WIDTHS (§9): uint16 screen offsets/addresses; int16 Bresenham error term
 * and deltas (bounded — no overflow: |err| <= max(|dx|,|dy|) <= 639, so
 * 2*err <= 1278 fits int16); uint8 framebuffer bytes; explicit casts, no
 * host-width promotion.
 *
 * CHECKSUM (D3): wrapping uint16 sum over the FINAL 20,480-byte framebuffer
 * (row-major), walked AFTER the bracket (outside the window). The framebuffer
 * is cleared at startup (outside the window) so the final state is the OR of
 * the drawn lines — deterministic. OR is idempotent: re-drawing the fixed
 * line set each frame leaves the same final bytes, but the WORK (Bresenham
 * stepping + bit-set) is genuinely repeated per frame — that is what the
 * window measures. Broken/no-op drawing -> REJECT (§10 incorrect results).
 *
 * TIMING BOUNDARIES (D3): LINE-BEGIN immediately before the frame loop,
 * LINE-DONE immediately after; window excludes boot, disc I/O, the VDU mode
 * switch, the framebuffer clear and the checksum walk.
 *
 * OUTPUT (oswrch only): LINE-BEGIN \r LINE-DONE \r LINE-CK=<hex4> \r
 * COMPLETION GATE: &FEE2 write last (beebjit -test-map; inert elsewhere).
 * INTERRUPT POLICY: as MOS leaves them (no bench-generated interrupts).
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_FRAMES
#define WB_FRAMES 8
#endif

#define SCR_BASE   0x3000u  /* MODE 2 screen base (PLAN §6 ceiling) */
#define ROW_STRIDE 80u      /* 80 B/row (20,480 B / 256 rows) */
#define SCREEN_B   20480u   /* 80 * 256 */
#define PIX_W      640u     /* 80 B/row * 8 bits */

#define scr ((volatile uint8_t *)SCR_BASE)

/* Fixed line set — endpoints (x0,y0,x1,y1) in the 640x256 pixel grid.
 * All y >= 1 so no line touches screen-byte offsets 0..50 (the marker-output
 * cursor write zone; sprite/tile robustness precedent). Covers both major
 * axes, both slope signs, and the diagonal edge cases. */
static const uint16_t LINES[][4] = {
    { 10,  10, 630, 250 },  /* shallow positive (dx major) */
    { 630, 10,  10, 250 },  /* shallow negative (dx major) */
    { 50,  20, 200, 200 },  /* steep positive  (dy major) */
    { 590, 20, 440, 200 },  /* steep negative  (dy major) */
    { 10, 128, 630, 128 },  /* horizontal (+x) */
    { 320,   5, 320, 250 },  /* vertical (+y) */
    { 100, 250, 540,  10 },  /* medium negative */
    { 320, 128,  10,  10 },  /* diagonal-ish */
    {   5, 130, 635, 126 },  /* near-horizontal */
    { 200,  10, 440, 250 },  /* medium positive */
};
#define N_LINES (sizeof(LINES) / sizeof(LINES[0]))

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

/* Plot one pixel: set bit (x&7) of screen byte (y*80 + x>>3). Workload-defined
 * bit order; read-modify-write on the volatile framebuffer byte. */
static void plot(uint16_t x, uint16_t y)
{
    uint16_t addr = (uint16_t) (y * ROW_STRIDE + (x >> 3));
    scr[addr] = (uint8_t) (scr[addr] | (uint8_t) (1u << (x & 7u)));
}

/* Integer Bresenham, all octants (classic error-term form). Uses int (16-bit
 * signed on this target) for the stepping variables and a plain while loop —
 * a M6-3b-2 robustness fix: an earlier for(;;)+int16_t+(uint16_t)step-cast
 * form infinite-looped under -O2 codegen on line 0 even though the identical
 * logic converges off-target (verified: python oracle 620 steps for line 0).
 * Bounded: |err| <= max(|dx|,|dy|) <= 639, so 2*err <= 1278 fits int — no
 * 16-bit overflow. x/y stay in the 640x256 grid (no wrap). */
static void line(uint16_t x0, uint16_t y0, uint16_t x1, uint16_t y1)
{
    int dx = (int) x1 - (int) x0;
    int dy = (int) y1 - (int) y0;
    int sx = (dx >= 0) ? 1 : -1;
    int sy = (dy >= 0) ? 1 : -1;
    if (dx < 0) { dx = -dx; }          /* |dx| */
    if (dy < 0) { dy = -dy; }          /* |dy| */
    int err = dx - dy;
    int x = (int) x0;
    int y = (int) y0;
    while ((x != (int) x1) || (y != (int) y1)) {
        plot((uint16_t) x, (uint16_t) y);
        int e2 = 2 * err;
        if (e2 > -dy) { err -= dy; x += sx; }
        if (e2 <  dx) { err += dx; y += sy; }
    }
}

int main(void)
{
    uint16_t i;
    uint16_t f;

    /* MODE 2 switch (VDU 22,2) — setup, OUTSIDE the measured window. */
    oswrch(22);
    oswrch(2);

    /* Clear framebuffer — OUTSIDE the window; makes the final state the OR of
     * the drawn lines (deterministic, matches the zeroed oracle framebuffer). */
    for (i = 0; i < SCREEN_B; ++i) { scr[i] = 0; }

    emit("LINE-BEGIN\r");

    /* --- measured region (D3 bracket): draw the fixed line set per frame --- */
    for (f = 0; f < WB_FRAMES; ++f) {
        for (i = 0; i < (uint16_t) N_LINES; ++i) {
            line(LINES[i][0], LINES[i][1], LINES[i][2], LINES[i][3]);
        }
    }
    /* --- end of measured region --- */

    emit("LINE-DONE\r");

    /* Checksum OUTSIDE the bracket (D3): walk the final framebuffer. */
    uint16_t sum = 0;
    for (i = 0; i < SCREEN_B; ++i) {
        sum = (uint16_t) (sum + scr[i]);
    }
    emit("LINE-CK=");
    emit_hex4(sum);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;      /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}