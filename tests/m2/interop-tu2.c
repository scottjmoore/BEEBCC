/* BeebCC M2 — multi-translation-unit externs (interop-tu2.c).
 *
 * Compiled at -Os in its own TU — the third optimisation level of the
 * interop image (main -O0, cfuncs -O2, tu2 -Os). Exercises extern
 * functions AND extern initialised data across separately compiled TUs
 * (PLAN.md §7: "multiple translation units").
 */
#include <stdint.h>

/* Extern initialised object — .data, LMA==VMA in the raw image. */
uint16_t tu2_global = 0x0000;

uint8_t tu2_double(uint8_t v)
{
    return (uint8_t)((uint16_t)v * 2);   /* uint8 wrap, defined */
}

uint8_t tu2_accum(uint8_t v)
{
    tu2_global = (uint16_t)((uint16_t)tu2_global + (uint16_t)v);
    return (uint8_t)tu2_global;
}