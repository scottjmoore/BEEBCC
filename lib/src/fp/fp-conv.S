/* BeebCC FP §13.1 P1 — float<->int conversions (libfp.a member fp-conv).
 * Four entries, two shared cores (merged-member precedent; libcrt Phase 0:
 * fixsfsi 225 + fixunssfsi 137 + floatsisf 999 + floatunsisf 911 = 2,272 B):
 *   __fixsfsi / __fixunssfsi     -> c_fix (float -> int32, truncate toward 0)
 *   __floatsisf / __floatunsisf  -> c_tof (int32 -> float, RNE)
 * ABI: float a = A/X/__rc2/__rc3; int32 v = A/X/__rc2/__rc3 (LE); ret same.
 * Semantics (match compiler-rt IR):
 *   fix: exp < 127 -> 0; exp >= 159 -> clamp (signed: sign ? $80000000 :
 *     $7FFFFFFF — NaN follows the sign-bit clamp per IR; unsigned:
 *     $FFFFFFFF); 127 <= exp < 150: (mant|imp) >> (150-exp); 150 <= exp
 *     <= 158: (mant|imp) << (exp-150); signed mode negates.
 *   tofloat: v == 0 -> +0; m = |v| (signed) / v (unsigned); t = top bit;
 *     t <= 23: kept = m << (23-t) exact; t >= 24: kept = m >> (t-23) with
 *     exact g/sticky, RNE (up iff g && (sticky || kept odd)); exp_r = 127+t.
 * Mode flag: ROUND_F bit7 = signed (1) / unsigned (0); bit1 = neg-seen.
 * Scratch: mant_a[0..7] + mant_b[0..6] working bytes (no unpair, no rc-pool
 * scratch, Y untouched).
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
        /* fix core */
        .set F_M0, 14
        .set F_M1, 15
        .set F_M2, 16
        .set F_V3, 6
        .set F_CNT, 7
        .set F_T3, 9
        /* tofloat core */
        .set T_V0, 3
        .set T_V1, 4
        .set T_S0, 5
        .set T_S1, 6
        .set T_S2, 7
        .set T_S3, 8
        .set T_ST, 19
        .set T_CNT, 20
        .set T_T, 9
        .set T_EXP, 10

        .global __fixsfsi
        .global __fixunssfsi
        .global __floatsisf
        .global __floatunsisf
__fixsfsi:
        sta __fp_scratch+F_M0              /* a0 = A — precedes the flag load */
        stx __fp_scratch+F_M1              /* a1 = X */
        lda #$80
        sta __fp_scratch+ROUND_F           /* mode: signed */
        jmp c_fix
__fixunssfsi:
        sta __fp_scratch+F_M0
        stx __fp_scratch+F_M1
        lda #0
        sta __fp_scratch+ROUND_F
        jmp c_fix
__floatsisf:
        sta __fp_scratch+T_V0              /* v0 = A — precedes the flag load */
        stx __fp_scratch+T_V1              /* v1 = X */
        lda #$80
        sta __fp_scratch+ROUND_F           /* mode: signed */
        jmp c_tof
__floatunsisf:
        sta __fp_scratch+T_V0
        stx __fp_scratch+T_V1
        lda #0
        sta __fp_scratch+ROUND_F
        jmp c_tof

/* ---- c_fix: float -> int32 ---- */
c_fix:
        /* F_M0/F_M1 already hold a0/a1 (entries save before the flag load) */
        lda __rc3
        and #$7F
        asl
        sta __fp_scratch+F_T3
        lda __rc2
        bpl c_e0
        inc __fp_scratch+F_T3
c_e0:
        lda __rc2
        and #$7F
        ora #$80
        sta __fp_scratch+F_M2                           /* m2 = mant|implicit */
        lda __fp_scratch+F_T3                           /* exp */
        cmp #127
        bcs c_shf2
        jmp c_retz
c_shf2:
        cmp #159
        bcc c_shf
        jmp c_clamp
c_shf:
        sec
        sbc #150
        bcs c_lsh                          /* exp >= 150: A = exp-150 */
        eor #$FF
        sec
        adc #0                             /* A = 150 - exp (1..23) */
c_rsh:
        sta __fp_scratch+F_CNT
        lda #0
        sta __fp_scratch+F_V3
