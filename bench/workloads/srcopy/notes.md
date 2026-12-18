# bench/workloads/srcopy — notes (D3 declarations)

## Inputs
- N = 4096 B copied via lib/src/bbc-sideways.c bbc_sd_copy (bank 4 pseudo,
  window [0x0010, 0x3F40)) — M5-2 measured contract (DFS SRAM 1.04).
- User buffers AT >= &5000: src &5000, dst &6000 (both < &7C00 manifest
  ceiling). Sideways window offsets: src region &0010, dst region &2000
  (non-overlapping, inside the window).
- Pattern: pat(i) = (0x2B + 17i + 5*(i>>8)) & 0xFF — width-explicit guest
  form (i & 0xFF reduction; byte-identical to the exact formula, see
  srcopy.c comment). Oracle: expected-gen.py off-target.

## W3/X2 EXCLUSION (recorded, brief-required)
- The FAILING REGION — user buffers below ~&4900 — is NOT tested here.
  M5-2c PROVEN INHERENT: the DFS SRAM 1.04 directory state machine flips
  window/bank state when a prime/transfer buffer sits below ~&4900 (W-src
  &4800 fails / &5000 passes, dbg17; R-dst low also triggers, dbg11 V1);
  first page>=1 user read returns ZEROS/garbage once, then self-heals.
  Library code unchanged; failing checks preserved at M5-2 (sd-bound W3/X2).
- RESIDUAL RISK (recorded, NOT assumed away): bbc_sd_copy chunks through
  the library's INTERNAL low .bss scratch (256 B). Per the quirk record a
  low R-dst can trigger the directory flip; whether the 4096 B copy path
  survives is decided EMPIRICALLY by the checksum below — if it mismatches,
  FAIL is recorded honestly (never weakened). sd-bound's short C-copy test
  passed, but its length/verification coverage is narrower than 16 chunks.

## Output checksum
- SRCOPY-CK = wrapping uint16 sum of the dst buffer read back AFTER the
  copy (outside the bracket, D3). SRCOPY-RC=<hex2> records the bbc_sd_copy
  return code (informational; nonzero rc => unverified dst => CK mismatch
  => REJECT, never masked). Oracle: expected-gen.py (off-target).

## Address alignment
- Fixed buffer addresses &5000/&6000 (page-aligned by construction); the
  window offsets &0010/&2000 are fixed. No alignment axis to tune (the
  W3/X2 quirk is address-RANGE-bound, not alignment-bound — M5-2c).

## Timing boundaries
- SRCOPY-SETUP (entry) / SRCOPY-BEGIN (pre-copy) / SRCOPY-DONE (post-copy).
  Window = C(DONE) - C(BEGIN) = bbc_sd_copy ONLY (16 x 256 B chunked
  pseudo W+R via OSWORD &42). Setup overhead = C(BEGIN) - C(SETUP) =
  discovery (OSBYTE &44/&45) + bbc_sd_reserve(4) (*SRDATA + prime W+R at
  &0010) + src pattern fill + seed bbc_sd_write CHUNKED 256 B/call (16
  calls; M6-4a MEASURED: a single 4096 B pseudo transfer does NOT land
  under -master + DFS SRAM 1.04 — rc=0 but read-back all zeros) — reported
  separately (D3: startup/setup separate from compute). Boot + *RUN +
  disc load outside all markers.
- Metric: cycles per byte copied = window / 4096.

## Cost/variance sources (§10)
- OSWORD &42 pseudo transfer per chunk (16 chunks x 2 OSWORD calls):
  MOS entry + DFS SRAM 1.04 directory state machine — deterministic.
- Page crossing inside chunks: 256 B chunks cross page boundaries at fixed
  offsets (deterministic, not a variance axis). Branch directions
  deterministic (fixed N). Interrupts: as MOS leaves them; none
  bench-generated.
- Budget: CYCLES_HI (default 4 M) — recorded per run; raised only on
  evidence.

## Interrupt policy
- As MOS leaves them (bench/README.md §2.5).

## Emulator settings (fixed, recorded)
- beebjit 0.9.8 @ 0921edac + **-master** (Master 128, MOS 3.20); trio
  `-fast -accurate -opt bbc:cycles-per-run=4000`; `-no-log-stdout
  -headless -terminal -autoboot -disc0 <ssd> -cycles <budget>`;
  setarch $(uname -m) -R; cwd = build/upstream/beebjit. REPEATS=3; -O2;
  WB_CYCLES_EST=0 honest (derivation = M6-4b/D8). Host wall NOT a guest
  metric.
