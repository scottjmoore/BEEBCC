\ BeebCC M0 assembly control (PLAN.md §4 step 1; §5 steps 4-6).
\
\ Cold-booted from a classic DFS disc image (40 tracks x 10 sectors x 256 B,
\ load/exec &1900, built by tools/mkssd.py). Forces MODE 7 (VDU 22,7), emits
\ the single-line delimited stream below via MOS OSWRCH (&FFEE), then
\ returns cleanly via RTS to the OS command loop (the documented M1
\ entry/return path).
\
\ Stream — SINGLE LINE, no control bytes between markers (43 bytes):
\
\     <<<BC-START>>>BEEBCC M0 CONTROL<<<BC-END>>>
\
\ Why single-line (finding, 2026-12-16): OSWRCH CR (VDU 13) and LF (VDU 10)
\ are cursor commands, not printable text; on the beebjit -terminal RS423
\ tap they produced artifacts at line ends (duplicated '>'/'L' bytes —
\ evidence: artifacts/m0/emulator/bjj-cal-20m). Printable-only streams
\ give exact byte assertions (PLAN §5 step 5 capture discipline).
\
\ Fix (QA D1, 2026-12-16): the part-1 loop was CPX #13, truncating the
\ 14-byte marker — the fixture's true emission was "<<<BC-START>>" (two
\ '>'), not the documented literal. Corrected to CPX #14; emission now
\ equals the documented 43-byte stream exactly. Run captures bjj-cal-*/
\ bjj-second-1 predate this fix and show the truncated marker.
\
\ Workspace: A/X/Y only plus the hardware stack (&0100-&01FF). The fixture
\ does not touch &70-&8F (that is the zp experiment's subject).

        ORG &1900

.start
        \ Force MODE 7 so the teletext capture bank is deterministic
        \ regardless of the boot mode: VDU 22 (&16) selects the screen
        \ mode, 7 = teletext (ARM VDU reference: "VDU22,m - Select mode").
        LDX #&16
        JSR wrch
        LDX #7
        JSR wrch

        \ Line part 1: <<<BC-START>>>  (14 bytes)
        LDX #0
.w1
        LDA line1,X
        JSR wrch
        INX
        CPX #14
        BNE w1

        \ Line part 2: BEEBCC M0 CONTROL  (17 bytes)
        LDX #0
.w2
        LDA line2,X
        JSR wrch
        INX
        CPX #17
        BNE w2

        \ Line part 3: <<<BC-END>>>  (12 bytes)
        LDX #0
.w3
        LDA line3,X
        JSR wrch
        INX
        CPX #12
        BNE w3

        \ Clean return to the caller.
        RTS

\ A -> MOS OSWRCH (&FFEE). MOS may clobber A/X/Y; every loop reloads X.
.wrch
        JSR &FFEE
        RTS

.line1  EQUS "<<<BC-START>>>"
.line2  EQUS "BEEBCC M0 CONTROL"
.line3  EQUS "<<<BC-END>>>"

\ beebasm SAVE writes [start, end) — `last` sits one past the final data
\ byte (commands.cpp HandleSave: end - start). Emitted to the CWD.
.last
        save "control.bin", start, last