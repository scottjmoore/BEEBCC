# beebjit 0.9.8 — intermittent host-side startup bail (ASLR × fixed JIT address)

- **Date:** 2026-12-16 · **Author:** researcher (RSR#1), dispatched after QA#4 D1
- **Scope:** `docs/hardware/` evidence record. No source, pin, or framework file touched.
- **Subject:** `BAILING: mmap in wrong location (expected 0x6000000, …)` + exit 1 + empty
  stdout, intermittently at beebjit startup on this host (Linux x86_64, Arch, kernel
  7.3.8-arch1-1). Found by QA#4 on 2026-12-16; disposition pending director decision.
- **Evidence convention below:** `[measured]` = observed on this host or in the pinned
  source; `[documented]` = quoted from upstream with URL/commit; `[hypothesis]` = inference.

## 1. Finding recap (QA#4 D1)

| Item | Value | Provenance |
|---|---|---|
| Symptom | exit 1 within seconds; stderr `BAILING: mmap in wrong location (expected 0x6000000, got 0x7fb5e86dd000), heap 0x63717e0 binary 0x4834b0`; stdout empty | [measured] QA#4 preserved run `/tmp/opencode/qa-bjj-rerun-startup` → copied to `artifacts/rsr-aslr/qa-bjj-bail-{meta,stderr}.txt` |
| Rate observed | QA#4: 1 of 3 attempts. Researcher 2026-12-16: 0 of 12 (`-test`) + 0 of 6 (QA's exact command) | [measured] `artifacts/rsr-aslr/README.txt` |
| Recorded M1 impact | 0 of 9 recorded runs (all recorded stderrs empty → recorded evidence valid) | [measured] docs/progress.md 2026-12-16 QA#4 entry |
| Current handling | retry-into-fresh-RUNDIR convention; bailed runs preserved + reported honestly (PLAN §9); pinned source never patched (toolchain/pins.md emulator section) | [documented] pins.md |

## 2. Mechanism

### 2.1 Code path (pinned v0.9.8 = `0921edac44e45a35b04324c7c00d83bf26864da3`) — [measured]

All line refs are the pinned clone `build/upstream/beebjit` (read-only):

1. `asm/asm_platform.h:31-35` (Linux branch): `K_JIT_ADDR = 0x06000000`; with
   `asm/asm_jit_defs.h:11-15`, `K_JIT_SIZE = 65536 × 128 = 8 MiB` → requested window
   `[0x06000000, 0x06800000)` = [100.7 MB, 109.1 MB].
2. Startup call chain: `bbc.c:1647 cpu_driver_init` → `cpu_driver.c:211 p_funcs->init`
   → `jit.c:918 jit_init` → `jit.c:1002 os_alloc_get_mapping((void*) K_JIT_ADDR, K_JIT_SIZE)`.
   **All pre-guest**: the bail is a startup failure; the guest has not started.
3. `os_alloc_posix.c:81-133`: plain `mmap(p_addr, size, …)` at **:109** — the address is a
   **hint only (no `MAP_FIXED`)**. If the kernel cannot honor it, the mapping lands
   elsewhere and the check at **:126-131** bails: `mmap in wrong location (expected %p,
   got %p), heap %p binary %p`. `util.c:567-579`: `util_bail` = fprintf(stderr) +
   `exit(1)`; **stdout is not flushed** on bail.
4. Hugepage wrinkle: 8 MiB % 2 MiB == 0 → first attempt carries `MAP_HUGETLB`
   (`os_alloc_posix.c:100-109`); this host has `nr_hugepages = 0` [measured] so the first
   attempt always fails and the retry at :115 runs — **same hint address**, so the retry
   does not change the collision outcome. [measured + source]

### 2.2 Host address layout — [measured]

- beebjit binary is **non-PIE** (`file`/`readelf`: ELF EXEC, entry `0x402570`, loads at
  `0x400000`) — fixed binary position; `brk` heap starts after BSS (`0x4b4000` observed).
- **ASLR is empirically ON** on this host: python3 heap object addresses differ every run
  (`artifacts/rsr-aslr/brk-samples.txt`); beebjit `[heap]` start varies run-to-run.
  Caveat: `/proc/sys/vm/randomize_va_space` **does not exist** in this environment
  (masked); ASLR state is proven empirically, not via sysctl. `legacy_va_layout=0`,
  `mmap_min_addr=65536` readable.
- brk-randomization probe (non-PIE C program, 16 samples across two batches): heap starts
  span **~39 MB … ~1.04 GB** (`0x02595000 … 0x3f520000`). The JIT window [96–104 MiB] sits
  inside this range.
- Live maps of a successful run (`artifacts/rsr-aslr/maps-plain.txt`): `[heap]` at
  `26f51000-26f72000`; JIT mapping present at `06000000-06800000 rwxp` (+ no-code page
  `06800000-06801000`) — i.e. when the hint is honored, the band is used as designed.
- QA's bail: `heap 0x063717e0` lies **inside** `[0x06000000, 0x06800000)` → the heap VMA
  intersected the requested window at mmap time → hint refused → kernel placed the mapping
  in the ASLR'd mmap region (`0x7fb5…`) → bail. Mechanism confirmed by the bail message
  itself.

### 2.3 Failure model — [hypothesis], consistent with all observations + upstream

When the randomized `brk` heap (start = BSS end + random offset; observed range ~39 MB–1 GB)
has grown across part of the 8 MiB JIT window by the time `jit_init` runs, the hint cannot
be honored and beebjit bails. Window ≈ 8 MiB out of a ~1 GB random range ⇒ **~1 % order of
magnitude** — matches the only large-n upstream measurement (§3) and is consistent with
QA's 1/3 (small n) and the researcher's 0/18 today (P(0 bails in 18 at 1 %) ≈ 83 %).

### 2.4 Upstream corroboration of the mechanism — [documented]

PR #58 author (acscpt), 2026-04-14, on Linux x86-64, master `416aa90`:

> "Captured `heap` pointers from the failing runs land just past `K_JIT_ADDR = 0x06000000`
> (e.g. `heap 0x06444ea0`), so it looks like the non-PIE binary's `brk` has grown into our
> target band before the JIT mmap call."

— https://github.com/scarybeasts/beebjit/pull/58

## 3. Upstream status (github.com/scarybeasts/beebjit) — [documented]

| Question | Answer | Evidence |
|---|---|---|
| Is there a fix on master? | **No.** Linux band unchanged at master tip `80ed51d4` (2026-12-12): `K_JIT_ADDR = 0x06000000` | raw `asm/asm_platform.h` fetch 2026-12-16; repo API `pushed_at 2026-12-12` |
| Newer releases/tags? | **No.** Only tags `v0.9.7`, `v0.9.8`; `v0.9.8` = `0921edac`, dated **2022-06-17** (version.h bump only). No GitHub releases | tags API; commit API |
| Commits after v0.9.8 touching the mmap path? | None affecting placement. `os_alloc_posix.c`: `2126e028` (2023-07-09, remove unused fn), `90675820` (2026-10-27, MADV_HUGEPAGE fallback — hugepage perf only; bail check identical, verified by raw-file diff). `asm/asm_platform.h`: `e02a5e59` (2023-08-04), `558a45b7` (2026-08-09, macOS ARM64 inturbo move), `6d51e24d` (2026-09-19, macOS Golden Gate hack), `ef23e605` (2026-10-27, 64-byte host blocks) | per-file commits API |
| Known issue? | **Yes, a recurring class.** #39 "Mac version sometimes fails to start" (2022-05-31, closed 2022-06-02; same bail message, macOS; fixed by `f3160a3b` "Attempt to locate mappings acceptably for old macOS", which **is included in the v0.9.8 pin** — tag is 15 days later). Windows variant noted in PR #81 body: "some launches fail with `VirtualAlloc failed at 0000000006000000 … error 487`, because the fixed JIT mapping is already taken. A retry works. I didn't chase it". `040f8ce9` (2026-12-12) "Add better logging for failed mappings on Windows" | issues/PR API |
| Linux-specific fix anywhere? | **Only as an unmerged community PR.** #58 "Mirror f3160a3b for Linux: fix intermittent mmap startup failure" (acscpt, opened 2026-04-14, updated 2026-04-26, **open, 0 comments, `mergeable_state: dirty`** = conflicts with current master). Commits: `4b7b3e31` "Move Linux/Windows mmap constants to the 0x70000000 band" (parent `416aa90`); `b6494493` "Update test-jit.c expectations for new BBC memory base" — moving `K_BBC_MEM_RAW_ADDR` shifts JIT-baked disp32 by +`0x61000000` in 4 test expectations | pulls/58 + pulls/58/commits API |
| Measured upstream rate | ~1 %: "About 1% of startups on my box (~10/1000 trials on stock master `416aa90`)"; with the band moved: "1000/1000 clean. 20/20 on a real-SSD smoke" | PR #58 body |

**Verdict:** known issue class; macOS fixed in 2022 (in our pin); **Linux fix exists only
as an unmerged, conflicting community PR; no release bump exists; bumping the pin to master
would NOT fix it** (band identical) and would invalidate recorded baseline comparisons
(M1/M2 evidence is byte-reproduced against v0.9.8).

## 4. Workaround evaluation (this host)

| Option | Mechanism | Verification | Risks | Verdict |
|---|---|---|---|---|
| (a) `setarch $(uname -m) -R` per invocation | personality `ADDR_NO_RANDOMIZE` → no brk/mmap/stack randomization for that process; heap pinned right after BSS (`0x4b4000`), far below the 96 MiB band → hint always honored | [measured] 6/6 clean on QA's exact command under `-R` (`sa-rep-*`); two `-R` maps captures byte-identical except /tmp filename (`maps-setarch-1/2.txt`); heap `004b4000-004d5000` deterministic | Weakens ASLR for the beebjit process only (local test tool; per-invocation; no root; no system change). Guest emulation unaffected: `K_JIT_ADDR` is a compile-time constant either way; observed identical guest output (203 B) and wall time (~15.0 s) → **no timing impact** (relevant to M6). Residual: a workload growing the heap past 96 MiB before `jit_init` (startup allocations only — bounded) would still bail; retry convention covers it | **Viable. Recommended as M6 harness convention; optional for M2** |
| (b) beebjit env/CLI knobs | — | [measured] `grep -rni getenv` over the pinned tree: **zero hits**; no option controls mapping addresses (`K_JIT_ADDR` compile-time; options surface in `bbc.c`/`main.c` has no such flag) | — | **N/A — no knob exists** |
| (c) System-wide kernel settings (`vm.randomize_va_space=0`, `vm.legacy_va_layout=1`) | disables ASLR globally / forces bottom-up layout | `randomize_va_space` is not readable in this environment (file masked); `legacy_va_layout=0` | System-wide security regression, requires root, affects every process; neither path is tested against beebjit upstream; `legacy_va_layout` changes layout for all programs | **Rejected — do not do** |
| (d) Pin bump | to master or a future tag | master verified unfixed (§3); no tags beyond v0.9.8 exist | Version change mid-M2/M6 invalidates byte-reproduced baseline evidence and recorded M1 comparisons; PR #58 is dirty (conflicts) so even the community fix isn't cleanly applicable | **No action; watch PR #58** |
| (e) Local patch of pinned source | apply PR #58 band move | — | **Prohibited** by pins.md ("pinned upstream source is NEVER patched"); also changes JIT-baked constants (test-jit expectations shift +0x61000000 per `b6494493`) | **Rejected (policy); recorded for reference only** |

## 5. Recommendation

1. **M2: the retry-into-fresh-RUNDIR convention is sufficient.** The bail fails loudly
   (exit 1, non-empty stderr, no guest output) and is preserved per PLAN §9 — it cannot
   silently corrupt an M2 result. Observed rate here: 1/21 combined (QA 1/3 + researcher
   0/18); upstream best estimate ~1 % (n=1000). Expected cost ≈ one wasted run per ~100.
2. **M6 (cycle-exact): adopt `setarch $(uname -m) -R` as the standard beebjit invocation
   in the benchmark harness** — recommendation only, implementation is director/implementer
   territory (`tools/`). Justification: cycle-exact workflows need repeatable startup; a
   probabilistic bail mid-suite wastes whole runs and pollutes flakiness attribution; `-R`
   eliminates the failure class at zero cost with **verified no guest-timing impact**
   (§4a). Record it in run metadata (the `env:` field QA metas already carry) so runs stay
   reproducible and the convention is auditable. Keep the retry convention as fallback.
3. **No pin bump before M6.** Master is unfixed (§3); a bump would invalidate recorded
   baselines. Revisit only if upstream merges a Linux fix (watch PR #58; note upstream
   rarely tags — v0.9.8 is the newest tag and dates from 2022).
4. **Keep the bail rate in M6 noise analysis.** If bails appear in M6 logs despite `-R`,
   that would falsify the mechanism model (heap pinned under `-R`) and must be reported as
   a new discrepancy, not absorbed silently.

## 6. Open items / discrepancies (not dropped)

1. **QA's bailed run recorded `wall_ms: 7007`**, yet the mechanism is a startup-time bail
   (`jit_init` is pre-guest, §2.1) and all 18 researcher reproduction runs lived the full
   ~15.0 s pipeline lifetime or exited immediately. The 7.007 s figure is unexplained —
   possibly harness process-group accounting. Minor; does not affect mechanism or
   disposition. (If a future bail is caught mid-run rather than at startup, that would be
   a new finding.)
2. **"stdout empty ⇒ guest never ran" is a weak inference in isolation**: `util_bail`
   exits without flushing stdout (`util.c:567-579`), so buffered guest output would be lost
   on any bail. For a genuine *startup* bail the conclusion holds via the source path
   (§2.1 item 2), not via stdout. QA#4's finding is a startup bail, so their conclusion
   stands — recorded here so later readers don't reuse the stdout inference alone.
3. **ASLR sysctl unreadable** (`/proc/sys/vm/randomize_va_space` masked in this
   environment). ASLR proven empirically; if the director wants the authoritative value,
   check outside the sandbox.
4. **brk randomization upper bound unknown** (16 samples observed ≤ ~1.04 GB); rate
   estimates carry that uncertainty. Upstream ~1 % (n=1000) remains the best single number.
5. **PR #58 is `dirty`** (conflicts with master) and has no maintainer engagement; it may
   never merge. The macOS precedent (#39 → `f3160a3b`) shows upstream does act on this
   class when it bites on a platform they use.

## 7. Evidence index

- `artifacts/rsr-aslr/` — all reproduction runs, maps captures, brk probes, QA bail
  evidence copies, `README.txt` with exact commands (gitignored; local audit trail).
- Pinned source (read-only): `build/upstream/beebjit` @ `0921edac` — `asm/asm_platform.h:31-35`,
  `asm/asm_jit_defs.h:11-15`, `jit.c:918,1002`, `os_alloc_posix.c:81-133`, `util.c:567-579`,
  `bbc.c:1647`, `cpu_driver.c:211`.
- Upstream (fetched 2026-12-16 via GitHub API / raw): repo `scarybeasts/beebjit`
  (pushed 2026-12-12, tip `80ed51d4`); tags API; commits-per-file API for
  `os_alloc_posix.c` and `asm/asm_platform.h`; PRs #58, #81; issues #39; raw
  `os_alloc_posix.c` and `asm/asm_platform.h` at master.
- Project records: `docs/progress.md` (2026-12-16 QA#4 entry), `toolchain/pins.md`
  (beebjit section, host-reliability note).