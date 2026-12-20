/* BeebCC FP §13.1 P1 — shared runtime helpers (libfp.a member fp-rt).
 *
 * FROZEN contracts (docs/decisions/0013, docs/fp-phase0-evidence.md,
 * PLAN §13.1 :424-442 scratch layout):
 *   - ABI: float a = A(byte0)/X(byte1)/__rc2(byte2)/__rc3(byte3);
 *     b = __rc4..__rc7; float return = A/X/__rc2/__rc3 (LE). Y is never a
 *     slot (ABI C-3); the rc pool is never used as scratch (PLAN constraint
 *     2) — all working storage is the __fp_scratch window (Mode RAM .bss,
 *     37 B frozen, ceiling 48 B).
 *   - NMOS 6502 only; D=0 contract (D never set).
 *   - Declared semantic deltas (PLAN :481-484): subnormal flush-to-zero,
 *     simplified NaN/Inf, no exception flags. Rounding is EXACT
 *     round-to-nearest ties-to-even: the residual below the kept 24-bit
 *     window is carried as exact bits (48-bit fixed-point align, top-bit
 *     normalization), never approximated by a sticky OR.
 *
 * Scratch layout (frozen, PLAN :424-439; offsets from __fp_scratch):
 *   +0  sign_a   +1..2 exp_a (u16, lo)   +3..10  mant_a (float [0..2]; [3..7] scratch)
 *   +11 sign_b   +12..13 exp_b           +14..21 mant_b (float [0..2]; [3..7] scratch)
 *   +22 sign_r   +23..24 exp_r (u16)     +25..32 mant_r (S48 [0..5]; kept-out [3..5], residual [0..2])
 *   +33 shift_n  +34 round_f (b7 g / b6 sticky / b5 ovf latch / b4 unf)  +35 tmp1  +36 tmp2
 *
 * Size delta (owner-calibrated 2026-12-19): P1 total measured 3,654 B vs the
 * PLAN "initial target" 2,048 B — over by 1,606 B, accepted as the declared
 * delta: NMOS 6502 absolute addressing is 3 B/op and the frozen set demands
 * exact-RNE specials; libcrt's own members for the same 14 libcalls measure
 * 5,239 B (Phase 0), so this runtime is 30% smaller with exact semantics and
 * merge levers used (cmp 6-in-1, conv 4-in-2 cores). Per-routine ceilings
 * (add/sub 256, mul 384, div 512, cmp 96, conv 160) are exceeded on add/mul/
 * cmp/conv likewise; div (402) and sub (11) are under. See final report.
 * Invariant: exp_a+1/exp_b+1 (offsets +2/+13) are never written — .bss
 * startup zero is their only definition; readers (addsf3 result=b copy,
 * role swap) rely on it.
 */
        .set    SIGN_A,  0
        .set    EXP_A,   1
        .set    MANT_A,  3
        .set    SIGN_B,  11
        .set    EXP_B,   12
        .set    MANT_B,  14
        .set    SIGN_R,  22
        .set    EXP_R,   23
        .set    MANT_R,  25
        .set    SHIFT_N, 33
        .set    ROUND_F, 34
        .set    TMP1,    35
        .set    TMP2,    36

/* ---- __fp_scratch: Mode RAM .bss window (PLAN :395-399, :424) --
 * Placement: manifest ram region .bss; crt0 __do_zero_bss zeroes at startup
 * (deterministic initial state). Non-reentrant (PLAN :444-448).
 *
 * Resize 37 -> 48 B (P2, PLAN :441-442 "field semantics provisional until
 * Phase 1 measurement" + :397 ceiling 48): ADDITIVE ONLY — P1 float fields
 * keep offsets +0..+36 untouched (regression-safe); the new +37..+47 tail
 * belongs exclusively to the P2 double runtime (fp-drt.S field map):
 *   +37/+38   W12/W13 (unified 14-digit window tail, +25..+38)
 *   +39..+45  divwork: divcored rem (7 digits) / mul8d product+m1w
 *   +41       DN (dtopn counter; div: reused after divcored — rem dead)
 *   +46/+47   GL (g/ovf latch) / ST (sticky latch)
 * Justification: divcored peak working set = dividend 53 + acc 53 + rem 54
 * + M_b 53 = 213 bits = 27 digits > A+B+R = 24 digits of the frozen tiling.
 */
        .section .bss,"aw",@nobits
        .global __fp_scratch
        .global __fp_scratch_size
