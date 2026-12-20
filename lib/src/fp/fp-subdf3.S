/* BeebCC FP §13.1 P2 — __subdf3: exact tail-jmp (a - b == a + (-b) under
 * IEEE RN; negation is exact). Flips b's sign byte (__rc15 = b byte7) and
 * jumps to __adddf3. Declared-delta note: a NaN b propagates with its sign
 * flipped by the add policy (quieted) — recorded in the differential model
 * (model_dsub == model_dadd(ua, ub ^ sign-flip), byte-exact).
 */
        .global __subdf3
__subdf3:
        pha                     /* a0 = A must survive the flip (unpair reads A) */
        lda __rc15
        eor #$80
        sta __rc15
        pla
        jmp __adddf3