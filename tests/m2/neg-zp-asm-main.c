/* BeebCC M2 negative fixture companion — references for the asm zp hog.
 *
 * The platform link enables --gc-sections by default (measured 2026-12-16:
 * an unreferenced .zeropage section is dropped silently), so neg-zp-asm.S
 * needs a real reference for the overflow to be reached. See neg-zp-asm.S
 * for the expected lld report and the run section (run-m2.sh E).
 */
#include <stdint.h>

extern uint8_t negzp_hog[];
extern uint8_t negzp_func(void);

volatile uint8_t sink;

int main(void)
{
    sink = negzp_hog[0] + negzp_func();
    return 0;
}