; BeebCC M2 — exit/BRK dispatch probes (fixture-local TU).
;
; Companion TU for the exit/BRK fixtures (tests/m2/run-m2-exitbrk.sh).
; Deliberately a SEPARATE file: tests/m2/files-probes.S is shared by the
; landed runners (close-out, 5c) and must not change under them — this TU
; ADDS the two probes the exit/BRK fixtures need; the established probes
; (brk_handler, brk_osfind_name, brk_syn_name, brk_armed, brk_hit,
; brk_iflag, brk_cli, brk_sei) are LINKED IN from files-probes.S
; (unchanged), not duplicated here.
;
; 1. brk_sp(void) -> uint8 — hardware stack pointer read (TSX/TXA; the
;    probe's own jsr push is the only frame). Used by tests/m2/reentr.c
;    (P5-c stack-budget probe: hw SP vs the &0100-&01FF stack.hw claim).
;
; 2. brk_bare(void) — fires a BARE BRK: no SP save, no resume-address
;    setup. The outcome depends entirely on the machine's handler state
;    (the brkconsq.c restore-obligation demonstration):
;      - default handler (BRKV=&B402, MOS): "Bad program" termination —
;        the MOS error path never returns (measured map); brk_bare_after
;        is NEVER reached; the caller's post-call tokens are ABSENT.
;      - fixture handler installed with brk_armed=0: the handler's
;        pass-through path (pla/tay/pla/RTI) returns control to
;        brk_bare_after (BRK pushes PC+2) -> rts -> the C caller
;        CONTINUES (post-call tokens PRESENT).
;      - fixture handler installed with brk_armed=1 and a STALE resume
;        address: the handler longjmps to the stale address with the
;        stale saved SP — control flow corruption (documented in the
;        brkconsq verdict logic; not exercised deliberately here).
;    NMOS-only: tsx/txa/brk/rts are all on the documented allowlist.

	.section .text.brk_sp, "ax", @progbits
	.global brk_sp
brk_sp:
	tsx
	txa
	rts

	.section .text.brk_bare, "ax", @progbits
	.global brk_bare
brk_bare:
	brk
brk_bare_after:
	rts