/* BeebCC FP §13.1 P2 — shared double runtime helpers (libfp.a member
 * fp-drt). Sibling of fp-rt.S (P1 float; UNTOUCHED offsets +0..+36).
 *
 * Scratch resize 37 -> 48 B (ceiling; PLAN :441-442 "layout provisional
 * until Phase 1 measurement" + P2 brief): the double working set genuinely
 * exceeds the frozen 37 B tiling — divcore_d peak = dividend 53 + acc 53 +
 * rem 54 + M_b 53 = 213 bits = 27 digits > A+B+R = 24 digits, and the
 * unified 14-digit window needs +37/+38 contiguous with mant_r. Additive
 * only: float fields keep offsets +0..+36 (P1 regression-safe).
 *
 * Double field map (offsets from __fp_scratch):
 *   +0  sign_a        +1..+2  exp_a (u16, 11-bit)   +3..+9   mant_a digits 0..6
 *   +10 DAL (align shift d, add/sub)  +11 sign_b  +12..+13 exp_b
 *   +14..+20 mant_b digits 0..6   +21 KC (cap counter, add/sub)
 *   +22 sign_r  +23..+24 exp_r (u16)
 *   W = unified 14-digit window +25..+38:
 *       W0..W7 = +25..+32 (mant_r), W8..W13 = +33..+38 (SHIFT_N/ROUND_F/
 *       TMP1/TMP2 slots reused as window digits — dead as named fields
 *       during double arith; double code never uses those float names)
 *   +39..+45 divwork: divcore_d rem (7 digits) / mul8_d product lo+hi
 *       (+39/+40; m1w = +44/+45)
 *   +46 GL (g latch bit0, ovf latch bit5)   +47 ST (sticky latch bit0)
 *   +41 DN (dtopn counter; div: reused after divcored — rem dead by then)
 *
 * Rounding contract (P2): window W holds the EXACT fixed-point value V
 * (add/sub: V = M_L<<d +- M_S or capped M_L<<51 +- L; mul: V = M_a*M_b;
 * div: acc). __fp_dtopn left-shifts W until bit104 (no bits lost: rol
 * chain, W < 2^105 for add/sub via cap-51; mul checks bit105 FIRST —
 * ror-by-1 case s = -1). Members then extract g = W6 bit3 (bit51) and
 * sticky = (W0..W5 | W6&$07) != 0 (bits 50..0), OR-ing the capped lost-bits
 * sticky, latch into GL/ST, and call __fp_drnd (exact RNE ties-to-even) +
 * __fp_dpackr.
 *
 * Contract deltas inherited from P1 (declared, PLAN :481-484): denormal
 * input flush (dunpair), subnormal result flush (dpackr), inf-inf ->
 * canonical qNaN $7FF8000000000000, inf x 0 -> qNaN, 0/0 / inf/inf -> qNaN.
 * NMOS 6502 only; D never set; Y never a slot (internal counters only);
 * rc pool never scratch. Chain rules (P2-inheritance): per-iteration CLC
 * on every ror chain (carry circulation); CNT=0 guards on every dec/bne
 * loop; snapshot before destructive scans; negate = 0-mem-CF; entry
 * save-before-flag-load; CMP: C=1 iff A >= operand (bcs = ">=").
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
        .set DN,      41
        .set ROUND_F, 34
        .set TMP1,    35
        .set TMP2,    36
        .set GL,      46
        .set ST,      47
        .set divwork0, 39

/* ---------------------------------------------------------------------------
 * __fp_dunpair — unpack double a (A/X/__rc2..__rc7) and b (__rc8..__rc15).
 * exp = 11 bits ((b7 & $7F) << 4 | b6 >> 4); digit6 = (b6 & $0F) | $10
 * implicit when exp != 0; exp == 2047 (inf/NaN) -> RAW digit6 (no implicit
 * bit — specials test it); exp == 0 (zero OR denormal) -> FLUSH to signed
 * zero (all digits 0, declared delta). Clobbers A/X/TMP1/TMP2. Entry A = a0
 * survives via pha (save-before-flag-load).
 * ------------------------------------------------------------------------- */
        .global __fp_dunpair
