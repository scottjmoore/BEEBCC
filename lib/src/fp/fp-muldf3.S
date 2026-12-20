/* BeebCC FP §13.1 P2 — __muldf3 (libfp.a member fp-muldf3).
 * Exact 53x53 -> 106-bit schoolbook product via __fp_mul8d (7x7 byte
 * partial products accumulated into the 14-digit window W0..W13), bit105
 * pre-check (P >= 2^105: sticky |= lost bit0, ror-by-1, er bump — fp-drt
 * header "s = -1" case), then the shared window pipeline: __fp_dtopn
 * (no-op: bit104 provably set), g/sticky extraction, __fp_drnd (exact
 * RNE), __fp_dpackr. Specials mirror model_dmul order: NaN a, NaN b,
 * inf a (x0 -> QNAN), inf b (x0 -> QNAN), zero-or-zero -> signed zero
 * (SIGN_R = SIGN_A ^ SIGN_B), else finite product. Declared deltas:
 * denormal input flush (dunpair), subnormal result flush (dpackr),
 * inf x 0 -> canonical qNaN. NMOS 6502 only; D never set; Y never a
 * slot (mul8d-internal counter only); rc pool never scratch.
 * Scratch: MI=+41 row, MJ=+42 col, MBUMP=+43 pre-shift latch; mul8d
 * temps +39/+40 (product), +44/+45 (m1w), +46 (m2 — GL alias, idle in
 * loop; NOT TMP2 +36 = W11 window alias — measured corruption).
 * KC=+21 reused as sticky-OR temp.
 * Carry ripple bound (accumulation): slot k <= 12; hi-add carry-out <= 1;
 * ripple targets k+2..k+4: k=12 -> W14 unreachable (W13 <= $05 never
 * carries: only hi(6,6) <= $03 + <= 2 ripple-incs); k=11 -> W14
 * unreachable (W13 inc no carry); k <= 10 -> targets <= +39 (dead mul8d
 * product, recomputed next call). PROVEN dead, never executed.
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
        .set MI,      41
        .set MJ,      42
        .set MBUMP,   43
        .set DN,      41                    /* fp-drt alias — MI dead by dtopn */

        .global __muldf3
__muldf3:
        jsr __fp_dunpair
        lda #0
        sta __fp_scratch+GL
        sta __fp_scratch+ST                 /* AFTER unpair: a0 consumed there */
        /* SIGN_R = SIGN_A ^ SIGN_B (both $00/$80 pre-shifted) */
        lda __fp_scratch+SIGN_A
        eor __fp_scratch+SIGN_B
        sta __fp_scratch+SIGN_R
        /* ---- a special (exp 2047)? ---- */
        ldx __fp_scratch+EXP_A+1
        lda __fp_scratch+EXP_A
        jsr __fp_dexp2047
        bcc mL1
        jmp m_sp_a
mL1:
        /* ---- b special (exp 2047)? ---- */
        ldx __fp_scratch+EXP_B+1
        lda __fp_scratch+EXP_B
        jsr __fp_dexp2047
        bcc mL2
        jmp m_sp_b
mL2:
        /* ---- a zero? ---- */
        lda __fp_scratch+EXP_A+1
        bne m_chkb
        lda __fp_scratch+EXP_A
        bne m_main
        /* ---- b zero? ---- */
m_chkb:
        lda __fp_scratch+EXP_B+1
        bne m_main
        lda __fp_scratch+EXP_B
        bne m_main
        /* either zero (both finite): signed zero SIGN_R */
        lda #0
        sta __fp_scratch+EXP_R
        sta __fp_scratch+EXP_R+1
        jsr __fp_dpackr
        rts
m_main:
        /* W0..W13 = 0 */
        lda #0
        sta __fp_scratch+W0
        sta __fp_scratch+W0+1
        sta __fp_scratch+W0+2
        sta __fp_scratch+W0+3
        sta __fp_scratch+W0+4
        sta __fp_scratch+W0+5
        sta __fp_scratch+W0+6
        sta __fp_scratch+W0+7
        sta __fp_scratch+W0+8
        sta __fp_scratch+W0+9
        sta __fp_scratch+W0+10
        sta __fp_scratch+W0+11
        sta __fp_scratch+W0+12
        sta __fp_scratch+W0+13
        lda #0
        sta __fp_scratch+MBUMP
        sta __fp_scratch+MI
m_row:
        ldy __fp_scratch+MI
        lda __fp_scratch+MANT_A,Y
        beq m_next                          /* zero row: no contribution */
        lda #0
        sta __fp_scratch+MJ
