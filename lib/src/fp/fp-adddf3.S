/* BeebCC FP §13.1 P2 — __adddf3 (libfp.a member fp-adddf3; __subdf3 rides
 * via its sign-flip tail-jmp member). EXACT RNE ties-to-even: 14-digit
 * window V = M_L<<d +- M_S (d = EXP_B - EXP_A capped at 51; capped small
 * operand L = M_S >> (d-51) with lost-bits sticky OR-ed — exact in all
 * cases incl. the M_L+q carry case, because g/sticky are read from the
 * WINDOW bits after __fp_dtopn, never approximated from operand bits).
 * top-bit normalization (__fp_dtopn), exact-residual RNE (__fp_drnd).
 * Declared deltas (PLAN :481-484): denormal flush-to-zero (in __fp_dunpair),
 * inf-inf -> canonical qNaN, subnormal result -> signed zero.
 * Role normalization: mant_a = SMALLER exponent, mant_b = LARGER (swap when
 * ea >= eb), so E = EXP_B, d = EXP_B - EXP_A >= 0, at most one capped.
 * ABI: a = A/X/__rc2..__rc7, b = __rc8..__rc15, ret = A/X/__rc2..__rc7.
 */
        .set SIGN_A,  0
        .set EXP_A,   1
        .set MANT_A,  3
        .set DAL,     10
        .set SIGN_B,  11
        .set EXP_B,   12
        .set MANT_B,  14
        .set KC,      21
        .set SIGN_R,  22
        .set EXP_R,   23
        .set W0,      25
        .set GL,      46
        .set ST,      47

        .global __adddf3
__adddf3:
        jsr __fp_dunpair
        lda #0
        sta __fp_scratch+GL
        sta __fp_scratch+ST                 /* AFTER unpair: a0 consumed there */
        /* ---- a special (exp 2047)? ---- */
        ldx __fp_scratch+EXP_A+1
        lda __fp_scratch+EXP_A
        jsr __fp_dexp2047
        bcc aL1
        jmp a_sp_a
aL1:
        /* ---- b special (exp 2047)? ---- */
        ldx __fp_scratch+EXP_B+1
        lda __fp_scratch+EXP_B
        jsr __fp_dexp2047
        bcc aL2
        jmp a_sp_b
aL2:
        /* ---- both finite-or-zero: a zero? ---- */
        lda __fp_scratch+EXP_A+1
        bne a_chk_bz
        lda __fp_scratch+EXP_A
        bne a_chk_bz
        /* a == 0: b zero? */
        lda __fp_scratch+EXP_B+1
        bne a_resb
        lda __fp_scratch+EXP_B
        bne a_resb
        /* both zero: sign = sa & sb (+0/+0=+0, -0/-0=-0, mixed=+0) */
        lda __fp_scratch+SIGN_A
        and __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        lda #0
        sta __fp_scratch+EXP_R
        sta __fp_scratch+EXP_R+1
        jsr __fp_dpackr                     /* -> packr_zero */
        rts
a_resb:
        /* result = b (a is zero): copy b into topn format */
        lda __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        lda __fp_scratch+EXP_B
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_B+1
        sta __fp_scratch+EXP_R+1
        lda __fp_scratch+MANT_B
        sta __fp_scratch+W0
        lda __fp_scratch+MANT_B+1
        sta __fp_scratch+W0+1
        lda __fp_scratch+MANT_B+2
        sta __fp_scratch+W0+2
        lda __fp_scratch+MANT_B+3
        sta __fp_scratch+W0+3
        lda __fp_scratch+MANT_B+4
        sta __fp_scratch+W0+4
        lda __fp_scratch+MANT_B+5
        sta __fp_scratch+W0+5
        lda __fp_scratch+MANT_B+6
        sta __fp_scratch+W0+6
        lda #0
        sta __fp_scratch+W0+7
        sta __fp_scratch+W0+8
        sta __fp_scratch+W0+9
        sta __fp_scratch+W0+10
        sta __fp_scratch+W0+11
        sta __fp_scratch+W0+12
        sta __fp_scratch+W0+13
        jsr __fp_dtopn                      /* 52 shifts: bit52 -> bit104 */
        jsr __fp_dpackr
        rts
a_chk_bz:
        /* a finite nonzero: b zero? */
        lda __fp_scratch+EXP_B+1
        beq aL3
        jmp a_norm
