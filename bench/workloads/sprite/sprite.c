/* BeebCC bench — M6-3b graphics workload: MODE 2 sprite blit (PLAN §10).
 *
 * KIND OF WORK: control examples/sprite-demo.c (READ-ONLY) renders a 16x16
 * diamond via the MOS VDU pipeline (PLOT 64). This benchmark measures the
 * SAME KIND of work — copying a fixed 16x16 sprite pattern to screen RAM at
 * a moving destination over a fixed number of frames — but writes SCREEN RAM
 * directly (the brief permits this; VDU PLOT would route through MOS and add
 * per-pixel VDU overhead that is not the blit cost). Pixel packing here is
 * WORKLOAD-DEFINED (each sprite byte = one screen byte); hardware byte order
 * is NOT claimed.
 *
 * MODE 2 geometry (derived, see notes.md): screen base &3000, 80 B/row,
 * 256 rows, 20,480 B total (PLAN §6 ceiling &3000 = first excluded address;
 * b-em screenlen 0x5000 cross-check). Program self-switches to MODE 2 via
 * VDU 22,2 (disc !BOOT carries no MODE cmd — sprite-demo precedent). The VDU
 * switch + sprite-pattern setup are OUTSIDE the measured window.
 *
 * WIDTHS (§9): uint16_t address arithmetic (native 6502 width, explicit
 * casts, no host-width promotion); uint8_t pattern/screen bytes.
 *
 * MOVE PATH: frame f blits the sprite with top-left at (row 4+f, col 4+2f)
 * (diagonal: +1 row, +2 cols per frame), WB_FRAMES=16 frames. Bounds: max
 * row 4+15+15=34 < 256; max col 4+30+15=49 < 80 — all writes within
 * &3000 + 34*80+49 = &3AD1 (< &7FFF). Frames may overlap; the checksum walk
 * reads final (last-write-wins) values, mirrored exactly by the oracle.
 *
 * CHECKSUM (D3): wrapping uint16 sum over the blitted screen addresses,
 * walked AFTER the bracket (OUTSIDE the measured window). Min blitted offset
 * = 4*80+4 = 324 — far beyond the marker-output cursor write-zone (offsets
 * ~0..50 at the MODE-2 text cursor), so oswrch traffic cannot corrupt the
 * checksum region (robust-by-construction; notes.md). Broken/no-op blit ->
 * sum 0 -> REJECT (§10 incorrect results).
 *
 * TIMING BOUNDARIES (D3): SPRITE-BEGIN immediately before the blit loop,
 * SPRITE-DONE immediately after; window excludes boot, disc I/O, the VDU mode
 * switch, sprite-pattern setup and the checksum walk.
 *
 * OUTPUT (oswrch only): SPRITE-BEGIN \r SPRITE-DONE \r SPRITE-CK=<hex4> \r
 * COMPLETION GATE: &FEE2 write last (beebjit -test-map; inert elsewhere).
 * INTERRUPT POLICY: as MOS leaves them (no bench-generated interrupts).
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_FRAMES
#define WB_FRAMES 16
#endif

#define SCR_BASE 0x3000u   /* MODE 2 screen base (PLAN §6 ceiling) */
#define ROW_STRIDE 80u     /* 80 B/row (20,480 B / 256 rows) */
#define SPR_R 16u
#define SPR_C 16u

#define scr ((volatile uint8_t *)SCR_BASE)   /* MODE 2 screen RAM */

static uint8_t spr[SPR_R * SPR_C];   /* bss; filled at startup (outside window) */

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

static void blit(uint16_t dest)
{
    uint8_t r, c;
    for (r = 0; r < SPR_R; ++r) {
        uint16_t rowbase = dest + (uint16_t) r * ROW_STRIDE;
        for (c = 0; c < SPR_C; ++c) {
            scr[rowbase + c] = spr[(uint16_t) r * SPR_C + c];
        }
    }
}

int main(void)
{
    uint16_t k;
    uint16_t f;

    /* MODE 2 switch (VDU 22,2) — setup, OUTSIDE the measured window. */
    oswrch(22);
    oswrch(2);

    /* Sprite pattern setup — OUTSIDE the window (deterministic ramp). */
    for (k = 0; k < (uint16_t)(SPR_R * SPR_C); ++k) {
        spr[k] = (uint8_t)k;        /* 0..255 ramp */
    }

    emit("SPRITE-BEGIN\r");

    /* --- measured region (D3 bracket): the blit loop over frames --- */
    for (f = 0; f < WB_FRAMES; ++f) {
        uint16_t dest = SCR_BASE
                       + (uint16_t) (4u + f) * ROW_STRIDE
                       + (uint16_t) (4u + 2u * f);
        blit(dest);
    }
    /* --- end of measured region --- */

    emit("SPRITE-DONE\r");

    /* Checksum OUTSIDE the bracket (D3): walk the blitted screen addresses. */
    uint16_t sum = 0;
    for (f = 0; f < WB_FRAMES; ++f) {
        uint8_t r, c;
        uint16_t dest = SCR_BASE
                       + (uint16_t) (4u + f) * ROW_STRIDE
                       + (uint16_t) (4u + 2u * f);
        for (r = 0; r < SPR_R; ++r) {
            uint16_t rowbase = dest + (uint16_t) r * ROW_STRIDE;
            for (c = 0; c < SPR_C; ++c) {
                sum = (uint16_t) (sum + scr[rowbase + c]);
            }
        }
    }
    emit("SPRITE-CK=");
    emit_hex4(sum);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;      /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}
