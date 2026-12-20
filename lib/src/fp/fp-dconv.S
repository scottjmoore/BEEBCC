/* BeebCC FP §13.1 P2 — double<->int conversions + xconv (libfp.a member
 * fp-dconv; merged-member precedent P1 fp-conv.S). Ten frozen entries,
 * four cores:
 *   __fixdfsi/__fixunsdfsi/__fixdfdi/__fixunsdfdi -> c_fixd (double->int)
 *   __floatsidf/__floatunsidf/__floatdidf/__floatundidf -> c_tofd (int->double)
 *   __extendsfdf2 (float->double), __truncdfsf2 (double->float)
 * ABI: double a/v = A/X/__rc2..__rc7 LE; int32 = A/X/__rc2/__rc3 (4B LE);
 * int64/ret64 = A/X/__rc2..__rc7 (8B LE); float = A/X/__rc2/__rc3.
 * Mode flag ROUND_F(+34): bit7 signed, bit6 W64. Entries save a0/v0 BEFORE
 * the flag load (P2 inheritance). No unpair: models use raw e/m/sign
 * (denormal fix -> e < 1023 -> 0; tofloat has no input flush).
 * fixd: e < 1023 -> 0; e >= 1023+W -> clamp (unsigned all-ones; signed
 * sign-bit clamp — NaN follows the sign); else k = |1075-e| (e==1023 ->
 * 52; EHI==4: ELO<$33 right k=$33-ELO, else left k=ELO-$33); register
 * V7..V0 = 0:M6..M0 (M6 = (rc6&$0F)|$10), ror/asl chains, CNT=0 guards,
 * per-iteration CLC; signed&&sa -> 0-V W-bit wrap.
 * tofd: m = |v| (signed, W-bit wrap) / v; m == 0 -> +0; t = top-bit scan
 * (snapshot first — asl scan destroys); t <= 52: kept = m << (52-t) exact;
 * else s = t-52 (1..11): kept = m >> s with g = CF after the s-th ror
 * chain (bit s-1), sticky = OR of CF shifts 1..s-1; RNE up iff g &&
 * (sticky || kept odd); kept >= 2^53 after up -> kept = 2^52, e+1;
 * e = 1023+t. W32: t <= 31 -> exact path only.
 * XEXT: e==0 -> +-0; e==255: m==0 -> inf, else quieted NaN payload<<29;
 * else e_d = e+896, mant<<29. XTRU: e==0 -> +-0; e==2047: m==0 -> inf,
 * else quieted (m>>29)&$3FFFFF; ef = e-896: ef >= 255 -> inf, ef <= 0 ->
 * +-0 (declared underflow delta); kept = mant>>29 (29 rors; sticky =
 * V0|V1|V2 pre-shift = bits 0..23), g = CF after chain (bit28); RNE;
 * kept overflow -> $800000, ef+1; re-check ef >= 255 -> inf.
 * NMOS 6502 only; D never set; Y never a slot; rc pool never scratch.
 */
        .set V0,  3
        .set V1,  4
        .set V2,  5
        .set V3,  6
        .set V4,  7
        .set V5,  8
        .set V6,  9
        .set V7,  10
        .set ELO, 11
        .set EHI, 12
        .set CNT, 13
        .set S0,  14
        .set S1,  15
        .set S2,  16
        .set S3,  17
        .set S4,  18
        .set S5,  19
        .set S6,  20
        .set S7,  21
        .set T_T, 12
        .set EXP_R,  23
        .set EXP_RH, 24
        .set K0,  25
        .set K1,  26
        .set K2,  27
        .set K3,  28
        .set K4,  29
        .set K5,  30
        .set K6,  31
        .set K7,  32
        .set STY, 33
        .set ROUND_F, 34

        .global __fixdfsi
        .global __fixunsdfsi
        .global __fixdfdi
        .global __fixunsdfdi
        .global __floatsidf
        .global __floatunsidf
        .global __floatdidf
        .global __floatundidf
        .global __extendsfdf2
        .global __truncdfsf2
__fixdfsi:
        sta __fp_scratch+V0                /* a0 = A — precedes the flag load */
        stx __fp_scratch+V1
        lda #$80
        sta __fp_scratch+ROUND_F           /* signed, W32 */
        jmp c_fixd
__fixunsdfsi:
        sta __fp_scratch+V0
        stx __fp_scratch+V1
        lda #0
        sta __fp_scratch+ROUND_F
        jmp c_fixd
__fixdfdi:
        sta __fp_scratch+V0
        stx __fp_scratch+V1
        lda #$C0
        sta __fp_scratch+ROUND_F           /* signed, W64 */
        jmp c_fixd
