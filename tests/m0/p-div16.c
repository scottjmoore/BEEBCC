/* BeebCC M0 step-3 probe 4/4: 16-bit divide (PLAN.md §4.3).
 * Unsigned and signed division/modulo at target widths (int is 16-bit per
 * SPEC.md §2). Volatile numerator AND divisor keep real divide runtime
 * helpers in the link at every opt level (no constant folding, no shift
 * substitution). Expected with n=60000, d=256, sn=-30000, sd=7
 * (C99 truncation toward zero; host-gcc cross-checked):
 *   unsigned: q = 234, r = 96
 *   signed:   sq = -4285, sr = -5 ; probe_sinks = -4290
 */
#include <stdint.h>

volatile uint16_t probe_q, probe_r;
volatile int16_t probe_sinks;
volatile uint16_t probe_n, probe_d;
volatile int16_t probe_sn, probe_sd;

int main(void)
{
    probe_n = 60000u;
    probe_d = 256u;
    probe_sn = -30000;
    probe_sd = 7;
    probe_q = (uint16_t)(probe_n / probe_d);
    probe_r = (uint16_t)(probe_n % probe_d);
    probe_sinks = (int16_t)((probe_sn / probe_sd) + (probe_sn % probe_sd));
    return 0;
}