__fp_dunpair:
        pha
        stx __fp_scratch+TMP2               /* save a1 */
        /* ---- operand a ---- */
        lda __rc7
        and #$80
        sta __fp_scratch+SIGN_A
        lda __rc7
        and #$0F
        asl
        asl
        asl
        asl                                 /* (rc7 & $0F) << 4 = e7..e4 */
        sta __fp_scratch+TMP1
        lda __rc6
        lsr
        lsr
        lsr
        lsr                                 /* rc6 >> 4 = e3..e0 */
        ora __fp_scratch+TMP1
        sta __fp_scratch+EXP_A              /* exp lo (e7..e0) */
        lda __rc7
        and #$70
        lsr
        lsr
        lsr
        lsr                                 /* exp hi = e10..e8 (0..7) */
        sta __fp_scratch+EXP_A+1
        lda __fp_scratch+EXP_A+1
        bne dunpa_norm
        lda __fp_scratch+EXP_A
        bne dunpa_norm
        pla                                 /* flush: consume a0 */
        tax
        lda #0
        sta __fp_scratch+MANT_A
        sta __fp_scratch+MANT_A+1
        sta __fp_scratch+MANT_A+2
        sta __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_A+5
        sta __fp_scratch+MANT_A+6
        jmp dunpa_b
dunpa_norm:
        pla
        sta __fp_scratch+MANT_A
        ldx __fp_scratch+TMP2
        stx __fp_scratch+MANT_A+1
        lda __rc2
        sta __fp_scratch+MANT_A+2
        lda __rc3
        sta __fp_scratch+MANT_A+3
        lda __rc4
        sta __fp_scratch+MANT_A+4
        lda __rc5
        sta __fp_scratch+MANT_A+5
        lda __rc6
        and #$0F
        ora #$10                            /* implicit bit (norm path) */
        sta __fp_scratch+MANT_A+6
        lda __fp_scratch+EXP_A+1
        cmp #7
        bne dunpa_b
        lda __fp_scratch+EXP_A
        cmp #$FF
        bcc dunpa_b
        /* inf/NaN: raw digit6, no implicit bit */
        lda __rc6
        and #$0F
        sta __fp_scratch+MANT_A+6
dunpa_b:
        /* ---- operand b ---- */
        lda __rc15
        and #$80
        sta __fp_scratch+SIGN_B
        lda __rc15
        and #$0F
        asl
        asl
        asl
        asl
        sta __fp_scratch+TMP1
        lda __rc14
        lsr
        lsr
        lsr
        lsr
        ora __fp_scratch+TMP1
        sta __fp_scratch+EXP_B
        lda __rc15
        and #$70
        lsr
        lsr
        lsr
        lsr
        sta __fp_scratch+EXP_B+1
        lda __fp_scratch+EXP_B+1
        bne dunpb_norm
        lda __fp_scratch+EXP_B
        bne dunpb_norm
        lda #0
        sta __fp_scratch+MANT_B
        sta __fp_scratch+MANT_B+1
        sta __fp_scratch+MANT_B+2
        sta __fp_scratch+MANT_B+3
        sta __fp_scratch+MANT_B+4
        sta __fp_scratch+MANT_B+5
        sta __fp_scratch+MANT_B+6
        rts
dunpb_norm:
        lda __rc8
        sta __fp_scratch+MANT_B
        lda __rc9
        sta __fp_scratch+MANT_B+1
        lda __rc10
        sta __fp_scratch+MANT_B+2
        lda __rc11
        sta __fp_scratch+MANT_B+3
        lda __rc12
        sta __fp_scratch+MANT_B+4
        lda __rc13
        sta __fp_scratch+MANT_B+5
        lda __rc14
        and #$0F
        ora #$10
        sta __fp_scratch+MANT_B+6
        lda __fp_scratch+EXP_B+1
        cmp #7
        bne dunpb_rts
        lda __fp_scratch+EXP_B
        cmp #$FF
        bcc dunpb_rts
        lda __rc14
        and #$0F
        sta __fp_scratch+MANT_B+6
dunpb_rts:
        rts

/* ---------------------------------------------------------------------------
 * __fp_dexp2047 — test exp == 2047. In: A = lo byte, X = hi byte (caller
 * loads hi then lo). Out: C=1 iff exp == 2047 (bcs = special). Clobbers
 * nothing (CMP/branch only). CMP polarity: C=1 iff A >= operand.
 * ------------------------------------------------------------------------- */
        .global __fp_dexp2047