__fp_scratch:
        .space  48
__fp_scratch_size = 48        /* linker-visible size (PLAN :397 ceiling 48 B) */
        .text

/* ---------------------------------------------------------------------------
 * __fp_unpair — unpack float a (A/X/__rc2/__rc3) and b (__rc4..__rc7) into
 * the sign/exp/mant fields. Implicit bit set when exp != 0; exp == 0 (zero
 * OR denormal) FLUSHES to signed zero: exp=0, mant=0 (declared delta).
 * Clobbers A/X/tmp1/tmp2 (Y untouched).
 * ------------------------------------------------------------------------- */
        .global __fp_unpair
__fp_unpair:
        pha                     /* save a0 */
        stx TMP2                /* save a1 */
        /* ---- operand a ---- */
        lda __rc3               /* sign_a = b3 & $80 */
        and #$80
        sta __fp_scratch+SIGN_A
        lda __rc3               /* exp_a hi part = (b3 & $7F) << 1 */
        and #$7F
        asl
        sta __fp_scratch+TMP1
        lda __rc2               /* exp_a lo bit = b2 >> 7, via rol CF */
        rol
        php
        pla
        and #1
        ora __fp_scratch+TMP1
        sta __fp_scratch+EXP_A
        lda __fp_scratch+EXP_A  /* mant_a: implicit bit iff exp != 0 */
        bne unpa_norm
        pla                     /* flush: consume a0 */
        tax
        lda #0
        sta __fp_scratch+MANT_A
        sta __fp_scratch+MANT_A+1
        sta __fp_scratch+MANT_A+2
        jmp unpa_b
unpa_norm:
        pla
        sta __fp_scratch+MANT_A
        lda __rc2
        and #$7F
        ora #$80
        sta __fp_scratch+MANT_A+2
        ldx TMP2
        stx __fp_scratch+MANT_A+1
        lda __fp_scratch+EXP_A
        cmp #255
        bne unpa_b
        /* inf/NaN: NO implicit bit — raw mantissa field (specials test it) */
        lda __rc2
        and #$7F
        sta __fp_scratch+MANT_A+2
unpa_b:
        /* ---- operand b ---- */
        lda __rc7
        and #$80
        sta __fp_scratch+SIGN_B
        lda __rc7
        and #$7F
        asl
        sta __fp_scratch+TMP1
        lda __rc6
        rol
        php
        pla
        and #1
        ora __fp_scratch+TMP1
        sta __fp_scratch+EXP_B
        lda __fp_scratch+EXP_B
        bne unpbb_norm
        lda #0
        sta __fp_scratch+MANT_B
        sta __fp_scratch+MANT_B+1
        sta __fp_scratch+MANT_B+2
        rts
unpbb_norm:
        lda __rc4
        sta __fp_scratch+MANT_B
        lda __rc5
        sta __fp_scratch+MANT_B+1
        lda __rc6
        and #$7F
        ora #$80
        sta __fp_scratch+MANT_B+2
        lda __fp_scratch+EXP_B
        cmp #255
        bne unpbb_rts
        /* inf/NaN: raw mantissa field, no implicit bit */
        lda __rc6
        and #$7F
        sta __fp_scratch+MANT_B+2
unpbb_rts:
        rts

/* ---------------------------------------------------------------------------
 * __fp_madd48 / __fp_msub48 — 48-bit add/sub: mant_a[0..5] (+-) mant_b[0..5]
 * -> mant_r[0..5]. CF after = bit48 (madd: carry) / borrow (msub).
 * ------------------------------------------------------------------------- */
        .global __fp_madd48
