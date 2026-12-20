/* BeebCC FP §13.1 P1 — __addsf3 (libfp.a member fp-addsf3; __subsf3 rides
 * via its sign-flip tail-jmp member). EXACT round-to-nearest ties-to-even:
 * 48-bit fixed-point align (V_i = M_i << (d - d_i), cap d at 24; capped
 * small-operand residual L = M_small >> (diff-24) added back + substicky
 * ROUND_F bit6 = OR of bits shifted out — exact in all cases incl. ties),
 * top-bit normalization (__fp_topn), exact-residual RNE (__fp_rnd3).
 * Declared deltas (PLAN :481-484): denormal flush-to-zero (in __fp_unpair),
 * inf-inf -> canonical qNaN, subnormal result -> signed zero.
 * Role normalization: mant_a = SMALLER exponent, mant_b = LARGER (swap when
 * ea >= eb), so E = EXP_B, d = EXP_B - EXP_A >= 0, at most one capped.
 * ABI: a = A/X/__rc2/__rc3, b = __rc4..__rc7, ret = A/X/__rc2/__rc3.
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

        .global __addsf3
__addsf3:
        jsr __fp_unpair
        lda #0
        sta __fp_scratch+ROUND_F           /* AFTER unpair: entry A = a0 must survive */
        /* ---- specials: nan / inf / zero ---- */
        lda __fp_scratch+EXP_A
        cmp #255
        bne a_sp_b
        lda __fp_scratch+MANT_A
        ora __fp_scratch+MANT_A+1
        ora __fp_scratch+MANT_A+2
        beq a_sp_infa
        jmp a_ret_nan_a                 /* nan_a -> quiet(a) */
a_sp_b:
        lda __fp_scratch+EXP_B
        cmp #255
        beq a_sp_binf
        /* b finite-or-zero: zero check */
        lda __fp_scratch+EXP_A
        beq a_zz_a                      /* a zero -> b side */
        jmp a_normal
a_zz_a:
        lda __fp_scratch+EXP_B
        beq a_both_zero                /* a zero, b normal -> result = b */
        /* result = b */
        lda __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        lda __fp_scratch+EXP_B
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_B+1
        sta __fp_scratch+EXP_R+1
        lda __fp_scratch+MANT_B
        sta __fp_scratch+MANT_R+3
        lda __fp_scratch+MANT_B+1
        sta __fp_scratch+MANT_R+4
        lda __fp_scratch+MANT_B+2
        sta __fp_scratch+MANT_R+5
        jsr __fp_packr
        rts
a_both_zero:
        /* sign_r = sign_a & sign_b (+0/+0=+0, -0/-0=-0, mixed=+0) */
        lda __fp_scratch+SIGN_A
        and __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        lda #0
        sta __fp_scratch+EXP_R
        sta __fp_scratch+EXP_R+1
        jmp a_ret_zero_kept
a_sp_binf:
        lda __fp_scratch+MANT_B
        ora __fp_scratch+MANT_B+1
        ora __fp_scratch+MANT_B+2
        beq a_sp_infb
        jmp a_ret_nan_b                 /* nan_b -> quiet(b) */
a_sp_infa:
        lda __fp_scratch+EXP_B
        cmp #255
        bne a_ret_infa                  /* inf_a + finite -> inf(sign_a) */
        lda __fp_scratch+SIGN_A
        eor __fp_scratch+SIGN_B
        bne a_ret_qnan                  /* inf-inf form -> canonical qNaN */
a_ret_infa:                             /* inf(sign_a) */
        lda __fp_scratch+SIGN_A
        sta __fp_scratch+SIGN_R
        lda #255
        sta __fp_scratch+EXP_R
        lda #0
        sta __fp_scratch+EXP_R+1
        jmp a_ret_zero_kept
a_sp_infb:
        lda __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        lda #255
        sta __fp_scratch+EXP_R
        lda #0
        sta __fp_scratch+EXP_R+1
        jmp a_ret_zero_kept
a_ret_nan_a:
        lda __fp_scratch+SIGN_A
        sta __fp_scratch+SIGN_R
        lda __fp_scratch+MANT_A
        sta __fp_scratch+MANT_R+3
        lda __fp_scratch+MANT_A+1
        sta __fp_scratch+MANT_R+4
        lda __fp_scratch+MANT_A+2
        ora #$40
        sta __fp_scratch+MANT_R+5
        jsr __fp_outnan
        rts
