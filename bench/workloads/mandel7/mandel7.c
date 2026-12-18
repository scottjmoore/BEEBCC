/* BeebCC bench — mandel7: MODE 4 30x30 progressive-render Mandelbrot.
 *
 * PROMOTED WORKLOAD (owner directive 2026-12-18): derived from
 * examples/owner-tests/mandel7.c (READ-ONLY reference — same algorithm,
 * window constants, ramp, widths). Bench-protocol differences (all recorded
 * in notes.md):
 *   - oswrch output (mos.h convention), NOT stdio — RS423 marker/checksum
 *     stream (probe/line precedent).
 *   - NO clock()/TIME print — host-dependent, NOT a bench metric (D3:
 *     deterministic fixture only). The owner-test keeps it; the bench
 *     variant omits it entirely.
 *   - Deterministic checksum over the RENDERED SET (900 chars) — wrapping
 *     uint16 sum, token MANDEL7-CK=<hex4> emitted AFTER the DONE marker
 *     (OUTSIDE the bracket, D3).
 *   - WB_MARK_SETUP/BEGIN/DONE brackets: setup (entry + VDU 22,4 mode
 *     switch) OUTSIDE the window; window = compute + progressive render
 *     (the owner's measured span — TIME print excluded, here absent).
 *
 * KIND OF WORK (identical to the owner source — like-for-like):
 *   8.8 fixed point (int16 components, int32 products), MAXIT=30 cap per
 *   point, early escape |z|^2 > 4.0, incremental coordinates (c_re += DX
 *   per column, c_im per row), PRE-SCALED window constants, NO mirror
 *   (GENERAL renderer — every row computed directly), PROGRESSIVE
 *   (compute one row -> emit it -> next row; no full-screen buffer).
 *   Window: x [-2.625, 1.125), y [-1.7578125, +1.7578125) — frames the
 *   full set with margin. Aspect: MODE 4 pixel grid (320x256, 40x32 text
 *   grid -> 8x8 px cells, 4:3 CRT): pitch h:v = 16:15 -> DY:DX = 15:16
 *   EXACT (30/32 = 0.9375). DX=32, DY=30.
 *
 * MODE 4 (NAUG §13.4; ceiling &5800, PLAN §6 / memory-report table):
 *   The program self-switches via VDU 22,4 BEFORE the BEGIN bracket
 *   (line.c precedent; switch OUTSIDE the window). master128 &E00 base:
 *   payload footprint &E00..&2CC9 is BELOW the MODE 4 screen &3000 —
 *   zero runtime overlap (verified: memory report FITS, 7,881 B).
 *   Line endings: MODE 4 is 40 columns — a 30-char line does NOT
 *   auto-wrap, so every rendered line needs explicit \r\n (owner
 *   convention; owner-hardware-facts §2). New-workload CR+LF on marker
 *   lines too (bench/README.md §2.7).
 *
 * WIDTHS (§9, oracle-asserted): coords int16_t (8.8); intermediates
 *   int32_t via `long` (llvm-mos long = 32-bit) — bounds: pre-update
 *   |zr|,|zi| <= 512 (escape check ar+ai <= 262144); post-update
 *   |zr| <= 1024+672 = 1696, |zi| <= 2048+450 = 2498 — squares <=
 *   1696^2 = 2,876,416 and 2*zr*zi <= 2*1696*2498 = 8,472,256 < 2^31 —
 *   no int32 overflow; coords stay within int16 (oracle asserts every
 *   bound). Checksum: uint16 per-step wrap
 *   (sum of 900 chars <= 900*'@' = 57,600 < 65,536 — no wrap at these
 *   parameters, masked anyway for explicitness; the per-step cast keeps
 *   retargeted windows wrap-consistent).
 *
 * OUTPUT (ASCII-only via oswrch):
 *   MANDEL7-SETUP \r\n        (entry marker — setup, outside window)
 *   [VDU 22,4]                (MODE 4 switch — setup, outside window)
 *   MANDEL7-BEGIN \r\n
 *   <900 rendered chars + \r\n per line>   (measured window: compute+render)
 *   MANDEL7-DONE \r\n
 *   MANDEL7-CK=<hex4> \r\n    (checksum token OUTSIDE the bracket, D3)
 * COMPLETION GATE: &FEE2 write last (beebjit -test-map; known rc=139
 *   crash on 0.9.8 — D1 discrepancy, PARTIAL expected, not a workload
 *   FAIL; inert on real hardware).
 * INTERRUPT POLICY: as MOS leaves them (no bench-generated interrupts;
 *   bench/README.md §2.5).
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Fixture parameters — owner retarget knobs, mirrored by expected-gen.py
 * and native-check.c (MUST match meta WB_DEFS). #ifndef defaults = the
 * owner-source values, so the file is self-contained; the runner passes
 * every value explicitly via WB_DEFS (meta is the single source of truth). */
