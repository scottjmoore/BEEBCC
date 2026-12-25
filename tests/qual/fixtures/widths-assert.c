/* BeebCC M9.2 — target width/signedness assertion fixture.
 *
 * Compiled at evaluator startup with the PINNED toolchain wrapper
 * (mos-bbc-clang, platform config applied) via -fsyntax-only: the
 * evaluator REFUSES to run if this fails (plan §5 M9.2 Representation
 * rule: "Assert type widths against the target at startup").
 *
 * Measured facts asserted (SPEC.md §2 [M] rows, re-verified 2026-12-24):
 *   char 8-bit UNSIGNED (plain char; -fno-signed-char platform config)
 *   signed char / unsigned char 8-bit; short/int 16-bit signed;
 *   long 32-bit signed; long long 64-bit signed; pointers 16-bit;
 *   size_t/ptrdiff_t 16-bit; stdint widths 1/2/4/8.
 *
 * Negative control (verified 2026-12-24): a deliberately wrong width
 * (e.g. sizeof(int) == 4) FAILS compilation — the probe is a genuine
 * measurement against the pinned typedefs, not a restatement.
 */
#include <stdint.h>
#include <stddef.h>
#include <limits.h>

/* widths */
_Static_assert(sizeof(char) == 1, "char width");
_Static_assert(sizeof(signed char) == 1, "signed char width");
_Static_assert(sizeof(unsigned char) == 1, "unsigned char width");
_Static_assert(sizeof(short) == 2, "short width");
_Static_assert(sizeof(int) == 2, "int width");
_Static_assert(sizeof(long) == 4, "long width");
_Static_assert(sizeof(long long) == 8, "long long width");
_Static_assert(sizeof(void *) == 2, "pointer width");
_Static_assert(sizeof(size_t) == 2, "size_t width");
_Static_assert(sizeof(ptrdiff_t) == 2, "ptrdiff_t width");
_Static_assert(sizeof(uint8_t) == 1, "uint8_t width");
_Static_assert(sizeof(int16_t) == 2, "int16_t width");
_Static_assert(sizeof(uint16_t) == 2, "uint16_t width");
_Static_assert(sizeof(int32_t) == 4, "int32_t width");
_Static_assert(sizeof(uint32_t) == 4, "uint32_t width");
_Static_assert(sizeof(int64_t) == 8, "int64_t width");
_Static_assert(sizeof(uint64_t) == 8, "uint64_t width");

/* signedness (plain char UNSIGNED is the BeebCC-specific fact) */
_Static_assert(((char)-1) >= 0 ? 1 : 0, "plain char unsigned");
_Static_assert(((int)-1) < 0 ? 1 : 0, "int signed");
_Static_assert(((short)-1) < 0 ? 1 : 0, "short signed");
_Static_assert(((long)-1) < 0 ? 1 : 0, "long signed");
_Static_assert(((long long)-1) < 0 ? 1 : 0, "long long signed");
_Static_assert(((signed char)-1) < 0 ? 1 : 0, "signed char signed");
_Static_assert(((unsigned char)-1) > 0 ? 1 : 0, "unsigned char unsigned");

/* rank facts the evaluator derives conversions from:
 * int represents EVERY uint8_t value (promotion target); int CANNOT
 * represent every uint16_t value (uint16_t stays 16-bit unsigned). */
_Static_assert(UINT8_MAX <= INT_MAX ? 1 : 0, "uint8_t fits int");
_Static_assert(UINT16_MAX > INT_MAX ? 1 : 0, "uint16_t exceeds int");