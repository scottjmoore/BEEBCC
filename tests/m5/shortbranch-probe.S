; BeebCC M5-1 — 65C12 short-branch qualification probe (D8 / PLAN §8 notes 1:
; "Qualify 65C12 instructions individually, including short branch range and
; NMOS fallback tests"). M5-1 = NMOS SUBSET FIRST: the Master's 65C12 runs
; these branches in NMOS mode, where conditional-branch range is the signed
; byte -128..+127 — identical semantics to NMOS 6502. This probe places a
; backward branch at the EXACT -128 boundary and a forward branch at the
; EXACT +127 boundary; correct results prove the Master executes boundary
; branches like NMOS 6502 (run-m5-1.sh also reads the raw operand bytes:
; d0 80 / d0 7f).
;
; Dialect/ABI: same as tests/m2/interop-asm.S (integrated assembler,
; slash-star sequences stay out of comments; hardware stack balanced).
; sb_backward/sb_forward return A=0 on success, A=$FF on failure.

        .section .text.sb_probe, "ax", @progbits

        .global sb_backward
; uint8_t sb_backward(void): counted loop whose backward bne sits at
; offset -128 (the NMOS/65C12-NMOS maximum backward range).
; Layout: sb_loop_top at L; .fill 125 nops -> L+125; dex (1 byte) -> L+126;
; bne at L+126 (2 bytes), next instr L+128; offset = L - (L+128) = -128.
sb_backward:
        ldx #$02              ; 2 iterations
sb_loop_top:
        .fill 125, 1, $EA     ; documented nops ($EA) — distance control
        dex                   ; 1 byte ($CA)
        bne sb_loop_top       ; offset -128 (max backward)
        lda #$00              ; loop completed: X reached 0
        rts

        .global sb_forward
; uint8_t sb_forward(void): conditional forward bne at offset +127 (the
; maximum forward range). Layout: bne at F+4 (2 bytes), next instr F+6;
; failure path lda #$FF + rts at F+6..F+8; .fill 124 nops at F+9..F+132;
; target label sb_fwd at F+133; offset = (F+133) - (F+6) = +127. Z=0
; (X=0 != 1) so the branch IS taken; the failure path is unreachable when
; +127 works.
sb_forward:
        ldx #$00
        cpx #$01              ; Z=0 -> bne taken
        bne sb_fwd            ; offset +127 (max forward)
        lda #$FF              ; unreachable on a correct boundary branch
        rts
        .fill 124, 1, $EA     ; documented nops — distance control (BEFORE
                              ; the target label: target = bne+2+127)
sb_fwd:
        lda #$00              ; success: A=0
        rts

        .global qual_done
; void qual_done(void): B-Em debugger marker — the qualification program
; calls it AFTER all output tokens are emitted (run-m5-1.sh breaks here and
; dumps the MODE 7 display RAM; launcher run_bem_case pattern).
qual_done:
        rts