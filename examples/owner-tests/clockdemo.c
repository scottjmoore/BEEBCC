/* clockdemo.c — owner-runnable demo: clock() on a real Master 128.
 *
 * Build (Master 128):  python3 driver/beebcc.py -mtarget=master128 -mmode=7 -O2 clockdemo.c -o clockdemo.adl
 * Build (Model B):     python3 driver/beebcc.py -mtarget=model-b   -mmode=7 -O2 clockdemo.c -o clockdemo.ssd
 *
 * Owner runs it on a real Master at the verified load base &E00 (owner
 * directive 2026-12-18; targets/master128/manifest.txt load.base).
 *
 * What it shows: clock() returns the BBC's 100 Hz system-clock tick
 * count (MOS OSWORD &01 — NAUG §19.1; the counter behind BASIC's TIME).
 * Starts at 0 on power-up; *TIME writes are reflected (same counter).
 * The loop below is ~1 s at 2 MHz (iteration cost is compiler-dependent —
 * this is a demo, not a timing fixture; the delta fixture with exact
 * cycle arithmetic is tests/m7-time/clockdelta.c).
 *
 * Output discipline (mos.h capture rules): ASCII only, explicit \r\n,
 * lines < 40 chars (MODE 7 auto-wraps AT 40 columns).
 */
#include <stdio.h>
#include <time.h>

int main(void)
{
    unsigned long t0, delta;
    volatile unsigned int sink;
    unsigned int i;

    t0 = (unsigned long)clock();
    printf("CLOCKDEMO START\r\n");
    printf("T0=%lu TICKS\r\n", t0);

    /* ~1 s busy wait at 2 MHz (~2M cycles; cost varies with -O level). */
    sink = 0;
    for (i = 0; i < 200000; ++i)
        sink += i;

    delta = (unsigned long)clock() - t0;
    printf("DELTA=%lu TICKS\r\n", delta);
    printf("CLOCKS_PER_SEC=%lu\r\n", (unsigned long)CLOCKS_PER_SEC);
    printf("CLOCKDEMO END\r\n");
    return 0;
}
