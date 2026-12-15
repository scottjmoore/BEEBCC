/* BeebCC M0 step-3 probe 1/4: leaf function (PLAN.md §4.3).
 * No calls inside leaf(); wrap-around is explicit (uint8_t sink).
 * Volatile inputs keep the call real at -O2/-Os (no constant folding),
 * so codegen evidence exists at every opt level.
 * Expected (hand-computed, target-width oracle per PLAN §9; host-gcc
 * cross-checked): leaf(200,100) = 300 mod 256 = 44.
 */
#include <stdint.h>

volatile uint8_t probe_sink;
volatile uint8_t probe_a, probe_b;

static uint8_t leaf(uint8_t a, uint8_t b)
{
    return (uint8_t)(a + b);
}

int main(void)
{
    probe_a = 200;
    probe_b = 100;
    probe_sink = leaf(probe_a, probe_b);
    return 0;
}