/* BeebCC bench — M6-3b graphics workload: MODE 4 tile-map fill + scroll-lite.
 *
 * KIND OF WORK: deterministic tile-map region filled with an 8x8-byte tile
 * pattern, then "scroll-lite" — the filled band shifted up one row per
 * frame (row copies + last-row clear). Both fill and shift are inside the
 * measured window. Direct screen-RAM writes; hardware pixel packing /
 * rendering NOT claimed (workload-defined byte layout).
 *
 * MODE 4 geometry (derived, see notes.md): screen base &5800, 40 B/row,
 * 256 rows, 10,240 B total (PLAN §6 ceiling &5800 = first excluded address;
 * &8000-&5800 = 0x2800; b-em screenlen 0x2800 cross-check). Program
 * self-switches to MODE 4 via VDU 22,4 BEFORE the BEGIN bracket (disc
 * !BOOT carries no MODE cmd — sprite-demo precedent).
 *
 * WIDTHS (§9): uint16 address arithmetic with explicit casts; uint8 tile/
 * screen bytes; no host-width promotion.
 *
 * CHECKSUM (D3): wrapping uint16 sum over the FINAL block region (32x40
 * addresses, row-major), walked AFTER the bracket (outside the window).
 * Min block offset = 16*40 = 640 — beyond the marker-output cursor write
 * zone (offsets ~0..50), so oswrch traffic cannot corrupt the checksum
 * region (robust-by-construction; empirical confirmation in run stdout).
 * Broken/no-op fill+shift -> REJECT (§10 incorrect results).
 *
 * TIMING BOUNDARIES (D3): TILE-BEGIN immediately before the frame loop,
 * TILE-DONE immediately after; window excludes boot, disc I/O, the VDU mode
 * switch, tile-pattern setup and the checksum walk.
 *
 * OUTPUT (oswrch only): TILE-BEGIN \r TILE-DONE \r TILE-CK=<hex4> \r
 * COMPLETION GATE: &FEE2 write last (beebjit -test-map; inert elsewhere).
 * INTERRUPT POLICY: as MOS leaves them (no bench-generated interrupts).
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_FRAMES
#define WB_FRAMES 8
#endif

#define SCR_BASE 0x5800u   /* MODE 4 screen base (PLAN §6 ceiling) */
#define ROW_STRIDE 40u     /* 40 B/row (10,240 B / 256 rows) */
#define TB_ROWS 32u
#define TB_COLS 40u
#define TB_R0 16u          /* block origin row */
#define TILE_W 8u
#define TILE_H 8u

#define scr ((volatile uint8_t *)SCR_BASE)

static uint8_t tile[TILE_W * TILE_H];   /* bss; filled at startup */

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

static uint16_t tb_base(void)
{
    /* M6-3b-2 FIX (tile CK=0000 REJECT root cause): scr[] is already based at
     * SCR_BASE (&5800), so the block origin must be the SCREEN-RELATIVE OFFSET
     * from it — NOT an absolute address. This previously returned
     * SCR_BASE + TB_R0*ROW_STRIDE (absolute &5A80); scr[rowbase+c] then
     * computed &5800 + &5A80 + off = &B280+ (>= &8000, outside RAM) -> writes
     * lost, checksum reads 0 -> TILE-CK=0000 (§10 REJECT). Offset 640 gives the
     * intended absolute origin SCR_BASE + 640 = &5A80 (MEASURED in tile.elf:
     * the buggy build stored via pointer 0xB280 = 0x5800 + 0x5A80). */
    return (uint16_t) (TB_R0 * ROW_STRIDE);
}

static void fill_block(uint16_t base)
{
    uint8_t r, c;
    for (r = 0; r < TB_ROWS; ++r) {
        uint16_t rowbase = base + (uint16_t) r * ROW_STRIDE;
        for (c = 0; c < TB_COLS; ++c) {
            uint8_t ti = (uint8_t) ((r % TILE_H) * TILE_W + (c % TILE_W));
            scr[rowbase + c] = tile[ti];
        }
    }
}

static void shift_up(uint16_t base)
{
    uint8_t r, c;
    /* shift band up one row: forward copy (src row read before overwrite) */
    for (r = 0; r + 1 < TB_ROWS; ++r) {
        uint16_t src = base + (uint16_t) (r + 1) * ROW_STRIDE;
        uint16_t dst = base + (uint16_t) r * ROW_STRIDE;
        for (c = 0; c < TB_COLS; ++c) { scr[dst + c] = scr[src + c]; }
    }
    uint16_t last = base + (uint16_t) (TB_ROWS - 1) * ROW_STRIDE;
    for (c = 0; c < TB_COLS; ++c) { scr[last + c] = 0; }
}

int main(void)
{
    uint16_t k;
    uint16_t f;

    /* MODE 4 switch (VDU 22,4) — setup, OUTSIDE the measured window. */
    oswrch(22);
    oswrch(4);

    /* Tile pattern setup — OUTSIDE the window (deterministic, distinct). */
    for (k = 0; k < (uint16_t) (TILE_W * TILE_H); ++k) {
        tile[k] = (uint8_t) (k * 3u + 1u);
    }

    emit("TILE-BEGIN\r");

    /* --- measured region (D3 bracket): fill + scroll-lite per frame --- */
    for (f = 0; f < WB_FRAMES; ++f) {
        uint16_t base = tb_base();
        fill_block(base);
        shift_up(base);
    }
    /* --- end of measured region --- */

    emit("TILE-DONE\r");

    /* Checksum OUTSIDE the bracket (D3): walk the final block region. */
    uint16_t base = tb_base();
    uint16_t sum = 0;
    uint8_t r, c;
    for (r = 0; r < TB_ROWS; ++r) {
        uint16_t rowbase = base + (uint16_t) r * ROW_STRIDE;
        for (c = 0; c < TB_COLS; ++c) {
            sum = (uint16_t) (sum + scr[rowbase + c]);
        }
    }
    emit("TILE-CK=");
    emit_hex4(sum);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;      /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}