__fixunsdfdi:
        sta __fp_scratch+V0
        stx __fp_scratch+V1
        lda #$40
        sta __fp_scratch+ROUND_F           /* unsigned, W64 */
        jmp c_fixd
__floatsidf:
        sta __fp_scratch+V0                /* v0 = A — precedes the flag load */
        stx __fp_scratch+V1
        lda #$80
        sta __fp_scratch+ROUND_F
        jmp c_tofd
__floatunsidf:
        sta __fp_scratch+V0
        stx __fp_scratch+V1
        lda #0
        sta __fp_scratch+ROUND_F
        jmp c_tofd
__floatdidf:
        sta __fp_scratch+V0
        stx __fp_scratch+V1
        lda #$C0
        sta __fp_scratch+ROUND_F
        jmp c_tofd
__floatundidf:
        sta __fp_scratch+V0
        stx __fp_scratch+V1
        lda #$40
        sta __fp_scratch+ROUND_F
        jmp c_tofd

/* ---- c_fixd: double -> int (W32/W64, signed/unsigned) ---- */
c_fixd0L:
        jmp c_fixd0
c_fixclampL:
        jmp c_fixclamp
c_fixd:
        /* V0/V1 = a0/a1; load M6..M2 (rc6..rc2) */
        lda __rc6
        and #$0F
        ora #$10
        sta __fp_scratch+V6
        lda __rc5
        sta __fp_scratch+V5
        lda __rc4
        sta __fp_scratch+V4
        lda __rc3
        sta __fp_scratch+V3
        lda __rc2
        sta __fp_scratch+V2
        lda #0
        sta __fp_scratch+V7
        /* ELO = ((rc7&$0F)<<4) | (rc6>>4); EHI = (rc7>>4)&$07 */
        lda __rc7
        and #$0F
        asl
        asl
        asl
        asl
        sta __fp_scratch+ELO
        lda __rc6
        lsr
        lsr
        lsr
        lsr
        ora __fp_scratch+ELO
        sta __fp_scratch+ELO
        lda __rc7
        and #$70
        lsr
        lsr
        lsr
        lsr
        sta __fp_scratch+EHI
        /* e < 1023? (EHI < 3 -> 0; EHI == 3 && ELO < $FF -> 0) */
        lda __fp_scratch+EHI
        beq c_fixd0L
        cmp #3
        bcc c_fixd0L
        bne c_fixd4
        lda __fp_scratch+ELO
        cmp #$FF
        bcc c_fixd0L
        jmp c_fixsh
c_fixd4:
        cmp #4
        bne c_fixclampL
        /* EHI == 4: clamp boundary 1023+W: W32 $2F / W64 $3F */
        lda __fp_scratch+ROUND_F
        and #$40
        bne c_fixd64
        lda __fp_scratch+ELO
        cmp #$1F
        bcs c_fixclampL
        jmp c_fixsh
c_fixd64:
        lda __fp_scratch+ELO
        cmp #$3F
        bcs c_fixclampL
        /* fall through */
c_fixsh:
        /* shift amount: EHI==3 (only e==1023) -> 52; EHI==4: ELO<$33
         * right k = $33-ELO; else left k = ELO-$33 */
        lda __fp_scratch+EHI
        cmp #3
        beq c_fixk52
        jmp c_fixs4
c_fixk52:
        lda #52
        jmp c_fixrsh
c_fixs4:
        lda __fp_scratch+ELO
        cmp #$33
        bcs c_fixlsh
        sec
        lda #$33
        sbc __fp_scratch+ELO
        jmp c_fixrsh
c_fixlsh:
        sec
        lda __fp_scratch+ELO
        sbc #$33
        sta __fp_scratch+CNT
        beq c_fixsign                      /* CNT=0 guard: k==0 -> no shift */
        jmp c_fixlsh_lp
c_fixrsh:
        sta __fp_scratch+CNT
        /* k >= 1 guaranteed (EHI==3 -> 52; ELO<$33 -> >= 1) */
c_fixrlp:
        clc                                /* per-iteration CLC (no carry
                                            * circulation into V7) */
        ror __fp_scratch+V7
        ror __fp_scratch+V6
        ror __fp_scratch+V5
        ror __fp_scratch+V4
        ror __fp_scratch+V3
        ror __fp_scratch+V2
        ror __fp_scratch+V1
        ror __fp_scratch+V0
        dec __fp_scratch+CNT
        bne c_fixrlp
        jmp c_fixsign
c_fixlsh_lp:
        asl __fp_scratch+V0
        rol __fp_scratch+V1
        rol __fp_scratch+V2
        rol __fp_scratch+V3
        rol __fp_scratch+V4
        rol __fp_scratch+V5
        rol __fp_scratch+V6
        rol __fp_scratch+V7
        dec __fp_scratch+CNT
        bne c_fixlsh_lp