__fp_dexp2047:
        cpx #7
        bne de2047_no
        cmp #$FF
        bcc de2047_no                       /* lo < $FF: exp < 2047 */
        sec
        rts
de2047_no:
        clc
        rts

/* ---------------------------------------------------------------------------
 * __fp_dtopn — normalize W (+25..+38, 14 digits = 112 bits): left-shift
 * until W13 bit0 (bit104) set; counter DN (+41) = s (0..104). Caller
 * guarantees W != 0 and W < 2^105 (add/sub cap-51 keeps bit105 dead —
 * mirrors P1's dead topn_p48; MUL checks bit105 itself BEFORE calling).
 * Left-shift only: no bits lost (asl W0 shifts in 0; rol chain up).
 * Clobbers A.
 * ------------------------------------------------------------------------- */
        .global __fp_dtopn
__fp_dtopn:
        lda #0
        sta __fp_scratch+DN
dtopn_lp:
        lda __fp_scratch+W0+13
        and #1
        bne dtopn_done
        inc __fp_scratch+DN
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
        jmp dtopn_lp
dtopn_done:
        rts

/* ---------------------------------------------------------------------------
 * __fp_dexpR — exp_r = (EXP_B - DAL + 52) - DN (16-bit signed). EXP_B =
 * larger exponent (role-normalized), DAL = align shift d (0..51, post-cap),
 * DN = s from __fp_dtopn (0..104). Negative/oversized resolved by
 * __fp_dpackr. Clobbers A.
 * ------------------------------------------------------------------------- */
        .global __fp_dexpR
__fp_dexpR:
        sec                                 /* SBC: C=1 -> no extra borrow */
        lda __fp_scratch+EXP_B
        sbc __fp_scratch+DAL
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_B+1
        sbc #0
        sta __fp_scratch+EXP_R+1
        clc
        lda __fp_scratch+EXP_R
        adc #52
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_R+1
        adc #0
        sta __fp_scratch+EXP_R+1
        sec
        lda __fp_scratch+EXP_R
        sbc __fp_scratch+DN
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_R+1
        sbc #0
        sta __fp_scratch+EXP_R+1
        rts

/* ---------------------------------------------------------------------------
 * __fp_drnd — exact RNE ties-to-even on the normalized W: kept = bits
 * 104..52 (W13 bit0 + W12..W7 + W6 bits 7..4), g = GL bit0, sticky = ST
 * bit0. up iff g && (sticky || kept odd[bit52 = W6 bit4]). Kept
 * increment: W6 += $10 with ripple W7..W12, W13 += carry; W13 >= $02 =
 * kept overflow (bit105) -> kept = 2^52 (W6 = $10, W7..W13 = 0) + ovf
 * latch GL bit5. Clobbers A.
 * ------------------------------------------------------------------------- */
        .global __fp_drnd
__fp_drnd:
        lda __fp_scratch+GL
        and #1
        beq drnd_down                       /* g = 0: residual < half */
        lda __fp_scratch+ST
        and #1
        bne drnd_up                         /* sticky: up */
        lda __fp_scratch+W0+6
        and #$10
        beq drnd_down                       /* tie, kept even: stay */
drnd_up:
        clc                                 /* ADC: C=0 -> exact +$10 */
        lda __fp_scratch+W0+6
        adc #$10
        sta __fp_scratch+W0+6
        bne drnd_rts
        inc __fp_scratch+W0+7
        bne drnd_rts
        inc __fp_scratch+W0+8
        bne drnd_rts
        inc __fp_scratch+W0+9
        bne drnd_rts
        inc __fp_scratch+W0+10
        bne drnd_rts
        inc __fp_scratch+W0+11
        bne drnd_rts
        inc __fp_scratch+W0+12
        bne drnd_rts
        lda __fp_scratch+W0+13
        adc #0
        sta __fp_scratch+W0+13
        cmp #2
        bcs drnd_ovf
drnd_rts:
        rts
drnd_down:
        rts
