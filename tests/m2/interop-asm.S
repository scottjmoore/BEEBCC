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

; ---- freeze-prep P4: aggregate interop (ABI §1:66 asm-side [P] row;
; §3:106-108 residual "asm reading/writing C struct fields at packed
; offsets"). Measured boundary (discovery listings -O0/-O2 + .td):
; aggregates <=4 BYTES cross through the REGISTER POOL (scalarized:
; A/X/__rc2/__rc3 — by value AND by return); >=5 BYTES cross through a
; POINTER (RS1 = __rc2/__rc3 — by-value lowered to caller-managed memory;
; returns through the implicit hidden sret pointer, callee returns void).
; Every routine is stack-balanced (jsr/rts + PHA/PLA pairs net zero;
; the hardware stack is shared with MOS — never assumed empty, bbc.S
; header). IRQ caveat: same documented limitation as every M2 fixture
; (100 Hz sysVIA live; microsecond window; reentr.c P5-(a) note). ----

        .zeropage __rc4
        .zeropage __rc5

        .section .text.asm_agg4, "ax", @progbits
        .global asm_agg4

; uint8_t asm_agg4(struct agg4 x): C passes the 4-byte struct BY VALUE —
; measured: <=4 B aggregates scalarize into the register pool, fields at
; packed offsets 0..3 land in a=A, b=X, c=__rc2, d=__rc3. Returns
; a+b+c+d (adc chain is associative mod 256 — matches the C int-sum
; cast-back oracle). Scratch: __rc4 (caller-saved, legal).
asm_agg4:
        stx __rc4         ; scratch = b
        clc
        adc __rc2         ; A = a + c
        clc
        adc __rc4         ; A = a + c + b
        clc
        adc __rc3         ; A = a + b + c + d
        rts

        .section .text.asm_read_mk4, "ax", @progbits
        .global asm_read_mk4

; uint8_t asm_read_mk4(uint8_t v): calls c_mk4 (interop-cfuncs.c, -O2 TU)
; which RETURNS the 4-byte struct through the register pool (measured:
; <=4 B returns scalarize — A=byte0, X=byte1, __rc2=byte2, __rc3=byte3).
; Reads byte3 (packed offset 3) — the asm side READING a C struct field
; across the boundary (the §3:106-108 residual).
asm_read_mk4:
        jsr c_mk4         ; arg1 = A = v; returns pool A/X/__rc2/__rc3
        lda __rc3         ; byte3 (packed offset 3) = v+3 (uint8 wrap)
        rts

        .section .text.asm_agg4p, "ax", @progbits
        .global asm_agg4p

; uint8_t asm_agg4p(uint8_t v): builds struct {v, v+1, v+2, v+3} on the
; HARDWARE stack (PHA x4 — the proven stk_hw_sent geometry: PHA stores at
; &0100+SP then decrements, so after 4 pushes the bytes sit at
; &0100+SP+1..+4 with the FIRST pushed byte (d=v+3) at the HIGHEST
; address — push order d,c,b,a puts a at offset 0). Passes the pointer to
; c_agg4p through RS1 (__rc2 lo / __rc3 hi — the .td pointer rule:
; "pointers are preferentially assigned to imaginary registers so
; indirect addressing modes work without additional copying"). C reads
; the fields at packed offsets 0..3 through the pointer and sums.
; Balanced: 4 PHA / 4 PLA (net zero); the buffer sits ABOVE SP so nested
; calls (and any IRQ frame) push BELOW it — IRQ-safe (documented
; limitation). Scratch: __rc4 (caller-saved, legal).
asm_agg4p:
        sta __rc4         ; scratch = v (arg1 in A)
        clc
        lda __rc4
        adc #$03
        pha               ; push d = v+3 (lands at offset 3)
        clc
        lda __rc4
        adc #$02
        pha               ; push c = v+2 (offset 2)
        clc
        lda __rc4
        adc #$01
        pha               ; push b = v+1 (offset 1)
        lda __rc4
        pha               ; push a = v     (offset 0)
        tsx               ; X = SP (4 pushes below the call point)
        inx               ; X = SP+1 = buffer base (a's address)
        txa
        sta __rc2         ; pointer lo (RS1)
        lda #$01
        sta __rc3         ; pointer hi — page-1 fixed stack
        jsr c_agg4p       ; C reads fields through (__rc2),Y; sum in A
        tax               ; save result in X (the pops below clobber A)
        pla               ; pop a (balance)
        pla               ; pop b
        pla               ; pop c
        pla               ; pop d
        txa               ; A = result
        rts

        .section .text.asm_sret8, "ax", @progbits
        .global asm_sret8

; uint8_t asm_sret8(uint8_t v): calls c_mk8 which returns the 8-byte
; struct (>4 B pool) through the IMPLICIT HIDDEN POINTER ARGUMENT (sret;
; .td: "Aggregate types are returned by a pointer passed as an implicit
; first argument. The resulting function returns void"; RS1 =
; __rc2/__rc3). The asm CALLER allocates the destination on the SOFTWARE
; stack (SWSP -= 8 — the caller-managed memory C callers use, verified
; from the -O0/-O2 call-site listings) and passes its pointer in
; __rc2/__rc3. Reads v[7] at packed offset 7 through the pointer — the
; asm side reading a C-written struct field (the §3:106-108 residual).
; Arithmetic notes: SBC with sec computes A-M (borrow into C when A<M);
; the SWSP restore uses clc+adc so the carry propagates into the hi byte.
; __rc2/__rc3 are CALLER-SAVED (RS1) — the callee may clobber them, so
; the read-back pointer is recomputed from SWSP (RS0 callee-saved,
; intact across the call) via __rc4/__rc5 scratch.
; TAIL/ARG ORDER (the bisect lessons — same bug class as the stk_hw_sent
; A-clobber, hit twice): (1) run-1: every A-modifying side effect must
; complete BEFORE the final A load, or A at rts is wrong — the SWSP
; restore loads A twice, so it runs FIRST and the field read (the return
; value) is the LAST instruction before rts; reading the buffer after
; the restore is safe (the bytes are still there — no call between —
; and the handler never touches software-stack memory). (2) run-2
; bisect (debug harness, /tmp): the saved argument (pla) must be the
; LAST load before the jsr — the RS1 pointer staging loads A twice, and
; c_mk8 then received A=SWSP-hi instead of v. Fixed by moving the pla
; after the pointer staging.
; Balanced: SWSP -= 8 / += 8 (RS0 managed by the caller — this routine
; IS the caller); the pha/pla save of v nets zero; no stray hardware-
; stack bytes.
asm_sret8:
        pha               ; save v (arg1 in A)
        sec
        lda __rc0
        sbc #$08          ; SWSP lo -= 8 (borrow into C if lo < 8)
        sta __rc0
        lda __rc1
        sbc #$00          ; SWSP hi -= borrow (1-C adjustment)
        sta __rc1         ; SWSP -= 8 (allocate 8 bytes)
        lda __rc0
        sta __rc2         ; pointer lo (RS1)
        lda __rc1
        sta __rc3         ; pointer hi
        pla               ; A = v — LAST before the jsr: the pointer
                          ; staging above loads A twice (run-2 bisect:
                          ; c_mk8 received A=SWSP-hi, not v — the same
                          ; A-clobber bug class as the stk_hw_sent tail,
                          ; this time on the ARGUMENT side)
        jsr c_mk8         ; callee writes 8 bytes through (__rc2),Y
        lda __rc0         ; buffer lo (SWSP intact — RS0 callee-saved)
        sta __rc4         ; read-back pointer scratch
        lda __rc1
        sta __rc5
        clc
        lda __rc0
        adc #$08          ; SWSP lo += 8 (carry into C if lo wraps)
        sta __rc0
        lda __rc1
        adc #$00          ; SWSP hi += carry
        sta __rc1         ; SWSP += 8 (restore — clobbers A, so it runs
                          ; BEFORE the final field read)
        ldy #$07
        lda (__rc4),y     ; v[7] (packed offset 7) = v+7 — A set LAST
        rts

        .section .text.asm_agg8, "ax", @progbits
        .global asm_agg8

; uint8_t asm_agg8(struct agg8 x): C passes the 8-byte struct BY VALUE —
; measured: >4 B aggregates pass a POINTER (RS1 = __rc2/__rc3; the
; caller copies to caller-managed memory and passes its pointer —
; verified from the -O0/-O2 call-site listings). Reads v[7] at packed
; offset 7 through the pointer (packed data model, ABI §5 [M]).
asm_agg8:
        ldy #$07
        lda (__rc2),y
        rts