a_ret_nan_b:
        lda __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        lda __fp_scratch+MANT_B
        sta __fp_scratch+MANT_R+3
        lda __fp_scratch+MANT_B+1
        sta __fp_scratch+MANT_R+4
        lda __fp_scratch+MANT_B+2
        ora #$40
        sta __fp_scratch+MANT_R+5
        jsr __fp_outnan
        rts
a_ret_qnan:
        lda #0
        sta __fp_scratch+SIGN_R
        lda #0
        sta __fp_scratch+MANT_R+3
        sta __fp_scratch+MANT_R+4
        lda #$40
        sta __fp_scratch+MANT_R+5
        jsr __fp_outnan
        rts
a_ret_zero_kept:
        lda #0
        sta __fp_scratch+MANT_R+3
        sta __fp_scratch+MANT_R+4
        sta __fp_scratch+MANT_R+5
        jsr __fp_packr
        rts

a_normal:
        /* role normalization: ea >= eb -> swap a<->b fields (sign/exp/mant)
         * so mant_a = smaller exponent, mant_b = larger.
         * 6502 CMP: C=1 iff A >= operand (no borrow) -> bcs swaps. */
        lda __fp_scratch+EXP_A
        cmp __fp_scratch+EXP_B
        bcs a_swap
        jmp a_align
a_swap:
        lda __fp_scratch+SIGN_A
        ldx __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_B
        stx __fp_scratch+SIGN_A
        lda __fp_scratch+EXP_A
        ldx __fp_scratch+EXP_B
        sta __fp_scratch+EXP_B
        stx __fp_scratch+EXP_A
        lda __fp_scratch+EXP_A+1
        ldx __fp_scratch+EXP_B+1
        sta __fp_scratch+EXP_B+1
        stx __fp_scratch+EXP_A+1
        lda __fp_scratch+MANT_A
        ldx __fp_scratch+MANT_B
        sta __fp_scratch+MANT_B
        stx __fp_scratch+MANT_A
        lda __fp_scratch+MANT_A+1
        ldx __fp_scratch+MANT_B+1
        sta __fp_scratch+MANT_B+1
        stx __fp_scratch+MANT_A+1
        lda __fp_scratch+MANT_A+2
        ldx __fp_scratch+MANT_B+2
        sta __fp_scratch+MANT_B+2
        stx __fp_scratch+MANT_A+2
a_align:
        lda __fp_scratch+EXP_B
        sta __fp_scratch+TMP1           /* E = larger exponent */
        sec
        lda __fp_scratch+EXP_B
        sbc __fp_scratch+EXP_A
        sta __fp_scratch+SHIFT_N        /* diff >= 0 */
        lda __fp_scratch+SHIFT_N
        cmp #25
        bcs a_capped
        /* ---- uncapped: d = diff; V_b = M_b << d; V_a = M_a ---- */
        sta __fp_scratch+TMP2           /* d */
        lda #0
        sta __fp_scratch+MANT_B+3
        sta __fp_scratch+MANT_B+4
        sta __fp_scratch+MANT_B+5
        lda __fp_scratch+SHIFT_N
        beq a_va_zero
a_shlb:
        asl __fp_scratch+MANT_B
        rol __fp_scratch+MANT_B+1
        rol __fp_scratch+MANT_B+2
        rol __fp_scratch+MANT_B+3
        rol __fp_scratch+MANT_B+4
        rol __fp_scratch+MANT_B+5
        dec __fp_scratch+SHIFT_N
        bne a_shlb
a_va_zero:
        lda #0
        sta __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_A+5
        jmp a_addsub
a_capped:
        /* ---- capped: diff >= 25 -> d = 24; L = M_a >> (diff-24) ---- */
        lda #24
        sta __fp_scratch+TMP2           /* d = 24 */
        sec
        lda __fp_scratch+SHIFT_N
        sbc #24
        sta __fp_scratch+SHIFT_N        /* k = diff - 24 (1..229) */
        /* V_b = M_b << 24 */
        lda #0
        sta __fp_scratch+MANT_B+3
        sta __fp_scratch+MANT_B+4
        sta __fp_scratch+MANT_B+5
        lda #24
        sta __fp_scratch+MANT_B+6       /* counter (mant_b[6] scratch) */