drnd_ovf:
        /* WINDOW convention: kept = 2^104 (W13 = $01), all else zero.
         * (Was written in the divcored acc convention W6=$10 — wrong here:
         * drnd adds 2^52 in window terms. Unreachable for add/sub
         * (W' <= 2^104+2^53+2^52 < 2^105) and mul (P' <= 2^105-2^53);
         * only div reaches it (acc = 2^53-1 tie-up).) */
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
        lda #1
        sta __fp_scratch+W0+13
        lda __fp_scratch+GL
        ora #$20
        sta __fp_scratch+GL
        rts

/* ---------------------------------------------------------------------------
 * __fp_dpackr — pack sign_r / exp_r (u16 signed) / W (topn-format kept)
 * into the return slots A/X/__rc2..__rc7 (LE 8 bytes). ovf latch (GL
 * bit5) bumps exp_r first. exp_r < 0 -> signed zero (underflow flush,
 * declared delta); exp_r >= 2047 -> inf(sign_r); exp_r == 0 -> signed
 * zero. Else W >>= 4 (4 iterations, CLC per iteration: carry circulation
 * rule; kept LSB bit52 -> W6 bit0) then pack: b0 = W6, b1 = W7,
 * b2..b5 = W8..W11, b6 = (exp&$0F)<<4 | (W12 & $0F), b7 = sign_r |
 * (exp >> 4). Clobbers A/X/TMP2.
 * ------------------------------------------------------------------------- */
        .global __fp_dpackr
__fp_dpackr:
        lda __fp_scratch+GL
        and #$20
        beq dpackr_norm
        clc
        lda __fp_scratch+EXP_R
        adc #1
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_R+1
        adc #0
        sta __fp_scratch+EXP_R+1
dpackr_norm:
        lda __fp_scratch+EXP_R+1
        bpl aL1
        jmp dpackr_zero                     /* negative: underflow flush */
aL1:
        bne dpackr_hi                       /* hi 1..7 */
        lda __fp_scratch+EXP_R
        bne aL2
        jmp dpackr_zero                     /* exp == 0: flush (delta) */
aL2:
        jmp dpackr_pack                     /* hi == 0: exp < 256 */
dpackr_hi:
        cmp #7
        bcs dpackr_hi7                     /* hi >= 7: exp >= 2047 zone */
        jmp dpackr_pack                    /* hi 1..6: normal */
dpackr_hi7:
        beq dpackr_h7                       /* hi == 7: check lo */
        jmp dpackr_inf                      /* hi > 7: exp >= 2048: overflow
                                            * (mul er <= 3070, div er <= 3069
                                            * reach here; add/sub er <= 2047
                                            * proven: d=0 forces topn s >= 51) */
dpackr_h7:
        lda __fp_scratch+EXP_R
        cmp #$FF
        bcc aL3
        jmp dpackr_inf                      /* exp >= 2047: overflow */
aL3:
        /* fall through: hi == 7, lo < $FF: normal */
dpackr_pack:
        ldy #4
dpackr_sh:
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
        dey
        bne dpackr_sh
        /* b6 = (exp&$0F)<<4 | (W12 & $0F). Temp = +39 (divwork lo): dead at
         * packr time for add/sub; div rem dead after divcored; mul must have
         * copied the product into W before rounding. TMP2 (+36) aliases W11
         * and is read below for rc5 — NOT usable as temp here (measured). */
        lda __fp_scratch+EXP_R
        and #$0F
        asl
        asl
        asl
        asl
        sta __fp_scratch+divwork0
        lda __fp_scratch+W0+12
        and #$0F
        ora __fp_scratch+divwork0
        sta __rc6
        /* b7 = sign_r | (exp >> 4): 16-bit logical >>4 of EXP_R via carry
         * chain — ER_lo ends up (lo>>4)|(hi<<4). ER is dead after b7; Y is
         * free (dpackr_sh loop exited with Y=0). No scratch temp: W8..W11
         * alias TMP/SHIFT_N names and are read below for rc2..rc5. */
        ldy #4
dpackr_e4:
        clc
        lda __fp_scratch+EXP_R+1
        ror                                 /* C=0: A = hi>>1; C = old hi bit0 */
        sta __fp_scratch+EXP_R+1
        ror __fp_scratch+EXP_R              /* lo = (lo>>1) | (hi bit0 << 7) */
        dey
        bne dpackr_e4
        lda __fp_scratch+EXP_R
        ora __fp_scratch+SIGN_R
        sta __rc7
        /* b2..b5 = W8..W11; b1 = W7 (X); b0 = W6 (A, last) */
        lda __fp_scratch+W0+8
        sta __rc2
        lda __fp_scratch+W0+9
        sta __rc3
        lda __fp_scratch+W0+10
        sta __rc4
        lda __fp_scratch+W0+11
        sta __rc5
        ldx __fp_scratch+W0+7
        lda __fp_scratch+W0+6
        rts
