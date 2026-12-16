; BeebCC M2 — OSWORD measurement probes (IMPL#OSWORD, fixture-local TU).
;
; Probe routines + data used by tests/m2/osword.c to answer questions the
; C contract cannot express. Compiled as a SEPARATE TU (mos-bbc-clang
; -fno-lto -c), linked with osword.c — same pattern as rdch-probes.S /
; files-probes.S.
;
; 1. wrd_cnpv(id) -> uint16 — CNPV buffer-content count. PATTERN COPIED
;    from rdch-probes.S cnpv_count (IMPL#4) — rdch-probes.S is another
;    fixture's TU and is NOT modified; the copy keeps this fixture
;    self-contained. Return-address bias (MEASURED, IMPL#4 trace): the
;    manual push must be (ret-1) — JSR stores PC+2 and RTS adds 1.
;    Entry per NAUG §9.3: X = buffer id, V=0 (count), C=0 (count
;    contents). Exit: XY = count; A undefined. Buffer ids per NAUG
;    §9.1: keyboard=0, RS423 input=1, RS423 output=2, printer=3.
;
; 2. wrd_osword_cy(op, blo, bhi) -> uint16 — the &00 call route for the
;    A-phases: calls the osword_ex WRAPPER (the binding — exercised
;    end-to-end) with the block pointer in __rc2/__rc3, then packs
;      lo = Y_left  (the &00 line length — a documented result, NAUG
;                   §6.2.8 "Y contains line length, including carriage
;                   return if used", that the wrapper does NOT return)
;      hi = the wrapper's carry conversion (1 = C=1 ESCAPE-terminated,
;                   0 = C=0 RETURN-terminated).
;    Args (measured 8-bit slot rule): A = op, X = blo, __rc2 = bhi.
;    Register note: &00 entry REQUIRES X/Y = the block pointer, so no
;    arbitrary sentinels are possible — the block pointer IS the
;    observation baseline (the fixture compares exit vs entry, see the
;    P-probes below).
;
; 3. wrd_osword_raw(op) -> uint32 — RAW-entry preservation probe (the
;    ABI §1 feed): jsr $FFF1 (RAW OSWORD entry, NOT via the wrapper:
;    pure MOS behaviour, no wrapper influence). Entry:
;    A = op, X = lo(wrd_blk), Y = hi(wrd_blk). Exit record, measured
;    uint32 return pool A2 (A = byte0, X = byte1, __rc2 = byte2,
;    __rc3 = byte3):
;      byte0 = A_left, byte1 = X_left, byte2 = Y_left, byte3 = carry.
;    XPRES iff byte1 == lo(wrd_blk); YPRES iff byte2 == hi(wrd_blk) —
;    the fixture derives those tokens. Preservation across OSWORD is
;    NOT documented (NAUG:4508-4509); the MRM "preserved registers all"
;    claim is the 80186 second-processor call — NOT transferred here.
;
; 4. wrd_osword_wrk(op) -> uint32 — preservation across the osword
;    WRAPPER (tail-jmp): the probe sets __rc2/__rc3 = wrd_blk (the
;    wrapper's pointer source) and jsr osword — the tail jump makes the
;    jsr/rts balanced (MOS's RTS returns here). Same byte pool as item 3.
;    op arrives in A (arg1, uint8 slot) and the wrapper passes A through
;    as the call number — pha/pla keeps op across the slot stores (run-4
;    measured the op-clobber: without it MOS got op=&29, NAUG:4511-4515).
;
; 5. wrd_osword_exw(op) -> uint32 — preservation across the osword_ex
;    wrapper (jsr/rts): post-call A = A_left (the wrapper never touches
;    A after its jsr), X = the carry conversion (0/1 — by design, NOT a
;    MOS value; the fixture checks byte1 == byte3 for conversion
;    consistency), Y = Y_left, C = the MOS exit carry (bcs/pla/ldx do
;    not modify it). Same byte pool. op preservation: same pha/pla fix
;    as item 4 (osword_ex passes A through too).
;
; Stack discipline: every routine is balanced — the manual push in
; wrd_cnpv is consumed by the CNPV routine's RTS; the pha/pla pairs are
; net zero. (Run-3 P-crash root cause was exactly a violation of this
; rule in wrd_osword_raw/wrd_osword_wrk — pha x3 / pla x2, net +1 — the
; tails were repaired to the uniform pha-once/pla-once pattern; trace
; proof: artifacts/m2/m2-diag-osword-p-trace-excerpt.txt.) The hardware
; stack is shared with MOS (bbc.S header): balanced use is legal; the
; routines never assume it empty. __rc2/__rc3 used as result slots —
; legal (caller-saved pool). The probes deliberately do NOT keep live
; state in __rc2/__rc3 across the calls (caller-saved — garbage after).
;
; Data: wrd_buf (16 bytes, zero-filled .data — the fixture pre-fills
; 0xEE before each probe call to prove the write extent) and wrd_blk
; (5-byte &00 block: .word wrd_buf buffer pointer — .word emits the
; relocatable lo/hi pair, the files-probes.S brk_fileblk pattern; max
; 16; min 0; max-char &FF). wrd_bp is a .data word holding the wrd_blk
; address for ldx/ldy (the `.byte <lbl` immediate does NOT fold for
; section symbols — files-probes.S measured note).
;
; NMOS 6502 only: every mnemonic is on the documented allowlist
; (pha/pla, bcs, lda/sta/ldx/ldy, tax/txa/tya, jsr, jmp abs-indirect,
; rts, clc/clv). Assembler dialect: same as the platform bbc.S.

	.zeropage __rc2
	.zeropage __rc3

	.section .text.wrd_cnpv, "ax", @progbits
	.global wrd_cnpv

; uint16_t wrd_cnpv(uint8_t id): count the contents of the buffer.
; Argument id arrives in A (uint8 slot); moved to X per the CNPV entry.
wrd_cnpv:
	tax             ; X = id (arg in A)
	clv             ; V=0 -> count operation (not purge)
	clc             ; C=0 -> count contents (not free space)
	lda #>(wrd_cnpv_ret-1)
	pha             ; push return address: hi first...
	lda #<(wrd_cnpv_ret-1)
	pha             ; ...lo on top (RTS pulls lo, then hi, then +1:
	                ; NMOS convention — lands at wrd_cnpv_ret exactly)
	jmp ($022E)     ; CNPV vector: JMP absolute-indirect
wrd_cnpv_ret:
	sty __rc2       ; hi byte of count -> scratch (caller-saved)
	txa             ; A = lo byte
	ldx __rc2       ; X = hi byte -> uint16_t return (A = lo, X = hi)
	rts

	.section .text.wrd_osword_cy, "ax", @progbits
	.global wrd_osword_cy

; uint16_t wrd_osword_cy(uint8_t op, uint8_t blo, uint8_t bhi):
; calls the osword_ex wrapper; returns lo = Y_left, hi = carry conv.
wrd_osword_cy:
	pha             ; [op] — A must survive the slot shuffle (op is arg1)
	ldy __rc2       ; Y = bhi (arg3 slot)
	stx __rc2       ; __rc2 = blo (X arg) — the wrapper's lo source
	sty __rc3       ; __rc3 = bhi — the wrapper's hi source
	pla             ; A = op
	jsr osword_ex   ; wrapper: ldx __rc2, ldy __rc3, jsr $FFF1, C->X;
	                ; its rts returns here (jsr-balanced)
	; exit: A = A_left, X = 0/1 (carry conversion), Y = Y_left,
	; C = the MOS exit carry (bcs/tya do not modify it)
	tya             ; A = Y_left (lo byte of the return)
	rts             ; X already holds the conversion (hi byte)

	.section .text.wrd_osword_raw, "ax", @progbits
	.global wrd_osword_raw

; uint32_t wrd_osword_raw(uint8_t op): RAW-entry preservation probe.
; TAIL FIX (run-3 P-phase crash root cause — trace-proven, see
; artifacts/m2/m2-diag-osword-p-trace-excerpt.txt window c): the old tail
; did pha/pla/pha/pla/tax/pla — pha x3 vs pla x2 (NET +1 push): X_left was
; pushed twice and popped twice, A_left was NEVER popped, so the RTS
; consumed A_left as the return address -> PC=garbage -> runaway. Balanced
; tail: pha once (A_left saved across the carry conversion), pla once at
; exit; pha/bcs/lda/jmp/sta/sty/pla never touch X, so X_left lands in
; byte1 as designed.
wrd_osword_raw:
	ldx wrd_bp      ; X = lo(wrd_blk) — the block pointer IS the entry
	ldy wrd_bp+1    ; Y = hi(wrd_blk) (and the observation baseline)
	jsr $FFF1       ; RAW OSWORD entry — not via the wrapper
	; exit: A = A_left, X = X_left, Y = Y_left, C = carry (MOS clobbers
	; X/Y — measured run-3 trace window c: X 4D->00, Y 29->04, C=0)
	pha             ; [A_left] — saved across the carry conversion
	bcs .wrr_cs
	lda #$0
	jmp .wrr_cc
.wrr_cs:
	lda #$1
.wrr_cc:
	sta __rc3       ; byte3 = carry
	sty __rc2       ; byte2 = Y_left
	pla             ; A = A_left (byte0); X = X_left (byte1) intact
	rts             ; stack balanced: jsr/rts pair + pha/pla pair

	.section .text.wrd_osword_wrk, "ax", @progbits
	.global wrd_osword_wrk

; uint32_t wrd_osword_wrk(uint8_t op): preservation across the osword
; wrapper (tail-jmp — jsr/rts balanced through the tail jump).
; TAIL FIX (run-3): the old tail was pha x3 / pla x2 (net +1 — RTS
; consumed A_left -> PC=garbage -> the run-3 P-phase crash); replaced with
; the balanced pha-once/pla-once pattern.
; OP FIX (run-4 — P2 was INVALID, MEASURED): the wrapper passes A through
; to &FFF1 as the call number (osword: ldx __rc2, ldy __rc3, jmp $FFF1 —
; NAUG:4502 "A = call number"), so op (arg1, uint8 slot = A) MUST survive
; the __rc2/__rc3 stores. Run-4's wrk clobbered A with hi(wrd_blk) -> MOS
; received op=&29 (unknown -> NAUG:4511-4515 paged-ROM service path) and
; returned immediately with a=29 x=FF y=29 c=00, NO input consumed — the
; P2 "PRES" line was never read and the queue misaligned (A4 consumed a
; PRES meant for P2/P3). pha/pla around the stores — the same pattern as
; wrd_osword_cy's "A must survive the slot shuffle".
wrd_osword_wrk:
	pha             ; [op] — A = op (arg1) must survive the slot shuffle
	lda wrd_bp      ; the wrapper's pointer source: __rc2/__rc3
	sta __rc2
	lda wrd_bp+1
	sta __rc3
	pla             ; A = op — the wrapper passes A through to &FFF1
	jsr osword      ; wrapper: ldx __rc2, ldy __rc3, jmp $FFF1; MOS's
	                ; RTS pops THIS jsr's return address -> back here
	pha             ; [A_left] — saved across the carry conversion
	bcs .wwr_cs
	lda #$0
	jmp .wwr_cc
.wwr_cs:
	lda #$1
.wwr_cc:
	sta __rc3       ; byte3 = carry
	sty __rc2       ; byte2 = Y_left
	pla             ; A = A_left (byte0); X = X_left (byte1) intact
	rts             ; stack balanced

	.section .text.wrd_osword_exw, "ax", @progbits
	.global wrd_osword_exw

; uint32_t wrd_osword_exw(uint8_t op): preservation across the osword_ex
; wrapper. byte1 = the wrapper's carry conversion (fixture checks
; byte1 == byte3 for conversion consistency).
; TAIL: the OLD exw tail was already balanced (pha/pla/tax/pla) — replaced
; with the same uniform balanced pattern as raw/wrk for consistency;
; X(conv) survives untouched to byte1.
; OP FIX (run-4): identical op-clobber as wrk — osword_ex also passes A
; through to &FFF1 as the call number (ldx __rc2, ldy __rc3, jsr
; $FFF1); run-4's P3 measured op=&29 (a=29, no input consumed). pha/pla
; around the stores preserves op.
wrd_osword_exw:
	pha             ; [op] — A = op (arg1) must survive the slot shuffle
	lda wrd_bp
	sta __rc2
	lda wrd_bp+1
	sta __rc3
	pla             ; A = op — the wrapper passes A through to &FFF1
	jsr osword_ex   ; exit: A = A_left, X = 0/1 (conv), Y = Y_left,
	                ; C = MOS exit carry (pha/bcs/pla/ldx preserve it)
	pha             ; [A_left] — saved across the carry conversion
	bcs .wew_cs
	lda #$0
	jmp .wew_cc
.wew_cs:
	lda #$1
.wew_cc:
	sta __rc3       ; byte3 = carry
	sty __rc2       ; byte2 = Y_left
	pla             ; A = A_left (byte0); X = conv (byte1) intact
	rts             ; stack balanced

	.section .data
	.global wrd_buf
	.global wrd_blk
	.global wrd_bp

wrd_buf:            ; 16-byte input buffer (fixture pre-fills 0xEE)
	.byte 0, 0, 0, 0, 0, 0, 0, 0
	.byte 0, 0, 0, 0, 0, 0, 0, 0

wrd_blk:            ; the &00 block (mos-bindings.md §7 / NAUG §6.2.8)
	.word wrd_buf   ; +0/+1 buffer pointer (relocatable lo/hi pair)
	.byte 16        ; +2 max line length
	.byte 0         ; +3 min acceptable character
	.byte $FF       ; +4 max acceptable character

wrd_bp:
	.word wrd_blk   ; data word: wrd_blk address (for ldx/ldy)