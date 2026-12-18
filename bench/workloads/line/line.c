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
 * CHECKSUM (D3): wrapping uint16 sum over the framebuffer region the fixed
 * line set can write — offsets 400..20479 (rows 5..255), walked AFTER the
 * bracket (outside the window). Rows 0..4 hold the MODE-2 marker-glyph zone
 * (MEASURED: the VDU pipeline renders oswrch characters as screen glyphs from
 * offset 0) and are excluded — sprite precedent: sum the DRAWN addresses only.
 * The oracle's framebuffer has those rows zero, so the restricted walk gives
 * the identical sum (BE78). The framebuffer is cleared at startup (outside
 * the window; VDU 22,2 also zeroes it — measured) so the final state is the
 * OR of the drawn lines — deterministic. OR is idempotent: re-drawing the
 * fixed line set each frame leaves the same final bytes, but the WORK
 * (Bresenham stepping + bit-set) is genuinely repeated per frame — that is
 * what the window measures. Broken/no-op drawing -> REJECT (§10 incorrect).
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
 * All y >= 5 (min 5 -> screen offset >= 400) so no line touches rows 0..4:
 * the MODE-2 marker-glyph zone (MEASURED M6-3b-3: oswrch glyphs occupy
 * offsets 0..~175 for the 22-char marker traffic; rows 0..4 excluded from
 * the checksum walk with margin). Covers both major axes, both slope signs,
 * and the diagonal edge cases. */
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

/* Integer Bresenham, all octants (classic error-term form). ORACLE-EXACT
 * structure (M6-3b-3 FIX): plot -> endpoint check -> step, matching
 * expected-gen.py exactly. The M6-3b-2 rewrite used while((x!=x1)||(y!=y1)),
 * which checks the condition BEFORE the plot and therefore SKIPPED each
 * line's endpoint pixel (MEASURED: that form checksums BDD8 = BE78 minus the
 * 10 endpoint bits; guest-form python simulation reproduces BDD8 exactly).
 * for(;;)+int converges on all 10 lines at -O2 AND -O0 (verified M6-3b-3) —
 * the M6-3b-2 "for(;;) infinite-loops under -O2 codegen" claim was never
 * reproducible: the original source was never committed (git history holds
 * only this rewrite), and the observed DC47 mismatch is fully explained by
 * the endpoint-skip + MODE-2 marker-glyph writes (see notes.md), not codegen.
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
    for (;;) {
        plot((uint16_t) x, (uint16_t) y);
        if ((x == (int) x1) && (y == (int) y1)) { break; }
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

    /* Checksum OUTSIDE the bracket (D3): walk the framebuffer region the
     * fixed line set CAN write — rows 5..255, offsets 400..20479 (min line
     * y = 5 -> offset >= 5*80 = 400). Rows 0..4 (offsets 0..399) are NEVER
     * drawn by the fixed line set, and they hold the MODE-2 marker-glyph
     * zone: the VDU pipeline renders oswrch characters as screen glyphs
     * from offset 0 (MEASURED M6-3b-3, dbg2 probe: 22 marker chars leave
     * offsets 0..~175 dirty, whole-screen delta 0x1E6F; VDU 22,2 itself
     * zeroes the screen, CKSW=0000). Walking only the drawn region follows
     * the sprite precedent ("sum over the blitted screen addresses",
     * robust-by-construction) and keeps the checksum oracle-matchable:
     * expected-gen.py's framebuffer has mem[0..399] = 0 (no line touches
     * those rows), so summing 400..20479 gives the SAME total as 0..20479 —
     * WB_CKS_EXPECT unchanged. Broken/no-op drawing -> sum 0 -> REJECT. */
    uint16_t sum = 0;
    for (i = 400; i < SCREEN_B; ++i) {
        sum = (uint16_t) (sum + scr[i]);
    }
    emit("LINE-CK=");
    emit_hex4(sum);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;      /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}