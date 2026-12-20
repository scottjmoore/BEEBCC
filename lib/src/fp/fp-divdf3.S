/* BeebCC FP §13.1 P2 — __divdf3 (libfp.a member fp-divdf3).
 * __fp_divcored restoring division (exact g/sticky in GL/ST — NO window
 * g/sticky extraction: divcored's are exact), then acc (W0..W6, top bit
 * 52) nibble-shuffled into the 14-digit window (Q = acc << 52, bit104 =
 * acc bit52), er = EA - EB + 1075 - s, shared __fp_drnd + __fp_dpackr.
 * s = 52 when M_a >= M_b else 53 (top-down byte compare, Y bpl guard);
 * N = 53 + s -> TMP2 (divcored input). KC=+21 holds s across divcored
 * (divcored clears only +39..+45 / W0..W6). Specials mirror model_ddiv
 * order: NaN a, NaN b, inf a (inf b -> QNAN, else +-inf sa^sb), inf b ->
 * signed zero, 0/0 -> QNAN, x/0 -> +-inf, 0/x -> signed zero. Declared
 * deltas: denormal input flush, subnormal result flush, inf/inf + 0/0 ->
 * canonical qNaN. NMOS 6502 only; D never set; Y never a slot; rc pool
 * never scratch. Shuffle order: W13/W7..W12/W6 read acc before W0..W5
 * zeroed (W6 aliases acc6 — snapshot order proven in comments).
 */
        .set SIGN_A,  0
        .set EXP_A,   1
        .set MANT_A,  3
        .set SIGN_B,  11
        .set EXP_B,   12
        .set MANT_B,  14
        .set KC,      21
        .set SIGN_R,  22
        .set EXP_R,   23
        .set W0,      25
        .set GL,      46
        .set ST,      47
        .set TMP2,    36                    /* divcored N input */

        .global __divdf3
__divdf3:
        jsr __fp_dunpair
        lda #0
        sta __fp_scratch+GL
        sta __fp_scratch+ST                 /* divcored requires pre-zeroed */
        lda __fp_scratch+SIGN_A
        eor __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        /* ---- a special (exp 2047)? ---- */
        ldx __fp_scratch+EXP_A+1
        lda __fp_scratch+EXP_A
        jsr __fp_dexp2047
        bcc dL1
        jmp d_sp_a
dL1:
        /* ---- b special (exp 2047)? ---- */
        ldx __fp_scratch+EXP_B+1
        lda __fp_scratch+EXP_B
        jsr __fp_dexp2047
        bcc dL2
        jmp d_sp_b
dL2:
        /* ---- a zero? ---- */
        lda __fp_scratch+EXP_A+1
        bne d_chkb
        lda __fp_scratch+EXP_A
        bne d_chkb
        /* a == 0: b zero -> QNAN (0/0); else signed zero */
        lda __fp_scratch+EXP_B+1
        bne d_zero
        lda __fp_scratch+EXP_B
        bne d_zero
        jmp d_qnan
d_zero:
        lda #0
        sta __fp_scratch+EXP_R
        sta __fp_scratch+EXP_R+1
        jsr __fp_dpackr
        rts
d_chkb:
        /* ---- b zero (a finite nonzero)? -> +-inf ---- */
        lda __fp_scratch+EXP_B+1
        bne d_main
        lda __fp_scratch+EXP_B
        bne d_main
        jmp d_inf_r
d_main:
        /* s = 52 (M_a >= M_b) / 53; top-down compare, CMP C=1 iff >= */
        ldy #6
d_cmp:
        lda __fp_scratch+MANT_A,Y
        cmp __fp_scratch+MANT_B,Y
        bcc d_lt
        bne d_ge
        dey
        bpl d_cmp
d_ge:
        lda #52
        jmp d_sv
d_lt:
        lda #53
d_sv:
        sta __fp_scratch+KC
        clc
        adc #53
        sta __fp_scratch+TMP2               /* N = 53 + s */
        jsr __fp_divcored                   /* W0..W6 = acc; GL/ST exact */
        /* ---- ER = EA - EB + 1075 - KC(s) ---- */
        sec
        lda __fp_scratch+EXP_A
        sbc __fp_scratch+EXP_B
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_A+1
        sbc __fp_scratch+EXP_B+1
        sta __fp_scratch+EXP_R+1
        clc
        lda __fp_scratch+EXP_R
        adc #$33
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_R+1
        adc #$04
        sta __fp_scratch+EXP_R+1
        sec
        lda __fp_scratch+EXP_R
        sbc __fp_scratch+KC
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_R+1
        sbc #0
        sta __fp_scratch+EXP_R+1
        /* ---- shuffle acc (W0..W6) -> window (Q = acc << 52) ----
         * order: W13 (reads acc6=W6) and W7..W12 (read all acc) BEFORE
         * W6 write and W0..W5 zeroing. KC free (s consumed). */
        lda __fp_scratch+W0+6
        lsr
        lsr
        lsr
        lsr
        and #$0F
        sta __fp_scratch+W0+13              /* W13 = acc6 >> 4 (= bit104) */
        ldy #0