dpackr_zero:
        lda __fp_scratch+SIGN_R
        sta __rc7
        lda #0
        tax
        sta __rc6
        sta __rc5
        sta __rc4
        sta __rc3
        sta __rc2
        rts
dpackr_inf:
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

/* ---------------------------------------------------------------------------
 * __fp_doutnan — emit NaN from SIGN_R + W digits (caller preloads the
 * mantissa payload into W0..W6 with the quiet bit W6 bit3 ($08) set):
 * b7 = sign_r | $7F, b6 = $F0 | (W6 & $0F), b0..b5 = W0..W5. Clobbers A
 * (W0 loaded LAST into A; X = W1). Cannot go through dpackr (exp 2047
 * would pack as inf), so every NaN return path calls this.
 * ------------------------------------------------------------------------- */
        .global __fp_doutnan
__fp_doutnan:
        lda __fp_scratch+W0+6
        and #$0F
        ora #$F0
        sta __rc6
        lda __fp_scratch+SIGN_R
        ora #$7F
        sta __rc7
        lda __fp_scratch+W0+2
        sta __rc2
        lda __fp_scratch+W0+3
        sta __rc3
        lda __fp_scratch+W0+4
        sta __rc4
        lda __fp_scratch+W0+5
        sta __rc5
        ldx __fp_scratch+W0+1
        lda __fp_scratch+W0
        rts

/* ---------------------------------------------------------------------------
 * __fp_mul8d — 8x8 -> 16 shift-add multiply: A = m1, +46 = m2 (GL alias —
 * idle during the mul accumulate loop, written by extraction after; NOT
 * TMP2: +36 aliases W11, a live window digit — measured corruption);
 * m1w = +44/+45, product lo/hi = +39/+40. Counter Y = 8 fixed (internal
 * only, never a slot). Clobbers A/Y/CF. +46 consumed (shifted right).
 * ------------------------------------------------------------------------- */
        .global __fp_mul8d
__fp_mul8d:
        sta __fp_scratch+44
        lda #0
        sta __fp_scratch+45
        sta __fp_scratch+39
        sta __fp_scratch+40
        ldy #8
mul8d_lp:
        lda __fp_scratch+46
        lsr                                 /* CF = m2 bit0 */
        sta __fp_scratch+46                 /* write-back */
        bcc mul8d_nos
        clc
        lda __fp_scratch+39
        adc __fp_scratch+44
        sta __fp_scratch+39
        lda __fp_scratch+40
        adc __fp_scratch+45
        sta __fp_scratch+40
mul8d_nos:
        asl __fp_scratch+44
        rol __fp_scratch+45
        dey
        bne mul8d_lp
        rts

/* ---------------------------------------------------------------------------
 * __fp_divcored — restoring long division. Inputs: MANT_A[0..6] = M_a
 * (consumed top-down; pre-shifted 3 left here so the bit-extraction chain
 * — CF = old digit6 bit7 = bit55 — sees M_a bit52 first), MANT_B[0..6] =
 * M_b (>= 2^52), TMP2 = step count N = 53 + s (s = 52 when M_a >= M_b
 * else 53). acc = floor(M_a << s / M_b) -> W0..W6 (53-bit quotient, top
 * bit at 52 in BOTH cases). Remainder -> +39..+45. Then exact round bits:
 * g = (2*rem >= M_b), rem' = 2*rem - g*M_b, sticky = (rem' != 0) ->
 * GL bit0 / ST bit0 (caller pre-zeroes GL/ST). Clobbers A/TMP1/TMP2/
 * ROUND_F(W9 — dead in div). CNT=0 guards: N >= 105; dividend counter
 * TMP1 = 53 -> zero-bit phase (clc).
 * ------------------------------------------------------------------------- */
        .global __fp_divcored
