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
;    around a RAW OSFIND call (jsr $FFCE — OSFIND's RTS returns here).
;    CLOSE-OUT D1 FIX: formerly `jsr osfind` — the osfind WRAPPER
;    (bbc.S) loads X/Y from __rc2/__rc3 and tail-jumps, CLOBBERING this
;    probe's brk_syn_name X/Y setup before the MOS call (IMPL#5c
;    finding, QA#7-audited defect D1: OSFIND saw stale __rc2/__rc3
;    residue, never the fixture's name). Fixed in place to the raw-entry
;    pattern (identical to brk_osfind_name, item 8). The CR-terminated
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
	jsr $FFCE		; RAW entry — CLOSE-OUT D1 fix (was `jsr osfind`:
				; the wrapper clobbers X/Y from stale
				; __rc2/__rc3 before the MOS call; the probe's
				; name setup was dead — IMPL#5c finding, QA#7)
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

; ---------------------------------------------------------------------
; IMPL#5c ADDITIONS (appended — 5b's committed probes/data are UNTOUCHED;
; QA#7 audits them concurrently).
;
; 6. brk_of_blk (data word) + brk_osfile_op(uint8_t op) -> uint8 —
;    rescue protocol around a RAW OSFILE call (jsr $FFDD — NOT via the
;    osfile wrapper). op arrives in A (arg1 slot rule); the 18-byte
;    control-block pointer arrives via the brk_of_blk data word (same
;    cross-TU discipline as brk_syn_name — the probe deliberately does
;    NOT touch __rc2/__rc3). WHY RAW ENTRY: the osfile/osgpbp/osfind
;    WRAPPERS move X/Y from __rc2/__rc3, so a probe that sets X/Y and
;    then calls a wrapper has its setup CLOBBERED (IMPL#5c finding on
;    5b's brk_osfind_syntax: its ldx/ldy brk_syn_name is dead —
;    `jsr osfind` overwrites X/Y from stale __rc2/__rc3, so 5b's
;    SYN1/SYN2 name pointer was never the fixture's string; candidate
;    explanation for the SYN1 run-to-run instability, BRK+rescue h=01
;    vs plain h=11 — artifacts/m2/bjj-osfind-O0-2 vs -O0-3). 5b's
;    committed probe is left as-is for the director/QA; the raw-entry
;    form below is the corrected pattern. CLOSE-OUT UPDATE: brk_
;    osfind_syntax (item 3) has now been FIXED IN PLACE to this raw-
;    entry form (jsr $FFCE) per the M2 close-out brief (defect D1) —
;    the wrapper-clobber defect no longer exists in this TU.
;
; 7. brk_gpb_blk (data word) + brk_osgpbp_op(uint8_t op) -> uint8 —
;    same pattern around a RAW OSGBPB call (jsr $FFD1); the 13-byte
;    block pointer via brk_gpb_blk; op in A.
;
; 8. brk_osfind_name(uint8_t op) -> uint8 — CORRECTED OSFIND probe:
;    raw jsr $FFCE with X/Y loaded from brk_syn_name (no wrapper, no
;    clobber). Used by tests/m2/syn1rep.c (the SYN1 empty-name rate
;    measurement, IMPL#5c deliverable 4).
;
; Rescue semantics (unchanged from item 4): on a fired+armed BRK the
; handler longjmps to the post-call label with SP at probe entry;
; A/X/Y are NOT preserved — callers must not inspect the return
; value after a rescue (the hit counter is the signal).
; ---------------------------------------------------------------------

	.section .text.brk_osfile_op, "ax", @progbits
	.global brk_osfile_op
brk_osfile_op:
	tsx
	stx brk_sp_saved
	lda #<brk_ofop_resume
	sta brk_resume_addr
	lda #>brk_ofop_resume
	sta brk_resume_addr+1
	ldx brk_of_blk
	ldy brk_of_blk+1
	jsr $FFDD
brk_ofop_resume:
	rts

	.section .text.brk_osgpbp_op, "ax", @progbits
	.global brk_osgpbp_op
brk_osgpbp_op:
	tsx
	stx brk_sp_saved
	lda #<brk_gpop_resume
	sta brk_resume_addr
	lda #>brk_gpop_resume
	sta brk_resume_addr+1
	ldx brk_gpb_blk
	ldy brk_gpb_blk+1
	jsr $FFD1
brk_gpop_resume:
	rts

	.section .text.brk_osfind_name, "ax", @progbits
	.global brk_osfind_name
brk_osfind_name:
	tsx
	stx brk_sp_saved
	lda #<brk_ofn_resume
	sta brk_resume_addr
	lda #>brk_ofn_resume
	sta brk_resume_addr+1
	ldx brk_syn_name
	ldy brk_syn_name+1
	jsr $FFCE
brk_ofn_resume:
	rts

	.section .data
	.global brk_of_blk
	.global brk_gpb_blk
brk_of_blk:
	.byte 0
	.byte 0
brk_gpb_blk:
	.byte 0
	.byte 0