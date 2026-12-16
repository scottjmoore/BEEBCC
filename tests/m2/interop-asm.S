; BeebCC M2 — C <-> assembly interop fixtures (PLAN.md §7 M2: "Exercise C
; calling assembly and assembly calling C across separately compiled files
; and mixed optimisation levels").
;
; ABI (CC_MOS — pinned llvm-mos MOSCallingConv.td + measured call sites at
; -O0/-O2/-Os, artifacts/m2/abi/):
;   arg1 -> A, arg2 -> X, arg3 -> __rc2 (RC2). Y is caller-saved scratch,
;   NOT an argument slot. Callee may clobber A/X/Y and __rc2..__rc19.
;
; These routines use __rc3 as scratch where needed — legal (caller-saved
; pool). The hardware stack is balanced in every routine (jsr/rts pairs;
; no stray pha/pla).
;
; Compiled as a SEPARATE TU: mos-bbc-clang -fno-lto -c interop-asm.S,
; linked against C TUs at mixed optimisation levels (main -O0, cfuncs -O2,
; tu2 -Os). Hand-written assembly follows the same dialect as the platform
; bbc.S (integrated assembler, .zeropage markers).
;
; "Slash-star" sequences stay out of comments (integrated-assembler
; tokeniser quirk, M1 decimal-probe.S note).

        .zeropage __rc2
        .zeropage __rc3

        .section .text.asm_add2, "ax", @progbits
        .global asm_add2

; uint8_t asm_add2(uint8_t a, uint8_t x): returns a + x (uint8 wrap).
; Direction: C calls asm. 2-arg signature (A, X slots).
asm_add2:
        stx __rc3         ; scratch = x (caller-saved zp)
        clc
        adc __rc3         ; A = a + x
        rts

        .section .text.asm_sum3, "ax", @progbits
        .global asm_sum3

; uint8_t asm_sum3(uint8_t a, uint8_t x, uint8_t y): returns a + x + y.
; Reads the THIRD argument from __rc2 — the CC_MOS slot (NOT Y: Y is
; caller-saved scratch and carries nothing guaranteed at the call site).
; Proves the 3-arg convention in the C-calls-asm direction.
asm_sum3:
        stx __rc3         ; scratch = x
        clc
        adc __rc3         ; A = a + x
        clc
        adc __rc2         ; A = a + x + y
        rts

        .section .text.asm_call_c2, "ax", @progbits
        .global asm_call_c2

; uint8_t asm_call_c2(uint8_t v): v arrives in A (arg1 slot, set by the C
; caller per CC_MOS). Calls c_mul2 — defined in interop-cfuncs.c, compiled
; at -O2 in a separate TU — then adds 1. Direction: asm calls C, 1-arg.
asm_call_c2:
        jsr c_mul2        ; A = c_mul2(v)
        clc
        adc #$01
        rts

        .section .text.asm_call_c3, "ax", @progbits
        .global asm_call_c3

; uint8_t asm_call_c3(uint8_t a, uint8_t x, uint8_t y): the C caller has
; already placed a in A, x in X, y in __rc2 per CC_MOS — nothing to
; rearrange. Calls c_sum3 (interop-cfuncs.c, -O2 TU) and returns its
; result. Direction: asm calls C, 3-arg — validates the __rc2 slot in the
; asm-to-C direction too.
asm_call_c3:
        jsr c_sum3
        rts