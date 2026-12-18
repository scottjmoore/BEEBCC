/* Native cross-validation stub — bench/workloads/mandel7 ONLY. NOT guest code.
 *
 * The guest build NEVER sees this file (the driver uses the real
 * bbc/mos.h from the llvm-mos platform headers). This stub exists solely
 * so the REAL guest source (bench/workloads/mandel7/mandel7.c) can be
 * compiled and run on the host with cc, for three-way checksum
 * cross-validation: native (this stub + host cc) == oracle
 * (expected-gen.py) == guest (beebjit RS423 token). ZERO code drift —
 * the same .c is measured, not a copy of it.
 *
 * oswrch -> UNBUFFERED write(1) per byte (no stdio buffering, so the
 * output stream is complete even if the run is cut short). The guest's
 * final &FEE2 gate poke (0xFEE2) is an UNMAPPED low address on the host
 * -> SIGSEGV (rc=139) AFTER every byte is emitted — same rc class as the
 * beebjit -test-map gate crash (D1); expected here, documented in notes.md.
 * Host `long` is 64-bit vs guest 32-bit: identical VALUES at these
 * parameters (all bounds < 2^31 — asserted by expected-gen.py). */
#ifndef BBC_MOS_NATIVE_STUB_H
#define BBC_MOS_NATIVE_STUB_H

#include <stdint.h>
#include <unistd.h>

/* MOS OSWRCH (&FFEE) stand-in: unbuffered stdout byte. */
static inline void oswrch(uint8_t c)
{
    ssize_t r = write(1, &c, 1);
    (void) r;
}

/* MOS OSNEWL (&FFE7) stand-in: CR + LF. */
static inline void osnewl(void)
{
    oswrch('\r');
    oswrch('\n');
}

#endif /* BBC_MOS_NATIVE_STUB_H */