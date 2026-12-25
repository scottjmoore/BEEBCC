/* BeebCC M9.2 — frozen mixed-type corpus fixture (30 cases; 29 executed).
 *
 * THE PROGRAM UNDER TEST. Expected values live OUTSIDE this file:
 * tests/qual/corpus30.json (frozen corpus, type + value + rule per case)
 * evaluated by tests/qual/evaluator.py (independent target-width
 * evaluator). This fixture emits 'E' + per-case hex + '!' via oswrch —
 * NO trailing newline. Per-case hex width = result-type width in bytes
 * (from the corpus record); emission casts are representational only.
 *
 * Volatile operands limit constant folding (M9.1 discipline). Cases map
 * 1:1 to corpus30.json ASTs (ids R1..L3 in corpus order; S5 is
 * evaluator-only — UB in C, never executed here).
 *
 * Termination: main returns 0 through the documented exit path; the CPU
 * adapter stops at the __after_main symbol recorded from the linked ELF.
 */
#include <stdint.h>
#include <stddef.h>
#include <bbc/mos.h>

/* corpus statics (corpus30.json "statics") */
static volatile uint16_t va = 60000u, vb = 10000u;      /* R1 */
static volatile uint8_t vbyte = 255u;                   /* R2 R3 */
static volatile char vch1 = (char)200, vch2 = (char)56; /* R4 — plain char UNSIGNED */
static volatile uint32_t v32a = 4000000000ul, v32b = 1000000000ul; /* R5 */
static volatile int16_t v16a = 20000, v16b = 10000;     /* P1 */
static volatile int16_t vneg = -1;                      /* P2 */
static volatile uint16_t vone = 1u;                     /* P2 */
static volatile uint16_t v65535 = 65535u;               /* P3 P4 */
static volatile uint32_t vone32 = 1u;                   /* P3 */
static volatile uint8_t vsh1 = 1u;                      /* S4 */
static volatile uint16_t vside = 0u;                    /* Q1 Q2 observable counter */
static volatile uint16_t vforty = 42u;                  /* A4 (pick returns it) */
static volatile uint16_t varr[6] = {10u, 20u, 30u, 40u, 50u, 60u}; /* A1 A2 A3 */
static uint16_t *volatile vp = NULL;                    /* A5 */
static uint8_t bfa, bfb;                                /* L3 bitfield neighbours */

/* packed ABI structs (measured: DataLayout a:8; artifacts/m2 §B) */
static struct { uint8_t a; uint16_t b; uint32_t c; uint8_t d; } s;   /* L1 L2 */
static struct { uint8_t a:3; uint8_t b:5; } bf;                      /* L3 */

static uint16_t pick(void) { return vforty; }           /* A4 target */
static int bump(void) { vside = 1u; return 1; }         /* Q1 Q2 counter */

/* Emit v as nbytes*2 uppercase hex digits (high nibble first). */
static void emit_n(uint64_t v, int nbytes) {
    int shift = (nbytes * 2 - 1) * 4;
    for (; shift >= 0; shift -= 4)
        oswrch((uint8_t)"0123456789ABCDEF"[(v >> shift) & 15u]);
}

