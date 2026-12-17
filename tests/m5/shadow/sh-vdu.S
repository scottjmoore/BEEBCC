/* BeebCC M5-3 — OSWRSC (&FFB3) screen-write probe.
 * The platform mos.h (read-only tree) does not expose OSWRSC; this is
 * the established local-probe pattern (tests/m2/osword-probes.S).
 * Entry: A = character. Exit: A preserved (MOS convention).
 * Used by sh-main.c to exercise the MOS VDU-driver screen-write path
 * (the &70 write-target knob) independently of the OSWRCH output
 * stream selection (*FX2). */
        .section .text.shwrsC, "ax", @progbits
        .global sh_wrsC
        .global sh_done
sh_wrsC:
        JSR $FFB3
        RTS

/* B-Em break marker (assembly — never elided at -Os; a C marker was
 * optimized away, measured 2026-12-17). Called after all output. */
sh_done:
        RTS
