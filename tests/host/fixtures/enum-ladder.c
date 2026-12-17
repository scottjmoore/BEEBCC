/* BeebCC M3 — host oracle: enum size ladder (language domain).
 *
 * Mirrors tests/m2/enumlayout.c E1-E5/E9 — the exact probe enums the
 * target leg (run-m2-enum.sh) measures. Compiled with HOST gcc
 * -fshort-enums: the rule the mos target uses by DEFAULT (freeze-prep
 * P3: the canary matrix proves -fshort-enums behavior; the flag is NOT
 * in targets/platform/bbc/clang.cfg).
 *
 * Calibration (2026-12-17, host gcc 16.2.1): S1=1 S2=1 S3=1 S4=2 S5=2
 * S9=4 — IDENTICAL to the target-measured ladder (ENUM-BEGIN line of
 * run-m2-enum). Without -fshort-enums the host gives 4/4/4/4/4/4 (the
 * host-native divergence, recorded in enum-ladder.expected's header
 * comment, NOT asserted).
 *
 * This validates the ORACLE side (the expected sizes the target leg
 * asserts). The target leg measures the toolchain. Round-trips prove
 * signedness behaviorally: -1 surviving enum->int16 => signed-capable
 * underlying; 255 surviving => unsigned-capable underlying (E02/E03).
 * Valid subset: fixed-width arithmetic + the -fshort-enums size rule.
 */
#include <stdio.h>
#include <stdint.h>

enum E1 { A1, B1, C1, D1 };              /* 0..3    -> 1 B expected */
enum E2 { A2 = -1, B2 = 0, C2 = 1 };     /* signed  -> 1 B expected */
enum E3 { A3 = 0, B3 = 255 };            /* 0..255  -> 1 B expected */
enum E4 { A4 = 0, B4 = 256 };            /* 0..256  -> 2 B expected */
enum E5 { A5 = -300, B5 = 300 };         /* 16-bit  -> 2 B expected */
enum E9 { A9 = 0, B9 = 65536 };          /* 32-bit  -> 4 B expected */

int main(void)
{
    printf("S1=%lu\n", (unsigned long)sizeof(enum E1));
    printf("S2=%lu\n", (unsigned long)sizeof(enum E2));
    printf("S3=%lu\n", (unsigned long)sizeof(enum E3));
    printf("S4=%lu\n", (unsigned long)sizeof(enum E4));
    printf("S5=%lu\n", (unsigned long)sizeof(enum E5));
    printf("S9=%lu\n", (unsigned long)sizeof(enum E9));

    /* Signedness round-trips (volatile inputs — no constant folding). */
    volatile int16_t v16s = -1;
    volatile uint16_t v16u = 255;
    enum E2 e2 = (enum E2)v16s;
    enum E3 e3 = (enum E3)v16u;
    printf("RTM=%d\n", (int)(int16_t)e2);
    printf("RT255=%u\n", (unsigned)(uint16_t)e3);
    return 0;
}