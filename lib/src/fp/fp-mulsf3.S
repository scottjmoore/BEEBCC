/* BeebCC FP §13.1 P1 — __mulsf3 (libfp.a member fp-mulsf3).
 * P = M_a x M_b (24x24 -> 48-bit, schoolbook 9 pairs via __fp_mul8) into
 * mant_r[0..5]; P < 2^48 so __fp_topn runs with CF clear; exact-residual
 * RNE (__fp_rnd3). E_r = ea + eb - 126 - s (s = topn shift count; s = -1
 * for the impossible-here bit48 case uses 125).
 * Declared deltas: denormal flush (unpair); nan operand -> quieted nan
 * (a preferred); inf x 0 -> canonical qNaN; inf x finite-nonzero / inf x
 * inf -> inf(sign_a ^ sign_b); x x 0 -> zero(sign_a ^ sign_b).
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

        .global __mulsf3
__mulsf3:
        jsr __fp_unpair
        lda #0
        sta __fp_scratch+ROUND_F           /* AFTER unpair: entry A = a0 must survive */
        /* ---- specials ---- */
        lda __fp_scratch+EXP_A
        cmp #255
        bne m_sp_b
        lda __fp_scratch+MANT_A
        ora __fp_scratch+MANT_A+1
        ora __fp_scratch+MANT_A+2
        beq m_sp_infa
        jmp m_ret_nana
m_sp_b:
        lda __fp_scratch+EXP_B
        cmp #255
        beq m_sp_bchk
        /* b finite-or-zero: zero check (inline; long targets via jmp) */
        lda __fp_scratch+EXP_A
        beq m_zero_chk
        lda __fp_scratch+EXP_B
        beq m_zero_chk
        jmp m_normal
m_zero_chk:                           /* x * 0 -> zero(sign_a ^ sign_b) */
        lda __fp_scratch+SIGN_A
        eor __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        lda #0
        sta __fp_scratch+EXP_R
        sta __fp_scratch+EXP_R+1
        jmp m_ret_zerokept
m_sp_bchk:                           /* b inf/nan: mantissa decides */
        lda __fp_scratch+MANT_B
        ora __fp_scratch+MANT_B+1
        ora __fp_scratch+MANT_B+2
        beq m_sp_infb
        jmp m_ret_nanb
m_sp_infa:                             /* a inf: b zero -> qNaN; b nan -> nan;
                                          else inf(sign_a ^ sign_b) */
        lda __fp_scratch+EXP_B
        bne m_sp_infa2
        jmp m_ret_qnan
m_sp_infa2:
        cmp #255
        bne m_ret_inf
        lda __fp_scratch+MANT_B
        ora __fp_scratch+MANT_B+1
        ora __fp_scratch+MANT_B+2
        beq m_ret_inf                   /* inf x inf */
        jmp m_ret_nanb                  /* inf x nan */
m_sp_infb:                             /* b inf: a zero -> qNaN; else inf */
        lda __fp_scratch+EXP_A
        bne m_ret_inf
m_ret_qnan:
        lda #0
        sta __fp_scratch+SIGN_R
        lda #0
        sta __fp_scratch+MANT_R+3
        sta __fp_scratch+MANT_R+4
        lda #$40
        sta __fp_scratch+MANT_R+5
        jsr __fp_outnan
        rts
m_ret_inf:                             /* inf(sign_a ^ sign_b) */
        lda __fp_scratch+SIGN_A
        eor __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        lda #255
        sta __fp_scratch+EXP_R
        lda #0
        sta __fp_scratch+EXP_R+1
        jmp m_ret_zerokept
m_ret_nana:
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
m_ret_nanb:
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
m_ret_zerokept:
        lda #0
        sta __fp_scratch+MANT_R+3
        sta __fp_scratch+MANT_R+4
        sta __fp_scratch+MANT_R+5
        jsr __fp_packr
        rts