__fp_divcored:
        lda #0
        sta __fp_scratch+W0
        sta __fp_scratch+W0+1
        sta __fp_scratch+W0+2
        sta __fp_scratch+W0+3
        sta __fp_scratch+W0+4
        sta __fp_scratch+W0+5
        sta __fp_scratch+W0+6
        sta __fp_scratch+39
        sta __fp_scratch+40
        sta __fp_scratch+41
        sta __fp_scratch+42
        sta __fp_scratch+43
        sta __fp_scratch+44
        sta __fp_scratch+45
        /* pre-shift M_a << 3: bit52 (implicit) -> bit55 = extraction MSB */
        asl __fp_scratch+MANT_A
        rol __fp_scratch+MANT_A+1
        rol __fp_scratch+MANT_A+2
        rol __fp_scratch+MANT_A+3
        rol __fp_scratch+MANT_A+4
        rol __fp_scratch+MANT_A+5
        rol __fp_scratch+MANT_A+6
        asl __fp_scratch+MANT_A
        rol __fp_scratch+MANT_A+1
        rol __fp_scratch+MANT_A+2
        rol __fp_scratch+MANT_A+3
        rol __fp_scratch+MANT_A+4
        rol __fp_scratch+MANT_A+5
        rol __fp_scratch+MANT_A+6
        asl __fp_scratch+MANT_A
        rol __fp_scratch+MANT_A+1
        rol __fp_scratch+MANT_A+2
        rol __fp_scratch+MANT_A+3
        rol __fp_scratch+MANT_A+4
        rol __fp_scratch+MANT_A+5
        rol __fp_scratch+MANT_A+6
        lda #53
        sta __fp_scratch+TMP1               /* M_a bits remaining */
dc_lp:
        dec __fp_scratch+TMP2
        lda __fp_scratch+TMP1
        beq dc_zbit
        dec __fp_scratch+TMP1
        asl __fp_scratch+MANT_A
        rol __fp_scratch+MANT_A+1
        rol __fp_scratch+MANT_A+2
        rol __fp_scratch+MANT_A+3
        rol __fp_scratch+MANT_A+4
        rol __fp_scratch+MANT_A+5
        rol __fp_scratch+MANT_A+6
        jmp dc_bit
dc_zbit:
        clc
dc_bit:
        bcc dc_b0
        lda #1
        jmp dc_bst
dc_b0:
        lda #0
dc_bst:
        sta __fp_scratch+ROUND_F            /* bit latch (W9 dead in div) */
        /* rem = rem*2 + bit (7 digits) */
        asl __fp_scratch+39
        rol __fp_scratch+40
        rol __fp_scratch+41
        rol __fp_scratch+42
        rol __fp_scratch+43
        rol __fp_scratch+44
        rol __fp_scratch+45
        clc
        lda __fp_scratch+39
        adc __fp_scratch+ROUND_F
        sta __fp_scratch+39
        lda __fp_scratch+40
        adc #0
        sta __fp_scratch+40
        lda __fp_scratch+41
        adc #0
        sta __fp_scratch+41
        lda __fp_scratch+42
        adc #0
        sta __fp_scratch+42
        lda __fp_scratch+43
        adc #0
        sta __fp_scratch+43
        lda __fp_scratch+44
        adc #0
        sta __fp_scratch+44
        lda __fp_scratch+45
        adc #0
        sta __fp_scratch+45
        /* quotient bit: rem >= M_b ? */
        jsr dc_ge
        bcc dc_q0
dc_q1:
        /* rem -= M_b (no borrow guaranteed) */
        sec
        lda __fp_scratch+45
        sbc __fp_scratch+MANT_B+6
        sta __fp_scratch+45
        lda __fp_scratch+44
        sbc __fp_scratch+MANT_B+5
        sta __fp_scratch+44
        lda __fp_scratch+43
        sbc __fp_scratch+MANT_B+4
        sta __fp_scratch+43
        lda __fp_scratch+42
        sbc __fp_scratch+MANT_B+3
        sta __fp_scratch+42
        lda __fp_scratch+41
        sbc __fp_scratch+MANT_B+2
        sta __fp_scratch+41
        lda __fp_scratch+40
        sbc __fp_scratch+MANT_B+1
        sta __fp_scratch+40
        lda __fp_scratch+39
        sbc __fp_scratch+MANT_B
        sta __fp_scratch+39
        /* acc = (acc << 1) | 1 */
        asl __fp_scratch+W0
        rol __fp_scratch+W0+1
        rol __fp_scratch+W0+2
        rol __fp_scratch+W0+3
        rol __fp_scratch+W0+4
        rol __fp_scratch+W0+5
        rol __fp_scratch+W0+6
        lda __fp_scratch+W0
        ora #1
        sta __fp_scratch+W0
        jmp dc_next
