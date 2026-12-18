/* mandel7.c — MODE 7 text Mandelbrot, 40x20, as fast as possible.
 *
 * Build (Master 128):  python3 driver/beebcc.py -mtarget=master128 -mmode=7 -O2 mandel7.c -o mandel7.adl
 * Build (Model B):     python3 driver/beebcc.py -mtarget=model-b   -mmode=7 -O2 mandel7.c -o mandel7.ssd
 *
 * Speed techniques (all integer — no soft-float):
 *   - 8.8 fixed-point (int16 components, int32 products), -O2 (cycle-optimal per M6)
 *   - early escape |z|^2 > 4 every iteration
 *   - real-axis SYMMETRY MIRROR: compute HALF=10 rows, emit 20 (halves the work)
 *   - incremental coordinates (no per-point multiplies: c_re += DX per column,
 *     c_im per row), pre-scaled window constants
 * Window: x [-2.5, 1.0], y [-1.78, 1.78] (near-square pixel aspect for the
 * 1:2 teletext cell); MAXIT 30.
 * Characters: ' ' = escapes fast (far field) ... '%' = escapes slowly (near
 * boundary); '@' = inside the set. \r\n line endings (owner convention).
 */
#include <stdio.h>

#define W      40             /* columns */
#define H      20             /* screen rows */
#define HALF   10             /* symmetry: compute HALF rows, mirror to H */
#define MAXIT  30             /* max iterations */
#define S      256            /* 8.8 fixed-point scale */
#define X0     (-640)         /* x_min * S = -2.5 */
#define DX     23             /* x step per column * S */
#define Y0     (-456)         /* row 0 imag * S = -1.78 */
#define DY     48             /* imag step per row * S */
#define ESC    (4L * S * S)   /* |z|^2 > 4.0 escape threshold (S*S units) */

static const char ramp[] = " .:-=+*#%@";   /* 10 density levels */

int main(void)
{
    static char buf[HALF * W];
    int row, col, it, c_re, c_im, zr, zi;
    long ar, ai, cross;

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
                (it >= MAXIT) ? '@' : ramp[(it * 10) / MAXIT];
            c_re += DX;
        }
    }
    for (row = 0; row < H; ++row) {
        const char *r = buf + ((row < HALF ? row : H - 1 - row) * W);
        for (col = 0; col < W; ++col) putchar(r[col]);
        /* MODE 7 teletext AUTO-WRAPS at 40 columns — no \r\n needed (an
         * explicit \r\n here would advance an EXTRA line -> blank rows).
         * \r\n is for lines SHORTER than screen width (owner convention). */
    }
    return 0;
}