c_fixsign:
        lda __fp_scratch+ROUND_F
        bpl c_fixpack                      /* unsigned: no negate */
        lda __rc7
        bpl c_fixpack                      /* sa clear: positive */
        /* v = 0 - v (W-bit wrap; 0-mem-CF per byte) */
        sec
        lda #0
        sbc __fp_scratch+V0
        sta __fp_scratch+V0
        lda #0
        sbc __fp_scratch+V1
        sta __fp_scratch+V1
        lda __fp_scratch+ROUND_F
        and #$40
        bne c_fixn64
        lda #0
        sbc __fp_scratch+V2
        sta __fp_scratch+V2
        lda #0
        sbc __fp_scratch+V3
        sta __fp_scratch+V3
        jmp c_fixpack
c_fixn64:
        lda #0
        sbc __fp_scratch+V2
        sta __fp_scratch+V2
        lda #0
        sbc __fp_scratch+V3
        sta __fp_scratch+V3
        lda #0
        sbc __fp_scratch+V4
        sta __fp_scratch+V4
        lda #0
        sbc __fp_scratch+V5
        sta __fp_scratch+V5
        lda #0
        sbc __fp_scratch+V6
        sta __fp_scratch+V6
        lda #0
        sbc __fp_scratch+V7
        sta __fp_scratch+V7
c_fixpack:
        lda __fp_scratch+ROUND_F
        and #$40
        beq c_fixp32
        /* W64: rc2..rc7 = V2..V7; X = V1; A = V0 */
        lda __fp_scratch+V7
        sta __rc7
        lda __fp_scratch+V6
        sta __rc6
        lda __fp_scratch+V5
        sta __rc5
        lda __fp_scratch+V4
        sta __rc4
        lda __fp_scratch+V3
        sta __rc3
        lda __fp_scratch+V2
        sta __rc2
        ldx __fp_scratch+V1
        lda __fp_scratch+V0
        rts
c_fixp32:
        /* W32: rc2 = V2, rc3 = V3; X = V1; A = V0 */
        lda __fp_scratch+V2
        sta __rc2
        lda __fp_scratch+V3
        sta __rc3
        ldx __fp_scratch+V1
        lda __fp_scratch+V0
        rts
c_fixd0:
        lda #0
        tax
        stx __rc2
        stx __rc3
        /* W64: rc4..rc7 = 0 too (gate clobbers A — reload b0 = 0) */
        lda __fp_scratch+ROUND_F
        and #$40
        beq c_fixd0r
        stx __rc4
        stx __rc5
        stx __rc6
        stx __rc7
        lda #0
c_fixd0r:
        rts
c_fixclamp:
        /* unsigned -> all-ones (W wide) */
        lda __fp_scratch+ROUND_F
        bpl c_fixcu
        /* signed: sa -> min, else max */
        lda __rc7
        bpl c_fixcp
        lda __fp_scratch+ROUND_F
        and #$40
        beq c_fixmn32
        /* W64 neg: min = $8000000000000000 */
        lda #$80
        sta __rc7
        lda #0
        tax
        stx __rc2
        stx __rc3
        stx __rc4
        stx __rc5
        stx __rc6
        rts
c_fixmn32:
        /* W32 neg: min = $80000000 (rc3 first, A/X last) */
        lda #$80
        sta __rc3
        lda #0
        tax
        stx __rc2
        rts
c_fixcp:
        lda __fp_scratch+ROUND_F
        and #$40
        beq c_fixcp32
        /* W64 pos: max = $7FFFFFFFFFFFFFFF */
        lda #$7F
        sta __rc7
        lda #$FF
        tax
        stx __rc2
        stx __rc3
        stx __rc4
        stx __rc5
        stx __rc6
        rts
c_fixcp32:
        /* W32 pos: max = $7FFFFFFF */
        lda #$7F
        sta __rc3
        lda #$FF
        tax
        stx __rc2
        rts
c_fixcu:
        lda __fp_scratch+ROUND_F
        and #$40
        bne c_fixcu64
        /* W32: $FFFFFFFF (gate clobbers A — set A last) */
        lda #$FF
        tax
        stx __rc2
        stx __rc3
        rts
c_fixcu64:
        lda #$FF
        tax
        stx __rc2
        stx __rc3
        stx __rc4
        stx __rc5
        stx __rc6
        stx __rc7
        rts

