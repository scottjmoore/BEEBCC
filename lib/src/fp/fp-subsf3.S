/* BeebCC FP §13.1 P1 — __subsf3: exact tail-jmp (a - b == a + (-b) under
 * IEEE RN; negation is exact). Flips b's sign byte (__rc7 = b byte3) and
 * jumps to __addsf3. Declared-delta note: a NaN b propagates with its sign
 * flipped by the add policy (quieted) — recorded in the differential model.
 */
        .global __subsf3
__subsf3:
        pha                     /* a0 = A must survive the flip (unpair reads A) */
        lda __rc7
        eor #$80
        sta __rc7
        pla
        jmp __addsf3