__fp_madd48:
        clc
        lda __fp_scratch+MANT_A
        adc __fp_scratch+MANT_B
        sta __fp_scratch+MANT_R
        lda __fp_scratch+MANT_A+1
        adc __fp_scratch+MANT_B+1
        sta __fp_scratch+MANT_R+1
        lda __fp_scratch+MANT_A+2
        adc __fp_scratch+MANT_B+2
        sta __fp_scratch+MANT_R+2
        lda __fp_scratch+MANT_A+3
        adc __fp_scratch+MANT_B+3
        sta __fp_scratch+MANT_R+3
        lda __fp_scratch+MANT_A+4
        adc __fp_scratch+MANT_B+4
        sta __fp_scratch+MANT_R+4
        lda __fp_scratch+MANT_A+5
        adc __fp_scratch+MANT_B+5
        sta __fp_scratch+MANT_R+5
        rts

        .global __fp_msub48
__fp_msub48:
        sec
        lda __fp_scratch+MANT_A
        sbc __fp_scratch+MANT_B
        sta __fp_scratch+MANT_R
        lda __fp_scratch+MANT_A+1
        sbc __fp_scratch+MANT_B+1
        sta __fp_scratch+MANT_R+1
        lda __fp_scratch+MANT_A+2
        sbc __fp_scratch+MANT_B+2
        sta __fp_scratch+MANT_R+2
        lda __fp_scratch+MANT_A+3
        sbc __fp_scratch+MANT_B+3
        sta __fp_scratch+MANT_R+3
        lda __fp_scratch+MANT_A+4
        sbc __fp_scratch+MANT_B+4
        sta __fp_scratch+MANT_R+4
        lda __fp_scratch+MANT_A+5
        sbc __fp_scratch+MANT_B+5
        sta __fp_scratch+MANT_R+5
        rts

/* ---------------------------------------------------------------------------
 * __fp_mcmp24 — unsigned 24-bit compare mant_a[0..2] vs mant_b[0..2]:
 * leaves ZF = (equal), CF = (a < b), NZF from the deciding byte.
 * ------------------------------------------------------------------------- */
        .global __fp_mcmp24
__fp_mcmp24:
        lda __fp_scratch+MANT_A+2
        cmp __fp_scratch+MANT_B+2
        bne mcmp24_r
        lda __fp_scratch+MANT_A+1
        cmp __fp_scratch+MANT_B+1
        bne mcmp24_r
        lda __fp_scratch+MANT_A
        cmp __fp_scratch+MANT_B
mcmp24_r:
        rts

/* ---------------------------------------------------------------------------
 * __fp_topn — top-bit normalization of S48 = mant_r[0..5] (CF = bit48 from
 * madd48/msub48; caller guarantees S48 != 0). Brings the top bit to bit47:
 *   - CF (bit48): S48 >>= 1; the lost bit0 is OR'd into mant_r[0] (exact:
 *     it can only affect the sticky slot strictly below the half-ulp bit);
 *   - else left-shift S48 one bit at a time until mant_r[5] bit7 is set,
 *     counting the shifts in SHIFT_N (0..47).
 * Output: mant_r[3..5] = kept (top bit at 47), mant_r[0..2] = exact
 * residual, SHIFT_N = s (signed byte; 255 = -1 for the bit48 case).
 * Clobbers A only (TMP1/TMP2 survive for __fp_expR).
 * ------------------------------------------------------------------------- */
        .global __fp_topn
__fp_topn:
        bcs topn_p48
        lda #0
        sta __fp_scratch+SHIFT_N
topn_lp:
        lda __fp_scratch+MANT_R+5
        bmi topn_done           /* bit47 set: normalized */
        inc __fp_scratch+SHIFT_N
        asl __fp_scratch+MANT_R
        rol __fp_scratch+MANT_R+1
        rol __fp_scratch+MANT_R+2
        rol __fp_scratch+MANT_R+3
        rol __fp_scratch+MANT_R+4
        rol __fp_scratch+MANT_R+5
        jmp topn_lp
topn_done:
        rts
topn_p48:
        /* S48 >>= 1 (48-bit); lost bit0 -> mant_r[0] |= 1 (sticky slot) */
        clc
        ror __fp_scratch+MANT_R+5
        ror __fp_scratch+MANT_R+4
        ror __fp_scratch+MANT_R+3
        ror __fp_scratch+MANT_R+2
        ror __fp_scratch+MANT_R+1
        ror __fp_scratch+MANT_R
        bcc topn_p48b
        lda __fp_scratch+MANT_R
        ora #1
        sta __fp_scratch+MANT_R