dc_q0:
        asl __fp_scratch+W0
        rol __fp_scratch+W0+1
        rol __fp_scratch+W0+2
        rol __fp_scratch+W0+3
        rol __fp_scratch+W0+4
        rol __fp_scratch+W0+5
        rol __fp_scratch+W0+6
dc_next:
        lda __fp_scratch+TMP2
        beq dc_done
        jmp dc_lp
dc_done:
        /* g = (2*rem >= M_b): rem = +39..+45 (< 2^53 after the loop) */
        lda __fp_scratch+45
        and #$20
        bne dc_g1                           /* 2*rem >= 2^53 > M_b */
        asl __fp_scratch+39
        rol __fp_scratch+40
        rol __fp_scratch+41
        rol __fp_scratch+42
        rol __fp_scratch+43
        rol __fp_scratch+44
        rol __fp_scratch+45
        jsr dc_ge
        bcc dc_g0
dc_g1:
        /* rem' = t - M_b (t = 2*rem in place; no borrow) + g latch */
        sec
        lda __fp_scratch+45
        sbc __fp_scratch+MANT_B+6
        sta __fp_scratch+45
        lda __fp_scratch+44
        sbc __fp_scratch+MANT_B+5
        sta __fp_scratch+44
        lda __fp_scratch+43
        sbc __fp_scratch+MANT_B+4
        sta __fp_scratch+43
        lda __fp_scratch+42
        sbc __fp_scratch+MANT_B+3
        sta __fp_scratch+42
        lda __fp_scratch+41
        sbc __fp_scratch+MANT_B+2
        sta __fp_scratch+41
        lda __fp_scratch+40
        sbc __fp_scratch+MANT_B+1
        sta __fp_scratch+40
        lda __fp_scratch+39
        sbc __fp_scratch+MANT_B
        sta __fp_scratch+39
        lda __fp_scratch+GL
        ora #1
        sta __fp_scratch+GL
        jmp dc_sticky
dc_g0:
        /* g = 0: rem' = t (already in place) */
dc_sticky:
        lda __fp_scratch+39
        ora __fp_scratch+40
        ora __fp_scratch+41
        ora __fp_scratch+42
        ora __fp_scratch+43
        ora __fp_scratch+44
        ora __fp_scratch+45
        beq dc_kept
        lda __fp_scratch+ST
        ora #1
        sta __fp_scratch+ST
dc_kept:
        rts

/* ---------------------------------------------------------------------------
 * dc_ge (local) — C=1 iff rem (+39..+45) >= M_b (MANT_B), unsigned 7-digit,
 * top-down. CMP polarity: C=1 iff A >= operand. Clobbers A. Used by the
 * quotient-bit test and the g-test (both compare the same 7-digit rem).
 * ------------------------------------------------------------------------- */
dc_ge:
        lda __fp_scratch+45
        cmp __fp_scratch+MANT_B+6
        bcc dc_ge_no
        bne dc_ge_yes
        lda __fp_scratch+44
        cmp __fp_scratch+MANT_B+5
        bcc dc_ge_no
        bne dc_ge_yes
        lda __fp_scratch+43
        cmp __fp_scratch+MANT_B+4
        bcc dc_ge_no
        bne dc_ge_yes
        lda __fp_scratch+42
        cmp __fp_scratch+MANT_B+3
        bcc dc_ge_no
        bne dc_ge_yes
        lda __fp_scratch+41
        cmp __fp_scratch+MANT_B+2
        bcc dc_ge_no
        bne dc_ge_yes
        lda __fp_scratch+40
        cmp __fp_scratch+MANT_B+1
        bcc dc_ge_no
        bne dc_ge_yes
        lda __fp_scratch+39
        cmp __fp_scratch+MANT_B
        bcc dc_ge_no
dc_ge_yes:
        sec
        rts
dc_ge_no:
        clc
        rts