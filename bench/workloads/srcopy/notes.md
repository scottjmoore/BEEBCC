# bench/workloads/srcopy — notes (D3 declarations)

## Inputs
- N = 4096 B copied via lib/src/bbc-sideways.c bbc_sd_copy_buf (bank 4
  pseudo, window [0x0010, 0x3F40)) — M5-2 measured contract (DFS SRAM 1.04).
  WAVE-3 MIGRATION: the bench stages the copy through the ADDITIVE
  high-buffer API (bbc_sd_reserve_buf + bbc_sd_copy_buf) — the library's
  necessarily-low .bss prime/scratch are no longer on the path.
- User buffers AT >= &5000: prime pair PW &5000 / PR &5100 (>= &100 apart —
  measured separation rule; not modified after reserve; no pre-writes before
  reserve), src &5200, dst &6200 (X105-proven single-pair positions), copy
  scratch SCR &7200 (256 B) — all < &7C00 manifest ceiling. Sideways window
  offsets: src region &0010, dst region &2000 (non-overlapping, inside the
  window).
- Pattern: pat(i) = (0x2B + 17i + 5*(i>>8)) & 0xFF — width-explicit guest
  form (i & 0xFF reduction; byte-identical to the exact formula, see
  srcopy.c comment). Oracle: expected-gen.py off-target.

## W3/X2 EXCLUSION + WAVE-3 CROSS-OFFSET DEFECT (recorded, brief-required)
- The FAILING REGION — user buffers below ~&4900 — is NOT tested here.
  M5-2c PROVEN INHERENT: the DFS SRAM 1.04 directory state machine flips
  window/bank state when a prime/transfer buffer sits below ~&4900 (W-src
  &4800 fails / &5000 passes, dbg17; R-dst low also triggers, dbg11 V1);
  first page>=1 user read returns ZEROS/garbage once, then self-heals.
  Library code unchanged; failing checks preserved at M5-2 (sd-bound W3/X2).
- WAVE-3: the library-side triggers (low .bss prime, same-buffer prime, low
  .bss scratch, unchunked large calls) are FIXED by the reserve_buf/copy_buf
  migration above — the bench now runs entirely on the proven high-buffer
  surface.
- OPEN DEFECT (wave-3 measurement rule 5, NOT fixable by buffer hygiene):
  CROSS-OFFSET pseudo transfers (src offset &0010 != dst offset &2000)
  silently fail on DFS SRAM 1.04 under beebjit -master in EVERY shape
  measured — interleaved per-chunk R/W, whole-bounce, 16 B and 4096 B, one
  or two scratch buffers, clean high prime — the ROM returns success while
  data does not land. Whole-bounce at N=4096 cannot fit MODE 7 anyway
  (3 x 4096 = 12288 B > 11264 B at &5000-&7C00). This bench is the srcopy
  FAIL/REJECT surface: the checksum below mismatches (read-back dst is all
  zeros) and FAIL is recorded honestly (never weakened). Root cause = the
  cross-offset directory-state failure, D7 follow-up (model the DFS 1.04
  directory state machine from dfs.rom ~$3108-$3168).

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
  Window = C(DONE) - C(BEGIN) = bbc_sd_copy_buf ONLY (16 x 256 B chunked
  pseudo W+R via OSWORD &42, staged through the caller high scratch SCR).
  Setup overhead = C(BEGIN) - C(SETUP) =
  discovery (OSBYTE &44/&45) + bbc_sd_reserve_buf(4, PW, PR) (*SRDATA +
  prime W+R at &0010 through the high prime pair) + src pattern fill +
  seed bbc_sd_write CHUNKED 256 B/call (16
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
- Budget: WB_CYCLES_HI=16,000,000 (meta, WAVE-3) — env knob
  BEEBCC_BENCH_CYCLES_HI takes precedence; recorded per run; raised only on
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