/* ---- c_tofd: int (W32/W64, signed/unsigned) -> double ---- */
c_tofd:
        /* V0/V1 = v0/v1 saved by the entry (save-before-flag-load);
         * V2/V3 = rc2/rc3; V4..V7 = rc4..rc7 (W64) or 0 (W32) */
        lda __rc2
        sta __fp_scratch+V2
        lda __rc3
        sta __fp_scratch+V3
        lda __fp_scratch+ROUND_F
        and #$40
        beq c_tw32z
        lda __rc4
        sta __fp_scratch+V4
        lda __rc5
        sta __fp_scratch+V5
        lda __rc6
        sta __fp_scratch+V6
        lda __rc7
        sta __fp_scratch+V7
        jmp c_tsgn
c_tw32z:
        lda #0
        sta __fp_scratch+V4
        sta __fp_scratch+V5
        sta __fp_scratch+V6
        sta __fp_scratch+V7
c_tsgn:
        lda __fp_scratch+ROUND_F
        bpl c_tzero                        /* unsigned: m = v */
        lda __fp_scratch+ROUND_F
        and #$40
        bne c_ts64
        lda __rc3
        bpl c_tzero                        /* v >= 0 (W32) */
        jmp c_tneg
c_ts64:
        lda __rc7
        bpl c_tzero                        /* v >= 0 (W64) */
c_tneg:
        lda __fp_scratch+ROUND_F
        ora #2
        sta __fp_scratch+ROUND_F           /* neg-seen (bit1) */
        sec
        lda #0
        sbc __fp_scratch+V0
        sta __fp_scratch+V0
        lda #0
        sbc __fp_scratch+V1
        sta __fp_scratch+V1
        lda #0
        sbc __fp_scratch+V2
        sta __fp_scratch+V2
        lda #0
        sbc __fp_scratch+V3
        sta __fp_scratch+V3
        lda __fp_scratch+ROUND_F
        and #$40
        beq c_tzero
        lda #0
        sbc __fp_scratch+V4
        sta __fp_scratch+V4
        lda #0
        sbc __fp_scratch+V5
        sta __fp_scratch+V5
        lda #0
        sbc __fp_scratch+V6
        sta __fp_scratch+V6
        lda #0
        sbc __fp_scratch+V7
        sta __fp_scratch+V7
        /* fall through */
c_tzero:
        /* m == 0? (W32: V0..V3; W64: + V4..V7) */
        lda __fp_scratch+V0
        ora __fp_scratch+V1
        ora __fp_scratch+V2
        ora __fp_scratch+V3
        sta __fp_scratch+STY
        lda __fp_scratch+ROUND_F
        and #$40
        beq c_tzn1
        lda __fp_scratch+V4
        ora __fp_scratch+V5
        ora __fp_scratch+V6
        ora __fp_scratch+V7
        ora __fp_scratch+STY
        bne c_tscan
        jmp c_tret0
c_tzn1:
        lda __fp_scratch+STY
        bne c_tscan
c_tret0:
        lda #0
        tax
        stx __rc2
        stx __rc3
        stx __rc4
        stx __rc5
        stx __rc6
        stx __rc7
        rts
c_ts7L:
        jmp c_ts7
c_tscan:
        /* snapshot m: the asl scan loops DESTROY the byte they scan */
        lda __fp_scratch+V0
        sta __fp_scratch+S0
        lda __fp_scratch+V1
        sta __fp_scratch+S1
        lda __fp_scratch+V2
        sta __fp_scratch+S2
        lda __fp_scratch+V3
        sta __fp_scratch+S3
        lda __fp_scratch+V4
        sta __fp_scratch+S4
        lda __fp_scratch+V5
        sta __fp_scratch+S5
        lda __fp_scratch+V6
        sta __fp_scratch+S6
        lda __fp_scratch+V7
        sta __fp_scratch+S7
        /* t = index of top set bit of m (S7..S0); W32: S4..S7 = 0 skip */
        lda __fp_scratch+S7
        bne c_ts7L
        lda __fp_scratch+S6
        bne c_ts6
        lda __fp_scratch+S5
        bne c_ts5
        lda __fp_scratch+S4
        bne c_ts4
        lda __fp_scratch+S3
        bne c_ts3
        lda __fp_scratch+S2
        bne c_ts2
        lda __fp_scratch+S1
        bne c_ts1
        ldx #7
c_tl0:
        asl __fp_scratch+S0
        bcs c_tf0
        dex
        bne c_tl0
c_tf0:
        txa
        jmp c_tset
c_ts1:
        ldx #7
c_tl1:
        asl __fp_scratch+S1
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
        asl __fp_scratch+S2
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
        asl __fp_scratch+S3
        bcs c_tf3
        dex
        bne c_tl3
c_tf3:
        txa
        clc
        adc #24
        jmp c_tset
c_ts4:
        ldx #7
c_tl4:
        asl __fp_scratch+S4
        bcs c_tf4
        dex
        bne c_tl4
c_tf4:
        txa
        clc
        adc #32
        jmp c_tset
c_ts5:
        ldx #7
c_tl5:
        asl __fp_scratch+S5
        bcs c_tf5
        dex
        bne c_tl5
c_tf5:
        txa
        clc
        adc #40
        jmp c_tset
c_ts6:
        ldx #7
c_tl6:
        asl __fp_scratch+S6
        bcs c_tf6
        dex
        bne c_tl6
c_tf6:
        txa
        clc
        adc #48
        jmp c_tset
c_ts7:
        ldx #7
c_tl7:
        asl __fp_scratch+S7
        bcs c_tf7
        dex
        bne c_tl7
c_tf7:
        txa
        clc
        adc #56
c_tset:
        sta __fp_scratch+T_T               /* t (0..63) */
        /* restore S0..S7 from V: the scan loops asl-destroyed the
         * scanned byte; the shift/round paths need the intact m */
        lda __fp_scratch+V0
        sta __fp_scratch+S0
        lda __fp_scratch+V1
        sta __fp_scratch+S1
        lda __fp_scratch+V2
        sta __fp_scratch+S2
        lda __fp_scratch+V3
        sta __fp_scratch+S3
        lda __fp_scratch+V4
        sta __fp_scratch+S4
        lda __fp_scratch+V5
        sta __fp_scratch+S5
        lda __fp_scratch+V6
        sta __fp_scratch+S6
        lda __fp_scratch+V7
        sta __fp_scratch+S7
        /* exp_r = 1023 + t */
        clc
        lda #$FF
        adc __fp_scratch+T_T
        sta __fp_scratch+EXP_R
        lda #3
        adc #0
        sta __fp_scratch+EXP_RH
        /* t <= 52: exact shift; else rounding (s = t-52, 1..11) */
        lda __fp_scratch+T_T
        cmp #53
        bcs c_trnd
        sec
        lda #52
        sbc __fp_scratch+T_T
        sta __fp_scratch+CNT
        beq c_tpackL                       /* t == 52: kept = m */
        jmp c_tel                          /* shift m left by 52-t */
c_tpackL:
        jmp c_tpack
c_tel:
        asl __fp_scratch+S0
        rol __fp_scratch+S1
        rol __fp_scratch+S2
        rol __fp_scratch+S3
        rol __fp_scratch+S4
        rol __fp_scratch+S5
        rol __fp_scratch+S6
        rol __fp_scratch+S7
        dec __fp_scratch+CNT
        bne c_tel
        jmp c_tpack
c_trnd:
        sec
        lda __fp_scratch+T_T
        sbc #52
        sta __fp_scratch+CNT               /* s (1..11) */
        lda #0
        sta __fp_scratch+STY
        dec __fp_scratch+CNT               /* s-1 sticky shifts */
        beq c_trg                          /* s == 1: no sticky shifts */
c_trst:
        clc
        ror __fp_scratch+S7
        ror __fp_scratch+S6
        ror __fp_scratch+S5
        ror __fp_scratch+S4
        ror __fp_scratch+S3
        ror __fp_scratch+S2
        ror __fp_scratch+S1
        ror __fp_scratch+S0
        bcc c_trst1                        /* CF = shifted-out bit */
        lda __fp_scratch+STY
        ora #1
        sta __fp_scratch+STY
c_trst1:
        dec __fp_scratch+CNT
        bne c_trst
        /* g shift: CF after this chain = bit s-1 = g */
c_trg:
        clc
        ror __fp_scratch+S7
        ror __fp_scratch+S6
        ror __fp_scratch+S5
        ror __fp_scratch+S4
        ror __fp_scratch+S3
        ror __fp_scratch+S2
        ror __fp_scratch+S1
        ror __fp_scratch+S0
        /* RNE: up iff g && (sticky || kept odd) */
        bcc c_tpack                        /* g = 0: down */
        lda __fp_scratch+STY
        bne c_trup
        lda __fp_scratch+S0
        and #1
        bne c_trup
        jmp c_tpack                        /* tie, kept even: stay */
c_trup:
        clc
        lda __fp_scratch+S0
        adc #1
        sta __fp_scratch+S0
        bne c_tdone
        inc __fp_scratch+S1
        bne c_tdone
        inc __fp_scratch+S2
        bne c_tdone
        inc __fp_scratch+S3
        bne c_tdone
        inc __fp_scratch+S4
        bne c_tdone
        inc __fp_scratch+S5
        bne c_tdone
        inc __fp_scratch+S6
        bne c_tdone
        inc __fp_scratch+S7
