; BeebCC M2 — OSRDCH measurement probes (IMPL#4, fixture-local TU).
;
; Two probe routines used by tests/m2/osrdch.c to answer questions the C
; contract cannot express. Compiled as a SEPARATE TU (mos-bbc-clang
; -fno-lto -c), linked with osrdch.c — same pattern as interop-asm.S.
;
; 1. cnpv_count(id) — CNPV buffer-content count (NAUG §9.3, 5759-5790).
;    The CNPV vector lives at &22E and holds a ROUTINE address. The NMOS
;    6502 has NO JSR-indirect (assembler-verified 2026-12-16:
;    "instruction requires: Feature65CE02") — so the call is emulated:
;    push the return address manually (hi first, lo on top — RTS pulls lo
;    then hi), then JMP ($022E) absolute-indirect (the same form the ROM
;    stubs use, e.g. OSWRCH's 6C 0E 02), and convert the XY count result
;    into the uint16_t return (A = lo, X = hi — measured ABI A2).
;    RETURN-ADDRESS BIAS (MEASURED, beebjit instruction trace 2026-12-16,
;    artifacts/m2/diag-*): NMOS 6502 (and beebjit's verified model) push
;    (return address − 1) via JSR — JSR stores PC+2, i.e. the last byte of
;    the 3-byte instruction — and RTS pulls the pair and ADDS 1. Proof
;    from the MOS's own code in the trace: OSBYTE &0F's flush does
;    JSR $E73B (pushes $E1CD = return $E1CE − 1) ... JMP ($022E) ... CNPV
;    ... RTS -> lands at $E1CE exactly. So the manual push below MUST be
;    (cnpv_ret − 1): the first IMPL#4 run pushed cnpv_ret itself, RTS
;    landed at cnpv_ret+1, executed the $72 operand byte of `sty $72` as
;    an opcode -> KIL (beebjit: "entering KIL state, pc $2332 opcode
;    $72"). The #>(lbl-1)/#<(lbl-1) immediates emit R_MOS_ADDR16_HI/LO
;    with addend −1 (linker-verified: lda #>(probe_tgt-1) resolved to
;    the hi/lo of probe_tgt−1).
;    Entry per NAUG §9.3: X = buffer id, V=0 (count operation), C=0
;    (count contents, not free space). Exit: XY = count; V/C preserved;
;    A undefined.
;    Buffer ids per NAUG §9.1 (5698-5708): keyboard=0, RS423 input=1,
;    RS423 output=2, printer=3, sound 0-3=4-7, speech=8. (The OSBYTE &80/
;    &98 X=&FF/&FE encoding is a separate, unreconciled scheme — D12; the
;    fixture prefers CNPV, which is unambiguous.)
;
; 2. rdch_xyclob(void) — OSRDCH clobber probe (V4, NAUG §6.2.6 claims
;    "X and Y are preserved; N, V and Z are undefined"). Preloads
;    X=$AA, Y=$BB, calls OSRDCH via JSR $FFE0, then returns the
;    post-call register values + carry as a uint32 (measured return
;    pool A2: A = byte0, X = byte1, __rc2 = byte2, __rc3 = byte3):
;      byte0 = X after the call  (XPRES iff == $AA)
;      byte1 = Y after the call  (YPRES iff == $BB)
;      byte2 = 1 if carry was set (C=1 = not read due to an error),
;              0 if clear (valid read)
;      byte3 = 0
;    REGIME-INDEPENDENT: in the BLOCKING regime the paced typed input
;    guarantees a character; in the IMMEDIATE regime OSRDCH returns
;    C=1 without one — either way X/Y preservation and the carry are
;    recorded, so the probe answers V4 under both D1 outcomes.
;    N/V/Z are documented undefined — not probed. The interrupt flag is
;    not observable without inline asm; documented as not measured.
;
;    IMPL#4 correction (run-2): the run-1 probe pushed THREE bits
;    (C,X,Y) and popped them into __rc2/X/A — the wrong slots (byte2
;    received the Y-bit, byte0 the C-bit), which would have reported
;    XCLOB/YCLOB unconditionally. Run 1 crashed at cnpv_count before
;    reaching it, so the bug was caught by review, never by a run.
;
; Stack discipline: balanced in both routines — the manual push in
; cnpv_count is consumed by the CNPV routine's RTS; rdch_xyclob's
; single pha/pla pair is net zero. The hardware stack is shared with
; MOS (bbc.S header): balanced use is legal; the routines never assume
; it empty. __rc2/__rc3 used as result slots — legal (caller-saved
; pool, ABI §1 save classes: __rc2..__rc19 caller-saved; __rc0/__rc1
; and __rc20..__rc31 callee-saved — untouched here).
;
; Assembler dialect: same as the platform bbc.S (integrated assembler).
; Verified 2026-12-16: local labels (.name) work; #>lbl/#<lbl emit
; link-time relocations (R_MOS_ADDR16_HI/LO) and resolve correctly at
; link; jsr indirect is NOT available (NMOS 6502 — hence the emulation
; above); jmp ($022E) absolute-indirect IS available and legal.

	.zeropage __rc2
	.zeropage __rc3

	.section .text.cnpv_count, "ax", @progbits
	.global cnpv_count

; uint16_t cnpv_count(uint8_t id): count the contents of the buffer.
; Argument id arrives in A (uint8 slot); moved to X per the CNPV entry.
cnpv_count:
	tax             ; X = id (arg in A)
	clv             ; V=0 -> count operation (not purge)
	clc             ; C=0 -> count contents (not free space)
	lda #>(cnpv_ret-1)
	pha             ; push return address: hi first...
	lda #<(cnpv_ret-1)
	pha             ; ...lo on top (RTS pulls lo, then hi, then +1:
	                ; NMOS convention — RTS lands at cnpv_ret, NOT
	                ; cnpv_ret+1; see header BIAS note, measured)
	jmp ($022E)     ; CNPV vector: JMP absolute-indirect
cnpv_ret:
	sty __rc2       ; hi byte of count -> scratch (caller-saved)
	txa             ; A = lo byte
	ldx __rc2       ; X = hi byte -> uint16_t return (A = lo, X = hi)
	rts

	.section .text.rdch_xyclob, "ax", @progbits
	.global rdch_xyclob

; uint32_t rdch_xyclob(void): OSRDCH clobber probe (see header — regime-
; independent; byte0 = X_left, byte1 = Y_left, byte2 = carry, byte3 = 0).
rdch_xyclob:
	ldx #$AA
	ldy #$BB
	jsr $FFE0        ; OSRDCH: A=char (unused), C=status, X/Y as MOS left
	bcs .xc_set      ; carry extraction — bcs/lda/jmp/sta leave X/Y alone
	lda #$0
	jmp .xc_acc
.xc_set:
	lda #$1
.xc_acc:
	sta __rc2        ; byte2 = carry bit
	lda #0
	sta __rc3        ; byte3 = 0 — set BEFORE A is loaded with X_left.
	                ; IMPL#4 run-2 bug (fixed): the old ordering did
	                ; `lda #0; sta __rc3` AFTER the final pla, clobbering
	                ; A (= byte0) to 0 — the run-2 XCLOB/x=00 reading was
	                ; THIS bug, not a V4 fact. jsr $FFE0 and the carry
	                ; extraction do not touch __rc3, so early-set is safe.
	txa              ; A = X_left
	pha              ; [X_left] — hardware stack, balanced
	tya              ; A = Y_left (X untouched by tya)
	tax              ; X = Y_left (byte1)
	pla              ; A = X_left (byte0) — survives to rts
	rts