#ifndef WB_W
#define WB_W 30             /* columns rendered (MODE 4 grid is 40x32) */
#endif
#ifndef WB_H
#define WB_H 30             /* rows rendered */
#endif
#ifndef WB_MAXIT
#define WB_MAXIT 30         /* max iterations per point */
#endif
#ifndef WB_S
#define WB_S 256            /* 8.8 fixed-point scale */
#endif
#ifndef WB_X0
#define WB_X0 (-672)        /* x_min * S = -2.625 */
#endif
#ifndef WB_DX
#define WB_DX 32            /* x step per column * S (DY:DX = 15:16 exact) */
#endif
#ifndef WB_Y0
#define WB_Y0 (-450)        /* y_min * S = -1.7578125 */
#endif
#ifndef WB_DY
#define WB_DY 30            /* y step per row * S */
#endif
#define ESC (4L * WB_S * WB_S)   /* |z|^2 > 4.0 escape threshold (S*S units) */

static const char ramp[] = "@%#*+=-:. ";   /* 10 density levels, INVERTED */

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
    int row, col, it, c_re, c_im, zr, zi;
    long ar, ai, cross;
    uint16_t ck = 0;
    uint8_t ch;

    /* Setup marker — program entry, OUTSIDE the measured window (D3). */
    emit("MANDEL7-SETUP\r\n");

    /* MODE 4 switch (VDU 22,4) — setup, OUTSIDE the window (line.c
     * precedent). master128: screen clear &3000+ does not touch the
     * payload (&E00..&2CC9) — zero overlap. */
    oswrch(22);
    oswrch(4);

    emit("MANDEL7-BEGIN\r\n");

    /* --- measured region (D3 bracket): progressive compute + render ---
     * Owner's measured span: everything except the final TIME print
     * (absent here). Checksum accumulation is inline (one uint16 add per
     * rendered char — deterministic, negligible; recorded in notes.md). */
    for (row = 0; row < WB_H; ++row) {
        c_im = WB_Y0 + row * WB_DY;
        c_re = WB_X0;
        for (col = 0; col < WB_W; ++col) {
            zr = 0; zi = 0;
            for (it = 0; it < WB_MAXIT; ++it) {
                ar = (long)zr * zr;
                ai = (long)zi * zi;
                if (ar + ai > ESC) break;            /* escaped */
                cross = ((long)zr * zi) << 1;        /* 2*zr*zi (S*S units) */
                zr = (int)((ar - ai) >> 8) + c_re;   /* >>8 -> S units */
                zi = (int)(cross >> 8) + c_im;
            }
            ch = (uint8_t)((it >= WB_MAXIT) ? ' ' : ramp[(it * 10) / WB_MAXIT]);
            ck = (uint16_t)(ck + ch);                /* uint16 wrap — explicit */
            oswrch(ch);
            c_re += WB_DX;
        }
        /* MODE 4: 30 < 40 columns — auto-wrap does NOT fire: explicit \r\n. */
        oswrch('\r');
        oswrch('\n');
    }
    /* --- end of measured region --- */

    emit("MANDEL7-DONE\r\n");

    /* Checksum OUTSIDE the bracket (D3: computation separate from I/O). */
    emit("MANDEL7-CK=");
    emit_hex4(ck);
    emit("\r\n");

    /* Completion gate (beebjit -test-map; inert elsewhere). */
    *(volatile uint8_t *) 0xFEE2 = 0xA5;

    /* Reached only if the gate is inert: -cycles budget stops the run. */
    for (;;) { }
    return 0;
}