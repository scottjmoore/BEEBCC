/* mandel7.c — MODE 4 text Mandelbrot, 30x30, GENERAL progressive renderer.
 *
 * REDESIGN 2026-12-18 (owner directives; replaces the obsolete MODE 0
 * 60x30 mirrored build):
 *   - MODE 4 (NAUG §13.4: "Text 40 x 32"; 320x256 2-colour graphics;
 *     screen &5800 -> capacity 16,128 B from &1900, PLAN §6 table). The
 *     ~9 KB payload FITS STOCK MODEL B — the whole point (cross-target):
 *     build with -mtarget=model-b OR -mtarget=master128, same source.
 *   - GENERAL renderer — NO MIRROR (owner: "the mirroring seems like a
 *     bit of a cheat, what if we want to render a different part of the
 *     set"). Symmetry mirroring (compute HALF rows, reflect) is only
 *     valid for windows symmetric about the real axis (y=0); it breaks
 *     for arbitrary regions. DROPPED — every row is computed directly.
 *   - RENDER AS IT'S CALCULATED (progressive): each row is computed then
 *     putchar'd immediately, top->bottom. NO full-screen buffer (the old
 *     buf[HALF*W] is gone — .bss saved). Works for ANY window.
 *   - WINDOW AS A PARAMETER: X0/Y0/DX/DY below are the owner's retarget
 *     knobs — change them to point the renderer at any part of the set
 *     and rebuild. Default = the FULL set framed for 30x30. (Runtime
 *     region selection = a possible later add-on, NOT now.)
 *
 * Build (BOTH targets — the payload fits both MODE 4 ceilings):
 *   model-b:   python3 driver/beebcc.py -mtarget=model-b   -mmode=4 -O2 \
 *                  mandel7.c -o mandel7.ssd
 *              capacity &5800 - &1900 = 16,128 B (stock Model B FITS).
 *   master128: python3 driver/beebcc.py -mtarget=master128 -mmode=4 -O2 \
 *                  mandel7.c -o mandel7.adl
 *              capacity &5800 - &E00 = 18,944 B (ADR 0005 &E00 base).
 *   30x30 chars on the 40x32 MODE 4 grid (30 <= 40 cols, 30 <= 32 rows).
 *
 * Speed techniques (all integer — no soft-float):
 *   - 8.8 fixed-point (int16 components, int32 products), -O2 (cycle-optimal per M6)
 *   - early escape |z|^2 > 4 every iteration
 *   - incremental coordinates (no per-point multiplies: c_re += DX per column,
 *     c_im per row), pre-scaled window constants
 *   - progressive row-by-row: compute one row -> putchar it -> next row
 *
 * Window: x [-2.625, 1.125), y [-1.7578125, +1.7578125) — frames the FULL
 * set (x [-2, 0.5], y [-1.25, 1.25]) with margin; every row computed
 * directly (no symmetry assumption). Aspect — MODE 4 pixel-grid derivation
 * (NAUG §13.4: 320x256, 40x32 text grid -> 8x8 px cells, displayed on a
 * 4:3 CRT):
 *   pixel pitch h:v = (4/3) * (256/320) = 16:15 — each cell is slightly
 *   WIDER than tall on screen (MODE 0's 640x256 gave 8:15, taller than
 *   wide); undistorted rendering therefore needs
 *   complex-y extent : complex-x extent per cell = 15:16.
 *   DX=32, DY=30 hits that ratio EXACTLY (30/32 = 0.9375 = 15:16).
 *   Constants are 8.8 (S=256): X0=-672 (-2.625), Y0=-450 (-1.7578125);
 *   30 cols x DX = 3.75, 30 rows x DY = 3.515625. RETARGET: change
 *   X0/Y0 (top-left sample, 8.8 units) for any region; keep DY:DX = 15:16
 *   (integer 8.8: DX=16k, DY=15k). MAXIT 30 (documented knob).
 *
 * Compute-time note: dropping the mirror computes every point (900 vs 450
 * for a HALF-row scheme), but 30x30 unmirrored (900) == the old 60x30
 * mirrored (900 computed) — NO time penalty, plus progressive display +
 * no buffer.
 *
 * Characters — INVERTED mapping (owner directive 2026-12-18: "invert as
 * is", confirmed after the soft-edge consequence was flagged): far field
 * (fast escape) '@' fading through "%#*+=-:." to ' ' (slow escape, near
 * boundary); the set interior (it >= MAXIT) is BLANK ' '. Note the soft
 * edge: the slowest escape (it = MAXIT-1) maps to ramp[9] = ' ' — the
 * last escaping character is indistinguishable from the interior.
 *
 * Line endings — BOTH regimes (owner-hardware-facts §2 mode-width rule):
 *   MODE 4 is 40 columns — a 30-char line is NOT full width, auto-wrap
 *   does NOT fire, so EVERY rendered line needs the explicit \r\n
 *   (owner convention). (Contrast: a MODE 7 build with W=40 == screen
 *   width omitted the terminator — an explicit \r\n there would advance
 *   an EXTRA line -> blank rows.)
 *
 * Runtime timing (owner directive 2026-12-18): clock() = the 100 Hz
 * system clock (MOS OSWORD &01; <time.h>, CLOCKS_PER_SEC = 100). Measured
 * span = compute + render (everything in main except the final print —
 * the owner's literal "how long the program takes"; the TIME print itself
 * is excluded). ms = elapsed * (1000/CLOCKS_PER_SEC) = exact x10 at
 * 100 Hz; %ld REQUIRED: ~900 compute points put the runtime well past
 * int16 range on hardware — ms can exceed 32767. Wrap footnote: 32-bit
 * low half of the 40-bit clock; the ~497-day wrap is not a practical
 * concern; *TIME writes are reflected.
 */
