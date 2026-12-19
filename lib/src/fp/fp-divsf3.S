/* BeebCC FP §13.1 P1 — __divsf3 (libfp.a member fp-divsf3).
 * Q = M_a / M_b via __fp_divcore (restoring division, N = 24+s steps,
 * s = 23 if M_a >= M_b else 24; kept = acc, exact g/sticky round bits).
 * RNE inline: up iff g && (sticky || kept odd); kept overflow -> ovf latch.
 * exp_r = ea - eb + 150 - s (16-bit signed; packr resolves inf/flush).
 * Declared deltas: denormal flush (unpair); inf/inf, 0/0 -> canonical qNaN;
 * x/0, inf/0 -> inf(sign_a^sign_b); inf/x -> inf(sign_a^sign_b);
 * x/inf, 0/x -> zero(sign_a^sign_b); nan operand -> quieted nan (a
 * preferred).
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

        .global __divsf3
__divsf3:
        jsr __fp_unpair
        lda #0
        sta __fp_scratch+ROUND_F           /* AFTER unpair: entry A = a0 must survive */
        /* ---- specials ---- */
        lda __fp_scratch+EXP_A
        cmp #255
        bne d_chk_bz
        lda __fp_scratch+MANT_A
        ora __fp_scratch+MANT_A+1
        ora __fp_scratch+MANT_A+2
        beq d_ainf
        jmp d_nana
d_chk_bz:
        lda __fp_scratch+EXP_B
        cmp #255
        bne d_fin
        lda __fp_scratch+MANT_B
        ora __fp_scratch+MANT_B+1
        ora __fp_scratch+MANT_B+2
        beq d_binf
        jmp d_nanb
d_ainf:
        lda __fp_scratch+EXP_B
        bne d_ainf_z
        lda __fp_scratch+SIGN_A     /* inf / 0 -> inf(sa^sb) */
        eor __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        jmp d_seti
d_ainf_z:
        cmp #255
        bne d_ainf_i
        jmp d_qnan                  /* inf / inf -> qNaN */
d_ainf_i:
        lda __fp_scratch+SIGN_A     /* inf / x -> inf(sa^sb) */
        eor __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        jmp d_seti
d_binf:
        lda __fp_scratch+SIGN_A     /* x / inf -> zero(sign_a^sign_b) */
        eor __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        jmp d_setz
d_fin:
        lda __fp_scratch+EXP_A
        beq d_azero
        lda __fp_scratch+EXP_B
        beq d_fin_z
        jmp d_norm
d_fin_z:
        lda __fp_scratch+SIGN_A     /* x / 0 -> inf(sign_a^sign_b) */
        eor __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        jmp d_seti
d_azero:
        lda __fp_scratch+EXP_B
        beq d_qnan                  /* 0 / 0 -> qNaN */
        lda __fp_scratch+SIGN_A     /* 0 / x -> zero(sign_a^sign_b) */
        eor __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        jmp d_setz
d_seti:
        lda #255
        sta __fp_scratch+EXP_R
        lda #0
        sta __fp_scratch+EXP_R+1
        jsr __fp_packr              /* -> packr_inf */
        rts
d_setz:
        lda #0
        sta __fp_scratch+EXP_R
        sta __fp_scratch+EXP_R+1
        jsr __fp_packr              /* -> packr_zero */
        rts
d_nana:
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
d_nanb:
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
d_qnan:
        lda #0
        sta __fp_scratch+SIGN_R
        lda #0
        sta __fp_scratch+MANT_R+3
        sta __fp_scratch+MANT_R+4
        lda #$40
        sta __fp_scratch+MANT_R+5
        jsr __fp_outnan
        rts

d_norm:
        lda __fp_scratch+SIGN_A
        eor __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        jsr __fp_mcmp24             /* 6502: C=0 iff M_a < M_b; C=1 iff >= */
        bcs d_s23
        lda #24
        jmp d_sets
d_s23:
        lda #23
d_sets:
        sta __fp_scratch+SHIFT_N
        /* exp_r = ea - eb + 127 - (s == 24), 16-bit signed */
        sec
        lda __fp_scratch+EXP_A
        sbc __fp_scratch+EXP_B
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_A+1
        sbc __fp_scratch+EXP_B+1
        sta __fp_scratch+EXP_R+1
        clc
        lda __fp_scratch+EXP_R
        adc #127
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_R+1
        adc #0
        sta __fp_scratch+EXP_R+1
        lda __fp_scratch+SHIFT_N
        cmp #24
        bne d_edone
        sec                         /* s == 24: exp_r -= 1 (16-bit) */
        lda __fp_scratch+EXP_R
        sbc #1
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_R+1
        sbc #0
        sta __fp_scratch+EXP_R+1
d_edone:
        jsr __fp_divcore            /* kept -> MANT_A[3..5], g/sticky -> ROUND_F */
        /* RNE on kept = MANT_A[3..5]: up iff g && (sticky || kept odd) */
        lda __fp_scratch+ROUND_F
        bpl d_copy                  /* g = 0: truncate */
        lda __fp_scratch+ROUND_F
        and #$40
        bne d_up
        lda __fp_scratch+MANT_A+3
        and #1
        beq d_copy                  /* tie, kept even */
d_up:
        inc __fp_scratch+MANT_A+3
        bne d_copy
        inc __fp_scratch+MANT_A+4
        bne d_copy
        inc __fp_scratch+MANT_A+5
        bne d_copy
        /* kept overflowed: 2^24 -> kept = 2^23 + ovf latch */
        lda #0
        sta __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_A+4
        lda #$80
        sta __fp_scratch+MANT_A+5
        lda __fp_scratch+ROUND_F
        ora #$20
        sta __fp_scratch+ROUND_F
d_copy:
        lda __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_R+3
        lda __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_R+4
        lda __fp_scratch+MANT_A+5
        sta __fp_scratch+MANT_R+5
        jsr __fp_packr
        rts