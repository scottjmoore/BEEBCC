/* BeebCC M9.2 — HOST C divergence demonstration fixture (§2.3 increment 2).
 *
 * Compiled and run with the HOST compiler (cc/gcc) — NOT the BeebCC
 * toolchain. Host x86-64 data model: int 32-bit, long 64-bit, plain char
 * SIGNED. This fixture shows concretely where a host C run diverges from
 * the BeebCC target model (int 16-bit, plain char UNSIGNED) — i.e. the
 * cases where "a host C run is useful ONLY for the compatible subset"
 * (BEEBCC-Development-Plan.md §5 M9.2) does NOT apply.
 *
 * Expected host values (h1..h7) vs target answers (evaluator.py):
 *   h1 (uint16_t)60000u + (uint16_t)10000u
 *                                 host 70000 (both promote to int32, add
 *                                 at 32 bits, NO wrap)
 *                                 target 4464 (uint16_t operands stay
 *                                 16-bit unsigned: 70000 mod 65536)
 *                                 -> DIVERGENT
 *   h2 (int16_t)-1 < (uint16_t)1  host 1 (-1 < 1 at int32)
 *                                 target 0 (65535 < 1 false) -> DIVERGENT
 *   h3 (char)200 > 128            host 0 (signed char -56)
 *                                 target 1 (unsigned char 200) -> DIVERGENT
 *   h4 (int16_t)32767 + 1         host 32768 (int32)
 *                                 target UNDEFINED (int16 overflow)
 *   h5 (uint8_t)255u * 255u       host 65025 (int32)
 *                                 target UNDEFINED (int16 overflow)
 *   h6 -7 / 3                     host -2 = target -2 -> AGREE (C99)
 *   h7 (uint16_t)0xffffu >> 8     host 255 = target 255 -> AGREE value
 *                                 (types differ: host int vs target
 *                                 promoted unsigned int — value subset)
 *
 * h4/h5 are undefined on TARGET (ledger LD4/LD5 class) but perfectly
 * defined on host — the sharpest divergence class.
 */
#include <stdio.h>
#include <stdint.h>

int main(void) {
    printf("h1 %u\n", (unsigned)((uint16_t)60000u + (uint16_t)10000u));
    printf("h2 %d\n", (int)((int16_t)-1 < (uint16_t)1));
    printf("h3 %d\n", (int)((char)200 > 128));
    printf("h4 %d\n", (int)((int16_t)32767 + (int16_t)1));
    printf("h5 %d\n", (int)((uint8_t)255u * (uint8_t)255u));
    printf("h6 %d\n", (int)(-7 / 3));
    printf("h7 %u\n", (unsigned)((uint16_t)0xffffu >> 8));
    return 0;
}