c_tdone:
        /* kept > 2^53? (S6 >= $20; S7 = 0 proven: kept < 2^54) */
        lda __fp_scratch+S6
        cmp #$20
        bcc c_tpack
        /* overflow: kept = 2^52, e += 1 */
        lda #$10
        sta __fp_scratch+S6
        lda #0
        sta __fp_scratch+S0
        sta __fp_scratch+S1
        sta __fp_scratch+S2
        sta __fp_scratch+S3
        sta __fp_scratch+S4
        sta __fp_scratch+S5
        sta __fp_scratch+S7
        inc __fp_scratch+EXP_R
        bne c_tpack
        inc __fp_scratch+EXP_RH
c_tpack:
        /* b0..b5 = S0..S5; b6 = (EXP_R&$0F)<<4 | (S6&$0F);
         * b7 = sign | (e>>4) = sign | (EXP_RH<<4)|(EXP_R>>4) */
        lda __fp_scratch+S5
        sta __rc5
        lda __fp_scratch+S4
        sta __rc4
        lda __fp_scratch+S3
        sta __rc3
        lda __fp_scratch+S2
        sta __rc2
        /* b6 = (EXP_R&$0F)<<4 | (S6&$0F) */
        lda __fp_scratch+EXP_R
        and #$0F
        asl
        asl
        asl
        asl
        sta __fp_scratch+CNT
        lda __fp_scratch+S6
        and #$0F
        ora __fp_scratch+CNT
        sta __rc6
        /* b7 = sign | (EXP_RH<<4) | (EXP_R>>4) */
        lda __fp_scratch+EXP_R
        and #$F0
        lsr
        lsr
        lsr
        lsr
        sta __fp_scratch+CNT
        lda __fp_scratch+EXP_RH
        asl
        asl
        asl
        asl
        ora __fp_scratch+CNT
        sta __fp_scratch+CNT              /* e>>4 -> CNT (sign test clobbers A) */
        lda __fp_scratch+ROUND_F
        and #2
        beq c_tpb7
        lda __fp_scratch+CNT
        ora #$80
        sta __fp_scratch+CNT
c_tpb7:
        lda __fp_scratch+CNT
        sta __rc7
        ldx __fp_scratch+S1
        lda __fp_scratch+S0
        rts

c_xe255L:
        jmp c_xe255
/* ---- __extendsfdf2: float -> double (exact re-bias) ---- */
__extendsfdf2:
        sta __fp_scratch+S0                /* a0 = A (A clobbered below) */
        stx __fp_scratch+S1                /* a1 = X */
        /* E = ((rc3&$7F)<<1) | (rc2 bit7): float exp bit0 = b2 bit7 */
        lda __rc3
        and #$7F
        asl
        sta __fp_scratch+ELO
        lda __rc2
        lsr
        lsr
        lsr
        lsr
        lsr
        lsr
        lsr
        ora __fp_scratch+ELO
        sta __fp_scratch+ELO
        lda __fp_scratch+ELO
        beq c_xe0
        cmp #$FF
        beq c_xe255L
        /* normal: e_d = E + 896; mant << 29 */
        lda __fp_scratch+ELO
        and #$0F
        asl
        asl
        asl
        asl
        sta __fp_scratch+CNT
        lda __rc2
        lsr
        lsr
        lsr
        and #$0F
        ora __fp_scratch+CNT
        sta __rc6
        /* b7 = sign | (e>>4) = sign | $38 + (E>>4) — ADD, nibbles overlap */
        lda __fp_scratch+ELO
        and #$F0
        lsr
        lsr
        lsr
        lsr
        clc
        adc #$38
        sta __fp_scratch+CNT
        lda __rc3
        and #$80
        ora __fp_scratch+CNT
        sta __rc7
        /* b5 = (X>>3) | ((rc2&$07)<<5) */
        lda __rc2
        and #$07
        asl
        asl
        asl
        asl
        asl
        sta __fp_scratch+EHI
        txa
        lsr
        lsr
        lsr
        ora __fp_scratch+EHI
        sta __rc5
        /* b4 = (A0>>3) | ((X&$07)<<5) */
        lda __fp_scratch+S1
        and #$07
        asl
        asl
        asl
        asl
        asl
        sta __fp_scratch+EHI
        lda __fp_scratch+S0
        lsr
        lsr
        lsr
        ora __fp_scratch+EHI
        sta __rc4
        /* b3 = (A0&$07)<<5; b0..b2 = 0 */
        lda __fp_scratch+S0
        and #$07
        asl
        asl
        asl
        asl
        asl
        sta __rc3
        lda #0
        tax
        stx __rc2
        rts
