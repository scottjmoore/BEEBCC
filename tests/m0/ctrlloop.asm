\ BeebCC M0 assembly control — sentinel-loop variant (PLAN.md §5 step 5).
\
\ Identical single-line stream to control.asm, but ends in an infinite
\ self-loop instead of RTS. Purpose: the B-Em capture runs need a halt
\ point so the debugger can regain control after the program completes and
\ dump the MODE 7 teletext banks (B-Em has no screenshot-to-text capture;
\ the debugger 'm' command is the capture route, video.c mode7_render).
\
\ Stream — SINGLE LINE, no control bytes (see control.asm for the finding;
\ QA D1 fix 2026-12-16: part-1 loop CPX #13 -> #14 so the 14-byte marker
\ emits in full — 43-byte stream total):
\
\     <<<BC-START>>>BEEBCC M0 CONTROL<<<BC-END>>>
\
\ Loop address: read it from the assembled listing/symbol dump — never
\ hard-code it (the earlier "image end - 3" assumption was wrong; the
\ selfloop is followed by the wrch subroutine and EQUS data).

        ORG &1900

.start
        \ Force MODE 7: VDU 22 (&16), mode 7 (teletext).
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

        \ Sentinel end: infinite self-loop (breakpoint target for B-Em).
.selfloop
        JMP selfloop

\ A -> MOS OSWRCH (&FFEE). MOS may clobber A/X/Y; every loop reloads X.
.wrch
        JSR &FFEE
        RTS

.line1  EQUS "<<<BC-START>>>"
.line2  EQUS "BEEBCC M0 CONTROL"
.line3  EQUS "<<<BC-END>>>"

\ beebasm SAVE writes [start, end) — `last` sits one past the final data
\ byte. Emitted to the CWD.
.last
        save "ctrlloop.bin", start, last