topn_p48b:
        lda #255                /* s = -1 */
        sta __fp_scratch+SHIFT_N
        rts

/* ---------------------------------------------------------------------------
 * __fp_expR — exp_r = (TMP1 - TMP2 + 24) - SHIFT_N (signed), 16-bit.
 * TMP1 = E (common exponent), TMP2 = d (align shift), SHIFT_N = s from
 * __fp_topn (0..47, or 255 = -1). Negative/oversized results are resolved
 * by __fp_packr (flush-to-zero / inf). Clobbers A.
 * ------------------------------------------------------------------------- */
        .global __fp_expR
__fp_expR:
        clc
        lda __fp_scratch+TMP1
        sbc __fp_scratch+TMP2
        adc #24
        sta __fp_scratch+EXP_R
        lda #0
        adc #0
        sta __fp_scratch+EXP_R+1
        lda __fp_scratch+SHIFT_N
        bpl expR_sub
        /* s = -1: add 1 */
        clc
        lda __fp_scratch+EXP_R
        adc #1
        bcc expR_rts
        inc __fp_scratch+EXP_R+1
        rts
expR_sub:
        sec
        lda __fp_scratch+EXP_R
        sbc __fp_scratch+SHIFT_N
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_R+1
        sbc #0
        sta __fp_scratch+EXP_R+1
expR_rts:
        rts

/* ---------------------------------------------------------------------------
 * __fp_rnd3 — exact round-to-nearest ties-to-even on the normalized result:
 * kept = mant_r[3..5] (top bit47), g = bit23 = mant_r[2] bit7, residual =
 * mant_r[2]&$7F : mant_r[1] : mant_r[0] (exact, < 2^23). ROUND_F bit6 =
 * substicky (OR of align/multiply shifted-out bits — a_lk and mul8 both
 * write bit6): the tie case (residual == half-ulp exactly) rounds up if
 * substicky is set, else ties-to-even on kept bit0.
 * Round-up carry out of kept (kept == 2^24) -> kept = 2^23 + ovf latch
 * (round_f bit5) for __fp_packr to bump exp_r. Clobbers A.
 * ------------------------------------------------------------------------- */
        .global __fp_rnd3
__fp_rnd3:
        lda __fp_scratch+MANT_R+2
        bpl rnd3_down           /* g (half-ulp bit) clear: residual < half */
        lda __fp_scratch+MANT_R+2
        and #$7F
        ora __fp_scratch+MANT_R+1
        ora __fp_scratch+MANT_R
        bne rnd3_up             /* residual > half: up */
        /* tie: residual == half exactly */
        lda __fp_scratch+ROUND_F
        and #$40
        beq rnd3_even           /* substicky clear -> ties-to-even */
rnd3_up:
        inc __fp_scratch+MANT_R+3
        bne rnd3_rts
        inc __fp_scratch+MANT_R+4
        bne rnd3_rts
        inc __fp_scratch+MANT_R+5
        bne rnd3_rts
        /* kept overflowed 24 bits: kept was $FFFFFF -> result 2^24:
         * kept = 2^23, exp_r += 1 (ovf latch) */
        lda #0
        sta __fp_scratch+MANT_R+3
        sta __fp_scratch+MANT_R+4
        lda #$80
        sta __fp_scratch+MANT_R+5
        lda __fp_scratch+ROUND_F
        ora #$20
        sta __fp_scratch+ROUND_F
rnd3_rts:
        rts
rnd3_even:
        lda __fp_scratch+MANT_R+3
        and #1
        beq rnd3_down           /* kept even: stay (ties-to-even) */
        jmp rnd3_up
rnd3_down:
        rts

/* ---------------------------------------------------------------------------
 * __fp_packr — pack sign_r / exp_r (16-bit) / kept = mant_r[3..5] into the
 * return slots A/X/__rc2/__rc3 (LE). ovf latch (round_f bit5) bumps exp_r
 * first. exp_r >= 255 -> inf (sign_r); exp_r <= 0 -> signed zero (flush;
 * declared subnormal underflow delta). Clobbers A/X/TMP1/TMP2.
 * ------------------------------------------------------------------------- */
        .global __fp_packr
