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

/* ---- freeze-prep P4: aggregate interop (ABI §1:66 "asm-side aggregate
 * interop NOT exercised [P follow-up]"; §3:106-108 residual "asm reading/
 * writing C struct fields at packed offsets"). Struct layouts here are
 * layout-compatible with the duplicates in interop-main.c (packed data
 * model, ABI §5 [M]; external C linking checks layout, not types). ---- */

struct agg4 { uint8_t a, b, c, d; };   /* 4 B: register-pool boundary */
struct agg8 { uint8_t v[8]; };         /* 8 B: pointer/sret boundary  */

/* I06 companion — measured convention: aggregates <=4 BYTES RETURN through
 * the register pool (A=byte0, X=byte1, __rc2=byte2, __rc3=byte3 —
 * Clang scalarizes small aggregate returns; the -O0/-O2 call-site
 * listings verified the boundary: 4 B = registers, >=5 B = sret pointer).
 * Fields at packed offsets 0..3: {v, v+1, v+2, v+3} (uint8 wrap). */
struct agg4 c_mk4(uint8_t v)
{
    struct agg4 r;
    r.a = v;
    r.b = (uint8_t)(v + 1);
    r.c = (uint8_t)(v + 2);
    r.d = (uint8_t)(v + 3);
    return r;
}

/* I07 companion — pointer argument: the .td assigns pointers to RS pairs
 * "so indirect addressing modes work without additional copying"; RS1 =
 * __rc2(lo)/__rc3(hi) (measured: c_agg_sum/c_agg_put/caller_ptr listings).
 * The asm caller builds the struct (hardware-stack frame) and passes the
 * pointer; C reads the fields at packed offsets 0..3 through it. */
uint8_t c_agg4p(struct agg4 *p)
{
    return (uint8_t)((int)p->a + (int)p->b + (int)p->c + (int)p->d);
}

/* I08 companion — measured convention: aggregates >4 BYTES return through
 * the IMPLICIT HIDDEN POINTER ARGUMENT (sret; .td: "Aggregate types are
 * returned by a pointer passed as an implicit first argument. The
 * resulting function returns void"; RS1 = __rc2/__rc3). The caller
 * allocates the destination (C callers use the software stack; the asm
 * probe uses the software stack too) and passes its pointer. Fills
 * {v, v+1, ..., v+7} (uint8 wrap) — fields at packed offsets 0..7. */
struct agg8 c_mk8(uint8_t v)
{
    struct agg8 r;
    uint8_t i;
    for (i = 0; i < 8; ++i)
        r.v[i] = (uint8_t)(v + i);
    return r;
}