aL3:
        lda __fp_scratch+EXP_B
        beq aL4
        jmp a_norm
aL4:
        /* result = a (b is zero) */
        lda __fp_scratch+SIGN_A
        sta __fp_scratch+SIGN_R
        lda __fp_scratch+EXP_A
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_A+1
        sta __fp_scratch+EXP_R+1
        lda __fp_scratch+MANT_A
        sta __fp_scratch+W0
        lda __fp_scratch+MANT_A+1
        sta __fp_scratch+W0+1
        lda __fp_scratch+MANT_A+2
        sta __fp_scratch+W0+2
        lda __fp_scratch+MANT_A+3
        sta __fp_scratch+W0+3
        lda __fp_scratch+MANT_A+4
        sta __fp_scratch+W0+4
        lda __fp_scratch+MANT_A+5
        sta __fp_scratch+W0+5
        lda __fp_scratch+MANT_A+6
        sta __fp_scratch+W0+6
        lda #0
        sta __fp_scratch+W0+7
        sta __fp_scratch+W0+8
        sta __fp_scratch+W0+9
        sta __fp_scratch+W0+10
        sta __fp_scratch+W0+11
        sta __fp_scratch+W0+12
        sta __fp_scratch+W0+13
        jsr __fp_dtopn
        jsr __fp_dpackr
        rts
a_sp_a:
        lda __fp_scratch+MANT_A
        ora __fp_scratch+MANT_A+1
        ora __fp_scratch+MANT_A+2
        ora __fp_scratch+MANT_A+3
        ora __fp_scratch+MANT_A+4
        ora __fp_scratch+MANT_A+5
        ora __fp_scratch+MANT_A+6
        beq a_ainf
        jmp a_nana
a_sp_b:
        lda __fp_scratch+MANT_B
        ora __fp_scratch+MANT_B+1
        ora __fp_scratch+MANT_B+2
        ora __fp_scratch+MANT_B+3
        ora __fp_scratch+MANT_B+4
        ora __fp_scratch+MANT_B+5
        ora __fp_scratch+MANT_B+6
        beq a_infb
        jmp a_nanb
a_ainf:
        /* inf_a + b: b special (2047)? */
        ldx __fp_scratch+EXP_B+1
        lda __fp_scratch+EXP_B
        jsr __fp_dexp2047
        bcc a_infa                          /* b finite/zero -> inf(sign_a) */
        lda __fp_scratch+SIGN_A
        eor __fp_scratch+SIGN_B
        beq aL5                             /* same sign: inf(sign_a) */
        jmp a_qnan                          /* inf-inf form -> canonical qNaN */
aL5:
a_infa:
        lda __fp_scratch+SIGN_A
        sta __fp_scratch+SIGN_R
        lda #$FF
        sta __fp_scratch+EXP_R
        lda #7
        sta __fp_scratch+EXP_R+1
        jsr __fp_dpackr                     /* -> packr_inf */
        rts
a_infb:
        lda __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        lda #$FF
        sta __fp_scratch+EXP_R
        lda #7
        sta __fp_scratch+EXP_R+1
        jsr __fp_dpackr
        rts
a_nana:
        lda __fp_scratch+SIGN_A
        sta __fp_scratch+SIGN_R
        lda __fp_scratch+MANT_A
        sta __fp_scratch+W0
        lda __fp_scratch+MANT_A+1
        sta __fp_scratch+W0+1
        lda __fp_scratch+MANT_A+2
        sta __fp_scratch+W0+2
        lda __fp_scratch+MANT_A+3
        sta __fp_scratch+W0+3
        lda __fp_scratch+MANT_A+4
        sta __fp_scratch+W0+4
        lda __fp_scratch+MANT_A+5
        sta __fp_scratch+W0+5
        lda __fp_scratch+MANT_A+6
        ora #$08                            /* quiet bit (bit51) */
        sta __fp_scratch+W0+6
        jsr __fp_doutnan
        rts