c_rshlp:
        /* right shift: carry flows top-down V3->M2->M1->M0.
         * CLC each iteration: M0's bit0 CF must NOT feed back into
         * ror V3 (carry circulation glues junk into V3). */
        clc
        ror __fp_scratch+F_V3
        ror __fp_scratch+F_M2
        ror __fp_scratch+F_M1
        ror __fp_scratch+F_M0
        dec __fp_scratch+F_CNT
        bne c_rshlp
        jmp c_sign
c_lsh:
        sta __fp_scratch+F_CNT
        /* Z from c_shf's `sbc #150`: A==0 iff exp==150 (zero shift).
         * dec/bne with CNT=0 would wrap through $FF forever. */
        beq c_lshz
        lda #0
        sta __fp_scratch+F_V3
c_lshlp:
        asl __fp_scratch+F_M0
        rol __fp_scratch+F_M1
        rol __fp_scratch+F_M2
        rol __fp_scratch+F_V3
        dec __fp_scratch+F_CNT
        bne c_lshlp
        jmp c_sign
c_lshz:
        lda #0
        sta __fp_scratch+F_V3
c_sign:
        lda __rc3
        bpl c_pack
        lda __fp_scratch+ROUND_F
        bpl c_pack                         /* unsigned: no negate */
        /* v = 0 - v (32-bit) */
        sec
        lda #0
        sbc __fp_scratch+F_M0
        sta __fp_scratch+F_M0
        lda #0
        sbc __fp_scratch+F_M1
        sta __fp_scratch+F_M1
        lda #0
        sbc __fp_scratch+F_M2
        sta __fp_scratch+F_M2
        lda #0
        sbc __fp_scratch+F_V3
        sta __fp_scratch+F_V3
c_pack:
        lda __fp_scratch+F_M2
        sta __rc2
        lda __fp_scratch+F_V3
        sta __rc3
        ldx __fp_scratch+F_M1
        lda __fp_scratch+F_M0
        rts
c_retz:
        lda #0
        tax
        stx __rc2
        stx __rc3
        rts
c_clamp:
        lda __fp_scratch+ROUND_F
        bpl c_cu                           /* unsigned -> $FFFFFFFF */
        lda __rc3
        bpl c_cp                           /* signed pos -> $7FFFFFFF */
        /* signed neg -> $80000000: rc3 first, A/X LAST (ret = A/X/rc2/rc3) */
        lda #$80
        sta __rc3
        lda #0
        tax
        stx __rc2
        rts
c_cp:
        /* signed pos -> $7FFFFFFF: rc3 first, A/X last */
        lda #$7F
        sta __rc3
        lda #$FF
        tax
        stx __rc2
        rts
c_cu:
        lda #$FF
        tax
        stx __rc2
        stx __rc3
        rts

/* ---- c_tof: int32 -> float ---- */
c_tof:
        /* T_V0/T_V1 already hold v0/v1 (entries save before the flag load) */
        lda __fp_scratch+ROUND_F
        bpl c_tzero                        /* unsigned: m = v */
        lda __rc3
        bpl c_tzero                        /* v >= 0 */
        lda __fp_scratch+ROUND_F
        ora #2
        sta __fp_scratch+ROUND_F                        /* neg-seen */
        sec
        lda #0
        sbc __fp_scratch+T_V0
        sta __fp_scratch+T_V0
        lda #0
        sbc __fp_scratch+T_V1
        sta __fp_scratch+T_V1
        /* 0 - rc2 - CF / 0 - rc3 - CF: the low halves were 0-mem;
         * `lda rc; sbc #0` would compute rc-CF, not 0-rc-CF */
        lda #0
        sbc __rc2
        sta __rc2
        lda #0
        sbc __rc3
        sta __rc3
c_tzero:
        lda __fp_scratch+T_V0
        ora __fp_scratch+T_V1
        ora __rc2
        ora __rc3
        bne c_tscan
        jmp c_tret0
c_tscan:
        /* snapshot m: the asl scan loops DESTROY the byte they scan,
         * and the kept/rounding paths need the original value */
        lda __fp_scratch+T_V0
        sta __fp_scratch+T_S0
        lda __fp_scratch+T_V1
        sta __fp_scratch+T_S1
        lda __rc2
        sta __fp_scratch+T_S2
        lda __rc3
        sta __fp_scratch+T_S3
        /* t = index of top set bit of m (v3:v2:v1:v0) */
        lda __fp_scratch+T_S3
        bne c_ts3
        lda __fp_scratch+T_S2
        bne c_ts2
        lda __fp_scratch+T_S1
        bne c_ts1
        ldx #7
