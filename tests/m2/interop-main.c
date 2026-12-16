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
 * Oracle arithmetic (uint8 wrap, all defined):
 *   asm_add2(200,100) = 300 & 0xFF = 44;  asm_add2(255,1) = 0
 *   asm_call_c2(100)  = 201;             asm_call_c2(200) = 401 & 0xFF = 145
 *   sum3(200,100,50)  = 350 & 0xFF = 94; sum3(255,255,255) = 765 & 0xFF = 253
 *   tu2_double(100)   = 200; tu2_double(200) = 400 & 0xFF = 144
 *   tu2_accum: 10 then 20 -> tu2_global = 30, low byte 30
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

static volatile uint8_t va, vx, vy;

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

    putstr("INTEROP_DONE");
    return 0;
}