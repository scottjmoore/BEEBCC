/* BeebCC M2 — interop + multi-TU probe program (interop-main.c).
 *
 * Compiled at -O0; the other TUs are -O2 (interop-cfuncs.c) and -Os
 * (interop-tu2.c); interop-asm.S is hand-written assembly. All TUs are
 * separately compiled (-fno-lto -c) and linked — no cross-TU inlining, so
 * every check is a genuine call across the ABI boundary.
 *
 * Probes (volatile inputs; hand-computed oracles; ASCII PASS/FAIL output
 * counted by tools/m1check.py in tests/m2/run-m2.sh):
 *   I01-ADD2  C calls asm, 2-arg:      asm_add2(a, x) == (a + x) & 0xFF
 *   I02-AC2   asm calls C, 1-arg:      asm_call_c2(v) == ((v * 2) + 1) & 0xFF
 *   I03-SUM3  3-arg both directions:   asm_sum3(a,x,y) == asm_call_c3(a,x,y)
 *                                      == (a + x + y) & 0xFF  (the __rc2
 *                                      slot validated C->asm AND asm->C)
 *   I04-TU2   multi-TU externs:        tu2_double / tu2_accum across the
 *                                      -Os TU (function + initialised data)
 *
 * Freeze-prep P4 — aggregate interop (ABI §1:66 asm-side [P] row;
 * §3:106-108 residual "asm reading/writing C struct fields at packed
 * offsets"). Measured boundary (discovery listings -O0/-O2, recorded by
 * the runner): aggregates <=4 BYTES cross the boundary through the
 * REGISTER POOL (scalarized: A/X/__rc2/__rc3, by value AND by return);
 * >=5 BYTES cross through a POINTER (RS1 = __rc2/__rc3 — by-value
 * arguments lowered to caller-managed memory; returns through the
 * implicit hidden sret pointer, callee returns void). I05-I09 exercise
 * both directions x both boundaries + the pointer-argument direction:
 *   I05-AGGREG4  C calls asm, by-value 4B struct (pool): asm sums the
 *                fields at packed offsets 0..3
 *   I06-AGGREG4R asm calls C, C returns 4B struct (pool): asm reads
 *                byte3 (packed offset 3) from __rc3
 *   I07-AGGPTROS asm calls C, C takes a struct POINTER (RS1): asm builds
 *                {v,v+1,v+2,v+3} on the hardware stack, passes the
 *                pointer, C sums the fields (packed offsets)
 *   I08-AGGSRET8 asm calls C, C returns 8B struct (sret pointer): asm
 *                allocates the destination (software stack), passes the
 *                pointer via __rc2/__rc3, reads v[7] (packed offset 7)
 *   I09-AGGVAL8  C calls asm, by-value 8B struct (lowered to pointer):
 *                asm reads v[7] (packed offset 7) through (__rc2),Y
 *
 * Oracle arithmetic (uint8 wrap, all defined):
 *   asm_add2(200,100) = 300 & 0xFF = 44;  asm_add2(255,1) = 0
 *   asm_call_c2(100)  = 201;             asm_call_c2(200) = 401 & 0xFF = 145
 *   sum3(200,100,50)  = 350 & 0xFF = 94; sum3(255,255,255) = 765 & 0xFF = 253
 *   tu2_double(100)   = 200; tu2_double(200) = 400 & 0xFF = 144
 *   tu2_accum: 10 then 20 -> tu2_global = 30, low byte 30
 *   P4: asm_agg4({10,20,30,40}) = 100; asm_agg4({200,100,50,50}) = 400&0xFF = 144
 *       asm_read_mk4(100) = 103; asm_read_mk4(254) = (254+3)&0xFF = 1
 *       asm_agg4p(10) = 10+11+12+13 = 46; asm_agg4p(200) = 806&0xFF = 38
 *       asm_sret8(1) = v[7] = 8; asm_sret8(250) = (250+7)&0xFF = 1
 *       asm_agg8(v[7]=42) = 42; asm_agg8(v[7]=200) = 200
 */
#include <stdint.h>
#include <bbc/mos.h>

/* assembly TU (interop-asm.S) */
extern uint8_t asm_add2(uint8_t a, uint8_t x);
extern uint8_t asm_sum3(uint8_t a, uint8_t x, uint8_t y);
extern uint8_t asm_call_c2(uint8_t v);
extern uint8_t asm_call_c3(uint8_t a, uint8_t x, uint8_t y);

/* C TU at -O2 (interop-cfuncs.c) */
extern uint8_t c_sum3(uint8_t a, uint8_t x, uint8_t y);

/* C TU at -Os (interop-tu2.c) */
extern uint16_t tu2_global;
extern uint8_t tu2_double(uint8_t v);
extern uint8_t tu2_accum(uint8_t v);

/* ---- freeze-prep P4: aggregate interop (layout-compatible duplicates of
 * interop-cfuncs.c's structs; packed data model, ABI §5 [M]) ---- */
struct agg4 { uint8_t a, b, c, d; };   /* 4 B: register-pool boundary */
struct agg8 { uint8_t v[8]; };         /* 8 B: pointer/sret boundary  */

extern uint8_t asm_agg4(struct agg4 x);    /* I05: C->asm by-value 4B (pool) */
extern uint8_t asm_read_mk4(uint8_t v);    /* I06: asm->C 4B return (pool)   */
extern uint8_t asm_agg4p(uint8_t v);       /* I07: asm->C pointer arg (RS1)  */
extern uint8_t asm_sret8(uint8_t v);       /* I08: asm->C 8B sret return     */
extern uint8_t asm_agg8(struct agg8 x);    /* I09: C->asm by-value 8B (ptr)  */

