/* BeebCC FP §13.1 P2 — double comparisons (libfp.a member fp-comparedf2).
 * Six frozen entries share one raw-bit core (P1 fp-comparesf2.S precedent,
 * extended 4 -> 8 bytes):
 *   __eqdf2 __nedf2 __ltdf2 __ledf2  -> les-family core (NaN -> +1)
 *   __gtdf2 __gedf2                  -> ges-family core (NaN -> -1)
 * NO unpair: model_dcmp compares RAW bits (denormal inputs are NOT flushed
 * here — flush would break denormal-vs-zero order); dunpair's flush is an
 * arith-only delta. Core = sign(a-b) of the RAW IEEE bits, three-way
 * {-1, 0, +1} scalarized 4B LE (b0=A, b1=X, b2=__rc2, b3=__rc3):
 *   - NaN: exp 2047 (rc7&$7F == $7F && rc6&$F0 == $F0) + mantissa bytes
 *     != 0 -> family value (CMP_F=+9: les 1, ges 2).
 *   - both +-0 (non-sign bits all zero) -> 0.
 *   - mixed signs: no subtraction (wrap would invert a+/b-): a+ -> +1,
 *     a- -> -1.
 *   - same sign: 8-byte raw subtract — d = a-b (both pos) or b-a (both
 *     neg, reversed: |b|>|a| -> d>0 -> a>b for negatives) — d7 = A:
 *     d63 set -> -1; d0..d6 zero -> 0; else +1. d bytes live in +3..+10
 *     (CMP_A0/CMP_A1/CMP_T/+6..+10; +9 aliases CMP_F — dead by subtract
 *     time, NaN branch exits before; +10 = DAL dead in cmp).
 * Entry save-before-flag-load (P2 inheritance): a0/a1 saved before the
 * family-flag lda. rc pool never scratch; Y untouched; NMOS 6502 only.
 */
        .set CMP_A0, 3
        .set CMP_A1, 4
        .set CMP_T,  5
        .set D2,     6
        .set D3,     7
        .set D4,     8
        .set D5,     9
        .set D6,     10
        .set CMP_F,  9

        .global __eqdf2
        .global __nedf2
        .global __ltdf2
        .global __ledf2
        .global __gtdf2
        .global __gedf2
        .global __cmpdf2
        .global __unorddf2
__cmpdf2:
__eqdf2:
__nedf2:
__ltdf2:
__ledf2:
        sta __fp_scratch+CMP_A0            /* a0 = A — MUST precede flag load */
        stx __fp_scratch+CMP_A1            /* a1 = X (X intact at entry) */
        lda #1
        sta __fp_scratch+CMP_F
        jmp c2_core
__gtdf2:
__gedf2:
        sta __fp_scratch+CMP_A0
        stx __fp_scratch+CMP_A1
        lda #2
        sta __fp_scratch+CMP_F
        jmp c2_core

c2_core:
        /* ---- nan_a ---- */
        lda __rc7
        and #$7F
        cmp #$7F
        bne c2_chkb
        lda __rc6
        and #$F0
        cmp #$F0
        bne c2_chkb
        lda __rc2
        ora __rc3
        ora __rc4
        ora __rc5
        ora __fp_scratch+CMP_A1
        ora __fp_scratch+CMP_A0
        sta __fp_scratch+CMP_T
        lda __rc6
        and #$0F
        ora __fp_scratch+CMP_T
        beq c2_chkb
        jmp c2_nan
        /* ---- nan_b ---- */
c2_chkb:
        lda __rc15
        and #$7F
        cmp #$7F
        bne c2_zero
        lda __rc14
        and #$F0
        cmp #$F0
        bne c2_zero
        lda __rc8
        ora __rc9
        ora __rc10
        ora __rc11
        ora __rc12
        ora __rc13
        sta __fp_scratch+CMP_T
        lda __rc14
        and #$0F
        ora __fp_scratch+CMP_T
        beq c2_zero
        jmp c2_nan
        /* ---- both zero: non-sign bits all zero ---- */
c2_zero:
        lda __rc7
        and #$7F
        ora __rc6
        ora __rc5
        ora __rc4
        ora __rc3
        ora __rc2
        ora __fp_scratch+CMP_A1
        ora __fp_scratch+CMP_A0
        sta __fp_scratch+CMP_T
        lda __rc15
        and #$7F
        ora __rc14
        ora __rc13
        ora __rc12
        ora __rc11
        ora __rc10
        ora __rc9
        ora __rc8
        ora __fp_scratch+CMP_T
        bne c2_sign
        /* equal zeros -> 0 */
        jmp c2_ret0
        /* ---- mixed signs: no subtraction ---- */