a_nanb:
        lda __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        lda __fp_scratch+MANT_B
        sta __fp_scratch+W0
        lda __fp_scratch+MANT_B+1
        sta __fp_scratch+W0+1
        lda __fp_scratch+MANT_B+2
        sta __fp_scratch+W0+2
        lda __fp_scratch+MANT_B+3
        sta __fp_scratch+W0+3
        lda __fp_scratch+MANT_B+4
        sta __fp_scratch+W0+4
        lda __fp_scratch+MANT_B+5
        sta __fp_scratch+W0+5
        lda __fp_scratch+MANT_B+6
        ora #$08
        sta __fp_scratch+W0+6
        jsr __fp_doutnan
        rts
a_qnan:
        lda #0
        sta __fp_scratch+SIGN_R
        lda #0
        sta __fp_scratch+W0
        sta __fp_scratch+W0+1
        sta __fp_scratch+W0+2
        sta __fp_scratch+W0+3
        sta __fp_scratch+W0+4
        sta __fp_scratch+W0+5
        lda #$08                            /* quiet bit (bit51 = W6 bit3) */
        sta __fp_scratch+W0+6
        jsr __fp_doutnan
        rts

a_norm:
        /* role normalization: ea >= eb -> swap a<->b fields (sign/exp/mant)
         * so mant_a = smaller exponent, mant_b = larger.
         * 6502 CMP: C=1 iff A >= operand (no borrow) -> bcs swaps. */
        lda __fp_scratch+EXP_A+1
        cmp __fp_scratch+EXP_B+1
        bne a_ro_hi
        lda __fp_scratch+EXP_A
        cmp __fp_scratch+EXP_B
        bcs a_swap
        jmp a_align
a_ro_hi:
        bcc a_align                         /* EA < EB: no swap (hi differs) */
        /* fall through: EA > EB -> swap */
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
        lda __fp_scratch+MANT_A+6
        ldx __fp_scratch+MANT_B+6
        sta __fp_scratch+MANT_B+6
        stx __fp_scratch+MANT_A+6
a_align:
        /* d = EXP_B - EXP_A (16-bit); cap d at 51 (k = d - 51, saturate
         * 255: >= 53 shifts exhausts M_S, extra shifts emit 0 -> no sticky
         * contribution). L = M_A >> k with lost-bits sticky -> ST. */
        sec                                 /* SBC: C=1 -> no extra borrow */
        lda __fp_scratch+EXP_B
        sbc __fp_scratch+EXP_A
        sta __fp_scratch+KC                 /* d lo */
        lda __fp_scratch+EXP_B+1
        sbc __fp_scratch+EXP_A+1
        tax                                 /* d hi */
        bne a_cap                           /* d >= 256 > 51 (Z from SBC) */
        lda __fp_scratch+KC                 /* d hi == 0: test d LO */
        cmp #52
        bcs a_cap
        sta __fp_scratch+DAL                /* uncapped: d <= 51 */
        jmp a_wbuild
a_cap:
        lda #51
        sta __fp_scratch+DAL
        sec
        lda __fp_scratch+KC
        sbc #51
        sta __fp_scratch+KC                 /* k lo (>= 1; no borrow: d >= 52) */
        cpx #0                              /* test d_hi WITHOUT clobbering A */
        beq a_capk
        lda #255                            /* d hi != 0: saturate */
a_capk:
        sta __fp_scratch+KC
        /* L = M_A >> KC; lost bits OR into ST (per-iteration CLC: the
         * digit0-exit CF must not circulate back into ror digit6) */
        lda __fp_scratch+KC
        beq a_wbuild                        /* CNT=0 guard (unreachable: k>=1) */
a_cl:
        clc
        ror __fp_scratch+MANT_A+6
        ror __fp_scratch+MANT_A+5
        ror __fp_scratch+MANT_A+4
        ror __fp_scratch+MANT_A+3
        ror __fp_scratch+MANT_A+2
        ror __fp_scratch+MANT_A+1
        ror __fp_scratch+MANT_A
        bcc a_cln
        lda __fp_scratch+ST
        ora #1
        sta __fp_scratch+ST
a_cln:
        dec __fp_scratch+KC
        bne a_cl
        /* fall through */

