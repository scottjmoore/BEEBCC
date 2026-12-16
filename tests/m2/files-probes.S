; BeebCC M2 — file error-path probes (IMPL#5b, fixture-local TU).
;
; Probe routines + data used by tests/m2/brkprobe.c (P1, no handler),
; brkprobe2.c (P2, candidate-handler variant) and osfind.c (OSFIND
; open/close + bad-syntax BRK candidates). Compiled as a SEPARATE TU
; (mos-bbc-clang -fno-lto -c), linked with the C fixtures — same pattern
; as rdch-probes.S / interop-asm.S.
;
; 1. brk_iflag(void) -> uint8 — status read via the php/pla trick (SP
;    net-zero). Returns the P byte; the I flag is BIT 2 (0x04) — bit 1
;    is Z (IMPL#5b run-2 correction: an earlier comment said "bit 1";
;    the measured IFLAG=30 (P1/osfind) vs 32 (P2) differ in Z only —
;    I=0 in every run, and the fixtures' cli gates now test 0x04).
;    BRK traps ONLY when I=0 — P2 and the osfind armed phases must
;    know (and set, if needed) the entry state before claiming BRK
;    coverage.
;
; 2. brk_osfile5(void) -> uint8 — the minimal OSFILE error call (the
;    IMPL#5b headline probe). A=5 (read catalogue) against the control
;    block filename "NOFILE" (absent from the fixture disc; DFS names
;    <=7 uppercase). NAUG:11680-11681: on DFS an OSFILE call "never
;    returns values of 0 or 2; instead a 'File not found' error is
;    returned" — mechanism undocumented (mos-bindings.md D6). This
;    probe MEASURES it: if the DFS error path returns, A carries
;    OSFILE's A; if it terminates/resets the machine, nothing returns
;    and the caller's post-call tokens are ABSENT from the capture
;    (the termination itself is the evidence, per the IMPL#5b brief).
;    Rescue protocol (used by P2): SP is saved (TSX/STX brk_sp_saved)
;    and brk_resume_addr is set to the post-call label, so the armed
;    candidate handler can longjmp back here with the stack at probe
;    entry — where the top of stack is the C caller's return address,
;    so the rts at brk_of5_resume returns correctly to main.
;
; 3. brk_osfind_syntax(uint8_t op) -> uint8 — same rescue protocol
;    around a raw OSFIND call (jsr osfind — the platform wrapper
;    tail-jumps to &FFCE; OSFIND's RTS returns here). The CR-terminated
;    filename pointer is passed via the brk_syn_name global (a plain
;    .data word — deliberately NOT via __rc2/__rc3, to avoid cross-TU
;    zeropage-symbol questions in fixture TUs). Used for the documented
;    bad-syntax BRK candidates (NAUG:11278-11281: "Not found error").
;
; 4. brk_handler — candidate BRK handler (installed by the fixtures via
;    BRKV &0202 while armed). Gates on brk_armed:
;      armed:   SEI; brk_hit++; SP <- brk_sp_saved; JMP (brk_resume_addr)
;               — longjmp back to the probe's post-call point. On
;               rescue, A/X/Y are NOT preserved (rescue semantics:
;               control returns; register values are garbage — the
;               fixtures never inspect them).
;      unarmed: restore A/Y + RTI (pass-through; X is NOT restored —
;               documented probe limitation; no unrelated BRK sources
;               are expected in this harness).
;
; 5. brk_cli / brk_sei — I-flag control helpers (BRK traps only when
;    I=0).
;
; Data: the OSFILE control block follows mos-bindings.md §5.1 (18 bytes:
; filename pointer lo/hi, load, exec, start/length, end/attributes —
; 4-byte fields LSB first; D4 derivation treats the address fields as
; 16-bit host addresses with top bytes &FF). Initialized in .data
; (c.ld/data.ld maps .data into the ram region; objdump -d does not
; disassemble non-exec sections, so the runner's NMOS scan stays clean).
;
; NMOS 6502 only: every mnemonic below is on the documented allowlist
; (php/pla, tsx/txs, inc abs, jmp (abs) indirect, pha/pla, rti, cli/sei).

	.section .text.brk_iflag, "ax", @progbits
	.global brk_iflag
brk_iflag:
	php
	pla
	rts

	.section .text.brk_cli, "ax", @progbits
	.global brk_cli
brk_cli:
	cli
	rts

	.section .text.brk_sei, "ax", @progbits
	.global brk_sei
brk_sei:
	sei
	rts

	.section .text.brk_osfile5, "ax", @progbits
	.global brk_osfile5
brk_osfile5:
	tsx
	stx brk_sp_saved
	lda #<brk_of5_resume
	sta brk_resume_addr
	lda #>brk_of5_resume
	sta brk_resume_addr+1
	ldx #<brk_fileblk
	ldy #>brk_fileblk
	lda #5
	jsr $FFDD
brk_of5_resume:
	rts

	.section .text.brk_osfile255, "ax", @progbits
	.global brk_osfile255
brk_osfile255:
	tsx
	stx brk_sp_saved
	lda #<brk_of255_resume
	sta brk_resume_addr
	lda #>brk_of255_resume
	sta brk_resume_addr+1
	ldx #<brk_fileblk
	ldy #>brk_fileblk
	lda #$FF
	jsr $FFDD
brk_of255_resume:
	rts

	.section .text.brk_osfind_syntax, "ax", @progbits
	.global brk_osfind_syntax
brk_osfind_syntax:
	; arg1 uint8_t op -> A (measured ABI slot rule); name pointer via
	; brk_syn_name (see header item 3).
	tsx
	stx brk_sp_saved
	lda #<brk_syn_resume
	sta brk_resume_addr
	lda #>brk_syn_resume
	sta brk_resume_addr+1
	ldx brk_syn_name
	ldy brk_syn_name+1
	jsr osfind
brk_syn_resume:
	rts

	.section .text.brk_handler, "ax", @progbits
	.global brk_handler
brk_handler:
	pha
	tya
	pha
	lda brk_armed
	beq brk_handler_pass
	; armed: longjmp back to the probe's post-call point.
	sei
	inc brk_hit
	ldx brk_sp_saved
	txs
	jmp (brk_resume_addr)
brk_handler_pass:
	pla
	tay
	pla
	rti

	.section .data
	.global brk_armed
	.global brk_hit
	.global brk_sp_saved
	.global brk_resume_addr
	.global brk_syn_name
brk_armed:
	.byte 0
brk_hit:
	.byte 0
brk_sp_saved:
	.byte 0
brk_resume_addr:
	.byte 0
	.byte 0
brk_syn_name:
	.byte 0
	.byte 0

	.global brk_fileblk
brk_fileblk:
	.word brk_fname			; +0/+1 filename pointer (LSB first;
					; .word emits the relocatable lo/hi
					; pair — `.byte <lbl` does NOT fold
					; for section symbols: R_MOS_ADDR8
					; out-of-range, measured IMPL#5b)
	.byte $00, $19, $FF, $FF	; +2..+5  load address &1900 (host, D4)
	.byte $00, $19, $FF, $FF	; +6..+9  execution address &1900
	.byte $00, $00, $00, $00	; +10..+13 start/length (op 5: DFS writes)
	.byte $00, $00, $00, $00	; +14..+17 end/attributes
brk_fname:
	.ascii "NOFILE"
	.byte $0D