#include <stdio.h>
#include <time.h>

#define W      30             /* columns rendered (MODE 4 grid is 40x32) */
#define H      30             /* rows rendered */
#define MAXIT  30             /* max iterations */
#define S      256            /* 8.8 fixed-point scale */
/* Window parameters (8.8 units) — owner retarget knobs (compile-time):
 * X0/Y0 = top-left sample, DX/DY = per-column/per-row step. Keep
 * DY:DX = 15:16 (MODE 4 aspect — header derivation). */
#define X0     (-672)         /* x_min * S = -2.625 (window x [-2.625, 1.125)) */
#define DX     32             /* x step per column * S (DY:DX = 15:16 exact) */
#define Y0     (-450)         /* y_min * S = -1.7578125 (window y about 0) */
#define DY     30             /* y step per row * S */
#define ESC    (4L * S * S)   /* |z|^2 > 4.0 escape threshold (S*S units) */

static const char ramp[] = "@%#*+=-:. ";   /* 10 density levels, INVERTED */

int main(void)
{
    int row, col, it, c_re, c_im, zr, zi;
    long ar, ai, cross;
    long t0, t1;
    unsigned long e, ms;

    /* MODE 4 self-switch (VDU 22,4) — the tube-6502 boot chain has NO
     * MODE (host-owned display; -mmode rejected, 0006), so the program
     * must set the host mode itself. model-b/master128 boot chains
     * already carry MODE 4 — idempotent here. Same pattern as the
     * bench variant (setup, outside the measured window). */
    putchar(22);
    putchar(4);

    t0 = clock();

    /* Progressive: compute each row, emit it immediately, top -> bottom.
     * No full-screen buffer, no symmetry mirror — ANY window works. */
    for (row = 0; row < H; ++row) {
        c_im = Y0 + row * DY;
        c_re = X0;
        for (col = 0; col < W; ++col) {
            zr = 0; zi = 0;
            for (it = 0; it < MAXIT; ++it) {
                ar = (long)zr * zr;
                ai = (long)zi * zi;
                if (ar + ai > ESC) break;            /* escaped */
                cross = ((long)zr * zi) << 1;        /* 2*zr*zi (S*S units) */
                zr = (int)((ar - ai) >> 8) + c_re;   /* >>8 -> S units */
                zi = (int)(cross >> 8) + c_im;
            }
            putchar((it >= MAXIT) ? ' ' : ramp[(it * 10) / MAXIT]);
            c_re += DX;
        }
        /* MODE 4: 30 < 40 columns — auto-wrap does NOT fire, so every
         * line needs the explicit \r\n (owner-hardware-facts §2). */
        putchar('\r');
        putchar('\n');
    }

    t1 = clock();
    /* Wrap-safe unsigned delta; exact x10 at 100 Hz. */
    e = (unsigned long)(t1 - t0);
    ms = e * (1000UL / CLOCKS_PER_SEC);
    printf("TIME: %ld ms\r\n", (long)ms);
    return 0;
}