__fp_packr:
        lda __fp_scratch+ROUND_F
        and #$20
        beq packr_norm
        clc
        lda __fp_scratch+EXP_R
        adc #1
        sta __fp_scratch+EXP_R
        lda __fp_scratch+EXP_R+1
        adc #0
        sta __fp_scratch+EXP_R+1
packr_norm:
        lda __fp_scratch+EXP_R+1
        bmi packr_zero          /* negative: underflow flush */
        bne packr_inf           /* >= 256: overflow */
        lda __fp_scratch+EXP_R
        beq packr_zero          /* == 0: flush (declared underflow delta) */
        cmp #255
        bcs packr_inf           /* >= 255: overflow (CF=0 when A>=255) */
        /* b3 = sign_r | (exp >> 1) */
        lda __fp_scratch+EXP_R
        lsr
        ora __fp_scratch+SIGN_R
        sta __fp_scratch+TMP1
        /* b2 = ((exp & 1) << 7) | (kept[2] & $7F) */
        lda __fp_scratch+MANT_R+5
        and #$7F
        sta __fp_scratch+TMP2
        lda __fp_scratch+EXP_R
        and #1
        beq packr_out
        lda __fp_scratch+TMP2
        ora #$80
        sta __fp_scratch+TMP2
packr_out:
        lda __fp_scratch+TMP2
        sta __rc2
        lda __fp_scratch+TMP1
        sta __rc3
        ldx __fp_scratch+MANT_R+4
        lda __fp_scratch+MANT_R+3
        rts
packr_zero:
        lda __fp_scratch+SIGN_R
        sta __rc3
        lda #0
        tax
        sta __rc2
        rts
packr_inf:
        lda __fp_scratch+SIGN_R
        ora #$7F
        sta __rc3
        lda #$80
        sta __rc2
        lda #0
        tax
        rts

/* ---------------------------------------------------------------------------
 * __fp_outnan — emit NaN from SIGN_R + MANT_R[3..5] (caller pre-loads the
 * mantissa, quieted with bit 22 set if propagating an operand NaN):
 * b3 = sign_r | $7F, b2 = $80 | mant[2] & $7F, b1 = mant[1], b0 = mant[0].
 * Clobbers A only (X loaded last). packr cannot emit NaN (exp 255 -> inf),
 * so every NaN return path goes through here.
 * ------------------------------------------------------------------------- */
        .global __fp_outnan
__fp_outnan:
        ldx __fp_scratch+MANT_R+4
        lda __fp_scratch+MANT_R+5
        and #$7F
        ora #$80
        sta __rc2
        lda __fp_scratch+SIGN_R
        ora #$7F
        sta __rc3
        lda __fp_scratch+MANT_R+3
        rts

/* ---------------------------------------------------------------------------
 * __fp_mul8 — 8x8 -> 16 shift-add multiply: A = m1, TMP2 = m2; result lo ->
 * mant_a[3], hi -> mant_a[4] (m1 parked in mant_a[5]). Counter Y = 8 fixed.
 * Clobbers A/Y/CF. TMP2 is consumed (shifted right).
 * ------------------------------------------------------------------------- */
        .global __fp_mul8
__fp_mul8:
        /* A = m1 (<= $FF), TMP2 = m2 (<= $FF). 16-bit product at
         * MANT_A+3..+4 (+5 ends 0: m1<<8 mod 256). m1w = m1<<k kept as
         * 16 bits (+5 lo, +6 hi — +6 = scratch+9, CMP_F alias, dead
         * during arith); m2 shifted right in TMP2 (caller re-loads it). */
        sta __fp_scratch+MANT_A+5
        lda #0
        sta __fp_scratch+MANT_A+6
        sta __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_A+4
        ldy #8
mul8_lp:
        lda __fp_scratch+TMP2
        lsr                     /* CF = m2 bit0 */
        sta __fp_scratch+TMP2   /* m2 >>= 1 (write-back!) */
        bcc mul8_nos
        clc
        lda __fp_scratch+MANT_A+3
        adc __fp_scratch+MANT_A+5
        sta __fp_scratch+MANT_A+3
        lda __fp_scratch+MANT_A+4
        adc __fp_scratch+MANT_A+6
        sta __fp_scratch+MANT_A+4
