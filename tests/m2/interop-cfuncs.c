/* BeebCC M2 — C functions called FROM assembly (interop-cfuncs.c).
 *
 * Compiled at -O2 in its own TU (mixed optimisation levels across the
 * interop image; interop-main.c is -O0, interop-tu2.c is -Os).
 * The assembly callers live in tests/m2/interop-asm.S.
 */
#include <stdint.h>

/* uint8_t c_mul2(uint8_t v): v * 2 with uint8 wrap (defined via cast). */
uint8_t c_mul2(uint8_t v)
{
    return (uint8_t)((uint16_t)v * 2);
}

/* uint8_t c_sum3(uint8_t a, uint8_t x, uint8_t y): a + x + y. Operands
 * promote to int (16-bit, max sum 765 — fits, no overflow); cast back. */
uint8_t c_sum3(uint8_t a, uint8_t x, uint8_t y)
{
    return (uint8_t)((int)a + (int)x + (int)y);
}