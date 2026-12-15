/* BeebCC M0 step-3 probe 2/4: nested calls with stack locals (PLAN.md §4.3).
 * Three call depths, several uint16_t locals per frame — exercises stack
 * frame construction, nested call overhead and the software stack pointer
 * (__rc0/__rc1 per the measured ABI). Volatile input keeps the call chain
 * real at -O2/-Os (no constant folding).
 * Expected with probe_in = 11 (hand-computed, explicit 16-bit wrapping;
 * host-gcc cross-checked):
 *   depth3(12): a=36 b=43 -> 36^43 = 15
 *   depth3(11): a=33 b=40 -> 33^40 = 9
 *   depth2(22): t=depth3(23)=9 (69^76=9), u=18, 18-22 wraps to 65532
 *   depth1(11): v = 65532 + 9 = 65541 mod 65536 = 5 ; w = 5>>1 = 2
 *   probe_sink = 2
 */
#include <stdint.h>

volatile uint16_t probe_sink;
volatile uint16_t probe_in;

static uint16_t depth3(uint16_t x)
{
    uint16_t a = (uint16_t)(x * 3u);
    uint16_t b = (uint16_t)(a + 7u);
    return (uint16_t)(a ^ b);
}

static uint16_t depth2(uint16_t x)
{
    uint16_t t = depth3((uint16_t)(x + 1u));
    uint16_t u = (uint16_t)(t * 2u);
    return (uint16_t)(u - x);
}

static uint16_t depth1(uint16_t x)
{
    uint16_t v = (uint16_t)(depth2((uint16_t)(x * 2u)) + depth3(x));
    uint16_t w = (uint16_t)(v >> 1);
    return w;
}

int main(void)
{
    probe_in = 11;
    probe_sink = depth1(probe_in);
    return 0;
}