static volatile uint8_t va, vx, vy;

/* P4 aggregate probes: static structs filled at runtime in main (the
 * opaque external calls force the argument materialization; -O0 main
 * cannot fold the copies away — the measured path is the call boundary). */
static struct agg4 g4;
static struct agg8 g8;

static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static uint8_t probe_ok;
static void probe_begin(void) { probe_ok = 1; }
static void probe_fail(void)  { probe_ok = 0; }
static void probe_end(const char *name)
{
    putstr("PROBE-");
    putstr(name);
    putstr(probe_ok ? " PASS " : " FAIL ");
}

int main(void)
{
    putstr("INTEROP-BEGIN ");

    /* I01: C calls asm (2-arg) */
    probe_begin();
    va = 200; vx = 100;
    if (asm_add2(va, vx) != 44)  probe_fail();
    va = 255; vx = 1;
    if (asm_add2(va, vx) != 0)   probe_fail();
    probe_end("I01-ADD2");

    /* I02: asm calls C (1-arg) */
    probe_begin();
    va = 100;
    if (asm_call_c2(va) != 201)  probe_fail();
    va = 200;
    if (asm_call_c2(va) != 145)  probe_fail();
    probe_end("I02-AC2");

    /* I03: 3-arg both directions (__rc2 slot) */
    probe_begin();
    va = 200; vx = 100; vy = 50;
    if (asm_sum3(va, vx, vy) != 94)     probe_fail();
    if (asm_call_c3(va, vx, vy) != 94)  probe_fail();
    if (c_sum3(va, vx, vy) != 94)       probe_fail();
    va = 255; vx = 255; vy = 255;
    if (asm_sum3(va, vx, vy) != 253)    probe_fail();
    if (asm_call_c3(va, vx, vy) != 253) probe_fail();
    probe_end("I03-SUM3");

    /* I04: multi-TU externs (function + initialised data, -Os TU) */
    probe_begin();
    va = 100;
    if (tu2_double(va) != 200)          probe_fail();
    va = 200;
    if (tu2_double(va) != 144)          probe_fail();
    tu2_global = 0;
    if (tu2_accum(10) != 10)            probe_fail();
    if (tu2_accum(20) != 30)            probe_fail();
    if (tu2_global != 30)               probe_fail();
    probe_end("I04-TU2");

    /* ---- freeze-prep P4: aggregate interop (I05-I09) ---- */

    /* I05-AGGREG4: C calls asm, by-value 4-byte struct — measured: <=4 B
     * aggregates scalarize into the register pool (A/X/__rc2/__rc3); asm
     * sums the fields at packed offsets 0..3. */
    probe_begin();
    g4.a = 10; g4.b = 20; g4.c = 30; g4.d = 40;
    if (asm_agg4(g4) != 100)            probe_fail();  /* 10+20+30+40 */
    g4.a = 200; g4.b = 100; g4.c = 50; g4.d = 50;
    if (asm_agg4(g4) != 144)            probe_fail();  /* 400 & 0xFF */
    probe_end("I05-AGGREG4");

    /* I06-AGGREG4R: asm calls c_mk4 — the 4-byte struct RETURNS through
     * the register pool (A=byte0..__rc3=byte3); asm reads byte3 (packed
     * offset 3) from __rc3. */
    probe_begin();
    va = 100;
    if (asm_read_mk4(va) != 103)        probe_fail();  /* v+3 */
    va = 254;
    if (asm_read_mk4(va) != 1)          probe_fail();  /* (254+3)&0xFF */
    probe_end("I06-AGGREG4R");

    /* I07-AGGPTROS: asm calls c_agg4p — asm builds {v,v+1,v+2,v+3} on the
     * hardware stack (PHA x4; pushed bytes at &0100+SP+1..+4) and passes
     * the pointer through RS1 (__rc2/__rc3); C reads the fields at packed
     * offsets and sums. */
    probe_begin();
    va = 10;
    if (asm_agg4p(va) != 46)            probe_fail();  /* 10+11+12+13 */
    va = 200;
    if (asm_agg4p(va) != 38)            probe_fail();  /* 806 & 0xFF */
    probe_end("I07-AGGPTROS");

    /* I08-AGGSRET8: asm calls c_mk8 — the 8-byte struct (>4 B pool)
     * RETURNS through the implicit hidden pointer (sret; RS1); asm
     * allocates the destination on the software stack (SWSP -= 8 — the
     * caller-managed memory C callers use) and reads v[7] at packed
     * offset 7 through the pointer. */
    probe_begin();
    va = 1;
    if (asm_sret8(va) != 8)             probe_fail();  /* v[7] = 1+7 */
    va = 250;
    if (asm_sret8(va) != 1)             probe_fail();  /* (250+7)&0xFF */
    probe_end("I08-AGGSRET8");

    /* I09-AGGVAL8: C calls asm_agg8 — the 8-byte struct passes BY VALUE,
     * lowered to a pointer (RS1 = __rc2/__rc3; caller-managed memory);
     * asm reads v[7] at packed offset 7 through (__rc2),Y. */
    probe_begin();
    g8.v[0] = 11; g8.v[7] = 42;
    if (asm_agg8(g8) != 42)             probe_fail();
    g8.v[7] = 200;
    if (asm_agg8(g8) != 200)            probe_fail();
    probe_end("I09-AGGVAL8");

    putstr("INTEROP_DONE");
    return 0;
}