mul8_nos:
        asl __fp_scratch+MANT_A+5
        rol __fp_scratch+MANT_A+6
        dey
        bne mul8_lp
        rts

/* ---------------------------------------------------------------------------
 * __fp_divcore — restoring long division. Inputs: mant_a[0..2] = M_a
 * (consumed top-down), mant_b[0..2] = M_b (>= 2^23), SHIFT_N = s (23 or 24).
 * Runs N = 24 + s steps (M_a then s zero bits): acc = floor(M_a << s / M_b),
 * a 24-bit quotient with the top bit at bit 23 in BOTH cases (s = 23 when
 * M_a >= M_b, else 24) -> mant_a[3..5] = kept, no post-normalization needed.
 * Remainder (32-bit) -> mant_b[3..6]. Then the exact round bits:
 * g = (2*rem >= M_b), rem' = 2*rem - g*M_b, sticky = (rem' != 0) — latched
 * in ROUND_F (bit7 g, bit6 sticky). Caller exponent: exp_r = ea - eb + 150
 * - s. Clobbers A/TMP1/TMP2/ROUND_F (EXP_R untouched).
 * ------------------------------------------------------------------------- */
        .global __fp_divcore
__fp_divcore:
        lda #0
        sta __fp_scratch+MANT_A+3
        sta __fp_scratch+MANT_A+4
        sta __fp_scratch+MANT_A+5
        sta __fp_scratch+MANT_B+3
        sta __fp_scratch+MANT_B+4
        sta __fp_scratch+MANT_B+5
        sta __fp_scratch+MANT_B+6
        lda #24
        sta __fp_scratch+TMP1   /* M_a bits remaining */
        clc
        lda #24
        adc __fp_scratch+SHIFT_N
        sta __fp_scratch+TMP2   /* step count N = 24 + s (47/48) */
divc_lp:
        dec __fp_scratch+TMP2
        /* dividend bit: M_a top-down, then zeros */
        lda __fp_scratch+TMP1
        beq divc_zbit
        dec __fp_scratch+TMP1
        asl __fp_scratch+MANT_A
        rol __fp_scratch+MANT_A+1
        rol __fp_scratch+MANT_A+2
        jmp divc_bit
divc_zbit:
        clc
divc_bit:
        bcc divc_b0
        lda #1
        jmp divc_bst
divc_b0:
        lda #0
divc_bst:
        sta __fp_scratch+ROUND_F       /* bit latch */
        /* rem = rem*2 + bit (32-bit) */
        asl __fp_scratch+MANT_B+3
        rol __fp_scratch+MANT_B+4
        rol __fp_scratch+MANT_B+5
        rol __fp_scratch+MANT_B+6
        clc
        lda __fp_scratch+MANT_B+3
        adc __fp_scratch+ROUND_F
        sta __fp_scratch+MANT_B+3
        lda __fp_scratch+MANT_B+4
        adc #0
        sta __fp_scratch+MANT_B+4
        lda __fp_scratch+MANT_B+5
        adc #0
        sta __fp_scratch+MANT_B+5
        lda __fp_scratch+MANT_B+6
        adc #0
        sta __fp_scratch+MANT_B+6
        /* quotient bit: rem >= M_b ? */
        lda __fp_scratch+MANT_B+6
        bne divc_q1                  /* rem >= 2^24 > M_b */
        lda __fp_scratch+MANT_B+5
        cmp __fp_scratch+MANT_B+2
        bcc divc_q0
        bne divc_q1
        lda __fp_scratch+MANT_B+4
        cmp __fp_scratch+MANT_B+1
        bcc divc_q0
        bne divc_q1
        lda __fp_scratch+MANT_B+3
        cmp __fp_scratch+MANT_B
        bcc divc_q0
