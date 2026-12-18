/* BeebCC bench — M6-3b graphics workload: MODE 7 teletext page scroll.
 *
 * KIND OF WORK: a fixed 25-row teletext page (MODE 7, boot default — no
 * VDU mode switch) scrolled UP by one row per scroll operation: 24 row
 * copies of 32 chars each (768 B moved) + bottom-row fill (32 B), repeated
 * WB_SCROLLS times per frame for WB_FRAMES frames. The measured window is
 * the frame/scroll loop only. Direct screen-RAM writes; the workload's
 * linear page layout is WORKLOAD-DEFINED — hardware teletext row
 * scrambling / SAA5050 addressing NOT claimed (line/sprite/tile
 * direct-RAM-write precedent). CONTROL reference (read-only):
 * examples/fileutil.c MODE 7 patterns.
 *
 * MODE 7 geometry (derived, recorded in notes.md): display RAM &7C00-
 * &7FFF (manifest display.ceiling 0x7C00 exclusive; beebjit video.c:199
 * address = 0x7C00 | (counter & 0x3FF)). Row stride 40 B — M1 B-Em dump
 * evidence: observed text offsets &7D18/&7D40/&7D68/&7D90 are ALL 40-byte
 * multiples from &7C00 (32 fails 3/4; >=80 fails all). 25 rows x 32 chars;
 * page footprint = 25 * 40 = 1,000 B at &7C00..&7FD7 (the M6-3b report
 * header's "10,240 B" was an arithmetic slip — 10,240 is MODE 4 geometry;
 * recorded correction, notes.md).
 *
 * ROW-EXCLUSION (MEASURED, not sketched): the M6-3b-4 chunk probe
 * (/tmp/opencode/beebcc-check/m6-scroll-probe/) replicated this workload's
 * emission traffic + scroll work and chunk-checksummed the full 1 KiB
 * window: 30/31 chunks matched the oracle exactly; the trailing-marker
 * glyph zone (VDU renders oswrch text from the cursor) dirtied ONLY chunk
 * 12 = offsets 384..415, straddling rows 9 (360..399) and 10 (400..439).
 * The checksum walk therefore EXCLUDES rows 9..10 (offsets 360..439, 24 B
 * margin each side — absorbs the +-1 char cursor shift from the 6-char
 * program name in the boot echo vs the probe's 5-char name) and walks
 * rows 0..8 + 11..24 (920 B). The M6-3b sketch anticipated row 0; the
 * MEASURED zone is rows 9..10 — evidence governs (§9). Rows 9..10 are
 * still genuinely scrolled (the work covers all rows); they are simply
 * not checksum-covered — honest coverage gap, recorded (line rows 0..4
 * precedent).
 *
 * WIDTHS (§9): uint16 offsets (max 999, no wrap); uint8 pattern/fill
 * bytes; uint16 wrapping checksum (& 0xFFFF, oracle-mirrored); uint16 loop
 * counters. No overflow surface.
 *
 * TIMING BOUNDARIES (D3): SCROLL-BEGIN immediately before the frame loop,
 * SCROLL-DONE immediately after; window excludes boot, disc I/O, the page
 * pattern fill, the checksum walk and all marker emission.
 *
 * OUTPUT (oswrch only): SCROLL-BEGIN \r SCROLL-DONE \r SCROLL-CK=<hex4> \r
 * COMPLETION GATE: &FEE2 write last (beebjit -test-map; inert elsewhere).
 * INTERRUPT POLICY: as MOS leaves them (no bench-generated interrupts).
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_FRAMES
#define WB_FRAMES 4
#endif
#ifndef WB_SCROLLS
#define WB_SCROLLS 4
#endif

#define SCR_BASE 0x7C00u   /* MODE 7 display RAM (manifest ceiling) */
#define STRIDE   40u       /* 40 B/row (M1 evidence derivation) */
#define N_ROWS   25u       /* 25 teletext rows */
#define ROW_CH   32u       /* 32 chars per row */
#define PAGE_B   (N_ROWS * STRIDE)   /* 1,000 B page footprint */
#define FILL     0x20u     /* bottom-row fill char (space) — distinct from
                            * pattern 'A'..'Z' (0x41..0x5A): the checksum
                            * distinguishes scrolled from unscrolled state */

#define scr ((volatile uint8_t *)SCR_BASE)

/* Checksum walk region: rows 0..8 + 11..24 (offsets 0..359 + 440..999).
 * Rows 9..10 (360..439) excluded — MEASURED marker-glyph zone (probe). */
#define WALK_A0   0u
#define WALK_A1   360u      /* exclusive */
#define WALK_B0   440u
#define WALK_B1   PAGE_B    /* exclusive (999 inclusive) */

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

/* Scroll the page up one row: rows 1..24 -> rows 0..23 (32 chars each),
 * then fill row 24. 24 * 32 = 768 B copied + 32 B filled per scroll.
 * Forward row order is safe: row r is read from row r+1 before row r+1
 * is overwritten? NO — dst < src per row and rows copy top-down: row 0
 * reads row 1 (intact), writes row 0; row 1 reads row 2 (intact)... each
 * source row is read before the previous copy overwrites nothing below
 * it — every source row r+1 still holds its original when row r reads it,
 * because writes go only to rows <= r and reads to rows >= r+1 within
 * this pass. Deterministic; oracle-mirrored. */
static void scroll_up(void)
{
    uint16_t r, c;
    for (r = 0; r < N_ROWS - 1; ++r) {
        uint16_t dst = (uint16_t) (r * STRIDE);
        uint16_t src = (uint16_t) ((r + 1) * STRIDE);
        for (c = 0; c < ROW_CH; ++c) {
            scr[dst + c] = scr[src + c];
        }
    }
    uint16_t base = (uint16_t) ((N_ROWS - 1) * STRIDE);
    for (c = 0; c < ROW_CH; ++c) {
        scr[base + c] = (uint8_t) FILL;
    }
}

int main(void)
{
    uint16_t i, f, s;
    uint16_t sum;

    /* Setup (OUTSIDE the window): deterministic pattern fill of the page
     * footprint — 'A' + (i % 26), i = 0..999 (offsets from &7C00). */
    for (i = 0; i < PAGE_B; ++i) {
        scr[i] = (uint8_t) ('A' + (i % 26));
    }

    emit("SCROLL-BEGIN\r");

    /* --- measured region (D3 bracket): WB_FRAMES x WB_SCROLLS scrolls --- */
    for (f = 0; f < WB_FRAMES; ++f) {
        for (s = 0; s < WB_SCROLLS; ++s) {
            scroll_up();
        }
    }
    /* --- end of measured region --- */

    emit("SCROLL-DONE\r");

    /* Checksum OUTSIDE the bracket (D3): wrapping uint16 sum over the walk
     * region (rows 0..8 + 11..24; rows 9..10 excluded — MEASURED marker-
     * glyph zone, probe evidence above). Rows 9..10 hold trailing-marker
     * glyphs at walk time (SCROLL-DONE emitted just before the walk; the
     * CK emission follows it). Broken/no-op scroll -> wrong rows in the
     * walked region -> sum mismatch -> REJECT (§10 incorrect results);
     * the oracle asserts the scrolled state differs from the pattern. */
    sum = 0;
    for (i = WALK_A0; i < WALK_A1; ++i) { sum = (uint16_t) (sum + scr[i]); }
    for (i = WALK_B0; i < WALK_B1; ++i) { sum = (uint16_t) (sum + scr[i]); }

    emit("SCROLL-CK=");
    emit_hex4(sum);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;      /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}
