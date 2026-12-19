; BeebCC — minimal MOS service wrappers (M0 set).
;
; Calling convention (measured, artifacts/m0/platform-build.txt):
;  - arguments: A = low byte of first arg, X = low byte of second arg;
;  - return value: A (16-bit results use A/X or the stack — see ABI tests);
;  - callees may clobber A/X/Y and the zero-page __rc registers; the caller
;    saves live values around calls, so wrappers need not preserve them;
;  - the hardware stack (&0100-&01FF) is shared with MOS — wrappers must not
;    assume it is empty on entry.

.section .text.oswrch, "ax", @progbits
.global oswrch

; MOS OSWRCH (&FFEE): write the character in A to the current output stream.
; Tail jump: OSWRCH's RTS returns to our caller directly.
oswrch:
	jmp $FFEE

.section .text.osnewl, "ax", @progbits
.global osnewl

; MOS OSNEWL (&FFE7): emit CR + LF (newline) via OSWRCH (M1, PLAN.md §5
; step 3). Same tail-jump pattern as oswrch; same caller-saved ABI.
; Capture note: on the beebjit -terminal RS423 tap CR/LF are VDU cursor
; commands with known end-of-line artifacts (M0 finding) — see mos.h.
osnewl:
	jmp $FFE7

; M2 (PLAN.md §7): OSBYTE bindings. Entry address &FFF4 (NAUG §6.3.1);
; the BYTEV vector at &20A IS honoured at entry dispatch (&FFF4 =
; JMP ($020A) on BOTH os12 and MOS 3.20 — erratum 2026-12-19, review
; wave 2, bytes: docs/hardware/mos-vector-table.md; the earlier "NOT
; honoured" was wrong as a MOS-dispatch claim). What survives: the
; wrapper does not CHECK vector state (launcher caveat). C ABI (CC_MOS, pinned
; MOSCallingConv.td + measured call sites at -O0/-O2/-Os):
;   arg1 -> A, arg2 -> X, arg3 -> __rc2 (RC2). Y is caller-saved scratch,
;   NOT an argument slot — so the wrapper MUST load Y from __rc2 before
;   the MOS call (MOS expects parameters in A/X/Y).
.zeropage __rc2
.zeropage __rc3

.section .text.osbyte, "ax", @progbits
.global osbyte

; uint8_t osbyte(uint8_t a, uint8_t x, uint8_t y):
;   entry A=a, X=x, __rc2=y -> MOS: A=number, X=param1, Y=param2.
;   MOS exit PRESERVES A (NAUG §6.3.1) — the C uint8_t return is the call
;   number; results come back in X/Y. Use osbyte16 for those.
;   Tail jump: OSBYTE's RTS returns to our caller directly; hardware stack
;   untouched. Clobbers A/X/Y + caller-saved zp — per the ABI.
osbyte:
	ldy __rc2
	jmp $FFF4

.section .text.osbyte16, "ax", @progbits
.global osbyte16

; uint16_t osbyte16(uint8_t a, uint8_t x, uint8_t y):
;   same entry setup; returns the X/Y result pair as one uint16_t
;   (low byte = X, high byte = Y — NAUG §6.6.3/§12.2 for &83/&84/&85).
;   uint16_t return per the measured ABI: A = lo, X = hi.
;   __rc3 is scratch (caller-saved RC2/RC3 pool — legal to clobber).
;   jsr/rts pair is hardware-stack balanced; OSBYTE's own exit flags
;   (carry) pass through untouched but are not part of the C contract.
osbyte16:
	ldy __rc2
	jsr $FFF4
	sty __rc3
	txa
	ldx __rc3
	rts

; M2 (IMPL#4): OSRDCH bindings — read a character from the currently
; selected input stream. Entry address &FFE0 (NAUG §6.2.6; RDCHV vector
; &210 — the stub indirects through it, same direct-stub convention as
; oswrch/osnewl/osbyte). Exit: A = character; C=0 valid read, C=1
; "not read due to an error"; X/Y preserved; N/V/Z undefined; interrupt
; status preserved (may be enabled during the call).
;
; DESIGN — carry visibility: C is the documented error signal, but the
; carry flag is caller-saved and NOT part of the C contract (reachable
; only via inline asm). Two forms are therefore provided:
;   osrdch()    — tail jump; returns A only; carry is discarded. For
;                 callers that treat the input stream as a plain
;                 character source (and know its error mode).
;   osrdch_ex() — jsr/rts pair; converts C into the HIGH byte of a
;                 uint16_t return (A = lo = character, X = hi = 1 when
;                 C=1 else 0). No sentinel value: a bit-7 sentinel would
;                 collide with a legitimate 8-bit character; the return
;                 pair carries both values losslessly. pha/pla balanced
;                 (hardware stack is shared with MOS — net zero).
.section .text.osrdch, "ax", @progbits
.global osrdch

osrdch:
	jmp $FFE0

.section .text.osrdch_ex, "ax", @progbits
.global osrdch_ex

osrdch_ex:
	jsr $FFE0
	pha
	bcs .osrdch_ex_err
	pla
	ldx #0
	rts
.osrdch_ex_err:
	pla
	ldx #1
	rts

; M2 (IMPL#4): OSCLI binding — command line interpreter. Entry &FFF7
; (CLIV vector &208). NAUG §6.5: X and Y contain the address of the
; command string (X = LSB); the string MUST be terminated by CR (&0D).
; DESIGN — CR placement: the CALLER supplies the CR terminator; the
; wrapper does not scan or append (no strlen dependency, no side effect
; on the caller's buffer, exact control at the call site — recorded in
; mos.h). C argument: 16-bit pointer -> __rc2 = lo, __rc3 = hi
; (MEASURED at -O0/-Os call sites, IMPL#4 — the ABI draft A1 "uint16 ->
; A(lo)/X(hi)" slot rule does NOT hold for 16-bit arguments; the first
; run's "Bad string" from the CLI was exactly this mismatch: the wrapper
; read A/X and passed a garbage pointer). The wrapper moves __rc2 -> X
; (LSB per NAUG §6.5) and __rc3 -> Y, then tail-jumps.
; EXIT CAVEAT (NAUG:4550-4552): ALL registers and flags are undefined
; after OSCLI and "return may not occur in all cases" — the wrapper
; cannot guarantee anything post-call; C callers must never inspect
; flags after oscli() and must use only commands known to return.
.section .text.oscli, "ax", @progbits
.global oscli

oscli:
	lda __rc2
	tax
	ldy __rc3
	jmp $FFF7

; M2 (IMPL#5b): OSFIND bindings — open/close a disc file by name (the
; handle source for OSGBPB). Entry &FFCE (NAUG §16.1.6, 11245-11281;
; mos-bindings.md §2.1/§2.2/§6.3: FINDV vector &21C, stub JMP ($021C)
; — measured from os12.rom; ERRATUM 2026-12-19 (review wave 2): honoured
; at entry on os12, MOS 3.20 &FFCE = absolute JMP $FA1B (bytes:
; docs/hardware/mos-vector-table.md); the wrappers call the entry
; directly and do not inspect vector state (launcher caveat).
; Operations (A): 0 = close (Y=0 all files, Y=handle specific file);
; 64 = open for input; 128 = open for output (creates if absent);
; 192 = open for random access. Open: X,Y = CR-terminated filename
; address (X = LSB); the CALLER supplies the CR (oscli precedent — the
; wrapper does not scan or append).
; Return: A = file handle; A = 0 if the file could not be opened
; (NAUG:11267-11272). X,Y are PRESERVED — i.e. they still hold the
; ENTRY values (the filename bytes for an open), so X carries NO
; result information: the uint16 A(lo)/X(hi) return convention must NOT
; be applied here; both C forms return uint8_t (A = handle / close
; status). Flags: undocumented (NAUG) — never inspect after the call.
; BRK caveat (NAUG:11278-11281): a syntactically incorrect filename or
; a non-existent directory MAY execute a BRK with "Not found error"
; instead of returning — whether such a BRK is trapable/resumable on
; the target DFS/MOS pair is measured by tests/m2/brkprobe*.c and the
; osfind.c syntax phase (IMPL#5b); do not assume a return from that
; path. Hardware stack untouched (tail jump); A/X/Y + caller-saved zp
; clobbered per the ABI.
.section .text.osfind, "ax", @progbits
.global osfind

; uint8_t osfind(uint8_t op, const char *name):
;   arg1 (uint8) -> A (op already in A at entry — measured slot rule);
;   arg2 (16-bit pointer) -> __rc2 (lo) / __rc3 (hi) — the measured
;   pointer rule (IMPL#4 oscli precedent; verified against the
;   -fno-lto -S call-site listing, IMPL#5b runner section O).
;   Wrapper moves __rc2 -> X (LSB per NAUG), __rc3 -> Y, tail-jumps.
osfind:
	ldx __rc2
	ldy __rc3
	jmp $FFCE

; uint8_t osfind_close(uint8_t y): close operation (A=0) with the close
;   parameter in Y — y=0 closes ALL open files, y=handle closes that
;   file (NAUG via mos-bindings.md §6.3; effect verification needs
;   OSGBPB — IMPL#5c). arg1 (uint8) -> A = y; wrapper TAY (y -> Y),
;   LDA #0 (op = close), tail-jumps. X is don't-care for op 0.
.section .text.osfind_close, "ax", @progbits
.global osfind_close

osfind_close:
	tay
	lda #0
	jmp $FFCE

; M2 (IMPL#5c): OSFILE binding — whole-file load/save through the
; 18-byte control block (mos-bindings.md §5: entry &FFDD, FILEV &212,
; stub JMP ($0212) measured from os12.rom — ERRATUM 2026-12-19 (review
; wave 2): honoured at entry on os12, MOS 3.20 &FFDD = absolute JMP
; $FA2A (bytes: docs/hardware/mos-vector-table.md); the wrappers call
; the entry directly and do not inspect vector state). Entry: A = operation,
; X,Y = control-block address (X = LSB; NAUG:11013-11015). Operations
; (NAUG §5.2 / mos-bindings.md §5.2 table): 0 = save block of memory
; (returns file length + attributes), 1 = write catalogue information,
; 2 = write load address, 3 = write execution address, 4 = write
; attributes, 5 = read catalogue information, 6 = delete named file,
; 7 = create empty file of defined size ("new to the Master series"
; NAUG:11062 — model-b/DFS-0.9 support measured by tests/m2/osfile.c,
; discrepancy D8), 255 = load named file ("if XY+6 contains 0, use
; specified address" NAUG:11056 — rule ambiguous, measured, D4).
; Control block (18 bytes, D4-derived layout — the field map is
; MEASURED on target by the fixture): +0/+1 filename pointer (CR
; terminated — the CALLER supplies the CR, oscli/osfind precedent: no
; scanning, no appending), +2..+5 load address, +6..+9 execution
; address, +10..+13 start address or length, +14..+17 end address or
; file attributes (attribute byte at +14; NAUG:11032-11033); four
; 4-byte fields LSB first; host addresses as lo/hi with top bytes
; &FF &FF (MRM host-selection convention — the top bytes are part of
; the D4 measurement).
; Return (NAUG:11064-11074): A is UNDEFINED except after op 5 (A=0
; file not found, A=1 file found, A=2 directory found, A=&FF
; attribute set — ADFS only); X and Y are PRESERVED; other registers
; undefined; interrupts may be enabled during the call. Some
; operations update the control block (which fields — D4, measured).
; ERROR-PATH RULE (IMPL#5b measured, committed 2f60ab6): LOAD-class
; operations CAN DIE on DFS error paths — a DFS message ("File not
; found", "File open") + BRK/reset with NO return (A=255 on a missing
; name; a second open of a file with a live handle). The binding does
; NOT assume a return and does NOT install a handler: the optional
; BRK-handler/resume contract (save SP + resume address, handler at
; BRKV &0202, arm gate, CLI gate while I=0 is required for trapping,
; restore BRKV afterwards) is CALLER policy — documented in mos.h and
; demonstrated by tests/m2/osfile.c through the files-probes.S
; brk_handler pattern. Hardware stack untouched (tail jump); A/X/Y +
; caller-saved zp clobbered per the ABI.
.section .text.osfile, "ax", @progbits
.global osfile

; uint8_t osfile(uint8_t op, const void *block):
;   arg1 (uint8) -> A (op already in A at entry — measured slot rule);
;   arg2 (16-bit pointer) -> __rc2 (lo) / __rc3 (hi) — the measured
;   pointer rule (IMPL#4 oscli / IMPL#5b osfind precedent); the
;   wrapper moves __rc2 -> X (LSB per NAUG), __rc3 -> Y, tail-jumps.
;   The uint8_t return is ABI-uniform: for ops other than 5 it is NOT
;   a result (A undefined — NAUG); fixtures must not interpret it.
osfile:
	ldx __rc2
	ldy __rc3
	jmp $FFDD

; M2 (IMPL#5c): OSGBPB bindings — handle-based block I/O (mos-bindings
; .md §6: entry &FFD1, GBPBV &21A, stub JMP ($021A) — ERRATUM
; 2026-12-19 (review wave 2): honoured at entry on os12, MOS 3.20
; &FFD1 = absolute JMP $F9BE (bytes: docs/hardware/mos-vector-table.md);
; the wrappers do not inspect vector state). Entry: A = action, X,Y = 13-byte
; control-block address (X = LSB; NAUG:11181-11183). THE FILE HANDLE
; IS AT XY+0 OF THE BLOCK — NOT in a register (NAUG:11184; the
; "handle in a register" convention belongs to OSBGET/OSBPUT). Block
; (13 bytes): +0 handle (from OSFIND), +1..+4 memory address (4 bytes
; LSB first; host lo/hi + &FF &FF top bytes), +5..+8 number of bytes
; to transfer (4 bytes), +9..+12 sequential pointer value (4 bytes).
; Actions (NAUG 11200-11223): 1 = write bytes at the specified
; sequential pointer; 2 = append at the current pointer; 3 = read
; from a specified position; 4 = read from the current position
; (5-7 are Master/NFS-oriented; 8 = catalogue file names — not M2).
; Return (NAUG:11227-11230): A, X and Y are PRESERVED (A still holds
; the action number — it is NOT a result); C=0 = transfer completed,
; C=1 = transfer could NOT be completed. On C=1 the block is updated:
; +5..+8 = bytes NOT transferred, +1..+4 = next memory address due,
; +9..+12 = sequential-pointer value of the next byte due
; (NAUG:11232-11242; EOF-vs-error semantics measured by the fixture,
; discrepancy D10). The carry flag is caller-saved and NOT part of
; the C contract — osgpbp_ex converts it (osrdch_ex precedent).
; ERROR-PATH RULE: same as osfile — never assume a return from a DFS
; error path; the optional BRK-handler/resume contract is per mos.h.
.section .text.osgpbp, "ax", @progbits
.global osgpbp

; uint8_t osgpbp(uint8_t op, const void *block): tail jump; the carry
; is DISCARDED; the return is the preserved A = the action number
; (ABI uniformity — NOT a result; use osgpbp_ex whenever status
; matters).
osgpbp:
	ldx __rc2
	ldy __rc3
	jmp $FFD1

.section .text.osgpbp_ex, "ax", @progbits
.global osgpbp_ex

; uint16_t osgpbp_ex(uint8_t op, const void *block): carry visibility
; (osrdch_ex pattern): C is converted into the HIGH byte of the
; uint16_t return — lo = A (the preserved action number, NOT a
; result), hi = 1 when C=1 (transfer incomplete: the block was
; updated per NAUG:11232-11242) or 0 when C=0 (complete). jsr/rts
; balanced; pha/pla balanced (the hardware stack is shared with MOS —
; net zero); the conversion never branches on register arithmetic.
osgpbp_ex:
	ldx __rc2
	ldy __rc3
	jsr $FFD1
	pha
	bcs .osgpbp_ex_err
	pla
	ldx #0
	rts
.osgpbp_ex_err:
	pla
	ldx #1
	rts

; M2 (IMPL#OSWORD — the sixth and final §7 binding): OSWORD bindings —
; general parameterised MOS calls (mos-bindings.md §7; NAUG §6.3.2,
; 4493-4521). Entry &FFF1, indirected through WORDV &20C; ROM stub
; JMP ($020C) = 6C 0C 02 [NAUG:4493-4495; ROM] — measured on BOTH
; os12 and MOS 3.20: the vector IS honoured at entry on both (erratum
; 2026-12-19, review wave 2 — bytes: docs/hardware/mos-vector-table.md);
; the wrappers do not inspect vector state (launcher caveat). Entry registers: A = call number; X,Y = parameter-block
; address (X = LSB) [NAUG:4497-4506]. Return: parameters returned IN
; MEMORY at the same block address; register/flag preservation NOT
; documented [NAUG:4508-4509] — MEASURED by tests/m2/osword.c +
; osword-probes.S (this dispatch; the results feed ABI.md §1). Do NOT
; transfer MRM:5674-5681 "Flags undefined, preserved registers all" —
; that is the 80186 second-processor OSWORD, NOT this call.
; Unknown calls: &E0-&FF -> USERV (&200); other unknown -> paged-ROM
; service call with A=&08, entry A/X/Y stored at &EF/&F0/&F1
; [NAUG:4511-4515]. DFS 0.90 (model B only) intercepts unknown OSWORDs
; > &80 as OSBYTE &7F [NAUG:4517-4521].
; OSWORD &00 (read line) — the documented input call with explicit
; Escape semantics (NAUG §6.2.8, 4276-4311; mos-bindings.md §7):
; block = +0/+1 buffer address, +2 max line length, +3 min acceptable
; char, +4 max acceptable char (only characters >= +3 and <= +4 are
; accepted); DELETE (&7F) deletes the previous character, CTRL-U (&15)
; deletes the entire line; characters presented after the max line
; length are ignored and a BEL is output. Exit: C=0 = RETURN-terminated,
; C=1 = ESCAPE-condition-terminated, Y = line length INCLUDING the CR
; if used. Escape machinery (mos-bindings.md §8): OSBYTE &7C clears the
; escape condition, &7D SETS it (simulated press; no event — the
; keyboard-free measurement route), &FF bit 7 = the escape flag.
; C argument: 16-bit pointer -> __rc2 (lo) / __rc3 (hi) — the measured
; pointer rule (IMPL#4 oscli / IMPL#5b osfind/osfile/osgpbp precedent);
; the wrapper moves __rc2 -> X (LSB per NAUG), __rc3 -> Y, matching the
; entry convention.
.section .text.osword, "ax", @progbits
.global osword

; uint8_t osword(uint8_t op, const void *block): tail jump. The uint8_t
; return is ABI-uniform: post-call A is NOT documented as a result for
; &00 (parameters come back in the block; A/X/Y preservation is the
; open measurement above) — fixtures must not interpret it. Carry
; DISCARDED (caller-saved, not part of the C contract) — use osword_ex
; whenever C matters (&00: C IS the termination verdict).
osword:
	ldx __rc2
	ldy __rc3
	jmp $FFF1

.section .text.osword_ex, "ax", @progbits
.global osword_ex

; uint16_t osword_ex(uint8_t op, const void *block): carry visibility
; (osgpbp_ex/osrdch_ex pattern, copied exactly): C converted into the
; HIGH byte of the uint16_t return — lo = post-call A (undocumented —
; NOT a result), hi = 1 when C=1, 0 when C=0. For &00: hi = 1 ->
; ESCAPE-terminated, hi = 0 -> RETURN-terminated (NAUG §6.2.8); the
; line LENGTH comes back in Y — the wrapper does NOT return Y (the
; fixture captures it with a probe; see tests/m2/osword-probes.S
; wrd_osword_cy). jsr/rts balanced; pha/pla balanced (the hardware
; stack is shared with MOS — net zero); C converted by branch (bcs),
; never by register arithmetic.
osword_ex:
	ldx __rc2
	ldy __rc3
	jsr $FFF1
	pha
	bcs .osword_ex_err
	pla
	ldx #0
	rts
.osword_ex_err:
	pla
	ldx #1
	rts