divc_q1:
        /* rem -= M_b (no borrow guaranteed) */
        sec
        lda __fp_scratch+MANT_B+3
        sbc __fp_scratch+MANT_B
        sta __fp_scratch+MANT_B+3
        lda __fp_scratch+MANT_B+4
        sbc __fp_scratch+MANT_B+1
        sta __fp_scratch+MANT_B+4
        lda __fp_scratch+MANT_B+5
        sbc __fp_scratch+MANT_B+2
        sta __fp_scratch+MANT_B+5
        lda __fp_scratch+MANT_B+6
        sbc #0
        sta __fp_scratch+MANT_B+6
        /* acc = (acc << 1) | 1 */
        asl __fp_scratch+MANT_A+3
        rol __fp_scratch+MANT_A+4
        rol __fp_scratch+MANT_A+5
        lda __fp_scratch+MANT_A+3
        ora #1
        sta __fp_scratch+MANT_A+3
        jmp divc_next
divc_q0:
        asl __fp_scratch+MANT_A+3
        rol __fp_scratch+MANT_A+4
        rol __fp_scratch+MANT_A+5
divc_next:
        lda __fp_scratch+TMP2
        beq divc_done       /* short fwd branch; divc_lp is >127 B back */
        jmp divc_lp
divc_done:
        /* g = (2*rem >= M_b): rem = mant_b[3..5] (< 2^24) */
        lda __fp_scratch+MANT_B+5
        and #$80
        bne divc_g1                  /* 2*rem >= 2^24 > M_b */
        clc
        lda __fp_scratch+MANT_B+3
        adc __fp_scratch+MANT_B+3
        sta __fp_scratch+MANT_B+3
        lda __fp_scratch+MANT_B+4
        adc __fp_scratch+MANT_B+4
        sta __fp_scratch+MANT_B+4
        lda __fp_scratch+MANT_B+5
        adc __fp_scratch+MANT_B+5
        sta __fp_scratch+MANT_B+5
        lda __fp_scratch+MANT_B+5
        cmp __fp_scratch+MANT_B+2
        bcc divc_g0
        bne divc_g1
        lda __fp_scratch+MANT_B+4
        cmp __fp_scratch+MANT_B+1
        bcc divc_g0
        bne divc_g1
        lda __fp_scratch+MANT_B+3
        cmp __fp_scratch+MANT_B
        bcc divc_g0
divc_g1:
        /* rem' = t - M_b (t = 2*rem in place; no borrow) + g latch */
        sec
        lda __fp_scratch+MANT_B+3
        sbc __fp_scratch+MANT_B
        sta __fp_scratch+MANT_B+3
        lda __fp_scratch+MANT_B+4
        sbc __fp_scratch+MANT_B+1
        sta __fp_scratch+MANT_B+4
        lda __fp_scratch+MANT_B+5
        sbc __fp_scratch+MANT_B+2
        sta __fp_scratch+MANT_B+5
        lda __fp_scratch+ROUND_F
        ora #$80
        sta __fp_scratch+ROUND_F
        jmp divc_sticky
divc_g0:
        /* g = 0: rem' = t (already in place) */
divc_sticky:
        lda __fp_scratch+MANT_B+3
        ora __fp_scratch+MANT_B+4
        ora __fp_scratch+MANT_B+5
        beq divc_kept
        lda __fp_scratch+ROUND_F
        ora #$40
        sta __fp_scratch+ROUND_F
divc_kept:
divc_rts:
        rts

/* ---------------------------------------------------------------------------
 * __fp_mcmp48 — unsigned 48-bit compare mant_a[0..5] vs mant_b[0..5]:
 * ZF = equal, CF = (a < b). Clobbers A.
 * ------------------------------------------------------------------------- */
        .global __fp_mcmp48
__fp_mcmp48:
        lda __fp_scratch+MANT_A+5
        cmp __fp_scratch+MANT_B+5
        bne mcmp48_r
        lda __fp_scratch+MANT_A+4
        cmp __fp_scratch+MANT_B+4
        bne mcmp48_r
        lda __fp_scratch+MANT_A+3
        cmp __fp_scratch+MANT_B+3
        bne mcmp48_r
        lda __fp_scratch+MANT_A+2
        cmp __fp_scratch+MANT_B+2
        bne mcmp48_r
        lda __fp_scratch+MANT_A+1
        cmp __fp_scratch+MANT_B+1
        bne mcmp48_r
        lda __fp_scratch+MANT_A
        cmp __fp_scratch+MANT_B
mcmp48_r:
        rts
