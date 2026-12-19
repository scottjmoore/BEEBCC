/* BeebCC FP §13.1 P1 — shared differential vector table (bit patterns).
 * Included by BOTH the host delta model (tests/host/fixtures/
 * fp-delta-model.c, gcc) and the target fixture (tests/fp/fp-target.c,
 * mos clang + libfp.a runtime): identical vectors, identical KEY=VALUE
 * output table, byte-compared. Vectors are raw IEEE-754 binary32 bit
 * patterns (LE uint32). `unsigned long` is 64-bit on host, 32-bit on
 * target — all values fit both.
 */
#ifndef FP_VECTORS_H
#define FP_VECTORS_H

/* +0, -0, +-1, MAX, -MAX, MIN-normal, denormals, +-inf, qNaN/sNaN,
 * powers of two, pi/10 mixes — boundaries per the P1 differential brief. */
static const unsigned long FP_BA[] = {
    0x00000000UL, 0x80000000UL, 0x00000000UL, 0x3F800000UL,
    0xBF800000UL, 0x3F800000UL, 0x7F7FFFFFUL, 0x7F7FFFFFUL,
    0xFF7FFFFFUL, 0x00800000UL, 0x00000001UL, 0x3F800000UL,
    0x7F800000UL, 0x7F800000UL, 0x7F800000UL, 0x3F800000UL,
    0xFF800000UL, 0x7FC00000UL, 0x3F800000UL, 0x7FC00000UL,
    0x7F800001UL, 0x4B000000UL, 0x34000000UL, 0x40490FDBUL,
    0x41200000UL, 0x3F000000UL, 0xC0000000UL, 0x7F000000UL,
    0x3F800000UL, 0x80000000UL, 0x00000000UL, 0xFF800000UL,
};
static const unsigned long FP_BB[] = {
    0x00000000UL, 0x80000000UL, 0x80000000UL, 0x3F800000UL,
    0x3F800000UL, 0xBF800000UL, 0x40000000UL, 0x7F7FFFFFUL,
    0x40000000UL, 0x00800000UL, 0x3F800000UL, 0x00000001UL,
    0x7F800000UL, 0xFF800000UL, 0x3F800000UL, 0x7F800000UL,
    0x3F800000UL, 0x3F800000UL, 0x7FC00000UL, 0x7FC00000UL,
    0x3F800000UL, 0x40400000UL, 0x4B000000UL, 0x41200000UL,
    0xC1200000UL, 0x3F800000UL, 0x40000000UL, 0x7F000000UL,
    0x00000000UL, 0x00000000UL, 0x3F800000UL, 0xFF800000UL,
};
#define FP_NBIN ((int)(sizeof(FP_BA) / sizeof(FP_BA[0])))

/* float -> int vectors (fix): incl. nan (IR sign-clamp policy) */
static const unsigned long FP_FA[] = {
    0x00000000UL, 0x80000000UL, 0x3F800000UL, 0xBF800000UL,
    0x7F7FFFFFUL, 0xFF7FFFFFUL, 0x41200000UL, 0xC1200000UL,
    0x40490FDBUL, 0x40C90FDBUL, 0x3F000000UL, 0x00800000UL,
    0x00000001UL, 0x7F800000UL, 0xFF800000UL, 0x7FC00000UL,
    0xFFC00000UL, 0x4B000000UL, 0x4B800000UL, 0x4BC00000UL,
};
#define FP_NFIX ((int)(sizeof(FP_FA) / sizeof(FP_FA[0])))

/* int -> float vectors (tofloat): RNE rounding + INT_MIN + unsigned max */
static const unsigned long FP_IA[] = {
    0x00000000UL, 0x00000001UL, 0xFFFFFFFFUL, 0x7FFFFFFFUL,
    0x80000000UL, 0x40000000UL, 0x00800000UL, 0x007FFFFFUL,
    0x00FFFFFFUL, 0x01000000UL, 0x01000001UL, 0x01800001UL,
    0x40490FDBUL, 0x00000002UL, 0xC0000000UL, 0xFFFFFFFFUL,
};
#define FP_NTOF ((int)(sizeof(FP_IA) / sizeof(FP_IA[0])))

#endif /* FP_VECTORS_H */