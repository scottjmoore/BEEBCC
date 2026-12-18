; tests/m7-time/busyburn.S — fixed-cycle busy burn for the clock() delta
; fixture (clockdelta.c). NOT a library routine: fixture-local, pulled in
; only by tests/m7-time builds.
;
; Cycle model (NMOS 6502, branch TAKEN = 3 cycles, NOT taken = 2 — the
; documented opcode costs; beebjit is cycle-accurate, 2 MHz guest):
;
;   ldy #255                 2
; o: ldx #255                2   x 255 outer
; i: dex                     2   x 255 inner  = 510
;    bne i                   3 x 254 + 2 x 1  = 764  (inner = 1274/pass)
;    dey                     2
;    bne o                   3 x 254 + 2 x 1  = 764
;   rts                      6
;
;   total = 2 + 254*(2 + 1274 + 2 + 3) + (2 + 1274 + 2 + 2) + 6
;         = 2 + 254*1281 + 1280 + 6 = 326,662 cycles per call.
;
; The runner (run-time.sh) multiplies by the fixture's call count (6) and
; divides by 20,000 cycles/tick (2 MHz / 100 Hz) to get the naive expected
; delta (98); the acceptance band 96..108 adds the measured 100 Hz handler
; overhead (NAUG §10.2 VIA T1 events — see run-time.sh MEASURED REVISION).
	.section .text.busy_burn, "ax", @progbits
	.global busy_burn

busy_burn:
	ldy #255
.o_loop:
	ldx #255
.i_loop:
	dex
	bne .i_loop
	dey
	bne .o_loop
	rts