c_xe0:
        /* zero/denormal -> signed zero */
        lda __rc3
        and #$80
        sta __rc7
        lda #0
        tax
        stx __rc2
        stx __rc3
        stx __rc4
        stx __rc5
        stx __rc6
        rts
c_xe255:
        /* inf or quieted NaN (payload << 29) — m = rc2&$7F (bit7 = exp0) */
        lda __rc2
        and #$7F
        ora __fp_scratch+S0
        ora __fp_scratch+S1
        bne c_xnan
        lda __rc3
        and #$80
        ora #$7F
        sta __rc7
        lda #$F0
        sta __rc6
        lda #0
        tax
        stx __rc2
        stx __rc3
        stx __rc4
        stx __rc5
        rts
c_xnan:
        /* payload = m bits 19..22 = rc2 bits 3..6 -> b6 low nibble;
         * m bits 0..18 -> b3..b5 (<< 29 layout as normal path) */
        lda __rc2
        lsr
        lsr
        lsr
        and #$0F
        ora #$F8
        sta __rc6
        lda __rc3
        and #$80
        ora #$7F
        sta __rc7
        lda __rc2
        and #$07
        asl
        asl
        asl
        asl
        asl
        sta __fp_scratch+EHI
        txa
        lsr
        lsr
        lsr
        ora __fp_scratch+EHI
        sta __rc5
        lda __fp_scratch+S1
        and #$07
        asl
        asl
        asl
        asl
        asl
        sta __fp_scratch+EHI
        lda __fp_scratch+S0
        lsr
        lsr
        lsr
        ora __fp_scratch+EHI
        sta __rc4
        lda __fp_scratch+S0
        and #$07
        asl
        asl
        asl
        asl
        asl
        sta __rc3
        lda #0
        tax
        stx __rc2
        rts

/* ---- __truncdfsf2: double -> float (RNE 53->24, declared deltas) ---- */
__truncdfsf2:
        /* mant register V7..V0 (V6 = (rc6&$0F)|$10); ELO/EHI = exp */
        sta __fp_scratch+V0                /* a0 = A (m bits 0..7) */
        lda __rc6
        and #$0F
        ora #$10
        sta __fp_scratch+V6
        lda __rc5
        sta __fp_scratch+V5
        lda __rc4
        sta __fp_scratch+V4
        lda __rc3
        sta __fp_scratch+V3
        lda __rc2
        sta __fp_scratch+V2
        txa
        sta __fp_scratch+V1                /* a1 = X */
        lda __rc7
        and #$0F
        asl
        asl
        asl
        asl
        sta __fp_scratch+ELO
        lda __rc6
        lsr
        lsr
        lsr
        lsr
        ora __fp_scratch+ELO
        sta __fp_scratch+ELO
        lda __rc7
        and #$70
        lsr
        lsr
        lsr
        lsr
        sta __fp_scratch+EHI
        /* e == 0 -> signed zero */
        lda __fp_scratch+ELO
        ora __fp_scratch+EHI
        bne c_xt1
        lda __rc7
        and #$80
        sta __rc3
        lda #0
        tax
        stx __rc2
        rts
c_xtinffL:
        jmp c_xtinff
c_xtzeroL:
        jmp c_xtzero
c_xt1:
        /* e == 2047 -> inf / quieted NaN */
        lda __fp_scratch+EHI
        cmp #7
        beq c_xt1a
        jmp c_xt2
c_xt1a:
        lda __fp_scratch+ELO
        cmp #$FF
        beq c_xt1b
        jmp c_xt2
c_xt1b:
        lda __fp_scratch+V0
        ora __fp_scratch+V1
        ora __rc2
        ora __rc3
        ora __rc4
        ora __rc5
        sta __fp_scratch+CNT
        lda __rc6
        and #$0F
        ora __fp_scratch+CNT
        beq c_xtinffL                      /* m == 0: inf */
        /* NaN: payload = m>>29 (22 bits): b0 = m29..36, b1 = m37..44,
         * b2 = $C0 | m45..50; b3 = $7F | sign */
        lda __rc3
        lsr
        lsr
        lsr
        lsr
        lsr
        and #$07
        sta __fp_scratch+CNT
        lda __rc4
        and #$0F
        asl
        asl
        asl
        ora __fp_scratch+CNT
        sta __fp_scratch+T_T               /* b0 */
        lda __rc4
        lsr
        lsr
        lsr
        lsr
        sta __fp_scratch+CNT
        lda __rc5
        and #$0F
        asl
        asl
        asl
        asl
        ora __fp_scratch+CNT
        sta __fp_scratch+S0                /* b1 */
        lda __rc5
        lsr
        lsr
        lsr
        lsr
        and #$0F
        ora #$C0
        sta __fp_scratch+CNT
        lda __rc6
        and #$07
        asl
        asl
        asl
        asl
        ora __fp_scratch+CNT
        sta __rc2
        /* b3 = $7F | sign; X = b1, A = b0 */
        lda __rc7
        and #$80
        ora #$7F
        sta __rc3
        lda __fp_scratch+S0
        tax
        lda __fp_scratch+T_T
        rts