a_wbuild:
        /* W[0..6] = M_L (MANT_B); W[7..13] = 0; signs differ -> subtract */
        lda __fp_scratch+MANT_B
        sta __fp_scratch+W0
        lda __fp_scratch+MANT_B+1
        sta __fp_scratch+W0+1
        lda __fp_scratch+MANT_B+2
        sta __fp_scratch+W0+2
        lda __fp_scratch+MANT_B+3
        sta __fp_scratch+W0+3
        lda __fp_scratch+MANT_B+4
        sta __fp_scratch+W0+4
        lda __fp_scratch+MANT_B+5
        sta __fp_scratch+W0+5
        lda __fp_scratch+MANT_B+6
        sta __fp_scratch+W0+6
        lda #0
        sta __fp_scratch+W0+7
        sta __fp_scratch+W0+8
        sta __fp_scratch+W0+9
        sta __fp_scratch+W0+10
        sta __fp_scratch+W0+11
        sta __fp_scratch+W0+12
        sta __fp_scratch+W0+13
        lda __fp_scratch+SIGN_A
        eor __fp_scratch+SIGN_B
        beq aL6
        jmp a_sub
aL6:
        /* ---- add: sign_r = common sign; W = M_L<<d + M_S ---- */
        lda __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        lda __fp_scratch+DAL
        beq a_wadd                          /* d == 0: no shift (CNT=0 guard) */
        ldy __fp_scratch+DAL
a_wsh:
        clc
        asl __fp_scratch+W0
        rol __fp_scratch+W0+1
        rol __fp_scratch+W0+2
        rol __fp_scratch+W0+3
        rol __fp_scratch+W0+4
        rol __fp_scratch+W0+5
        rol __fp_scratch+W0+6
        rol __fp_scratch+W0+7
        rol __fp_scratch+W0+8
        rol __fp_scratch+W0+9
        rol __fp_scratch+W0+10
        rol __fp_scratch+W0+11
        rol __fp_scratch+W0+12
        rol __fp_scratch+W0+13
        dey
        bne a_wsh
a_wadd:
        clc
        lda __fp_scratch+W0
        adc __fp_scratch+MANT_A
        sta __fp_scratch+W0
        lda __fp_scratch+W0+1
        adc __fp_scratch+MANT_A+1
        sta __fp_scratch+W0+1
        lda __fp_scratch+W0+2
        adc __fp_scratch+MANT_A+2
        sta __fp_scratch+W0+2
        lda __fp_scratch+W0+3
        adc __fp_scratch+MANT_A+3
        sta __fp_scratch+W0+3
        lda __fp_scratch+W0+4
        adc __fp_scratch+MANT_A+4
        sta __fp_scratch+W0+4
        lda __fp_scratch+W0+5
        adc __fp_scratch+MANT_A+5
        sta __fp_scratch+W0+5
        lda __fp_scratch+W0+6
        adc __fp_scratch+MANT_A+6
        sta __fp_scratch+W0+6
        /* carry propagation W7..W13 (window is 14 bytes; carry out of W13
         * impossible: M_L<<51 + M_S < 2^104). C=0 -> done (far-branch
         * inversion: bcs next / jmp a_wsum). */
        lda __fp_scratch+W0+7
        adc #0
        sta __fp_scratch+W0+7
        bcs aLWa
        jmp a_wsum
aLWa:
        lda __fp_scratch+W0+8
        adc #0
        sta __fp_scratch+W0+8
        bcs aLWb
        jmp a_wsum
aLWb:
        lda __fp_scratch+W0+9
        adc #0
        sta __fp_scratch+W0+9
        bcs aLWc
        jmp a_wsum
aLWc:
        lda __fp_scratch+W0+10
        adc #0
        sta __fp_scratch+W0+10
        bcs aLWd
        jmp a_wsum
aLWd:
        lda __fp_scratch+W0+11
        adc #0
        sta __fp_scratch+W0+11
        bcs aLWe
        jmp a_wsum
aLWe:
        lda __fp_scratch+W0+12
        adc #0
        sta __fp_scratch+W0+12
        bcs aLWf
        jmp a_wsum
aLWf:
        lda __fp_scratch+W0+13
        adc #0
        sta __fp_scratch+W0+13
        jmp a_wsum
        /* ---- subtract: order by magnitude ---- */
a_sub:
        lda __fp_scratch+DAL
        beq aL8
        jmp a_sub_ns                        /* d >= 1: M_L<<d >= 2^53 > M_S */