m_col:
        ldy __fp_scratch+MJ
        lda __fp_scratch+MANT_B,Y
        sta __fp_scratch+GL                 /* m2 (+46: GL alias — idle in
                                             * loop; NOT TMP2 = W11 alias) */
        ldy __fp_scratch+MI
        lda __fp_scratch+MANT_A,Y           /* m1 */
        jsr __fp_mul8d                      /* +39/+40 = m1*m2 */
        ldy __fp_scratch+MI
        tya
        clc
        adc __fp_scratch+MJ
        tax                                 /* X = i+j */
        clc
        lda __fp_scratch+39
        adc __fp_scratch+W0,X
        sta __fp_scratch+W0,X
        lda __fp_scratch+40
        adc __fp_scratch+W0+1,X             /* hi add incl. lo carry */
        sta __fp_scratch+W0+1,X
        bcc m_norip
        inc __fp_scratch+W0+2,X
        bne m_norip
        inc __fp_scratch+W0+3,X
        bne m_norip
        inc __fp_scratch+W0+4,X             /* bound-proven dead (header) */
m_norip:
        inc __fp_scratch+MJ
        lda __fp_scratch+MJ
        cmp #7
        bne m_col
m_next:
        inc __fp_scratch+MI
        lda __fp_scratch+MI
        cmp #7
        bne m_row
        /* ---- bit105 pre-check (P >= 2^105) ---- */
        lda __fp_scratch+W0+13
        and #$02
        beq m_noovf
        /* sticky |= lost bit0; ror-by-1 (CLC per chain: shift in 0); bump */
        lda __fp_scratch+W0
        and #1
        beq m_nolost
        lda #1
        sta __fp_scratch+ST
m_nolost:
        clc
        ror __fp_scratch+W0+13
        ror __fp_scratch+W0+12
        ror __fp_scratch+W0+11
        ror __fp_scratch+W0+10
        ror __fp_scratch+W0+9
        ror __fp_scratch+W0+8
        ror __fp_scratch+W0+7
        ror __fp_scratch+W0+6
        ror __fp_scratch+W0+5
        ror __fp_scratch+W0+4
        ror __fp_scratch+W0+3
        ror __fp_scratch+W0+2
        ror __fp_scratch+W0+1
        ror __fp_scratch+W0
        lda #1
        sta __fp_scratch+MBUMP
        jmp m_dtopn
m_noovf:
        lda #0
        sta __fp_scratch+MBUMP
m_dtopn:
        jsr __fp_dtopn                      /* bit104 set: DN = 0 */
        /* g = W6 bit3 (bit51); sticky = bits 50..0 | lost-bit ST */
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
        beq m_std                           /* keep lost-bit sticky in ST */
        lda #1
        sta __fp_scratch+ST
m_std:
        /* ER = EA + EB - 1023 - DN (+ MBUMP) */
        clc
        lda __fp_scratch+EXP_A
        adc __fp_scratch+EXP_B
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_A+1
        adc __fp_scratch+EXP_B+1
        sta __fp_scratch+EXP_R+1
        sec
        lda __fp_scratch+EXP_R
        sbc #$FF
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_R+1
        sbc #$03
        sta __fp_scratch+EXP_R+1
        sec
        lda __fp_scratch+EXP_R
        sbc __fp_scratch+DN
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_R+1
        sbc #0
        sta __fp_scratch+EXP_R+1
        lda __fp_scratch+MBUMP
        beq m_er
        inc __fp_scratch+EXP_R
        bne m_er
        inc __fp_scratch+EXP_R+1
m_er:
        jsr __fp_drnd
        jsr __fp_dpackr
        rts
/* ---- specials ---- */
m_sp_a:
        /* a exp == 2047: nan (any mantissa byte != 0) -> quiet(a);
         * inf: b zero -> QNAN, else +-inf (SIGN_R) */
        lda __fp_scratch+MANT_A
        ora __fp_scratch+MANT_A+1
        ora __fp_scratch+MANT_A+2
        ora __fp_scratch+MANT_A+3
        ora __fp_scratch+MANT_A+4
        ora __fp_scratch+MANT_A+5
        ora __fp_scratch+MANT_A+6
        beq m_sp_ainf
        jmp m_sp_an
m_sp_ainf:
        lda __fp_scratch+EXP_B+1
        bne m_sp_ar
        lda __fp_scratch+EXP_B
        bne m_sp_ar
        /* inf x 0 -> canonical qNaN $7FF8000000000000 */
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
m_sp_ar:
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
m_sp_an:
        /* quiet(a): rc6 = $F8 | payload48..50, rc7 = SIGN_A | $7F */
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
m_sp_b:
        /* b exp == 2047 (a finite): nan b -> quiet(b); inf b -> +-inf */
        lda __fp_scratch+MANT_B
        ora __fp_scratch+MANT_B+1
        ora __fp_scratch+MANT_B+2
        ora __fp_scratch+MANT_B+3
        ora __fp_scratch+MANT_B+4
        ora __fp_scratch+MANT_B+5
        ora __fp_scratch+MANT_B+6
        bne m_sp_bn
        jmp m_sp_ar
m_sp_bn:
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