c_xt2:
        /* normal: ef = e - 896; ef >= 255 -> inf; ef <= 0 -> +-0 */
        sec
        lda __fp_scratch+ELO
        sbc #$80
        sta __fp_scratch+ELO
        lda __fp_scratch+EHI
        sbc #$03
        sta __fp_scratch+EHI
        lda __fp_scratch+EHI
        bpl c_xt2p                         /* EFH < $80: ef >= 0 */
        jmp c_xtzero                       /* ef < 0 */
c_xt2p:
        beq c_xt2q                         /* EFH == 0: check ELO */
        jmp c_xtinff                       /* EFH >= 1: ef >= 256: inf */
c_xt2q:
        lda __fp_scratch+ELO
        beq c_xt2r                         /* ef == 0 */
        cmp #$FF
        bcc c_xtmant
        jmp c_xtinff                       /* ef >= 255: inf */
c_xt2r:
        jmp c_xtzero
c_xtmant:
        /* sticky = bits 0..23 (V0|V1|V2) BEFORE the shift; kept = V>>29 */
        lda __fp_scratch+V0
        ora __fp_scratch+V1
        ora __fp_scratch+V2
        sta __fp_scratch+STY
        lda #29
        sta __fp_scratch+CNT
c_xtlp:
        clc                                /* per-iteration CLC */
        ror __fp_scratch+V7
        ror __fp_scratch+V6
        ror __fp_scratch+V5
        ror __fp_scratch+V4
        ror __fp_scratch+V3
        ror __fp_scratch+V2
        ror __fp_scratch+V1
        ror __fp_scratch+V0
        dec __fp_scratch+CNT
        bne c_xtlp
        /* CF = g (bit28, shifted out last). RNE: up iff g && (sticky||odd) */
        bcc c_xtpack                       /* g = 0: stay */
        lda __fp_scratch+STY
        bne c_xtup
        lda __fp_scratch+V0
        and #1
        bne c_xtup
        jmp c_xtpack                       /* tie, kept even: stay */
c_xtup:
        clc
        lda __fp_scratch+V0
        adc #1
        sta __fp_scratch+V0
        bne c_xtck
        inc __fp_scratch+V1
        bne c_xtck
        inc __fp_scratch+V2
        bne c_xtck
        /* overflow: kept was $FFFFFF -> kept = $800000 (V2 = $80), ef += 1 */
        lda #$80
        sta __fp_scratch+V2
        lda #0
        sta __fp_scratch+V1
        sta __fp_scratch+V0
        inc __fp_scratch+ELO
        bne c_xtck
        inc __fp_scratch+EHI
c_xtck:
        /* re-check ef >= 255 -> inf (far-branch inversion) */
        lda __fp_scratch+EHI
        beq c_xtck2
        jmp c_xtinff
c_xtck2:
        lda __fp_scratch+ELO
        cmp #$FF
        bcc c_xtpack
        jmp c_xtinff
c_xtpack:
        /* b0 = V0, b1 = V1, b2 = (V2&$7F)|((ELO&$01)<<7),
         * b3 = sign | (ELO>>1) */
        lda __fp_scratch+ELO
        and #$01
        asl
        asl
        asl
        asl
        asl
        asl
        asl
        sta __fp_scratch+CNT
        lda __fp_scratch+V2
        and #$7F
        ora __fp_scratch+CNT
        sta __rc2
        lda __fp_scratch+ELO
        lsr
        sta __fp_scratch+CNT
        lda __rc7
        and #$80
        ora __fp_scratch+CNT
        sta __rc3
        ldx __fp_scratch+V1
        lda __fp_scratch+V0
        rts
c_xtzero:
        /* +-0 (declared underflow delta) */
        lda __rc7
        and #$80
        sta __rc3
        lda #0
        tax
        stx __rc2
        rts
c_xtinff:
        /* +-inf: b3 = $7F|sign, b2 = $80 (exp bit0), b0/b1 = 0 */
        lda __rc7
        and #$80
        ora #$7F
        sta __rc3
        lda #$80
        sta __rc2
        lda #0
        tax
        rts