c_tl0:
        asl __fp_scratch+T_S0
        bcs c_tf0
        dex
        bne c_tl0
c_tf0:
        txa
        jmp c_tset
c_ts1:
        ldx #7
c_tl1:
        asl __fp_scratch+T_S1
        bcs c_tf1
        dex
        bne c_tl1
c_tf1:
        txa
        clc
        adc #8
        jmp c_tset
c_ts2:
        ldx #7
c_tl2:
        asl __fp_scratch+T_S2
        bcs c_tf2
        dex
        bne c_tl2
c_tf2:
        txa
        clc
        adc #16
        jmp c_tset
c_ts3:
        ldx #7
c_tl3:
        asl __fp_scratch+T_S3
        bcs c_tf3
        dex
        bne c_tl3
c_tf3:
        txa
        clc
        adc #24
c_tset:
        sta __fp_scratch+T_T                            /* t (0..31) */
        clc
        adc #127
        sta __fp_scratch+T_EXP                          /* exp_r = 127 + t (<= 158) */
        /* sign byte -> T_S0 */
        lda __fp_scratch+ROUND_F
        bpl c_tsg0
        lda __fp_scratch+ROUND_F
        and #2
        beq c_tsg0
        lda #$80
        jmp c_tsg1
c_tsg0:
        lda #0
c_tsg1:
        /* sign byte lives in T_S0: T_CNT is the shift-loop counter and
         * would clobber it before c_tenc reads it */
        sta __fp_scratch+T_S0
        lda __fp_scratch+T_T
        cmp #24
        bcs c_trsh                         /* t >= 24: right-shift path */
        /* t <= 23: kept = m << (23 - t), exact */
        sec
        lda #23
        sbc __fp_scratch+T_T
        sta __fp_scratch+T_CNT
        beq c_tenc
c_tllp:
        asl __fp_scratch+T_V0
        rol __fp_scratch+T_V1
        rol __rc2
        dec __fp_scratch+T_CNT
        bne c_tllp
        jmp c_tenc
c_trsh:
        /* s = t - 23 (1..8): phase 1 = s-1 shifts (sticky), phase 2 = g */
        sec
        lda __fp_scratch+T_T
        sbc #23
        sta __fp_scratch+T_CNT
        lda #0
        sta __fp_scratch+T_ST
        dec __fp_scratch+T_CNT
        beq c_tp2
c_tp1:
        clc                                /* exit bit = old V0 bit0; the
         * clc stops the V0-exit CF from circulating back into ror rc3 */
        ror __rc3
        ror __rc2
        ror __fp_scratch+T_V1
        ror __fp_scratch+T_V0
        bcc c_tp1n
        inc __fp_scratch+T_ST
c_tp1n:
        dec __fp_scratch+T_CNT
        bne c_tp1
c_tp2:
        clc
        ror __rc3
        ror __rc2
        ror __fp_scratch+T_V1
        ror __fp_scratch+T_V0              /* CF = g (m[s-1]) */
c_trne:
        bcc c_tenc                         /* g = 0: truncate */
        lda __fp_scratch+T_ST
        bne c_tup
        lda __fp_scratch+T_V0
        and #1
        beq c_tenc                         /* tie, kept even */
c_tup:
        inc __fp_scratch+T_V0
        bne c_tenc
        inc __fp_scratch+T_V1
        bne c_tenc
        inc __rc2
        bne c_tenc
        /* kept overflowed: $800000 + exp_r++ */
        lda #0
        sta __fp_scratch+T_V0
        sta __fp_scratch+T_V1
        lda #$80
        sta __rc2
        inc __fp_scratch+T_EXP
c_tenc:
        lda __fp_scratch+T_EXP
        lsr
        ora __fp_scratch+T_S0                           /* b3 = sign | (exp >> 1) */
        sta __rc3
        lda __fp_scratch+T_EXP
        and #1
        beq c_te0
        lda __rc2
        and #$7F
        ora #$80
        jmp c_te1
c_te0:
        lda __rc2
        and #$7F
c_te1:
        sta __rc2                          /* b2 = (exp&1)<<7 | kept2&$7F */
        ldx __fp_scratch+T_V1
        lda __fp_scratch+T_V0
        rts
c_tret0:
        lda #0
        tax
        stx __rc2
        stx __rc3
        rts