a_clb:
        asl __fp_scratch+MANT_B
        rol __fp_scratch+MANT_B+1
        rol __fp_scratch+MANT_B+2
        rol __fp_scratch+MANT_B+3
        rol __fp_scratch+MANT_B+4
        rol __fp_scratch+MANT_B+5
        dec __fp_scratch+MANT_B+6
        bne a_clb
        /* L = M_a >> k; substicky = OR of shifted-out bits (ROUND_F bit6) */
        lda __fp_scratch+SHIFT_N
        sta __fp_scratch+MANT_A+6       /* counter */
a_lk:
        clc
        ror __fp_scratch+MANT_A+2
        ror __fp_scratch+MANT_A+1
        ror __fp_scratch+MANT_A
        bcc a_lk2
        lda __fp_scratch+ROUND_F
        ora #$40
        sta __fp_scratch+ROUND_F
a_lk2:
        dec __fp_scratch+MANT_A+6
        bne a_lk
        lda #0
        sta __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_A+5
        /* fall through to a_addsub */

a_addsub:
        /* signs differ -> subtract (order by magnitude), else add */
        lda __fp_scratch+SIGN_A
        eor __fp_scratch+SIGN_B
        bne a_sub
        lda __fp_scratch+SIGN_A
        sta __fp_scratch+SIGN_R
        jsr __fp_madd48               /* CF = bit48 */
        jmp a_sum
a_sub:
        jsr __fp_mcmp48               /* ZF eq, CF: V_a < V_b */
        bcc a_swapsub
        lda __fp_scratch+SIGN_A
        sta __fp_scratch+SIGN_R
        jsr __fp_msub48               /* no borrow after ordering */
        jmp a_sum
a_swapsub:
        lda __fp_scratch+MANT_A
        ldx __fp_scratch+MANT_B
        sta __fp_scratch+MANT_B
        stx __fp_scratch+MANT_A
        lda __fp_scratch+MANT_A+1
        ldx __fp_scratch+MANT_B+1
        sta __fp_scratch+MANT_B+1
        stx __fp_scratch+MANT_A+1
        lda __fp_scratch+MANT_A+2
        ldx __fp_scratch+MANT_B+2
        sta __fp_scratch+MANT_B+2
        stx __fp_scratch+MANT_A+2
        lda __fp_scratch+MANT_A+3
        ldx __fp_scratch+MANT_B+3
        sta __fp_scratch+MANT_B+3
        stx __fp_scratch+MANT_A+3
        lda __fp_scratch+MANT_A+4
        ldx __fp_scratch+MANT_B+4
        sta __fp_scratch+MANT_B+4
        stx __fp_scratch+MANT_A+4
        lda __fp_scratch+MANT_A+5
        ldx __fp_scratch+MANT_B+5
        sta __fp_scratch+MANT_B+5
        stx __fp_scratch+MANT_A+5
        lda __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        jsr __fp_msub48
a_sum:
        /* S48 == 0 -> +0 (x + -x = +0 under RN; equal magnitudes -> +0) */
        lda __fp_scratch+MANT_R
        ora __fp_scratch+MANT_R+1
        ora __fp_scratch+MANT_R+2
        ora __fp_scratch+MANT_R+3
        ora __fp_scratch+MANT_R+4
        ora __fp_scratch+MANT_R+5
        bne a_nz
        lda #0
        sta __fp_scratch+SIGN_R
        sta __fp_scratch+EXP_R
        sta __fp_scratch+EXP_R+1
        sta __fp_scratch+MANT_R+3
        sta __fp_scratch+MANT_R+4
        sta __fp_scratch+MANT_R+5
        jsr __fp_packr
        rts
a_nz:
        clc                           /* sum/diff < 2^48: never the p48 path;
                                      * CF at entry is madd48/msub48 carry-out junk */
        jsr __fp_topn                 /* SHIFT_N = s; kept/residual in place */
        jsr __fp_expR                 /* EXP_R = (E - d + 24) - s */
        jsr __fp_rnd3                 /* exact RNE (+ substicky bit6) */
        jsr __fp_packr
        rts