c2_sign:
        lda __rc7
        eor __rc15
        bpl c2_same                          /* same sign: subtract raw bits */
        lda __rc7
        bpl c2_zrp                           /* a+ vs b-: +1 */
        jmp c2_retN                          /* a- vs b+: -1 */
c2_zrp:
        jmp c2_retP
        /* ---- same sign: 8-byte raw subtract ---- */
c2_same:
        lda __rc7
        and __rc15
        bpl c2_fwd                           /* MSB(a&b) clear: not both neg */
        /* both negative: d = b - a (reversed magnitude order) */
        sec
        lda __rc8
        sbc __fp_scratch+CMP_A0
        sta __fp_scratch+CMP_A0
        lda __rc9
        sbc __fp_scratch+CMP_A1
        sta __fp_scratch+CMP_A1
        lda __rc10
        sbc __rc2
        sta __fp_scratch+D2
        lda __rc11
        sbc __rc3
        sta __fp_scratch+D3
        lda __rc12
        sbc __rc4
        sta __fp_scratch+D4
        lda __rc13
        sbc __rc5
        sta __fp_scratch+D5
        lda __rc14
        sbc __rc6
        sta __fp_scratch+D6
        lda __rc15
        sbc __rc7
        jmp c2_dtest
c2_fwd:
        /* both positive: d = a - b */
        sec
        lda __fp_scratch+CMP_A0
        sbc __rc8
        sta __fp_scratch+CMP_A0
        lda __fp_scratch+CMP_A1
        sbc __rc9
        sta __fp_scratch+CMP_A1
        lda __rc2
        sbc __rc10
        sta __fp_scratch+D2
        lda __rc3
        sbc __rc11
        sta __fp_scratch+D3
        lda __rc4
        sbc __rc12
        sta __fp_scratch+D4
        lda __rc5
        sbc __rc13
        sta __fp_scratch+D5
        lda __rc6
        sbc __rc14
        sta __fp_scratch+D6
        lda __rc7
        sbc __rc15
c2_dtest:
        /* A = d7: d63 set -> -1; else zero test over d0..d6 */
        bmi c2_retN
        ora __fp_scratch+CMP_A0
        ora __fp_scratch+CMP_A1
        ora __fp_scratch+D2
        ora __fp_scratch+D3
        ora __fp_scratch+D4
        ora __fp_scratch+D5
        ora __fp_scratch+D6
        beq c2_ret0
        jmp c2_retP
c2_nan:
        lda __fp_scratch+CMP_F
        cmp #1
        beq c2_retP                          /* les family: NaN -> +1 */
        /* ges family: NaN -> -1 */
c2_retN:
        lda #$FF
        tax
        stx __rc2
        stx __rc3
        rts
c2_ret0:
        lda #0
        tax
        stx __rc2
        stx __rc3
        rts
c2_retP:
        lda #1
        ldx #0
        stx __rc2
        stx __rc3
        rts

/* __unorddf2: 1 if either operand is NaN, else 0 (compiler-rt IR shape;
 * libcrt member-granularity necessity — same precedent as P1 __unordsf2). */
__unorddf2:
        sta __fp_scratch+CMP_A0            /* a0 = A — save before any load */
        stx __fp_scratch+CMP_A1
        lda __rc7
        and #$7F
        cmp #$7F
        bne u2_chkb
        lda __rc6
        and #$F0
        cmp #$F0
        bne u2_chkb
        lda __rc2
        ora __rc3
        ora __rc4
        ora __rc5
        ora __fp_scratch+CMP_A1
        ora __fp_scratch+CMP_A0
        sta __fp_scratch+CMP_T
        lda __rc6
        and #$0F
        ora __fp_scratch+CMP_T
        bne u2_one
u2_chkb:
        lda __rc15
        and #$7F
        cmp #$7F
        bne u2_zero
        lda __rc14
        and #$F0
        cmp #$F0
        bne u2_zero
        lda __rc8
        ora __rc9
        ora __rc10
        ora __rc11
        ora __rc12
        ora __rc13
        sta __fp_scratch+CMP_T
        lda __rc14
        and #$0F
        ora __fp_scratch+CMP_T
        bne u2_one
u2_zero:
        lda #0
        tax
        stx __rc2
        stx __rc3
        rts
u2_one:
        lda #1
        tax
        stx __rc2
        stx __rc3
        rts