int main(void) {
    oswrch('E');

    /* R1  (uint16_t)(va + vb)  -> u16 4464  [deck 1] */
    emit_n((uint64_t)(uint16_t)(va + vb), 2);
    /* R2  vbyte + 1            -> int 256   [deck 3] */
    emit_n((uint64_t)(uint16_t)(vbyte + 1), 2);
    /* R3  (uint8_t)((uint8_t)vbyte + 1) -> u8 0  [deck 4] */
    emit_n((uint64_t)(uint8_t)((uint8_t)vbyte + 1), 1);
    /* R4  vch1 + vch2          -> int 256 (plain char unsigned) */
    emit_n((uint64_t)(uint16_t)(vch1 + vch2), 2);
    /* R5  (uint64_t)v32a + v32b -> u64 5000000000 */
    emit_n((uint64_t)((uint64_t)v32a + v32b), 8);
    /* P1  v16a + v16b          -> int 30000 */
    emit_n((uint64_t)(uint16_t)(v16a + v16b), 2);
    /* P2  vneg < vone          -> int 0  [deck 2: 16-bit target promotions] */
    emit_n((uint64_t)(uint16_t)(vneg < vone), 2);
    /* P3  (uint32_t)v65535 + vone32 -> u32 65536 */
    emit_n((uint64_t)((uint32_t)v65535 + vone32), 4);
    /* P4  v65535 + 1L          -> long 65536  [deck 9] */
    emit_n((uint64_t)(uint32_t)(v65535 + 1L), 4);
    /* C1  (uint16_t)(-1)       -> u16 65535  [deck 5] */
    emit_n((uint64_t)(uint16_t)(-1), 2);
    /* C2  (int16_t)30000       -> i16 30000 */
    emit_n((uint64_t)(uint16_t)(int16_t)30000, 2);
    /* C3  (uint8_t)(uint16_t)300u -> u8 44 */
    emit_n((uint64_t)(uint8_t)(uint16_t)300u, 1);
    /* C5  (int32_t)((int32_t)200 * (int32_t)200) -> long 40000 [deck 10 widened] */
    emit_n((uint64_t)(uint32_t)((int32_t)200 * (int32_t)200), 4);
    /* D1  -7 / 3               -> int -2  [deck 8a] */
    emit_n((uint64_t)(uint16_t)(-7 / 3), 2);
    /* D2  -7 % 3               -> int -1  [deck 8b] */
    emit_n((uint64_t)(uint16_t)(-7 % 3), 2);
    /* D3  100000L / 7L         -> long 14285 */
    emit_n((uint64_t)(uint32_t)(100000L / 7L), 4);
    /* S1  (uint16_t)0xff00u >> 8 -> promoted-LHS-type 255  [deck 6] */
    emit_n((uint64_t)(uint16_t)((uint16_t)0xff00u >> 8), 2);
    /* S3  (uint32_t)1 << 31    -> u32 2147483648 */
    emit_n((uint64_t)((uint32_t)1 << 31), 4);
    /* S4  vsh1 << 12           -> int 4096 (u8 promotes to int first) */
    emit_n((uint64_t)(uint16_t)(vsh1 << 12), 2);
    /* S5  (uint16_t)1 << 16 — EXCLUDED (UB in C; evaluator-only Reject) */

    /* Q1  (0 && bump()) — short-circuit: vside observable stays 0 */
    (void)(0 && bump());
    emit_n((uint64_t)vside, 2);
    /* Q2  (1 && bump()) — positive control: vside = 1 */
    (void)(1 && bump());
    emit_n((uint64_t)vside, 2);

    /* A1  varr[3]              -> u16 40 */
    emit_n((uint64_t)varr[3], 2);
    /* A2  (uint16_t)(&varr[2] - varr) -> 2 (offset, one live array) */
    emit_n((uint64_t)(uint16_t)(&varr[2] - varr), 2);
    /* A3  (varr + 6 == &varr[6]) -> int 1 (valid one-past) */
    emit_n((uint64_t)(uint16_t)(varr + 6 == &varr[6]), 2);
    /* A4  fp()                 -> u16 42 (function-pointer call) */
    {
        uint16_t (*fp)(void) = pick;
        emit_n((uint64_t)fp(), 2);
    }
    /* A5  (vp == NULL)         -> int 1 (null test; no host address) */
    emit_n((uint64_t)(uint16_t)(vp == NULL), 2);

    /* L1  sizeof(struct S)     -> size_t 8 (packed, measured) */
    emit_n((uint64_t)(uint16_t)sizeof(s), 2);
    /* L2  (char*)&s.c - (char*)&s -> ptrdiff 3 (measured packed offset) */
    emit_n((uint64_t)(uint16_t)((char *)&s.c - (char *)&s), 2);
    /* L3  bf.a = 1; bf.b = 31; bf.a * 32 + bf.b -> int 63 (neighbour preservation) */
    bf.a = 1u;
    bf.b = 31u;
    emit_n((uint64_t)(uint16_t)(bf.a * 32 + bf.b), 2);

    oswrch('!');
    return 0;
}