/* mandel7.c — MODE 0 text Mandelbrot, 60x30, with runtime timing.
 *
 * Build (Master 128, shadow — clean fit; the TUBE runs the SAME image):
 *   python3 driver/beebcc.py -mtarget=master128 -mmode=128 -O2 mandel7.c -o mandel7.adl
 *   (-mmode=128 = shadow mode 0: 80-col geometry, HIMEM &8000, ~20 KB spare.
 *    Plain MODE 0 at runtime also works — payload top 361 B > HIMEM &3000,
 *    stray-glyph risk; see NOTE. TUBE owner-verified: PiTube Direct 65C102.)
 * NOT stock BBC Model B (owner directive 2026-12-18): the ~9 KB payload
 *   exceeds MODE 0 capacity (5,888 B from &1900) by 3,183 B, Model B has no
 *   shadow mode, and 60-col lines need 80-col geometry (MODE 7's 40 cols
 *   would garble). Master/TUBE builds only for now.
 * NOTE (2026-12-18, OWNER-HARDWARE-VERIFIED): the owner ran this on a
 * real Master 128 in MODE 0 — clean inverted render, correct 15:8
 * aspect, TIME ~21100 ms printed (photo). The driver's MODE-ceiling
 * check (PLAN §6:153) REJECTS -mmode=0 for the RESERVATION (master128
 * +361 B, model-b +3,183 B — stack reserve 2,049 B + printf .text);
 * actual stack usage (deterministic frames) stays clear of &3000, and
 * render writes overwrite any transient overlap — hardware-verified
 * clean. Build with the default (-mmode=7; stream is mode-independent)
 * and set MODE 0 at runtime, OR use -mmode=128 (shadow mode 0 — zero
 * overlap, HIMEM &8000; driver support LANDED + this build VERIFIED:
 * footprint &316f < &8000 ceiling, capacity 29,184 B, FITS) for a
 * ceiling-clean build.
 *
 * Speed techniques (all integer — no soft-float):
 *   - 8.8 fixed-point (int16 components, int32 products), -O2 (cycle-optimal per M6)
 *   - early escape |z|^2 > 4 every iteration
 *   - real-axis SYMMETRY MIRROR: compute HALF=15 rows, emit 30 (halves the work)
 *   - incremental coordinates (no per-point multiplies: c_re += DX per column,
 *     c_im per row), pre-scaled window constants
 * Window: x [-2.5, 1.1875], y [-1.70, +1.70] (symmetric via the HALF=15
 * mirror). Aspect — MODE 0 pixel-grid derivation (NAUG §13.4: 640x256,
 * 80x32 8x8 glyphs, displayed on a 4:3 CRT; owner-supplied 2026-12-18):
 *   pixel pitch h:v = (4/3) * (256/640) = 8:15 — each cell is 1.875x
 *   TALLER than wide on screen; undistorted rendering therefore needs
 *   complex-y extent : complex-x extent per cell = 15:8.
 *   DX=16, DY=30 hits that ratio EXACTLY (30/16 = 1.875 = 15:8). The set
 *   (x [-2,0.5], y [-1.25,1.25]) fits with margin. (History: the old
 *   teletext 40x20/MODE 7 build used DY:DX = 48:23 ~ 2.087 — ~11%
 *   vertical stretch vs the 15:8 ideal; that was teletext-cell tuning,
 *   NOT propagated here.) If the owner sees stretch on hardware, DY is
 *   the one-constant tweak — keep DY:DX = 15:8. MAXIT 30 (documented knob).
 *
 * Characters — INVERTED mapping (owner directive 2026-12-18: "invert as
 * is", confirmed after the soft-edge consequence was flagged): far field
 * (fast escape) '@' fading through "%#*+=-:." to ' ' (slow escape, near
 * boundary); the set interior (it >= MAXIT) is BLANK ' '. Note the soft
 * edge: the slowest escape (it = MAXIT-1) maps to ramp[9] = ' ' — the
 * last escaping character is indistinguishable from the interior.
 *
 * Line endings — BOTH regimes (owner-hardware-facts §2 mode-width rule):
 *   MODE 7 teletext AUTO-WRAPS at 40 columns — a FULL-width line (W=40)
 *   needs NO terminator (an explicit \r\n would advance an EXTRA line ->
 *   blank rows). That is why the MODE 7 build emitted none.
 *   MODE 0 is 80 columns — a 60-char line is HALF-width, auto-wrap does
 *   NOT fire, so EVERY rendered line needs the explicit \r\n (owner
 *   convention). Restored here.
 *
 * Runtime timing (owner directive 2026-12-18): clock() = the 100 Hz
 * system clock (MOS OSWORD &01; <time.h>, CLOCKS_PER_SEC = 100). Measured
 * span = compute + render (everything in main except the final print —
 * the owner's literal "how long the program takes"; the TIME print itself
 * is excluded). ms = elapsed * (1000/CLOCKS_PER_SEC) = exact x10 at
 * 100 Hz; %ld REQUIRED: ~900 compute points (2.25x the old 40x20 build)
 * put the runtime well past int16 range on hardware — ms can exceed
 * 32767. Wrap footnote: 32-bit low half of the 40-bit clock; the
 * ~497-day wrap is not a practical concern; *TIME writes are reflected.
 */
#include <stdio.h>
#include <time.h>

#define W      60             /* columns */
#define H      30             /* screen rows */
#define HALF   15             /* symmetry: compute HALF rows, mirror to H */
#define MAXIT  30             /* max iterations */
#define S      256            /* 8.8 fixed-point scale */
#define X0     (-640)         /* x_min * S = -2.5 */
#define DX     16             /* x step per column * S (DY:DX = 15:8 exact) */
#define Y0     (-435)         /* row 0 imag * S = -14.5 * DY = -1.70 */
#define DY     30             /* imag step per row * S (stretch tweak knob) */
#define ESC    (4L * S * S)   /* |z|^2 > 4.0 escape threshold (S*S units) */

static const char ramp[] = "@%#*+=-:. ";   /* 10 density levels, INVERTED */

int main(void)
{
    static char buf[HALF * W];
    int row, col, it, c_re, c_im, zr, zi;
    long ar, ai, cross;
    long t0, t1;
    unsigned long e, ms;

    t0 = clock();

    for (row = 0; row < HALF; ++row) {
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
            buf[row * W + col] =
                (it >= MAXIT) ? ' ' : ramp[(it * 10) / MAXIT];
            c_re += DX;
        }
    }
    for (row = 0; row < H; ++row) {
        const char *r = buf + ((row < HALF ? row : H - 1 - row) * W);
        for (col = 0; col < W; ++col) putchar(r[col]);
        /* MODE 0: 60 < 80 columns — auto-wrap does NOT fire, so every
         * line needs the explicit \r\n (owner-hardware-facts §2; the
         * MODE 7 build omitted it because W=40 == screen width). */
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
