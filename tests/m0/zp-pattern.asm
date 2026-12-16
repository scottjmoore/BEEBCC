\ BeebCC M0 step-4 zero-page sentinel experiment (PLAN.md §4 step 4, §6).
\
\ Writes a deterministic sentinel pattern to &70-&8F — the 32-byte portable
\ profile workspace (NAUG §2.10 reserves it for user machine code; MOS's own
\ zero-page usage is the open question) — makes MOS calls, then verifies
\ every byte. Correct "PASS" output end-to-end is the experiment: the
\ sentinel area survived the MOS calls.
\
\ Pattern: P[i] = &5A XOR i, for i = 0..31.
\
\ The fixture uses only A/X/Y and the hardware stack (&0100-&01FF); it never
\ uses &70-&8F as 6502 registers, so only MOS can alter the sentinels.
\
\ Stream (CR LF via explicit OSWRCH):
\
\     ZP-PATTERN
\     PASS                    (or FAIL + raw index byte of first mismatch)

        ORG &1900

.start
        \ 1. Write the sentinel pattern to &70-&8F.
        LDX #0
.wloop
        TXA
        EOR #&5A
        STA &70,X
        INX
        CPX #32
        BNE wloop

        \ 2-3. Emit "ZP-PATTERN" + CR LF via OSWRCH (MOS calls).
        LDX #0
.hloop
        LDA hdr,X
        JSR wrch
        INX
        CPX #10
        BNE hloop
        LDX #&0D
        JSR wrch
        LDX #&0A
        JSR wrch

        \ 4. Verify: expected[i] = &5A ^ i must equal the byte at &70+i.
        LDX #0
.cloop
        TXA
        EOR #&5A
        CMP &70,X
        BNE fail
        INX
        CPX #32
        BNE cloop

        \ 5. All intact: emit "PASS" + CR LF, clean RTS.
        LDX #0
.ploop
        LDA pass,X
        JSR wrch
        INX
        CPX #4
        BNE ploop
        LDX #&0D
        JSR wrch
        LDX #&0A
        JSR wrch
        RTS

        \ 5b. Mismatch: emit "FAIL" + raw index byte + CR LF, clean RTS.
.fail
        LDX #0
.floop
        LDA failmsg,X
        JSR wrch
        INX
        CPX #4
        BNE floop
        TXA
        JSR wrch
        LDX #&0D
        JSR wrch
        LDX #&0A
        JSR wrch
        RTS

\ A -> MOS OSWRCH (&FFEE).
.wrch
        JSR &FFEE
        RTS

.hdr    EQUS "ZP-PATTERN"
.pass   EQUS "PASS"
.failmsg EQUS "FAIL"

\ beebasm SAVE writes [start, end) — `last` sits one past the final data
\ byte. Emitted to the CWD.
.last
        save "zp-pattern.bin", start, last