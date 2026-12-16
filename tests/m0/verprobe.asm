\ BeebCC M0 P3 runtime version probe (PLAN.md §2/§4).
\
\ Runs on the machine to settle what the static evidence cannot:
\
\ 1. OSBYTE 0 — A=0, X=0, Y=0 through the documented entry &FFF4 (ARM MOS
\    Function Vector Table: "OSBYTE &FFF4 BYTEV &20A"). The returned A, X,
\    Y bytes are emitted raw between markers. (OSBYTE 0 is not documented
\    as a version read in the local ARM transcription; whatever it returns
\    is reported as-is.)
\
\ 2. The MOS version string at runtime: &E825 = OS ROM base &C000 + file
\    offset 0x2825 — the shipped os12.rom carries "OS 1.20" at 0x2825
\    (director-verified with dd, 2026-12-16; beebjit's terminal patch keys
\    on the same offset, main.c). Emitted until the first byte outside
\    printable ASCII (&20-&7E).
\
\ 3. Clean RTS return.
\
\ Stream:
\
\     <<<BC-OSBYTE0>>>
\     <A> <X> <Y>              (three raw bytes — extract with od)
\     <<<BC-MOSSTR>>>
\     <runtime MOS string>
\     <<<BC-END>>>

        ORG &1900

.start
        \ Probe 1: OSBYTE 0 via &FFF4 (A = OSBYTE number; X/Y parameters).
        LDA #0
        LDX #0
        LDY #0
        JSR &FFF4
        \ Preserve the returned A, X, Y across the emit loops (push order:
        \ A, X, Y; pop order restores Y, X, A).
        PHA
        TXA
        PHA
        TYA
        PHA

        \ Emit marker line 1.
        LDX #0
.m1
        LDA m1str,X
        JSR wrch
        INX
        CPX #15
        BNE m1
        LDX #&0D
        JSR wrch
        LDX #&0A
        JSR wrch

        \ Emit the three raw result bytes: Y, X, A (pop order).
        PLA
        JSR wrch
        PLA
        JSR wrch
        PLA
        JSR wrch
        LDX #&0D
        JSR wrch
        LDX #&0A
        JSR wrch

        \ Probe 2: emit marker line 2, then the string at &E825 until a
        \ byte outside printable ASCII.
        LDX #0
.m2
        LDA m2str,X
        JSR wrch
        INX
        CPX #15
        BNE m2
        LDX #&0D
        JSR wrch
        LDX #&0A
        JSR wrch

        LDX #0
.sloop
        LDA &E825,X
        CMP #&20
        BCC send
        CMP #&7F
        BCS send
        JSR wrch
        INX
        JMP sloop
.send
        LDX #&0D
        JSR wrch
        LDX #&0A
        JSR wrch

        \ Clean return.
        RTS

\ A -> MOS OSWRCH (&FFEE).
.wrch
        JSR &FFEE
        RTS

.m1str  EQUS "<<<BC-OSBYTE0>>>"
.m2str  EQUS "<<<BC-MOSSTR>>>"

\ beebasm SAVE writes [start, end) — `last` sits one past the final data
\ byte. Emitted to the CWD.
.last
        save "verprobe.bin", start, last