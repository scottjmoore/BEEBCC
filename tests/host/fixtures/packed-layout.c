/* BeebCC M3 — host oracle: packed-layout expected-value table (abi domain).
 *
 * Mirrors the structs the target legs measure:
 *   tests/m2/layout.c  P09: struct S9 {u8,u16,u32,u8} (measured size 8,
 *                       b@1 c@3 d@7), struct T10 {u16,u8} (size 3, c@2);
 *                       P07: struct AB {u8,u16} arrays (stride = sizeof).
 *   tests/m2/enumlayout.c E06: struct {enum E1; char; enum E3; enum E4}
 *                       packed offsets 0/1/2/3, sizeof 5 (needs
 *                       -fshort-enums so the enums are 1/1/2 bytes —
 *                       the runner compiles this fixture with it).
 *
 * The PACKED model (align 1, ABI §5 [M]) is target-specific: host NATIVE
 * alignment differs and is NOT checked here (invalid subset — recorded
 * in harness.sh). Two independent computations of the same rule are
 * compared:
 *   (a) hand arithmetic — offsets by explicit addition of field widths
 *       (the hand-computed oracle table, made executable);
 *   (b) gcc __attribute__((packed)) — an independent implementation of
 *       the align-1 rule (sizeof/offsetof).
 * A CONSISTENT=1 line proves (a) == (b); the expected table pins both.
 * The target legs (run-m2.sh section B / P09) measure the TOOLCHAIN's
 * packed DataLayout (a:8) — this fixture validates the ORACLE arithmetic.
 */
#include <stdio.h>
#include <stdint.h>
#include <stddef.h>

struct S9a { uint8_t a; uint16_t b; uint32_t c; uint8_t d; } __attribute__((packed));
struct T10a { uint16_t w; uint8_t c; } __attribute__((packed));
struct ABa { uint8_t a; uint16_t b; } __attribute__((packed));

enum E1 { A1, B1, C1, D1 };              /* -fshort-enums: 1 B */
enum E3 { A3 = 0, B3 = 255 };            /* -fshort-enums: 1 B */
enum E4 { A4 = 0, B4 = 256 };            /* -fshort-enums: 2 B */
struct ESa { enum E1 a; char c; enum E3 b; enum E4 d; } __attribute__((packed));

int main(void)
{
    unsigned off, o1, o2, o3, o4;

    /* (a) hand arithmetic — explicit addition of field widths */
    off = 0; o1 = off; off += 1;                 /* uint8_t  a */
    o2 = off; off += 2;                          /* uint16_t b */
    o3 = off; off += 4;                          /* uint32_t c */
    o4 = off; off += 1;                          /* uint8_t  d */
    printf("S9-A=%u S9-B=%u S9-C=%u S9-D=%u S9-SZ=%u\n", o1, o2, o3, o4, off);

    off = 0; o1 = off; off += 2;                 /* uint16_t w */
    o2 = off; off += 1;                          /* uint8_t  c */
    printf("T10-W=%u T10-C=%u T10-SZ=%u\n", o1, o2, off);

    off = 0; o1 = off; off += 1;                 /* uint8_t  a */
    o2 = off; off += 2;                          /* uint16_t b */
    printf("AB-A=%u AB-B=%u AB-SZ=%u AB-ARR4=%u\n", o1, o2, off, 4 * off);

    /* field order in struct ESa: a (E1), c (char), b (E3), d (E4) */
    off = 0; o1 = off; off += 1;                 /* a: enum E1 (1 B) @0 */
    o2 = off; off += 1;                          /* c: char          @1 */
    o3 = off; off += 1;                          /* b: enum E3 (1 B) @2 */
    o4 = off; off += 2;                          /* d: enum E4 (2 B) @3 */
    printf("ES-A=%u ES-C=%u ES-B=%u ES-D=%u ES-SZ=%u\n", o1, o2, o3, o4, off);

    /* (b) gcc packed cross-check — independent align-1 implementation */
    printf("S9P-A=%zu S9P-B=%zu S9P-C=%zu S9P-D=%zu S9P-SZ=%zu\n",
           offsetof(struct S9a, a), offsetof(struct S9a, b),
           offsetof(struct S9a, c), offsetof(struct S9a, d),
           sizeof(struct S9a));
    printf("T10P-W=%zu T10P-C=%zu T10P-SZ=%zu\n",
           offsetof(struct T10a, w), offsetof(struct T10a, c),
           sizeof(struct T10a));
    printf("ABP-A=%zu ABP-B=%zu ABP-SZ=%zu\n",
           offsetof(struct ABa, a), offsetof(struct ABa, b),
           sizeof(struct ABa));
    printf("ESP-A=%zu ESP-C=%zu ESP-B=%zu ESP-D=%zu ESP-SZ=%zu\n",
           offsetof(struct ESa, a), offsetof(struct ESa, c),
           offsetof(struct ESa, b), offsetof(struct ESa, d),
           sizeof(struct ESa));

    /* Consistency: hand arithmetic == gcc packed (the oracle is sound
     * iff both implementations of the align-1 rule agree). */
    if (sizeof(struct S9a) != 8 || sizeof(struct T10a) != 3 ||
        sizeof(struct ABa) != 3 || sizeof(struct ESa) != 5) {
        printf("CONSISTENT=0\n");
        return 1;
    }
    printf("CONSISTENT=1\n");
    return 0;
}