aL8:
        /* d == 0: compare M_S (MANT_A) vs M_L (MANT_B), top-down */
        lda __fp_scratch+MANT_B+6
        cmp __fp_scratch+MANT_A+6
        bne a_sub_ord
        lda __fp_scratch+MANT_B+5
        cmp __fp_scratch+MANT_A+5
        bne a_sub_ord
        lda __fp_scratch+MANT_B+4
        cmp __fp_scratch+MANT_A+4
        bne a_sub_ord
        lda __fp_scratch+MANT_B+3
        cmp __fp_scratch+MANT_A+3
        bne a_sub_ord
        lda __fp_scratch+MANT_B+2
        cmp __fp_scratch+MANT_A+2
        bne a_sub_ord
        lda __fp_scratch+MANT_B+1
        cmp __fp_scratch+MANT_A+1
        bne a_sub_ord
        lda __fp_scratch+MANT_B
        cmp __fp_scratch+MANT_A
a_sub_ord:
        bcc aL7
        jmp a_sub_ns                        /* M_L >= M_S: noswap */
aL7:
        /* swap: V = M_S - M_L, sign_r = SIGN_A (larger magnitude) */
        lda __fp_scratch+MANT_A
        sta __fp_scratch+W0
        lda __fp_scratch+MANT_A+1
        sta __fp_scratch+W0+1
        lda __fp_scratch+MANT_A+2
        sta __fp_scratch+W0+2
        lda __fp_scratch+MANT_A+3
        sta __fp_scratch+W0+3
        lda __fp_scratch+MANT_A+4
        sta __fp_scratch+W0+4
        lda __fp_scratch+MANT_A+5
        sta __fp_scratch+W0+5
        lda __fp_scratch+MANT_A+6
        sta __fp_scratch+W0+6
        lda __fp_scratch+SIGN_A
        sta __fp_scratch+SIGN_R
        sec
        lda __fp_scratch+W0
        sbc __fp_scratch+MANT_B
        sta __fp_scratch+W0
        lda __fp_scratch+W0+1
        sbc __fp_scratch+MANT_B+1
        sta __fp_scratch+W0+1
        lda __fp_scratch+W0+2
        sbc __fp_scratch+MANT_B+2
        sta __fp_scratch+W0+2
        lda __fp_scratch+W0+3
        sbc __fp_scratch+MANT_B+3
        sta __fp_scratch+W0+3
        lda __fp_scratch+W0+4
        sbc __fp_scratch+MANT_B+4
        sta __fp_scratch+W0+4
        lda __fp_scratch+W0+5
        sbc __fp_scratch+MANT_B+5
        sta __fp_scratch+W0+5
        lda __fp_scratch+W0+6
        sbc __fp_scratch+MANT_B+6
        sta __fp_scratch+W0+6
        /* borrow propagation W7..W13 (C=1 -> no borrow -> done; far-branch
         * inversion: bcs next / jmp a_wsum) */
        lda __fp_scratch+W0+7
        sbc #0
        sta __fp_scratch+W0+7
        bcc aL7a
        jmp a_wsum
aL7a:
        lda __fp_scratch+W0+8
        sbc #0
        sta __fp_scratch+W0+8
        bcc aL7b
        jmp a_wsum
aL7b:
        lda __fp_scratch+W0+9
        sbc #0
        sta __fp_scratch+W0+9
        bcc aL7c
        jmp a_wsum
aL7c:
        lda __fp_scratch+W0+10
        sbc #0
        sta __fp_scratch+W0+10
        bcc aL7d
        jmp a_wsum
aL7d:
        lda __fp_scratch+W0+11
        sbc #0
        sta __fp_scratch+W0+11
        bcc aL7e
        jmp a_wsum
aL7e:
        lda __fp_scratch+W0+12
        sbc #0
        sta __fp_scratch+W0+12
        bcc aL7f
        jmp a_wsum
aL7f:
        lda __fp_scratch+W0+13
        sbc #0
        sta __fp_scratch+W0+13
        jmp a_wsum
a_sub_ns:
        /* noswap: M_L<<d >= M_S -> larger magnitude = B operand */
        lda __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        /* W (= M_L in W[0..6]) <<= d, then -= M_S (no final borrow) */
        lda __fp_scratch+DAL
        beq a_sub_nosh
        ldy __fp_scratch+DAL
