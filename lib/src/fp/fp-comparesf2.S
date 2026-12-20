/* BeebCC FP §13.1 P1 — float comparisons (libfp.a member fp-comparesf2).
 * Six frozen entries share one raw-bit core (libcrt merged-section
 * precedent, Phase 0: lesf2/eqsf2/ltsf2/nesf2 merged 345 B; gesf2/gtsf2
 * 404 B):
 *   __eqsf2 __nesf2 __ltsf2 __lesf2  -> les-family core (NaN -> +1)
 *   __gtsf2 __gesf2                  -> ges-family core (NaN -> -1)
 * __cmpsf2 (alias of the lesf2 entry) and __unordsf2 (NaN test -> 0/1) are
 * ALSO defined here: libcrt bundles them in the SAME comparesf2.c.obj
 * member and platform bitcode references __unordsf2, so leaving them to
 * libcrt extracts that member and collides with this one (duplicate
 * __lesf2/__gesf2 — measured). Member-granularity necessity, not new
 * frozen libcalls.
 * Core = sign(a-b) of the RAW IEEE bits, three-way {-1, 0, +1} scalarized
 * 4B LE (b0=A, b1=X, b2=__rc2, b3=__rc3):
 *   - NaN: exp 255 + mantissa != 0 -> family value.
 *   - both +-0 (|a| | |b| == 0) -> 0 (so +-0 compare equal).
 *   - else: signed 32-bit subtract of raw bits; two negatives reverse the
 *     subtract direction (signed order inverts for same-sign negatives),
 *     then d<0 -> -1, d==0 -> 0, d>0 -> +1. Exact for inf/finite: raw-bit
 *     signed order = numeric order. Matches compiler-rt comparesf2 IR.
 * Scratch used: mant_a[0..2] (CMP_A0/CMP_A1/CMP_T) + mant_a[6] (CMP_F
 * family flag) — no unpair, no rc-pool use, Y untouched.
 */
        .set SIGN_A, 0
        .set EXP_A, 1
        .set MANT_A, 3
        .set SIGN_B, 11
        .set EXP_B, 12
        .set MANT_B, 14
        .set SIGN_R, 22
        .set EXP_R, 23
        .set MANT_R, 25
        .set SHIFT_N, 33
        .set ROUND_F, 34
        .set TMP1, 35
        .set TMP2, 36
        .set CMP_A0, 3
        .set CMP_A1, 4
        .set CMP_T, 5
        .set CMP_F, 9

        .global __eqsf2
        .global __nesf2
        .global __ltsf2
        .global __lesf2
        .global __gtsf2
        .global __gesf2
        .global __cmpsf2
        .global __unordsf2
__cmpsf2:
__eqsf2:
__nesf2:
__ltsf2:
__lesf2:
        sta __fp_scratch+CMP_A0            /* a0 = A — MUST precede the flag load */
        stx __fp_scratch+CMP_A1            /* a1 = X (X intact at entry) */
        lda #1
        sta __fp_scratch+CMP_F
        jmp c_core
__gtsf2:
__gesf2:
        sta __fp_scratch+CMP_A0
        stx __fp_scratch+CMP_A1
        lda #2
        sta __fp_scratch+CMP_F
        jmp c_core

/* __unordsf2: 1 if either operand is NaN, else 0 (compiler-rt IR shape). */
__unordsf2:
        sta __fp_scratch+CMP_A0            /* a0 = A */
        stx __fp_scratch+CMP_A1            /* a1 = X */
        lda __rc3
        and #$7F
        cmp #$7F
        bne u_chkb
        lda __rc2
        bpl u_chkb
        and #$7F
        ora __fp_scratch+CMP_A1
        ora __fp_scratch+CMP_A0
        bne u_one
u_chkb:
        lda __rc7
        and #$7F
        cmp #$7F
        bne u_zero
        lda __rc6
        bpl u_zero
        and #$7F
        ora __rc5
        ora __rc4
        bne u_one
u_zero:
        lda #0
        tax
        stx __rc2
        stx __rc3
        rts
u_one:
        lda #1
        tax
        stx __rc2
        stx __rc3
        rts

c_core:
        /* a0/a1 already saved by the entry (A is clobbered by the flag load) */
        /* ---- nan_a ---- */
        lda __rc3
        and #$7F
        cmp #$7F
        bne c_chkb
        lda __rc2
        bpl c_chkb
        and #$7F
        ora __fp_scratch+CMP_A1
        ora __fp_scratch+CMP_A0
        beq c_chkb
        jmp c_nan
        /* ---- nan_b ---- */
c_chkb:
        lda __rc7
        and #$7F
        cmp #$7F
        bne c_zero
        lda __rc6
        bpl c_zero
        and #$7F
        ora __rc5
        ora __rc4
        beq c_zero
        jmp c_nan
        /* ---- both zero ---- */
c_zero:
        lda __rc3
        and #$7F
        ora __rc2
        ora __fp_scratch+CMP_A1
        ora __fp_scratch+CMP_A0
        sta __fp_scratch+CMP_T
        lda __rc7
        and #$7F
        ora __rc6
        ora __rc5
        ora __rc4
        ora __fp_scratch+CMP_T
        beq c_zr0
        /* ---- mixed signs: no subtraction (wrap would invert a+/b-) ---- */
        lda __rc3
        eor __rc7
        bpl c_same                          /* same sign: subtract raw bits */
        lda __rc3
        bpl c_zrp                           /* a+ vs b-: +1 */
        jmp c_retN                          /* a- vs b+: -1 */
c_same:
        lda __rc3
        and __rc7
        bpl c_fwd                          /* MSB(a&b) clear: not both neg */
        /* both negative: d = b - a */
        sec
        lda __rc4
        sbc __fp_scratch+CMP_A0
        sta __fp_scratch+CMP_A0
        lda __rc5
        sbc __fp_scratch+CMP_A1
        sta __fp_scratch+CMP_A1
        lda __rc6
        sbc __rc2
        sta __fp_scratch+CMP_T
        lda __rc7
        sbc __rc3
        jmp c_dtest
c_fwd:
        /* d = a - b */
        sec
        lda __fp_scratch+CMP_A0
        sbc __rc4
        sta __fp_scratch+CMP_A0
        lda __fp_scratch+CMP_A1
        sbc __rc5
        sta __fp_scratch+CMP_A1
        lda __rc2
        sbc __rc6
        sta __fp_scratch+CMP_T
        lda __rc3
        sbc __rc7
c_dtest:
        /* A = d3: sign first, then zero test over all four bytes */
        bmi c_retN
        ora __fp_scratch+CMP_A0
        ora __fp_scratch+CMP_A1
        ora __fp_scratch+CMP_T
        beq c_ret0
        jmp c_retP
c_zr0:
        jmp c_ret0
c_zrp:
        jmp c_retP
c_nan:
        lda __fp_scratch+CMP_F
        cmp #1
        beq c_retP
        /* ges family: NaN -> -1 */
c_retN:
        lda #$FF
        tax
        stx __rc2
        stx __rc3
        rts
c_ret0:
        lda #0
        tax
        stx __rc2
        stx __rc3
        rts
c_retP:
        lda #1
        ldx #0
        stx __rc2
        stx __rc3
        rts