d_sh:
        lda __fp_scratch+W0,Y
        and #$F0
        lsr
        lsr
        lsr
        lsr
        sta __fp_scratch+KC                 /* lo = acc_i >> 4 */
        lda __fp_scratch+W0+1,Y
        and #$0F
        asl
        asl
        asl
        asl
        ora __fp_scratch+KC
        sta __fp_scratch+W0+7,Y             /* W7..W12 = shuffle(acc) */
        iny
        cpy #6
        bne d_sh
        lda __fp_scratch+W0
        and #$0F
        asl
        asl
        asl
        asl
        sta __fp_scratch+W0+6               /* W6 = (acc0 & $0F) << 4 */
        lda #0
        sta __fp_scratch+W0
        sta __fp_scratch+W0+1
        sta __fp_scratch+W0+2
        sta __fp_scratch+W0+3
        sta __fp_scratch+W0+4
        sta __fp_scratch+W0+5
        jsr __fp_drnd                       /* GL/ST from divcored */
        jsr __fp_dpackr
        rts
/* ---- specials ---- */
d_sp_a:
        /* a exp == 2047: nan -> quiet(a); inf: b inf -> QNAN, else +-inf */
        lda __fp_scratch+MANT_A
        ora __fp_scratch+MANT_A+1
        ora __fp_scratch+MANT_A+2
        ora __fp_scratch+MANT_A+3
        ora __fp_scratch+MANT_A+4
        ora __fp_scratch+MANT_A+5
        ora __fp_scratch+MANT_A+6
        bne d_sp_an
        ldx __fp_scratch+EXP_B+1
        lda __fp_scratch+EXP_B
        jsr __fp_dexp2047
        bcs dL8
        jmp d_inf_r                         /* inf/x (x finite|zero): +-inf */
dL8:
        jmp d_qnan                          /* inf/inf: qNaN */
d_sp_an:
        lda __fp_scratch+MANT_A+6
        and #$0F
        ora #$F8
        sta __rc6
        lda __fp_scratch+SIGN_A
        ora #$7F
        sta __rc7
        lda __fp_scratch+MANT_A+5
        sta __rc5
        lda __fp_scratch+MANT_A+4
        sta __rc4
        lda __fp_scratch+MANT_A+3
        sta __rc3
        lda __fp_scratch+MANT_A+2
        sta __rc2
        lda __fp_scratch+MANT_A+1
        tax
        lda __fp_scratch+MANT_A
        rts
d_sp_b:
        /* b exp == 2047 (a finite): nan -> quiet(b); inf -> signed zero */
        lda __fp_scratch+MANT_B
        ora __fp_scratch+MANT_B+1
        ora __fp_scratch+MANT_B+2
        ora __fp_scratch+MANT_B+3
        ora __fp_scratch+MANT_B+4
        ora __fp_scratch+MANT_B+5
        ora __fp_scratch+MANT_B+6
        bne d_sp_bn
        lda #0
        sta __fp_scratch+EXP_R
        sta __fp_scratch+EXP_R+1
        jsr __fp_dpackr                     /* x/inf -> signed zero */
        rts
d_sp_bn:
        lda __fp_scratch+MANT_B+6
        and #$0F
        ora #$F8
        sta __rc6
        lda __fp_scratch+SIGN_B
        ora #$7F
        sta __rc7
        lda __fp_scratch+MANT_B+5
        sta __rc5
        lda __fp_scratch+MANT_B+4
        sta __rc4
        lda __fp_scratch+MANT_B+3
        sta __rc3
        lda __fp_scratch+MANT_B+2
        sta __rc2
        lda __fp_scratch+MANT_B+1
        tax
        lda __fp_scratch+MANT_B
        rts
d_inf_r:
        /* +-inf: rc7 = SIGN_R | $7F, rc6 = $F0 */
        lda __fp_scratch+SIGN_R
        ora #$7F
        sta __rc7
        lda #$F0
        sta __rc6
        lda #0
        tax
        sta __rc5
        sta __rc4
        sta __rc3
        sta __rc2
        rts
d_qnan:
        /* canonical qNaN $7FF8000000000000 */
        lda #$7F
        sta __rc7
        lda #$F8
        sta __rc6
        lda #0
        tax
        sta __rc5
        sta __rc4
        sta __rc3
        sta __rc2
        rts
