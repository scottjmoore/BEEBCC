/* clockdelta.c — clock() delta fixture (tests/m7-time).
 *
 * Pre-M7 SDK surface check: #include <time.h> + clock() on target.
 * Measures the 100 Hz system clock across a fixed-cycle burn:
 *
 *   t0 = clock(); busy_burn() x6; t1 = clock(); delta = t1 - t0.
 *
 * Burn arithmetic (busyburn.S header; runner repeats it):
 *   busy_burn = 326,662 NMOS cycles per call (dex/bne/dey/bne/rts
 *   documented costs, branch-taken 3 / not-taken 2)
 *   x6 calls  = 1,959,972 cycles
 *   2 MHz / 100 Hz = 20,000 cycles per tick  ->  97.9986 ticks
 *   expected delta = 98, tolerance ±2 ticks (tick phase + clock() call
 *   overhead — both bounded well under one tick; the runner checks).
 *
 * Checks (PLAN.md §9 — fixture emits raw evidence, runner judges):
 *   a. delta > 0 — the clock advances across the burn;
 *   b. CLOCKS_PER_SEC == 100 at RUNTIME (compile-time macro + runtime
 *      compare; CPS-FAIL token on mismatch);
 *   c. sane value — T0/T1/DELTA emitted as decimal evidence; the
 *      low-32-bit assembly is covered by the delta check (no direct
 *      &28D read — OSWORD-only discipline, mos-bindings.md §7).
 *
 * Output discipline: ASCII only via printf (mos.h capture rules),
 * explicit \r\n, lines < 40 chars (MODE 7 auto-wraps AT 40).
 */
#include <stdio.h>
#include <time.h>

extern void busy_burn(void);

#define BURN_CALLS 6
#define BURN_CYCLES (BURN_CALLS * 326662UL)   /* 1,959,972 */

int main(void)
{
    unsigned long t0, t1, delta;
    unsigned int i;

    if (CLOCKS_PER_SEC != 100) {
        printf("CPS-FAIL %lu\r\n", (unsigned long)CLOCKS_PER_SEC);
        return 1;
    }

    printf("CLOCK-BEGIN\r\n");
    printf("CPS=100\r\n");
    printf("BURN=%lu\r\n", BURN_CYCLES);

    t0 = (unsigned long)clock();
    for (i = 0; i < BURN_CALLS; ++i)
        busy_burn();
    t1 = (unsigned long)clock();
    delta = t1 - t0;

    printf("T0=%lu\r\n", t0);
    printf("T1=%lu\r\n", t1);
    printf("DELTA=%lu\r\n", delta);

    if (delta < 1)
        printf("CLOCK-FAIL\r\n");

    printf("CLOCK-END\r\n");
    return 0;
}
