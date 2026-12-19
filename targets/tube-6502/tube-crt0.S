; BeebCC — tube-6502 client startup addition (M7 WP3; decision 0006 +
; PLAN.md §8 M7: "Test absent and disabled Tube configurations. Prevent
; an incompatible program silently running on the host.").
;
; Tube IDENTITY PROBE at entry — OSBYTE &EA (WP1 fact table: "X=&FF
; present / 0 absent"; NAUG §18.9; MRM §12). WP3 ROM scan
; (artifacts/m7-tube/wp3/) confirms the client ROM's OSBYTE path:
; &EA >= &80 and not one of the locally-answered &82/&83/&84, so it
; goes through the GENERIC HIGH PATH — forwarded to the host, which
; answers Tube presence in X (1.10 handler $FA73 / 1.20 handler
; $FA67: send [06, X, Y, number], read [status, X, Y]).
;
; LIMITATION (recorded, 0006 "optional banner-string check" not taken):
; &EA is forwarded to the HOST, so on a Tube-EQUIPPED host the probe
; also passes when the payload is run on the host itself. The probe
; catches the documented negative requirement — absent/disabled Tube
; (no Pi / Tube disabled: host answers 0) — LOUD failure instead of a
; silent run. Full host/client discrimination would need a client-only
; identity (banner check / OSBYTE &84 exec-address compare) — recorded
; as an owner hardware-confirm item (0006 Consequences).
;
; Linkage (deterministic, model-b/master128 byte-identity preserved):
; this file is NOT part of the bbc platform library (targets/platform/
; bbc/CMakeLists.txt untouched). The driver adds it as an explicit link
; input for -mtarget=tube-6502 ONLY (driver/beebcc.py); it is never
; referenced/linked for model-b/master128 builds.
;
; Ordering: .init.060 — after .init.050 (cld, crt0.S) and before
; .init.100 (stack init / hw-SP save). The probe needs no software
; stack (the oswrch/osbyte/osnewl wrappers are tail jumps; __rc2 is
; zero page) and is jsr/rts hardware-stack balanced (MOS shares page 1 —
; model-b manifest discipline).
;
; Exit contract on failure: error message via OSWRCH (reaches the host
; display through the Tube — or, in the run-on-host negative case, the
; host display directly) + OSNEWL + RTS to the caller — "exit via
; normal services" (PLAN §7 failed-initialisation path; the model-b
; return contract: caller ignores A, but A=1 marks the failure).

        .section .init.060, "ax", @progbits
        .global __bbc_tube_init
        .zeropage __rc2

__bbc_tube_init:
        jmp     .Lprobe                ; jump over the failure block —
                                       ; the SUCCESS path falls through
                                       ; the end of this section into
                                       ; .init.100 (stack init).
.Labsent:
        ; --- Tube absent/disabled: loud failure, never a silent run ---
        ldx     #$00
.Lmsg:
        lda     tube_msg,x
        beq     .Lmsg_done
        jsr     oswrch                 ; tail-jump wrapper: &FFEE ->
                                       ; client ROM Tube write (WP3 scan)
        inx
        bne     .Lmsg
.Lmsg_done:
        jsr     osnewl                 ; &FFE7 (client ROM: used by its
                                       ; own BRKV error printer — WP3 scan)
        lda     #1                     ; exit status: failure (A ignored
        rts                             ; by the caller — model-b contract)

.Lprobe:
        ; OSBYTE &EA: A = &EA, X = 0, Y = 0 (osbyte wrapper ABI, bbc.S:
        ; A = number, X = param1, __rc2 = param2/Y). Result: X = &FF
        ; present / 0 absent (host-answered, forwarded — see header).
        ; REVIEW FIX 2026-12-19: was `sta __rc2` (stored A = $EA as Y,
        ; contradicting this comment). &EA is a read-only presence query
        ; — Y is not consumed by it (MEASURED: the probe passed on
        ; Tube-equipped hosts with the Y=$EA bug present — M7 WP3
        ; records). Pass Y = 0 per the documented ABI: stx stores X (=0).
        lda     #$EA
        ldx     #$00
        stx     __rc2                  ; Y param = 0
        jsr     osbyte                 ; &FFF4 -> JMP ($020A) -> handler
        cpx     #$FF
        bne     .Labsent               ; X != &FF -> absent/disabled
        ; present: fall through to the end of the section -> .init.100.

        .section .rodata
tube_msg:
        .ascii  "BeebCC: no 6502 second processor (Tube absent)"
        .byte   0