a_subsh:
        clc
        asl __fp_scratch+W0
        rol __fp_scratch+W0+1
        rol __fp_scratch+W0+2
        rol __fp_scratch+W0+3
        rol __fp_scratch+W0+4
        rol __fp_scratch+W0+5
        rol __fp_scratch+W0+6
        rol __fp_scratch+W0+7
        rol __fp_scratch+W0+8
        rol __fp_scratch+W0+9
        rol __fp_scratch+W0+10
        rol __fp_scratch+W0+11
        rol __fp_scratch+W0+12
        rol __fp_scratch+W0+13
        dey
        bne a_subsh
a_sub_nosh:
        sec
        lda __fp_scratch+W0
        sbc __fp_scratch+MANT_A
        sta __fp_scratch+W0
        lda __fp_scratch+W0+1
        sbc __fp_scratch+MANT_A+1
        sta __fp_scratch+W0+1
        lda __fp_scratch+W0+2
        sbc __fp_scratch+MANT_A+2
        sta __fp_scratch+W0+2
        lda __fp_scratch+W0+3
        sbc __fp_scratch+MANT_A+3
        sta __fp_scratch+W0+3
        lda __fp_scratch+W0+4
        sbc __fp_scratch+MANT_A+4
        sta __fp_scratch+W0+4
        lda __fp_scratch+W0+5
        sbc __fp_scratch+MANT_A+5
        sta __fp_scratch+W0+5
        lda __fp_scratch+W0+6
        sbc __fp_scratch+MANT_A+6
        sta __fp_scratch+W0+6
        /* borrow propagation W7..W13 (C=1 -> no borrow -> done) */
        lda __fp_scratch+W0+7
        sbc #0
        sta __fp_scratch+W0+7
        bcs a_wsum
        lda __fp_scratch+W0+8
        sbc #0
        sta __fp_scratch+W0+8
        bcs a_wsum
        lda __fp_scratch+W0+9
        sbc #0
        sta __fp_scratch+W0+9
        bcs a_wsum
        lda __fp_scratch+W0+10
        sbc #0
        sta __fp_scratch+W0+10
        bcs a_wsum
        lda __fp_scratch+W0+11
        sbc #0
        sta __fp_scratch+W0+11
        bcs a_wsum
        lda __fp_scratch+W0+12
        sbc #0
        sta __fp_scratch+W0+12
        bcs a_wsum
        lda __fp_scratch+W0+13
        sbc #0
        sta __fp_scratch+W0+13

a_wsum:
        /* W == 0 -> +0 (x + -x = +0 and x - x = +0 under RN) */
        lda __fp_scratch+W0
        ora __fp_scratch+W0+1
        ora __fp_scratch+W0+2
        ora __fp_scratch+W0+3
        ora __fp_scratch+W0+4
        ora __fp_scratch+W0+5
        ora __fp_scratch+W0+6
        ora __fp_scratch+W0+7
        ora __fp_scratch+W0+8
        ora __fp_scratch+W0+9
        ora __fp_scratch+W0+10
        ora __fp_scratch+W0+11
        ora __fp_scratch+W0+12
        ora __fp_scratch+W0+13
        bne a_nz
        lda #0
        sta __fp_scratch+SIGN_R
        sta __fp_scratch+EXP_R
        sta __fp_scratch+EXP_R+1
        jsr __fp_dpackr
        rts
a_nz:
        jsr __fp_dtopn                      /* DN = s; W < 2^105: bit105 dead */
        /* g = W6 bit3 (bit51); sticky = bits 50..0 (W0..W5 | W6&$07) */
        lda __fp_scratch+W0+6
        lsr
        lsr
        lsr
        and #1
        sta __fp_scratch+GL
        lda __fp_scratch+W0
        ora __fp_scratch+W0+1
        ora __fp_scratch+W0+2
        ora __fp_scratch+W0+3
        ora __fp_scratch+W0+4
        ora __fp_scratch+W0+5
        sta __fp_scratch+KC
        lda __fp_scratch+W0+6
        and #$07
        ora __fp_scratch+KC
        beq a_std                           /* window sticky = 0: keep any
                                             * cap-lost sticky already in ST */
        lda #1
        sta __fp_scratch+ST
a_std:
        jsr __fp_dexpR                      /* EXP_R = (E - d + 52) - s */
        jsr __fp_drnd                       /* exact RNE (GL/ST) */
        jsr __fp_dpackr
        rts