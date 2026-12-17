; BeebCC M2 — stack direction/alignment probe routines (freeze-prep P2;
; ABI §1 "Stack direction / alignment" [P residual] row; PLAN §6:165
; "Budget page-one return addresses, nested MOS calls and interrupt
; headroom separately from the RAM-based C stack. Measure both with
; debug instrumentation").
;
; Companion TU for tests/m2/stkprobe.c (runner: tests/m2/run-m2-stack.sh).
; Same dialect as the platform bbc.S / osword-probes.S (integrated
; assembler); compiled -fno-lto -c and linked with stkprobe.c.
;
; 1. stk_sp(void) -> uint8 — hardware SP index at the call point.
;    TSX/TXA/rts leaf (the brk_sp pattern, exitbrk-probes.S). Used for:
;    SP at main entry (cross-reference the run-4 reentr fixture's
;    HWSP=&F1 — same shape, different fixture) and per-recursion-depth
;    hardware SP (the JSR/RTS per-frame cost, PLAN §6:165).
;
; 2. stk_hw_sent(void) -> uint32 — hardware-stack DIRECTION + ADDRESSING
;    measurement (run-2 fix: geometry + A-clobber):
;      - push sentinels $41,$42,$43 (PHA — the push direction is the
;        measurement, not the assumption: descending is the 6502
;        architecture claim under test);
;      - TSX: SP index. GEOMETRY: PHA stores at &0100+SP then DECREMENTS
;        SP, so after the pushes SP points BELOW the pushed bytes — the
;        sentinels live at &0100+SP+1/+2/+3 (run-1 measured this: reading
;        +0/+1/+2 found junk + the top two sentinels, proving the
;        geometry);
;      - re-read the three bytes at &0100+SP+1/+2/+3 via zp-staged
;        ABSOLUTE-INDIRECT addressing (__rc4/__rc5 = lo/hi of the &01xx
;        target — caller-saved scratch, legal inside the callee; the
;        platform map fixes __rc0..__rc31 at &70..&8F via imag-regs.ld,
;        so __rc4=&74/__rc5=&75 are the consecutive pair the indirect
;        mode requires — the runner verifies adjacency from the symbol
;        table before trusting the read);
;      - the read path (staged &01xx pointer) is INDEPENDENT of the push
;        path (PHA): sentinel agreement proves PHA/PLA storage location
;        = &0100+SP (page-1 fixed; docs/hwsp-adjudication.md §3 — the
;        6502 hardware stack can NEVER write page 0);
;      - A-CLOBBER FIX (run-1 measured: the tail discard PLAs each load
;        A, so A=SP set before them was overwritten with the last-popped
;        sentinel $41): SP is stashed into __rc5 AFTER the read loop
;        (the pointer-hi duty of __rc5 is done by then) and reloaded into
;        A only AFTER all six PLAs;
;      - balanced: 6 PHA / 6 PLA (3 sentinels + 3 read-backs); the
;        stream continuing after the call (STK-DONE present) proves the
;        balance on target.
;    Return pool (uint32, measured convention — osword-probes.S wrd_*;
;    caller extraction verified from the -fno-lto -S listing + disassembly):
;      byte0=A = SP index (loaded LAST, after all PLAs — immune to the
;      discard-PLA clobber), byte1=X = r0 = [&0100+SP+1] (top),
;      byte2=__rc2 = r1 = [+2], byte3=__rc3 = r2 = [+3].
;
; Stack discipline: balanced (jsr/rts + PHA/PLA pairs net zero). The
; hardware stack is shared with MOS — never assumed empty (bbc.S header).
; IRQ caveat (documented limitation, same profile as every M2 fixture):
; the 100 Hz sysVIA timer fires asynchronously; a mid-probe IRQ would
; move SP between TSX and the PLA balance — the fixtures' microsecond
; window + the run-3/run-4 stable &F1 precedent make this a recorded
; risk, not a design flaw (reentr.c P5-(a) note). No SEI is used: the
; escape/scan machinery relies on live IRQs and the fixtures never
; disable them (documented convention).
;
; NMOS 6502 only: lda/sta/pha/pla/tsx/txa/tax/iny/jsr/rts all on the
; documented allowlist; ($xx),Y is a documented NMOS addressing mode.
; Assembler dialect: same as the platform bbc.S (.zeropage markers bind
; the imag-regs symbols — NO new zp allocation; the zp region stays
; empty, __rc31=&8f assert intact).

	.zeropage __rc2
	.zeropage __rc3
	.zeropage __rc4
	.zeropage __rc5

	.section .text.stk_sp, "ax", @progbits
	.global stk_sp

; uint8_t stk_sp(void): hardware SP index at the call point.
stk_sp:
	tsx
	txa
	rts

	.section .text.stk_hw_sent, "ax", @progbits
	.global stk_hw_sent

; uint32_t stk_hw_sent(void): push $41/$42/$43, TSX, re-read &0100+SP+1/
; +2/+3 via the staged pointer, balanced pop. Return pool: byte0=A SP
; (loaded after all PLAs), byte1=X r0, byte2 __rc2 r1, byte3 __rc3 r2.
stk_hw_sent:
	lda #$41
	pha
	lda #$42
	pha
	lda #$43
	pha
	tsx             ; X = SP index (3 pushes below the call point)
	txa
	sta __rc4       ; stage pointer lo (caller-saved scratch __rc4/__rc5)
	lda #$01
	sta __rc5       ; stage pointer hi — page-1 fixed stack (adjudication)
	ldy #$01        ; sentinels at SP+1/+2/+3 (PHA stores at &0100+SP then
	                ; decrements — SP points BELOW the pushed bytes)
	lda (__rc4),Y   ; r0 = [&0100+SP+1] = last pushed = $43 (top)
	pha             ; read-back r0
	iny
	lda (__rc4),Y   ; r1 = [&0100+SP+2] = $42
	pha             ; read-back r1
	iny
	lda (__rc4),Y   ; r2 = [&0100+SP+3] = $41
	pha             ; read-back r2
	txa             ; A = SP (X untouched)
	sta __rc5       ; stash SP (the pointer-hi duty of __rc5 is done)
	pla             ; A = r2 ($41)
	sta __rc3       ; byte3 = r2
	pla             ; A = r1 ($42)
	sta __rc2       ; byte2 = r1
	pla             ; A = r0 ($43)
	tax             ; byte1 = X = r0
	pla             ; discard sentinel (each PLA loads A)
	pla
	pla             ; A = $41 after the last discard — clobbered, but
	                ; A is reloaded LAST, below
	lda __rc5       ; byte0 = A = SP index — immune to the discard-PLA
	                ; clobber (the run-1 A=41 measurement proved the bug)
	rts