m_normal:
        lda __fp_scratch+SIGN_A
        eor __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R       /* m_normal MUST set the result sign */
        lda #0
        sta __fp_scratch+MANT_R
        sta __fp_scratch+MANT_R+1
        sta __fp_scratch+MANT_R+2
        sta __fp_scratch+MANT_R+3
        sta __fp_scratch+MANT_R+4
        sta __fp_scratch+MANT_R+5
        /* 9 schoolbook pairs: acc[i+j] += lo, acc[i+j+1] += hi.
         * Carry chain: mul8 clobbers CF, so each pair's carry-out is saved
         * (php) and restored (plp) after the next mul8. Pair 1 starts clc;
         * pair 9 omits php (P < 2^48: no carry out of acc[5]). */
        lda __fp_scratch+MANT_B
        sta __fp_scratch+TMP2
        lda __fp_scratch+MANT_A
        jsr __fp_mul8
        clc
        lda __fp_scratch+MANT_R
        adc __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_R
        lda __fp_scratch+MANT_R+1
        adc __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_R+1
        php
        lda __fp_scratch+MANT_B+1
        sta __fp_scratch+TMP2
        lda __fp_scratch+MANT_A
        jsr __fp_mul8
        plp
        lda __fp_scratch+MANT_R+1
        adc __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_R+1
        lda __fp_scratch+MANT_R+2
        adc __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_R+2
        php
        lda __fp_scratch+MANT_B+2
        sta __fp_scratch+TMP2
        lda __fp_scratch+MANT_A
        jsr __fp_mul8
        plp
        lda __fp_scratch+MANT_R+2
        adc __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_R+2
        lda __fp_scratch+MANT_R+3
        adc __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_R+3
        php
        lda __fp_scratch+MANT_B
        sta __fp_scratch+TMP2
        lda __fp_scratch+MANT_A+1
        jsr __fp_mul8
        plp
        lda __fp_scratch+MANT_R+1
        adc __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_R+1
        lda __fp_scratch+MANT_R+2
        adc __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_R+2
        php
        lda __fp_scratch+MANT_B+1
        sta __fp_scratch+TMP2
        lda __fp_scratch+MANT_A+1
        jsr __fp_mul8
        plp
        lda __fp_scratch+MANT_R+2
        adc __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_R+2
        lda __fp_scratch+MANT_R+3
        adc __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_R+3
        php
        lda __fp_scratch+MANT_B+2
        sta __fp_scratch+TMP2
        lda __fp_scratch+MANT_A+1
        jsr __fp_mul8
        plp
        lda __fp_scratch+MANT_R+3
        adc __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_R+3
        lda __fp_scratch+MANT_R+4
        adc __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_R+4
        php
        lda __fp_scratch+MANT_B
        sta __fp_scratch+TMP2
        lda __fp_scratch+MANT_A+2
        jsr __fp_mul8
        plp
        lda __fp_scratch+MANT_R+2
        adc __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_R+2
        lda __fp_scratch+MANT_R+3
        adc __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_R+3
        php
        lda __fp_scratch+MANT_B+1
        sta __fp_scratch+TMP2
        lda __fp_scratch+MANT_A+2
        jsr __fp_mul8
        plp
        lda __fp_scratch+MANT_R+3
        adc __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_R+3
        lda __fp_scratch+MANT_R+4
        adc __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_R+4
        php
        lda __fp_scratch+MANT_B+2
        sta __fp_scratch+TMP2
        lda __fp_scratch+MANT_A+2
        jsr __fp_mul8
        plp
        lda __fp_scratch+MANT_R+4
        adc __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_R+4
        lda __fp_scratch+MANT_R+5
        adc __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_R+5
        /* P < 2^48: topn with CF clear */
        clc
        jsr __fp_topn
        /* E_r = ea + eb - (126 + s) */
        clc
        lda __fp_scratch+EXP_A
        adc __fp_scratch+EXP_B
        sta __fp_scratch+EXP_R
        lda #0
        adc #0
        sta __fp_scratch+EXP_R+1
        lda __fp_scratch+SHIFT_N
        bpl m_ec1
        lda #125
        jmp m_ec2
m_ec1:
        clc
        adc #126
m_ec2:
        sta __fp_scratch+TMP1
        sec
        lda __fp_scratch+EXP_R
        sbc __fp_scratch+TMP1
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_R+1
        sbc #0
        sta __fp_scratch+EXP_R+1
        jsr __fp_rnd3
        jsr __fp_packr
        rts
