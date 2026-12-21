; BeebCC — self-relocation copy stub (-mrelocate; post-1.0 owner directive
; 2026-12-20/21). Design: docs/design/self-relocation.md §1-§3.
;
; DESIGN DEVIATION (owner directive 2026-12-21 — "place the stub at the
; end of the program and start execution there either with the file EXEC
; value or a JMP"; supersedes design §1-§2 head-stub text, design doc
; update pending with the director):
;   - The stub lives at the IMAGE END (own section .bbc.reloc_stub, placed
;     by link.ld after the .data LMA — the last copied section), NOT at
;     the head (.init.000). The image head is .init.050 (__bbc_crt0_init)
;     = E+0 = _start.
;   - The disc metadata EXEC field = the stub's end-of-image location
;     L + stub_offset (__reloc_stub_off, link.ld symbol; driver-computed)
;     — *RUN jumps STRAIGHT to the stub; no head trampoline. LOAD stays L.
;   - The final jump targets the CODE HEAD E+0 (`jmp __reloc_dst`), not
;     __reloc_stub_end: the copy lands the whole image at E and execution
;     resumes at the crt0 chain head there.
;   - COPY-SAFETY CONSTRAINT RELAXED: with the stub at the head, the
;     write head (E+i) reached L at i=gap — self-overwrite whenever
;     gap < extent (measured 2026-12-21: Master &0B00/&0C00/&0D00,
;     gap 768/512/256 < extent 918 -> COPY-RESUME-FAILED). At the image
;     END the write head reaches the stub (i = gap + stub_offset) only
;     after the loop has ~finished once gap >= stub-size (~82 B here) —
;     true for any real destination. Constraint: L-E >= extent (918)
;     becomes L-E >= stub-size (~82); E may climb to L-82 (Master &0D00
;     gap 256 now qualifies). Residual: a destination within stub-size of
;     L would still self-overwrite (driver does NOT guard it — rarely
;     fires; the E<L check keeps dst<src source safety regardless).
;
; Mechanism (owner-specified — NO fixups): the image is LINKED at the
; execution base E (ram ORIGIN = E, so every absolute address the compiler
; emits is correct at E) but LOADED at the manifest load base L (disc
; metadata LOAD = L; EXEC = L + stub_offset = this stub). The stub copies
; [L, L+len) -> [E, E+len) — the stub INCLUDED (it is image end) — then
; jumps to the code head E+0 (__bbc_crt0_init, .init.050) and the normal
; startup chain at E.
;
; Position-independent BY CONSTRUCTION — the hard rule (measured
; 2026-12-21, beebjit): the stub EXECUTES AT L+stub_offset while its
; absolute operands are E-based, so EVERY control transfer that must land
; inside the stub itself is a RELATIVE branch; the ONLY absolute jump is
; the final `jmp __reloc_dst`, which intentionally targets E (by then the
; image IS copied to E and execution resumes at the head there). JMP has
; no relative form — the loop-back edge is therefore a bottom-tested
; backward BNE (relative, in range), never `jmp .reloc_test`.
; (First-iteration failure mode with an absolute loop-back jmp: the CPU
; lands on uncopied garbage at the E-linked address and the machine dies
; before any byte is verified — this is exactly what the beebjit wave
; caught.)
;
; Operands resolved at link time from the link symbols (link.ld):
;   __reloc_src  = L (manifest load.base — driver defsym)
;   __reloc_dst  = E (-mrelocate argument = the link base = the final
;                  jump target = the code head E+0)
;   __reloc_len  = TRIM image extent INCLUDING this stub (linker script:
;                  stub LMA end - E)
;   __reloc_stub_end = the first byte after this stub (= image end)
; Nothing is hardcoded; no PC-relative or self-referential operands.
;
; Copy safety (design §3 + deviation above): FORWARD byte loop with
; dst < src — each byte is read before its destination address is ever
; written (source safety under overlap). The EXECUTING-stub safety is the
; placement: at the image END the write head overtakes the stub only when
; gap < stub-size (see deviation block).
;
; Instruction set: documented NMOS 6502 only (no undocumented opcodes;
; master128 cpu.list covers inc/dec/ora/beq/bne/jmp/lda/sta/jsr — manifest).
; No D-flag-sensitive arithmetic: LDA/STA/INC/DEC/ORA/branch/JMP only
; (INC/DEC are D-independent) — the decimal state at entry is irrelevant
; here (crt0 forces CLD after the stub). No software stack (crt0 has
; not run); the hardware stack is otherwise untouched — ENTRY MARKER
; EXCEPTION (owner directive 2026-12-21 sweep): one OSWRCH JSR/RTS at
; stub entry, BEFORE any store ("always safe as the memory has not
; changed yet" — MOS intact pre-copy); JSR pushes the hardware stack
; (&0100-&01FF, MOS-owned) and OSWRCH's RTS balances it; __rc0/__rc1
; (software SP) + zp scratch untouched until after the marker.
;
; NMOS STORE DEVIATION (recorded — design §1 "LDA/STA copy loop"
; assumption corrected 2026-12-21): STA absolute indirect (8C) is
; 65C02-ONLY — NMOS has no 16-bit indirect store; the toolchain's NMOS
; enforcement rejects `sta (abs)`. The NMOS-legal pattern is INDEXED
; INDIRECT via zero page: LDA ($zp),Y = B1 / STA ($zp),Y = 91 — the
; libc memcpy emission (`lda ($74),y` / `sta ($76),y` over zp pointer
; pairs, target-tested — feature table memory row). This stub uses that
; pattern with Y=0 hoisted and the zp pointers advanced per byte
; (byte-wise, exactly the libc memcpy loop shape); the design's
; "LDA/STA" loop becomes the indexed-indirect per-byte pattern. Route
; (b) fallback (self-modified STA operand) NOT needed — the indexed-
; indirect pattern is target-verified on beebjit (both machines).
;
; Zero page: scratch = __rc2..__rc7 — the program's OWN declared zp
; (&70-&8F portable profile; NO allocation: no .zeropage directive, no
; new symbols — the declared registers are read/written by absolute
; addressing only). crt0's .init.100 later initialises __rc0/__rc1
; (software SP); this stub runs before that and never touches them.
;
; Inclusion: the driver compiles THIS file into the link only with
; -mrelocate (targets/platform/bbc/reloc-exit.S + lib/src/bbc-reset.S
; ride along); default builds never see it — byte-identity gate:
; tests/reloc/run-reloc-impl.sh identity leg.

        .section .bbc.reloc_stub, "ax", @progbits
        .global __bbc_reloc_stub
        .global __reloc_stub_end
__bbc_reloc_stub:
        ; --- ENTRY MARKER (owner directive 2026-12-21 sweep): ONE OSWRCH
        ; ('S' = $53) BEFORE any store — "always safe as the memory has not
        ; changed yet" (MOS intact pre-copy). Verdict detection (runner):
        ; boot-adjacent '*RUN R1\n\rS' count (independent of fixture text)
        ; plus 'SR1-START'/'SR1-' sequences — a lone 'S' would collide
        ; with fixture text (e.g. the S in START).
        lda #$53
        jsr $FFEE                       ; OSWRCH — hardware-stack balanced (RTS)
        ; --- indexed-indirect offset: Y = 0 (hoisted; the loop body never
        ; touches Y — the libc memcpy loop shape)
        ldy #0
        ; --- set up zp scratch: rc2/rc3 = src, rc4/rc5 = dst, rc6/rc7 = counter
        lda #<__reloc_src
        sta __rc2
        lda #>__reloc_src
        sta __rc3
        lda #<__reloc_dst
        sta __rc4
        lda #>__reloc_dst
        sta __rc5
        lda #<__reloc_len
        sta __rc6
        lda #>__reloc_len
        sta __rc7
        ; --- forward byte loop; counter tested at the TOP and the BOTTOM
        ; so every in-stub control edge is a RELATIVE branch (see header:
        ; the stub executes at L, linked at E)
        lda __rc6
        ora __rc7
        beq .reloc_done            ; len == 0: skip the loop
.reloc_byte:
        lda (__rc2),y                  ; A = [src]  (B1: zp-pair deref, Y=0)
        sta (__rc4),y                  ; [dst] = A  (91: NMOS-legal indexed-indirect store)
        inc __rc2                      ; src++ (lo)
        bne .reloc_src_hi
        inc __rc3                      ; src++ (hi) on lo wrap
.reloc_src_hi:
        inc __rc4                      ; dst++ (lo)
        bne .reloc_dst_hi
        inc __rc5                      ; dst++ (hi) on lo wrap
.reloc_dst_hi:
        ; counter-- (16-bit; no ADC/SBC — D-independent)
        lda __rc6
        bne .reloc_dec_lo
        dec __rc7                    ; lo == 0: borrow from hi
.reloc_dec_lo:
        dec __rc6
        ; bottom test: loop back while counter != 0 — backward BNE is
        ; RELATIVE (position-independent); range is ~20 bytes, well
        ; inside -128..+127
        lda __rc6
        ora __rc7
        bne .reloc_byte
.reloc_done:
        ; resume: the CODE HEAD E+0 — .init.050 (__bbc_crt0_init) is the
        ; first .init section now that this stub sits at the image END
        ; (link.ld .bbc.reloc_stub), so _start == __bbc_crt0_init == E.
        ; THIS jmp is intentionally absolute to the E-linked address: the
        ; image has been copied to E by now (stub included — it is the
        ; last copied section), and execution resumes at the head there.
        jmp __reloc_dst
__reloc_stub_end: