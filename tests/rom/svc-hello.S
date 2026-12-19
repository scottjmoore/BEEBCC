; BeebCC §13.3 Phase 1 test ROM — service handler payload (decision 0012 §7).
;
; Placed at the payload base (header end) inside the 16KB &8000-&BFFF image;
; the mkrom.py service entry (JMP) points here. The payload is deliberately
; POSITION-INDEPENDENT: every reference is immediate, PC-relative branching,
; absolute MOS entry (&FFEE/&FFE7 — fixed) or the fixed zero-page CLI slot
; &F2. No self-referencing absolute addresses, no zero page, no &400-&7FF
; workspace, no stack locals (service code restrictions: NAUG 13112-13128 —
; service code runs in the I/O-processor context). The emit is unrolled (no
; data table reference) so the bytes are identical at any placement base.
;
; TRIGGER (documented, decision 0012 §7 "figure out the trigger"):
;   service call &04 — "Offer command" (MRM P1 F.7 &04): the MOS CLI passes
;   an unrecognised *command to the paged ROMs; the command text is at
;   (&F2),Y, CR-terminated. Typing *BCC (or any *command starting "BCC")
;   makes this handler emit "BEEBCC ROM P1 OK" + CR/LF via OSWRCH/OSNEWL and
;   claim the call (A=0 before RTS, MRM: "the ROM may set A to zero (ie
;   'claim' the call)"). Other reason codes: RTS immediately, unclaimed
;   (A preserved non-zero; &00 "no operation" passes through with A=0 —
;   harmless, &00 is a no-op call per MRM).
;
; Register contract: OSWRCH (&FFEE) and OSNEWL (&FFE7) PRESERVE A/X/Y on
; exit (MRM P1 D.7.1/D.7.2 — measured reference), so the unrolled emit keeps
; no live register state across calls. Hardware stack: jsr/rts balanced
; (shared with MOS per the repo ABI notes).
;
; NMOS discipline: documented NMOS 6502 mnemonics only (cmp bne beq lda iny
; ldx jsr rts) — inside the tests/m1 NMOS_WWH allowlist; no undocumented
; opcodes, no 65C02 additions.

        .section .text.svc, "ax", @progbits
        .global svc_handler

svc_handler:
        cmp #$04                     ; service call &04 = offer command?
        bne svc_exit                 ; no: pass on (RTS, A = reason code)
        lda ($f2),y                  ; command text at (&F2),Y (MRM F.7 &04)
        cmp #$42                     ; 'B'
        bne svc_exit
        iny
        lda ($f2),y
        cmp #$43                     ; 'C'
        bne svc_exit
        iny
        lda ($f2),y
        cmp #$43                     ; 'C'
        bne svc_exit
        ; ---- match: emit "BEEBCC ROM P1 OK" via OSWRCH (unrolled) ----
        lda #$42                     ; 'B'
        jsr $ffee                    ; OSWRCH (MRM D.7.1: A/X/Y preserved)
        lda #$45                     ; 'E'
        jsr $ffee
        lda #$45                     ; 'E'
        jsr $ffee
        lda #$42                     ; 'B'
        jsr $ffee
        lda #$43                     ; 'C'
        jsr $ffee
        lda #$43                     ; 'C'
        jsr $ffee
        lda #$20                     ; ' '
        jsr $ffee
        lda #$52                     ; 'R'
        jsr $ffee
        lda #$4f                     ; 'O'
        jsr $ffee
        lda #$4d                     ; 'M'
        jsr $ffee
        lda #$20                     ; ' '
        jsr $ffee
        lda #$50                     ; 'P'
        jsr $ffee
        lda #$31                     ; '1'
        jsr $ffee
        lda #$20                     ; ' '
        jsr $ffee
        lda #$4f                     ; 'O'
        jsr $ffee
        lda #$4b                     ; 'K'
        jsr $ffee
        jsr $ffe7                    ; OSNEWL: CR+LF (MRM D.7.2)
        lda #$00                     ; claim the call (A=0, MRM F.7)
        rts
svc_exit:
        rts                          ; unclaimed: RTS, registers preserved
