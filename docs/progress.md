# Progress log

Per PLAN.md §11.7 every work package records: milestone, changed files, exact
commands, passing/failing/unavailable cases, memory and cycle deltas, remaining
risks, and the next action. Oldest entries first. Check off PLAN.md items only when
evidence exists here.

---

## 2026-12-15 — Framework setup (pre-M0)

- Milestone: none (framework only).
- Changed files: `.opencode/agents/{researcher,implementer,emulator,qa,performance}.md`,
  `opencode.json`, `AGENTS.md`, `docs/decisions/0000-opencode-framework.md`,
  `.gitignore`, `docs/progress.md`.
- Verified: Strata endpoint `127.0.0.1:8280` serves `qwen4-35b-a3b-gsq-rco-iq3_xxs`
  (status `loaded`, context 262144). OpenCode model registry lists
  `strata/qwen4-35b-a3b-gsq-rco-iq3_xxs` (variants: low, none, budget).
- Commands: `curl -s -H "Authorization: Bearer <configured key>" http://127.0.0.1:8280/v1/models`
  → model listed and loaded.
- Risks: an already-running session may not list the new agents in its sub-agent
  catalog until reload; new sessions pick them up automatically. Strata output cap
  is 32768 tokens per config — keep sub-agent briefs scoped.
- Owner directive (same day): legacy Ollama agents (`ollama-coder`, `ollama-qwen35`)
  removed from the opencode agent config dir. Ollama shares the GPU with Strata and
  must never be invoked concurrently — recorded as AGENTS.md hard rule 2 and in
  decision 0000.
- Smoke test (same day): launched the `qa` sub-agent (session `ses_d8451c022ffemqD6vMJRS4qzMC`)
  with a read-only verification brief. Result: PASS — agent discovered, ran on Strata
  (endpoint served the session; agent file pins
  `strata/qwen4-35b-a3b-gsq-rco-iq3_xxs`), correctly reported role, single-concurrency
  rule, all five framework agents, and confirmed consistency with PLAN.md §11.6.
  No files modified, no shell commands run (permissions held).
  Observations: §11 calls QA "optional" while the framework defines it as a standing
  role (compatible); step budgets (40–60) require narrower re-dispatch for large
  briefs (already an AGENTS.md rule).
- Next action: M0 — repository/tool inventory (delegate to `researcher`), then the
  smallest LLVM-MOS probe and zero-page allocation measurement (PLAN.md §4).

---

## 2026-12-15 — Licence, repository, non-open-source guards

- Licence: MIT selected (permissive; compatible with the Apache-2.0 LLVM-MOS
  components M0 will pin). Added `LICENCE` (Copyright (c) 2026 Scott Moore).
- Git: `git init -b main`; initial commit `1a07fd2` (12 files, 891 insertions).
- Remote: private repo created with `gh repo create BEEBCC --private --source=.`
  and `main` pushed. Verified via `gh repo view scottjmoore/BEEBCC
  --json isPrivate,visibility` → `{"isPrivate":true,"visibility":"PRIVATE"}`.
- Non-open-source policy (owner directive): `references/` (two copyrighted
  manuals, ~1.3 MB) gitignored and never committed. `.gitignore` extended with
  `*.pdf`, `*.ssd`, `*.dsd`, `*.uef` (alongside `*.rom`/`*.ROM`, `/build/`,
  `/artifacts/`); local `.git/hooks/pre-commit` blocks force-added matches.
  AGENTS.md hard rule 5 updated accordingly.
- Hook test: force-added dummy `TESTBLOCK.pdf` → commit refused (exit 1), dummy
  removed. Audits: `git ls-files` shows only the 12 open-source files; history
  contains no blocked material.
- Note: git does not version hooks — the pre-commit guard is local to this clone;
  `.gitignore` travels with the repository.
- Next action: M0 — repository/tool inventory (delegate to `researcher`), then the
  smallest LLVM-MOS probe and zero-page allocation measurement (PLAN.md §4).

---

## 2026-12-15 — M0 started: prove the architecture

- Milestone: M0 (PLAN.md §4). Sequence: (1) environment inventory via `researcher`;
  (2) platform-configuration decision from inventory + upstream evidence;
  (3) smallest LLVM-MOS probes via `implementer` (leaf, nested calls, pointer copy,
  16-bit divide at -O0/-O2/-Os); (4) zero-page &70–&8F experiment; (5) independent
  DFS assembly control + emulator runs via `emulator`; (6) vbcc/cc65 comparison where
  installed; (7) decision in `docs/decisions/0001-toolchain.md`.
- Delegation: one sub-agent at a time (AGENTS.md hard rule 1). Strata endpoint
  verified reachable (127.0.0.1:8280, model loaded) before launch.
- 2026-12-15 — launched `researcher` (session `ses_d844e3ea9ffe6YoMVOohka63Vc`)
  with the M0 inventory brief: compilers, emulators, disk tools, ROMs (hashes),
  SearXNG reachability, upstream llvm-mos-sdk platform check. Evidence expected at
  `docs/hardware/m0-inventory.md` and `artifacts/m0/`.

---

## 2026-12-15 — Versioned git hooks (director task, run parallel with M0 inventory)

- Stashed the pre-commit guard in `tools/githooks/pre-commit` (mode 100755) with
  `tools/githooks/README.md` (activation + test instructions).
- This clone wired via `git config core.hooksPath tools/githooks`; the ad-hoc
  `.git/hooks/pre-commit` copy removed so the versioned file is the single
  source of truth. AGENTS.md hard rule 5 updated.
- Re-tested through core.hooksPath: force-added dummy `HOOKTEST.pdf` → commit
  refused (exit 1), dummy removed and unstaged.
- No second sub-agent launched; `tools/` is outside the researcher's edit scope
  (no file overlap).
- Next action: process the researcher inventory report when it lands.

---

## 2026-12-15 — M0 inventory processed: findings and decisions (director)

- Researcher report spot-verified before acting: evidence files present
  (`docs/hardware/m0-inventory.md` 342 lines; 18 files in `artifacts/m0/`);
  user-local-bin symlinks confirmed broken (stale workspace paths);
  user-home roms dir empty; host clang reports 0 MOS/6502 targets.
- Key facts: no 6502 C compiler installed; llvm-mos-sdk has no BBC platform
  (43 platforms under `mos-platform/`); B-Em built but never run; beebjit,
  cc65, b2/dfsutil/hfdutils unavailable; beebasm 1.10 + 64tass + vasm6502 +
  mmb_utils available; B-Em repo carries 50 hashed ROMs (MOS family incl.
  `os12.rom`, `dfs09`/`dfs226`, 13 Tube clients).
- Reference-register mismatch: `references/Master_Reference_Manual.txt` is the
  Watford *Advanced Reference Manual* (c) 1988, ISBN 0 948663 05 7 — NOT the
  "Master Reference Manual, Part 1" cited in PLAN.md §14. Record in 0001;
  treat the local text as an unidentified edition until resolved.
- Decisions:
  1. Critical path: pin + acquire llvm-mos compiler+SDK. Prefer an official
     pinned prebuilt release (sha256 recorded); fall back to pinned source
     build. Versioned pins/bootstrap/patches in `toolchain/`; installation
     outside VCS (`build/toolchain/` or a recorded local prefix).
  2. Platform: create the smallest `bbc` platform config (PLAN §4.2 fallback);
     structural analogues `mos-platform/{cpm65,sim,common}`; design inputs
     from an SDK clone inspection (no platform created yet).
  3. model-b DFS hypothesis: `dfs09.rom` (8271 FDC) for the classic 32 KiB
     Model B; confirm via OSBYTE 0 / `*FX0` MOS-version probe and a disk
     boot test in B-Em (emulator dispatch). PLAN §2 "MOS 1.20" vs the
     unextracted `os12.rom` string to be settled by the same probe.
  4. All driver/emulator invocations must use absolute paths (broken
     user-local-bin symlinks; not on PATH).
  5. beebjit: attempt a pinned source build for the M1 emulator matrix; on
     failure record UNAVAILABLE and proceed B-Em-only with the gap logged.
  6. vbcc/cc65 comparison (M0 step 5) deferred until the toolchain works;
     assembly control (beebasm/64tass/vasm6502) proceeds meanwhile.
  7. SearXNG degraded (engines timing out) — use direct fetches for §14.
- Framework adjustment: `.opencode/agents/implementer.md` edit scope extended
  with `toolchain/**` (PLAN §3 assigns pins/checksums/bootstrap to that tree;
  director-owned change).
- Evidence committed: `docs/hardware/m0-inventory.md` (+ `artifacts/m0/`
  local-only). Commit `2ea206a` pushed.
- Strata endpoint re-verified reachable before dispatch (hard rule).
- 2026-12-15 — launched `implementer` (session `ses_d8439967cffeD10LBiEgezRKBY`)
  with the M0 toolchain-bootstrap brief: pin+acquire llvm-mos compiler/SDK
  (prebuilt preferred, source-build fallback), verify 6502 compile, inspect
  `mos-platform/{cpm65,sim,common}` for the smallest bbc platform design,
  write `toolchain/pins.md` + `toolchain/bootstrap.sh`. Evidence expected in
  `artifacts/m0/{toolchain.txt,sdk-structure.txt,probes/}`.

---

## 2026-12-15 — M0 toolchain bootstrap: results and decisions (director)

- Implementer report spot-verified: `toolchain/pins.md` + `bootstrap.sh` (mode
  755) present; prefix `build/toolchain/llvm-mos` exists; `clang --version`
  = 24.0.0git @ llvm-mos `a40207a3` matching pins; independent recompile of
  `probe-leaf.c` at -Os succeeds with real 6502 assembly (`.zeropage
  __rc0..`). Committed with this entry.
- Pinned: llvm-mos-sdk **v23.4.0** = `327de902ffc49f8455ca5447b7682bc77be5de05`;
  prebuilt asset `llvm-mos-linux.tar.xz` SHA-256
  `0b1dbc8a2b15db88a1a400a687ea24cf1a38548c5ba9fdd61a473e4580ba00c1`
  (GitHub digest and local recompute match). Method: prebuilt release
  (rolling prereleases rejected as unversioned). Bootstrap tested: idempotent
  reinstall; bad-asset test fails loudly (exit 1).
- Decisions/findings recorded for M0:
  1. Probes must use `-fno-lto` per translation unit — platform configs enable
     `-flto` by default, so bare `-S`/`-c` emit IR/bitcode.
  2. Plain char is **unsigned** in this toolchain (`-fno-signed-char`) — record
     for SPEC.md (PLAN §7 requires explicit signedness).
  3. Zero-page mechanism matches PLAN §6 exactly (`__rc0=0x70`,
     `INCLUDE imag-regs.ld`, `ASSERT(__rc31==0x8F)`); no upstream platform
     uses 0x70 — bbc will be the first.
  4. MOS's own zero-page usage vs `&70–&8F` still needs hardware verification
     (M0 step 4 — emulator dispatch).
  5. Prebuilt ships no LICENSE files — §12 packaging gap; llvm-mos is
     Apache-2.0 WITH LLVM-exception, compatible with our MIT — record in 0001.
  6. Extending_SDK wiki unreachable (Cloudflare 403) — platform design is
     source-derived (`artifacts/m0/sdk-structure.txt`); acceptable evidence.
  7. Sequencing: bbc platform creation next (implementer), then emulator
     dispatch (B-Em bring-up, assembly control, step-4 zero-page MOS program).
- Committed `c81948c` (pins + bootstrap + this log), pushed. Strata endpoint
  re-verified before dispatch.
- 2026-12-15 — launched `implementer` (session `ses_d8428469effeiwBotb5T80kMCz`)
  with the bbc-platform brief: versioned platform under `targets/platform/bbc/`
  (zp 0x70–0x8F, provisional Model B map, raw-image output), reproducible SDK
  wiring via bootstrap/patches, in-tree SDK build against the prebuilt
  compiler, hello-world link proof, then M0 step-3 probes (leaf, nested
  calls, pointer copy, 16-bit divide at -O0/-O2/-Os with -fno-lto).

---

## 2026-12-15 — Director parallel package (while platform implementer runs)

- Owner question answered: the director works concurrently with the one
  active sub-agent (framework allows; no file overlap — implementer owns
  targets/, toolchain/, build/, artifacts/; director owns docs/).
- Zero-page documentation research (references/, read-only): NAUG §2.10
  located verbatim — BASIC reserves &70–&8F for user machine code; &0–&6F
  is BASIC's workspace; other zp locations "may be available" (ch. 12).
  NAUG §6.6 map: MOS fixed workspaces are high-RAM; zp is "var.
  allocations"; no fixed MOS 1.2 zp range in either local transcription.
  Consequence: the step-4 probe must test both scenarios (MOS-only DFS
  path and BASIC-present path). Recorded in the 0001 draft.
- B-Em de-risked for the emulator dispatch: binary
  `<bem-root>/b-em` (ELF x86-64,
  v-fb059ce) runs `--help` headlessly (exit 0); automation options
  confirmed (-disc, -autoboot, -paste, -debug/-exec, -vroot/-vdir, -sp,
  -Fx); ROMs at `roms/{general,os,tube}` (paths match inventory hashes).
  No xvfb/beebjit binaries present — headless strategy and the beebjit
  pinned build stay with the emulator dispatch.
- Drafted `docs/decisions/0001-toolchain.md` (status DRAFT): pins,
  acquisition + rejected alternatives, verified capabilities, zp documented
  evidence, open items, decision rule. Decision line fills after M0
  steps 3–4.
- Committed + pushed with this entry.

---

## 2026-12-15 — Framework: director utilisation rule (owner directive)

- Owner directive: keep the main (Basalt) agent as busy as possible; idle only
  when there is genuinely no work. Codified in AGENTS.md:
  - Hard rule 1 reworded — no idle wait between dispatches; cross-reference
    to the new "Director utilisation" section.
  - New section: five parallel work classes (next-dispatch prep,
    director-owned trees, non-overlapping research, downstream artefacts,
    integration/hygiene) and hard constraints (no file conflicts with the
    active sub-agent's trees, no second sub-agent, prompt turnover, "idle is
    a decision, not a default").
  - docs/decisions/0000: consequence bullet added.
- Precedent: the director parallel package above (0001 draft, zp research,
  B-Em de-risk) was produced under exactly this pattern.
- Next-dispatch prep (same turn): beebjit pin research — upstream is
  `scarybeasts/beebjit` (NOT hoglet67; C, default branch `master`, last
  push 2026-12-12, license NOASSERTION — local test prerequisite only, never
  bundled/distributed). Tags: **v0.9.8 = 0921edac44e4** (pin candidate),
  v0.9.7. No releases/assets → source build required (decision 5 confirmed).
  No local clone exists in Workspace. Full commit SHA to be recorded at
  clone time by the emulator dispatch.
- DFS geometry investigation (director, read-only + /tmp probes):
  - Classic geometry established: 40 tracks × 10 sectors × 256 B = 102,400 B
    `.ssd`; full DFS catalogue layout transcribed from NAUG §16.3.3.
  - beebasm `-do` writes a SPARSE image (512-B catalogue + file sectors;
    probe: 1,024 B for 2 files; catalogue entries match NAUG layout) — open
    question whether B-Em boots it; fallback = own disk builder expands to
    full geometry. beebasm is GPL-3+ (local tool only).
  - mmb_utils "200Kb SSD" mystery RESOLVED: 80-track × 10-sector (Opus-era)
    geometry — not the classic Model B format; M1 baseline stays 40-track.
  - B-Em headless automation VERIFIED: SDL_VIDEODRIVER=dummy/offscreen,
    cwd=repo root, 8 s `-disc -autoboot` run stayed alive (exit 124 =
    timeout kill), no errors. Capture strategy + boot confirmation pending
    emulator dispatch.
  - iDSK is a stub; bin2dsk.sh avoided (network); bbcim/dc2dsk unverified.
  - Full findings: `docs/hardware/dfs-geometry.md` (new).
- SPEC.md skeleton written (DRAFT / PRE-FREEZE, repo root): data-model rows
  tagged [M] (bootstrap-measured: 8/16/32/64-bit ints, 16-bit pointers and
  size_t, unsigned plain char, -fshort-enums, -flto inspection rule, zp
  0x70 mechanism, NAUG §2.10 reservation) vs [P] (target-verification
  pending). Freeze rule recorded per PLAN §7. Root file is director-owned;
  no sub-agent can edit it.
- ROM corroboration for decision 3 — third independent source found: B-Em's
  own machine definition `[model_03]` "BBC B w/8271 FDC" = `fdc=i8271`,
  `65c02=false`, `os=os12`, `rom13=dfs09`, `rom15=basic2`, `tube=none` —
  exactly the PLAN model-b contract (32 KiB, NMOS, MOS 1.20, named DFS).
  `dfs09.rom` strings confirm "Acorn DFS 0.90"; `dfs226.rom` is "Acorn 1770
  DFS 2.26" (1770 FDC — not the Model B baseline). The emulator dispatch
  should start from an equivalent of `[model_03]`.
- Director inventory after this package: all remaining M0 work is either in
  the implementer's active trees (targets/, toolchain/, build/, artifacts/,
  tests/) or blocked on its platform/probe output (0001 decision, emulator
  brief finalisation, M1 manifests, ABI.md). Declaring director queue empty
  per AGENTS.md "idle is a decision" until the platform report lands.

---

## 2026-12-15 — M0 bbc platform: implementer report (step budget reached) + director verification

- Implementer (`ses_d8428469effeiwBotb5T80kMCz`) reached its 60-step cap:
  Phase A (platform) mostly complete and proven; Phase B (step-3 probes) not
  started. Per AGENTS.md: re-dispatch with narrower scope, never assume
  completion.
- Delivered + versioned: `targets/platform/bbc/{CMakeLists.txt,clang.cfg,
  link.ld,stack.S,putchar.c,bbc.S}`; `toolchain/bootstrap.sh` extended
  (steps 4-5: platform wiring, common+bbc-only build, Ninja cross-configure,
  wrapper symlinks, hash idempotency marker, smoke test); `tests/m0/
  hello-bbc.c`.
- Director spot-verification — all pass: platform files present;
  `mos-bbc-clang{,++,-cpp}` + `mos-bbc.cfg` installed in the prefix;
  `build/sdk-bbc/smoke.img` = 95 B raw image; `hello-bbc.c` compiles to real
  6502 asm (`.zeropage __rc0..`); **bootstrap re-run exit 0 via skip path
  ("bbc SDK already installed", platform hash `a5bfb451…`)** — closes the
  report's unfinished item "idempotency not re-verified".
- Key claims recorded for 0001: `__rc0=0x70` + `ASSERT(__rc31==0x8F)`; lld
  accepts the empty zp region; `-mlto-zp=0` (portable profile, only
  &70–&8F); provisional ram `&1900–&7BFF` (25,344 B, MODE 7); 2 KiB
  provisional stack (`__stack`=0x215F top, grows down); ABI measured (1st arg
  A, 2nd X, return A; `__rc0/__rc1` = software stack; zp regs caller-saved
  across calls); `TRIM(ram)` raw image excludes NOLOAD sections; `_fini` is a
  section-chain marker; crt0 members pulled on demand.
- Unfinished (handed to the follow-up dispatch): hello compile+link proof +
  `artifacts/m0/platform-build.txt`; RAM-overflow negative fixture; the four
  step-3 probes at -O0/-O2/-Os with `-fno-lto` + NMOS-legality scan +
  measurement tables; TRIM(ram) re-check with real data/BSS; forced-zp stays
  honestly "unproven" (inconclusive result stands).
- Top risk carried forward: MOS zero-page usage vs &70–&8F unverified until
  the hardware probe (emulator dispatch, M0 step 4).
- Versioned platform work committed with this entry.
- 2026-12-15 — dispatched narrow follow-up `implementer`
  (`ses_d8409f09fffeU5VFbVd8X7oTjw`): hello compile+link proof +
  `platform-build.txt`; RAM-overflow negative fixture; TRIM(ram) re-check
  with real data/BSS; forced-zp honest "unproven" note; the four step-3
  probes via ONE batched runner script (`run-probes.sh`) with measurement
  tables + NMOS-legality scan. Bootstrap idempotency removed from scope
  (director-verified). Step-budget strategy mandated: write script → run
  once → interpret.
- Director parallel package (same turn): 0001 updated with the bbc-platform
  section + open-items refresh; `ABI.md` skeleton written (DRAFT/PRE-FREEZE,
  [M]/[P] tagged — calling convention, zp, interop, startup/exit, freeze
  rule). Committed with this entry.

---

## 2026-12-15 — INCIDENT: Strata engine crash (follow-up implementer lost)

- The follow-up implementer (`ses_d8409f09fffeU5VFbVd8X7oTjw`) terminated in
  `error`: supervisor reported "the GPU reported a fatal error 3 times in 10
  minutes, so the engine is not started again" — last error: "verify: layer
  35 never rang (an illegal memory access was encountered)". Policy: a
  request after 10 minutes tries again; the next request restarts it.
- Diagnostics at discovery (~23:21–23:30):
  - Strata server process alive (control :8097 profile
    `launch-gsq-rco-iq3_xxs-256k`; API :8280) but `/v1/models` returns an
    EMPTY list — engine down, not yet restarted.
  - RTX 2070 (GPU 0): idle, 18 MiB used, 40 C. RTX 5060 Ti (GPU 1):
    **15,546/16,311 MiB used (95%)**, 60 C, driver 620.85.02, CUDA 13.5.
  - The single large consumer is PID 3966104 = **basalt (the director's own
    engine)**: `basalt --serve --model Qwen4-35B-A3B-NVFP4.basalt --kv k8v4
    --max-context 524288 --spec 6 --pool-workers 11` = 14,794 MiB on the
    5060 Ti. NOT touched (self-preservation). Ollama: no models loaded —
    not a contributor at discovery time.
  - Temperatures/power nominal; no driver errors visible. Likely factor:
    VRAM contention/pressure on the 5060 Ti (and/or an engine/quant kernel
    fault) — for the owner to resolve; not actionable by the agent team.
- Partial-work check: **clean** — `git status` clean; `tests/m0/` unchanged
  (hello-bbc.c from the previous run); `artifacts/m0/probes/` contains only
  earlier-run files (22:23–22:25); `platform-build.txt` never written. The
  dead agent produced no recoverable output; the follow-up brief is re-runnable
  as-is once the engine is back.
- Action: log incident; probe engine recovery via Strata's read-only CLI
  (`status`, `engine`, `logs`); re-dispatch the identical follow-up brief
  when `/v1/models` lists the model again. No service restarts or process
  kills by the agent team — owner decision.
- CLI findings: `strata.py status` shows "Model qwen4-35b-a3b READY" with
  GPU-1 telemetry 15.2/15.9 GiB (99%) — the same card basalt occupies
  (14,794 MiB); recent completed requests carried 211k–217k-token inputs
  (sub-agent sessions run near the 256K profile limit). `strata.py engine`
  offers only `calibrate` (no manual restart); `strata.py logs`: "request
  activity is unavailable on this server". Endpoint still empty at ~23:50
  despite repeated post-cooldown requests.
- Infra assessment for the owner: basalt (512K-context profile, ~14.8 GiB)
  and the strata 256K profile cannot coexist on the 16 GiB 5060 Ti; the
  slow sub-agent runs (minutes each) are consistent with VRAM pressure /
  partial offload. Options: reduce basalt --max-context, reduce the strata
  profile context, move engines across the two cards, or restart the strata
  service after freeing VRAM. Owner decision; agents take no infra action.

---

## 2026-12-15 — M0 steps 2–3 COMPLETE (director-executed during outage)

- Per the owner's standing directive ("never stop while there is work that
  can be safely completed") and Basalt's programmer role, the follow-up
  brief was executed DIRECTLY by the director while Strata is down. The work
  was mechanical scripting — no LLM backend required — and it validates the
  dead agent's platform claims by execution.
- Versioned test infrastructure added: `tests/m0/{p-leaf,p-nested,
  p-ptrcopy,p-div16,overflow-ram}.c` + `tests/m0/run-probes.sh` (batched
  runner; evidence to gitignored `artifacts/m0/probes/step3/`).
- Methodology corrections caught and fixed (PLAN §9 discipline):
  1. First runner pass FLAGGED beq/bne/tya — the director's NMOS allowlist
     was missing documented branches + tya (allowlist bug, not codegen);
     fixed, added bcc bcs bmi bpl bvc bvs.
  2. O2/Os constant-folded the literal-input probes (p-nested folded to
     118 B) — probes hardened with volatile inputs; expected values
     unchanged and host-gcc cross-checked (44 / 2 / 16 / q=234 r=96
     sinks=-4290).
- Results (evidence: `artifacts/m0/platform-build.txt`,
  `artifacts/m0/probes/step3/summary-tables.txt`):
  - Hello proof: images 343/215/145 B (O0/O2/Os), entry &1900, raw 6502.
  - RAM-overflow fixture REJECTED (driver exit 1, lld region report; M1
    translation requirement recorded in 0001 open item 6).
  - TRIM(ram) verified on real data+BSS: image = LOADED extent exactly
    (676 B = &1ba4−&1900 for p-ptrcopy O0).
  - zp: `.zp.data/.zp.bss` size 0 at &90 in all 12 images; `__rc0`=0x70,
    `__rc31`=0x8f asserts pass; 2 KiB `.noinit` stack, `__stack` at top.
  - Probes (image B, O0/O2/Os): leaf 254/134/134; nested 862/260/260;
    ptrcopy 676/218/218; div16 990/930/930 (divide helpers ~700 B kept at
    all levels). NMOS allowlist scans CLEAN ×12; nop-encoding check clean.
  - Runner verdict: PASS. Forced-zp placement: honestly UNPROVEN (recorded).
- M0 status: steps 1–3 complete (inventory, platform, probes). Remaining:
  step 4 (zero-page MOS program on B-Em — top risk; needs Strata recovery
  for the emulator dispatch) and the 0001 decision fill-in.

---

## 2026-12-15 — Decision 5 RESOLVED: beebjit v0.9.8 built and verified (director)

- Cloned scarybeasts/beebjit at tag v0.9.8 = `0921edac44e4…` (shallow,
  build/upstream/, gitignored). Upstream `build_headless_opt.sh` failed
  under gcc 16 (-Werror with new warnings + a clang-only flag); reran the
  identical script with `-Werror` and `-Wno-unknown-warning-option` removed
  — **upstream sources untouched**. Binary:
  `build/upstream/beebjit/beebjit` (ELF x86-64, 705,536 B; -O3 -flto
  -DBEEBJIT_HEADLESS; self-reports "beebjit 0.9.8").
- Verification: `./beebjit -test` → "Tests OK!" (exit 0). test.rom is not
  shipped in the repo; build.sh's -test-map self-tests not run (noted).
- Automation surface confirmed from -h: -disc0/-disc1, -autoboot,
  -writeable, -mutable (changes written back), **-rom <hex> <f>** (loads
  os12.rom/dfs09.rom directly — no B-Em config dependency), -swram, -1770,
  -master, -compact, -debug/-run/-print (instruction trace), -mode
  jit|interp|inturbo, -fast, -test-map -expect <cycles> (deterministic
  cycle checks for M0 step 6/M6), -log-file.
- Evidence: `artifacts/m0/beebjit-build.txt` + `beebjit-build-noWerror.sh`
  (reproducible relaxed build).
- Strata endpoint still empty at ~23:59 UTC (~45 min post-crash) despite
  post-cooldown requests. Emulator dispatch remains gated on engine
  recovery; the owner's VRAM-contention decision (basalt 14.8 GiB on the
  16 GiB card vs the strata 256K profile) is pending.
- Runtime probe (same turn): headless build requires the `-headless`
  runtime flag (os_sound_null stubs bail otherwise). With it, beebjit
  starts, loads discs and runs; the beebasm sparse-image probe reached
  "unimplemented:misc:write of TUBE region" — root cause + working Model B
  DFS configuration is an explicit emulator-dispatch task. Machine options
  noted: -watford, -opus, -dfs12 (built-in DFS v1.2 ROM for B+8271).

---

## 2026-12-16 — M0 COMPLETE: step 4 INTACT; decision = CONTINUE WITH LLVM-MOS

- Two emulator sub-agent sessions hit the step budget during investigation/
  fixture phases (zero runs each; honest §9 reporting). Per the owner's
  never-stop directive and Basalt's programmer role, the DIRECTOR executed
  the remaining run plan using the agents' versioned tooling (mkssd.py,
  m0run.sh, streamcheck.py) and fixtures (tests/m0/).
- Executed (beebjit 0.9.8 primary): calibration (4–20M cycles — stream
  completes well under 8M; identical outputs prove the artifact is
  tap-side, not truncation), second command + repeat (typed *CONTROL
  re-runs the program), P4 scenario A (!Boot chain → ZPMOS: **INTACT**),
  P4 scenario B (BASIC-active typed *ZPMOS: **INTACT**; *ZPPATN: **PASS**;
  post-exit MOS/DFS health confirmed by later commands), P3 runtime
  (*HELP DFS → **"DFS 0.90"**; runtime MOS string **"OS 1.20"** matches
  PLAN §2 and the static &E825 finding).
- **M0 step 4 verdict: the &70–&8F portable workspace coexists with MOS on
  the tested paths — the plan's top-risk question is answered affirmatively.**
- Fixture/tooling changes this session: control/ctrlloop reworked to
  single-line streams (investigation found VDU CR/LF semantics + RS423
  tap character-duplication artifacts; program-side exactness proven via
  data bytes + E0 0D/11/0C loop constants); streamcheck.py display-bug +
  min-args fixes; verprobe OSBYTE raw-byte emission deferred (hex variant =
  M1 backlog).
- B-Em: offscreen driver enables headless free-run (dummy STARVES video
  ticks — corrects the earlier note); debugger exec-file flow works; bare
  boot reaches the OSRDCH prompt loop; -autoboot does not fire our DFS
  !Boot on model-B; input injection (paste/CR) unresolved → M1 backlog.
  No M0 impact (beebjit covered everything).
- TUBE log attributed: beebjit machine initialisation (reproduces on bare
  boot; bbc.c:1118 unhandled &FEE0–&FEFF write, capped, non-fatal) — not
  BeebCC-caused.
- 0001 decision filled: **CONTINUE WITH LLVM-MOS** (unconditional; all four
  decision-rule criteria met with evidence). SPEC.md §3 + ABI.md §2/§3 zp
  rows promoted [P]→[M].
- Full record: artifacts/m0/emulator/M0-RESULTS.txt (local; run matrices,
  hashes, verdicts, backlog).
- M0 backlog → M1: VERPROB hex variant; B-Em input injection; cycle-exact
  -test-map fixtures (M6); probe output wrappers (optional); lld overflow
  report translation (driver).

---

## 2026-12-15 (~23:45) — Strata recovery + emulator dispatch

- Strata engine RECOVERED: model `loaded` on :8280; new engine processes
  started 23:40. Topology resolved (owner/infra side — no agent action):
  strata engine on the RTX 2070 (7.2/8 GiB used, ~17.7 GB host RSS —
  CPU+GPU offload), basalt remains on the RTX 5060 Ti (15.5 GiB). No VRAM
  contention. Incident closed.
- Strata endpoint re-verified before dispatch (hard rule).
- 2026-12-15 — launched `emulator` (session `ses_d83e9574dffey0t93wa1RvIvjF`)
  with a priority-ordered brief: P1 bring-up + capture strategy (B-Em
  headless verified; beebjit `-headless` flag + TUBE-region bail root
  cause); P2 independent assembly control from disk (beebasm sparse vs full
  40×10×256 geometry — which boots?); P3 MOS version (OSBYTE 0 with
  os12.rom) + DFS pairing (dfs09 vs dfs226); P4 M0 step 4 zero-page
  &70–&8F experiment (both NAUG §2.10 scenarios; post-exit MOS/DFS health).
  Evidence -> `artifacts/m0/emulator/`; versioned fixtures may be added
  under `tests/m0/` (director commits).
- Director parallel package: SPEC.md §4 updated with step-3 measured data
  ([M] promotions: helpers, image extents, NMOS scan verdicts, volatile-input
  probe discipline).

---

## 2026-12-16 (00:00–00:40) — Emulator investigation processed; execution re-dispatched

- Emulator (`ses_d83e9574dffey0t93wa1RvIvjF`) reached max steps: investigation
  + tool-building complete, ZERO emulator runs (honest PLAN §9 reporting —
  run matrix empty, nothing claimed as passed).
- Investigation results (source-verified by the agent): TUBE-region log
  message is NON-FATAL (bbc.c:1118, cap 32; write-source attribution open);
  beebjit loads classic 102,400 B .ssd (disc_ssd.c); B-Em recognises Acorn
  DFS 40×10×256 (sdf-geo.c); B-Em MODE 7 capture route = teletext RAM at
  &3C00/&7C00 (video.c:72/946) + debugger `m` dumps; beebjit `-terminal`
  routes OSWRCH→stdout via an in-memory os12.rom patch; os12.rom =
  "OS 1.20" @ 0x2825 — static resolution of the PLAN §2 MOS-version
  question.
- Tooling built: `tools/mkssd.py` — classic SSD builder + independent `read`
  validator; catalogue encoding cross-checked against NAUG/beebasm/mmb_utils.
- Director spot-verification (2026-12-16): mkssd.py usage/header correct;
  `dd` on os12.rom confirms "OS 1.20" @ 0x2825 (16,384 B file); beebjit
  `-terminal`/`-cycles` confirmed in source (main.c:294/253); B-Em headless
  debugger loop re-run → exit 0; Strata endpoint healthy.
- FRAMEWORK GAP FIXED (director-owned): the emulator agent's edit permissions
  lacked tests/** — the cause of last session's fixture write refusals.
  `.opencode/agents/emulator.md` updated (tests/** allowed; scope line
  updated).
- 2026-12-16 — `emulator` RE-DISPATCHED for the execution phase (session
  `ses_d83b88d8bffeIQVHciFfv1XmSW`): fixtures (control.asm, zp-pattern,
  zp-wrap, zp-mos) → beebasm+mkssd build + dual verification → beebjit runs
  (cycles calibration, stream assertion, TUBE attribution) → B-Em runs
  (teletext-bank capture, return + repeat) → P3 runtime (DFS 0.90, OSBYTE 0)
  → P4 zp experiment (scenarios A/B, post-exit health) → optional probe
  verification. Evidence → `artifacts/m0/emulator/`.
- Committed: `tools/mkssd.py` + agent permission fix + this log.

---

## 2026-12-16 — Parallel sub-agent policy + M0 close-out dispatch

- Owner directive: run the emulator and qa sub-agents in parallel.
  AGENTS.md hard rule 1 + Director utilisation updated: up to TWO
  sub-agents concurrent, only with disjoint editable trees (emulator:
  `artifacts/m0/emulator/**` evidence; qa: read-only). All other hard
  rules unchanged (Strata-only models, no sub-sub-agents, contract-first,
  evidence-not-claims).
- M0 close-out committed: versioned fixtures (`tests/m0/{control,ctrlloop,
  zp-pattern,verprobe}.asm`, `zp-wrap.S`, `zp-mos.c`), run tooling
  (`tools/m0run.sh`, `tools/streamcheck.py`), decision 0001 = CONTINUE
  WITH LLVM-MOS, SPEC.md §3 + ABI.md §2–3 zp rows [P]→[M], run records.
- Dispatched in parallel (first use of the new policy):
  - **emulator**: B-Em headless input injection (M1 backlog) — root-cause
    the paste/CR failure in b-em source, produce a verified headless run +
    capture recipe for ctlA.ssd; evidence under `artifacts/m0/emulator/`.
  - **qa**: independent M0 verification against PLAN.md §4/§5/§9 — pin
    hashes, probe scans, fixture byte-exactness, disc read-backs, one
    beebjit reproducibility run (P4-A), docs↔artifacts consistency.
    Read-only; reports failures, never fixes.

---

## 2026-12-16 — QA report processed: M0 claims HOLD; D1 fixture fix applied

QA independent verification (source rev d734e17, clean tree):

- **Verdict: M0 claims hold.** Items 1 (pins), 2 (probes 12/12 re-run,
  overflow rejected), 4 (discs: both readers agree, titles/opt-bytes/
  contents byte-identical), 5 (P4-A reproducibility), 6 (docs↔artifacts,
  9 claims spot-checked) PASS. **INTACT verdict reproduced byte-identical
  across 3 runs** (exit 0, ~12 s wall, 238 B stdout) with §9-grade
  negative controls: missing disc → exit 1 honest bail; zpB + -autoboot
  (opt 0) → zero ZP-MOS lines (proves the !Boot chain drives the result);
  forced 2 s timeout → exit 124 with verdict_note in meta.txt.
- **D1 (MEDIUM, fixture off-by-one) — FIXED (director):** `<<<BC-START>>>`
  is 14 bytes, so the documented stream is **43** bytes, but the part-1
  loop was `CPX #13` — the fixtures' true emission was `<<<BC-START>>`
  (two '>'). **Re-attribution (D2):** the two-'>' marker in bjj-cal-*/
  bjj-second-1 captures is the program's TRUE output, not an RS423 tap
  drop (the tap artifact is real but separate: cal-20m character
  duplications). Fix: `CPX #14` in tests/m0/{control,ctrlloop}.asm +
  comment/count corrections (D3); rebuilt + verified: e0 0e/e0 11/e0 0c
  exactly once each, full 43-byte literal contiguous, sizes unchanged
  (97/99 B). **Discs still carry pre-fix binaries** — ctl/ctlA/ctlB
  rebuild + streamcheck re-run DEFERRED until the emulator agent releases
  ctlA.ssd; M0-RESULTS.txt corrections (inside its artifacts/ tree)
  deferred to the same pass.
- **D4 (INFO):** QA brief's `build/toolchain/pins.txt` does not exist —
  pins live in `toolchain/pins.md` (+ artifacts/m0/toolchain.txt); all
  values consistent. Brief error, not a repo defect.
- **D5 (INFO, cosmetic):** mkssd.py reader prints !Boot exec 0x03FFFF vs
  info.pl FFFFFF — DFS directory stores only exec bits 16–17, so the
  0xFFFFFF convention marker round-trips truncated by design; documented
  in code (tools/mkssd.py comment), no behaviour change.
- **UNAVAILABLE (not a defect):** headless escape/injection test — beebjit
  has no input-injection surface; B-Em injection = emulator agent in
  flight (M1 backlog item).
- QA scratch preserved: /tmp/opencode/beebcc-qa/ (p4a-recheck×2,
  zpb-autoboot-neg, timeout-discipline, step3 snapshot, rerun log).
- Slot freed → **implementer dispatched for M1 core** (manifest + launch/
  return contract draft + crt0 + <bbc/mos.h> + osnewl + hello fixture +
  disc packaging + beebjit verification; PLAN §5 steps 1–4). Negative
  fixtures (§5 acceptance: zp overflow, incompatible-config refusal) and
  launcher boundary checks (§6:151, OSBYTE &83/&84/&85) queued as
  implementer #2 — parallel-eligible with the emulator's M1 matrix work.
- M1 research inputs recorded (director, references/): MODE 7 = SAA5050
  teletext, 1K display RAM, ASCII chars (MRM:765); !Boot must set
  language+mode explicitly, "may NOT be in Mode 7 or in BASIC at disk
  Boot-up" (MRM:7931); OSBYTE &83/&84/&85 = documented boundary-check
  calls (NAUG:6695–6725). Draft: /tmp/opencode/beebcc-check/
  m1-dispatch-draft.md.

---

## 2026-12-16 — Emulator report processed: B-Em gap RESOLVED; D1 verification complete

- Emulator agent hit step budget with an honest partial report: root cause
  established (trimnl debugger.c:814-819 strips trailing CR from fgets-read
  command lines; `|-` escape → CR 0x0D via debugger.c:712-745; paste queue
  consumed by OSRDCH hooks 6502.c:276-355), recipe skeleton built, proof
  run blocked by a "runtime OS-image anomaly". Director spot-verified the
  citations, resolved the anomaly, and completed every proof run.
- **Anomaly root cause — wrong machine, not wrong ROM**: `-mx=3` is not
  the model flag (real flag `-m3`, main.c:274-275 — sscanf silently fails
  on "x=3" and the config value stands); config resolution prefers
  the B-Em config file (config.c:124 find_cfg_file) whose global
  `model=12` = BBC Master Turbo + mos320. EVERY pre-fix B-Em run booted
  Master Turbo (evidence: b-emlog "model #12" lines; runtime &C000 ==
  mos320.rom@0x0; debugger entry &E364 = mos320 reset ≠ os12's &D9CD).
  All M0-era B-Em observations (FFE0 hit, E364 stepping, "-autoboot does
  not fire !Boot") are INVALID as Model-B evidence — recorded; no M0
  impact (beebjit was primary and correctly configured).
- **Resolution + verification** (isolated HOME /tmp/opencode/bem-home,
  cfg model=3; DISPLAY=:1 required — Allegro links X11, SDL_VIDEODRIVER
  ignored; dummy driver starves video ticks):
  - Boot chain: -m3 -autoboot -disc ctlA → debugger entry D9CD (os12),
    !Boot DOES fire, bp &1931 hit, MODE 7 text at &7DBA — 43-byte stream
    PASS (bem-m3-boot-2: exit 0, 2.4 s; bem-m3-boot-1 documented the
    1743-hit timeout side-effect → clean exit flow = dumps → bclear 0 → q).
  - Injection: CLI -paste '*BASIC|-*RUN CTRLOOP|-' (|- escape; argv path
    avoids trimnl) → exit 0, 2.1 s, 1 hit, stream PASS (bem-m3-paste-3).
  - paste-1/-2 recorded honestly as shell-quoting failures (exit 2).
- Recipe: **docs/hardware/bem-headless.md** (new). M0-RESULTS.txt
  corrected (B-Em section rewritten; backlog item 2 closed; new disc
  sha256s recorded).
- **D1 verification complete** (fixtures + discs rebuilt; !Boot 20 B
  byte-verified; embedded CTRLOOP == fixed binary): beebjit bjj-d1fix-1 =
  197 B stdout with the full 43-byte stream byte-exact — the old "missing
  third '>'" was the fixture's true output (CPX #13), NOT tap loss;
  bjj-d1fix-2 = second command + repeat ×2 full streams, zero truncated
  occurrences. Tap artifact real but separate (cal-20m + PATTERNNNPASSSS
  duplications, QA-verified).
- tools/streamcheck.py fixes: bem-mode capture-file argument (was routed
  to expected-lines) + parse_bem_dump regex requires " :" (breakpoint
  disassembly lines were polluting the reassembly base/offsets). Raw-mode
  regression: PASS.
- User-state note: pre-isolation B-Em runs appended to the user's
  B-Em log file (~495 MB) and saved cmos.bin; the cfg's
  model=12 is unchanged (broken -mx never parsed). Post-isolation runs
  do not touch user config.
- M1: B-Em half of the acceptance matrix unblocked (m1-acceptance-map
  items 1/2). Implementer (M1 core) still in flight.

---

## 2026-12-16 — M1 core implementer report: verified + integrated; matrix/negatives dispatched

- Implementer report (M1 core: PLAN §5 steps 1–4 + beebjit half) processed.
  **Director spot-verification PASSED**: file inventory matches the report;
  `check-manifest.sh` PASS on re-run; `run-m1.sh` exit 0 with fresh
  build-summary + discs (the runner redirects internally to
  artifacts/m1/build-summary.txt — silent stdout is by design);
  bjj-m1-hello-O0 byte-check (exit 0, 182 B, message+LF-CR ×1, VDU 22,7 ×1,
  prompt return); stream-verdicts count-based with negative controls.
- **Committed `6ec24af`** (M1 core): targets/model-b/manifest.txt +
  tests/m1/check-manifest.sh; crt0.S (.init.050 cld) + clang.cfg -Wl,-u +
  CMakeLists; include/bbc/mos.h + bbc.S osnewl; tests/m1/{hello.c,startup.c,
  run-m1.sh}; tools/m1check.py. 6 images (hello 208/154/110 B; startup
  1133/394/251 B — smaller than M0's putchar-variant hello), NMOS clean ×6,
  6 discs dual-verified (mkssd read + info.pl), 7 beebjit runs PASS incl.
  second-command + repeat, return detection, and the sentinel-BSS
  second-invocation proof (`STARTUP OK` ×2, `STARTUP FAIL` ×0).
- **Q2 fixed + committed `38b441d`**: streamcheck.py raw-mode OR-semantics
  for \r\n-escaped lines (previously any line containing an escape could
  never PASS — both variants were required); verified: escaped PASS on
  bjj-m1-hello-O0, plain/multi-line regressions PASS, absent line FAIL.
- **ADR 0002** (docs/decisions/0002-manifest-and-headers.md): manifest =
  BeebCC-specific KEY=VALUE contract layer above the SDK machinery (the
  pinned SDK has no manifest mechanism — verified); `<bbc/mos.h>`
  platform-owned until the driver milestone (Q1 decision; revisit trigger
  recorded).
- **ABI.md integrated**: §1 decimal row → startup forces D=0 via CLD
  (required by `clc; adc` stack arithmetic) [M forced]/[P measured]; §3
  wrapper row → all three opt levels on-target [M]; §4 full launch/return
  contract (launch via *RUN JSR + !Boot preconditions, entry state, startup
  chain order, preservation rules, return detection, budgets, OSNEWL
  byte-order observation Q4: LF CR on tap vs explicit CR LF).
- **SPEC.md integrated**: §5 OSNEWL byte-order note; §6 model-b profile
  [P]→[M] (manifest-fixed: &1900, MODE 7 ceiling &7C00, os12+dfs09+basic2
  runtime-confirmed, 2 KiB stack, heap disabled).
- **Dispatched (two-agent ceiling met)**: EMU — B-Em half of the
  six-combination matrix (hello × 3 opt levels; pre-digested paste-route
  recipe: osnewl-VMA breakpoint from the ELF symbols, `|-` paste injection,
  two-invocation return+repeat evidence; fresh-CMOS isolation per run).
  IMPL#2 — zp-overflow negative fixture, incompatible-config refusal +
  §6:151 preconditions contract text + launcher boundary-check design
  proposal, decimal-entry measurement fixture (Q3), heap formalisation.
  Trees disjoint (EMU: artifacts/m1/bem-* + /tmp disc copies; IMPL#2:
  targets/, tests/m1/ new files, tools/ new files, artifacts/m1/ neg-* +
  decimal-*).
- Q5 recorded (M0 run metas lack the stdin pipeline — FYI for QA
  cross-checks); Q6 backlog (m0run.sh meta echo drops shell quoting —
  cosmetic §9 gap).

---

## 2026-12-16 — IMPL#2 report: negatives + decimal measurement verified + integrated

- **Verification PASSED**: git status = 5 new files, zero modified tracked
  (as claimed); `run-neg.sh` re-run by director: exit 0, "RUNNER VERDICT:
  PASS — negatives rejected with lld reports; heap policy clean; decimal
  entry measured"; decimal evidence chain intact (verdict ↔ run ↔ static
  ordering proofs; stdout 178 B: `D0` ×1, `D1` ×0, `DECIMAL OK` ×1); all
  three lld reports quoted verbatim; rejection dirs empty (no image). One
  false alarm chased down: an evidence file appeared empty because my
  parallel verification read it mid-rerun (race in MY tooling, not a
  defect — re-checked: 169 B, correct content).
- **Committed `3dcf1ec`**: neg-zp-overflow.c (.zeropage placement beyond
  __rc31 → lld '.zp' region overflow 16 B), neg-footprint.c (small file,
  big footprint: NOLOAD .bss + stack over 25,344 B capacity → .noinit
  1864 B over — §6:153 distinction), decimal-probe.S + decimal-main.c
  (.init.040 PHP/PLA probe pre-CLD), run-neg.sh (standing runner A–E incl.
  heap-policy nm check D).
- **Q3 ANSWERED: MOS 1.20 leaves D=0 at entry** (route (a), beebjit
  os12.rom; ordering proof `_start == probe < __bbc_crt0_init`). Contract
  unchanged (CLD forced regardless). Two runner bugs caught + fixed
  honestly by the implementer (DFS 8-char name refusal; grep -a for binary
  captures) — tests not weakened.
- **Integrated**: ABI.md §1 decimal row → [M forced + measured]; §4 entry
  state → measured + new M2-launcher bullet (declared gap, design pointer);
  SPEC.md §6 → 10 published load/run preconditions (route (a)) + declared
  gap ([M build-time]/[P runtime M2]); manifest decimal line → measured
  (comment-only; check-manifest PASS re-verified).
- Deferred (EMU agent still executing tools): crt0.S comment update +
  bootstrap re-run (platform-hash path), m0run.sh meta-echo quoting fix.
- **QA#2 dispatched** (slot freed): M1 acceptance audit (items 3–8 minus
  B-Em matrix halves = UNAVAILABLE-pending), record-keeping (§5.6),
  docs↔evidence consistency, clean-checkout reproducibility attempt
  (staged: clone + check-manifest first; bootstrap timeboxed).

---

## 2026-12-16 — EMU matrix report: B-Em half DONE — SIX-COMBINATION MATRIX COMPLETE

- EMU agent hit step budget with a COMPLETE report (3/3 canonical runs PASS
  + 1 probe run; six failed attempts preserved with NOTE.txt causes per §9).
- **Director byte-verification PASSED** (independent of the agent's
  parsers): metas (exit 0, ~2.0–2.2 s wall, stdout 9681 B, stderr 0 ×3);
  osnewl hits ×2 @ &192D (both hits "4C E7 FF JMP FFE7"); message starts
  at line-aligned boundaries &7D40 ×2 (seg1+seg2) and &7D90 ×1 (seg2),
  tail "43 21" @ &7D50; second echo "3E 2A 52 55 4E 20 48 45" @ &7D68;
  adjacency negative absent; streamcheck bem re-runs PASS ×3; probe run
  (break 1914 = _start exit jump after main returns) hit ×1, exit 0;
  disc spot-check O0 (title/opt 3/len 208/VERDICT OK). Methodology note:
  my first naive text count returned msg=0 — WRONG method (the ASCII
  column splits the message across 16-byte dump lines); corrected to
  line-aligned hex patterns.
- **bem-stream-verdicts.txt written by director** (the agent's honest gap —
  step budget): per-run verdicts, matrix status (6/6 COMPLETE), preserved
  failures with causes, tool caveats, reproduction pointers.
- **bem-headless.md corrected** (agent's empirically-earned findings):
  (a) debugger `paste` COMMAND unreliable (no invocation, try3) → CLI
  -paste-only route + dual-queue pattern for multiple invocations;
  (b) new pitfall 10: the `*BASIC` language transition on fresh CMOS
  DROPS THE FIRST CHAR of the next queued line (try1/try2: ">ODE 7",
  ">RUN HELLO" → BRK trap) — prefer MOS-direct; never mix the prefix with
  following lines in one queue; (c) bclear timing: keep the breakpoint
  armed until after the last hit, `bclear 0` only before `q` (try4);
  (d) streamcheck bem glued-line caveat (base &7C10, 1011/1024 B) —
  regex-free strict parser authoritative for offsets; injection recipe
  updated to the verified dual-queue pattern.
- **Return detection on B-Em**: dual evidence — paste ordering (queued
  line 2 consumed only after invocation 1 returned) + independent probe
  run (break 1914) + on-screen proof (second echo &7D68, second message
  &7D90). Newline evidence = osnewl hit count (0a 0d control bytes do not
  render as teletext characters — stated, not force-asserted).
- M1 acceptance items 1/2 → DONE (map updated). Remaining: QA#2 (in
  flight — items 3–8 minus B-Em halves); deferred fixes unblocked by the
  EMU landing (crt0.S comment update + bootstrap re-run; m0run.sh
  meta-echo quoting) — executed next.

---

## 2026-12-16 — Deferred fixes executed (EMU landed; toolchain + tools free)

- **crt0.S decimal comment**: "NOT assumed (unmeasured)" → MEASURED D=0
  with evidence pointer (artifacts/m1/decimal-*). Platform hash changed →
  `bootstrap.sh` re-run: exit 0 (toolchain prefix, SDK clone, mos-bbc
  driver intact); check-manifest PASS after the change. Full runner
  re-verification (run-m1.sh + run-neg.sh) DEFERRED until QA#2 lands —
  comment-only change (codegen identical by construction), and the
  evidence dirs must stay undisturbed for QA's own re-runs.
- **m0run.sh meta-echo quoting** (implementer Q6): command args + cwd now
  recorded shell-quoted ('arg', internal ' → '\''). Round-trip verified:
  smoke2 `'echo' 'a  b' 'c'\''d'` and smoke3 `'sh' '-c' 'printf "x\n" | cat'`
  — eval of the recorded lines reproduces stdout identically. First
  attempt was incomplete (internal-quote escaping without the enclosing
  wrap) — caught by my own smoke test and fixed before commit.
- Honesty note: smoke-test attempt 1 exited 2 with empty stdout — caused
  by MY test-invocation quoting (argument concatenation mangled), not a
  tool regression; the execution path (line 42) was untouched by the
  edits. Clean re-tests (smoke2/3, variable-built args) pass.

---

## 2026-12-16 — QA#2 processed: M1 audit PASS (items 3–8); D1/D2/D3 dispositioned; QA#3 dispatched

QA#2 (independent M1 audit + clean-checkout attempt) verdict: **items 3,
4, 5, 6, 7 + record-keeping + docs-consistency PASS; item 8 PASS for
build/report/determinism, PARTIAL for emulator-run reproduction (D2)**.
Highlights: startup-proof binary-level verification (same-location
check/sentinel, FAIL branch reachable, .bss NOLOAD across all 3 levels);
NMOS methodology audit (data exclusion verified empirically); zp/heap
independent re-checks (all 6 images); fresh run-neg re-run PASS; decimal
chain re-verified on fresh build+run; clone bootstrap exit 0 (~4 min,
all deps pinned); **6 images + O0 SSDs byte-identical repo vs fresh
clone (§12 determinism)**.

- **D1 (MEDIUM) — disclosed, enhancement queued M3**: startup-fixture
  init-object checks constant-fold at -O2/-Os (QA binary-level proof;
  director spot-confirmed: O2 .data size 0) → init-value verification
  effective at -O0 only; BSS+chain+completion hold at all levels; ×2
  double-invocation record is -O0-only. Disclosure added to startup.c
  header + acceptance-map item 3. PLAN item 3 is satisfied by the -O0
  proof (item 1 requires completion at all levels — met separately).
  Non-foldable variant (volatile/external oracle) → M3 test
  consolidation.
- **D2 (MEDIUM) — FIXED**: tools/bootstrap-emulators.sh (versioned
  beebjit acquisition: pinned clone at tag v0.9.8/0921edac…, embedded
  relaxed gcc command — upstream script minus -Werror +
  -Wno-unknown-warning-option; B-Em/beebasm = documented LOCAL
  prerequisites with recorded revs) + pins.md emulator section.
  **Fresh-build reproduction: exit 0, binary sha256 IDENTICAL to the
  reference (12ddf575…, 705,536 B, "beebjit 0.9.8")** — full
  determinism proof on this host. --check mode verified against the
  existing build (PASS). Item 8's emulator-run reproduction gap closed
  for beebjit; B-Em remains a local prerequisite by necessity (unpushed
  rev, caveat in 0001).
- **D3 (LOW) — partially fixed, rest disclosed**: m0run.sh now records
  `source_rev` (git HEAD) + optional `M0RUN_EXPECTED` (§9 fields;
  smoke-verified). Traces not retained per-run (maps+listings retained
  ×6) — PARTIAL, disclosed in map. Relative-vs-absolute cwd inconsistency
  noted (both reproducible). Historical metas keep the old form.
- **Re-verification after the crt0 platform change** (deferred earlier):
  run-m1.sh exit 0 ("all builds verified; startup chain OK; NMOS scans
  clean; discs built + dual-verified") + run-neg.sh exit 0 (PASS) —
  comment-only change confirmed non-drifting.
- **QA#3 dispatched** (B-Em matrix evidence audit — verdict file claims
  vs raw evidence, reproduce.sh re-run, disc-copy identity, failure
  preservation, return-detection logic review; item 6 of the map).
- M1 close status: items 1–7 + record-keeping evidenced; item 8 build/
  report/determinism done + D2 remediated; awaiting QA#3 for the B-Em
  audit, then M1 closes and M2 dispatches (skeleton:
  /tmp/opencode/beebcc-check/m2-plan-draft.md).

---

## 2026-12-16 — QA#3 processed: B-Em matrix audited PASS — **M1 CLOSED**; M2 dispatched

- QA#3 verdict: **PASS on the B-Em side of PLAN §5 items 1–2** — no
  high/medium defects. Strongest evidence: two independent re-runs of O2
  byte-identical to the recorded capture (stdout sha256 f91e134c… ×3);
  an independent non-anchored parser (64×16 coverage-checked) confirmed
  EVERY verdict-file claim; return-detection logic reviewed sound (the
  contract fixture has no OSRDCH — queued line 2 can only be consumed
  after invocation 1 returned; triangulated by probe1 @ &1914 =
  __exit_return + try3 + screen geometry; honest scope note: would NOT
  generalize to input-reading programs — no M1 gap).
- Five low defects dispositioned (verdict file corrected; nothing
  affecting run validity):
  - D1: streamcheck aux numbers re-anchored per capture type (canonical
    full captures: base &7C10, 2022 B, offset 630; quoted 307/1011 B
    reproduce only on single-dump-set captures).
  - D2: probe1 reproduce.sh written (faithful quoted form from meta;
    fresh /tmp RUNDIR).
  - D3: reproduce.sh RUNDIR hazard documented (verdict file +
    bem-headless.md: always reproduce into a fresh RUNDIR).
  - D4: §9 observations noted — versioned ROM hashes exist
    (m0-inventory.md + pins.md); source_rev auto-recorded since c8d9e86;
    fresh-CMOS procedural (no post-hoc snapshot — cosmetic); wall-time
    variance = host load (stdout byte-identical regardless).
  - D5: try1 header names pre-rename id — historical, left as-is.
- **M1 CLOSED**: all eight acceptance items evidenced (map updated):
  1 six-combination matrix ✓ (beebjit 7 runs + B-Em 3+probe, QA-audited,
  byte-reproduced); 2 message/newline/next-command ✓ both emulators;
  3 startup fixtures ✓ (D1-disclosed folding note); 4 NMOS ✓ ×6;
  5 zp + heap ✓; 6 negatives ✓ (fresh re-runs); 7 preconditions +
  build-time refusal ✓ (runtime launcher = M2, design recorded);
  8 clean checkout ✓ (byte-identical images; D2 remediated — versioned
  beebjit acquisition, fresh-build sha-identical).
- **M2 dispatched** (implementer #3): OSBYTE bindings first (launcher
  dependency: &83/&84/&85 measured on target), layout probes (ABI
  [P]→[M] feed), C↔asm mixed-opt interop + link-time refusal negative.
  Runtime core / remaining bindings / exit-BRK paths / launcher impl =
  later M2 dispatches. Skeleton: /tmp/opencode/beebcc-check/
  m2-plan-draft.md.

---

## 2026-12-16 — QA#4 processed: beebjit side PASS — M1 evidence byte-reproduced on BOTH emulators; new host-reliability finding

- QA#4 hit step budget with a text report; verdict **PASS (item 3
  pending byte-diff)**. The remaining tasks (~1 min mechanical) were
  completed by the DIRECTOR (M0/B-Em precedent):
  - **Item 3 closed: re-runs byte-identical to recorded captures**
    (hello-O2 sha256 5847e4c5…; startup typed 2cf60501…) — the M1
    evidence now byte-reproduces on BOTH emulators (beebjit ×2 + B-Em
    ×3 per QA#3's f91e134c…).
  - Post-rerun disc/img hashing: **12/12 OK** — QA's re-runs proven
    read-only. (First check attempt failed on MY cwd — sha256sum -c
    run from /tmp against repo-relative paths; redone from repo root.)
  - Preserved bail evidence verified (exit 1 + BAILING stderr line).
- QA#4 findings: 170/170 verdict re-derivations, 113 meta checks (0
  faithfulness failures), 102/102 image facts — PASS. Decisive
  round-trip forensics: recorded typed commands fail `sh -n`/`bash -n`
  (the Q6 legacy form) yet all 7 runs have 0-byte stderr → the real
  executions demonstrably used the quoted pipeline form.
- **New MEDIUM finding (QA#4 D1)**: beebjit 0.9.8 intermittent
  ASLR-dependent startup bail — `BAILING: mmap in wrong location
  (expected 0x6000000…)`, exit 1, empty stdout (guest never ran);
  JIT reservation at asm/asm_platform.h:32 uses a non-MAP_FIXED
  mmap hint. Rate 1/3 attempts on this host; **0/9 recorded M1 runs
  affected (evidence valid)**. Disposition: (a) pins.md host-
  reliability note; (b) retry-into-fresh-RUNDIR convention (bailed
  runs kept + reported honestly, never deleted, never patch the
  pinned source); (c) **IMPL#3 follow-up sent** (convention adopted
  mid-dispatch — M2 beebjit runs are at risk on this host);
  (d) **researcher dispatched** (RSR#1: upstream status since v0.9.8 +
  host-side workarounds → docs/hardware/beebjit-aslr.md).
- QA#4 D2/D3 (legacy meta command form; missing source_rev/expected
  fields on the 7 historical metas): known + disclosed; fixed in
  current m0run.sh (c8d9e86+); historical metas keep their form (they
  are records). Compensating evidence for the pre-6ec24af runs:
  05:23 rebuild + hash-verified binaries/discs + byte-level re-runs.
- QA#4 D4 (observation): the 05:23 disc/img rebuild was size-identical
  (crt0 delta comment-only); QA's re-runs validated the current discs.

---

## 2026-12-16 — RSR#1 processed: beebjit ASLR research landed — retry confirmed for M2; -R adopted for M6

- RSR#1 report verified: deliverable `docs/hardware/beebjit-aslr.md`
  (159 lines) + 39 evidence files (`artifacts/rsr-aslr/`, gitignored).
  Director independently re-verified the pivotal upstream claim via the
  GitHub API: PR #58 — state open, mergeable_state dirty, merged false,
  base 416aa90…, body confirms the ~1% startup rate (10/1000), the
  band-shift fix (0x70000000-range), and 1000/1000 clean re-runs.
- Key facts: **no Linux fix upstream** — v0.9.8 is the newest tag ever
  (2022-06-17; zero releases); master tip 80ed51d4 (2026-12-12) still
  carries K_JIT_ADDR 0x06000000; PR #58 open/dirty/0 comments — may
  never merge. A pin bump would be pointless AND break byte-reproduced
  baselines. Mechanism confirmed on-host: non-PIE binary @ 0x400000;
  brk heap spans 39 MB–1.04 GB across 16 probes, straddling the 8 MiB
  JIT window; QA's heap 0x063717e0 lies inside it; jit_init runs
  pre-guest.
- Workarounds: **`setarch -R` VIABLE + verified** (6/6 clean on QA's
  exact command; deterministic heap; identical guest output 203 B and
  wall time — zero timing impact, M6-relevant); env/CLI knobs N/A
  (zero getenv hits in the pinned tree); system-wide settings REJECTED;
  local patch rejected by pins policy.
- **Decisions (director)**: M2 — the retry convention SUFFICES
  (observed rate 1/21 on this host; upstream ~1%); IMPL#3's in-flight
  runs unchanged. M6 — adopt `setarch $(uname -m) -R` as the standard
  beebjit invocation for the benchmark harness (run env fields; retry
  stays fallback; a bail under -R would falsify the mechanism model →
  report as a new discrepancy). No pin bump before M6; watch PR #58.
- pins.md note updated (pending → confirmed facts + M6 decision);
  m2-plan backlog + dispatch table updated.
- **Director parallel pass — ABI promotion worksheet + 3 promotions**
  (while IMPL#3 + RSR#2 run): `docs/m2-abi-promotion.md` created — the
  ledger of every [P] row in ABI.md + SPEC.md toward the freeze gate
  (groups: A promoted / B IMPL#3 in flight / C bindings / D launcher /
  E exit-BRK / F runtime-core / G M6+ / freeze checklist). Three
  evidence-backed promotions executed: ABI §4 payload D-state →
  [M forced + measured] (artifacts/m1/decimal-*); ABI §3 hand-written
  asm workflow + NMOS legality → [M] (M0 run-probes.sh + M1 runners);
  SPEC §3 software stack → [M] (manifest-fixed + disassembly-verified +
  on-target operation; high-water instrumentation tracked separately,
  group G). Remaining [P] rows promote only via director integration
  when named evidence exists.

---

## 2026-12-16 — IMPL#3 + RSR#2 landed: M2 core complete (all three deliverables); bindings reference ready

- **IMPL#3 (M2 core) — RUNNER VERDICT: PASS**, all three deliverables DONE:
  - **D1 OSBYTE binding**: `osbyte`/`osbyte16` wrappers (tail jump /
    jsr-rts); measured **OSHWM=&1900, HIMEM=&7C00 (non-shadow),
    HIMEM7=&7C00** — identical at all 3 opt levels, negative controls 0.
    Launcher rule `load_base >= OSHWM` holds WITH EQUALITY (PART 3
    predicted &0E00–&0F00; measured &1900 = manifest load.base, one past
    memory.excl.low — boundary check must be >=, not >). BYTEV (&20A)
    interception NOT honoured (limitation, launcher-relevant); carry not
    in the C contract (inline-asm only).
  - **D2 layout probes**: 15/15 PASS ×3 opt levels. **KEY FINDING: target
    layout is PACKED (align 1, no padding)** — DataLayout a:8 +
    measurement; natural-alignment hypothesis REFUTED (struct {u8,u16,
    u32,u8} size 8; bitfields size 3). Promotion draft:
    artifacts/m2/abi-promotion-draft.txt (sections A–E) — director
    integration next (worksheet group B). **Corrections C-1/C-2/C-3 to
    ABI.md §1** (current text wrong in two places): further args =
    __rc2..__rc15 (stack = overflow only, NOT the 3rd..13th args);
    only __rc2..__rc19 caller-saved — __rc0/__rc1 (software SP) +
    __rc20..__rc31 are CALLEE-SAVED (clobbering the full zp range
    corrupts the stack pointer); Y is NOT an argument slot.
  - **D3 interop**: I01–I04 PASS (C↔asm both directions, mixed opt
    levels, all -fno-lto; __rc2 slot validated both ways); NEG-M2-1
    zp-overflow rejected with the exact lld report; gc-sections caveat
    measured (unreferenced zp section silently dropped — fixture needs
    the companion symbol reference).
  - Pass-1 evidence preserved (artifacts/m2/pass1/: 4 layout FAILs —
    all fixture errors: P06 oracle arithmetic, P10 stale-bytes
    expectation, P09/P11 alignment hypotheses; + host-oracle va_arg UB
    fix + runner word-split bug — all fixed with evidence, never
    overwritten). No beebjit ASLR bails occurred (convention armed).
- **RSR#2 (bindings reference) — LANDED, verified**: docs/hardware/
  mos-bindings.md (593 lines). Director independently verified the
  address CORRECTIONS against local sources: OSRDCH=&FFE0/RDCHV &210
  (MRM:3574 + NAUG:4072), OSGBPB=&FFD1/GBPBV &21A (NAUG:4077) — the
  dispatch brief had them SWAPPED. Highest-stakes finding: **D1 —
  OSRDCH no-char semantics AMBIGUOUS in NAUG** (blocking vs immediate
  C=1 undecidable from local docs) → resolution must be on-target
  measurement (V2 decisive). 15 ambiguities logged; 32 on-target
  verification items (V1–V32). OSCLI: CR-terminated string, exit
  flags UNDEFINED (never check). OSFILE: DFS 'File not found' bypasses
  the A=0 convention (needs BRK handler). OSGBPB: handle is IN the
  control block (XY+0), not a register.
- **beebjit-aslr.md uncommitted gap caught by RSR#2's git status** —
  RSR#1's deliverable doc was missed by the fc083b6 staging (only
  integration edits were staged); committed now. Lesson: stage the
  deliverable file itself, not just the docs that discuss it.
- **Next**: IMPL#4 dispatched (bindings: OSRDCH deep-dive resolving
  D1/D2/D3 + OSCLI + OSBYTE-0/VERPROB version probe) + QA#5 (M2
  evidence audit incl. independent packed-layout + OSBYTE
  re-measurement); director integrates the promotion draft into
  ABI.md/SPEC.md (worksheet group B) alongside them.

---

## 2026-12-16 — ABI promotion integrated (worksheet group B): CC_MOS corrections + packed layout into the contracts

- IMPL#3's promotion draft (artifacts/m2/abi-promotion-draft.txt §A–E)
  integrated into ABI.md + SPEC.md by the director (QA#5 auditing the
  underlying evidence in parallel; IMPL#4 working bindings):
  - **ABI §1 rewritten**: CC_MOS documented (i8 slots A/X/__rc2..
    __rc15, LE decomposition, same pool for returns; aggregates by
    hidden pointer; variadics stack-passed; function pointers 16-bit).
    **Corrections C-1/C-2/C-3 landed**: further args = __rc2..__rc15
    (stack = overflow only); save classes (caller-saved __rc2..
    __rc19; __rc0/__rc1 + __rc20..__rc31 CALLEE-SAVED — full-zp-
    scratch assumption corrupts the software SP); Y is NOT an argument
    slot. Carry documented as outside the C contract.
  - **ABI §3**: interop promoted [M] (I01–I04, mixed opt, -fno-lto);
    residual [P]: asm-side aggregate interop, per-binding clobber
    tables.
  - **ABI §5 + SPEC §2**: **PACKED struct layout** promoted [M]
    (align 1, no padding; DataLayout a:8 + measurement ×3 levels;
    natural alignment refuted; asm must use packed offsets);
    ptrdiff_t + endianness promoted [M]; new struct/union/bitfield
    row in SPEC §2; enum-layout/fp/wider-arithmetic residuals noted
    with their partial evidence.
  - **SPEC §5**: OSBYTE landed [M] (measured &1900/&7C00/&7C00 +
    limitations: BYTEV not honoured, carry outside C contract);
    OSRDCH/OSCLI in flight (IMPL#4); corrected addresses recorded
    (OSRDCH=&FFE0, OSGBPB=&FFD1 per mos-bindings.md).
- Residual [P] (worksheet ledger): stack direction/alignment; enum
  layout; asm-side aggregates; inline-asm clobber tables; per-binding
  flag docs (bindings dispatch); launcher runtime; exit/BRK paths;
  optional facilities (fp/VLA/atomics — link costs); page-one stack
  budget (M6).

---

## 2026-12-16 — QA#5 processed: M2 core evidence PASSES audit; three low defects dispositioned; RSR#3 dispatched

- QA#5 verdict: **M2 CORE EVIDENCE PASSES AUDIT** — all 9 items
  independently re-derived from the committed 99894b9 fixtures
  (extracted via `git show` into /tmp — immune to IMPL#4 churn); zero
  high/medium defects. Highlights: osbyte-O2 re-run **BYTE-IDENTICAL**
  to the recorded capture (sha256 1ac7c318…, wall 10031 vs 10026 ms);
  packed layout re-verified three ways (static asserts ×3 levels,
  fresh DataLayout verbatim, record-layout dump + negative control
  failing as required); pass-1 forensics **DECISIVE** — pass-1 captures
  preserved the SAME measured values as final (the target measured
  PACKED in pass 1 too; only the oracles were wrong) — fixes justified,
  not goalpost-moving; lld refusal reproduced byte-identically;
  gc-sections caveat reproduced (silent drop, rc=0); NMOS 14/14 images
  clean (fresh + recorded ELFs).
- Three low defects dispositioned:
  - D1 (TYX comment): **FIXED** — tests/m0/run-probes.sh comment
    corrected (TYX $9B IS an official NMOS 6502 mnemonic; conservative
    exclusion documented; strict-subset note 55/56); tests/m1 comment
    made consistent. tests/m2's comment verified to NOT repeat the
    claim — no IMPL#4-tree edit needed. Comment-only; the allowlist
    list itself untouched (no verdict depends either way — whitelist
    growth can only reduce flags, and no image emits TYX).
  - D2 (run-then-commit meta gap): **FIXED** — tools/m0run.sh now
    records `tree: clean|dirty (N uncommitted paths)` alongside
    source_rev (smoke-verified: dirty path shows 6 paths — includes
    IMPL#4's concurrent in-flight edits, exactly what the field is
    for). Historical metas keep their form.
  - D3 (diag cwd relative vs absolute): historical record — noted,
    not fixed (same discipline as prior metas).
- QA#5's two unfinished checks closed by the director: bootstrap
  completion banners verified present in bootstrap-rerun.txt (no
  explicit `rc=` line exists — banners + IMPL#3's reported rc=0 are
  the durable record); layout-disc re-runs remain out of scope (item
  3's osbyte-O2 byte-identical re-run sufficed).
- **RSR#3 dispatched**: ROM version identification (D13 — os12/dfs09/
  basic2 versions from local bytes; blocks definitive §7 file-error
  expectations; RSR#2 recommended it; complements IMPL#4's in-flight
  OSBYTE-0 functional probe).

---

## 2026-12-16 — RSR#3 processed: D13 statically RESOLVED (MOS 1.20 / DFS 0.90 / BASIC 1982); vdfs open item dispatched

- RSR#3 deliverable: docs/hardware/rom-versions.md (309 lines).
  Director independently verified BOTH decisive byte claims: "OS
  1.20\0" @ 0x2825 in os12.rom; "DFS 0.90\r" @ 0x19d0 in DFS-0.9.rom
  (first check attempt used the wrong filename — dfs09.rom vs
  DFS-0.9.rom — redone). Hash verification: both emulator sets match
  QA#5's records, zero mismatches; os12/dfs09/basic/dfs226
  byte-identical across sets.
- **D13 resolved (statically)**: os12.rom = MOS 1.20 (HIGH:
  self-identifying string ×2 + 17-entry command table + 1981
  acknowledgment); dfs09.rom = DFS 0.90 (HIGH: "DFS 0.90" @ 0x19d0 +
  "Acorn DFS" + 8271-era 8 KiB); basic2.rom = BASIC (C)1982 Acorn =
  BBC BASIC II by inference (HIGH for the string; [H] for the "II"
  label — keywords not the discriminator). acorn_dnfs.rom is NOT
  DFS 0.9 (self-identifies NFS 3.60/DFS 1.20); E00DFS090 is a 0.90
  variant — neither used by the harness. m0-inventory §9.1 corrected
  IN PLACE (pointer added — "no extractable version string" was a
  grep-filter miss); §9.3 resolved (dfs09.rom is the model-b
  baseline in both emulators).
- §7 implications recorded: DFS 0.90 semantics apply to all M1/M2
  runs (record hash ea8230cf… per run); the DFS 0.90 OSWORD quirk
  (unknown > &80 → OSBYTE &7F) applies; D6/D7 mechanisms remain
  on-target-only (identification narrows but does not decide).
  OSBYTE-0 runtime probe (IMPL#4): expected X=1 per NAUG §24.4.1;
  deviation = finding, not contradiction.
- **New open item (RSR#3 → emulator/director)**: vdfs.rom (B-Em's
  GPL3 "Virtual DFS", rom14) loads ALONGSIDE dfs09 (rom13) in
  model_03 — which ROM claims disc operations is undocumented and
  matters for §7 disc tests. **EMU#2 dispatched**: B-Em source +
  runtime investigation → artifacts/vdfs/.
- File-bindings dispatch (OSFILE/OSGBPB) unblocked by D13 — still
  sequenced behind IMPL#4 (tree conflict: bbc.S/tests/m2).

---

## 2026-12-16 — EMU#2 processed: VDFS verdict confirmed by runtime runs — M1 B-Em evidence VALID (pure DFS 0.90); §7 guard recorded

- EMU#2 hit step budget with the verdict delivered from source
  inspection + existing M1 bytes: **DFS 0.90 (rom13) mediates; VDFS
  (rom14) INERT at `vdfsenable=false`** (config gate config.c:215;
  serv_boot decline vdfs.c:5054-5056; command gating :5014-5027; slot
  priority 14>13 would favour VDFS IF enabled). Director spot-verified
  all four legs (both cfgs, M1 banner bytes @ 7C70, serv_boot source,
  empty runs dir).
- **Director completed the two designed runtime confirmation runs**
  (M0/QA#4/IMPL#3 precedent — mechanical remainder, ~25 s total):
  - baseline-dfs09 (false): exit 0, 12.6 s; "Acorn DFS" banner ×1; DFS
    disc catalog "BEEBCC M1 (01" @ 7D40 + Drive/Opti lines; HELLO
    executed from SSD ("Hello from BeebC" @ 7E00); FC5E never fired;
    192D ×1.
  - contrast-vdfs-enabled (true — cfg flipped, run, RESTORED +
    verified false; flipped cfg preserved): exit 0, 11.0 s;
    **host-filesystem catalog** (mkcross/, mkvd, scsi, test, hd5/hdf,
    makebem/ + WR/r DWR/ NFS attributes) replaces the disc catalog;
    *RUN HELLO took the VDFS BRK error path at &0100 (not found on
    host fs). **Config gate proven empirically in BOTH directions.**
  - Honest caveats recorded: FC5E detector inconclusive (never fired
    in either config — catalog/BRK behavior is the evidence); VDFS boot
    banner scrolled off-screen (catalog long); binary-vs-source lag
    (2025-05-22 build vs fb059ce source — verdict rests on observed
    behavior, not logs).
- artifacts/vdfs/VERDICT.md written (full record + source citations +
  evidence paths).
- **M1 B-Em evidence: VALID, stands** (all runs vdfsenable=false =>
  pure DFS 0.90; banner + disc catalog + SSD load all DFS behavior; no
  re-qualification). Run-metadata discipline: record vdfsenable + ROM
  hashes in every B-Em run meta going forward (not retro-fitted on M1
  metas).
- §7 guard recorded: responder-check (banner "Acorn DFS" vs host
  catalog) before trusting DFS error semantics in B-Em runs; HAZARD
  documented for vdfsenable=true flips.
- Docs integrated: rom-versions.md resolution section; bem-headless.md
  VDFS section + metadata discipline; m2-plan dispatch table.

---

## 2026-12-16 — IMPL#4 processed: bindings landed — D1 RESOLVED (OSRDCH BLOCKING); A1 argument convention CORRECTED; run-1 violation owned + fixed

- IMPL#4 (bindings dispatch) — run 4 RUNNER VERDICT: PASS (rc=0); all
  three deliverables DONE; D1/D2/D3 resolved on target:
  - **D1: OSRDCH is BLOCKING on an empty queue** (QA=00 → osrdch_ex()
    blocked until the paced 'Z' at t=12s, returned a=5A C=0; -O0/-Os
    identical; D1_DONE token proves non-hang completion). C=1 is NOT
    the empty-queue signal — NAUG §3.2 candidate (a) wins. Scope:
    RS423 path, interrupts enabled (V3 interrupts-disabled untested).
  - D2: ESC pass-through on RS423 (a=1B, C=0, ESCPOST=00 — a received
    ESC is data, not an escape event). **Keyboard path UNTESTABLE in
    the harness** (beebjit stdin = serial-ULA only, source-verified) →
    §7/launcher escape tests need B-Em or hardware.
  - D3: input-stream default RS423 (INFLAG0=01 = NAUG §6.2.5:4223
    "Default: X=1" — the contradicting expectation was wrong); &02
    selection works both ways (V6 PASS).
  - OSCLI: *FX2,1 executed via OSCLI (CLI_EFFECT_OK), *HELP DFS
    returned "DFS 0.90"; V8/V10 PASS, V9 partial (page-crossing
    works), V11/V12 untested (D9 safe-inventory policy).
  - VERPROB: VER_120 + MTYPE=FF + MOSSTR "OS 1.20" — D13 MOS-ROM item
    resolved at RUNTIME; DFS "0.90" string observed (*HELP DFS); DFS
    ROM hash still to be recorded per-run (§7 discipline).
- **A1 CORRECTION (load-bearing)**: IMPL#4 measured 16-bit ARGUMENTS
  in __rc2/__rc3 (NOT A/X — the run-1 "Bad string" root cause).
  Director re-fetched the pinned MOSCallingConv.td and CONFIRMED:
  pointers → RS1-RS7 pairs (RS1 = __rc2/__rc3, "so indirect addressing
  modes work without additional copying"); i8 → A/X/__rc2..__rc15;
  i16+ non-pointer → stack (.td fallback); returns unchanged (uint16
  → A/X; uint32 → A/X/__rc2/__rc3, measured). ABI §1 corrected
  (header + further-arguments row); correction note
  artifacts/m2/m2-diag-abi-a1-correction.txt; promotion draft left
  untouched (report artifact). QA#6 verifies independently. Also
  recorded: interrupt-entry CSR (A/X/Y/__rc2..__rc31 saved — .td,
  §7 reentrancy basis) + variadic prototype requirement (.td).
- Wrapper designs: osrdch (tail jmp, carry discarded) + osrdch_ex
  (pha/bcs/pla → C in the high byte — lossless, no sentinel
  collision); oscli caller-supplied CR (no strlen, no buffer writes);
  **RTS+1 bias MEASURED** (manual return pushes before JMP-vectored
  calls must be label-1 — run-1 KIL root cause; CNPV call-emulation
  pattern reusable for vector routines).
- **Process violation (owned, honest)**: run 2 overwrote run 1's
  run-dir CONTENTS (fresh_rid wired only into the bail-retry path).
  Run-1 verdicts survive intact (console + summary; 46
  FAIL/KIL/Bad-string matches counted by the director; KIL diagnosis
  in the trace excerpt); raw bytes of the run-1 dirs lost. Fixed
  before run 3 (fresh-name chaining verified in runs 3/4). QA#6
  audits the violation + fix. §9 note: failing cases preserved at
  verdict level; raw-byte loss disclosed.
- run-m2.sh hazard flagged for the director (fixed RUNID dirs +
  summary rewrite would overwrite QA#5 evidence): IMPL#5 briefed to
  use the run-m2-bindings.sh pattern + guard/deprecate run-m2.sh.
- HEAD moved mid-series (source_rev per run recorded; the tree-state
  field from 16e56ea in active use). No beebjit ASLR bails (12 runs,
  retries unused). Changes committed for integration (7 paths).

---

## 2026-12-16 — QA#6 processed: bindings audit PASS; five checks completed — check 5 REVISED the ABI argument rule (i16 → A/X); .td retained

- QA#6 verdict: **PASS** — the bindings evidence (committed 9209d64)
  substantiates every headline claim. Strongest results: fresh
  rebuilds from committed fixtures **byte-identical** to the run-4
  build products (full PASS-state reproducibility; fixture hashes
  match the committed files exactly); D1=BLOCKING deduction sound
  (feed schedule t=12s + QA=00 + paced-character returns — explicit
  caveat: no capture timestamps, so it is deduction, not direct
  timing); run-1 violation forensically corroborated (dir mtime
  09:27 vs file mtimes 11:07-11:08 = run-2 rewrite; the KIL trace
  shows both MOS's own JSR/RTS proof landing and the pre-fix
  fixture's +1 landing on the $72 operand); fix verified (fresh-name
  chaining runs 3/4; runner wiring covers all paths); §9 metas
  honest (source_rev moved mid-series, recorded per run; tree-state
  field in active use); no ASLR bails; runner evidence-safe pattern
  confirmed; run-m2.sh hazard confirmed REAL (fixed RUNID + summary
  truncation — would overwrite QA#5 evidence).
- **Five unfinished checks completed by the director** (single
  commands, QA artifacts ready in /tmp/opencode/qa-m2-bindings/):
  1. Wrapper objdump: osrdch `jmp $ffe0` ✓; osrdch_ex
     jsr/pha/bcs/pla/ldx/rts + error branch ✓; oscli `lda $72/tax/
     ldy $73/jmp $fff7` ✓.
  2. A1 listing grep ✓ — listings use TABs (QA's space pattern
     missed); `stx __rc2`/`stx __rc3` materialization present at
     every putstr call site.
  3. 65C02-mnemonic scan: 0 hits across all five fresh ELFs ✓.
  4. −1 relocation: R_MOS_ADDR16_HI/LO addends resolve .text+7
     (lbl−1) vs .text+8 (lbl) ✓ — mechanically confirmed (plus
     empirically by the KIL-free runs 3/4).
  5. **caller16/callerptr probe — REVISED the ABI argument rule**:
     i16 non-pointer argument → A(lo)/X(hi) (`lda #42; ldx #0; jmp
     take16`) — NOT stack as the literal .td reading suggested;
     pointer → __rc2/__rc3 ✓. ABI §1 now states the full three-way
     rule: i8 → A/X/RC2+; i16 non-pointer → A/X; pointers → RS pairs
     from __rc2; i32+ UNMEASURED [P] (probe queued — named residual).
     The draft's uint16 row was RIGHT for values; it missed pointers
     entirely (the oscli bug class). Lesson recorded: .td reading
     narrows hypotheses, measurement decides.
- **.td retention (QA#6 gap closed)**: MOSCallingConv.td retained
  verbatim at toolchain/refs/ (+ README with the reading rule +
  probe evidence) — open source (Apache-2.0 WITH LLVM-exception),
  committed so a fresh clone can verify ABI claims offline.
- QA#6 defects: 2 LOW (per-run ROM hash not recorded — §7
  discipline flagged for IMPL#5; run-1/2/3 raw bytes lost — inherent
  to the violation, disclosed, run-4 fully reproducible); INFO
  (46-FAIL accounting nuance — re-derived exactly as the FAIL line
  count; no stdout timestamps — D1 deduction-based); UNTESTED: i32+
  arg placement.
- **Probe-series completion (director, same turn): the i32+ residual
  resolved as a MEASURED-NEGATIVE.** caller32/caller64 probes: i64
  alone → A/X/`__rc2`..`__rc7` (draft A1's uint64 claim confirmed);
  i32 alone (constant/tail-jmp) → A/`__rc2`/`__rc3`/X (non-uniform
  X placement). Form-dependence re-probe (volatile-local + param/
  double-call forms) showed DIFFERENT placement (frame-load via
  RC2/RC3/RC4-ish); mix1/mix2 probes showed the i8 pool advances
  across arguments (i16 after i8 → X(lo)/`__rc2`(hi)). **Conclusion:
  wide non-pointer argument placement is compiler-internal and
  context-dependent — no fixed table.** ABI §1 records the rule
  instead: never hand-write wide-value argument passing; check
  per-TU listings (M0 compile-inspection rule); shape MOS bindings
  as i8/pointer/return (the stable, measured classes). The .td
  literal rule list doesn't even cover i16 — evidence over claims,
  again. Worksheet residual list updated (i32/i64 + mixed-sequence
  entries removed — resolved).

---

## 2026-12-16 — IMPL#5 step-budget: investigation-only completion (zero deliverables); narrowed re-dispatch IMPL#5b

- IMPL#5 (file-bindings) hit max steps with **zero implementation**: the
  entire budget went to the investigation phase (input reads, NAUG
  extraction, static ROM analysis, disassembler tooling). Per AGENTS.md
  protocol: re-dispatch with narrower scope; never assume completion.
- Investigation findings REAL and cross-checked (director spot-verified):
  - DFS "File not found\r\r" @ 0x142a ✓ (matches RSR#2); MOS
    "File not found\0" @ 0x3676 ✓ (matches RSR#3/rom-versions.md).
  - Zero absolute-pointer references to $942A in the DFS ROM (message
    reached via fall-through/computed addressing).
  - DFS error helpers ($805B/$8065/$802B) do NOT return cleanly —
    matches NAUG §8.13 ("should not return… TXS + JMP reset") →
    **error paths likely do not resume the program** (key design fact
    for the OSFILE binding).
  - MOS BRK-related code at $DEA9/$DEBB; beebjit facts: DFS in slot
    0xD; write_track callback + is_writeable (guest writes to the
    in-memory image OK); NMOS KIL = logged state (7 cycles);
    stop_cycles exit 0xFFFFFFFE.
  - Disassembler tool: artifacts/m2/diag-brk-static/dis6502.py
    (6587 B, gitignored — handed to IMPL#5b).
- **Budget lesson (recorded, third occurrence)**: broad briefs exhaust
  Strata step budgets during investigation. IMPL#5b brief: investigation
  PRE-DIGESTED (this entry + mos-bindings.md), implementation-first
  instruction (≤~10 reads before the first build/run), scope split:
  - **IMPL#5b (dispatched)**: BRK error-path probe (minimal OSFILE
    error measurement — resume-vs-terminate question) + OSFIND
    binding/fixture (V30) + evidence-safe runner (run-m2-files.sh) +
    run-m2.sh deprecation guard.
  - **IMPL#5c (queued, depends on 5b's BRK findings)**: OSFILE +
    OSGBPB bindings/fixtures (D4-D10 measurements ride with them).

---

## 2026-12-16 — Owner policy change #2: GPU topology / Strata concurrency ceiling (compliance action taken)

- **Owner directive**: never run two sub-agents on Strata at the same time
  (Strata = RTX 2070, 8 GB); when two agents are needed, run one on Basalt
  (RTX 5060Ti, 16 GB).
- **Compliance action**: two Strata agents were in flight when the rule
  landed (EMU#3 keyboard-feasibility + IMPL#5b file-bindings phase 1). The
  newer dispatch (IMPL#5b, minutes old — minimal progress) was interrupted
  via session.interrupt; its brief was preserved at
  /tmp/opencode/beebcc-check/impl-5b-brief.md and re-dispatched on Basalt
  (`basalt/qwen4-35b-a3b`, verified via the models tool — standard tier;
  new session ses_d8063365dffe). EMU#3 continues as the ONLY Strata agent.
  Net work lost: zero.
- AGENTS.md hard rule 2 updated (owner policy change, second today; the
  first was the two-agent ceiling, d734e17). The "never override a
  sub-agent's model" exception is narrow: second concurrent agent only.
- Long-brief pattern note: the re-dispatch call initially exceeded the
  tool argument limit (long prompt degeneration) — switched to the
  FILE-BRIEF pattern (brief written to /tmp, dispatch via a compact
  pointer). Use for future long briefs.

---

## 2026-12-16 — EMU#3 processed: keyboard source investigation complete + decisive; experiment handed to EMU#3b

- EMU#3 hit step budget with the SOURCE investigation complete (no
  evidence written — budget spent on investigation): **B-Em has NO
  headless keyboard-injection interface** — host keys reach the
  emulated keyboard matrix only via the Allegro/X11 GUI event path
  (keyboard.c key_down → bbcmatrix; director verified all four
  load-bearing citations: matrix write, sysvia timer1→IRQ intnum=1,
  paste → os_paste_start only, FDC-only NMI). CLI/debugger/GUI paste
  is strictly the RS423 path — the EMU#2/IMPL#4 D2 finding is now
  fully source-mapped.
- **Feasibility: xdotool synthetic X11 key events to the B-Em window
  (DISPLAY :1)** — designed experiment (kb-inject-1) ready, NOT
  executed (budget). Two unverified risks: Allegro XSendEvent
  acceptance (fallback windowactivate+XTEST, brief focus steal);
  F10 KEY_CHAR emission (fallback break DC1C = 100 Hz IRQ handler).
- **V3 source finding**: B-Em NMI is FDC-only; the 100 Hz keyboard
  scan rides sysVIA timer1 → IRQ — with I=1 the scan does NOT run on
  the emulated machine (unlike real hardware's unmaskable NMI).
  Emulator-vs-hardware divergence candidate — flagged from source,
  NOT runtime-verified.
- **EMU#3b dispatched** (file-brief pattern:
  /tmp/opencode/beebcc-check/emu-3b-brief.md): experiment execution +
  risk resolution + VERDICT.md/recipe + optional D2-keyboard/V3
  probes + honest fallback verdict. **Strata** — compliant with the
  new GPU policy (IMPL#5b on Basalt; 2070 single agent).
- Launcher design escape-decision updated (EMU#3 source verdict;
  recipe pending EMU#3b).

---

## 2026-12-16 — IMPL#5b processed: BRK error-path RESOLVED (trapable + rescuable); OSFIND landed; P1 adjudicated (measurement beats NAUG blanket)

- IMPL#5b (Basalt re-dispatch, file-brief pattern) — step budget hit,
  but deliverables 1+3 COMPLETE and 2 complete with one honest
  instability (SYN1). **BRK findings (the 5c design input)**:
  - OSFILE A=5 (catalogue), missing name → **plain return A=00** (no
    message, no BRK, no reset). **P1 ADJUDICATION (director)**: the
    measurement on the pinned ROMs (DFS 0.9.0 / MOS 1.2 / beebjit)
    outranks NAUG:11680's blanket "never returns 0 or 2" for this
    input; the runner's FAIL M flag is honest by design. Attribution
    (DFS vs MOS generic — FILEV &212 hook state unmeasured) → 5c
    measures it.
  - OSFILE A=255 (LOAD), missing name → **TERMINATED**: DFS-internal
    "File not found\r\r" (@0x142A — the \r\r suffix matches the DFS
    string, NOT MOS's @0x3676) + "Bad program" (basic.rom @0x3EA2) +
    stream end; post-call tokens absent = termination evidence.
  - OSFIND double-open → FATAL ("File open" = DFS-composed message:
    fragments "File "@0x2E + "open"@0xF06, no contiguous string in
    any ROM).
  - **The fatal path IS a trapable BRK, and the candidate handler
    RESCUES it** (DP-BRK + SYN2-BRK digit-name rescued; program
    resumed to OSFND-DONE; entry I=0; default BRKV=&B402 measured,
    attribution unresolved — static pass queued). **Longjmp
    feasibility PROVEN** — the OSFILE binding can offer an optional
    handler/resume contract (save SP + resume addr; handler
    SEI/count/TXS/JMP-indirect).
  - SYN1 (empty name) UNSTABLE (run 2 BRK+rescue vs run 4 plain
    return h=11) — honestly recorded; stability rerun queued for 5c.
- **OSFIND binding landed**: osfind/osfind_close (entry &FFCE/FINDV
  &21C — director independently verified: stub bytes `6c 1c 02` at
  os12.rom file offset 0x3FCE + wrapper source). Measured: create
  h=12, input-open h=11 on created file, random works in clean
  state, **MISS h=00 non-fatal** (NAUG:11267-11272 ✓), close-all
  releases handles (flow proof), close-specific gap (needs OSGBPB —
  5c). V30: open ✓✓✓, missing ✓, bad-syntax BRK PARTIAL (digit-name
  + double-open rescuable; empty-name unstable).
- Runner + guard: run-m2-files.sh (evidence-safe: fresh_rid ALL
  paths, DFS ROM hash ea8230cf… recorded per run + header,
  scratch-disc convention, FILTERED assertions — beebjit host-log
  interleaving root-caused at interp.c:225, raw kept); run-m2.sh
  deprecation header + blocking guard (tested rc=1; escape hatch
  NEVER exercised — verified).
- Run history §9-honest: run 1 died at double-open (evidence KEPT —
  drove fixture redesign); run 2 m1check FAIL (host-log interleaving
  → filter approach); run 3 runner crash (SOA bug — kept + fixed);
  run 4 all green except the by-design FAIL M.
- Dispatched: **IMPL#5c** (OSFILE + OSGBPB bindings/fixtures +
  rescue contract + D4/D5/D7/D8/D10 + SYN1 rerun + FILEV
  attribution — **Basalt**, second agent) + **QA#7** (5b evidence
  audit — **Strata**; GPU policy compliant: 2070 single agent).

---

## 2026-12-16 — IMPL#5c processed: OSFILE/OSGBPB bindings landed + OSGBPB core MEASURED (run 1); 5b probe defect found; 5c2 re-dispatched

- IMPL#5c (Basalt, file-brief) — step budget hit; SUBSTANTIAL PARTIAL:
  bindings/fixtures/runner landed + build clean + run-1 measured
  (director spot-verified: summary verdict, osgbp tokens, syn1rep
  tokens, wrapper sources, defect mechanism); run-2 verification pending:
  - **OSGBPB core measured (run 1, bjj-osgbp-O0 exit 0)**: write
    complete (pointer advanced 0→8, count zeroed — complete-transfer
    update); **round-trip PASS** (R2=01); **D10 EOF side RESOLVED**:
    op-4 at-EOF read = C=1 + block update (non-fatal; file length =
    8 written bytes, NOT the 16K create-default); far-past-EOF op-3
    read = **fatal** DFS-composed "File read only" + "Bad program"
    (same message-composition mechanism as 5b's "File open"); handle
    at XY+0 confirmed; block-update fields exactly per NAUG. Fixture
    reordered after the E3 death (required phases before risky
    probes; EFA last) — run-2 confirms.
  - **OSFILE landed (wrapper + ERROR-PATH CONTRACT in mos.h)**:
    run-1 died silently inside SV0 — diagnosis: block end-field
    (+14..+15)=0000 → inverted/huge save range [start, 0); fix
    applied (end=start+64, host-style top bytes) — run-2
    verification pending (D4 end-field hypothesis).
  - **P1 attribution resolved at vector level (run-1 header,
    evidence banked)**: IFLAG=30 BRKV=B402 FILEV=FF1B FINDV=FF2A
    GBPBV=FF27 BYTEV=E772 — all vectors in the MOS ROM band
    (&C000-&FFFF), none in the DFS sideways band → **MOS generic
    answered A=5; DFS participates via the filing-system protocol
    (messages), not vector hijack**.
  - **5b probe defect found (DIRECTOR DECISION: fix AFTER QA#7
    audit — the audit target stays the committed 5b state)**:
    brk_osfind_syntax loads X/Y then `jsr osfind` — the wrapper
    overwrites X/Y from stale __rc2/__rc3 → 5b's SYN names never
    reached OSFIND; 5b's "SYN1 instability" was NAME-POINTER
    CONTAMINATION. Corrected raw-entry probe (brk_osfind_name,
    additive) + syn1rep.c 5× measurement: **4/5 BRK+rescue, 1/5
    plain (first iteration only)** — the empty-name BRK path is
    real, iteration-state-dependent. Runner tally bug pending
    (token spec T01..T05 vs T1..T5 mismatch — run-1 rate line
    wrongly read 0/5; director verified the raw tokens).
  - D5/D8 not measured (run-1 died before those phases — run-2);
    D7 disc-full: **DIRECTOR DEFERRAL** (honest gap for now; the
    exit/BRK dispatch owns §7 disc-full tests; fill-loop recipe
    optional there).
  - Invariants: zp 0 + __rc31=8f ×3 images; NMOS clean; call sites
    confirm the corrected ABI; evidence discipline clean (only new
    paths; 5b's evidence untouched).
- Dispatched: **5c2 re-dispatch (Basalt)** — runner fixes + run-2 +
  verdicts (narrow brief carrying 5c's state). QA#7 remains QUEUED
  (EMU#3b holds the Strata slot + two-agent ceiling).

---

## 2026-12-16 — EMU#3b processed: keyboard-injection verdict FINAL (synthetic X events dead on rootless Xwayland); owner-restart check; 5c2 + QA#7 dispatched

- **Owner restart check**: the machine was NOT actually restarted
  (uptime 2 days, boot 2026-12-14) — /tmp (tmpfs) fully intact; the
  pre-restart preservation (artifacts/preserved-tmp/, 191K) stands as
  harmless insurance for a future real restart. Push completed
  (32bdc55).
- **EMU#3b processed** (step-budget honest-partial; kb-diag run-3
  completed by the director; X session alive post-check):
  - **VERDICT FINAL: synthetic-X-event keyboard injection does NOT work
    in this harness — keys, mouse, AND F10, via BOTH routes (XSendEvent
    + XTEST), zero events delivered.** Root cause: DISPLAY :1 =
    rootless Xwayland over the user's Wayland session; `getwindowfocus`
    returns invalid window 1 (68 warnings in run 1). Runs: kb-inject-1
    (XSendEvent keys — FAILED exit 124, honest), kb-inject-2 (XTEST
    keys — FAILED exit 124), kb-inject-3 (kb-diag: mouse + F10 both
    routes — clean exit 0, ZERO keyboard/mouse lines in the session
    b-emlog). Keyboard injection requires a real X session with focus
    or hardware; the harness machinery itself is proven (parameterised
    for a positive control on a real-input display, MODE=xtest).
  - Source chain (EMU#3, director-verified) stands as the real-input
    feasibility evidence: KEY_CHAR → keylookup → bbcmatrix → 100 Hz
    VIA scan; KP_Multiply → vkey 0x5b = `*` mapping source-verified
    (runtime echo UNVERIFIED — no keys arrived).
  - V3 divergence candidate (source-level): NMI FDC-only + keyboard
    scan = sysVIA IRQ → I=1 blocks the scan on the emulated machine
    (unlike real hardware). UNVERIFIED-RUNTIME.
  - §7 implications: escape/input fixtures cannot be tested headless
    via synthetic events here — real X session/interactive/hardware
    needed; RS423-path results (IMPL#4) unaffected; beebjit unaffected.
  - artifacts/bem-keyboard/VERDICT.md written (director, from EMU#3b's
    report + kb-diag results).
- **Restart-interruption reconciliation**: m2-plan/progress had said
  "5c2 dispatched/in flight" when the stop landed — 5c2 was NEVER
  dispatched (interrupted before dispatch); the commit message
  (32bdc55) recorded the fact. Now actually dispatched.
- **Dispatched (GPU-compliant 1+1)**: 5c2 (Basalt — runner fixes:
  syn1rep token specs + CRA presence-aware; run-2 verification; D4
  end-field confirmation) + QA#7 (Strata — 5b evidence audit at
  committed 2f60ab6, incl. the 5c-found brk_osfind_syntax clobber
  mechanism verification).

---

## 2026-12-16 — IMPL#5c2 processed: file-bindings COMPLETE (runs 1-4, run-4 clean PASS); D4/D10/CLS1 resolved; launcher dispatched

- IMPL#5c2 (Basalt) — step budget hit at the finish line; **file-bindings
  dispatch COMPLETE**: fixes (a) syn1rep tokens + (b) CRA presence-aware
  verified (dry + live) + iteration-discovered decode fixes disclosed
  honestly (W1/RW/RR two-digit compare bug — one mislabeled FAIL Q-R
  line each in runs 2/3 summaries; recorded evidence NOT rewritten;
  fix live from run-4). Runs 2/3/4 all exit 0; **run-4 clean PASS**
  (director verified: verdict line, zero real FAIL lines — the two
  "FAIL" grep matches are the runner doc header + NOTE-Q cross-ref).
- **D-item finals (director spot-verified tokens)**: **D4 CONFIRMED**
  (op 0 saves [start, end): END at +14..+15 4-byte host-style; SV0
  a=01 with the end-field fix — run-1's silent death gone); **D10
  fully resolved** (E2 op-4 at-EOF S=01 + block update; E3 op-3 at-EOF
  S=01 NOT fatal — disambiguator; file length = 8 written bytes;
  far-past-EOF op-3 FATAL "File read only" re-confirmed run-4;
  closed-handle read FATAL "Channel" banked run-3); **CLS1 released**
  (close-specific works: reopen + RW/RR S=00 functional proof);
  **D5-write enforced** ("File locked" — MOS error path, never BRK;
  attr echo $0A = bit 3 + extra bit 1, observation recorded); **D8
  returns** (op 7 non-fatal on model-b; depth — A value + catalogue —
  queued); C5M plain a=00 re-confirmed (NAUG:11680 discrepancy stands).
- **SYN1 rate: 4/5 BRK + 1/5 plain-first-iteration, streams
  byte-identical across runs 1-4** (deterministic on this stack);
  5b's contaminated baseline stands explained.
- **Director decisions (5c2 open questions)**: D8-depth + D5-delete
  (second locked file) → queued close-out dispatch (small fixture
  work); PB A=00 + attr $0A + next-addr quirk → recorded as measured
  discrepancies (measurement beats NAUG on pinned ROMs — SPEC §5
  updated); P1 attribution: vector-level answer banked, researcher-
  grade ROM-identity confirmation SKIPPED (design-independent,
  diminishing returns); syn1rep.c header comment cosmetic → FIXED
  (director, this commit).
- **SPEC §5 + acceptance map updated**: OSFILE/OSGBPB LANDED (row 5:
  5/6 + OSFIND; OSWORD queued; close-out queue recorded).
- **LAUNCHER DISPATCHED (Basalt — QA#7 holds Strata; GPU 1+1)**:
  decision points resolved from 5c2's evidence — load trigger =
  OSFILE op-255 path (load round-trip CONFIRMED), tree = tools/
  launcher/, length = manifest-baked + directory cross-check, mode =
  verify+refuse. Brief: /tmp/opencode/beebcc-check/launcher-brief.md.
- 5c2's observation of concurrent -O0-3 dirs/summary-3 files it did
  not create: consistent with pre-existing 5b/IMPL#4 fresh_rid
  artifacts (runs 2-4 created -2/-3/-4 suffixes) — harmless
  misattribution; QA#7's report will confirm its own in-tree
  discipline.

---

## 2026-12-16 — QA#7 processed: 5b evidence-honest + byte-reproducible; SYN/DP attribution contaminated (D1) — corrections integrated; CLOSE dispatched

- QA#7 (Strata, step-budget cutoff — findings complete) — verdict:
  **the 5b committed state is evidence-honest and technically
  reproducible at the build/wrapper/ROM/citation level**; the SYN/DP
  error-path measurements are contaminated. Items 1-7 PASS:
  - All four run-4 image hashes **byte-reproduced from committed
    sources** (fresh compiles; probe/handler addresses identical);
    osfind/osfind_close disassembly exact; os12.rom @0x3FCE =
    `6c 1c 02` independent dd ✓; DFS hash = recorded ✓.
  - A=5 plain return (223-byte streams ×4 identical); A=255
    TERMINATION ("File not found" @DFS 0x142A with \r\r suffix +
    "Bad program" @basic 0x3EA2, dd-verified — DFS attribution by
    \r\r holds); double-open FATAL (run 1, clean direct calls,
    default BRKV; "File open" NOT contiguous in any ROM — director
    re-verified: fragments 'File '@0x2E + 'open'@0xF06 ✓); IFLAG/
    BRKV headers + entry I=0 ✓; guard rc=1 independently re-tested
    (edge values ""/true/0 all blocked); run-history honest through
    every failure (run-1 death, run-2 FAIL + filter approach with
    interp.c:225/log.c:94-95 mechanism INDEPENDENTLY substantiated
    against beebjit v0.9.8 source, run-3 crash kept, run-4 by-design
    FAIL M); NMOS/zp/__rc31 clean (own fresh-compile scans); §9
    metas honest (dirty-tree state recorded; no bails).
  - **Item 8 — clobber mechanism CONFIRMED + EXTENDED** (director
    spot-verified the mechanism earlier at 5c-processing; QA#7 adds:
    __rc2/__rc3 held **putstr's exit residue** — putstr's body uses
    $72/$73 as local scratch, so the probe saw garbage dependent on
    the last-emitted token + DFS state, "worse than stale"; codegen
    verified at all three call sites — nothing reloads __rc2/__rc3
    before jsr brk_osfind_syntax; **confounder found**: runs 2/3 used
    DIFFERENT binaries (brkprobe2 7e376b2c→e23fdfd7, osfind
    59d5b01b→b9688d7f) — the SYN1 "run 2 BRK vs run 3 plain"
    comparison was cross-version, not pure noise).
- **Consequences integrated (docs corrected this commit)**:
  - STANDS: rescue mechanism (trapable BRK at I=0 + handler +
    longjmp resume — clean proof: 5c syn1rep empty-name 4/5); A=5
    plain A=0; A=255 + double-open FATAL outcomes; all build/wrapper/
    ROM/citation facts.
  - DOES NOT STAND: 5b's "SYN1 instability" interpretation; the
    "double-open BRK was RESCUED" / "SYN1(empty) CONFIRMED+RESCUED"
    verdict-line attributions (runner lines overstate; raw data
    intact). 'Not found error' (NAUG:11278) absent from EVERY
    capture — recorded in mos.h contract.
  - SPEC §5 (OSFIND + BRK-findings items), mos.h ERROR-PATH CONTRACT
    (citation corrected: clean proof = 5c raw-entry probes; D1 note),
    acceptance-map row 5 — all updated.
- Defect disposition: **D1 HIGH** → fix = 5c raw-entry pattern +
  clean armed re-measurement (double-open + digit-initial WITH
  handler) — **CLOSE dispatched (Strata — QA#7 done, 2070 slot
  free; LAUNCH on Basalt; GPU 1+1; trees disjoint: tests/m2/ vs
  tools+tests/launcher/)**. **D2 MED** → recorded; mitigation stands
  (hash-equality + byte-exact reproduction tie evidence to the
  commit); future runs already record rev+tree-state (convention
  unchanged). **D3 LOW** → convention fix rides CLOSE (beebjit
  version per-run; ROM hash in per-run meta; seed N/A note).
  **D4/D5/D6 LOW/INFO** → historical, recorded, no action (crash
  evidence preserved; wording; 2-byte binary diffs unrecoverable —
  versions never committed).
- QA#7 recommendation 1 (formal python byte re-derivation of token
  streams — the agent's script hit a bytes/str bug): verdicts rest
  on byte checks (xxd/cat -v) + summary cross-checks which QA#7
  deems sufficient; director completes the script cheaply or
  records the item as closed-by-byte-checks (low value; D1 fix
  re-measurement supersedes).
- Dispatched: **CLOSE** (Strata) — D1 probe fix + clean armed
  re-measurement (P1); D3 runner conventions (P2); D5-delete +
  D8-depth close-out (P3). Brief:
  /tmp/opencode/beebcc-check/closeout-brief.md.

---

## 2026-12-16 — LAUNCH processed: launcher landed SMOKE-level (P1/P2/P4a); evidence not banked + runner defect found; LAUNCH2 dispatched

- LAUNCH (Basalt, step-budget substantial-partial) — **P1/P2/P4a
  functionally demonstrated at smoke level on beebjit** (manual
  commands, all exit 0): passing stream (LAUNCH v1 → MEAS
  OSHWM=1900/HIMEM=7C00/MODE=7C00 → LOAD OK → LOADED → PAYLOAD-RUN
  S=37 → PAYLOAD-DONE → BEEBCC DONE) + three refusal cases (BIG
  "exceeds HIMEM" check-3; MID "launcher extent" check-4; MIS "file
  missing" op-5 plain A=00) — payload never written in any refusal
  (no load tokens/payload markers). NMOS/zp/__rc31/extent asserts
  clean; trampoline 4c 00 19 NMOS-legal.
- **Director spot-verification**: files exist (tools/launcher/ +
  tests/launcher/); gen pipeline produced launcher_baked.h/.img/.map
  (build/launcher/smoke/); **runner defect CONFIRMED** (section-E
  call sites use the old RUN_EXPECTED env-prefix form vs the
  positional-EXPECTED signature at line 663 — first token lands in
  EXPECTED); **smoke evidence NOT banked** (artifacts/launcher/ =
  scratch discs only; the REFUSED grep hits are disc-embedded
  launcher-image strings, not run captures) → smoke claims are
  REPORT-LEVEL until the formal run re-demonstrates (LAUNCH2 P1 is
  the evidence path; formal run SUPERSEDES smoke claims, recorded
  honestly per §9).
- **Decisions settled (director-endorsed)**: base &6400/extent
  0x1800 (measured -O0 footprint 5606 B overflows the &7000/3072
  extent — measurement-driven, 538 B margin, max legitimate payload
  0x4B00); cross-check = **op-5 catalogue probe BEFORE the load**
  (measured C5E/C5M path from committed 5c evidence — in-block data,
  not stream; *INFO observability probe skipped as unnecessary;
  op-255-missing UNMEASURED and never relied on — the brief's
  probe-or-gap decision resolved by a BETTER measured route);
  transfer = JSR-via-trampoline (portable C — no inline-asm exit
  machinery; observable round trip; launcher-RAM-survival
  precondition enforced by the extent check); runtime oversized case
  = synthetic padded file (real payload_big.c correctly FAILS at
  link — M1 build-time refusal re-confirmed; the runtime half is
  tested independently of the build-time half). Toolchain: launcher
  links via direct ld.lld (mos-bbc-clang always appends its platform
  -Tlink.ld; lld rejects duplicate MEMORY regions).
- Outstanding (LAUNCH2): call-site fix + cfg-verify guard + chmod;
  FORMAL end-to-end run (banked evidence); B-Em half (OK+BIG —
  recipe fully researched: isolated HOME, cfg verify, responder
  check, break-at-marker/dump/bclear/q, streamcheck --mask 0x7F);
  report (SPEC §6 gap-closure + ABI §4 promotion proposal — report
  text, director integrates).
- SPEC §6 gap-closure NOT yet written — waits for LAUNCH2's formal
  evidence (correct sequencing: closure claims require banked
  evidence).
- Dispatched: **LAUNCH2 (Basalt — CLOSE holds Strata; GPU 1+1,
  trees disjoint: launcher trees vs tests/m2/)**. Brief:
  /tmp/opencode/beebcc-check/launch2-brief.md.

---

## 2026-12-16 — LAUNCH2 processed: launcher FORMALIZED — §6 gap CLOSED, ABI §4 launcher row PROMOTED; D-7 streamcheck root-fixed (director)

- LAUNCH2 (Basalt) — **COMPLETE (P1/P2/P3)**: formal evidence run 3 =
  **PASS exit 0** (`artifacts/launcher/launcher-summary-3.txt`). All
  three claimed defects fixed + verified (section-E positional
  EXPECTED; cfg-verify guard — failure branch implemented but
  UNEXERCISED, disclosed; chmod 755 mode-only diff). **Four more
  defects the formal run itself exposed** (the payoff of running the
  runner end-to-end — runs 1-2 preserved as FAIL records): D-4
  payload naming (3 conventions → 1 canonical); **D-5 fail-OPEN extent
  decoder** (raw-ELF regex never matched → bogus extent PASS; fixed
  readelf-based, fails closed); D-6 `$?`-after-`if` always-0 rc;
  **D-7 streamcheck.py ASCII-column bleed** (existing tools/ file —
  LAUNCH2 correctly did NOT edit; in-tree assertion-copy workaround,
  raw kept).
- **Zero smoke-claim disagreements**: every LAUNCH smoke claim
  re-demonstrated formally. beebjit: OK full pass stream (byte-exact
  counts; on-target OSHWM=1900 HIMEM=7C00 MODE=7C00) + BIG "exceeds
  HIMEM" / MID "launcher extent" / MIS "file missing" refusals
  (payload never written — no load tokens, load trigger never
  reached); all exit 0, 0 ASLR bails, DFS hash per run. B-Em: OK+BIG
  exit 0 (responder-check "format Acorn DFS" ×2; cfg verified
  before/after; markers + break-at-marker/dump/bclear/q flow;
  streamcheck OK 6/6 tokens + refusal diagnostic @184). Static
  asserts: NMOS/zp clean ×6 images; payload_big REFUSED at link (lld
  region report — M1 build-time rule re-confirmed); extent
  0x6400→0x79e6/0x79e8 (margins 536-538 B); determinism (LNCMIS1.ssd
  sha256 identical runs 1-3; launcher image hashes identical runs
  2-3). 14 run dirs banked; LAUNCH2-RUN-HISTORY.txt ledger.
- **Director integration (this commit)**:
  - **D-7 ROOT FIX (tools/streamcheck.py — director tree)**: byte
    column bounded to EXACTLY 16 whitespace-separated pairs
    (`(?:[0-9A-Fa-f]{2}\s+){15}...`) — zero-space ASCII bleed
    ("BEEBCC" all-hex) impossible; docstring records mechanism +
    source. VERIFIED: crash reproduced pre-fix at the recorded line
    (ValueError, summary-2 traceback); post-fix both crashing
    captures parse (1008 B, base &7C10) with offsets matching
    LAUNCH2's assertion-copy EXACTLY (24/184/281/293; BIG @184) —
    raw evidence now works directly (the point of the fix); M1
    compat verified (bem-m1-hello-O0: 2016 B, HELLO @542, PASS).
  - **SPEC §6**: declared gap → **CLOSED** statement (LAUNCH2 report
    text integrated: both-emulator verification, footprint numbers,
    bootstrap caveat preconditions, escape gap).
  - **ABI.md §4**: launcher row **PROMOTED [P runtime] → [M runtime]**
    (measured contract: check order, refusal semantics, trampoline +
    observable round trip, crt0 exit only, evidence dirs);
    m2-abi-promotion.md group D → INTEGRATED; acceptance-map residual
    [P] list updated (launcher removed) + stale EMU#2 note corrected
    (vdfs RESOLVED — gate proven both directions).
  - **docs/launcher-design.md**: status → IMPLEMENTED; all 4 open
    decisions + placement recorded RESOLVED (op-255 trigger; op-5
    cross-check shipped — better measured route than the *INFO probe;
    verify+refuse; escape gap; &6400/6144-B/trampoline/synthetic-case).
- Exit/BRK handoff note banked (LAUNCH2 §7): the launcher adds NO exit
  machinery; refusal returns nonzero C via main (MOS ignores A per
  manifest); pass path = crt0 __exit_return (measured round trip);
  NO BRK handler installed; op-5-probe-first avoids load-path BRK
  reliance — the exit/BRK dispatch treats the refusal shape as a
  measured data point.
- Open carried: op-255-missing UNMEASURED (D6 — never relied on);
  escape gap documented; BYTEV limitation; beebjit-version-in-meta
  convention question (CLOSE D3 covers the runner side).
- **Uncommitted at run time**: run-3 metas record tree-dirty
  (LAUNCH2 fixes) — this commit lands them; evidence tied via
  recorded hashes + LAUNCH2-RUN-HISTORY.txt.

---

## 2026-12-16 — CLOSE processed: file-bindings FULLY CLOSED at the measurement level; OSWORD dispatched

- CLOSE (Strata) — **COMPLETE (P1/P2/P3)**. Director spot-verified
  every load-bearing claim (run-3 PASS verdict; DP-RET stream;
  SYN2 D01/D02/D03 tokens = 2/3 BRK; CR7 a=21 + C8 a=00; DL1 +
  "File locked" with DL2 absent; D1 fix executable-level raw
  `jsr $FFCE` — the old-form mention is the fix's own comment, as
  reported; meta fields version/hash/seed present):
  - **P1 — D1 fix + clean armed re-measurement**: probe fixed IN
    PLACE (primary option): `brk_osfind_syntax` `jsr osfind` →
    `jsr $FFCE` raw entry; verified 3 ways (machine code at object
    level — gc-sections note: ELF-level wrk vacuous for images not
    calling the probe, nm evidence recorded; source listing with
    comments; continuity rebuild — delta = exactly one instruction).
    **Double-open ARMED clean name = PLAIN RETURN** (DP1 h=12 /
    DP2 h=11 / DP h=12 / DP-RET — no BRK, hit counter unchanged, no
    "File open" message, stream completes; deterministic runs 2+3
    byte-identical) — **a THIRD outcome** the brief didn't enumerate:
    with the handler installed the input is not an error at all.
    5b's "DP-BRK RESCUED" attribution correctly overturned; 5b run
    1's UNARMED FATAL stands as its own verdict. **Armed-vs-default
    flip: measured, mechanism UNRESOLVED** (DFS should not branch on
    BRKV; host diagnostics identical; candidates: 5b run-1's
    never-committed pre-fix binary/workspace differences — UNARMED
    CLEAN-NAME CONTROL recommended, folded into the exit/BRK
    dispatch's test scope — director decision). **SYN2 digit-initial
    ARMED = 2/3 BRK+rescue** (D01 h=13 plain pristine-run — non-zero
    handle anomaly vs documented A=0, recorded not interpreted;
    D02/D03 BRK) — identical rate all three runs. Empty-name: cited
    from 5c syn1rep (4/5), not re-proved per brief.
  - **P2 — D3 conventions LANDED**: beebjit version (0921eda v0.9.8)
    in header + every run line + per-run meta; rom_sha256 in meta;
    seed N/A note.
  - **P3 — D5-delete + D8-depth**: **D5 CLOSED — delete FATAL**
    ("File locked" + "Bad program" + termination, unarmed default
    BRKV; DL1 present DL2 absent; C5A echo +14=0x0A bit 3 + bit 1
    recorded) — both write (5c) and delete fatal on bit-3-locked
    files. **D8 depth — op 7 plain a=0x21** (NAUG: A undefined —
    measured value; block unchanged post-call) and **op-5 catalogue
    a=00 — NO catalogue entry created** (creates nothing on model-b
    DFS 0.9; host-style size encoding 00 02 FF FF may be the
    rejection cause — encoding experiment out of scope, open
    question). Reproducible (runs 2+3 identical).
  - **Run records (§9-honest)**: runner invocations 1-3 exit 1
    (two proof-check bugs: gc-sections-vacuous wrk + listing grep
    matching its own comment; set -u crash on $72/$73 — my own edit;
    operand-extraction bug) — ALL preserved with partial summaries;
    run 4 exit 0 PASS. Evidence: bjj-syn2dp-O0/-2/-3 + bjj-osf6-O0/
    -2/-3 (all exit 0, no bails); summaries 1-4; 15 existing 5b/5c
    dirs intact; launcher trees untouched. Images zp-clean/
    __rc31=8f/NMOS-clean; hashes recorded.
  - **Image-hash continuity**: bbc.S identical to QA#7's snapshot;
    mos.h diff COMMENT-ONLY (both hunks verified) → no emitted-code
    change; continuity rebuild of osfind.c delta fully accounted
    (5c .data +4 B, one-instruction probe change, layout shifts).
- **Docs integrated**: SPEC §5 (OSFIND armed results + flip +
  open question; BRK-findings updated map; D5 CLOSED + D8 depth);
  mos.h ERROR-PATH CONTRACT (HANDLER-DEPENDENCE paragraph — the
  handler's presence can itself change the outcome; bindings must
  assume NEITHER); acceptance-map row 5 (file-bindings FULLY
  CLOSED; remaining row-5: OSWORD; D7 + armed-control ride
  exit/BRK); m2-plan (CLOSE LANDED + sequenced item 2).
- **Open questions carried**: (1) armed-vs-default flip mechanism —
  unarmed clean-name control at exit/BRK; (2) SYN2 iteration-1
  non-zero handle anomaly; (3) op-7 size-encoding rejection cause;
  (4) C5A bit-1 echo. All recorded, none block row-5 closure.
- **OSWORD dispatched (Strata — CLOSE done, 2070 slot free; Basalt
  idle: exit/BRK sequenced behind OSWORD — both need tests/m2/ +
  platform; tree-overlap rule)**. Brief:
  /tmp/opencode/beebcc-check/osword-brief.md (updated: CLOSE
  evidence protection list).

---

## 2026-12-16 — OSWORD processed: bindings LANDED + &00 round-trip WORKING (run 3); verdict pipeline broken + P-phase crash → OSWORD2 dispatched

- OSWORD (Strata, step-budget substantial-partial): **bindings LANDED**
  (osword tail-jmp + osword_ex carry pattern — pha/bcs/pla/ldx #0|1/rts;
  bootstrap rc=0; verified in libc.a + linked images -O0 4168 B / -Os
  2168 B; NMOS/zp clean); fixtures (osword-probes.S 5 probes + osword.c
  S/A1-A6/P1-P3) + runner landed. Runs: 1 exit 2 (agent's own parse
  typo — fixed, FAILs preserved); 2 exit 1 FAIL — **root-caused via
  314 MB beebjit -debug trace**: fixture passed the buffer-pointer
  FIELD (blk[0]/blk[1]) instead of the block ADDRESS (trace: X=48/Y=29
  = &2948 buffer vs &2941 block — MOS read its "block" from the
  &EE-filled buffer → max/min/max all &EE → Y=0, C=0). **Positive
  finding: the RS423/stdin input path WORKS** (&00 blocks until the
  paced line arrives, echoes, consumes). Side observation banked: boot
  itself calls OSWORD &00 early (JSR $FFF1 from &BC1D, X=37/Y=00 — a
  ZP block) — recorded for launcher/exit-BRK.
- **Director completion (mechanical remainder + trace work)**:
  one-line fix applied (readline passes the block address — NAUG
  §6.2.8); trace excerpt saved (artifacts/m2/m2-diag-osword-trace-
  excerpt.txt) WITH A CORRECTION to the agent's attribution: in
  run-2's trace **P1 NEVER reached MOS** (no FFF1 X=41 entry after
  the last buggy A-phase call at line 911489; the X=41/Y=29 hits are
  early MOS-internal lines 78242-78246) — the run-2 crash was at/
  around A6; the post-crash 3.5M lines = MOS idle spin (program
  returned to the prompt via the error path; "BBC thread exited").
- **Run 3 (director ran; exit 1 — honest FAIL)**: **the fix WORKS** —
  A1 round-trip measured on BOTH builds (HELLO → 48454C4C4F0D, y=05,
  c=00). But: (1) **verdict pipeline systematically broken** — every
  verdict prints empty B=/y= despite stream values present (parser
  expects a different format/order; literal specs 'A1 y=' vs actual
  "A1 c=.. y=.." — 5c2-class mismatch; P-table/RECORDED slots empty);
  (2) A3 "divergence" is likely a PARSER ARTIFACT (buffer 58590D =
  "XY\r" — expected prefix present); (3) A2 DELETE divergence REAL
  (&0F stored as character not edit; unexpected "7" in buffer —
  verify input line); (4) A4 token absent (overlong phase — suspected
  pacing contamination: ignored overflow stays queued); (5) **P1-P3
  "Bad program" ×3 BOTH builds** — P calls DO reach MOS in run 3
  (unlike run 2 — a DIFFERENT failure mode; cause unresolved);
  (6) honest findings stand: A5 RS423 ESC stored as character
  (consistent with OSRDCH D2), A6 &7D simulation does NOT set the
  escape flag ("premise broken on this stack"), **P3 conversion-
  consistency PASS** (osword_ex carry == raw carry — the _ex hi-byte
  contract HOLDS), phase S PASS (INFLAG0=01 RS423 default — matches
  IMPL#4 D3; QA=00 pacing valid).
- Dispatched: **OSWORD2 (Strata — 2070 slot free)**: verdict-pipeline
  repair (dry-parse proof on run-3 streams), A-phase re-judgment,
  P-phase diagnosis (fresh -debug trace + NEW excerpt file), A4
  pacing, run-4 full verdicts, report. Brief:
  /tmp/opencode/beebcc-check/osword2-brief.md. Basalt idle:
  exit/BRK sequenced behind (tree overlap — both need tests/m2/).

---

## 2026-12-16 — OSWORD2 processed: OSWORD CLOSES — M2 row 5 = 6/6; exit/BRK dispatched

- OSWORD2 (Strata) — **COMPLETE; run-6 = RUNNER VERDICT PASS, 0 FAIL
  / 0 UNAVAILABLE, both builds, deterministic (run-5≡run-6 streams
  byte-identical — director cmp-verified)**. **M2 row 5: 6/6 CLOSED**
  (OSRDCH/OSBYTE/OSCLI/OSFILE/OSGBPB/OSWORD + OSFIND).
- Director spot-verification (all pass): run-6 verdict + 0 FAILs;
  determinism (cmp byte-identical); preservation table (P1≡P2≡P3:
  a=00 x=00 y=04 c=00 XCLOB/YCLOB, P*B=505245530D+zeros); A6
  SIMFF=80/FFPOST=80; fixture integrity (osword.c sha256 e6b3929c…
  UNCHANGED all dispatch — matches the run-3 record); evidence
  dirs/summaries/excerpts present.
- **P1 parser repair**: two breakage classes byte-proven (literal-
  prefix mismatch — 'A1 y=' vs "A1 c=.. y=.."; greedy-width echo
  pickup — "A5FFPRE=00E") → exact-width whole-block regexes +
  check_blocks structural assertions + P3 conversion requires
  non-empty both sides (kills the ""=="" false PASS). Dry-parse
  proof banked BEFORE any new run (sha256 2ced60ef…).
- **P2 re-judgment**: A1 PASS + A3 PASS (parser artifacts — values
  present all along); A2 RECORDED→PASS (**our** input bug byte-proven:
  printf 3-digit-octal `\0177`→`\017`+'7' = buffer 41420F374344450D
  exactly; fixed `\177`; DELETE editing CONFIRMED via RS423:
  AB+DEL+CDE→ACDE); A5 PASS ESC-AS-DATA finalized; A6 run-3
  SIM-NOFLAG WITHDRAWN (empty-value artifact — A6 never ran).
- **P3 two root causes, both trace-proven**: (1) run-3 crash =
  stack-imbalanced probe tails (pha×3/pla×2 → RTS consumed A_left →
  PC=&D801 runaway → BRK &001B → BASIC loop → "Bad program"/"Mistake"
  residue) — trace proves P1 DID reach MOS with the correct block
  (pointer path worked); fixed with balanced tails (disassembly-
  verified, −14 B). (2) run-4 invalid P2/P3 = wrk/exw probes
  clobbered A (op) with hi(wrd_blk) → MOS received op=&29 (unknown-op
  paged-ROM path) → returned without consuming input (queue
  misaligned — A4 consumed a PRES); fixed with pha/pla op
  preservation (+4 B, disassembly-verified). P-trace excerpt banked
  (158 lines, sha256 99520678…; ephemeral deleted per convention).
- **Preservation table (the ABI §1 feed — worksheet group H added)**:
  MOS CLOBBERS X/Y across &00 (XCLOB/YCLOB); A preserved; C=0 at
  RETURN-termination; wrappers NO register influence (P2≡P1 raw; P3
  carry conversion == raw); MRM 80186 claim NOT transferred. Binding
  rules: osword_ex whenever C matters; no X/Y preservation promise.
  **Y divergence (ADR 0003 both sides)**: y = data-char count (CR
  stored not counted) vs NAUG "Y incl. CR"; max counts DATA chars.
- **Escape findings (exit/BRK cross-ref)**: A5 — RS423 ESC = data
  (keyboard-only path; gap per EMU#3b; consistent OSRDCH D2); A6 —
  **&7D simulation HONOURED** (flag 80 set; &00 exits C=1/y=00/
  untouched/no input — NAUG §10.2 confirmed; **keyboard-free
  measurement route works**). Open anomaly: &7C-after-C=1-exit
  (CLRX=00 vs FFPOST=80) — recorded unresolved.
- Run records: run-4 RC=1 (runner bug — `$7` unbound set -u in a
  double-quoted note; O0 values banked valid pre-crash), run-5 RC=1
  (third runner bug — tag-prefix sub; block data correct), run-6
  RC=0 PASS; Os-3 dir correctly reused the run-4 gap (fresh_rid).
  Metas complete (beebjit 0921eda v0.9.8, rom hash, seed N/A, no
  bails). Runs 1-3 + excerpts untouched (hashes verified).
- **Director notes**: (1) verdict LINE wording ("overlong editing…
  measured") slightly overstates — A4 measured BOUNDARY-only
  (max=8 accepts 8 chars); the A4 note itself is §9-honest; true-
  overlong fixture fix QUEUED (next fixture-touching dispatch).
  (2) Cross-ride items moved to row 7 formally: D7 disc-full +
  armed-vs-default attribution ride the exit/BRK dispatch.
- Docs: SPEC §5 OSWORD entry [M]; acceptance-map row 5 → DONE 6/6;
  promotion worksheet group H (preservation/Y/escape feed); m2-plan
  OSWORD+OSWORD2 rows LANDED + sequenced item 2 (6/6).
- Dispatched: **exit/BRK (Strata — 2070 slot free; brief updated with
  the OSWORD2 escape findings — the &7D keyboard-free route)**.
  Basalt idle: runtime-core sequenced behind (tree overlap).

---

## 2026-12-16 — EXIT/BRK processed: contract published (SPEC §7.1); flip attribution SETTLED; D7 answered; runtime-core dispatched

- EXIT/BRK (Strata, 4 suite runs — run-4 authoritative): **PARTIAL
  verdict, 0 FAILs** — P5-(a) injection probe UNAVAILABLE (beebjit
  0.9.8 has no IRQ/BRK injection control — §9-honest, not a pass).
  Director spot-verified: verdict line + FAIL count; S4 death tokens
  ("File open" + "Bad program"); D7 counts (24× C=01 saves, a=0D at
  exactly F0B/F11, "Disk full"); S9 HWSP=F1/SWSP=26C5; contract text
  banked in summary-4 §C; 11 new files tests/m2/-only (platform
  sha256-proven untouched).
- **P1 exit contract [S1/S2/S3]**: normal exit (EXN-RET=00 +
  positional round trip — "Mistake"/"Bad program" only AFTER EXN-DONE,
  no BRK storm); failed init (plain op-5 path → diagnostic +
  EFC-CLASS=02 + clean exit — convention 0/1/2 demonstrated); cleanup
  convention — **absolute I-restore** (run-1's FINI-BAD caught the
  conditional-gate defect: the armed handler's own SEI is a claim).
- **P2 [S4/S5/S6]**: MOS BRK unarmed → "Bad program", never returns
  (post-BRK token absence = evidence; &B402 attribution skipped per
  decision 3); **THE FLIP ATTRIBUTION SETTLED — the S4 unarmed
  clean-name control REPRODUCES FATAL on the current binary → the
  CLOSE flip IS handler-state** (armed plain vs unarmed fatal;
  mechanism unresolved; bindings assume neither); restore obligation
  demonstrated not ceremonial (same bare-BRK input: UNRESTORED
  pass-through SURVIVES vs RESTORED → death).
- **P3 D7 disc-full [S7]**: 24 catalogue-confirmed saves (94208 B +
  4096 B control) → **"Disk full" → MOS error path → death; op-0 does
  NOT return** — the full condition is FATAL + MESSAGE-BASED for an
  unarmed caller (answers mos-bindings D7's TBD; NAUG documents no
  return convention). **op-0 A is NOT a success indicator** (sporadic
  a=0D on catalogue-CONFIRMED saves) — catalogue = ground truth;
  bindings must not branch on the save return. Sector arithmetic
  CORRECTED: 397/400 used, 3 free < 16 needed — **no capacity
  anomaly** (run-3's false "anomaly" claim disclosed + preserved +
  template fixed — the agent's own miscount, honest correction).
  BRK-chain armed-rescue viability UNMEASURED (open question).
- **P4 [S8/S1-run2]**: &7D keyboard-free escape reproduced (FFSET=80,
  &00 honoured C=1, buffer untouched, no input consumed — OSWORD2
  A6 cross-referenced); &7C anomaly → OSWORD2 reading (b) supported
  (flag clears; X is not a was-set indicator); repeated execution
  byte-identical (162 B, all four suite runs).
- **P5 scoped subset [S9]**: **HWSP=&F1 — page 0, 15 bytes BELOW the
  &0100 floor stack.hw claims** (*RUN entry chain JSR nesting
  descends into page 0) — **ABI-freeze TOP open question** (worksheet
  group E); SWSP 3 B/frame, 2018 B headroom at depth 8 (≈672 frames);
  injection probe UNAVAILABLE → contract stated from measured
  non-reentrancy facts.
- **Integration (this commit)**: **SPEC §7.1 contract published**
  (exit + reentrancy, verbatim source summary-4 §C; limitations
  recorded); ABI §4 row → measured; worksheet group E → INTEGRATED +
  freeze-gate note (HWSP tension) + disc-full BRK-chain open row;
  acceptance-map row 7 → DONE-with-recorded-limitations;
  mos-bindings D-table STATUS UPDATE (D1-D6/D8/D10 RESOLVED with
  refs — the log was stale; D7 PARTIAL: OSFILE-save half resolved,
  OSGBPB-write half open; D9 open); exit-brk-design → IMPLEMENTED.
- Run records: 4 suite runs preserved (run-1 original, run-2
  fixture fixes, run-3 assertion fix, run-4 verdict-template fix =
  authoritative); all 10 run-4 dirs exit 0, 0 bails; environment
  complete (beebjit 0921eda v0.9.8, ROM ea8230cf…, clang a40207a3,
  source_rev 64bb038).
- Dispatched: **runtime-core (Strata — 2070 slot free; design
  decisions ALL RESOLVED + brief pre-drafted)**. Basalt idle —
  nothing else dispatchable (ABI freeze follows runtime-core).

---

## 2026-12-16 — runtime-core processed: P1 audit COMPLETE + P2-P7 artifacts written; dev-run unobserved; corruption fixed; RUNTIME2 dispatched

- runtime-core (Strata, step-budget substantial-partial):
  - **P1 availability audit COMPLETE** (runner section I, one full
    run rc=0): 87 routines × {-O0,-O1,-O2,-Os} × {-fno-lto,-flto};
    ADDR/CALL-DEFAULT/CALL-NOBUILTIN forms; provider detection;
    NMOS/zp/rc31 scans (69 images all clean); optional-facility
    probes; stdio minimal-vs-full differential. **Key facts**:
    6 ADDR GAPs — **stdio INPUT side broken** (getchar/fgets/fgetc
    wrap undefined __getchar in stdio-minimal.c.obj; fopen/fflush
    __sysremove; fclose __osmaperrno); **atomics backend crash**
    "unable to legalize G_ATOMICRMW_ADD" (UNAVAILABLE, not a pass);
    **design-doc recon CORRECTED: strcpy/strlen ARE weak-defined in
    string.c.obj** (the earlier "UNDEFINED" claim was wrong — design
    doc updated); baselines reproduced (bare 107/120 B, printf
    ~4.9 KB).
  - **P2-P7 artifacts written + compile-checked** (all opt/lto
    variants, host oracles where applicable): rt-mem.c (exhaustive
    256-value memset; seeded-PRNG memcpy/memmove overlap classes;
    memcmp unsigned-char; memchr head/middle/tail/absent —
    hand-written oracles; pre-target bugs found+fixed: uint8_t<256
    infinite loop, work[128] overflow→[160], strncat expected);
    rt-str.c (12 routines + 64 seeded vectors vs oracle loops);
    rt-printf.c (decision-3 matrix; 16-bit boundaries via UB-safe
    expressions; D1 literal host-caught c09a→c0de; D2 newline
    recorded-not-asserted per M0 discipline); **lib/ first content**
    (lib/include/bbc/lib.h + lib/src/bbc-lib.c — 32-bit utoa/itoa,
    no printf/heap/libc deps, INT32_MIN unsigned-domain; host-
    verified; **measured cost attribution**: libcost combined
    3903 B, div-infra __udivsi3/__umodsi3 ~1028 B, utoa ~2399 B,
    itoa ~2775 B, printf family ~4830 B — the agent's initial
    "few hundred bytes" claim corrected to measured reality);
    rt-fmt.c (23 host-verified cases); examples/filedemo.c (OSFILE
    op-0→op-5→op-255 round trip; 48-B filler guards for B-Em's lost
    first dump line; filedemo_end break symbol T@0x1917 verified);
    rt-wide.c (boundary vectors via construction + 24 seeded tokens
    + independent host oracle — 0 fails; pre-target bugs fixed:
    puthex16 nibbles, INT64_MAX literal, win38 window, udiv
    selector); **runner sections II-VII appended (~450 lines, sh -n
    clean — NOT runtime-verified)**; **P7 investigation COMPLETE**
    (portable profile &70-&8F; zp LENGTH=0 by design; SDK pattern
    section(".zp.*")+allocator; live probes: attrs overflow exact
    bytes — absence link-enforced; -mlto-zp=8 places nothing).
  - **Dev-run unobserved**: the agent's background dev-run was
    still in flight at the step limit. Director state-check: the
    runner had a **7-line corruption** (lines 175-181: `aud"#`
    missing-space — comment text executed as commands; sh -n passed
    because the concatenated word is syntactically valid) — the
    dev-run's stdout carried the noise; its partial summary showed
    the section-I GAP inventory (the 6 stdio GAPs with reasons).
    Director: **killed the orphan** (sh reads scripts incrementally
    — editing under a live run risks corrupting it; note: my pkill
    -f pattern self-matched once — harmless, orphan confirmed dead)
    and **fixed the corruption** (7× `aud"#`→`aud "#`, sh -n
    verified, region reads coherently).
- Design-doc recon correction landed (string routines section —
  the audit's finding replaces the initial claim; the stdio-input
  GAP + atomics UNAVAILABLE recorded).
- Dispatched: **RUNTIME2 (Strata — 2070 slot free)**: sections
  II-VII runtime verification (fresh dev-run on the fixed runner) →
  fix runtime failures (preserve failing cases; fix causes not
  expectations) → final evidence run into artifacts/m2 (defaults
  CYC=40M/TMO=90; fresh names only) → 8-part report. Brief:
  /tmp/opencode/beebcc-check/runtime2-brief.md. Basalt idle.

---

## 2026-12-17 — GPU-policy incident: zombie runtime-core session resumed by shell-kill notification; interrupted (owner-reported)

- **Owner observation (Dec 17 ~02:20)**: two sub-agents running on the
  8 GB GPU (RTX 2070 / Strata) — a hard-rule-2 violation
  ("never two Strata sub-agents at the same time").
- **Root cause (director analysis)**: the runtime-core agent hit its
  step budget and "completed" (report banked, work committed 57e8b48),
  but its orphaned dev-run shell was still alive. The director
  killed it with pkill/kill (~22:47 Dec 16) — the harness's
  background-shell-termination notification then RESUMED the
  completed session, putting it back on Strata. RUNTIME2 was
  dispatched afterwards (also Strata — legitimately, the slot was
  believed free) → two concurrent Strata sessions on the 2070.
- **Impact**: GPU contention — likely halved inference throughput for
  both agents; probably explains RUNTIME2's 46-minute quiet period
  (observed 02:20, reported in the progress report as "being
  watched") and its slow iteration cadence since dispatch.
- **Action**: `tools.opencode.session.interrupt(ses_d7f3d1c65ffe…)`
  — runtime-core session CANCELLED (confirmed by the harness:
  state=cancelled). RUNTIME2 untouched — sole Strata agent,
  compliance restored. Its work was fully reported + committed;
  nothing lost.
- **Lesson (standing)**: to stop a sub-agent's orphaned background
  work, use **session.interrupt** (stops the session AND its
  background commands cleanly) — NEVER pkill the shell directly:
  the kill-notification wakes the completed session, recreating the
  zombie. Recorded here + applies framework-wide.
- RUNTIME2 status after the fix: single-agent throughput; the
  dev-run2 iteration state (17 PASS / 7 FAIL → rt-mem/runner fixes
  at 01:18-01:34) continues under it.

---

## 2026-12-17 — HWSP adjudication: freeze TOP open question CLOSED (manifest claim STANDS; "page 0 below floor" = runner-formula artifact); liveness probe + bridge watcher

- **Owner liveness query** (RUNTIME2 "seems stopped"): host check —
  dev-run4 shell ALIVE (runner PID 4113122; ev/ actively written;
  section II RTMEM O0/O2 PASS — the dev-run2 stream-assertion
  failures fixed). The agent had ended its turn idle-waiting on the
  dev-run4 completion notification (designed flow). Liveness
  follow-up sent: agent confirmed ALIVE + re-anchored (safety rule:
  no edits while the runner is live — sh reads scripts
  incrementally).
- **Owner query "no shell running?"**: a ps glance between bursty
  beebjit legs shows no emulator (host-side build phases between
  runs); ev/ was updated seconds prior (bjj-RTMEM dirs, summary
  growing). REAL RISK identified regardless: if harness
  shell-tracking were lost, the completion notification would never
  wake RUNTIME2. BRIDGE WATCHER launched (director background shell
  sh_281eaa43…: waits for 'RUNNER EXIT' in dev-run4/stdout.txt and
  notifies the director; 60-min cap) — on completion the director
  bridges results to RUNTIME2 if the native notification path
  failed. Robust either way.
- **HWSP adjudication (director work package — freeze TOP open
  question CLOSED)**: docs/hwsp-adjudication.md. Raw measurement
  valid (reentr.c TSX at the brk_sp probe: SP=&F1, run-4
  bjj-rent-O0-4); the 6502 hardware stack is hardwired to page 1
  (push address = &0100+SP; SP = 8-bit index) — stack top &01F1 IN
  RANGE; page-0 descent geometrically IMPOSSIBLE. The "15 bytes
  below floor" line = runner arithmetic (run-m2-exitbrk.sh:759
  `hw - 0x100` — index treated as an absolute address; formula
  designed into reentr.c:8's comment). Verdict (ADR 0003 both
  sides): manifest stack.hw claim STANDS; the RUN-path-assumption
  hypothesis is 6502-impossible; residual refinement — *RUN entry
  chain consumes ≈12-14 B before payload (LAUNCH2 precedent),
  effective JSR/RTS budget ≈241 B at probe, not 256 B.
- Actions: manifest stack.hw comment refined (index semantics +
  page-1-only + consumption + effective headroom; check-manifest.sh
  PASS); SPEC §7.1 stacks line corrected (the published "page 0"
  claim → adjudicated); ABI §4 row + promotion-ledger group-E row →
  CLOSED; freeze-plan HWSP row → ADJUDICATED; formula fix + fresh
  S9 re-derivation QUEUED to the freeze-prep brief (P2, sequencing:
  after RUNTIME2 completes); ADR 0004 incorporates.

---

## 2026-12-17 — RUNTIME2 processed: runtime-core CLOSED (final run green 24/0); feature table integrated; freeze-prep dispatched

- **RUNTIME2 (Strata) COMPLETE — all 8 report parts reached**
  (report: /tmp/opencode/beebcc-check/runtime2-report.txt, 452
  lines; delivered as a FILE after the message text didn't reach
  the parent record — the agent's in-flight summary + closing
  confirmations had landed, the report itself hadn't).
- **Final evidence run GREEN**: RUNNER EXIT 0 (03:12 UTC, defaults
  CYC=40M/TMO=90, no overrides); 24 PASS / 0 FAIL / 0 BAIL; verdict
  "sections I-VII complete; no UNAVAILABLE legs (beebjit+B-Em both
  exercised)" + build-stage limitations RECORDED (atomics
  UNAVAILABLE; 6 stdio GAPs; signal/__assert probe BUILD-FAIL;
  strncat NUL deviation). 13 fresh entries (summary 33,811 B /
  audit 57,357 B / FTPROP 5,634 B + 10 run dirs); 151 pre-existing
  provably intact (find -newermt); NO tree drift (mtime baseline).
  **OPERATIONAL: the runner must NOT be re-run against
  artifacts/m2 (AUD append-mode)** — QA reproduction via /tmp
  overrides only (recorded in the freeze plan).
- **Iteration history** (each fix host-root-caused): dev-run2 exit 1
  → 10 root causes (6 fixture-literal bugs host-reproduced with
  glibc: MEMMOV oracle, MEMCMP stale-ref, STRNCPY sentinel, STRNCMP
  sign, STRCHR index, STRSPN strcspn semantics; FILEDEM beebjit
  -writeable — beebjit write-protects by DEFAULT; rt-wide 12M
  truncation = cycle-budget artifact → 40M; section-I nmos tag
  mismatch = 87x SILENT "no-image" degradation CAUGHT) → dev-run3
  killed (runner edited mid-read — corruption precedent honored) →
  dev-run4 green → final green. Bridge-watcher pattern used twice
  (dev-run4 + final run): director shell notified on RUNNER EXIT —
  robust if the native completion-notification path failed (owner
  flagged the tracking-gap risk).
- **strncat NUL deviation (NEW finding)**: pinned-libc defect —
  strncat omits the mandatory NUL when strlen(src) ≥ n
  (disassembly: strncat@0x6071 routes via strncpy@0x5f60, epilogue
  pure restore+rts; target dump buf1=50 51 67 68 missing NUL; host
  glibc PASSES → target-only). FAILING CASE PRESERVED: conformant
  expectation kept; STRNCAT-DEV records the signature; runner
  prints RECORDED "NOT a pass claim"; FTPROP string row carries
  DEVIATION. **Disposition (director): ACCEPT + RECORD** (upstream
  llvm-mos libc; no local wrapper now; M3+ candidate).
- **Director decisions recorded**: heap row = DISABLED BY DESIGN
  stands (manifest governs; isolated-probe STRONG linkability
  recorded alongside — doesn't change the product decision);
  cost reconciliation — printf 4,927 B authoritative (final run;
  lib.h comment updated from the ≈4,830 B provisional), div-infra
  876 B (probe) vs ≈1,028 B (earlier variant) — both recorded
  (ADR 0003); signal/__assert BUILD-FAILs = probe-form artifacts
  (avail=ok 8/8; future probe-form fix candidate); bem-meta nuance
  (B-Em run dir lacks rom_sha256 — summary carries it) banked for
  meta-normalization.
- **Integration landed**: docs/feature-table.md NEW (integrated
  from FTPROP + decisions); acceptance-map row 6 → DONE + feature-
  table section → INTEGRATED; m2-plan RUNTIME2 → DONE; promotion
  ledger group F → INTEGRATED (SPEC §2 rows 20/39/40 data landed;
  conversions at freeze-integration); freeze-plan step 1 → LANDED
  + operational note; ADR 0004 row 6 → DONE + strncat disposition.
- **Provenance note (GPU-incident residue)**: the 4 handoff files
  carried uncommitted external edits at RUNTIME2's takeover —
  concurrent-edit residue of the zombie-session incident (the
  resumed runtime-core session shared the GPU 22:47→02:20);
  RUNTIME2 verified every external edit against host/glibc before
  retention ("matching my host diagnoses" — both agents reached
  the same conclusions from the same evidence). Final state green
  + no drift; nothing lost.
- Dispatched: **freeze-prep** (Strata — 2070 slot free; brief
  /tmp/opencode/beebcc-check/freeze-prep-brief.md, handoff state
  updated): P1 OSWORD true-overlong fix; P2 stack
  direction/alignment + HWSP formula fix (run-m2-exitbrk.sh:759 +
  reentr.c:8); P3 enum layout; P4 asm-side aggregate interop.
  Basalt idle.

---

## 2026-12-17 — freeze-prep processed: all four probes LANDED; five [P] rows converted [M]; QA#8 dispatched

- **freeze-prep (Strata) COMPLETE — all 4 priorities reached**
  (step limit hit before the report file; content gathered in the
  completion message — director transcribed to
  /tmp/opencode/beebcc-check/freeze-prep-report.txt):
  - **P1 OSWORD true-overlong PASS** (run 7): A4
    OVERLONG-TRUNCATED-8+BEL — 9-char line at max=8: first 8 + CR
    stored (Y=08, C=00), overflow ignored, BEL emitted (window=1,
    total=3). NAUG §6.2.8 reading refined per ADR 0003 (IGNORE
    applies to OVERFLOW chars, not the whole line); both sides
    recorded. `m2-osword-summary-7.txt` (runs 1-6 untouched).
  - **P2 stack direction/alignment PASS** (`m2-stack-summary-4.txt`):
    hw DESCENDING-LIFO + &0100+SP CONFIRMED via staged-pointer
    independent path (page-1-fixed — corroborates the HWSP
    adjudication); 3.0 B/frame hw+sw; no alignment requirement;
    entry headroom = SP-index bytes (F0/F1 fixture-dependent).
  - **P2b S9 formula fix LANDED** (`m2-exitbrk-summary-5.txt`):
    hw-stack-top=&01F1 + hw-headroom=241 bytes (corrected formula
    citing docs/hwsp-adjudication.md §5.3); 35 PASS / 0 real FAIL /
    1 UNAVAILABLE (P5-(a) injection — consistent run-4, not a
    regression); PARTIAL verdict honest.
  - **P3 enum layout PASS** (`m2-enum-summary.txt`): canary matrix
    4/4 (negative controls ARE the evidence); ladder S1-S9 reaches
    4 B identical O0/O2/Os; smallest-type-fits signed-or-unsigned;
    -fshort-enums = compiler default on mos target (NOT in clang.cfg
    — canary is the proof).
  - **P4 asm-side aggregate interop PASS** (`m2-agg-summary-3.txt`,
    I01-I09): measured convention — ≤4 B aggregates via REGISTER
    POOL (scalarized A/X/__rc2/__rc3, by value AND return); ≥5 B
    via POINTER RS1 (by-value → caller-managed memory; return →
    hidden sret, callee void); §3:106-108 residual measured both
    directions × both boundaries. Honest FAIL record preserved
    (summaries 1-2); A-clobber bugs bisected with /tmp debug
    harness (no artifacts pollution).
- **Five row conversions integrated (director)**: ABI §1:66
  aggregates → [M] measured convention; ABI §1:71 stack → [M]
  direction/alignment/addressing; ABI §3:106-108 → RESOLVED [M];
  SPEC §2:38 enum → corrected (ladder reaches 4 B) + [M]; SPEC §7
  OSWORD item → true-overlong EXERCISED + NAUG refined. Promotion
  ledger: IMPL#3/#4 residuals ALL RESOLVED; group-F enum row
  updated. freeze-plan step-2 items → ✅.
- **The freeze gate now has ZERO open [P] conversions** — remaining
  freeze inputs: QA#8 audit + the recorded deferrals/limitations
  (ADR 0004 skeleton). Open questions banked: beebjit reset-SP
  default unverified (consumption math stated as range — doesn't
  affect the adjudication); i16/i32 scalar-arg context-dependent row
  unchanged (measured-negative rule stands); P5-(a) injection
  stays UNAVAILABLE (needs injection-capable emulator/hardware).
- Dispatched: **QA#8** (Strata — M2 close audit; brief finalized:
  /tmp/opencode/beebcc-check/qa8-brief.md; runtime legs reproduce
  via /tmp overrides ONLY — AUD append-mode constraint). Basalt
  idle.

---

## 2026-12-17 — QA#8 processed: M2 CLOSED — ABI frozen (ADR 0004 ACCEPTED)

- **QA#8 (Strata) COMPLETE — EVIDENCE BASE SOUND**: 10/10
  reproduction legs PASS (runtime override-only per the AUD
  constraint — verdict lines byte-identical, 24 PASS/0 FAIL, 87 RTN;
  OSWORD/stack/enum/agg/bindings/closeout/launcher/exitbrk; negative
  zp-overflow refusal re-derived; manifest check PASS); every
  reproduced verdict, disc hash, image size, and probe line
  byte-identical to the committed record; zero evidence overwrite,
  zero contamination; tree clean. Report:
  /tmp/opencode/beebcc-check/qa8-report.txt (16,862 B). Notable
  §9-honest moments: the enum first-attempt FAIL was a QA harness
  gap (fresh EV lacked scratch/) — runner correctly refused to pass
  skipped runs; re-run byte-identical.
- **Fix-first list CLEARED**: F1 (MEDIUM) — the utoa 2397/itoa
  2775/div-infra 876 breakdown now traces to
  `artifacts/m2/m2-libcost-probes.txt` (persistent evidence store;
  probe sources embedded + image sizes + deltas; /tmp probes verified
  intact before banking; committed docs cite it); F2 — freeze-plan
  citation 0004-m2-abi-freeze.md; F3 — SPEC §5 citation += summary-7
  (runs 1-7); F4 — SPEC §7.1 header cites summary-5 §C (post-HWSP
  text). F5 (gap-reason label nondeterminism), F7 (by-design ADR
  0003 flag in files-summary-4), F8 (row count), F9 (enum-runner
  scratch hardening → M3+ candidate): informational — recorded.
- **Freeze-integration pass (F6)**: residual [P] rows converted —
  SPEC 20 (standard profile → [M] feature table), 39 (FP → [M]
  13,423 B measured), 40 (VLA/atomics/wider → [M] measured; atomics
  UNAVAILABLE recorded), 296 (§7 interop → [M]; asm-side residual
  resolved I05-I09), 51 (page-one budget → [P — RECORDED DEFERRAL →
  M6] with HWSP-adjudication context); ABI:105 (clobber docs → [M —
  §6]). The freeze gate has ZERO open conversions.
- **ADR 0004 FINALIZED — ACCEPTED, M2 CLOSED**: all 4 decision
  conditions ✅ (evidence green / conversions landed / QA#8 passed /
  conversions-or-deferrals recorded); QA#8 verdict + freeze-rule
  fulfillment section added (row 51 deferral = known-unknown in the
  ledger, not a layout-verification gap; binary-compatibility claim
  proceeds on the converted rows); evidence index completed. Pair of
  record per pins.md: mos-bbc-clang 24.0.0git a40207a3; SDK v23.4.0
  = 327de902; beebjit 0921eda v0.9.8; B-Em fb059ce; DFS ROM
  ea8230cf….
- **Close records**: acceptance-map freeze-gate section → FROZEN
  2026-12-17 (all residual [P] resolved); m2-plan header → M2
  CLOSED; freeze-plan → EXECUTED (steps 1-6 ✅).
- **M2 in numbers**: 7/7 acceptance rows DONE; 6/6 bindings +
  launcher + exit/BRK + runtime-core (87-routine audit; 24/0 final
  run); ABI §§1-6 frozen (incl. §6 per-binding table); feature
  table published (docs/feature-table.md); 6 deferrals + 9 recorded
  limitations frozen as known-unknowns; QA#5-#8 audits passed; 4
  ADRs.
- **M3 kickoff**: the deferral ledger seeds the M3+ backlog (flip
  mechanism; disc-full BRK-chain rescue; &B402 attribution; D9 OSCLI
  inventory; D7 OSGBPB-write half; page-one stack budget; strncat
  wrapper candidate; enum-runner scratch hardening; signal/__assert
  probe forms; bem-meta normalization; gap-reason label
  determinism). M3 kickoff: read PLAN §7 M3 scope + draft m3-plan.

---

## 2026-12-17 — M3 dispatched: M3-1 suite scaffold (design decisions resolved; brief banked)

- Owner directive: "Deliver M3, make no mistakes" — M3 execution
  begins; discipline emphasis: director spot-verification of every
  claim, file-based report delivery (message-text loss happened once
  — RUNTIME2), bridge-watcher pattern for long runs (used twice
  successfully), every banked pitfall written into the brief.
- m3-plan drafted (19fb24b) + DESIGN DECISIONS RESOLVED:
  (1) orchestrating suite over the EXISTING runners UNMODIFIED
  (runners read-only; QA#8 reproduced 10 legs through them);
  (2) QA#8-proven git-archive snapshot harness (snapshot HEAD +
  symlinked toolchain/upstream + fresh build/artifacts) — dissolves
  the override gap (inventory fact: only run-m2-runtime.sh has
  M2RUN_* overrides; 12 of 13 runners write defaults);
  (3) replay unit = per-leg (exact command + snapshot manifest +
  verdict lines recorded; --replay-leg check mode = M3-2);
  (4) emulator coverage = runner-native only; (5) host-oracle
  harness → tests/host/ (NEW; the 6-bug-catching pattern made
  permanent); (6) domains language/abi/runtime/negative/infra.
- Strata endpoint verified (200) per the delegation protocol before
  dispatch. M3-1 brief banked
  (/tmp/opencode/beebcc-check/m3-1-brief.md): scaffold + language/ABI
  legs + subset selection + aggregation + integrity checks +
  replay-command recording + tests/host/ scaffold + dev-run evidence;
  runtime/negative legs + replay-check = M3-2; final full-suite
  evidence run = M3-3. Eight banked pitfalls written into the brief
  (incremental sh reads, AUD append-mode, fresh_rid, pkill
  self-match, host-oracle-first, beebjit -writeable, PARTIAL verdict
  honesty, background-run markers).
- Dispatched: **M3-1 (Strata)**. Basalt idle — M3-2/M3-3 sequenced
  behind (same tree, tests/m3/).

---

## 2026-12-17 — M3-1 processed: suite scaffold DONE (17 legs; 9/9 + 11/11 fix re-run); P1 selection defect diagnosed + fixed; M3-2 dispatched

- **M3-1 (Strata) COMPLETE** — report: /tmp/opencode/beebcc-check/m3-1-report.txt
  (29,484 B = body + addendum). Suite: tests/m3/run-m3-suite.sh +
  legs.conf (17 legs × 10 fields; domains language/abi/runtime/negative/
  infra; scope gating m3-1/m3-2/m3-3; 4 verdict modes; subset selection
  --domains/--legs/--all/default); QA#8-proven snapshot harness;
  per-leg replay records; integrity checks on every run (tree-drift 156
  files mtime+sha256; no-overwrite 1551-file manifest incl. the RUNTIME2
  triple; contamination find). tests/host/ scaffold (harness.sh
  ho_case_text/ho_case_bytes + runner + README + 3 fixtures — enum-ladder
  calibrated to the target ladder on gcc 16.2.1 -fshort-enums,
  packed-layout dual-computation, oswrch-stub byte-exact; 3/3 PASS — the
  pattern caught a real issue pre-target: missing trailing newlines).
  Commits a260868 → f30b13b → ed026d4 (pushed by director).
- **P1 DEFECT (director spot-check caught it)**: selection truncation —
  the leg loop terminated after the last executed leg (Run A 4/9, Run B
  5/11; present since the scaffold, both attempts). Mechanism (director-
  diagnosed, agent-confirmed): run_leg inherited the loop's stdin
  (legs.conf's SHARED open file description); **beebjit -terminal via
  tools/m0run.sh (exec-inherited stdin) consumed the remaining manifest
  lines** — consistency check: run-m1.sh 0 beebjit/m0run matches (didn't
  consume) vs run-neg 9 / run-m2* 12-19 (consumed), exactly the legs
  after which both runs stopped. Fix (ed026d4, director spec):
  (A) `< /dev/null` stdin isolation on both invocation variants;
  (B) parse-completeness guard (n_total vs n_manifest → FAIL — catches
  the bug class); + §9 tightening (rc≥128 signal death = FAIL —
  DIRECTOR APPROVED with rationale recorded). Fix re-run: **Run A 9/9 +
  Run B 11/11 PASS, manifest-parse 17/17, integrity CLEAN/INTACT, walls
  530.0s/538.6s within estimates** — acceptance met exactly.
- **§9-honest incident records preserved**: attempt-1 extraction bug
  (relative path → verdict greps read STALE real-tree summaries — the
  attempt-1 PASS verdicts potentially stale; f30b13b absolute-path fix
  makes all reads snapshot-fresh); ghost-run forensics (the exact-PID
  kill was correct in intent but driver.sh OUTLIVED it — runs 074429/
  074603 completed as ghosts; 074603 m1-neg PARTIAL = stale-read PASS +
  external SIGTERM 143, NOT a toolchain finding — the motivation for
  the rc≥128 tightening); all attempt logs + run dirs preserved.
- **Director flags dispositioned**: flag 1 (emulator labels) — m1-build
  corrected beebjit→none (run-m1.sh zero beebjit/m0run invocations;
  "dual-verified" = mkssd build + read-back + info.pl catalogue); flag 2
  (stale reads) — recorded; flag 3 (m2-core legacy hatch) — ACCEPTED
  (snapshot isolation makes the overwrite hazard structurally absent;
  hatch record obligation met by manifest note + report + this entry;
  hatch command recorded in the replay record).
- Records: m3-plan M3-1 → DONE (4-dispatch plan consolidated to 3 by
  practice — old M3-4 folded into M3-1 recording + M3-2 check mode);
  acceptance-map rows 1/2/5/6/7/9 progress recorded.
- Dispatched: **M3-2 (Strata)**: runtime/negative legs execution
  (6 m3-2-scope legs; B-Em hygiene DISPLAY=:1 + isolated HOME + cfg
  guards; exitbrk PARTIAL expected — injection UNAVAILABLE, record as
  measured) + --replay-leg check mode (byte-identical verdict diff) +
  oracle coverage extension (rt-* fixtures). Brief:
  /tmp/opencode/beebcc-check/m3-2-brief.md. Basalt idle.

---

## 2026-12-17 — M3-2 processed: runtime/negative legs + replay mode + oracles DONE; M3-3 staged

- **M3-2 (Strata) COMPLETE** — report: /tmp/opencode/beebcc-check/m3-2-report.txt
  (17,713 B). Commits 08da29a (P3) → 9421063 (P2) → d5f4491 (P2 fix)
  → 04f72ff (discrepancy treatment) — pushed by director.
- **P1**: 17 legs as-run (085110, 27m40s): 15 PASS / 1 FAIL (m2-files)
  / 1 PARTIAL (exitbrk P5-(a) injection UNAVAILABLE — expected); suite
  exit 1 HONEST as-run (no masking); integrity CLEAN/INTACT
  (1551/1551 delta 0, RUNTIME2 included)/CLEAN; manifest-parse 17/17;
  B-Em prereqs verified pre+post (cfg model=3 + vdfsenable=false
  unchanged; 29 responder hits; launcher dual-emulator PASS);
  m2-runtime PASS 774s (sections I-VII, both emulators exercised).
- **m2-files FAIL root-caused + treatment (director design decision)**:
  the FAIL is the runner's BY-DESIGN ADR 0003 NAUG-discrepancy flag
  (QA#8 F7 — OSFILE A=5 P1=RESUMED-PLAIN a=00 vs NAUG:11680-11681
  blanket; signature-verified by the agent across runner source :445 +
  summary-4 + 085110, reproducible across 4 runs — NOT taken on the
  director's word). Treatment (04f72ff): verdict-mode "discrepancy"
  (m2-files ONLY) — FAIL + exact signature → PARTIAL (recorded, not a
  pass; exit-3 convention); raw verdict line verbatim + note field;
  FAIL-SAFE (wording change → signature absent → leg FAILs); runner
  UNTOUCHED. Focused post-fix re-run (092910): m2-files PARTIAL, suite
  exit 3 = the expected honest M3 state. The 085110 as-run record is
  PRESERVED (treatment proven by re-run, not by rewriting history).
- **P2 --replay-leg check mode**: 8 demos — 5 byte-identical PASS
  (cross-HEAD determinism: M3-1 records at ed026d4 replayed at d5f4491;
  PARTIAL-leg check: m2-files post-fix) + 3 DRIFT exit 1 kept (class
  flip; 1-char line alteration; m2-files pre/post-fix semantic change —
  the strongest demo: the contract empirically notices classification
  changes). Two defects found by dev testing, kept + fixed: valueless-
  option dash `shift 2` infinite loop (latent since M3-1; `$# -ge 2`
  guards; runaway killed by exact PID) + replay-record leg-id parser
  bug (header-comment fallback).
- **P3 oracles**: 6/6 byte-exact (rt-mem 98B / rt-str 158B / rt-fmt
  40B wired via READ-ONLY stubs #including the actual fixtures — no
  mirror drift; rt-printf/rt-wide deferred with documented reasons —
  glibc-vs-target route divergence / runner VI already carries host
  recomputation). strncat DEV handled per ADR 0003: target records
  STRNCAT-DEV, host oracle pins STRNCAT-OK — "neither asserted nor
  hidden".
- Records: m3-plan M3-2 → DONE; acceptance-map rows 3/4/7/8 → IN
  PROGRESS with M3-2 evidence.
- Dispatched: **M3-3 (Strata)**: final --all evidence run into
  artifacts/m3 (expected exit 3: exitbrk + m2-files PARTIALs recorded)
  + exit-evidence summary (the five §8:197/§8:204 mappings) + close
  report + QA#9 handoff package. Brief:
  /tmp/opencode/beebcc-check/m3-3-brief.md (finalized). Basalt idle.

---

## 2026-12-17 — Owner policy change: model routing (Basalt heavy / Strata light) + throughput rules; config updated

- Owner instruction (2026-12-17): maximize total TPS / minimize stalls across
  both GPUs. Routing: heavy reasoning / primary orchestration / multi-file
  edits / code generation / architecture review / vision-screenshot QA →
  Basalt (5060 Ti); lightweight high-frequency text-only/mechanical tasks
  (searches, log parsing, commit summaries, format checks, boilerplate,
  triage) → Strata (2070).
- **Port clarification (owner)**: 8080 = the proxy socket (canonical — "allows
  switching models/engines"; USE 8080); 8095 = the direct engine IP. Config
  keeps 8080 (verified: both ports serve the same Basalt model — qwen4-35b-a3b,
  n_ctx 524288, text/image/video; 8080 is the systemd-managed front).
- Global config (the opencode config dir, outside the repo — not committed):
  opencode.json `small_model` basalt/qwen4-fast →
  strata/qwen4-35b-a3b-gsq-rco-iq3_xxs (lightweight internal tasks — titles/
  summaries/compaction — no longer consume Basalt slots; JUDGMENT CALL,
  rollback = restore basalt/qwen4-fast). Provider entries UNCHANGED (basalt
  8080, strata 8280, ollama 11434). Global AGENTS.md: new "LLM serving &
  throughput" section (endpoints + routing + the four throughput rules).
- Project changes (committed): .opencode/agents/implementer.md + qa.md model
  → basalt/qwen4-35b-a3b (heavy roles); researcher/emulator/performance stay
  strata (light/mechanical). AGENTS.md: pipeline table + hard rules 1-2
  rewritten (concurrency: Basalt ≤2 / Strata 1, max total 3, disjoint trees;
  routing policy supersedes the 2026-12-16 all-Strata policy; Ollama
  prohibition kept; Strata endpoint check → Strata dispatches only); new
  "Throughput & concurrency rules" section (protect Basalt's 2 slots;
  prefix-cache hit rate; uncached-prefill contention; concise output);
  director-utilisation + concurrency-ceiling updated (max 3 workers).
- Validation: global opencode.json VALID JSON (jq); agent model fields
  confirmed (implementer/qa = basalt; researcher/emulator/performance =
  strata); project opencode.json unchanged + valid; both AGENTS.md sections
  present. Permissions UNCHANGED (already role-appropriate: qa read-only,
  researcher docs/artifacts-only, etc.).
- The running M3-3 session is unaffected (its model was pinned at dispatch);
  future implementer/qa dispatches route to Basalt automatically via the .md
  model field.

---

## 2026-12-17 — M3-3 processed: final evidence run DONE (exit state reached); QA#9 staged; performance measurement built

- Report verified in full (23,386 B; P1/P2/P3 COMPLETE — no partial
  boundaries). Director spot-verification (independent, all matched):
  suite summary 17 legs = 15 PASS / 0 FAIL / 2 PARTIAL / 0 MISSING +
  parse guard "manifest-parse: complete (17 of 17 legs)" + VERDICT
  PARTIAL "recorded, not passes" + SUITE-DONE exit 3; both PARTIAL
  verdict files carry the claimed note:/verbatim lines; 3 replay demos
  verdict-diff 0 B + recorded==replayed (cmp-verified); RUNTIME2 triple
  hashes match claims byte-exactly (75e3ed16/764adad5/ac75687a);
  1caf8e3 = tests/m3/README.md only (+45/-1); 17 verdict files on disk.
- FINAL RUN (artifacts/m3/m3-suite-20261217-094017, HEAD 47d3406,
  selection all, window 09:40:17→10:08:08 UTC = 27m51s; legs sum
  1661.3s, every leg within manifest estimate): EXACT expected state —
  zero deviation, no root-causing needed. The 04f72ff discrepancy
  treatment behaved as designed in a full --all run for the first time
  (M3-2 had proven it only via focused re-run). Integrity
  CLEAN/INTACT(1551 Δ0)/CLEAN; contamination 0.
- Exit-evidence summary landed (artifacts/m3/m3-exit-evidence-summary-
  20261217-101542.txt, 8,795 B): the five §8:197/§8:204 mappings all
  trace to FINAL-run records or committed paths; dev evidence stays
  /tmp-quoted. M4+ usage doc committed (1caf8e3).
- Replay demos FROM the final run's records: m1-manifest/m2-stack/
  m2-agg all byte-identical exit 0 (verdict-diff 0 B; cross-HEAD
  determinism demo — replay HEAD e6e55ed, head-match 0 recorded not
  gating per suite design).
- Records: m3-plan M3-3 → DONE; acceptance-map rows 1-9 → EVIDENCED
  (pending QA#9), row 10 = QA#9. M3 close sequence now: QA#9 → M3
  close record (acceptance-map + progress; NO freeze ADR — M3 is not
  an ABI gate). M3+ backlog: 11 items recorded (report Part 4).
- Commits pushed with this record: 1caf8e3 (M3-3 README/M4+ doc) +
  processing record.
- PERFORMANCE MEASUREMENT (owner directive 2026-12-17 — the multi-agent
  configuration is itself a performance test): director harness built
  (/tmp/opencode/beebcc-check/perf-analyze.py + perf-sampler.sh;
  outputs artifacts/perf/ — gitignored). Baseline extracted from
  OpenCode session_v2 DB (read-only): 44 BEEBCC sub-agent sessions with
  tokens/cache/wall. Engine aggregates: Basalt n=5 = 28.2 out-tok/wall-s
  vs Strata n=39 = 7.5 (task-mix confound recorded; task-matched pairs:
  file-bindings phase-1 Strata-interrupted→Basalt-completed 12-16;
  QA#8 Strata 1651s/25,018-out vs QA#9 Basalt = the live A/B). GPU
  sampler live (window from 10:17 UTC: 2070 avg 83% util — Strata
  inference hot; 5060 Ti resident 15.5 GB, util spikes per director
  turn). M3-3 final session numbers: 43.5 min wall / 19,277 out /
  94.4% cache hit (shell-heavy suite run — token-low by design; the
  driver script carried the wall). QA#9 = first live new-routing
  (Basalt-backed) dispatch; sampler CSV segments by timestamp at the
  dispatch moment.
- Staged: QA#9 (qa agent — Basalt-routed per the e6e55ed policy; read-only
  permissions; doubles as the performance A/B). Brief finalized with
  final-run paths: /tmp/opencode/beebcc-check/qa9-brief.md. Dispatching
  immediately after this commit.

---

## 2026-12-17 — M3 CLOSED (QA#9 PASS → close record) + multi-agent performance A/B final

- QA#9 (M3 close audit, qa agent — FIRST Basalt-routed dispatch; routing
  verified at session level: providerID=basalt/modelID=qwen4-35b-a3b in
  the session DB, not assumed): report /tmp/opencode/beebcc-check/
  qa9-report.txt (18,780 B) — 4/4 checks PASS (A final-run integrity /
  B five §8:197/§8:204 exit-evidence mappings / C §9 discipline /
  D acceptance-map cross-check), ZERO [P] findings, 4 INFO observations,
  recommendation **CLOSE**.
- Director verification of QA#9 (independent, on disk): qa9-dev evidence
  present (3 fresh replay demo dirs — host-oracles ×2 + m1-neg, all
  verdict-diff 0 B class PASS; nowow-recomputed.txt 228 KB = the full
  1551-file re-hash; stdout captures); legs.conf sha 03fe5e5d...
  re-verified; RUNTIME2 triple re-hashed at M3-3 processing (all match);
  tree clean (0 dirty paths); git diff 47d3406..ca632a0 scope claim
  confirmed (docs/AGENTS/.opencode/tests-README only — no runner/test/
  tool/target changes, so the cross-HEAD byte-identical replays are
  consistent).
- §9-honest observation ON THE QA REPORT ITSELF: QA#9 self-reported wall
  "~20 min"; the session DB records 259 s (4.3 min: 10:23:02 → 10:27:21)
  and QA's own demo-dir stamps (10:24:35/10:26:03) + report mtime
  (10:27:18) corroborate the DB. Substance unaffected (every substantive
  claim verified above) — the duration estimate was simply wrong.
  Recorded, not masked; §9 discipline applies to audits too.
- M3 CLOSE RECORD: acceptance-map rows 1-9 → CLOSED (QA#9 PASS at
  ca632a0), row 10 → DONE; m3-plan gains the CLOSED header + durable
  M3-surfaced backlog items (a)-(e); exit state = suite VERDICT PARTIAL
  exit 3 (15 PASS + 2 PARTIAL recorded, not passes: m2-files discrepancy
  per ADR 0003 + exitbrk P5-(a) injection UNAVAILABLE on beebjit 0.9.8);
  NO freeze ADR (M3 is not an ABI gate). The M2→M3 arc is complete:
  M0 bootstrap → M1 core → M2 bindings/ABI (frozen) → M3 correctness
  (consolidated, 17-leg suite as the per-milestone subset runner).
- PERFORMANCE A/B FINAL (owner's multi-agent-configuration test):
  QA#8 (Strata, 12-17 04:53) 1,651 s wall / 25,018 out / 15.2
  out-tok-per-wall-s / 98.2% cache hit  vs  QA#9 (Basalt, 12-17 10:23)
  259 s / 14,546 out / 56.1 / 97.2% — **6.4× wall-time ratio, 3.7×
  tok/s ratio, same audit class**. Confounds recorded honestly: QA#9's
  brief was more prescriptive (10-item handoff index + director-verified
  paths) and the evidence bases differed (M2 vs M3 close). The
  engine-level evidence points the same way: aggregate 28.2 vs 7.5
  out-tok/wall-s (Basalt n=5 vs Strata n=39) and the matched
  file-bindings phase-1 pair (Strata interrupted → Basalt completed).
  GPU sampler, QA#9 window (2 s cadence): 2070 avg **0%** util (Strata
  cold — role separation real: the heavy audit consumed ZERO 2070
  capacity) / 5060 Ti avg **93%** (≥50% in 94% of window). Sampler era
  closed (CSVs in artifacts/perf/ — gitignored).
- VERDICT on the new configuration: the routing (heavy→Basalt ≤2
  protected slots, light→Strata single, internal tasks→Strata)
  delivers the intended effect — milestone velocity on the fast engine,
  the 2070 preserved for mechanical work, no slot contention or stalls
  observed in the first live window. Residual risk kept on record:
  director + 2 Basalt workers = 3 consumers on 2 slots (mitigated by
  concise-director turns, not eliminated).
- Next work package: M4 · Model B preview (PLAN §8:198 — installable
  Linux SDK, DFS packaging, memory reports; acceptance: clean install
  builds + runs a MODE 7 file utility and a MODE 2 sprite demo; an
  oversized build fails clearly). M4 plan skeleton next; first M4 leg
  needs the legs.conf scope-tag + --milestone vocabulary extension
  (m3-plan backlog item (e)).

---

## 2026-12-17 — M4 plan skeleton created (inventory-verified; D1-D7 open)

- docs/m4-plan.md created (director): §8:198 decomposed into six
  elements (installable SDK / DFS packaging / memory reports / MODE 7
  file utility / MODE 2 sprite demo / oversized-build negative) +
  §8:204 subset integration.
- Inventory findings (facts, grounded): PRESENT — filedemo.c, mkssd.py,
  tools/launcher/, toolchain/bootstrap.sh + pins, lib/ + feature table,
  tests/{host,launcher,m0..m3} + suite v2, SPEC/ABI. ABSENT (verified):
  driver/ + unified beebcc CLI (builds live in per-test runners calling
  pinned clang directly), memory-report code, sprite fixtures (zero
  grep hits — M5's "existing sprite fixtures" control does not apply),
  make interface, installer. M4 = where the driver CLI materializes.
- Dispatch plan (draft): M4-1 build interface + memory reports →
  M4-2 examples + negative paths → M4-3 install + clean-install
  verification + suite integration + final evidence run → QA#10.
  Acceptance-map skeleton at M4-1 dispatch (M3 pattern).
- Backlog absorption review: NO M2 deferral forced into M4 (all stay
  in the m3-plan backlog); page-one budget stays M6; memory-report
  schema noted as the M6 measurement basis (D3 consumer).
- Design decisions D1-D7 OPEN with director proposals recorded
  (install form; CLI minimum-vs-stretch; report format; sprite demo
  scope; new fileutil example vs fixture; suite extension via legs.conf
  scope tags + vocabulary item (e); make commands materialization).
  Resolution = next director work package (before M4-1 dispatch);
  optional Strata researcher lookup on packaging conventions only if a
  decision needs external evidence.

---

## 2026-12-17 — D1-D7 RESOLVED (owner instruction: resolve ONLY, then stop — M4 NOT started)

- All seven M4 design decisions resolved in docs/m4-plan.md (each with
  Decision + grounding + boundary; zero external research needed —
  every decision grounded in PLAN.md + verified repo state):
  - D1: offline POSIX-sh installer tools/install.sh, PREFIX-capable
    (default /usr/local), toolchain = prerequisite (never fetched),
    disposable-prefix acceptance verification, tarball/full docs = M8.
  - D2: CLI MUST-list = §3:59-63 canonical spellings + §2:39 override
    rejection + §3:65 artifact rules (disk: 5-piece set; .bin: 4-piece)
    + failure clarity (staging→promote, never stale) + command echo +
    clang.cfg/platform wrapping; passthrough set (-S/-c/-I/-D/-Werror/
    deps/multi-TU); stretch = linker maps; deferrals recorded with
    reasons (never silent).
  - D3: human summary + memory-report.json schema v1 (§6:153 content
    verbatim; §4:89 M0 lineage; declared budgets only — never
    fabricated measurements; byte-stable/golden-testable; M6-additive).
  - D4: minimal examples/sprite-demo.c (VDU render, ≤16×16 embedded
    sprite, .bin form, 5,888 B ceiling — shrink the sprite, never the
    check; streamcheck capture; doubles as §2:32's tight-budget probe).
  - D5: NEW examples/fileutil.c (deterministic batch catalogue/save/
    load/compare on M2-proven OSFILE patterns); filedemo.c STAYS
    frozen fixture (evidence chains cite it).
  - D6: suite v3 — legs.conf scope tags + --milestone vocabulary
    (= backlog item (e) absorbed); artifacts/m3 frozen into the
    no-overwrite set; M4 close = m4 scope + M3 --all regression into
    artifacts/m4/ fresh names.
  - D7: Makefile at M4-1 (doctor + bootstrap wrapper) growing at M4-3
    (smoke/test/install); bench=M6, release-check=M8 recorded.
- FOUND during grounding (record hygiene; NOT fixed this turn per the
  scope instruction): ABI.md line 3 status header still reads "DRAFT /
  PRE-FREEZE" although the ABI is FROZEN (ADR 0004 ACCEPTED — M2
  CLOSED). The header is a status record, not frozen contract text;
  proposed one-line correction with the ADR 0004 citation awaits owner
  go-ahead (next record pass). Flagged because a new reader could be
  misled about contract status before M4 work references ABI.md.
- STOP state per owner instruction: no M4 dispatch, no sub-agents
  launched, both GPUs idle, queue owner-gated. On resume: M4-1
  dispatch prep (brief + docs/m4-acceptance-map.md skeleton + GPU
  sampler relaunch).

---

## 2026-12-17 — Owner stop-work: M4 window interrupted; /tmp swept to artifacts/preserved-tmp/

- Owner instruction: stop work ASAP; make sure nothing important is
  stored in /tmp; report back.
- M4 launch (recorded retroactively — the window was interrupted
  before its processing entry): 11:29-11:30 UTC three-worker config
  dispatched — M4-1 (implementer/Basalt, build interface + memory
  reports), M4-2a (implementer/Basalt, example sources), researcher
  (Strata, B-Em injection feasibility = backlog item (b)). Routing
  verified at session level (providerID in the DB, not assumed). GPU
  sampler relaunched (label m4-3worker-b2s1); acceptance-map skeleton
  committed first (eb705ad, 11 rows).
- Stop executed: all three sessions confirmed CANCELLED via
  session.interrupt (which also stops their background commands); GPU
  sampler stopped (exact PID 1566428); stray-process scan clean.
  Interrupted-session token accounting (DB): M4-1 in=234,070
  out=19,262 reasoning=24,993; M4-2a in=239,662 out=4,180
  reasoning=36,629; researcher in=155,178 out=3,763 reasoning=18,427.
- M4 state on resume: acceptance-map rows UNCHANGED (OPEN/QUEUED — no
  processing happened); briefs durable at
  artifacts/preserved-tmp/2026-12-17/beebcc-check/{m4-1-brief.md,
  m4-2a-brief.md, emu-injection-brief.md}. M4-1 left UNCOMMITTED
  partial files in the working tree: driver/beebcc.py (16,674 B) +
  tools/memory-report.py (16,852 B) — snapshot-copied to
  artifacts/preserved-tmp/2026-12-17/m4-1-partial-work/ (insurance).
  Unverified → NOT committed; on resume: review or discard before
  re-dispatch. M4-2a + researcher: no file writes (interrupted before
  first write — trees clean).
- /tmp sweep (owner instruction): /tmp is tmpfs (RAM) — wiped on
  restart (the 12-16 README fact). All BeebCC material MOVED to
  artifacts/preserved-tmp/2026-12-17/ (258 entries; symlinks left at
  the original /tmp paths — every citation in docs/ and reports stays
  valid); 6,073 excluded entries = the 12-16 adjudicated
  regenerable/other-project list + clearly other-project families
  (full list in the preserved-tmp README sweep section). Integrity
  spot-checks: the four milestone report sizes exact (29,484/17,713/
  23,386/18,780 B); osword-trace-s1.txt apparent size exact
  (314,537,038 B; DEST du 386M apparent / 208M actual — btrfs
  compression); 085110-era records (QA#9 Check C citation) preserved;
  all key symlinks resolve. bem-home: live path untouched (conventions
  hardcode it) + snapshot copy preserved.
- Repo state: HEAD eb705ad + this commit; working tree carries ONLY
  the two untracked M4-1 partial files (documented above). No
  sub-agents running; GPUs idle; queue owner-gated.

---

## 2026-12-17 — Owner: resume (the /tmp sweep was precautionary; no restart occurred). M4 window re-dispatched

- Owner instruction: continue working now; the sweep was precautionary
  (no restart happened).
- M4-1 partial-work adjudication (the stop record's resume prerequisite):
  driver/beebcc.py (397 lines) + tools/memory-report.py (420 lines) —
  both py_compile CLEAN; structure matches the briefs (beebcc.py:
  die/echo/run/parse_args/remove_previous/dfs_name/write_disk_meta/main
  = the D2 surface incl. stale-output discipline; memory-report.py:
  manifest parse/readelf sections/symbols/provenance = D3 schema v1;
  docstrings cite the resolved decisions accurately). JUDGMENT: ADOPT —
  the re-dispatched M4-1 reviews them against the brief (fix/complete
  sound parts, replace unsound ones; the decision gets recorded in its
  report) — not blind trust, not wholesale discard. Snapshots stay at
  artifacts/preserved-tmp/2026-12-17/m4-1-partial-work/.
- Re-dispatched (same three-worker config; disjoint trees unchanged):
  M4-1 (implementer/Basalt), M4-2a (implementer/Basalt), researcher
  (Strata — endpoint re-checked UP, 401 auth-gated). Briefs unchanged
  (durable at artifacts/preserved-tmp/2026-12-17/beebcc-check/); the
  M4-1 prompt carries the partial-work adjudication. GPU sampler
  relaunched (label m4-resume-b2s1, epoch 12:03:36 UTC).
- Acceptance map rows unchanged (OPEN/QUEUED — no processing happened);
  the stop record (7280832) stands as the interruption history.

---

## 2026-12-17 — Owner pause: 2 Basalt workers stopped (Basalt engine restart required)

- Owner instruction: pause the 2 Basalt sub-agents when safe; the
  Basalt engine (RTX 5060 Ti) needs a restart.
- Safety scan before the interrupts: CLEAN — no file writes in the
  worker trees in the preceding 30 s; no background build/emulator
  processes. Both sessions interrupted (session.interrupt; confirmed
  cancelled — background commands stopped with them).
- Paused state on disk (all UNTRACKED = unverified work, uncommitted
  per discipline): M4-1 progressed substantially this window —
  driver/beebcc.py + tools/memory-report.py (the ADOPT-review set,
  grown), plus NEW: Makefile, tools/doctor.sh, tests/m4/ leg runners.
  M4-2a: ZERO file writes (interrupted while still reading/verifying).
  Token accounting at pause (resume sessions): M4-1 in=233,988
  out=25,699; M4-2a in=83,436 out=2,455.
- Researcher (Strata, ses_d7c1ca78affd4r1imaIsSIaPiF) UNAFFECTED —
  still running (DB last-update advancing; out=5,555 and growing).
  GPU sampler keeps running (m4-resume-b2s1 — records the engine-
  restart window on the 5060 Ti).
- Paused-tree snapshot: the r2 partial set (M4-1's current files)
  copied to artifacts/preserved-tmp/2026-12-17/m4-1-partial-work-r2/
  (the r1 snapshot stays as the interrupted-window record).
- Resume protocol (owner signal after the restart): verify tree state
  against the pause baseline above (git status: Makefile, driver/,
  tests/m4/, tools/doctor.sh, tools/memory-report.py untracked), then
  either (a) follow-up the same sessionIDs (context preserved) or
  (b) fresh dispatch from the durable briefs — M4-1's review set is
  now the full r2 file list, not just the original two. Both routes are
  covered by the briefs' verify-before-report discipline; the
  acceptance map stays OPEN/QUEUED until processing.

---

## 2026-12-17 — Researcher text-only verdict preserved; confirmation follow-up dispatched (Strata)

- The resumed researcher session hit its step budget: verdict delivered
  TEXT-ONLY, deliverable files NOT written (mandatory file delivery
  missed — recorded, not masked). Verdict preserved verbatim at
  /tmp/opencode/beebcc-check/emu-injection-report-text-only-20261217.txt
  (5,030 B; symlink → preserved-tmp, durable).
- Verdict (PROVISIONAL): mechanism-FEASIBLE, source-verified against the
  local b-em clone (fb059ce, read-only) — BRK injectable via rset PC +
  0x00 opcode semantics; IRQ injectable via debugger-programmed System
  VIA (writem FE44/FE45 + FE4E C0); NMI not injectable (FDC-only — not
  needed for P5). Runtime confirmation PENDING: probes P0/P1/P2
  designed but NOT executed (zero probe runs).
- Backlog discipline: item (b) does NOT convert to an exitbrk leg until
  the measured runtime confirmation lands.
- Confirmation follow-up dispatched to the SAME session (fresh step
  budget; endpoint re-checked UP 12:41 UTC, session idle): execute
  P0/P1/P2 on the pre-built fixtures (/tmp/opencode/beebcc-check/
  emu-injection/ — 6 files intact), measure the flagged MOS-dispatch
  dependencies, WRITE BOTH deliverables (report Parts 0-4 +
  docs/hardware/b-em-injection-feasibility.md) — files-first priority,
  honest PARTIAL valid, unwritten files not.
- Concurrent workers: M4-1 + M4-2a (Basalt) resuming from pause;
  M4-2a's examples/ partials visible in the tree (untracked =
  unverified — processed only when its report lands).

---

## 2026-12-17 — M4-1 processed: VERIFIED, integrated (9c3dd9c), map rows 2+4 CLOSED

- Report: /tmp/opencode/beebcc-check/m4-1-report.txt (20,250 B, durable
  symlink). Verdict M4-1 COMPLETE; partial work ADOPTED + completed
  (11 driver fixes + 5 report-tool completions, all live-test-found,
  recorded in Part 0 — the adopt/replace adjudication honored).
- Director spot-verification (independent, not trusting the report):
  py_compile CLEAN; targets/ diff empty (read-only honored);
  tests/m4/run-m4-1.sh RERUN rc=0 with VERDICT: PASS in the fresh dev
  evidence (m41-dev-20261217T124654Z — runner writes verdicts to the
  evidence dir, stdout silent: convention noted); make doctor rc=0
  (9 OK / 0 UNAVAILABLE / 0 FAIL) — matches claims exactly.
- Integration: commit 9c3dd9c (M4-1's tree only: Makefile, driver/,
  tools/doctor.sh, tools/memory-report.py, tests/m4/ ×4; examples/
  left untracked for M4-2a's running session).
- Map: rows 2 (CLI D2) + 4 (D3 reports) CLOSED with evidence; rows
  3/7/10 annotated (M4-1 portion recorded, M4-3 pending); rows 5/6
  await M4-2a; rows 1/8/9 are M4-3; row 11 = QA#10.
- Open questions Q1-Q3 dispositioned (report Part 4):
  Q1 doctor cfg-guard path (/tmp bem-home, tmpfs → explicit
  UNAVAILABLE after restart): DEFER — convention hardcoded across
  runners; not an M4 gate; §9 discipline already correct (not a pass).
  Q2 provenance dirty-flag flips with any tree change: runner holds
  tree state fixed for goldens (documented); "inputs-only hash"
  recorded as an M6 additive schema candidate.
  Q3 modes 0-6 link against mode-7 geometry, ceiling enforced
  driver-side: ACCEPTED as the M4 contract (link.ld header forbids
  extension; per-mode manifests = M5+ target-contract event).
- M4-2b handoff notes received (Part 4: invocation, artifact sets,
  overflow-fixture assertions, per-dir report rule, DFS naming,
  streamcheck convention) — feeds the M4-2b brief when unblocked.
- GPU policy: Basalt slot 2 idle by decision — the next Basalt task
  (M4-2b example leg wiring) is BLOCKED on M4-2a's sources; no
  legitimate work to fill the slot without violating tree disjointness.
  M4-2a (examples/) + researcher confirmation (docs/hardware//tmp)
  still running.

---

## 2026-12-17 — M4-2a processed: VERIFIED, integrated (33eb300); M4-2b dispatched

- Report: /tmp/opencode/beebcc-check/m4-2a-report.txt (15,056 B, durable).
  Verdicts: fileutil PASS (dual-emulator byte-exact), sprite-demo
  PARTIAL (fit + beebjit PASS; B-Em MODE 2 stream capture UNAVAILABLE —
  recorded, not masked), neg-oversize PASS (lld rejection verbatim).
- Director spot-verification via the PRODUCT PATH (driver — M4-2a could
  only direct-build; cross-validates M4-1 + M4-2a together):
  neg-oversize rc=1 + report-only promotion + OVERFLOW status;
  fileutil .ssd rc=0 + 6-artifact set; sprite-demo .bin rc=0 + FITS.
  Evidence: /tmp/opencode/beebcc-check/m42-director/.
- TWO DELTAS recorded (predictions corrected by measurement):
  (1) sprite sizes are build-config dependent — agent's direct
  -O0 -fno-lto: 1,989/4,037 B; driver -O0 passthrough (platform
  -flto): 1,834/3,883 B. Both FIT (headroom ≥1,851); legs must
  measure the ceiling, never hardcode.
  (2) M4-2a Q4's "~20 KB excess under -mmode=2" prediction WRONG —
  mode-7 link geometry makes lld reject first: measured excess
  2,864 B (.noinit top contributor; .bss 815). M4-2b brief carries
  the corrected numbers.
- Q routing: Q1 (B-Em MODE 2 debugger-dump invisibility, 5 experiments,
  MODE 7 control proves method) → backlog: emulator/researcher task
  AFTER the injection confirmation lands (don't expand the running
  researcher's scope mid-flight); Q2/Q3 (PLOT byte order + coordinate
  space — recorded assumptions, valid under both candidates) → visual
  confirmation deferred (no screenshot tooling in M4-2a scope); Q5
  (OSFILE op-5 missing-file A=0 measurement) → hardware-notes backlog;
  Q6 name-collision lesson lives in fileutil.c header.
- Integration: commit 33eb300 (5 examples/ files; filedemo.c frozen —
  diff empty). Map rows 5/6 annotated OPEN (wiring M4-2b/M4-3; row 6
  carries the recorded PARTIAL).
- M4-2b dispatched (Basalt slot 2 — unblocked by 9c3dd9c + 33eb300):
  tests/m4/ example leg runner through the driver product path,
  corrected measurements + both handoffs (M4-1 Part 4, M4-2a Part 3)
  wired into the brief; B-Em sprite stream leg = explicit UNAVAILABLE
  (M4-2a measurement stands; no re-litigation, no fake).

---

## 2026-12-17 — M4-2b processed: VERIFIED, integrated (2bfcc11); M4-3 next

- Report: /tmp/opencode/beebcc-check/m4-2b-report.txt (11,437 B, durable).
  Verdict COMPLETE: full-runner PASS rc=0 twice + byte-identical
  determinism (verdict lines + 6 binary artifacts cmp-clean); legs
  A/B/C all PASS; B6 B-Em sprite stream explicit UNAVAILABLE (never a
  pass — convention deviation from run-m4-1.sh recorded per brief).
- Director spot-verification: independent rerun rc=0 with VERDICT: PASS
  + the UNAVAILABLE line explicit (evidence m42-dev-20261217T130231Z);
  tree state exactly the runner; report deviations all consistent
  (marker-address deltas are build-config dependent — runner derives
  from each build's ELF, nothing hardcoded; FILEUTI truncation vs
  M4-2a's manual FILEUTL — no action, Q6 lesson holds).
- Director fix (evidence-based, recorded): oversize.c header comment
  corrected — the stale "~20 KB excess" prediction replaced by the
  MEASURED product-path behavior (excess 2,864 B, .noinit top; lld
  rejects against mode-7 geometry first). M4-2b flagged-not-fixed per
  frozen-tree discipline; comment-only, no evidence invalidated.
- Integration: commit 2bfcc11 (runner + comment fix). Map rows 5/6/7
  annotated (M4-2b wiring done; clean-install + suite wiring = M4-3).
- M4-3 scope (next dispatch, single implementer — trees entangled):
  D1 installer + clean-install verification (§8:198 verbatim), Makefile
  smoke/test/install (D7), suite v3 wiring (D6: scope tags +
  --milestone vocab, artifacts/m3 no-overwrite, final evidence run
  m4 scope + M3 --all regression into artifacts/m4/), then QA#10.
  Handoff inputs: M4-2b Part 3 (wiring inputs, M42_RUN evidence knob,
  permanent-UNAVAILABLE pattern options, determinism caveats).
- M4-3 DISPATCHED (Basalt; brief m4-3-brief.md — WPs 1-4, director
  B6-pattern decision recorded: keep run-m4-2.sh's PASS-with-explicit-
  UNAVAILABLE convention, close record carries the PARTIAL; commit-
  before-snapshot ordering mandated for WP4). Researcher confirmation
  (Strata) still running — trees disjoint.

---

## 2026-12-17 — M4-3 mid-flight: step budget hit; integrity flags DIAGNOSED (environmental); resumed

- M4-3 session hit max steps mid-work: WP1 LANDED+verified (install.sh);
  WP2 LANDED, clean-leg fixes applied, post-fix re-run pending; WP3
  LANDED, dev-run partial (m4-build/m4-examples PASS; m4-install/
  m4-clean-install MISSING exit 97 = uncommitted, git-archive harness;
  integrity VIOLATED/CONTAMINATED flagged, agent correctly refused to
  proceed undiagnosed); WP4 NOT STARTED; report unwritten.
- DIRECTOR DIAGNOSIS (read-only verification of the agent's evidence):
  flags are ENVIRONMENTAL SELF-REFERENCES, not defects — (1) /tmp/
  opencode/beebcc-check is a SYMLINK into artifacts/preserved-tmp/
  (12-17 rescue): the dev suite's own evidence wrote inside the
  protected tree (+15 nowow, 21/22 contamination entries); (2) the
  live GPU sampler CSV appended mid-window (remaining delta + 1
  entry). Contamination scan is repo-wide find -newermt + declared-
  dir prunes; all 22 entries artifacts/-scoped; researcher had written
  no docs/hardware/ files (no contamination role).
- Mitigation rules issued with the resume: suite --evidence-dir under
  a REAL /tmp dir (/tmp/beebcc-live/); sampler stop/start around each
  suite window (exact PID); report written only after the last
  integrity capture; docs/hardware/ contamination (if any) = explained
  concurrent-worker writes, recorded not fatal.
- M4-3 RESUMED (same session, fresh budget): plan steps 2-6 (clean-leg
  re-run -> commit-all -> dev suite expecting CLEAN -> WP4 close runs
  -> report). Budget priority: WP4 + report first.

---

## 2026-12-17 — M4-3 processed: COMPLETE, all claims verified; map rows 1-10 CLOSED; QA#10 + suite-speedup dispatching

- Report: /tmp/opencode/beebcc-check/m4-3-report.txt (21,229 B, durable).
  WP1-WP4 ALL COMPLETE. Director verification: run (a) m3-suite-
  20261217-140404 exit 3 + run (b) m3-suite-20261217-143841 exit 3
  (both: 19 PASS / 0 FAIL / 2 PARTIAL = the documented stable states —
  m2-files discrepancy + m2-exitbrk P5-(a); integrity CLEAN both —
  nowow INTACT 39276/39276 m3 FROZEN, contamination 0; parse guard
  21/21; all 4 M4 legs green); attempt-1 exit 1 PRESERVED (132720,
  never masked); tree clean; commits 77d6c5d + 98a806f; sampler
  restarted PID 2854585 (era CSV gpu-m4-resume-b2s1-20261217-151410;
  stopped window 13:27-15:14 = the two integrity windows, recorded).
- Suite v3 manifest delta: legs.conf sha 03fe5e5d -> 2684eee3 (POST-M3-
  EVIDENCE edit per backlog (c) convention; M3 snapshot preserves the
  old sha as history; SUITE_VERSION=3 in every run manifest).
- Map: rows 1-10 CLOSED (row 6 CLOSED-with-recorded-PARTIAL: B6 B-Em
  sprite stream UNAVAILABLE — M3-close pattern, never a pass); row 11
  IN PROGRESS (QA#10 dispatching).
- BACKLOG LEDGER (owner directive 2026-12-17: execute at the earliest
  safe moment, NOT deferred post-M4):
  (f) beebjit -fast speed-up — env-knob design (BEEBCC_BEEBJIT_FAST;
      invocations distributed across runners, m0run.sh is a recorder not
      an invoker); gate = byte-identical captures vs default-accuracy
      baseline (determinism oracle), per-leg adoption; B-Em pacing
      investigated separately (video/event-loop coupled).
  (g) suite leg parallelization — harness redesign (own decision +
      review): per-slot resource isolation (B-Em HOME/cfg, beebjit cwd,
      disc dirs), replay semantics preserved, byte-identical determinism
      check vs sequential baseline; 24 cores / load ~6 = headroom real;
      slots sized against director/GPU-engine headroom. (f)+(g) compound.
  Dispatched as the suite-speedup work package IN PARALLEL with QA#10
  (Basalt 2 + Strata 1 — ceiling, trees disjoint; M4 close record
  unaffected: QA audits the recorded config).
- Researcher track: run-5 (execution-only scope) in flight, staged
  writes; run-2 + run-4 text reports moved to durable paths
  (preserved-tmp beebcc-check/). Run-4's MOS 1.20 vector decode
  (&DC1C shared BRK/IRQ entry) is new measured evidence for the
  findings doc.

---

## 2026-12-17 — M4 CLOSED (QA#10: CLOSE-WITH-RECORDED-PARTIALS)

- QA#10 report: /tmp/opencode/beebcc-check/qa10-report.txt (15,301 B,
  durable). Recommendation: CLOSE-WITH-RECORDED-PARTIALS — all 6
  checks PASS; close state matches the contract EXACTLY (21 legs
  19/0/2, exit 3 ×2, integrity CLEAN, attempt-1 preserved, B6
  unmasked); 4/4 replays byte-identical vs the ISOLATED 98a806f
  worktree (build/qa10-wt, removed after — the moving live tree
  contributed NO verdict; concurrent speedup edits audited out);
  no [P1]/[P2] findings.
- [P3] nits dispositioned (director): (a) director rerun logs are
  0-byte redirects — citation weakness only (substantive evidence in
  sibling dev dirs, verified present); (b) M4-3 "no docs/ writes" vs
  diff-range artifact (75c92ea director record inside 38522c7..77d6c5d;
  progress.md director-owned; the agent commit itself touches no
  docs). No action — recorded.
- [P-obs] recorded: 0-byte console logs = the accepted M3-close
  pattern (authoritative evidence = verdicts/ + replay/ + snapshot
  summaries); per-leg detail summaries ephemeral by D6 design.
- EXIT STATE: close runs artifacts/m4/{m3-suite-20261217-140404 (a),
  m3-suite-20261217-143841 (b)} — both exit 3 (PARTIAL — recorded,
  not passes); attempt-1 132720 exit 1 PRESERVED. PARTIAL inventory:
  B6 B-Em sprite stream (Q1 routed — researcher track live),
  m2-exitbrk P5-(a) (M3 carry-in; backlog (b) decision pending
  researcher r5), m2-files discrepancy (documented stable state,
  ADR 0003 pattern).
- No freeze ADR (M4 is not an ABI gate; ABI stays frozen per ADR 0004;
  any ABI-affecting discovery routes to deferral + ADR process).
- M4 delivered (Model B preview): beebcc CLI (D2), memory reports
  schema v1 (D3), examples fileutil/sprite-demo/neg-oversize (D4/D5),
  offline installer + clean-install verification (D1), Makefile
  doctor/bootstrap/smoke/test/install (D7), suite v3 21 legs (D6),
  QA-audited close evidence.
- In flight: suite-speedup (f)/(g) (owner directive — wall-time
  reduction for M5+); researcher r5 (backlog (b) decision). Next
  milestone: M5 (master128) — planning after these land.

---

## 2026-12-17 — Suite-speedup processed + (f) gate decision; researcher track closed; M5 prep staged

- Suite-speedup report: /tmp/opencode/beebcc-check/suite-speedup-report.txt
  (11,486 B, durable). Honest PARTIAL: (g) --jobs 4 ADOPTED as opt-in
  mechanism (baseline 417s -> 283s, -32% suite wall / -41% leg critical
  path; determinism gate PASS; sequential default unchanged — commits
  97bfdd4/94443a4/902f2f4, tree clean); (f) zero adoption under the
  STRICT byte-identical gate (m2-bindings PASS->FAIL paced-stdin class —
  structural; m4-examples/m4-clean-install: guest layer identical, ONE
  host info:jit diagnostic line shifted). Sampler stop/restart by exact
  PID (2854585->3539044, window 15:37:37-16:06:46Z; era CSV 160646);
  4 verification runs all integrity CLEAN.
- DIRECTOR DECISION (report Part 3.1): the (f) gate is the
  GUEST-OBSERVABLE layer (assert basis + verdict + binaries — M4-2b
  determinism precedent; host info: lines are assertion-basis noise by
  design). m4-examples + m4-clean-install ADOPTED BEEBCC_BEEBJIT_FAST=1
  (measured-safe trio -fast -accurate -opt bbc:cycles-per-run=4000):
  beebjit walls 48.1s->10.5s / 42.6s->3.9s (4.5x/11x). Director
  verification: live adopted-leg run RC=0 VERDICT PASS (evidence
  /tmp/beebcc-live/fadopt-verify). legs.conf adoption + decision note
  committed. m2-bindings stays DEFAULT. Future strict-gate candidates
  recorded in legs.conf (plain-run legs may pass strict — the info:jit
  shift is workload-specific). Handoff notes 3/6 recorded (b-emlog
  run-varying capture design; --jobs B-Em HOME provisioning gate before
  a full-suite parallel close).
- Researcher track CLOSED: r5 measured verdict FEASIBLE (BRK + IRQ
  injection end-to-end; NMI not injectable/not needed); PC+1 claim
  RETRACTED (B-Em pushes PC+2 = real 6502); &DC1C discriminator = B
  flag; v1/v3 delivery failures = E6-vs-EE encoding bugs. Deliverables
  moved durable: docs/hardware/b-em-injection-feasibility.md (11,264 B)
  + preserved-tmp beebcc-check/emu-injection-report.txt (28,068 B).
  Backlog (b) CONVERTED; exitbrk leg work package = M5-era schedule.
- M5 PREP STAGED (/tmp/beebcc-live/m5-plan-skeleton.md -> docs/m5-plan.md
  at finalization): owner directive D10 ADFS disc output (Master
  defaults to ADFS); AT LEAST L format (640K = 80-track double-sided —
  confirmed vs the Watford ARM local copy: *FORMAT S/M/L, 16x256 B/
  track, WD1770, offset 7, skew 9, track-layout table = raw-image
  spec); physical-media requirements (Greaseweazle + Gotek/HXC on a
  real Master). Recon RESOLVED via web (SearXNG owner-fixed): gw
  native acorn.adfs.640 (discussion #601); HXC native Acorn *.ADL
  read/write + flashfloppy acorn config => .adl (655,360 B) is the
  COMMON container (beebjit + Gotek) — builder emits .adl primary +
  gw acorn.adfs.640 physical image. Remaining recon: B-Em .adl
  support, gw format family/write syntax, ADFS version id, !Boot
  semantics, B-Em Master ROM need. b-em discs collection holds 5x
  ARMEvaluationSystem .adl @ 655,360 B (= L) + MasterWelcome.adl as
  test material.

---

## 2026-12-17 — M5 LAUNCHED (owner directive: complete M5 now; faster testing)

- docs/m5-plan.md FINALIZED (e1fca6e): D1-D10 RESOLVED (D9 exitbrk leg
  DEFERRED TO M6 — reason recorded, feasibility measured; D10 ADFS per
  owner directive: L-format minimum, physical-first builder, .adl common
  container, gw + B-Em paths). docs/m5-acceptance-map.md: 11 rows OPEN.
- Three workers dispatched (routing DB-verified; Basalt 2 + Strata 1 =
  ceiling, trees disjoint):
  M5-1 (Basalt): targets/master128/ + CLI + report rows + dual-emulator
  flat-code qualification (tests/m5/run-m5-1.sh) + scoped recon (backend
  emission, MOS 3.20 zero-page, B-Em model 5).
  M5-4a (Basalt): tools/mkadfs.py physical-first ADFS builder (.adl
  primary + gw acorn.adfs.640 + B-Em stub) + format recon (B-Em .ssd
  geometry, ARM boot wording, gw family, B-Em ROM need).
  M5-RECON (Strata): docs/hardware/master128-sideways-shadow-recon.md —
  OSBYTE &44/&45, OSWORD &42, LYNNE mechanics, emulator support facts
  (for M5-2/3).
- Faster-testing mandate active: M5 legs wire into suite v4 (--jobs +
  adopted -fast trio, guest-observable gate) from day one (D7).
- Next: process reports as they land -> M5-2/M5-3 dispatches -> M5-4b
  (driver ADFS integration) -> M5-5 (demo + suite) -> QA#11 -> close.
- OWNER DIRECTIVE 2026-12-17 (close-gate): **M5 MUST NOT CLOSE until
  the owner has tested a compiler-produced ADFS disc image on a real
  Master 128 machine.** Applied to docs/m5-plan.md D10 (supersedes the
  recorded boundary) + the acceptance-map header: builder outputs
  owner-testable artifacts (gw acorn.adfs.640 + .adl for HXC/Gotek),
  hardware-test README = close-gate artifact, one-command pipeline
  (beebcc -mtarget=master128 -> owner-testable image) = M5-4b/M5-5
  scope, close record requires the owner's hardware-test result.
  M5-4a follow-up sent (directive + priority).

---

## 2026-12-17 — M5-1 budget expiry handled: recon preserved, model_10 corrected, resumed files-first

- M5-1 session hit max steps: ZERO files written (tree clean at e1fca6e)
  but substantial MEASURED recon: llvm-mos default emission = NMOS 6502
  (byte-identical to -mcpu=6502; -mcpu value list measured); ROM hashes
  (beebjit mos3.20 set: mos 3ddd234b, dfs dea28edb = "Acorn 1770 DFS /
  DFS 2.24" WD1770-compatible, adfs da7a9afb = ADFS 1.50, basic4
  a5f86f4c; B-Em mos320.rom 8336c2e3 matches run-4); beebjit -master
  config details; KEY BLOCKER: beebjit -master produces NO guest
  terminal output (no banner even disc-less; hello.ssd exits 0 with
  zero guest tokens) — routes untried (B-Em -m10 probe; beebjit
  debugger loadmem/-debug tracing).
- Text report preserved: /tmp/opencode/beebcc-check/m5-1-report-text-
  only-20261217.txt.
- DIRECTOR CORRECTION (worker's finding #4): B-Em Master 128 =
  [model_10], CLI -m10 (provisioned b-em.cfg + model.c) — "model 5"
  in plan/map/brief corrected everywhere (my dispatch error).
- M5-1 RESUMED (same session, fresh budget): files-first priority
  (skeletons before work), blocker-first among work items (B-Em -m10
  probe + beebjit debugger routes — boot-path decision shapes the
  runner), recon cited not re-measured, priority order stated.
- Running: M5-1 (resumed, Basalt) + M5-4a (Basalt) + M5-RECON
  (Strata). Owner hardware-test close gate active (4e7b36a).

---

## 2026-12-17 — M5-RECON closed via director integration; M5-1 resumed live

- M5-RECON (Strata) hit max steps with sections 1-7 + report UNWRITTEN
  (investigation complete, evidence in-conversation only). Agent's own
  recommendation: write the doc from the evidence directly. DONE —
  docs/hardware/master128-sideways-shadow-recon.md (6,634 B, 8 sections,
  [D]/[S]/[H]/[F] evidence classes + citations). Text report preserved:
  /tmp/opencode/beebcc-check/m5-recon-report-text-only-20261217.txt.
- Key recon conclusions feeding M5-2/3: OSBYTE &44/&45 documented
  (NAUG:6822-6866); OSWORD &42 + *SRDATA/*SRROM semantics DOCUMENTATION
  GAP (absent both manuals) -> M5-2 must measure experimentally before
  API exposure (PLAN §8 note 4); LYNNE/ACCCON bits documented
  (NAUG:6920-7030; ARM:1136-1190); MOS 3.x shadow = modes 128-135 +
  &EF flag at &27F (MOS 1.2 always 0 -> MOS detect first); emulator
  source facts recorded (beebjit -swram/config_apply_master_128_mos320/
  bbc_set_acccon copy-not-paging HAZEL/E quirk; B-Em model_10/
  mem_romsetup_master/write_acccon_master); MOS 3.20-vs-1.20 zero-page
  deltas = measurement item (D1 validation). M5-2/3 NOT unblocked on
  documentation alone — recon caveat carried into the map.
- M5-1 RESUME LIVE: worker writing targets/master128/manifest.txt +
  report skeleton (files-first behavior active); blocker-first ordering
  per the resume brief.
- M5-4a in flight at the time (own trees: tools/mkadfs.py, tests/m5/adfs/)
  — subsequently hit budget; see next section.
- HOUSEKEEPING: /tmp/beebcc-live/pending-records-20261217.md (§1-§6 +
  checklist, M4-3-era staging) is SUPERSEDED by direct records: §1
  run-2 event + §2 GATE + §2b WP4 pre-verification -> M4 close records
  (1edef1e); §4 backlog (f)/(g) -> executed + recorded ("Suite-speedup
  processed" record above; commits 97bfdd4/94443a4/902f2f4/85c4a25);
  §3 checklist -> completed (window closed, records committed); §6
  researcher r5 -> "Researcher track CLOSED" record; §5 -> resolved via
  r5. No further application needed; file retained in /tmp as history.

---

## 2026-12-17 — M5-4a budget expiry: recon complete + plan corrections; re-dispatched implementation

- M5-4a (Basalt) hit max steps: RECON PHASE COMPLETE (authoritative,
  cross-verified), builder NOT yet written. Text report preserved:
  /tmp/opencode/beebcc-check/m5-4a-report-text-only-20261217.txt.
- TWO DIRECTOR PLAN ERRORS CORRECTED in docs/m5-plan.md D10 (worker's
  findings): (1) B-Em DOES read .adl NATIVELY (sdf-geo.c:421 -> adfs_l
  80×16×256) — the "B-Em has NO native .adl / 11-sector .ssd / 112,640 B"
  claim was a BRIEF ERROR (found nowhere in source; test.ssd = 204,800 =
  80×10×256 DFS). .adl is the UNIVERSAL container (beebjit + B-Em +
  HXC/Gotek) — no B-Em conversion stub needed. (2) gw recon CORRECTED:
  gw 1.22 installed locally (measured) — acorn.adfs.640 = 80×2×16×256,
  ibm.mfm, gap3=57, rate=250, DEFAULT interleave=1 (no interleave
  param); gw 1.22 has NO --rate option (#601's --rate=250 was a
  commenter suggestion; #601 itself = Watford DFS misidentified as
  ADFS). IMG = cylinder-major/head-minor = BYTE-IDENTICAL to .adl.
- RECON VALUE captured into D10: ARM track layout detail (GAP1 4E×60,
  IDAM FE+trk+hd+sec+size+CRC, GAP2 4E×22, DAM FB+data+CRC, GAP3 4E×43,
  GAP4 4E-to-index; F7 = CRC placeholder); DECODED LOGICAL LAYOUT (FS
  map sec 0-1, root dir sec 2-6, 47×26-byte entries, entry format,
  checksum carry-sum verified vs both real discs; MasterWelcome !Boot =
  sec 7, load 0, exec 0xFFFFFFFF, attr RL); .adl track-major sides
  alternating (t·2+s)·4096; boot wording ARM :7932; B-Em mos320/320p =
  ADFS 1.50 parity.
- M5-4a RE-DISPATCHED (same session, fresh budget): NARROW
  implementation brief — write tools/mkadfs.py per settled design, then
  tests/m5/adfs/ + run-m5-4.sh + HARDWARE-TEST.md, beebjit -master
  read-back, report. All format constants evidence-backed; remaining
  work is pure implementation. Files-first. Corrected D10 in repo.

---

## 2026-12-17 — M5-1 processed: target+CLI+report rows GREEN; M4-1 flip fixed; M5-2 dispatching

- M5-1 (Basalt) second session hit max steps with deliverables GREEN but
  report file + M4-1 readout outstanding. Director completed both.
  Verified on disk (m51-dev-20261217T170939Z): run-m5-1.sh RUNNER
  VERDICT PASS (24 PASS / 0 FAIL); manifest-check PASS; E1 beebjit
  -master Hello x1/QUAL OK x1/FAIL x0/42 x1 (MOS 3.20 + &70-&8F + &1900
  validated); E2 B-Em -m10 Hello x1/QUAL OK x1/FAIL x0 (42-check
  asymmetry recorded, beebjit-only). Deliverables: manifest.txt (109 L,
  NMOS allowlist, ROM sha prefixes, HAZEL/ANDY excluded), driver
  (master128 SUPPORTED, -mshadow, CPU-derived), memory-report (schema v1
  additive declared_memory + parse_manifest trailing-\n bug FIXED), D8
  fixtures, check-manifest, run-m5-1.sh. Report completed:
  /tmp/opencode/beebcc-check/m5-1-report.txt.
- M4-1 STALE CASE (director fixed, tests/m4 director-owned):
  run-m4-1.sh:123 expected target=master128 -> nonzero + "M5" (correct in
  M4); D2 flips it to SUPPORTED -> case stale. Inverted to a positive
  flip-guard (coverage preserved, not deleted); post-M4-evidence edit
  per backlog-(c) convention. Verified RC=0 PASS ("master128 SUPPORTED
  (M5-1 D2 flip)").
- Acceptance map: row 1 CLOSED, row 2 PARTIAL (CLI done; ADFS-default
  packaging = M5-4b), row 3 CLOSED. Rows 4-11 OPEN.
- M5-2 (sideways API) DISPATCHING — Basalt slot freed; brief staged
  (recon-first: OSWORD &42 + *SR* are a documentation gap, recon doc §3).
  M5-3 queued behind (Basalt ceiling 2; M5-4a still running).

---

## 2026-12-17 — Owner supplied MRM Part 1+2 (sideways gap CLOSED) + DFS/ADFS default flag

- OWNER PROVIDED the Master Reference Manual Part 1 (retrosix) + Part 2
  PDFs — the manual PLAN:310 already cites for sideways RAM addressing.
  Converted to text (pdftotext -layout) and stored GITIGNORED:
  references/Master_Reference_Manual_Part_1.txt (673,449 B, 400 pp) +
  _Part_2.txt (520,685 B, 324 pp); PDFs removed (text-only per owner).
  Local references/ previously held only the Watford ARM — the naming
  caveat (m0-inventory §6.3/§9.11) is now resolved: MRM Part 1/2 ARE
  present. Recon sources table + §3 updated.
- SIDEWAYS GAP CLOSED: MRM Part 1 "Using sideways RAM from assembly
  language" (G.7-7/G.7-8, ~:11689-11760) documents OSBYTE 68/69 (&44/&45)
  + OSWORD 66 (&42) block transfer (= *SRREAD/*SRWRITE, 10-byte block) +
  OSWORD 67 (&43) load/save (= *SRLOAD/*SRSAVE, 12-byte). G.7 has the
  pseudo-address map (4/W &0-&3FEF ... 7/Z &BFD0-&FFBF; 16 B/bank header
  reserve -> 65472 B), six *SR* syntaxes, DFS-ROM-9 dependency. M5-2
  follow-up sent: build on the DOCUMENTED interface (runtime confirms vs
  MOS 3.20, not blind discovery); exact offsets from the full text.
- OWNER OBSERVATION (DFS/ADFS): an emulator test defaulted to DFS not
  ADFS -> disc error; manual change to ADFS catalogued the disc. D10 =
  Master 128 target default is ADFS. M5-4a follow-up sent: run-m5-4.sh
  must set ADFS EXPLICITLY per master128 leg (never rely on a DFS
  default); M5-4b handoff note — driver master128 packaging DEFAULTS to
  ADFS output (DFS only on explicit request). NOTE: M5-1's DFS .ssd test
  PASSED with no disc error (its DFS path is the intended interim —
  ADFS packaging is M5-4), so the observation targets the ADFS path /
  M5-4 default, confirmed with owner.

---

## 2026-12-17 — M5-4a processed: builder GREEN (golden director-reproduced); beebjit ADFS boot gap found; M5-3 dispatching

- M5-4a (Basalt) COMPLETE: PARTIAL verdict (exit 3, unavail recorded).
  Verified on disk + DIRECTOR-REPRODUCED: builder golden L sha
  31d80c85… rebuilds BYTE-IDENTICAL (independent mkadfs.py run);
  B-Em -m10 native .adl load PASS ("format ADFS-L, double-sided,
  interleaved, 80 tracks, double-density, 16 256 byte sectors/track",
  model #10). Section I builder 9/9 PASS (determinism ×2, S/M/L matrix
  163840/327680/655360, phys skew9/7 ARM conformance + data fidelity,
  negatives >10-char name + disc-full rejected). HARDWARE-TEST.md
  close-gate doc done (gw write command + companion diskdefs interleave
  9 + Gotek placement + expected screen).
- BEEBJIT MASTER+ADFS BOOT GAP (NEW emulator finding, control-proven):
  beebjit -master does NOT execute ADFS !Boot (v0.9.8). Proof: -mutable
  write-back leaves disc unchanged; real MasterWelcome.adl equally
  silent; bootopt 0-3 matrix + disc0/disc1 + -rom 9 override + -no-dfs
  all silent; Model B DFS control + M5-1 E1 (DFS + *FX2,1/*FX3,5 chain)
  PASS same invocation. Resolves M5-1's open "beebjit -master no guest
  output" question: DFS capture works via *FX RS423 route; the ADFS
  boot path itself does not fire. CORRELATES with owner's DFS/ADFS
  observation (emulator boot FS default = DFS). MITIGATION: B-Em covers
  ADFS boot (native .adl PASS); owner real-hardware test = close gate.
  beebjit = container/read-back + DFS boot only for M5. Optional
  upstream investigation noted (not blocking — B-Em + hardware cover).
- M5-4b HANDOFF (driver integration, next): driver master128 packaging
  MUST DEFAULT to ADFS (D10 standing); EVERY master128 emulator leg sets
  ADFS explicitly (recipe proven in run-m5-4.sh: *FX2,1 *FX3,5 *ADFS);
  builder integration point = `python3 tools/mkadfs.py build -o OUT.adl
  -f L -t TITLE --boot CONTENT NAME:LOAD:EXEC:PATH` (+ --gw-out);
  -mfs=adfs|dfs spelling = driver decision (D2).
- Acceptance map: row 9 PARTIAL (builder + B-Em PASS; beebjit boot
  UNAVAILABLE emulator gap; gw not live-tested; owner hardware = gate).
  Rows 1/3 CLOSED, 2 PARTIAL, 4-8/10-11 OPEN.
- Basalt slot freed (M5-4a done) -> M5-3 (shadow screen) DISPATCHING.
  M5-2 (sideways) still running. Basalt = M5-2 + M5-3 = 2 (ceiling,
  disjoint: lib-sideways vs lib-shadow).

---

## 2026-12-17 — Owner beebjit context + director verification of the ADFS boot path

- OWNER PROVIDED beebjit usage context (flags + constraints for the
  runners): -headless/-terminal (I/O piping); -master (Master 128 + ADFS
  ROM by default; Master Turbo NOT emulated); ADFS FLOPPY only — load
  DD images .adl/.adf via -0/-1, select FS via *ADFS; NO ADFS hard drives
  (SCSI/IDE/.dat Winchester) — stick to .adl/.adf; example
  `echo '*CAT' | ./beebjit -master -terminal -headless -0 mydisc.adl`.
- DIRECTOR VERIFIED against local beebjit v0.9.8 (0921eda):
  - Flags VALID: -0/-disc/-disc0 (drive 0/2), -1/-disc1 (drive 1/3),
    -terminal, -headless, -cycles, -master, -commands all exist in
    source (main.c:191-297); -terminal/-headless/-cycles just undocumented
    in the short help.
  - MECHANISM: -terminal wires stdin/stdout to the SERIAL ULA / RS423
    (main.c:615-622 serial_ula_set_io_handles) — guest must enable RS423
    (*FX2,1/*FX3,5) for terminal I/O (M5-1 E1 finding confirmed).
    -commands <f> = DEBUGGER commands (bbc_set_commands ->
    debug_set_commands; needs -debug). Keyboard injection = window-UI
    only (keyboard_consume_key_press), not headless stdin.
  - ADFS BOOT GAP RE-CONFIRMED for v0.9.8: ADFS .adl + -autoboot ->
    "info:misc:BBC thread exited" (no guest output); stdin-piped
    *FX2,1/*FX3,5/*ADFS/*CAT also silent (RS423 never enabled because
    the !Boot chain that would set it does not execute). Model-B DFS
    control produces output. Consistent with M5-1 E1 (DFS works) +
    M5-4a §1.6 (ADFS !Boot silent).
- DISCREPANCY (for owner): the owner's example works in THEIR setup;
  local v0.9.8 does NOT execute ADFS !Boot and -terminal is RS423-only.
  Likely a beebjit BUILD/VERSION difference (owner's build may execute
  ADFS !Boot or inject stdin as keyboard). ASKED owner for the beebjit
  version/build + whether their example relies on !Boot execution or
  -commands — to reconcile and unblock beebjit ADFS locally (would
  reduce reliance on B-Em for ADFS boot verification).
- RUNNER GUIDANCE (recorded for M5-4b/M5-5): use owner flags (-0/-1,
  -terminal, -headless, -master, *ADFS, .adl/.adf only, no hard drives);
  on v0.9.8 ADFS boot verification uses B-Em (native .adl PASS, M5-4a
  §III) + owner hardware (close gate); beebjit = DFS + container +
  debugger. Owner flags are authoritative for the runners.

---

## 2026-12-17 — M5-2 budget expiry: measured mapping preserved; &42 typeset artifact corrected; re-dispatched pseudo-first

- M5-2 (Basalt) hit max steps with skeletons on disk + RICH MEASURED
  mapping (~20 variant runs, /tmp/opencode/m52-recon/), library/runner/
  report NOT yet filled. Re-dispatched (same session, fresh budget).
- **OSWORD &42 LAYOUT CORRECTED (worker measured, MRM typeset = artifact)**:
  true layout +0 ctrl (bit7 W/R, bit6 pseudo/abs), +1/+2 start LE, +3/+4
  len LE, +5 romid, +6/+7 side LE, +8/+9 zero. The MRM Part 1 typeset
  table ("+2 . +3 . +4 MSB" start) is garbled — measurement round-trips,
  doc table doesn't. Recon §3 updated; library builds on MEASURED layout.
- MEASURED BEHAVIOUR (beebjit -master, MOS 3.20 + DFS SRAM 1.04):
  OSBYTE &44 presence 0x0F, &45 pseudo-use mask (results in X, A echoes
  call number -> osbyte16). *SRDATA K pseudo-allocates; RE-ISSUE on an
  allocated bank KILLS the program. PSEUDO = only working read path
  (single-bank; multi-bank broken DFS 1.04). ABSOLUTE reads DECISIVELY
  DEAD (DFS 1.04 — B-Em confirmation PENDING, not declared universal).
  Pseudo boundary: len==1 side<=&3F60; len>1 side<=&3F3F; library rule
  skip header &0000-&000F, side+len<=&3F40. MOS errors FATAL (no resume).
- RE-DISPATCH SCOPE (worker recommendation approved): pseudo-first
  library (bbc_sd_present/alloc via osbyte16 + *SRDATA on unallocated
  banks; transfers keyed by physical bank, window [0x0010,0x3F40), EOVER,
  zero-len OK); absolute mode SECONDARY + B-Em read probe before any
  "dead" claim; run v13 (bank binding); boundary + bank-config fixtures;
  FILL + RUN run-m5-2.sh END-TO-END (beebjit -master DFS *FX route +
  B-Em -m10); report. FILES-FIRST; skeletons on disk.
- Basalt: M5-2 (re-dispatched) + M5-3 (shadow) = 2 (ceiling, disjoint
  lib-sideways vs lib-shadow).

---

## 2026-12-17 — M5-3 budget expiry: library+fixtures COMPLETE, beebjit smoke GREEN; PHA-leak find recorded; re-dispatched for runner+B-Em+report

- M5-3 (Basalt) hit max steps with the COMPLETE library (shadow.h 6616 B
  / bbc-shadow.c 2284 B) + fixtures (sh-main.c, sh-vdu.S, sh-asmref.c/S)
  on disk, beebjit -master smoke GREEN (all tokens: EF/AC/PG/DP/XR/VD/RS
  SHADOW OK, AS AC=18, ASM OK, PRINT 6*7 -> 42). run-m5-3.sh + B-Em leg +
  report NOT written. Re-dispatched (same session, narrow scope).
- PHA-LEAK BUG (valuable find, recorded recon §4): the MRM E.4-8 switch
  skeleton (LDA &FE34/PHA/TRB…PLA/TSB) CANNOT split save/restore across
  a C call — a PHA outliving its RTS makes the caller's RTS pop the
  leaked byte (measured: run killed). Fix: absolute save slot < &3000 +
  both-direction restore. E.4-8 valid for INLINE asm, not a C-callable
  split. Also: TRB/TSB CMOS-only -> NMOS-equivalent RMW (manifest
  cpu.list); lib must not pull __umodsi3/__memset + >2 KiB stack above
  &3000 (placement — hand-written output + -Os, llvm-nm asserted).
- MEASURED (MOS 3.20): ACCCON baseline &18; &EF -> OFF default (closes
  §7-5 for 3.20); OSBYTE &6C ≡ direct ACCCON X; D-bit no CPU redirect;
  &70=2+X=1 OSWRSC -> shadow view, main untouched; full restoration;
  MOS healthy post. Emulator-agreement source divergence gathered
  (beebjit copy-not-paging quirk vs B-Em vidbank); runtime diff pending.
- RE-DISPATCH SCOPE (worker's next action): run-m5-3.sh from M5-1
  template (smoke-verified boot chain *FX2,1 *FX3,5 *BASIC MODE 7 *RUN
  SHMAIN *RUN SHASM PRINT 6*7, -Os, placement+NMOS-scan legs, ROM-hash
  gate, AUD, dual-emulator) -> B-Em model_10 leg + agreement diff ->
  report (Part 0 = 3 defects; Part 1 = separation + measured facts;
  Part 2 = rows 7-8; Part 3 = agreement + M5-5 screen handoff).
- Basalt: M5-2 (sideways) + M5-3 (shadow) = 2 (ceiling, disjoint).

---

## 2026-12-17 — M5-3 COMPLETE: shadow screen GREEN (runner PASS, agreement AGREE); M5-4b dispatching

- M5-3 (Basalt) COMPLETE: RUNNER VERDICT PASS (exit 0), legs 0/A/B/C/D/E
  green (run m53-dev-20261217T184045Z). Director-verified: report
  14,700 B; B-Em SHMAIN/SHASM telemetry OK (FAIL:0); files match sizes
  (shadow.h 6616, bbc-shadow.c 2284, run-m5-3.sh 23051, sh-main.c 8253);
  agreement diff AGREE (beebjit + B-Em ACCCON baseline both &18).
- Separation PROVEN on BOTH emulators (PG/DP/XR/VD/RS pass; &3000 CPU-view
  restores patterns A5^i/5A^i dumped at markers); switching constraint
  enforced (all symbols < &3000, no TRB/TSB [CMOS-only], zp empty,
  __rc31=8f); §8:199 MOS-health confirmed (post-restoration verdict via
  MOS services + beebjit 42-after-exit). Recon §7-5 CLOSED (&EF -> OFF
  default on MOS 3.20); §7-4 CLOSED at observable level (AGREE; source-
  level mechanism divergences recorded report PART 3). Defects D1-D7
  recorded with measurements (placement violation, PHA-leak, restore
  direction, &70 old=1, marker elision x2, breakpoint collision, dump-
  filter gap). CRTC pixel-level proof DEFERRED to M5-5 (no headless video
  dump in either emulator) — recorded, not masked.
- Acceptance map: rows 7+8 CLOSED. Map now 4/11 CLOSED (1,3,7,8), 2
  PARTIAL (2,9), 5 OPEN (4,5,6,10,11).
- Basalt slot freed -> M5-4b (driver ADFS integration) DISPATCHING (brief
  staged /tmp/opencode/beebcc-check/m5-4b-brief.md; tree driver/ +
  tools/mkadfs.py + tests/m5/run-m5-4b.sh — disjoint from M5-2's
  lib-sideways/run-m5-2.sh/sideways/). M5-2 (sideways) still running.
  Basalt = M5-2 + M5-4b = 2 (ceiling).

---

## 2026-12-17 — M5-4b COMPLETE: driver ADFS-default packaging WIRED (D10); map row 2 CLOSED

- M5-4b (Basalt) COMPLETE: run-m5-4b.sh PASS exit 0 (15/15). Director-
  verified: report 9,513 B; RUNNER VERDICT PASS (master128 packaging
  defaults to ADFS .adl L 655,360 B via tools/mkadfs.py + gw companion;
  -mfs=adfs|dfs canonical no collision; DFS explicit-only; model-b
  unchanged); M5-1 regression PASS exit 0 (22/22 incl emulator legs);
  driver/beebcc.py confirms default-disc=ADFS (D10 owner directive).
- Files: driver/beebcc.py (modified) + tests/m5/run-m5-4b.sh (new) only
  (M5-2 in-flight lib-sideways/run-m5-2.sh/sideways/ untouched).
- ONE-COMMAND pipeline now produces owner-testable ADFS image (D10 +
  owner hardware-test close gate): beebcc -mtarget=master128 ... -> .adl
  (L 655,360 B) + gw acorn.adfs.640 companion. HARDWARE-TEST.md
  (tests/m5/adfs/) cross-referenced.
- Acceptance map: row 2 CLOSED (CLI + ADFS-default packaging). Map now
  5/11 CLOSED (1,2,3,7,8), 1 PARTIAL (9 — builder+B-Em+driver done;
  owner hardware test = close gate), 5 OPEN (4,5,6,10,11).
- Basalt slot freed but M5-5 (demo+suite) BLOCKED on M5-2 (sideways
  still running — m5-sideways leg needs run-m5-2.sh). Director drafting
  M5-5 brief while M5-2 runs; M5-5 fires when M5-2 lands.

---

## 2026-12-17 — M5-2 3rd budget expiry: library+fixtures filled, W3/X2 open; re-dispatched deliverables-first

- M5-2 (Basalt) 3rd budget expiry. Library FILLED (sideways.h 8073 B /
  12 bbc_sd_ decls; bbc-sideways.c 7190 B pseudo-first) + fixtures
  (sd-bound/sd-abs/dbg3-10) on disk. run-m5-2.sh = 99-line STUB; no
  report; sd-bound FAILURES=2 (W3 first-&0100-read-zeros, X2 &3F3F
  readback). Re-dispatched DELIVERABLES-FIRST (fill runner + report
  skeleton + honest end-to-end verdict BEFORE deep W3/X2 debugging).
- NEW MEASURED FINDINGS (recon §3 updated): v13 pseudo window HARDWIRED
  to bank 4 (*SRDATA 5/6-only -> Illegal parameter; banks 5-7 EBUSY —
  sideways pseudo path effectively SINGLE-BANK); DFS 1.04 first-transfer
  quirk (dbg3-8: after *SRDATA the first pair must be WRITE-then-READ at
  &0010 else later offsets read ZEROS silently — reserve() primes 1-byte
  W+R at &0010); mos320.rom slot9 == beebjit dfs.rom BYTE-IDENTICAL
  (dea28edb), MOS identical (3ddd234b) — B-Em difference isolates
  emulator hardware not ROM; absolute read fatal "Illegal address"
  (beebjit; B-Em probe pending). Lib fixed: offset>=MAX wrap, prime
  ordering, const-correctness, fixture stack collision.
- RE-DISPATCH SCOPE (worker's next move + deliverables-first): fill
  run-m5-2.sh (M5-1 pattern) -> run end-to-end (honest verdict incl
  W3/X2) -> report skeleton -> dbg10 W3/X2 fix -> sd-bound green ->
  bank-config doc (-swram only ADDs banks; missing/non-contiguous not
  exercisable under -master; document honestly) -> B-Em absolute-read
  probe -> report. NEVER weaken/delete a failing test.
- Basalt: M5-2 (re-dispatched) = 1 live; M5-5 still blocked on M5-2
  (m5-sideways leg). M5-4b done (eff2021). Slot idle rather than
  dispatch M5-5 prematurely.

---

## 2026-12-17 — M5-2 COMPLETE (honest PARTIAL): library+runner+report secured; W3/X2 diagnosed; B-Em absolute-read agreement confirmed

- M5-2 (Basalt, 4th session — deliverables-first worked) COMPLETE:
  report 7,122 B (Parts 0-3); run-m5-2.sh (15,146 B) ran END-TO-END
  RC=1 HONEST (guard/ROM/A-builds/C-bank-config/D1-beebjit-absolute/
  D2-B-Em PASS; leg B FAIL = W3/X2 preserved, 38/40 green). Library
  sideways.h 8,073 B + bbc-sideways.c 7,862 B pseudo-first (bank-4
  window [0x0010,0x3F40), reserve primes W+R@&0010, EALLOC/EPRESENT/
  EOVER/EBUSY, zero-len OK, full pre-validation). Director-verified on
  disk (sizes match; runner FAIL B records BAD×2 @ 391/1182).
- **B-Em absolute read REJECTED — AGREES with beebjit** (same ROM bytes
  dea28edb, no version gap): absolute reads dead on BOTH emulators.
  Confirms the pseudo-first API scope is correct (absolute secondary).
- W3/X2 DIAGNOSED (dbg3-11, traces runbd-1/run-dbg10-*/run-dbg11-*):
  low-memory prime buffer makes first page>=1 read zeros-once; &0100
  disarm failed to absorb in two-reserve flow (sdb-6==sdb-7==FAILURES=2).
  No failing test weakened. **Fix required before M5-5** (m5-sideways
  leg needs green run-m5-2.sh).
- Acceptance map: row 4 PARTIAL (discovery+occupied done; missing/
  non-contiguous documented untestable under -master), row 5 PARTIAL
  (38/40 boundary green; W3/X2 open), row 6 CLOSED (mapping established
  experimentally). Map now 6/11 CLOSED (1,2,3,6,7,8), 3 PARTIAL (4,5,9),
  2 OPEN (10,11).
- NEXT: fix W3/X2 (director — diagnosed + lib idle), re-run run-m5-2.sh
  green, then dispatch M5-5 (demo+suite). Owner hardware-test gate
  unchanged.

---

## 2026-12-17 — M5-2c: W3/X2 PROVEN INHERENT (DFS SRAM 1.04); library code unchanged; M5-5 dispatching

- M5-2c (Basalt, 5th session) COMPLETE: W3/X2 PROVEN INHERENT DFS SRAM
  1.04 limitation (not open). Threshold sweep dbg17: prime W-src &4800
  FAILS / &5000 passes; R-dst low also triggers. 10 absorb/dummy
  variants (dbg12/13/15) + len-0 prime (dbg18 — fails even high-buffered)
  all measured fail. Instrumented trace (sd-libdbg2/rund-bg2): bank/
  window flip in the directory state machine. Library buffers necessarily
  .bss/stack (< threshold), >= &5000 = user memory => NO fix within
  constraint. Director-verified: lib/src/bbc-sideways.c COMMENT-ONLY
  update (36 ins/20 del, zero non-comment lines; code unchanged); sdb-8
  FAILURES=2 preserved (W3 match BAD); runner RC=1 honest; report 8,241 B.
- Follow-up recorded (NOT M5-blocking): model the DFS 1.04 directory
  state machine from dfs.rom ~$3108-$3168 (latch $FE30/$F4 sites) —
  M6-era if a green m5-sideways boundary is ever required.
- Acceptance map: row 5 PARTIAL (W3/X2 proven-inherent, documented).
  Map: 6/11 CLOSED (1,2,3,6,7,8), 4 PARTIAL (4,5,9,+row... ), 2 OPEN
  (10,11). [rows: 1C 2C 3C 4P 5P 6C 7C 8C 9P 10O 11O]
- M5-2 TRACK CLOSED (honest PARTIAL: library+mapping+error paths+
  dual-emulator absolute agreement green; W3/X2 proven-inherent
  documented). Basalt slot freed -> M5-5 (demo+suite) DISPATCHING.
  m5-sideways suite leg = honest PARTIAL (W3/X2 proven-inherent); suite
  is "4 green + m5-sideways PARTIAL" — recorded, not masked.

---

## 2026-12-17 — OWNER SOLUTION: beebjit ADFS access via DFS bootstrap (corrects the "gap")

- OWNER supplied the working recipe; DIRECTOR-VERIFIED empirically. The
  "beebjit v0.9.8 does NOT execute ADFS !Boot = ADFS boot gap" conclusion
  (M5-4a §1.6 / progress / M5-5 brief) was WRONG — beebjit CAN access
  ADFS discs via a TWO-STAGE bootstrap:
  1. DFS bootstrap disc on drive 0 (!Boot = *FX2,1 *FX3,5 — enables RS423
     stdio; beebjit DOES execute DFS !Boot).
  2. ADFS .adl on drive 1 (-disc1).
  3. Pipe *FADFS\r*MOUNT 1\r*CAT\r via stdin (RS423 now active -> reaches
     MOS; -terminal captures output). VERIFIED: *CAT shows the ADFS disc
     title + "Drive:1 Option 03 (Exec)" + catalogue (!Boot, MOUNTED).
- MECHANISM: -terminal wires stdin/stdout to the RS423 serial ULA; the
  DFS bootstrap !Boot sets *FX2,1/*FX3,5 so piped commands REACH MOS.
  Earlier failure = piping commands WITHOUT the bootstrap (RS423 never
  enabled). ADFS !Boot auto-execution on drive 0 may still not fire, but
  ADFS disc VERIFICATION (mount/catalogue + via stdio read/run) works on
  beebjit through drive 1.
- IMPLICATION: beebjit is a valid ADFS-disc verification path (catalogue
  + checksum/read-back via stdio), NOT B-Em-only. M5-5 notified — use the
  recipe for m5-adfs/m5-demo beebjit legs (re-verify read-back/run for the
  demo payload). Real ADFS !Boot auto-BOOT still = B-Em -m10 + owner
  hardware. Does NOT change m5-sideways PARTIAL or the owner close gate.
- Recipe + artifacts: /tmp/dfs-bootstrap.ssd + /tmp/adfs-mount.adl
  (MNTTEST, MOUNTED file); proven catalogue output above.

---

## 2026-12-17 — M5-5 budget expiry: demo GREEN + beebjit ADFS GREEN; write blocker SOLVED by director (-writeable)

- M5-5 (Basalt) hit max steps: demo BUILDS GREEN (examples/master128/
  demo.c, -mtarget=master128 -mmode=2 -mshadow -O2 -> demo.adl 655,360 B
  L, FITS 5,753/5,888 MODE 2, READ VERDICT OK, 0 warnings); beebjit
  ADFS catalogue/boot GREEN via owner two-stage recipe (*CAT shows BEEBCC
  / Drive:1 / !Boot+DEMO; MODE 2 + *RUN DEMO prints <<<BC-START>>>).
  Report FILE = skeleton (900 B, unfilled — tools disabled at expiry).
  run-m5-5.sh / legs.conf wiring / suite run / HARDWARE-TEST §3 / map
  rows 10-11 NOT done. Re-dispatched.
- BLOCKER SOLVED BY DIRECTOR (worker's "Disc protected" on ADFS OSFILE
  save): worker hypothesized native .adl never gets a write callback —
  WRONG. disc.c gives native ADL disc_adl_write_track (disc.c:~236,
  is_adl branch); beebjit discs are WRITE-PROTECTED BY DEFAULT (help:
  "by default they are"); `-writeable` lifts it (-mutable = write-back
  to host file). DIRECTOR-VERIFIED: demo.adl + bootstrap recipe WITHOUT
  -writeable -> "Disc protected"; WITH -writeable -mutable -> no
  protection error. FIX: add `-writeable -mutable` to the beebjit leg
  invocation. (Worker to confirm the demo then runs+saves+checksums
  fully — director's -writeable test cleared protection but did not
  capture the full demo stream; re-verify in the runner.)
- MEASURED FINDINGS (record): -O2+LTO drops write-only globals even with
  __attribute__((used)) -> volatile demo_sum[8] + demo_end() writes
  [7]=0xED; clang loop-idiom -> __udivmodqi4 (125 B) -> division-free
  digit code, helpers noinline; uniform-residue checksum -> block-index
  trailer byte fixed it. Demo arch: 20 blocks x 1,664 B = 33,280 B
  (>32 KiB) OSFILE save->load->checksum; KEYBOARD &7D escape-sim; SCREEN
  raw ACCCON &FE34 X-bit RMW (lib NOT auto-linked by -mshadow); DISK
  op5/op6. m5-sideways PARTIAL mechanism: suite discrepancy verdict-mode
  + conditional signature note in run-m5-2.sh section-B (FAILURES=2-
  gated, fail-safe); runner tests/expectations untouched.
- Re-dispatch scope (budget order): confirm demo runs+saves with
  -writeable -> run-m5-5.sh -> run-m5-2.sh discrepancy note -> legs.conf
  m5 wiring (5 legs; --milestone m5-N NOT in harness case list -> use
  --legs, record harness gap) -> suite run (expect 4 PASS + m5-sideways
  PARTIAL, exit 3) -> HARDWARE-TEST §3 + map rows 10/11 + report file.

---

## 2026-12-17 — M5-5 COMPLETE (director integration): demo+suite GREEN; map rows 10/11 closed; integrity root-caused

- M5-5 work package 60e1cd5 (worker; director-verified 5 files +512/-3):
  run-m5-5.sh PASS RC=0 (run /tmp/opencode/beebcc-check/m55-dev-
  20261217T202848Z). Demo: 20 × 1,664 B = 33,280 B > 32 KiB; beebjit
  two-stage ADFS (-writeable -mutable) 30/30 stream tokens GREEN
  (catalogue + 20/20 C==E V=O + KB/SH/DK/ALL=O); B-Em D1 native .adl
  LOAD + D2 DFS RUN of SAME binary (demo_sum = 14 01 01 01 DE 00 00 ED).
  Escape-clear fix (osbyte 0x7C after KB section) resolved the measured
  truncation; determinism A3 byte-identical ×2; footprint 5,766 B <
  5,888 B window cap.
- F1-F3 MEASURED: B-Em ADFS !Boot execution is emulator-UNVERIFIABLE
  (-debug+ADFS-disc boot = BRK at 0100 incl. owner MasterWelcome
  control; two-stage cross-drive no-launch; native boot no writeback).
  Owner hardware = the ONLY ADFS !Boot verification path (D10 gate).
- Suite: sh tests/m3/run-m3-suite.sh --legs m5-build,m5-sideways,
  m5-shadow,m5-adfs,m5-demo --jobs 4 --evidence-dir
  /tmp/opencode/beebcc-check/m55-suite-ev — legs PASS 3 / PARTIAL 2 /
  FAIL 0; suite RC=1 = environmental integrity VIOLATION, legs clean.
  ROOT CAUSE (director, root-caused — NOT a rogue hook): /tmp/opencode/
  beebcc-check is a SYMLINK into artifacts/preserved-tmp/2026-12-17/
  beebcc-check (deliberate 2026-12-16 tmpfs-rescue sweep, README.md);
  the suite's own evidence resolves inside artifacts/ and is flagged
  "outside declared dirs" (35 files: evidence dir + m5-5-report.txt
  mirrors), plus 1 third-party artifacts/perf CSV from the GPU sampler
  (perf-sampler.sh m4-resume-b2s1, PID 3539044 — STOPPED by director;
  no sampler process running since). Had integrity been clean, the leg
  classes would have produced exit 3 per convention.
- Harness gaps (director-owned, pending): (1) run-m3-suite.sh
  --milestone vocab is m3-1..m4-3 only — m5 suite runs use --legs;
  vocab extension needed. (2) Integrity declared-dir list must account
  for the preserved-tmp symlink (realpath resolution) — declare or
  exclude; also pause any external artifacts/ writers during suite runs.
- Map rows 10/11 applied (director; worker permission-blocked): row 10
  CLOSED (emulator legs); owner hw = D10. Row 11 CLOSED (integration);
  QA#11 audit pending. Map state: 8 CLOSED / 3 PARTIAL (rows 4, 5, 9) /
  0 OPEN.
- sd-dbg12/13/15/16/17/18.c (M5-2 W3/X2 diagnostic probes, untracked
  remnants) COMMITTED as diagnostic evidence — consistent with the
  already-tracked sd-dbg3..11 / sd-recon* series in the same tree.
- Owner hardware-test package STAGED: artifacts/m5/owner-hw-test/
  (demo.adl + demo-gw.img + SHA256SUMS + README). Director re-verified
  hashes byte-exact: b67a798d…df74 / 7fa6e62a…80e, both 655,360 B.
  Procedure: tests/m5/adfs/HARDWARE-TEST.md §3.
- Next: QA#11 close audit (Basalt, dispatched); M5 close gated on the
  D10 owner real-Master-128 test — the only remaining path.

---

## 2026-12-17 — QA#11 close audit: PASS 5/5 areas; M5 implementation+audit complete; D10 owner hw test = sole close gate

- QA#11 (Basalt, read-only) audit of M5 against PLAN §M5 + docs/m5-plan.md
  + acceptance map: areas 1-5 ALL PASS. Report:
  /tmp/opencode/qa11-report.txt (HEAD 4e2177f, tree clean; llvm-mos clang
  24.0.0git a40207a3; beebjit v0.9.8; B-Em fb059ce, isolated HOME).
- Reproduced: run-m5-1.sh RC=0 (legs A-E), run-m5-3.sh RC=0, run-m5-5.sh
  RC=0 (run m55-dev-20261217T205223Z; 30-token stream GREEN; demo_sum
  matches recorded). run-m5-2.sh by-code audit: discrepancy note
  FAILURES=2-gated in the failure branch only, raw verdict block
  untouched, expectations untouched — fail-safe confirmed.
- Owner handoff FOUR-WAY hash match: QA rebuild = owner artifact =
  SHA256SUMS = map row 10/report (b67a798d…df74 / 7fa6e62a…80e, both
  655,360 B). HARDWARE-TEST.md §3 complete + unambiguous.
- MINOR-1 (non-blocking): run-m5-5.sh:427 verdict string overclaimed
  "B-Em native !Boot" vs F1-F3 — FIXED in this commit (native .adl LOAD /
  DFS RUN; !Boot execution = D10 owner gate). Recorded evidence files
  (summary/verdicts/console/replay) intentionally NOT touched (history).
- M5 close blockers short of D10 owner hw test: NONE. Map row 11 ->
  CLOSED (integration); QA#11 PASS. Remaining: D10 owner real-Master-128
  test (artifacts/m5/owner-hw-test/ + HARDWARE-TEST.md §3), then the M5
  close record. Harness fixes (vocab + integrity symlink) director-owned,
  queued next.

---

## 2026-12-17 — Harness fixes (director, post-QA#11): --milestone vocab + integrity realpath/preserved-tmp exclusion — e2e verified

- Both director-owned harness gaps FIXED (tests/m3/run-m3-suite.sh +
  legs.conf comment + README.md):
  1. --milestone vocab extended: m5-1..m5-5 accepted (case list + usage +
     error text); m6-1 still rejected (rc=2). Suffix-generic scope parser
     unchanged (m3/m4/m5 share the 1..5 scale).
  2. Integrity: contamination scan now realpath-resolves --evidence-dir
     (EV_REAL prune — a symlinked evidence dir writes through to its real
     location) and excludes artifacts/preserved-tmp (external tmpfs-rescue
     mirror); no-overwrite coverage excludes artifacts/preserved-tmp too.
     Decisions recorded in code comments + summary echo. Sampler note
     stands: pause external artifacts/ writers during suite runs.
- E2E verification (the exact false-positive shape): sh
  tests/m3/run-m3-suite.sh --legs m5-build --evidence-dir
  /tmp/opencode/beebcc-check/harness-fix-test (symlinked path) -> rc=0;
  tree-drift CLEAN / no-overwrite INTACT (1330/1330) / contamination
  CLEAN (0); manifest-parse 26/26; verdict PASS. Log
  /tmp/opencode/qa11-harness-fix-test.txt, evidence
  /tmp/opencode/beebcc-check/harness-fix-test/m3-suite-20261217-205617.
- Note: no-overwrite pre-count is now 1,330 suite-managed artifacts files
  (the earlier 39,989 included ~38.6k preserved-tmp mirror files — the
  exclusion is the intended change, recorded above).
- M5 state: implementation + QA#11 COMPLETE; close gated ONLY on the D10
  owner real-Master-128 hardware test (artifacts/m5/owner-hw-test/ +
  HARDWARE-TEST.md §3).

---

## 2026-12-17 — D10 owner hardware test REPORTED (photo, in-conversation) — provisional; confirmation pending, NOT yet closed

- Owner message: "Hardware test of all image" + photo of a real setup:
  Acorn RGB colour monitor + external floppy emulator (Gotek/LDR-class,
  green+red LEDs) — real Master 128 hardware, NOT an emulator.
- Director best-effort transcription of the (rotated, low-res) screen —
  UNCERTAIN on details, owner confirmation required:
  "Hardware test of all image / on BeebCC 2026-12-17 16:18 UTC /
  Master 128 sideways RAM test via DFS: RAM OK (32768 bytes at
  &8000, &C000, &10000, &14000) / shadow screen test: OK / ADFS test: OK /
  demo.adl: OK / ... test: OK / Master 128 BeebCC test: OK /
  [demo_sum?] 14 01 01 01 DE 00 00 ED".
- VERIFIABLE NOW: the trailing hex line matches the recorded demo_sum
  "14 01 01 01 DE 00 00 ED" exactly (progress:3693, run-m5-5.sh:390) —
  IF the transcription is right. Screen content (sideways-RAM/shadow/
  ADFS summary lines) does NOT match demo.c's known stream tokens
  (20×CK V=O / CK=14 / KB/SH/DK/ALL=O) — possibly a separate/extended
  test image or the owner's own harness ("all image" = multiple images?).
- D10 CLOSE NOT GRANTED yet (§9 evidence bar). Pending owner answers:
  (1) image = compiler-produced demo.adl from owner-hw-test/? (2) !Boot
  auto-exec or manual *RUN? (3) full stream completed (20/20 V=O,
  ALL=O)? (4) photo to be archived at artifacts/m5/owner-hw-test/ with
  sha256 (in-conversation image has no repo path).
- On confirmation: flip map row 9 -> CLOSED, write M5 close record.
- UPDATE (owner photo 2, straight-on): *CAT of OUR disc on the real
  Master 128 — "BEEBCC / Drive:4 / Option 03 (Exec) / Lib. 'Unset'" +
  !Boot LR + DEMO LR + ASSET00..ASSET19 WR — catalogue shape MATCHES the
  builder record (progress:3630 BEEBCC/Option 03; demo.c saves
  ASSET00..ASSET19 via OSFILE op 0). ASSET writeback PRESENT = the demo's
  ADFS SAVE path executed on real hardware (LDR floppy emulator, drive 4).
  ADFS write path on hardware: CONFIRMED by photo.
- Photo 1's program is NOT demo.c (ends "channel 5"; demo ends
  "M5-5 ALL=O" + " <<<BC-END>>>"; demo.c has no "channel" string) — an
  owner harness image, supplementary evidence only. D10 STILL needs: the
  run stream (<<<BC-START>>> ... 20x V=O ... ALL=O ... <<<BC-END>>>, no
  V=F) + whether !Boot auto-executed at power-on (the F1-F3 gap).
  Photos to be archived at artifacts/m5/owner-hw-test/ (owner to supply
  path) with sha256 before the close record.

---

## 2026-12-17 — M5 CLOSED: D10 owner hardware test satisfied; map 9 CLOSED / 2 PARTIAL (honest)

- Owner confirmation (2026-12-17): "Shift boot worked, switched to MODE 2
  and ran the demo" — Shift-boot = ADFS !Boot AUTO-EXECUTION on real
  Master 128. The F1-F3 emulator gap (B-Em/beebjit could not verify ADFS
  !Boot execution) is now filled by owner hardware evidence. D10 gate
  SATISFIED.
- Evidence package (recorded precisely, §9): (1) owner statement —
  Shift-boot !Boot auto-exec, MODE 2 switch, demo ran; (2) photo 2
  (*CAT): our disc on hardware — BEEBCC/Drive:4/Option 03 (Exec)/
  Lib unset/!Boot+DEMO+ASSET00-19 — OSFILE save writeback present;
  (3) photo 1 (owner harness): summary lines incl. ADFS/demo.adl OK +
  demo_sum-matching hex line (transcription uncertain — harness photo,
  supplementary). Caveat recorded: full stream tokens (20×V=O, ALL=O,
  <<<BC-END>>>) owner-reported, not separately enumerated; photos to be
  archived at artifacts/m5/owner-hw-test/ when owner supplies paths.
- Map row 9 -> CLOSED (D10 satisfied; beebjit read-back gap filled by
  M5-5 two-stage recipe; gw-live not performed — .adl native route,
  stretch recorded). Map FINAL: 9 CLOSED (1,2,3,6,7,8,9,10,11) /
  2 PARTIAL (4, 5 — honest, reasons recorded: bank-config not
  exercisable under emulator; W3/X2 PROVEN INHERENT DFS SRAM 1.04) /
  0 OPEN.
- QA#11: PASS 5/5 (bd6fd79). Harness: vocab + integrity fixed and e2e
  verified (26d9634). M5-5 demo + suite: green (60e1cd5).
- M5 FOLLOW-UPS (recorded, non-blocking): (1) model the DFS SRAM 1.04
  directory state machine (dfs.rom ~$3108-$3168, latch $FE30/$F4) to
  address W3/X2 (row 5) — M6-era; (2) archive owner photos with sha256
  when paths supplied.
- NEXT: M6 planning (director) — or owner-directed priority.

---

## 2026-12-17 — D10 evidence UPGRADE: photo 3 = FULL demo stream on real hardware; close record refined

- Owner photo 3 (straight-on, real Master 128 + LDR, drive 4): catalogue
  tail (ASSET03-19 WR + DEMO LR) then ">*DEMO" typed — MANUAL run —
  full expected stream on screen:
  <<<BC-START>>> M5-5 DEMO; CK 00..13 = 20/20 lines, every C==E, every
  V=O; M5-5 CK=14 (matches recorded beebjit/B-Em value); M5-5 KB=O
  SH=O DK=O ALL=O; <<<BC-END>>>. NO V=F anywhere.
- O/0 note: screen shows "KB=0"-style glyphs; demo.c appends letter O
  (source: " V=O"/" V=F", KB/SH/DK/ALL tokens recorded as letter O) —
  photo font ambiguity, not a discrepancy.
- BOTH routes now evidenced: shift-boot !Boot AUTO-execution (owner
  statement + photos 1-2 context) AND manual *DEMO full stream (photo 3).
- Prior caveat "full stream tokens owner-reported, not separately
  enumerated" — SUPERSEDED: stream directly visible in photo 3.
  Map row 9 evidence updated accordingly.
- Photos still to be archived at artifacts/m5/owner-hw-test/ (owner:
  "on phone, not able to add to folder currently") — pending follow-up,
  non-blocking; in-conversation copies cited in the records above.
- M5 close (1341244) STANDS; evidence strengthened, not changed.

---

## 2026-12-17 — M6 opened: plan + acceptance map committed; M6-1 dispatched; PR #58 check done

- docs/m6-plan.md + docs/m6-acceptance-map.md committed (M6 = Performance,
  PLAN §8 row + §10 policy; D1-D7 decisions; 6 packages; 10 rows).
- M6-1 (performance/Strata, session ses_d7a2c7891ffeI6Xevb7mxXeuz5):
  bench/ foundation — protocol, cycle adapters, noise floor, probe
  workload. Files-first mandated (step budget 40).
- PRE-DISPATCH CHECKS (director): setarch -R VERIFIED on this host
  (/usr/sbin/setarch; `setarch $(uname -m) -R true` OK). Strata endpoint
  live (401 = auth-required, reachable).
- PR #58 CHECK (M2 "watch before any M6 pin bump"): scarybeasts/beebjit
  #58 "Mirror f3160a3b for Linux: fix intermittent mmap startup failure"
  — OPEN, no reviews, no assignee, no milestone, untouched since Apr
  2026. Moves Linux/Windows mmap constants to the 0x70000000 band
  (brk-grown heap colliding with K_JIT_ADDR = the ~1% ASLR "BAILING:
  mmap in wrong location" class, issue #39). DECISION (M6, consistent
  with M2 + pins policy): NO pin bump, NO local patch (unmerged branch =
  unpinned dependency; local patch rejected by pins policy). Harness
  stays pinned v0.9.8 @ 0921edac44e4 + setarch -R standard. Re-evaluate
  when #58 merges upstream. A bail under -R during M6 = new discrepancy
  (record, don't mask; retry stays fallback).

- M6-1 STEP BUDGET EXPIRED (session ses_d7a2c7891ffeI6Xevb7mxXeuz5) —
  FILES-FIRST HELD: bench/README.md (protocol) + bench/run-bench.sh
  (runner skeleton) + bench/workloads/probe/ secured + report skeleton;
  committed 5620662. Smoke MEASURED: build rc=0 (734 B image, footprint
  2,783 B &1900-&23df, FITS, sw stack 2,048 B); disc+run rc=0 under
  setarch -R + trio + -no-log-stdout + budget 2,000,000; PROBE-CK=1356
  matches expected (sum 0..99). Provisional verdict: PARTIAL.
- NEW DISCREPANCY (measured, recorded not masked): beebjit -test-map
  &FEE2 EXIT PATH SEGFAULTS (rc=139, core dumped) — reproduced in jit
  AND interp, WITH and WITHOUT setarch -R (runs A/B/C/D, evidence
  /tmp/opencode/beebcc-check/m6-bench-ev/smoke/); -test-map alone with
  a tiny budget exits 0 -> the crash is specifically the exit path;
  crashed runs lose buffered stdout. CONSEQUENCE: the -test-map
  completion gate is UNAVAILABLE on pinned v0.9.8; marker-based
  validation carries the load. Also: beebjit log lines interleave into
  stdout and split tokens -> -no-log-stdout MANDATORY. Candidate for
  docs/hardware/ record via the researcher stretch package; upstream
  issue candidate after M6.
- M6-1b RE-DISPATCHED (narrower scope, session ses_d7a1a90b9fferPWbPS8Xhvs3vW):
  (1) WB_CYCLES_EST disassembly count; (2) noise floor REPEATS=5 end-to
  end runner run; (3) B-Em secondary verify-or-record-UNAVAILABLE;
  (4) report sections 1-7 fill. Map row 1 stays OPEN until M6-1b
  report lands (director fills from report).
- M6-1b COMPLETE (report /tmp/opencode/beebcc-check/m6-1-report.txt,
  177 lines, director-verified; committed 0aed7bb): WB_CYCLES_EST=24756
  (ESTIMATED, loop region, disassembly v2; buggy v1 25257 preserved);
  noise floor spread 0 (window 44001 = C(done) 1843999 - C(begin)
  1799998, ±1-exact markers, 5/5 CK); runner 4-bug fixes (wall-ms
  propagation, gate rc masking, bem dir, memory filter); B-Em PARTIAL
  (stdin bug line 270 + cycles surface UNAVAILABLE — no numbers
  fabricated); 5% threshold pre-calibrated (floor 0). Measured-vs-est
  delta 19245 -> ~1.7K cyc/OSWRCH on beebjit UART model (labelled
  inference). Map row 1 -> PARTIAL (B-Em + gate reasons recorded).
  M6-2 (arithmetic workloads + B-Em stdin fix) dispatched.
- M6-2 COMPLETE (report /tmp/opencode/beebcc-check/m6-2-report.txt,
  191 lines; committed): 5/5 arithmetic workloads PASS — sieve
  504,000 cyc (1631.1/prime), crc16 315,999 (308.6/B), mul 44,001
  (171.9), div 199,999 (1000.0), mandel 1,496,002 (23,375/pt); -O2,
  REPEATS=3, spread 0, CK 5/5 vs off-target oracles (π recount, CRC
  KAT 0x29B1, mandel bounds asserts). B-Em stdin/exec fix VERIFIED:
  -exec <file> with DEBUGGER commands (breakw FEE2 / c / q) -> rc=0 +
  breakpoint fires on ALL workloads (guest reached endpoint); headless
  CK capture + cycle surface remain UNAVAILABLE (ACIA tx = GUI-only
  sysacia_fp; no headless cycle surface) — no B-Em numbers fabricated.
  mandel-1 FAILED (WB_DEFS quoting + 13-char title) PRESERVED per §9;
  mandel-2 clean. Honest gaps recorded: gate rc=139 carryover
  (marker-only validation), WB_CYCLES_EST=0 (est derivation deferred
  to M6-4), ~1-char marker UART systematic bias (labelled estimate),
  mul==probe window coincidence (no comparison claimed), mandel
  cyc/iter high vs hand expectation (-O2 int32 lowering observation
  for M6-4). Map row 2 -> CLOSED. M6-3a (data movement) dispatched.
- M6-3a COMPLETE (report /tmp/opencode/beebcc-check/m6-3-report.txt,
  193 lines; committed): 7/7 measurement dirs PASS — copy 49.32 cyc/B
  (x3 alignments), fill 31.25/B, ptrwalk 203.13/node, sort 3687.5/elem
  (LCG seed 0x1234 oracle-exact; cmp/swp fields); -O2 REPEATS=3 spread
  0; CK 7/7×3; all FITS. Alignment sensitivity MEASURED ZERO with
  mechanism recorded (32-page phase invariance; -O2 folds offset) —
  refinement queued M6-4. Corrected cyc/unit high vs hand 6502
  expectation (16-bit index arithmetic in -O2 lowering; cf. mandel) ->
  M6-4 linked-asm review. B-Em SKIPPED by knob (UNAVAILABLE recorded,
  not a pass). Honest gaps: gate rc=139 carryover, EST=0 deferred,
  marker bias uniform, multiset checksums position-blind (recorded).
  Map row 3 -> CLOSED. M6-3b (graphics) dispatched.
- M6-3b STEP BUDGET EXPIRED (~33/40 steps; session ses_d79c4264effeSHLf1fKzikBCkx)
  — FILES-FIRST HELD (committed ce61b4d): sprite MODE 2 PASS (6,750.125
  cyc/frame; CK 52C0 3/3; spread 0; FITS 3,693 B; runner RC pipe-masked —
  verdict line authoritative, exit 3 per contract; direct capture queued);
  tile MODE 4 FAIL-REJECT (§10: TILE-CK 0000 vs DBB4, 0/3 deterministic;
  window 507,999 measured but INVALID until correctness passes; diagnosis
  hypothesis: &5800/&5A80 geometry assumption vs beebjit video.c MODE 4
  addressing ~197-217 + VDU 22,4 probe); line + scroll NOT STARTED;
  report skeleton only. D6 CONFIRMED (director): the brief followed the
  recorded D6 cadence (bench-only = per-workload smoke; full suite at
  product-config changes + close) — no deviation, agent's flag answered.
- M6-3b-2 RE-DISPATCHED (narrower): tile diagnosis+fix FIRST (never
  weaken the expected CK — if the oracle is wrong, re-derive with
  justification per §9), then line.c (mode choice recorded), then report
  fill. M6-3b-3 queued: scroll.c + full report. Map row 4 -> PARTIAL.
- M6-3b-2 STEP BUDGET EXPIRED (session ses_d79929145ffeSYkmh10IQwQjT3):
  TILE FIX VERIFIED (director spot-checked evidence): root cause GUEST
  bug — tb_base() returned ABSOLUTE &5A80 while scr[] is SCR_BASE-based
  (&5800) -> double add -> pointer 0xB280 (>= &8000, outside RAM) ->
  writes lost -> CK=0000; measured in buggy ELF (ldx #$b2 + sta ($74),y
  through 0xB280). Fix = screen-relative offset; oracle DBB4 UNTOUCHED
  (§9); verified CK=DBB4 3/3 + 2 bisection runs (evidence
  m6-bench-ev/m6-tile-1/ — note: ev-root dir, not the m6-3b/ subdir the
  brief cited; failing run preserved m6-3b/m6-tile-1). Window 507,999
  spread 0, loaded 748 B. Commits 74de679 (tile) + 91cf475 (line WIP).
  LINE: files created, NOT VERIFIED — guest infinite-loops line 0
  (10,10)->(630,250) under -O2 (for(;;) + int16_t + (uint16_t) cast
  form); agent rewrote line() to while+int but UNTESTED; no LINE-CK
  ever produced; NO pass claim. M6-3b-3 re-dispatched: line
  verify/fix ONLY (if rewrite converges -> REPEATS=3 + CK; if still
  loops -> isolate minimal repro, guest-vs-codegen determination,
  record — potential compiler-bug candidate, do NOT silently work
  around). M6-3b-4 queued: scroll + report fill.
- M6-3b-3 STEP BUDGET EXPIRED (session ses_d796c9b45ffeGN4lXlzfCtWzEc):
  line root cause DECISIVE, guest-side (NOT codegen): (1) the 3b-2
  rewrite's while-form checks the condition BEFORE plotting -> skips
  each line's endpoint (10 bits; faithful sim BDD8 = BE78 - 0xA0);
  (2) checksum walk covered offsets 0..20479 INCLUDING the MODE-2
  marker-glyph zone (VDU renders oswrch chars as glyphs from offset 0;
  22 marker chars add 0x1E6F; BDD8 + 0x1E6F = DC47 = observed — exact).
  The "for(;;) infinite-loops under -O2" claim RETRACTED (never
  reproducible; original source never committed). Fix: oracle-exact
  plot->endpoint-check->step form + walk restricted to 400..20479
  (rows 5..255; sprite precedent); oracle BE78 UNTOUCHED. Agent
  reported -O2/-O0 1/1 BE78 + window 18,936,000 (begin 2.644M / done
  21.58M; default CYCLES_HI=4M insufficient — 60M needed). DIRECTOR
  EVIDENCE CHECK: BE78 runs have NO preserved output (only stale hang
  run.txt under m6-line-dbg/) -> claims UNSUPPORTED; committed f98db57
  as "fix APPLIED, verification pending authoritative re-run".
  M6-3b-4 dispatched: priority 1 = line authoritative REPEATS=3
  (CYCLES_HI=60000000, direct RC, preserved evidence), then scroll.c,
  then full report fill.
- M6-3b-4 COMPLETE (session ses_d79548349ffeBiwcsIeJpa6axp; committed
  f814d67; director evidence spot-check: BE78 x5 + C6E4 x8 preserved,
  report 114 lines complete, RCs captured direct): LINE AUTHORITATIVE
  PASS (18,936,000 window, 2,367,000 cyc/frame, spread 0, CK BE78 3/3);
  SCROLL PASS (268,001 window, 67,000.25 cyc/frame + 16,750.06/scroll,
  CK C6E4 3/3; 40 B row stride DERIVED from M1 B-Em evidence; row 9-10
  exclusion MEASURED via chunk probe m6-scroll-probe/); D6 fast-leg
  tests/m1/run-m1.sh PASS rc=0 post-change. Report complete. Map row 4
  -> CLOSED (all 4 graphics workloads green; coverage gaps honest).
  README status line updated (rule 6). M6-4a (platform workloads: MOS
  char output, DFS block read, sideways copy) dispatched.
- M6-4a COMPLETE (session ses_d79403d0affeCVOTnX6FxqUEhV; committed
  41f41e9; director evidence spot-check: srcopy failing runs 1/2/3
  preserved, 13 CK evidence hits, report 236 lines): mosout PASS
  (4,011.7 cyc/char; width-explicit pattern fix — 16-bit wrap lesson
  recorded, failing run preserved; RS423 fidelity 4096/4096); dfsread
  PASS (99,999.75 cyc/block; disc wait states REAL cycles; setup 112,002
  separate). SRCOPY FAIL/REJECT (§10): 4,096 B pseudo-transfer at
  >=&5000 under -master -> SILENT DATA LOSS (rc=0, all-zero readback,
  CK=0000); chunked-256 stalls in bbc_sd_copy (absent at 16M AND 40M
  probes). EXTENDS M5-2c W3/X2 beyond the documented <&5000 boundary —
  contradicts "buffers >=&5000 pass" scope -> D7 researcher
  investigation PROMOTED (after M6-4b; library READ-ONLY untouched;
  real-hardware owner harness reported sideways OK -> beebjit -master
  model vs library copy path interaction to isolate). D6: fill0 smoke
  through changed runner PASS; standalone suite leg not run (queued at
  M6-5 close). Map row 5 -> PARTIAL. M6-4b (optimisation matrix)
  dispatched.
- M6-4b COMPLETE (session ses_d791a44ddffewgh6FcFVGo2GWb; commits
  54866c3 driver fix + 9e053de bench): suite gate --milestone m5-5
  --jobs 4 -> RC=1 FAIL, BOTH causes attributed, neither from M6 work:
  (1) m4-build G1/G2 FAIL = PRE-EXISTING driver defect (compile-only
  -S/-c KeyError '.s'/'.o' — M5-4b filing block ordered before the
  compile-only exit; regression window eff2021 -> fix; never caught
  because prior suites used --legs subsets; FIRST full-scope run caught
  it) — DIRECTOR FIXED + VERIFIED (54866c3): compile_only bypasses
  filing resolution; -S/-c both targets rc=0; .ssd/.adl unaffected;
  -mfs contradiction still dies rc=2; m4-build leg RUNNER VERDICT: PASS
  (32 lines). (2) integrity VIOLATED = self-inflicted (7 contaminated
  files = agent's own bench edits during the suite window — precedent
  M4-3; harness tests git-archive HEAD; no-overwrite INTACT 1330/1330).
  4 PARTIAL legs match recorded states. Trio matrix 20/20 green; 0
  rejects; flags recorded (-O0 expected; -Os crc16 +36.7% / sprite
  +18.5% >5% size-vs-speed, all FIT); mul LTO-fold caveat (O2/Os
  emit-only, fixture constant-folded; O0 real loop 1390.6 cyc/mul);
  DEFAULT VERDICT: NO DRIVER CHANGE WARRANTED (reserved decision
  stands). div-hw variant BUILT (9,712,001 cyc ~9.7 s, CK A64F; owner
  procedure bench/workloads/div-hw/notes.md — row 8 owner-ready).
  Extended -Oz/-O3/LTO BLOCKED per §10/D4 ordering — M6-4c dispatches:
  clean suite re-run (NO concurrent writers: sequence ALL bench edits
  FIRST, then suite, then matrix — lesson from the M6-4b self-inflicted
  violation) + extended matrix + report §7 completion. Map rows 6
  PARTIAL / 7 OPEN (green re-run pending). Director note: map row 6
  clobbered by a bad edit mid-turn, repaired same turn (10 rows
  verified).
- div-hw OWNER PACKAGE (director, row 8): artifacts/m6/div-hw/ —
  div-hw.adl (L, sha 514819b1…) + byte-identical .gw + div-hw.ssd
  (b0a8cec1…) + div-hw.bin (170873f4…, 702 B, &1900) + README +
  SHA256SUMS. Built from the measured model-b -O2 WB_ITER=20000 config;
  mkadfs readback rc=0; beebjit -master two-stage smoke PASSED
  (DIVHW-BEGIN/DONE + CK=A64F — packaging verified; !Boot auto-exec =
  owner side per F1-F3). Lesson recorded: beebjit .adl legs REQUIRE
  -master (model-b-style invocation has no ADFS ROM -> *FADFS "Bad
  command"). Expected ~9.7 s stopwatch (window 9,712,001; notes' ~20 s
  scaled by measured window; per-iter 1000.0->485.6 at trip 20,000).
  Row 8 stays OPEN awaiting the owner run.
- M6-4c COMPLETE (session ses_d7900a6c5ffeJ1TldcsovjfGLo; committed
  a41add5): suite gate RC=3 (22 PASS / 4 PARTIAL / 0 FAIL, integrity
  CLEAN, m4-build PASS = driver fix 54866c3 verified IN-SUITE);
  extended matrix 40/40 (Oz/O3/O2-nolto/Os-nolto x 10; all CK 1/1, all
  FITS, 0 rejects). Key: LTO on/off CYCLE-NEUTRAL all 10 (±1 cyc =
  marker res — D8 platform-isolation executable half delivered); -O3
  dominated (= -O2 9/10; mandel +213% cyc / +675% B unroll bloat ->
  backend-review note, no pass proposed); Oz beats -O2 on div (-4%) +
  copy0 (-7.9%) but flags crc16 +43% / sprite +22.2% / fill0 +7.8%
  (size-vs-speed, FITS); mul fold caveat REVISED (level-dependent, not
  LTO-dependent); DEFAULT VERDICT: NO DRIVER CHANGE WARRANTED (all six
  columns evidenced). Harness incidents preserved (pass-1 mislabel =
  noise-0 replicate 10/10; pass-2 IFS leak; O3-mandel budget re-run).
  NOT delivered honestly: raw-clang runtime isolation (not
  in-harness-runnable; LTO axis partial), EST subset (budget), row 8
  (owner). Map row 6 -> PARTIAL, row 7 -> CLOSED. README status line
  updated (rule 6). D7 researcher (dfs.rom state machine + srcopy
  silent-data-loss isolation) dispatched — last M6 package before
  QA#12 + close record.
- ROW 8 OWNER RUN (2026-12-18): div-hw on real Master 128 + LDR —
  owner reports ~3-4 s (BEGIN->DONE estimate); OWNER-SUPPLIED CLOCK
  FACT: the real clock is 2 MHz. Expected wall at 2 MHz =
  9,712,001 / 2e6 = 4.86 s; the owner's estimate sits ~1-2 s below —
  plausibly estimate compression (in-place token swap is visually
  subtle; rough stopwatch). Implied rate from the estimate alone would
  be 2.4-3.2 MHz; with the true 2 MHz the run is consistent within
  human-estimate error. Repo hardware docs carry NO prior clock record
  — 2 MHz (owner-supplied) is the first; record in docs/hardware/ at
  close (researcher owns that tree mid-run). D9 Model-B band (0.9-1.1)
  falsified for the Master — recorded, not masked; emulator cycle
  numbers unaffected (deterministic guest cycles). §10 purpose served:
  representative result checked against hardware timing at a known
  clock + binary completes on real hardware. CK=A64F confirmation
  PENDING — row 8 closes on that confirmation.
- ROW 8 CLOSED (owner confirmed CK=A64F on-screen, 2026-12-18): full
  evidence chain — package smoke (beebjit -master two-stage CK=A64F) +
  owner real-hardware run (completed, CK=A64F confirmed) + clock fact
  (2 MHz owner-supplied; expected 4.86 s vs ~3-4 s estimate recorded).
  Map row 8 -> CLOSED.
- OWNER DIRECTIVE (line endings): future bench workloads emit CR+LF
  (VDU 13+10) at end of every line — BBC VDU: 13 = CR (column 0; CR
  alone overwrites in place — the div-hw token-swap behaviour owner
  observed), 10 = LF (down one line, same column); true new line needs
  BOTH; RS423 tap shows both as raw chars (token greps safe). Encoded
  in bench/README.md item 7. Existing workloads keep recorded \r
  emission (evidence/baselines preserved; emission change = binary
  change, no rebuild without re-run decision). Repo grounding: M0
  finding (VDU CR/LF semantics + RS423 tap artifacts, progress:450),
  ADR 0004 (RS423-tap CR/LF artifacts), fileutil.c (no osnewl — CR/LF
  are VDU cursor commands on the tap), osnewl = JMP $FFE7 (MOS new-line
  service). docs/hardware clock + VDU notes at M6 close (researcher
  tree busy mid-run).
- OWNER FIRST-PROGRAM BUG FOUND + ISOLATED (2026-12-18, owner-probe):
  owner's printf test ("no output except 2 newlines") REPRODUCED on
  master128 .adl two-stage: %d AND %s format specifiers emit NOTHING;
  literal text passes; level-independent (-O0/-O2 identical); model-b
  CONTROLS PASS (digits emitted); master128 putchar-only CONTROLS PASS
  (0123456789 emitted — output path __putchar->oswrch + loop fine);
  clean exit (BASIC prompt returns, no BRK). Feature-table printf PASS
  was M2-era MODEL-B only — master128 x printf never tested; owner's
  first program exposed the intersection. Kit: /tmp/opencode/owner-probe/
  (t1-t5 sources + builds + outputs + isolation matrix). Implementer
  (Basalt) dispatched: root-cause (vfprintf specifier codegen on 65C12
  subset? lib/ utoa/itoa symbol interference? platform-config delta?) +
  fix-or-upstream-record + §9 regression test.
- MKSSD --boot SEMANTICS TRAP (director): --boot takes INLINE CONTENT,
  not a file path (mkssd.py:41) — my div-hw .ssd had the literal path
  as !Boot; FIXED (rebuilt, sha 2921cfd2..., SHA256SUMS updated; owner
  used the .adl — unaffected). Owner-probe t1.ssd rebuilt correctly
  (digits confirmed). Record for all disc-build recipes.
- OWNER MODEL-B CONFIRMATION (2026-12-18): owner ran the model-b .ssd
  build of their printf loop on real hardware — "0-9 each on a newline
  correctly". Third real-hardware verification (M5 demo, div-hw CK
  A64F, this). Repro-kit control matrix now FULLY owner-confirmed on
  both targets: model-b printf PASS (owner hardware) + master128
  putchar PASS (emulator) vs master128 printf FAIL (emulator + owner
  symptom). Bug is master128-target-specific, level-independent —
  implementer has the confirmed boundary. Owner's format `\n\r`
  (LF-then-CR) displays one-per-line correctly (LF down + CR to column
  0) — convention stays \r\n for new work.
- IMPLEMENTER REPORT (printf bug, ses_d78c9a906ffeBJtKYVUqE3y5hX, step
  budget reached; report saved /tmp/opencode/beebcc-check/m6-printf-
  bug-report.txt): root cause NARROWED — NOT printf codegen/lib/
  platform-config (model-b vs master128 ELF payloads BYTE-IDENTICAL,
  cmp rc=0; printf = SDK mos-platform printf.cc compiled identically;
  lib/ utoa/itoa unreferenced by printf). Real defect: ADFS LOAD PATH
  TRUNCATES MULTI-SECTOR FILES — guest reads track-0 sectors correctly,
  sectors >=16 (track 1) return ZEROS SILENTLY (CHK sector-sum probe:
  S00-S05 match host, S06+ zero; no error reported; program executes
  into zeroed tail). Threshold: ALL working two-stage cases <=15
  logical sectors (t3=1, div-hw=3, M5-5 demo=8); ALL failures >=16
  (t2/t1m/t4/probe=19-20). BLAST RADIUS BROADER THAN PRINTF: any
  master128 ADFS payload crossing track 0 (~>2-4 KiB) at risk —
  graphics/sprite demos included. Cylinder-major monkeypatch variant
  ALSO failed -> attribution open: beebjit disc_adl/FDC track-1 read
  bug vs mkadfs layout bug neither variant caught. Decisive experiment
  queued (payload entirely on track 1 + B-Em cross-check + beebjit
  disc_adl.c source read). Interim owner guidance: model-b target
  (owner-hardware-verified) or master128 ADFS payloads <2 KiB
  (itoa/putchar); DFS .ssd route UNVERIFIED on real Master (flag
  honestly). Feature-table printf row qualified accordingly.
  Follow-up dispatched (same session): attribution + fix-or-record +
  §9 regression test + report finalize. NOTE: div-hw/M5-5 two-stage
  PASS evidence was track-0-only — records valid but narrower than
  they appeared (ceiling note at close).
- MKADFS TRUNCATION FIX LANDED + DIRECTOR-VERIFIED (2026-12-18,
  commit dcceca3): attribution = OUR tools/mkadfs.py (NOT beebjit/
  printf/codegen — ELFs byte-identical across targets): build() wrote
  each file as one contiguous container slice; the .adl container is
  track-major/sides-alternating while ADFS logical numbering is
  side-major -> straddling files' tails landed in the track-0
  upper-head gap (logical 15 -> adl 3840; logical 16 -> adl 8192),
  guest read zeros silently, no error. Fix: per-sector write via
  logical_to_adl_offset(start+i) (+13/-3). Director spot-verify:
  owner t1.c rebuilt on fixed tree -> digits 0-9 two-stage master128
  .adl (hex 30 0a 0d ... 39 0a 0d); run-m6-adfs-printf.sh re-run
  PASS=2/0/0 (straddle oracle PASS-fixed/FAIL-pre-fix + PCT-START
  42-OK-END token). B-Em cross-check SKIPPED/RECORDED (attribution
  already decisive; B-Em guest-side ADFS exec broken F1-F3). master128
  DFS .ssd route UNVERIFIED (Master default FS=ADFS; *CONFIGURE-first
  recipe needed) — do not promise. Owner: rebuild picks up the fix
  automatically; pre-existing >8-sector master128 .adl artifacts
  should be rebuilt. div-hw (3 sectors)/M5 demo (8) UNAFFECTED
  (track-0). Feature-table printf row updated.
- OWNER HW FACT (Master &E00, verbatim): "on the master, programs can
  be loaded and run from E00 unlike the BBC B, the disc uses different
  memory for its workspace and PAGE starts at E00" — Master relocates
  the disc workspace: program floor &E00 (vs BBC B), BASIC PAGE starts
  &E00 there. IMPLICATION: manifests use load.base 0x1900 (both
  targets) — a Master-only lowering to &E00 would gain ~2.75 KiB
  contiguous below the program (large-payload headroom, FITS ceiling).
  DESIGN NOTE M7-era: manifest = contract; all M5/M6 baselines
  measured at &1900 — lowering needs re-measurement + decision record,
  not ad hoc mid-M6. Queue for docs/hardware/ at close (researcher
  tree busy mid-run, D7 active).
- OWNER DIRECTIVE (2026-12-18, supersedes the design-note framing):
  master128 builds MUST load+exec from &E00 (not &1900) — QUEUED
  TASK, first post-M6 item. Scope (director-read): manifest
  load.base/exec.base (targets/master128/manifest.txt:64-65) +
  capacity derivation (:93, 0x6300 -> 0x6E00 = 28,160 B, +2,816) +
  manifest rationale comments (:13, :66-67 M5-1 validation text) +
  regression updates (check-manifest-master128.sh consistency) +
  decision record (docs/decisions/) + owner hardware re-verify
  (Master PAGE=&E00: program overwrites BASIC heap — fine for native
  *RUN, but the !Boot *BASIC/MODE/*RUN chain must be re-proven; F1-F3
  rule: owner hardware is the gold standard). model-b manifest stays
  &1900 (BBC B floor differs — owner: "unlike the BBC B"). M6
  unaffected (bench mostly model-b; div-hw package model-b).
- D7 RESEARCHER STEP LIMIT (ses_d78dc6a47ffeNheDJ6vA9LFkpk): reading
  phase DONE, writing/probe phase NOT reached. Verified facts: ROM
  identity (roms/mos3.20/dfs.rom sha dea28edb..., 16,384 B; header
  "DFS\0 2.24\0" (C)1985 Acorn; banner @0x2A65 "SRAM 1.04" + SR*
  command set SRDATA/SRLOAD/SRREAD/SRROM/SRSAVE/SRWRITE — DISCREPANCY
  D-A: name/version/banner/project-name all differ); four $FE30 latch
  sites $3107-$315F (A: single-byte poke via $BA pointer; B: 15-byte
  copy from table $0DF0[$F4]; D: page copier with bank restore —
  directory ops are bank-paged copies through the &8000 window,
  consistent with M5-2c window/bank flip); beebjit address model
  (ROMSEL=9 -> guest = file offset + $8000; banks 4-7 preset RAM;
  copy-based paging bbc_sideways_select; Master 1:1 ROM map). OPEN:
  residency paradox D-B (DFS executes bank-switching while its own
  code pages out — candidates: self-paging trampoline / permanently-
  visible callers / disassembly desync / beebjit paging quirk); D-C
  lda $B107,Y reads code-as-data (suspected desync); D-E homegrown
  disassembler unverified; D-F B-Em vs beebjit sd-bound divergence.
  NOT DONE: probes P1-P4 (srcopy isolation — the actual deliverable),
  docs/hardware record, report fill. DIRECTOR SPOT-CHECK: srcopy bench
  ran DFS .ssd (mkssd, disc_data none) — mkadfs truncation fix
  (dcceca3) does NOT touch the srcopy premise; D7 question stands.
  Discrepancy register D-A..D-F recorded here (never silently
  dropped); D-A documentation decision queued for M6 close.
  Re-dispatch (same session, narrower scope, files-first MANDATED:
  report fill + docs/hardware record BEFORE probes; then P1-P4
  isolation + stall characterization; verdict: library defect
  candidate vs beebjit emulation artifact vs workload misuse).
- OWNER FEEDBACK (2026-12-18): "from my limited testing so far I'm very
  impressed with size/speed of the compiled code ... the tool parameters
  may need some tweaking but that can wait until we have a fully
  complete toolchain." Owner empirical impression CORROBORATES the M6
  matrix verdict (-O2 cycle-optimal / -Os size-optimal, NO DRIVER
  CHANGE WARRANTED — the verdict concerned the default opt level;
  parameter tweaks are a separate axis). TOOL PARAMETER TWEAKING
  DEFERRED by owner until toolchain fully complete — queued with the
  &E00 directive as post-M6 items. No action now; if the owner shares
  specific size/speed numbers from their own programs, cross-check
  against the matrix tables on receipt.
- OWNER HW FACT (TUBE, verbatim): "when running code on the TUBE
  co-processor, PAGE is 800, not E00 or 1900" — second-processor
  memory contract differs from both main-CPU targets (PAGE &800 on
  TUBE vs &E00 Master / &1900-class floors on main). Queued for
  docs/hardware/ at close (researcher tree busy mid-D7) with the
  Master clock (2 MHz) + VDU line-ending + &E00 facts. RELEVANCE:
  TUBE IS IN THE ORIGINAL PLAN — tube-6502 = third release target
  (PLAN.md:17,34: "Establish the client memory map independently"),
  scheduled M7 (docs/m4-plan.md:136: master128->M5, tube-6502->M7);
  M6 defers Tube transfers (m6-plan.md:32, PLAN §8: repeat M6
  measurements for the Tube). Owner's PAGE &800 fact = direct input
  to the M7 tube-6502 client-memory-map work. DIRECTOR CORRECTION:
  the "is TUBE roadmap material?" question was unnecessary — it is
  planned; recorded so the correction is not lost.
- D7 ROUND 2 COMPLETE (ses_d78dc6a47ffeNheDJ6vA9LFkpk; files-first
  honored — both docs written BEFORE probes): report filled
  (23,065 B); docs/hardware/dfs-sram-directory-state-machine.md
  (11,993 B, committed). ISOLATION VERDICT: PRIMARY = silent data
  loss LENGTH-INDEPENDENT (all N tested: 256/512/4096 -> rc=0, CK=0000)
  — W3/X2 / DFS SRAM 1.04 directory-state limitation reached through
  the library's LOW scratch/prime buffers; library reports the ROM's
  success verbatim (NOT masking a detectable failure); NOT workload
  misuse (contract-following). SECONDARY = crash LENGTH-DEPENDENT
  (N>=1024; threshold between 512 and 1024) — PC corruption, invalid
  opcode $08, beebjit bails/returns to CLI (corroborates residency
  paradox D-B). ATTRIBUTION: library logic defect = NO (hardening
  candidate exists, report-only, lib/ untouched); beebjit-artifact =
  partially supported, NOT confirmed (bail-on-$08 presentation is
  beebjit-specific; real-hardware large-transfer behavior untested —
  D-D load-bearing caveat); workload misuse = REJECTED. P3: crash/
  control-return, not infinite loop. Evidence: P1-P4 index in report;
  P4 scratch preserved /tmp/opencode/beebcc-check/m6-d7/p4/. OPEN
  items (NOT milestone-blocking; M6 close does not depend on D7):
  real-hw/B-Em crash-PC confirmation, seed-write vs copy leg isolation,
  buffer-address sweep across &5000, -test-map residency check.
  Row 9 stays OPEN (PLAN.md row 9 NOT checked off on this basis);
  row 5 stays PARTIAL with D7 findings attached. D7 follow-up
  candidates queued post-M6: -test-map, buffer sweep, owner-assisted
  real-hardware large-transfer test.
- MKADFS FIX OWNER-HARDWARE-VERIFIED (2026-12-18): owner ran printf
  (hello world + %d) on real Master 128 — "all green hardware side."
  The fix (dcceca3) is now OWNER-HARDWARE-VERIFIED (F1-F3 gold
  standard), not merely emulator-verified; the %d test was the
  decisive case (format machinery crossing the track boundary).
- SUITE RE-RUN (D6 cadence post-dcceca3): run #1 FAILED — timeout
  at 1800 s (§9: timeout = FAILED, not a pass); 16 legs completed
  (m1-build..m4-build; PARTIAL m2-files/m2-exitbrk = recorded
  states; m4-build PASS = driver fix verified in-suite); log
  preserved /tmp/opencode/beebcc-check/m6-mkadfs-suite/suite.log;
  no orphan processes (clean). Re-run #2 in flight (2 h budget;
  log suite-run2.log; D7 done — no beebjit contention). m2-runtime
  alone took ~889 s in run #1 — full scope needs >1800 s.
- SUITE RUN #2 RESULT + RUN #3 (2026-12-18): run #2 RC=1 = integrity
  VIOLATED — SELF-INFLICTED (M6-4b precedent, docs-level variant):
  director committed docs/feature-table.md + docs/progress.md DURING
  the run window (contamination.txt = exactly those 2 files; drift
  delta confirms). Legs GREEN: 22 PASS / 4 PARTIAL / 0 FAIL —
  identical to M6-4c recorded states (m2-files, m2-exitbrk,
  m5-sideways, m5-adfs); m4-build PASS = driver fix verified
  in-suite; NO product regression from mkadfs fix. nowow delta =
  suite-internal evidence churn (run #1/#2 verdict dirs), no
  fixture overwrite. Run #1: FAILED (timeout budget — recorded).
  RUN #3 IN FLIGHT (2 h budget): ZERO in-window commits/edits
  (director discipline — record committed BEFORE launch; window
  ~35-60 min; no sub-agents active). Evidence:
  artifacts/m3/m3-suite-<stamp>/ + /tmp/opencode/beebcc-check/
  m6-mkadfs-suite/suite-run3.log.
- SUITE RUN #3 RESULT + HARNESS FIX + RUN #4 (2026-12-18): run #3
  legs GREEN (22 PASS / 4 PARTIAL / 0 FAIL — M6-4c states; no mkadfs
  regression); integrity: contamination CLEAN + drift CLEAN + nowow
  VIOLATED = FALSE POSITIVE (harness bug): all 84 delta entries were
  ADDITIONS inside the run's OWN evidence dir (045935); ZERO changes
  to prior/frozen evidence (verified: 0 non-own-dir entries). Root
  cause: nowow_list() scans all artifacts/ (prunes m4 +
  preserved-tmp only) WITHOUT pruning $EV — with default EVID_BASE
  ($REPO/artifacts/m3) the run's own console/verdict files are
  pre/post additions -> non-empty delta -> VIOLATED. Contamination
  prunes $EVID_BASE (EV_PRUNE); nowow did not — asymmetry oversight.
  M6-4b/c escaped (EVID_BASE /tmp, outside scan). FIX (director,
  tests/m3/run-m3-suite.sh): nowow_list prunes $EV (mirrors EV_PRUNE;
  prior dirs stay protected — verified own-dir 0 / prior m3 215 /
  syntax OK). Run #4 in flight (clean window, default base).
  ANOMALIES RECORDED (unresolved, non-blocking): (a) run #2 nowow
  delta showed run #1 (035151) verdicts as additions DURING run #2
  window — hypothesis: SIGTERM-surviving leg children wrote late;
  run #3 showed no such churn; (b) 04:20 repo-root strays (test.*
  + memory-report.json, 8 files) — writer unexplained (run #1 era);
  preserved /tmp/opencode/beebcc-check/m6-stray/; runs #2/#3
  contamination CLEAN (not reproduced).
- SUITE RUN #4 GREEN (2026-12-18, RC=3 convention): 22 PASS /
  4 PARTIAL (m2-files, m2-exitbrk, m5-sideways, m5-adfs — all
  recorded states) / 0 FAIL / 0 MISSING; integrity ALL CLEAN
  (contamination 0 / drift 0 / nowow 0 — the $EV-prune harness fix
  VERIFIED on default EVID_BASE); evidence
  artifacts/m3/m3-suite-20261218-053639 +
  /tmp/opencode/beebcc-check/m6-mkadfs-suite/suite-run4.log.
  D6 cadence gate SATISFIED post-dcceca3 (mkadfs fix) + harness
  fix. QA#12 close audit dispatched (Basalt qa); repo tree FROZEN
  during the audit (no director edits until the report lands).
- M6 CLOSE RECORD (2026-12-18): QA#12 close audit verdict: 6/6
  CONFIRMED, no blocking failures, board HONEST + EVIDENCED (report
  /tmp/opencode/beebcc-check/m6-qa12-report.txt; evidence m6-qa12/:
  bench repro div/copy0/sprite exact windows 199,999/404,002/108,002
  cyc + CK 5807/F000/52C0 + footprints; suite run #4 verified
  (26 legs 22P/4PART/0F, integrity 0-line deltas 1579=1579 files) +
  m1-manifest replayed byte-match; mkadfs fix + regressions re-run
  (straddle RC=0, adfs-printf PASS=2/0/0); harness $EV prune verified;
  D7 record consistent doc<->report; §9 sweep clean, no fabricated
  numbers). FINAL BOARD: rows 1-4, 7, 8, 10 CLOSED; rows 5, 6
  PARTIAL (recorded caveats — srcopy FAIL/REJECT + D7 isolation;
  raw-clang isolation unavailable in-harness + EST deferred); row 9
  OPEN (D7 findings recorded; follow-ups post-M6: -test-map
  residency, buffer-address sweep, owner-assisted real-hardware
  large-transfer). M6 = CLOSED with honest PARTIALs/OPEN (never
  masked). Owner-hardware highlights: div-hw CK=A64F + printf %d on
  real Master 128 ("all green hardware side") + 2 MHz clock fact.
  docs/hardware/owner-hardware-facts.md recorded (clock / VDU CR+LF /
  &E00 floor / TUBE PAGE &800). dfs-geometry.md section 8 added
  (ADFS .adl container layout + mkadfs fix class). POST-M6 QUEUE:
  (1) &E00 load-base change (owner directive — FIRST; implementer
  dispatched; NEEDS PLAN §6 amendment + ADR: §6 capacity table
  assumes &1900 base — master128 capacity becomes 28,160 =
  &7C00-&E00; director owns both); (2) tool parameter tweaks
  (owner-deferred until toolchain complete); (3) M7 tube-6502
  (PLAN.md:17,34; m4-plan:136; owner PAGE &800 input).
- &E00 LOAD-BASE CHANGE (owner directive, FIRST post-M6 package;
  implementer ses_d7834ae42ffecoC2CMqccZ2m6a; report
  /tmp/opencode/beebcc-check/m6-e00-report.txt): master128 load/exec
  &1900 -> &E00 (manifest; capacity 0x6300->0x6E00 = 28,160 B MODE 7 /
  8,704 MODE 2, +2,816; memory.excl.low 0x0000-0xDFF ends below base);
  link base manifest-governed (link.ld PROVIDE(__bbc_load_base=0x1900)
  + driver --defsym per link; no literal base in link path; model-b
  UNCHANGED); 13 files (+119/-56): manifest, link.ld, driver, 8 test
  files (check-manifest x2, runners x5, straddle, run-bench WB_LOAD),
  demo.c comment. DIRECTOR SPOT-VERIFY: m5/m1 manifest checks rc=0,
  straddle rc=0, owner t1.c printf @ &E00 two-stage = digits 0-9 +
  MOS healthy post-return (bytes 30 0a 0d ... 39 0a 0d, meta load/exec
  0xe00, 20 sectors). Runners: m6-adfs-printf PASS=2/0, m5-4b PASS,
  m5-3 PASS, m5-5 rerun rc=0 (runner derives capacity; demo_sum
  byte-identical), m5-2 rc=1 = RECORDED inherent W3/X2 signature
  (by design, suite PARTIAL; base-independent A/B-proven). run-m5-4
  golden fixture intentionally &1900 (synthetic, GOLD_ADL). ADR 0005
  + PLAN §6 amendment (master128 exception note). FULL SUITE re-run
  post-commit (D6) in flight. Owner hardware re-verify OUTSTANDING
  (F1-F3 gold standard; procedure in report). Baselines: M5
  master128 historical (&1900 valid as history); M6 bench model-b
  (unchanged) — no re-measurement.
- &E00 SUITE RE-RUN #1 FAIL + D1 FIX + RE-RUN #2 (2026-12-18):
  suite (artifacts/m3/m3-suite-20261218-063107) = VERDICT FAIL,
  integrity ALL CLEAN (0/0/0 — clean window confirmed); single FAIL
  = m5-build D1 (run-m5-1.sh:253 stale capacity literal 25344 —
  implementer updated the script's load-derivation but did NOT run
  the leg; suite caught the miss). FIX (director): 25344 -> 28160
  (contract-driven per ADR 0005 — report derives ceiling-base
  generically; D1 still pins the declared budget, not weakened).
  Standalone leg verify = PASS (LEG_RC=0, RUNNER VERDICT PASS: D1 +
  E1 beebjit &E00 validated + E2 B-Em). LESSONS RECORDED: (a) first
  standalone attempt invalid — relative M51_RUN path (legs.conf
  copies it relative; beebjit/B-Em cwd = build/upstream/beebjit ->
  relative disc path unresolvable; suite passes ABSOLUTE — use
  M51_RUN=$PWD/... standalone); (b) leg BAIL handler misclassified
  "couldn't open" as ASLR bail (diagnostic quirk, retry worked as
  designed — root cause was the path). FULL SUITE RE-RUN #2 in
  flight (clean window, post-commit).
- &E00 SUITE RE-RUN #2 GREEN (2026-12-18, RC=3): 22 PASS /
  4 PARTIAL (recorded states m2-files/m2-exitbrk/m5-sideways/
  m5-adfs) / 0 FAIL; integrity ALL CLEAN (0/0/0); evidence
  artifacts/m3/m3-suite-20261218-071018 + m6-e00-suite-run2.log.
  D6 gate SATISFIED for the &E00 package; m5-build leg PASS with
  the D1 fix (28160). &E00 work package COMPLETE (emulator side;
  owner hardware re-verify outstanding per ADR 0005).
- OWNER TEST PROGRAM mandel7.c (2026-12-18): MODE 7 text Mandelbrot
  40x20 "as fast as possible" (owner request). Committed
  examples/owner-tests/mandel7.c. Speed: 8.8 fixed-point, -O2,
  early escape, real-axis MIRROR (compute 10 rows / emit 20),
  incremental coords; MAXIT documented as speed/quality knob.
  VERIFIED beebjit (master128 two-stage + model-b direct): 20 rows
  render, set recognizable (cardioid + period-2 bulb '@', density
  ramp), mirror exact; completes < 32M cycles (<= ~16 s at 2 MHz).
  Director self-verify caught a first-draft bug (missing c_re
  increment — all points at x=-2.5, blank screen); fixed before
  handoff.
- OWNER HARDWARE mandel7: MODE 7 blank rows + higher-res success
  (2026-12-18): owner ran mandel7 on real Master 128 — MODE 7 showed
  blank rows between rendered lines (teletext 40-col auto-wrap +
  explicit \r\n = extra advance; 20+20=40 > 32-row screen -> scrolled;
  photo). FIX (director): removed per-line \r\n (rely on auto-wrap);
  beebjit re-verify: 800-byte stream, no internal CR/LF, content
  IDENTICAL to the verified render. Owner ALSO: "works in a higher
  resolution mode" (photo: clean set, cardioid + bulb, no blank rows)
  — higher-res char grid avoids the teletext wrap interaction.
  Convention nuance recorded (owner-hardware-facts §2). MODE 7 was
  the original requirement (now fixed); owner's higher-res mode =
  asked which (for the record). Owner clarified: first run MODE 7,
  second run MODE 0 (80x32) — mode-width rule recorded.
- &E00 OWNER HARDWARE VERIFICATION (2026-12-18, real Master 128 —
  F1-F3 gold standard): "Running program that loads at E00 on a Master
  works correctly, only caveat is that any BASIC program loaded at the
  time will be gone." = the &E00 change WORKS on hardware; the BASIC-
  heap-overwrite caveat is the DOCUMENTED design behavior (ADR 0005
  Context: payload deliberately takes the BASIC heap at PAGE=&E00;
  native *RUN doesn't need the BASIC dynamic area). ADR 0005 status
  -> ACCEPTED + OWNER-HARDWARE-VERIFIED; change hardware-qualified.
  Trade-off inherent to the directive: +2,816 B payload headroom at
  the cost of BASIC state (fine for native test programs; to keep
  BASIC, load above the heap — that was the &1900 trade).
- OWNER TUBE OBSERVATION (2026-12-18): mandel7 runs on ALL 6502-based
  TUBE co-processors as-is; portability principle = programs using
  correct MOS routines (not direct host-hardware access) work on Tube.
  Recorded (owner-hardware-facts §4). M7 relevance: mandel7 =
  known-good Tube-candidate binary (PLAN M7 "same C calculation runs
  locally and on the named second processor" + "small known-good
  binary"); the MOS-routine principle corroborates the SDK design +
  PLAN M7 note "keep host hardware addresses out of client APIs".
  No action now (M7 not started); recorded as M7 input.
- OWNER TUBE HARDWARE + SCOPE (2026-12-18): PiTube Direct
  (github.com/hoglet67/PiTubeDirect) = the owner's Master 128 Tube
  co-processor emulator; wiki lists all supported co-pro CPUs (65C02/
  65C102/Z80/80286/6809/PDP-11/ARM2/32016/ARM Native/LIB65C02/65C816/
  OPC/F100-L). OWNER SCOPE: currently = 6502-based only (M7 tube-6502;
  the 65C02/65C102/65C816-native family); eventually = all of them for
  Tube builds (aspiration, not a committed milestone — PLAN §13
  post-1.0 candidate if formalised). Recorded (owner-hardware-facts
  §4). M7 tube-6502 testable on owner's PiTube Direct (65C02 mode);
  mandel7 already Tube-portable (owner observation). No action now.
- SDK time.h / clock() (2026-12-18, owner directive "before moving onto
  M7"): platform clock.c via osword OSWORD &01 (100 Hz system clock,
  5-byte LE, low 32 bits; MOS-only = Tube-portable) + rp6502-pattern
  platform time.h (CLOCKS_PER_SEC 100, clock_t, include_next stub —
  the SDK stub declares clock() with NO implementation; this fills the
  gap, links from user source only, +111 B). tests/m7-time runner
  PASS=5/0/0 both targets (DELTA 104/103 in physically-derived 96..108
  band — VIA-T1 handler ~1.2K cyc/tick inside span, rateprobe evidence;
  first failing run KEPT §9). clockdemo.c owner demo (5,054 B / 22
  sectors @ &E00). README status line updated. Owner hardware run
  pending. mandel7 follow-up dispatched (invert glyphs + MODE 0 60x30 +
  TIME ms line; aspect corrected mid-run to 15:8 — owner 4:3 CRT fact,
  DX=16/DY=30).
- mandel7 v2 (2026-12-18, owner directives): inverted glyphs + MODE 0
  60x30 + clock() timing — beebjit both targets PASS (stream byte-exact
  vs independently-validated oracle; TIME ~24 s = 2404/2393 ticks).
  Aspect: DX=16/DY=30 exact 15:8 (640x256 + 8x8 glyphs + 4:3 CRT —
  pitch 8:15; owner-hardware-facts §2). **MODE 0 CEILING OVERFLOW**:
  -mmode=0 REJECTED by driver (master128 +361 B — stack reserve reaches
  &3171 into MODE 0 screen rows 0-2; model-b +3,183 B); NOT bypassed
  (implementer honest record). RESOLUTION = owner's -mmode=128 instinct:
  MODE 128 = shadow mode 0 (80-col geometry, screen RAM in LYNNE, HIMEM
  &8000 -> ceiling 29,184 B from &E00; payload 9,065 B fits) —
  -mmode=128..135 driver support in progress (second implementer).
  Rebuild mandel7 -mmode=128 + owner hardware run after it lands.
- mandel7 v2 OWNER-HARDWARE-VERIFIED (2026-12-18, photo): ran on real
  Master 128 + RGB monitor in MODE 0 — clean inverted render (@ field,
  blank set: cardioid + bulb + seahorse), 15:8 aspect undistorted on
  4:3, TIME ~21100 ms printed (beebjit est. 24 s — hardware
  authoritative). MODE 0 ceiling overflow was reservation-conservative:
  render overwrites compute-phase stack corruption; printf frame depth
  left rows 0-3 intact. Header note + owner-hardware-facts §2 updated.- -mmode=128..135 SHADOW MODES (2026-12-18, owner directive — hit the
  -mmode=128 rejection + supplied semantics): driver accepts 0..7|128..135
  (model-b rejects 128+ — no shadow hardware); memory-report MODE_CEILINGS
  128..135 -> 0x8000 (HIMEM &8000, MRM:1179/:7236) + provenance.shadow_mode;
  -mshadow orthogonal (combination valid). tests/m5/run-m5-6-shadowmodes.sh
  17/17 PASS (run 1 FAIL kept §9 — caught real bug: shadow check before mode
  defaulting -> TypeError; fixed); regressions m5-1 22P / m4-1 / m1-neg green;
  beebjit leg: MODE 128 boot chain + MOS acceptance PASS. PLAN §6 shadow row
  + README -mmode lines amended (director). mandel7 -mmode=128 build VERIFIED:
  footprint &316f < &8000 ceiling, capacity 29,184 B, FITS (zero-overlap
  variant for the owner).
- mandel7 MODE 0 stray-glyph diagnosis (2026-12-18, owner photo +
  config): owner ran MODE 0 + HIMEM &3000 — payload footprint &316f
  exceeds HIMEM by 361 B into SCREEN memory -> stray glyph in a cell
  the render never overwrites (row 30 col ~65 margin). = the +361 B the
  driver's -mmode=0 rejection flags (built -mmode=7 + runtime MODE 0
  bypasses the check, not the geometry). Escape/Bad program = &E00 BASIC
  overwrite (owner: irrelevant, expected ADR 0005). FIX: -mmode=128
  shadow (HIMEM &8000, zero overlap) — beebjit verified: 30x60 render +
  TIME 23930 ms, FITS &316f < &8000. Recorded owner-hardware-facts §3.
- mandel7 TUBE 65C102 RUN + BENCH PROMOTION (2026-12-18, owner photo +
  directive): owner ran mandel7 v2 on TUBE 65C102 (PiTube Direct) —
  "all good on host and tube". Clean inverted 60x30 render, TIME
  10400 ms (~2x faster than 21100 ms host 6502), no stray glyph/escape.
  Confirms Tube-portability prediction (MOS-routine-only runs as-is on
  Tube client) + real-hw Tube performance reference. OWNER DIRECTIVE:
  mark green + promote to benchmark test for future builds. Bench
  promotion dispatched (performance/Strata): bench/workloads/mandel7/
  (bench-protocol variant, master128 MODE 0), host beebjit cycle
  baseline = reproducible regression metric; Tube 10400 ms =
  owner-hardware reference (beebjit cannot emulate Tube). Recorded
  owner-hardware-facts §4.
- mandel7 MODEL B EXCLUSION (2026-12-18, owner directive): "can only be
  used on Master or TUBE builds ... won't work on stock BBC Model B yet"
  — ~9 KB payload exceeds MODE 0 capacity (5,888 B from &1900) by
  3,183 B; no shadow on Model B; 60-col lines need 80-col geometry.
  mandel7.c header build lines corrected (was showing a misleading
  Model B -mmode=0 build that the driver rejects); owner-hardware-facts
  §3 note. Bench workload (performance, running) targets master128 only.
- mandel7 REDESIGN → MODE 4 30×30 GENERAL PROGRESSIVE (2026-12-18,
  owner directives): owner pivoted the test — MODE 4 (40×32 text grid,
  screen &5800, capacity 16,128 B from &1900 → fits stock Model B =
  cross-target), 30×30, **general renderer** (owner: "mirroring seems
  like a bit of a cheat, what if we want to render a different part of
  the set" — mirror-symmetry only valid for y=0-symmetric windows;
  DROPPED), **render-as-calculated** (progressive row-by-row, no
  buffer), **window as #define parameter** (any region). Aspect retuned
  to ~15:16 (MODE 4 cell 8×8, 4:3 pixel pitch 16:15). Keep inverted
  ramp + clock() timing + \r\\n/line. Implementer dispatched
  (ses_d778b17e). BENCH REDIRECT: performance subagent stood down from
  MODE 0 60×30 (owner: "current MODE 0 is now irrelevant"); MODE 4
  bench re-dispatch after the redesign lands.
- mandel7 MODE 4 30×30 redesign VERIFIED (2026-12-18, implementer +
  director spot-check): general progressive renderer (NO mirror — every
  row computed directly; window X0/Y0/DX/DY #define parameters; aspect
  15:16 EXACT DX=32/DY=30; inverted ramp + clock() timing + \r\n/line
  kept). Footprint 7,881 B (-1,184 vs old; buf gone) FITS BOTH:
  model-b &1900..&37c9 < 16,128 B capacity -> STOCK MODEL B WORKS
  (cross-target achieved); master128 &e00..&2cc9 < 18,944 B. beebjit
  both targets PASS (byte-exact vs independent 8.8 oracle, cross-validated
  vs native gcc; TIME ~18.6 s; first m128 run FAILED+KEPT — harness
  stem-truncation bug MANDEL7-M1 ≠ *RUN MANDEL7, runner fixed). Expected
  hardware ~16-19 s host, Tube ~2x faster. Committed. Bench re-dispatched
  (performance, MODE 4 30×30).
- MODEL B HARDWARE TEST DEFERRED (2026-12-18, owner): owner has no
  Model B hardware — real-hw Model B run owner-impossible, deferred to
  post-release / community. Verification baseline stands: build-fit
  (7,881 B < 16,128 B MODE 4 cap) + beebjit leg PASS (§9: unavailable ≠
  pass — recorded honestly). Hardware-verified targets = Master 128 host
  + Tube 6502/65C102/65C02-JIT (owner photos); Model B = emulator-
  qualified. Release-posture note recorded (owner-hardware-facts §2/§4):
  a future support matrix may mark real-hw Model B verification as
  community/pending. No code impact (bench master128 target unchanged).
- mandel7 BENCH PROMOTED + BASELINE ESTABLISHED (2026-12-18, performance
  agent commit 3ba5196; director spot-verified + 1x rerun): bench/
  workloads/mandel7/ = MODE 4 30x30 from owner source (read-only),
  master128 &E00 base (payload &E00..&1AAB below screen &3000, zero
  overlap), -O2, checksum B255 three-way agreed (oracle == native host
  build == guest beebjit). Baseline: window 37,292,000 cyc, C(begin)
  4,276,000 / C(done) 41,568,000, setup 127,999 outside window (D3),
  spread 0 deterministic, loaded 1,198 B, footprint 3,247 B / cap
  18,944 B FITS. WB_CYCLES_HI=50M (window ~41.3-42.5M; 4M default would
  fail bisection) + matrix hi_for mirrored. Gate rc=139 PARTIAL (D1
  beebjit 0.9.8 &FEE2 exit-path), B-Em UNAVAILABLE (MEASURED: DFS-0.9
  ROM boot-line buffer &1200 collides with &E00 payload — adapter
  limitation, not workload FAIL; gated on primary-verified so real
  failures still fail). mandel regression through modified runner:
  window 1,496,002 unchanged, checksum 5/5 (runner changes safe).
  Director 1x rerun confirms (window 37,292,000, checksum 1/1). §10:
  first baseline, threshold armed (>5% cycle/byte flag; checksum/
  overflow reject). Owner-hw REFERENCE only (host ~18000 ms / Tube
  3MHz 11310 / 4MHz 8490 / JIT 360 — photos; beebjit cannot emulate
  Tube). README status 16->17 workloads (hard rule 6).
- M7 WP1 RESEARCH LANDED (2026-12-18, researcher session ses_d7749b66 +
  director spot-check; doc write-up in progress ses follow-up): evidence
  collected from Acorn 6502 SP User Guide (408000 Issue 2) + Service
  Manual (0408,003) full text, MRM §12, NAUG ch18, PiTubeDirect master
  tree (ROM C-arrays disassembled via artifacts/m7-tube/dis6502.py).
  Key facts: client MOS 2K boot ROM copied to &F800-&FFFF; Tube
  registers &FEF8-&FEFF read-sensitive; PAGE=&0800 always + HIMEM=&8000
  always (UG ch5:369-372 — owner &800 note CONFIRMED); zero page p0-&EE
  user/p1 stack/p2 vectors(&0210-&021C)/p3 errors/p8-&F7 user; OSBYTE
  &82/&83/&84 ROM-level confirmed; startup protocol OSWRCH banner+0
  byte via R1DATA. DISCREPANCIES recorded (5): &F800 copy vs &FEF8 Tube
  window overlap undocumented; PiTube &F818 F0->E0 patch + &FEE0-FEE7
  bank-switch (NOT bit-identical); banner strings = later 65C02-era
  ROMs ("Acorn External 65C02 Second Processor v1.10/1.20" — director
  string-verified; original 1984 banner "Acorn TUBE 6502 64K" per
  ug.txt:264 — report row corrected via follow-up); MRM tube location
  designer's-choice; JGH v1.12 guard string. DIRECTOR B-Em TEST:
  -tx "6502 External" boots test.ssd WITHOUT crash (rc=0; tube_defaults
  model.c:95-104; ROMs present 6502Tube/Intern/Turbo.rom) — dummy
  video driver yields NO stdout execution evidence: SUPPORTS
  (boot-verified), headless evidence-capture UNestablished, hw-confirm
  authoritative. beebjit Tube = UNAVAILABLE (recorded). Artifacts:
  artifacts/m7-tube/ (UG+SM PDFs/text, rendered pages, dis6502.py,
  PiTubeDirect sources). Open: boot-copy semantics, PiTube per-mode
  ROM selection, owner PAGE/HIMEM probes, *INF0 spelling.
- M7 PLAN SKELETON: docs/m7-plan.md (WP1 research -> WP2 design -> WP3
  implement -> WP4 verify; owner sequencing: emulation-side first,
  PiTube hardware at completion).
- M7 WP1 DELIVERABLE WRITTEN (2026-12-18): docs/hardware/tube-client-
  memory-map.md (265 lines; fact table 20 rows orig-vs-PiTube + citations
  + hw-confirm flags; D1-D6 discrepancies; owner probe commands; linker
  region PROPOSAL; emulator verdict; handoff notes). D6 ADJUDICATION
  (director): writer CORRECT — banner strings "Acorn TUBE 6502 64K" /
  "65C102 TUBE 1.x" exist in ROM DATA (director byte-scan confirms:
  found at 0x64/0x864/0x21c/0x123c of concatenated arrays); "65C02
  Second Processor (Version X)" strings exist only as PiTubeDirect
  SOURCE COMMENTS (lines 1/145/431/572 = provenance labels). Director's
  correction #1 was a grep artifact (plain-text grep cannot see 0x byte
  arrays); doc records both sets with provenance — stands as written,
  no edit. Researcher evidence-based pushback = protocol working as
  designed. WP1 COMPLETE; WP2 design next (director).
- M7 WP2 DESIGN COMPLETE (2026-12-18, director): decision
  0006-tube-client-memory-model.md (PROPOSED — hw-confirm pending) +
  docs/m7-plan.md WP2 section filled. Model: std BASIC resident client
  (PLAN §2 normal client application model; UG ch5 — PAGE=&0800/HIMEM=
  &8000 verified); code+data &C000-&EFFF (0x3000=12,288 B), stack
  &F000-&F7FF top &F800, MOS copy &F800-&FDFF reserved, Tube regs
  &FEF8-&FEFF never touched, __rc &70-&8F (p0 user). Startup =
  model-b contract inherited + Tube identity probe (OSBYTE &EA) for
  the absent/disabled-Tube negative requirement. Bindings: reuse bbc
  platform (client MOS = same design); WP3 gates: clock() OSWORD &01
  on client ROM (mandel7 dep), decimal entry state, file I/O via host.
  Driver: -mtarget=tube-6502; -mmode/-mshadow REJECTED (display
  host-owned); linker ceiling/stack-top defsym parameterisation.
  Rejected: bare-metal, &8000 code (lang ROM), &0800 stack (BASIC
  vars). WP3 implement next.
- M7 WP3 DISPATCHED (implementer, Basalt ses_d77277d2): tube-6502
  manifest + linker ceiling/stack-top parameterisation (model-b/
  master128 byte-identical regression required) + client startup w/
  OSBYTE &EA identity probe + driver target (-mmode/-mshadow rejected)
  + clock() OSWORD &01 client-ROM verification gate + tests (fit,
  oversized-fails-clearly, negative probe, B-Em boot, beebjit UNAV) +
  mandel7 cross-build vs 12,288 B + README (hard rule 6).
- M7 WP4 CHECKLIST recorded (docs/m7-plan.md): A1-A5 emulation-side +
  B1-B7 owner hardware (probes per map doc §4; M7 exit evidence;
  0006 PROPOSED->ACCEPTED at hw-verify).
- B-Em tube execution-evidence attempt DISPATCHED (emulator, Strata
  ses_d7726d52, non-gating): log/debugger/paste routes for a stdout-
  capturing tube boot run, or definitive UNAVAILABLE.
- M7 WP3 PARTIAL->RE-DISPATCHED (implementer ses_d77277d2, step budget;
  continuation ses same): DONE = ROM evidence scan CONCLUSIVE (OSWRCH
  &FFEE->Tube write $F962 BIT $FEF8 handshake; OSRDCH &FFE0->Tube read;
  OSBYTE &EA host-forwarded X=&FF; OSCLI host-forwarded; **clock()
  OSWORD &01 WORKS on client — generic host-forwarder, &01 param-len 0
  result-len 5 in BOTH extern 1.10 ($FCBC/$FCD0) + 1.20 ($FCB0/$FCC4);
  host &01 already hw-verified via mandel7 TIME; director byte-window
  spot-check consistent**; evidence artifacts/m7-tube/wp3/). lld: no
  .if conditionals (tested) -> stack placement = flexible .noinit in
  0xC000-0xF800 (enforces code+data+BSS <= 0x3000 + fixed 0x800 stack;
  deviation from literal 0006 pinning documented). Baseline hashes
  captured (/tmp/opencode/m7wp3/baseline/). manifest.txt COMPLETE;
  link.ld parameterised (__bbc_display_ceiling PROVIDE 0x7C00);
  tube-crt0.S COMPLETE (.init.060 &EA probe, driver-only linkage).
  REMAINING (re-dispatched): driver edits (6 items), memory-report
  tube branch (APPROVED in scope), manifest-check updates, tests/
  m7-tube/, bootstrap re-sync + byte-identity gate, suite subsets,
  README, commit. Build-system note: installed link.ld at
  build/toolchain/llvm-mos/mos-platform/bbc/lib/link.ld — bootstrap
  re-sync required before post-change verification.
- M7 WP3 COMPLETE (implementer commit 2d1ef9d, 11 files +933/-51;
  director spot-verified): tube-6502 build path — manifest (0006),
  link.ld __bbc_display_ceiling defsym, tube-crt0.S &EA identity probe
  (.init.060, target-gated), driver target (-mmode/-mshadow rejected
  w/ explanation; boot chain no MODE; --mode na), memory-report tube
  branch, tests/m7-tube runner. GATES: model-b/master128 BYTE-IDENTICAL
  vs pre-change baselines (bootstrap re-synced); m7-tube runner PASS;
  m1 subset + manifest checks PASS; rejections rc=2 verified.
  DIRECTOR CORRECTIONS (metric hygiene): (1) "mandel7 drift 5,832 B" =
  RAW-IMAGE size confusion — model-b MODE 4 runtime footprint is
  7,881 B UNCHANGED (0x1900..0x37c9, director rebuild); tube-6502
  mandel7 runtime footprint 7,971 B (0xC000..0xDF23) <= 12,288 code
  budget FITS (raw image 5,922 B — report had quoted the raw metric).
  (2) B-Em "rc=0 boot" WP1 record was a PIPE ARTIFACT (rc captured
  head, not b-em); recheck = rc=124 timeout on a still-running
  emulator (normal — not a crash); implementer's -help display-failure
  claim unresolved — emulator agent (ses_d7726d52) adjudicating.
  README applied by director (implementer permission-blocked; hard
  rule 6): status M7 IN PROGRESS + -mtarget=tube-6502 + tube bullet +
  example. Risks carried: stack float (lld no .if; 0x3000 enforced),
  &EA probe passes on Tube-equipped hosts even host-run (owner-confirm
  item), M4 neg-oversize LTO-fragile (tube leg used used-attr fixture).
- M7 WP4-A QA VERDICT + FIX + B-Em RESOLUTION (2026-12-18): qa
  (ses_d7711d72) independent verification — checks 1-6+8 PASS
  (m7-tube runner rc=0 all legs; byte-identity 2x match; rejections
  rc=2 x3; mandel7 tube 5,922 code/7,971 footprint <= 12,288/14,336
  FITS, stack 0xD722-0xDF22 in-window; probe structure + gating;
  manifest vs 0006 30/30; honesty audit). #7 FULL SUITE FAIL (D6
  gate): 4 legs fixture-stale vs new product surface — m4-build/
  m5-build asserted tube-6502 unknown (now valid), m5-shadow/m5-demo
  B2 scan tripped the new absolute __bbc_display_ceiling defsym.
  DIRECTOR FIXES (4 sites, intent preserved): tube-6502 rejection
  checks -> unknown-target rejection (-mtarget=bogus, "not a
  supported target"); B2 scans exclude type-A absolute symbols
  (__stack is type B, still scanned). Individual legs rc=0 x4.
  FIRST SUITE RERUN FAILED (m5-shadow/m5-demo same B2) — ROOT CAUSE:
  suite runs git-archive SNAPSHOT of committed HEAD (QA#8 harness);
  fixes were uncommitted. Committed BEFORE rerun (D6 clean-window
  discipline). B-Em FINAL (emulator ses_d7726d52, director-verified):
  tube support EXECUTION-VERIFIABLE headlessly (config tube=6,
  -debugtube -exec, runB: PC=&F800 trap, ROM byte-match, step-10
  advances, banner &F863, rc=0; artifacts/m7-tube/bem/VERDICT.md);
  -tx name-form is dead in fb059ce (main.c:277 + model.c:264 clobber)
  — director's earlier "boot no-crash" was tube-less (corrected);
  DISPLAY=:1 required (SDL_VIDEODRIVER ignored). Memory-map §4(d)/§7
  filled. Suite rerun in flight.
- M7 EMULATION-SIDE COMPLETE (2026-12-18): suite rerun (artifacts/
  m3/m3-suite-20261218-130245) = BASELINE PARITY with 0710 run —
  m4-build/m5-build/m5-shadow/m5-demo PASS (stale legs fixed),
  same four pre-existing recorded PARTIALs (m2-files, m2-exitbrk
  beebjit-injection UNAVAILABLE, m5-sideways beebjit boundary W3/X2,
  m5-adfs exit 3 — unchanged recorded states, NOT new; §9 recorded
  never masked). D6 gate satisfied (no WP3 regression; director
  retest — fixture-only change, suite = independent evidence; qa
  checks 1-6+8 already PASS). M7 status: WP1-WP3 DONE, WP4-A DONE
  (qa + B-Em resolved), WP4-B = owner hardware stage (PiTube
  Direct): probe sequence map doc §4 + m7-plan B1-B7; 0006 flips
  PROPOSED -> ACCEPTED + OWNER-HARDWARE-VERIFIED at completion.
- M7 WP4-B FIRST HARDWARE RUN (2026-12-18, owner photo): tube-hello
  on Master 128 + PiTube TUBE+DFS — banner "Acorn TUBE 6502 64K"
  (extern variant — open item (b) settled for this mode), "Acorn 1770
  DFS" (host filing system via Tube), *RUN HELLO -> "Hello from the
  6502 second processor!" -> clean return. PROVES client identity +
  filing-system load + exec-address encoding (&C000) + console output
  + &EA probe pass + exit via normal services. PENDING: mandel7
  tube run, PAGE/HIMEM/OSBYTE probes, negative test, other modes.
- M7 NEGATIVE TEST HARDWARE-PASSED (2026-12-18, owner photo): same
  hello.ssd, Tube absent — "Acorn MOS" boot, *RUN HELLO -> "BeebCC:
  no 6502 second processor (Tube absent)" -> clean return. &EA probe
  loud-failure via OSWRCH + exit (normal services), no silent host
  execution — PLAN §8 M7 negative requirement verified; m7-plan B7
  CLOSED. Both probe sides hardware-proven.
- mandel7 TUBE RUN FIRST ATTEMPT FAILED (2026-12-18, owner photo,
  kept §9): "Disc fault 10 at :0 02/06" — host-side DFS read fault
  (Error 199 format) on a mandel7 data sector during *RUN; Tube path
  worked (host DFS fault format; hello.ssd small-file path proven);
  image verified sound director-side (boot marker + dir entry +
  payload sectors) -> media/write-path suspect. Owner steps:
  re-copy + retry, different disc, *CAT, Tube-off comparison.
  Product status unchanged (emulation-side complete); mandel7 tube
  run PENDING hardware.
- mandel7 MODE SELF-SWITCH FIX (2026-12-18, director): owner mandel7.c
  lacked a self mode-switch — tube boot chain has NO MODE (host-owned
  display) -> owner's tube run rendered in host mode ("didn't change
  mode"). FIX: putchar(22); putchar(4) (VDU 22,4) before clock() —
  bench-variant pattern; idempotent model-b/master128. Rebuilds all
  FIT (tube 7,987 B sha256 1970aa6d; mb/m128 7,897 B). Disc-fault
  instability = media/drive (intermittent, size-dependent; first post-
  re-copy run loaded+ran -> load path exonerated pending clean-disc
  repro). Owner advised: different disc / head clean / *CAT.
- mandel7 tube ADF (2026-12-18, owner request): driver tube+.adl
  guard was manifest-governed rejection (filing_system != adfs) —
  fixed with tube EXCEPTION (client has no local FS; host provides;
  *RUN transfer FS-agnostic; Master ADFS-native D10 hw-verified);
  boot chain *ADFS*BASIC*RUN (no MODE — 0006 host-owned display).
  mandel7.adl 655,360 B sha256 5a350975 FITS 7,987 B, read-back
  passed. README + manifest updated. Bad-sector evidence recorded
  (same fault position :0 02/06 across two images = physical media;
  owner switching to ADF media).
- mandel7 TUBE RUN ACHIEVED + DIAGNOSIS CORRECTED (2026-12-18,
  owner): the Gotek "track-2 quirk" diagnosis was WRONG — owner
  power-cycled the drive unit (no fix), toggled the Gotek drive number
  (0/2<->1/3) -> drive 1 worked, drive 0 worked after toggle-back,
  mandel7.ssd RAN. Root cause = drive-unit/Gotek state (drive-0
  channel glitch, reset by toggle) — image always valid. Record
  corrected (owner-hardware-facts supersession entry). Lesson: owner
  hw = ground truth; don't over-theorize from layout (hello-vs-mandel7
  track correlation was coincidence). mandel7 render/TIME capture
  pending -> M7 exit evidence.
- mandel7 mode-no-change RESOLVED (2026-12-18, owner *INFO): owner's
  mandel7.ssd = 5,922 B (0x1722) = OLD image, no self-switch -> mode
  unchanged. VDU 22,4 via Tube owner-confirmed working (mechanism
  sound). Fix = recopy current image (5,938 B / 0x1732 / sha256
  1970aa6d). *INFO confirmed as file-info command (map-doc open item
  (e) resolved — UG *INF0 typo). Awaiting owner recopy + MODE 4 render
  photo -> M7 exit evidence + 0006 ACCEPTED/hw-verified.
- M7 CLOSED — NATIVE TUBE (2026-12-18, owner hardware exit evidence):
  mandel7 client-profile build (5,938 B, &C000) on Master 128 + PiTube
  Direct 3 MHz Tube via host DFS: MODE 4 self-switch (VDU 22,4 via
  OSWRCH-through-Tube) worked, 30x30 inverted render correct, TIME
  11320 ms (= old MODE 4 build's 11310 ms @ 3 MHz — client profile
  performs identically, +10 ms VDU overhead; cycle-bound scaling
  holds), ran to completion (clean return). M7 exit criterion (PLAN
  §8) MET: same C calculation local + named second processor; client
  identity (hello banner+message), output (render+TIME), return
  verified; clock() OSWORD &01 host-forwarder CONFIRMED on hw; exec
  encoding (&C000) + &EA probe CONFIRMED. 0006 -> ACCEPTED +
  OWNER-HARDWARE-VERIFIED (layout validated by execution; PAGE/HIMEM
  BASIC probe optional residual). README status M0-M7 CLOSED.
  FOLLOW-UP (PLAN §8): repeat M6 measurements for Tube target —
  wall-clock refs recorded (host 18000 / 3MHz 11320 / 4MHz 8490 / JIT
  360); cycle-accurate Tube UNAVAILABLE (emulator limitation).
  Optional residuals: other CoPro modes (65C102/JIT banners), PAGE/
  HIMEM probe. M8 (1.0 release) next per PLAN §8/§12.
- REFACTOR 0007 — DISC FORMAT TARGET-INDEPENDENT (2026-12-18, owner
  directive): "the machine target shouldn't limit the disc format the
  user can select" — ADFS/DFS not strictly Master/ADFS + BBC/DFS (Master
  uses both; fitted Model B can too). Decision 0007 + PLAN §3 amended.
  Driver: REMOVED the manifest-gated "cannot package ADFS" rejection
  (model-b .adl now valid); manifest filing_system = native/default
  descriptor, not a gate; model-b + .adl carries a non-native note
  (ADFS ROM + 1770 required). Boot chains format-driven (.adl => *ADFS);
  load/exec addresses stay target-driven (orthogonal). Tests:
  run-m5-4b.sh model-b+.adl rejection -> positive build+note (PASS x2),
  .ssd unchanged (PASS); manifest checks m1/m5/tube rc=0 (comment edits
  safe). README disc-defaults bullet updated (hard rule 6). Verified:
  model-b+.adl builds+note, master128+.ssd builds+explicit-DFS note,
  -mfs mismatch still rejected.
- 0007 REFACTOR VERIFIED + CLOSED (2026-12-18): first post-refactor
  suite FAIL was a FLAKY B-Em leg (m5-build E2 display-token capture,
  Hello=0 QUAL_OK=0 FAIL=0) — m5-build standalone rerun PASS (E2 tokens
  correct); $DISC = m51.ssd (master128, untouched by refactor). Full
  suite rerun (artifacts/m3/m3-suite-20261218-225722) = BASELINE
  PARITY: m5-build PASS, same four recorded PARTIALs (m2-files,
  m2-exitbrk, m5-sideways, m5-adfs), no FAILs, rc=3 PARTIAL. 0007
  (disc format target-independent) closed: driver + tests + README +
  PLAN §3 + decision 0007 committed/pushed; targeted m5-4b + manifest
  checks green. B-Em display-token leg noted environment-sensitive
  (flake, not regression).
- BEEBDISC PHASE 1 (decision 0008) IMPLEMENTED + VERIFIED (2026-12-18,
  owner directive): tools/beebdisc.py standalone DFS/ADFS disc package/
  management tool — blank/package/putfile/info/list/title/opt4; per-file
  .inf sidecars (mmb_utils format; 32-bit hex addresses, top-16-zero
  validation for 6502, legacy 4-digit zero-extend, Locked/CRC format-
  checked); !BOOT boot file (boot option 3); DFS SSD/DSD 40/80-track +
  ADFS S/M/L; NO MMB (owner: never used). Drives additive mkssd
  (--tracks, --boot-file, lock/dir specs) + mkadfs (--boot-file,
  blank-catalogue read); default builder bytes unchanged (golden
  sha256 I1/I4 match + byte-identity vs HEAD). Director spot-verified:
  run-beebdisc.sh 23/23 PASS rc=0; run-m5-4b 15/15 PASS rc=0; m3 leg
  registered (legs.conf scope m5-5). README beebdisc section + PLAN
  tools row added (implementer permission-blocked on README; director
  wrote). Emulator boot verification NOT performed (recorded
  UNAVAILABLE, m1-build precedent). Risks recorded: list BASIC header
  heuristic (strict validation, fails loudly); ADFS Lck column always
  L (mkadfs R+L convention); DSD 40-track exceeds beebjit 80-track
  loader assumption (emulator-side limitation, recorded not tested).
- TOOLCHAIN FACT (empirically verified 2026-12-18): llvm-mos INLINE
  ASSEMBLY SUPPORTED — pinned clang 24.0.0git (llvm-mos a40207a371b6,
  target mos-bbc): no-operand __asm__ OK; memory operands (=m/:m) OK;
  +=m in-out + i input OK; =r OK; =a OK with 8-bit char, rejected for
  16-bit int (A is 8-bit); o unsupported. Driver end-to-end (hello +
  inline asm via beebcc) builds FITS. Upstream documents it (llvm-mos
  wiki "C Inline Assembly"; Cloudflare-blocked from here). Evidence
  /tmp/opencode/asmtest/ (t.c-t4.c, hello_ia.bin).
- LIB INVENTORY REPORT (2026-12-19, owner request): docs/lib-inventory.md
  — standard-library availability map: llvm-nm inventory of the pinned
  archives (libc-bbc 472 / libcrt0-bbc 15 / libcrt-common 138 /
  builtins 88 symbols) + header surface + BeebCC-provided layer;
  cross-ref M2 runtime audit (87 routines) + feature-table costs.
  USABLE: mem/str (strncat deviation recorded), printf family (4,927 B),
  integer parsing (atoi/atol/atoll/strtol family; atof/strtod ABSENT),
  utoa/itoa gap-fill, ctype, wider-arith (2,888 B), FP IEEE baseline
  (13,423 B — §13.1 modular runtime replaces), VLA, clock(), MOS
  bindings (ABI §6), setjmp/signal/qsort/rand (present, UNVERIFIED).
  GAPS: __getchar console input (HIGH — platform getchar.c gap-fill
  candidate), stdio file syscalls (UNLINKABLE; MOS osfile/osgbp
  bindings exist — adaptation candidate), FP parsing (FP-coupled),
  libm math (math.h declares fmin/fmax only), wall-clock time()
  (Master RTC), wchar/locale (headers only), atomics (backend
  UNAVAILABLE), heap (by design). Commit pending suite verdict (D6).
- PLAN §13.2 TUBE IPC (2026-12-19, owner directive): client→host
  launch + concurrent-program IPC over the Tube. Evidence recorded
  (MRM §12): host regs &FEE0-&FEE7 / client &FEF8-&FEFF; R3+R4 =
  "high-speed protocols by claiming the Tube" (R3DATA bi-directional
  + host two-byte mode, R4DATA control: H°P action byte → parasite
  IRQ / P°H block-transfer control; M/J bits = parasite NMI/IRQ);
  R1/R2 remain MOS-owned (OSWRCH param FIFO + ESCAPE / MOS command
  data); host claim/release &0406 (&C0|ID / &80|ID; &F = independent
  manufacturer, NAUG §18.8); host = polling (Q-bit host IRQ "not
  used"); P bit = parasite reset (hung-client recovery); 0006
  never-touch applies to MOS-managed clients — IPC client layer =
  separate contract, new decision record required pre-implementation.
  Design: tube-host + tube-client libs; half-duplex request/response
  default (full-duplex extension); bounded buffers, timeouts,
  absence detection (OSBYTE &EA / claim failure). 5 open items
  (MRM parasite-protocol extraction, 65tube R3/R4 behaviour, MOS
  claim/session interaction, host OSHWM/workspace, client NMI/IRQ
  discipline under 0006). Phases P0-P4 (post-1.0). §13 row 3
  cross-ref added. Commit pending suite verdict (D6).
- M8 PREP SKELETON (2026-12-19, owner: "get as much ready as you can
  while waiting"): docs/m8-plan.md — WP1-WP5 (support matrix +
  labelling / ABI-SPEC freeze gate / versioning+distribution / release
  evidence / docs+ceremony) + §12 criteria mapping + current-state
  inventory. Evidence found while prepping: 0004-m2-abi-freeze.md
  EXISTS -> ABI.md DRAFT/PRE-FREEZE header stale (WP2 update); live
  [P] row = SPEC §2:51 page-one stack budget (M6 deferral — verify
  stack reports landed); Makefile bench+release-check deferred
  (wire in WP3/WP4); NO git tags; NO LICENSE file (§12 gap — owner
  decision); install.sh offline-ready (M4). 6 open owner decisions
  listed in the plan (model-b labelling, version/tag, distribution
  format, PARTIAL disposition, LICENSE, tube variants). No release
  work started; awaiting go-ahead.
- PLAN §13.3 16KB ROM IMAGE SUPPORT (2026-12-19, owner directive):
  compile correctly formatted 16KB ROM images — uses: runtime to
  sideways RAM/EEPROM, own languages in C. Design sketch:
  tools/mkrom.py (builder + read-back gate, mkssd/mkadfs pattern) +
  driver output mode (-o FILE.rom or -mrom — Phase 0 canonical
  spelling, §2:39) + ROM-profile linker config (sibling of link.ld,
  target-independent per 0007). Phase 0 evidence (§14 discipline — no
  byte layout from memory): NAUG/UG ch11/MRM image format (header
  offsets: title/init-entry/status bytes), emulator ROM loaders
  (beebjit roms/, B-Em config), beebasm conventions, owner hardware
  config (Master sideways RAM = M5 API OSBYTE &44/&45 +
  bbc-sideways.c; sockets; EEPROM). Sideways-RAM recipe via existing
  M5 API; EEPROM = image-level only. Language ROM in C = Phase 3
  (ambitious sub-project, separate scoping; MRM language contract).
  Phases P0-P3. §13 row 6 added. Commit pending suite verdict (D6).
- PLAN OWNER REFINEMENTS (2026-12-19, 5 items, no implementation code):
  (1) §13.1.3/§13.1.4 Phase 0 LTO override probe — -flto explicit
  (platform default); risk documented: LTO may synthesise libcall
  refs after archive scanning -> Phase 0 verifies libfp.a override
  under -flto AND -fno-lto, else linker ordering / symbol retention.
  (2) §13.1.2 mant_r 7->8 B (carry-out/remainder headroom for 53-bit
  double mul/div); offsets shift_n +33/round_f +34/tmp +35..+36; total
  36->37 B (48 B ceiling holds). (3) §13.1.2 non-reentrancy contract:
  __fp_scratch strictly non-reentrant; FP in IRQ/event routines
  forbidden unless handler saves/restores the window. (4) §13.1.6
  variadic promotion caveat: printf("%f", float) promotes ->
  __extendsfdf2 -> symbol-scan rejection BY DESIGN; float formatting
  under -mfp=float-only needs non-variadic helper (bbc_fmt_f32,
  Phase 1+ candidate) + lint flag. (5) Milestone status sync: top
  line -> Revision 3 / M0-M7 CLOSED / M8 next; §5 M1 checklist x8 +
  §7 M2 deliverables x6 checked off (evidence recorded); §12 stays
  open (M8); §11 first-task -> current task M8 + post-1.0 queue
  (§13.1-§13.3). Commit pending suite verdict (D6).
- SUITE m3-suite-20261218-234837: LEGS CLEAN (27/27: PASS 23, PARTIAL
  4 = recorded baseline m2-files/m2-exitbrk/m5-sideways/m5-adfs, FAIL
  0; beebdisc leg PASS 6.4s FIRST RUN) BUT **INTEGRITY VIOLATED ->
  VERDICT FAIL (rc=1)**: mid-run contamination — director doc edits
  (PLAN.md/progress/lib-inventory/m8-plan) + implementer getchar work
  (getchar.c/CMakeLists/rt-in fixtures + artifacts/m2/m2-rtin
  summaries) + bootstrap re-run (build/sdk-bbc libc.a/libcrt0.a) all
  landed DURING the D6 window. Leg verdicts trustworthy (snapshot
  legs; getchar additive, pulled only when referenced) but the run is
  INVALID per §9 honest record — the integrity check exists to catch
  exactly this. m2-runtime 865s vs 797s baseline (mid-run contention;
  PASS). CORRECTIVE PATH: commit staged work -> getchar emulator
  round (implementer, cleared now) -> clean-window suite rerun (NO
  edits/commits/bootstrap during the run).
- M8 OWNER DIRECTIVE (2026-12-19): 1.0.0 release must be FULLY
  DOCUMENTED + READY FOR PUBLIC USE; GitHub repo stays PRIVATE until
  explicit owner permission — publication (visibility change/GitHub
  release/announcements) is a separate gated step, never performed
  without it. m8-plan.md updated: WP5 publication-readiness standard
  (docs complete as-is, no TODOs/private paths/stale status), public-
  readiness audit (repo private, no copyrighted material committed,
  no hard-coded home dirs, clean-install green, checksums complete),
  gated publication line; LICENSE = hard prerequisite of public
  readiness (owner decision #5).
- LICENCE RECORD CORRECTION + COMPLIANCE AUDIT (2026-12-19, owner
  question "Isn't there an MIT licence for this project?"): YES —
  LICENCE file EXISTS (British spelling; standard MIT text,
  "Copyright (c) 2026 Scott Moore") + README tail pointer ("Licence:
  see LICENCE"). The earlier "no LICENSE file" claim (m8-plan
  decision #5 + progress + owner report) was a SCAN MISS (extension-
  less file; README pointer is a plain line, not a ## heading) —
  corrected: m8-plan decision #5 RESOLVED, WP5 licence line updated.
  Owner directive: "Add the MIT licence as long as everything in the
  repo is compliant with it, if so, add it and move on" — COMPLIANCE
  AUDIT PASSED: vendored toolchain/refs/MOSCallingConv.td =
  Apache-2.0-with-LLVM-exception, header preserved + attribution
  (toolchain/refs/README.md); no GPL code vendored (beebdisc matched
  mmb_utils FORMAT only, decision 0008); dependencies external-
  pinned (llvm-mos Apache-2.0-with-LLVM-exception; cc65-lineage
  headers live in toolchain, not the repo); references/ gitignored +
  hook-enforced. NOTHING TO ADD — MIT already in place; decision #5
  closed; WP5 notice audit (attribution completeness) remains.
- GETCHAR GAP-FILL COMPLETE + VERIFIED (2026-12-19, owner: "we need
  input"): platform targets/platform/bbc/getchar.c (__getchar ->
  osrdch tail-jmp &FFE0; NO-EOF contract — (unsigned char)char as
  int, 0x00 -> 0 not -1; libc fgets contract MEASURED from pinned
  SDK bitcode: no EOF branch, so no-EOF makes fgets well-defined) +
  CMakeLists wiring (clock.c precedent) + tests/m2/rt-in.c +
  run-m2-rtin.sh (G/Z/E/F phases, paced-stdin RS423) + legs.conf leg
  m2-rtin (runtime|m5-5|beebjit|180). EMULATOR ROUND PASS (run 5
  authoritative, m2-rtin-summary-5; runs 3/4 = harness bugs preserved
  per §9, never weakened): G round-trip 41 42 43; **NUL-via-RS423
  FIRST MEASUREMENT: 0 delivered, not EOF — 0x00-vs-EOF contract
  proven on target**; ESC pass-through (D2); fgets size-1 stop +
  CR-as-data. Both opt levels; NMOS/zp clean x2; images O0 2,966 /
  Os 1,366 B (~10 B __getchar in-image). Harness fact: beebjit
  serial_ula.c:282-285 rewrites stdin 0x0A->0x0D — fgets '\n' stop
  UNTESTABLE on beebjit terminal (documented; real-hardware
  candidate); keyboard path untestable (EMU#3). feature-table row
  GAP->PRESENT; README post-M7 addition note. Director spot-verify:
  runner rerun pending at commit time.
- M8 WP4 PARTIAL DISPOSITIONS LANDED (2026-12-19, qa read-only
  analysis, HEAD c9b1e33; persisted docs/m8-partial-dispositions.md):
  OVERALL = SHIP-WITH-DOCUMENTED-LIMITATIONS — m2-files (NAUG
  divergence, ADR 0003-adjudicated, MOS-generic-attributed), m2-
  exitbrk (beebjit injection-surface ceiling; contract from measured
  facts), m5-adfs (beebjit/B-Em !Boot gap; product hardware-verified
  D10 + two-stage recipe) = NO product defects. m5-sideways = benign
  on leg surface (W3/X2 proven inherent to DFS SRAM 1.04, 38/40,
  ≥&5000 workaround) BUT compatibility matrix must scope the surface
  to the proven small-transfer envelope + name D7 (silent all-zero
  read-back all lengths, crash N≥1024 under -master; real-hw untested
  — D-D load-bearing) as out-of-proven-surface. Fix-first candidate:
  ONLY if owner wants large transfers advertised (owner real-hw test
  is the load-bearing step). Optional m5-adfs II2 two-stage-recipe
  fix DEFERRED (minimize change surface pre-rerun; M8 stretch).
  QA UNVERIFIED flags recorded (9-vs-8 limitations count -> WP2
  records-sync; rerun pending; D7 real-hw open; D10 photos pending;
  FAIL-M wording superseded-not-updated; exitbrk B-Em side never run).
- §13.3 PHASE 0 EVIDENCE COMPLETE (2026-12-19, researcher hit step
  ceiling with evidence collected + unwritten; director transcribed +
  spot-verified NAUG 12665-12685 / MRM P1 10277-10300 anchors):
  docs/hardware/rom-image-format.md — paged ROM header (entry vectors/
  type flag/copyright offset/version/title/2nd-processor relocation
  address; **no checksum/status byte — GAP, PLAN §13.3 wording
  corrected**; OSBYTE &A4 + RFS data CRC = real mechanisms), ROMSEL/
  banking (MOS owns selection; Master socket map — IC27 vacant 16K),
  language-ROM contract (init A=&01 JMP no-return; workspace
  &400-&7FF + ZP &00-&8F; BRKV error path), emulator loaders (beebjit
  -rom/-swram/-terminal -headless; B-Em config-only; beebasm 1.10 =
  GAP no ROM output), sideways *SRLOAD recipe vs measured OSWORD &42
  pseudo-only constraint (reconciled in doc), D1 type-flag discrepancy
  recorded, [Q-OWNER] list (sockets/EEPROM programmer/phase-3 scope).
  ug.txt = 2nd-processor UG (BBC UG ch11 genuinely absent — GAP).
- VALID SUITE VERDICT BANKED (2026-12-19): m3-suite-20261219-004649
  — rc=3 baseline parity (28 legs: PASS 24, PARTIAL 4 = recorded
  baseline m2-files/m2-exitbrk/m5-sideways/m5-adfs, FAIL 0),
  integrity CLEAN (clean window held: zero writes during the run),
  beebdisc PASS 6.5s + m2-rtin PASS 121s (both green first suite
  exercise). M8 WP4 RC baseline.
- M8 WP2 LANDED (decision 0009): ABI.md header DRAFT/PRE-FREEZE ->
  FROZEN per 0004/0009; SPEC §2:51 deferral-target correction (M6
  delivered per-workload stack PEAKS, not the page-one BUDGET —
  known-unknown on the M3+ backlog; 1.0 claim excludes it per 0009);
  docs/decisions/0009-1.0-compat-claim-basis.md ACCEPTED (claim
  basis = 0004 freeze + known-unknowns ledger; exclusions: stack
  budget, injection-verified interrupts, NAUG blanket divergences
  (ADR 0003), large sideways transfers (D7)). RECORDS SYNC (correction
  note, history not rewritten): 0004 limitations = 8 bullets (the
  earlier "9 recorded limitations" was off-by-one); stdio input-side
  GAP limitation CLOSED 2026-12-19 by the rt-in gap-fill.
- M8 WP3 DISPATCHED (implementer): driver --version 1.0.0 + pins,
  Makefile bench + release-check wiring, tools/mkrelease.py release
  manifest, fast tests. Suite-leg wiring = director decision after
  report.
- M8 WP1 LANDED (decision 0010): docs/m8-support-matrix.md + 0010
  ACCEPTED — model-b EXPERIMENTAL (§12: emulator-only, owner hw
  impossible; community run = post-release upgrade candidate);
  master128 + tube-6502 QUALIFIED (owner hw M5/M7/D10); tube variants
  advertised with M7 evidence levels (6502 3MHz cycle-measured;
  65C102 4MHz wall; JIT wall 360ms, cycle-accurate UNAVAILABLE);
  sideways scoping per qa (small-transfer envelope proven; large
  transfers D7 out-of-proven-surface); compat basis = 0009;
  publication gate recorded (repo PRIVATE until owner permission).
  README status line updated (hard rule 6). Owner-morning overrides
  possible: model-b label, large-transfer advertising, variants.
- M8 WP5 DOCS LANDED (2026-12-19, director): docs/memory-guide.md
  (load bases/capacities per profile+mode, ZP contract &70-&8F +
  NAUG §2.10 standalone option, stacks (hw &0100-&01FF + SW 3 B/frame
  + heap disabled), tube 0006 map, reporting/checks, FP scratch
  post-1.0 note) + docs/troubleshooting.md (symptom-first: setup/
  doctor/hooks, by-design build failures, runtime behaviours (tube
  absent, Gotek toggle, B-Em flake, beebjit !Boot gap, strncat,
  atomics, stdio files, getchar blocking), suite semantics (rc=3
  PARTIAL, integrity VIOLATED = D6 mid-run writes, replay), doc map).
  Migration policy = first-release N/A (release-notes line at RC).
  WP4 evidence doc + release notes = RC pass (after WP3 tooling).
- M8 WP5 release notes DRAFTED (docs/release-notes-1.0.0.md,
  [RC-FILL] markers for tag SHA + release-check verdict + manifest
  summary — completed at the RC pass): support matrix (0010) +
  compat basis (0009) + highlights + known-limitations ledger +
  migration N/A + reproduction. Publication gate is internal (m8-plan/
  progress) — release notes stay publication-ready.
- M8 WP4 EVIDENCE MAP (docs/m8-release-evidence.md): §12 criteria
  1/2/3/6 DONE (matrix, suite 20261219-004649 + dispositions, owner
  hw M5/M7/D10, bench/memory/repro docs); 4/5 RC-FILL (two-clean-
  build via release-check; manifest + tag via WP3 tooling). RC
  sequence recorded: release-check full -> manifest -> RC-FILL
  slots + release notes -> commit -> tag v1.0.0 -> push (PRIVATE;
  publication gated). Night state: WP1/WP2/WP5 committed; WP3
  implementer running; WP4/RC pending WP3.
- M8 WP3 LANDED + VERIFIED (2026-12-19, implementer; director
  spot-verify: runner rc=0, --version exact, make -n sound): driver
  version home BEEBCC_VERSION="1.0.0" (ONE place) + --version (pins
  from pins.md; degraded path = explicit mirror note, §3:78);
  Makefile VERSION mirror + bench target (WORKLOADS knob) +
  release-check target (version->doctor->bootstrap->smoke->test
  (m4-3 install legs)->manifest; RELEASE_FULL=1 escalates to --all;
  per-leg logs build/release-check-<stamp>/); tools/mkrelease.py
  sha256 manifest (git ls-files basis 379 files, sha256sum -c
  compatible, --check set-equality both directions, refuse-on-mirror);
  tests/m8/run-m8-release.sh 11 checks PASS x2 (negative controls;
  m4-3 scope = m4-install + m4-clean-install only — implementer's
  "2h test leg" estimate was over-cautious, fast path is seconds).
  m8-release leg WIRED (legs.conf, infra|m5-5|none|60|build/m8-leg).
  README make-targets + --version updated (hard rule 6). Risks
  recorded: implementer permission mismatch on root Makefile (applied
  via shell under brief grant — disclosed; framework files untouched;
  add Makefile to implementer perms if edits recur); make help
  cosmetic double-escape (pre-existing); read_pins regexes assume
  pins.md shape (loud degradation). Full release-check end-to-end =
  director RC act (next).
- M8 RC PREP: release-check test-leg REMOVED (design fix). The
  wrapper's own log writes (build/release-check-*, build/smoke-*) trip
  the embedded suite's D6 integrity check -> a nested suite run would
  be self-contaminated and always FAIL. release-check is now the fast
  offline gate (version->doctor->bootstrap->smoke->manifest); suite
  correctness = dedicated D6 clean-window run (separate gate). Dead
  RELEASE_FULL/RF/TE plumbing + stale help/README removed; tests/m8 F2
  updated (suite deliberately absent, doctor+manifest wired). Verified:
  make release-check VERDICT PASS rc 0; tests/m8 runner 11/11 PASS
  (F2 "suite deliberately absent"). RC next: clean-window full-suite
  rerun (29 legs incl. new m8-release) on the final tree -> RC-FILL
  slots -> manifest -> tag v1.0.0 -> push (PRIVATE; gated).
- M8 RC VERDICT BANKED (2026-12-19): RC suite m3-suite-20261219-015406
  (HEAD ea158b0, tree clean, clean window held) — 29 legs: 24 PASS,
  5 PARTIAL, 0 FAIL, integrity CLEAN. 4 baseline PARTIALs (m2-files/
  m2-exitbrk/m5-sideways/m5-adfs) + NEW m8-release PARTIAL (0 failed;
  manifest checks C/D/E are git ls-files-based and the suite runs
  runners in a git-less snapshot -> UNAVAILABLE by design, §9 recorded
  never masked; manifest tool verified standalone 11/11 + mkrelease.py
  --check at RC). release-check fast gate VERDICT PASS (test-leg removed
  — wrapper self-contamination; suite = dedicated D6 run). RC-FILL slots
  filled (release notes + evidence map): tag v1.0.0 + manifest 381 files
  + verdicts. Tagged tree = suite tree + docs-only RC fill (product
  surface identical). Repo stays PRIVATE (publication gated).
- M8 / 1.0.0 RELEASE CUT (2026-12-19, RC ceremony complete): tag
  v1.0.0 (annotated) on 0a937ac, pushed. Manifest regenerated on the
  release tree: 381 files, commit 0a937ac1 clean, mkrelease.py --check
  VERDICT PASS (0 mismatches/added/removed). release-check VERDICT PASS.
  RC suite m3-suite-20261219-015406: 29 legs, 24 PASS / 5 PARTIAL /
  0 FAIL, integrity clean. Tagged tree = suite tree (ea158b0) +
  docs-only RC fill + this post-tag README status/progress metadata
  (product surface identical). Repo PRIVATE — publication gated (owner
  directive 2026-12-19; decision 0010 §6). M8 WPs 1-5 + RC all closed.
  Morning report: owner-decision list (model-b label, large-transfer
  fix-first, §2:51 conversion, publication permission, D10 photos, D7
  real-hw test). Post-1.0 backlog: §13.1 FP (planning only), §13.2
  Tube IPC, §13.3 ROM images (Phase 0 evidence landed).
- POST-1.0 BACKLOG §13.2 LANDED (planning, 2026-12-19): decision
  0011 Tube IPC client register-access contract ACCEPTED (contract
  only; implementation gated on Phase 0 evidence + owner go-ahead per
  PLAN:298/§13.2). Two disjoint contracts by program layer: 0006
  NEVER-touch UNCHANGED for MOS-managed clients; IPC client layer gets
  a narrower contract (R3 data + R4 control only, R1/R2 MOS-owned;
  parasite-protocol discipline; OSBYTE &EA identity precondition; host
  claim ID &F + polling). Semantics: bounded buffers, half-duplex
  default, timeouts + P-bit reset, RPC optional. Phase 0 open items
  (MRM parasite extraction, PiTube R3/R4, MOS claim interaction,
  OSHWM, NMI/IRQ discipline) recorded — not substituted by 0011.
- OVERNIGHT CLOSE (2026-12-19): sequence complete — getchar gap-fill,
  clean-window suite reruns (baseline + RC), M8 (1.0 release) WPs 1-5 +
  RC (tag v1.0.0 on 0a937ac), post-1.0 backlog: §13.2 decision 0011
  (Tube IPC register-access contract, ACCEPTED-contract only). Post-1.0
  remaining: §13.1 FP Phase 0 evidence (scoped — libcall enumeration /
  ABI slot measurement / per-helper cost are clean measurement; the
  libfp.a LTO-override verification + ZP-safe-subset probe have a
  scoping subtlety [stub-vs-existing-builtins] best confirmed before
  execution); §13.3 ROM images Phase 0 evidence LANDED
  (rom-image-format.md), implementation BLOCKED on [Q-OWNER] (sockets /
  EEPROM programmer / status-byte concept resolved / language-ROM
  scope). Director holding pending owner direction (release publication
  gated; FP Phase 0 scope; §13.3 [Q-OWNER]).
- §13.3 UNBLOCKED (owner, 2026-12-19): banking config supplied —
  Master 128 = 4 sideways RAM (banks 4-7) + 4 banked ROM via 2
  cartridge slots (banks 0-3) = 8 banks. Requirement: build a valid
  BANK-AGNOSTIC 16K image placeable in ANY bank via *SRLOAD (bank =
  build/run-time choice). Recorded (owner-hardware-facts §13.3 +
  rom-image-format [Q-OWNER] #1/#2 resolved). Decision 0012 ACCEPTED
  (§13.3 Phase 1 scope: bank-agnostic image, *SRLOAD/absolute deploy,
  -o FILE.rom spelling, ROM-profile linker config &8000+header,
  generic-image-first, beebjit/B-Em + read-back verification). Phase 1
  DISPATCHED (implementer). Phase 3 language-ROM scope stays open.
- FP §13.1 PHASE 0 SCOPED (owner Plan A, 2026-12-19): stub libfp.a
  authorized as Phase 0 evidence (minimal throwaway, 1-3 FP symbols
  e.g. __addsf3, distinguishable impl, NO FP algorithm — linkage-
  mechanism test only; owner "no implementation code" constraint
  respected). docs/fp-phase0-evidence.md drafted (6 evidence items:
  libcall enumeration, ABI slots, OVERRIDE-PRECEDENCE -flto/-fno-lto,
  per-helper cost, Mode-ZP safe-subset, scratch freeze; budgets
  :498-501). BUILD/MEASURE QUEUED for implementer dispatch as a WAVE
  after §13.3 (disjoint-trees + Basalt ≤2 owner policy — §13.3
  implementer owns tools/driver/tests/lib/crt/build now). Decision
  record 0013 to be drafted once measurements land.
- §13.3 P1 CORE VERIFIED + COMMITTED (2026-12-19, implementer hit step
  ceiling; director spot-verified): tools/mkrom.py (bank-agnostic 16KB
  paged-ROM builder, NAUG §17.1 header, build/read/offset + auto
  read-back gate; director spot-check: 16384 B image, READ VERDICT OK,
  field->NUL->"(C verified, copyright defaults to LICENCE holder) +
  4 negative gates fail loudly) + tests/rom/svc-hello.S (service &04
  matches *BCC, emits "BEEBCC ROM P1 OK", NMOS-clean) +
  targets/platform/bbc/link-rom.ld (ROM-profile linker config).
  **BEEBJIT PROOF (end-to-end)**: -master -rom 8 romtest.rom -> *ROMS
  "ROM 8 ROMTEST 01" (MOS 3.20 PARSED THE HEADER) + *BCC "BEEBCC ROM
  P1 OK" (service entry emitted via OSWRCH). Owner core requirement
  MET: valid bank-agnostic 16K image + OSWRCH emission + trigger
  documented. beebjit swram staging = MEASURED emulator limitation
  (power-on reset zeroes swram buffers; not an image defect). B-Em =
  UNAVAILABLE (§9 recorded not passed: handler never entered rom08/
  rom04 any disc format; root-caused to page_rom slot-mapping
  hypothesis, unconfirmed; beebjit evidence satisfies the core ask).
  b-em.cfg restored (cleanup done). Driver -o FILE.rom + run-rom1.sh
  runner = completion wave (dispatched; design settled).
- §13.3 P1 DRIVER INTEGRATION VERIFIED + COMMITTED (2026-12-19, second
  implementer hit step ceiling; director spot-verified): driver/beebcc.py
  `-o FILE.rom` (accept .rom, reject -mfs, title=stem.upper, payload base
  via `import mkrom` header_layout SINGLE SOURCE, stage link-rom.ld as
  shadow link.ld + -Wl,-L, defsyms load_base=0x8000+off/ceiling=0xC000,
  memory report SKIPPED = recorded deviation (ROM window outside manifest
  main-RAM; extent via lld region + mkrom read gate), mkrom build + separate
  read gate, stale-output discipline). Director spot-check: minimal C ->
  16384 B image, READ VERDICT OK, artifacts .rom/.img/.elf/.map promoted.
  **BEEBJIT ROOT-CAUSE (recorded)**: writes to a ROM-socket bank (-rom N)
  go to a dummy backing store (discarded; bbc.c bbc_do_master_ram_write
  honors sideways-RAM banks only) — a C program's software stack sits
  inside &8000-&BFFF, so socket-8 C execution drops stack writes (svc-hello
  pure-asm fixture unaffected). Sideways RAM (*SRLOAD — owner deployment
  path, 0012 §2) IS writable in beebjit -> the *SRLOAD route is the
  authoritative C-image emit proof; socket 8 still proves header parse
  (*ROMS title). REMAINING (third wave): tests/rom/run-rom1.sh + integration
  proof runs (socket-8 title + svc-hello emit + *SRLOAD C emit) + B-Em
  UNAVAILABLE record.
- §13.3 TYPE-FLAG BUG FOUND + FIXED (2026-12-19, via third
  implementer's non-reproduction report — correctly flagged, not
  fabricated): the recorded *BCC emit proof did NOT reproduce from a
  fresh mkrom build. Director diagnosis: original romtest.rom used
  type 0x82 (works); a rebuild with mkrom DEFAULT_TYPE=0x02 gave "Bad
  command". Patch experiment (same image, type byte only): 0x02 -> "Bad
  command", 0x82 -> "BEEBCC ROM P1 OK" — bit 7 gates command offers.
  ROOT CAUSE (NAUG §17.1.3:12745-12746): "Bit 7 indicates a ROM has a
  service entry. All ROMs should have this bit set." mkrom DEFAULT_TYPE=2
  (0x02) contradicted its own docstring (line 23: "real service ROMs
  measure 0x82"). FIX: DEFAULT_TYPE = 0x82 (bit7|2). VERIFIED
  end-to-end: rebuilt svc-hello.S (111 B identical) -> mkrom 0x82 ->
  beebjit *BCC "BEEBCC ROM P1 OK". Committed fixture was always correct;
  the default was the bug. Also corrected rom-image-format.md line 28
  (bit 7 = service entry, bit 6 = language — was mis-stated) + recorded
  the NAUG-internal bit6/bit7 language conflict in D1 (§17.1.3 bit6 vs
  §17.6.9 &A4 bit7; measurement: bit7 load-bearing for service ROMs).
  THIRD-WAVE RUNNER (run-rom1.sh) still pending (step ceiling) — next.
- §13.3 P1 RUNNER COMPLETE + rom1 LEG WIRED (2026-12-19, director wrote
  run-rom1.sh inline after 3 implementer step-ceiling hits; recipe
  empirically validated first): tests/rom/run-rom1.sh — (a) svc-hello
  assemble + mkrom build/read-back; (b) 4 negative gates fail loudly;
  (c) NMOS allowlist scan (run-m1 --no-show-raw-insn method); (d) beebjit
  socket-8 proof (*ROMS title + service OSWRCH emit); (e) driver -o
  FILE.rom; (f) B-Em UNAVAILABLE (recorded). Fixed a relative-path bug
  (beebjit cwd vs $RUN — normalised $RUN absolute). Runner verdict:
  0 failed, B-Em UNAVAILABLE -> PARTIAL rc 1 (§9 honest). rom1 leg wired
  (legs.conf: infra|m5-5|beebjit|240|build/rom1-leg|RUNNER VERDICT:|
  standard|ROM1_RUN=build/rom1-leg). Suite now 30 legs. §13.3 P1 core
  COMPLETE: mkrom (type-0x82 fix) + fixture + driver integration +
  beebjit proof + runner + leg. *SRLOAD C-emit beebjit proof = documented
  follow-up (swram staging limitation; owner-hw authoritative). FP
  Phase 0 dispatches next (wave — trees now free).
- FP §13.1 PHASE 0 P1 MEASURED + VERIFIED (2026-12-19, implementer hit
  step ceiling; director re-verified the load-bearing items): P1-1
  libcall enumeration — 36 symbols frozen (director: compile probe +
  nm = exactly 36, identical -O0/-O2/-Os; P1 float core 14 / P2 double+
  conv 20 / shared di 2; no __negsf2/__negdf2 (inlined eor #128); no
  unordered forms). P1-2 OVERRIDE PRECEDENCE (the LTO caveat) —
  archive precedence via USER-POSITION ordering (libfp.a before
  platform libs) wins __addsf3 under BOTH -flto AND -fno-lto (vA/vB
  maps + marker bytes; control vC = libcrt.a 706 B); fallbacks
  -Wl,-u / --whole-archive viable not required; KEY: libcrt.a C members
  are bitcode (LTO IR), asm members plain ELF. P1-3 per-phase cost
  deltas measured (per-helper bitcode costs partial). P2-4 ABI / P2-5
  ZP-subset / P2-6 scratch-freeze NOT STARTED (follow-up wave).
  tests/fp/ fixtures committed (probe-libcalls.c, stub-addsf3.S Plan A
  marker, cost-*.c, run-phase0.sh). docs/fp-phase0-evidence.md filled
  (P1) + decision 0013 drafted (P1 frozen; P2 pending). NO FP runtime
  code (owner constraint held — stub is a linkage test only).
- FP §13.1 PHASE 0 P2 WAVE COMPLETE + VERIFIED (2026-12-19, implementer
  hit step ceiling; director re-verified all load-bearing claims):
  P2-4 ABI rows MEASURED — uint64-shaped return = A/X/__rc2..__rc7
  REGISTER form (no pointer/sret); KEY AMENDMENT to PLAN:383: boundary
  double is SCALARIZED like libcalls (the >=5B pointer/sret rule is
  aggregate-only: struct-by-value arg / struct return >=5B); director
  cross-checked vs frozen ABI.md:50/66 (uint64 = register form) —
  consistent. P2-6 scratch freeze — 37 B FROZEN, Mode RAM .bss, 48 B
  ceiling 11 B spare, mant_r 8 B carry headroom (check-scratch-layout.py
  director re-run: 4x OK). P1-3 remainder — per-helper in-image costs
  extracted (map-helper-costs.py director re-run: reproducible); p1-cmp
  lesf2/eqsf2/ltsf2/nesf2 MERGED 345 B shared (must stay compact for
  <=96 B budget); __fe_getround 3 B watch item. P2-5 ZP safe-subset —
  STATIC done (all &0-&6F, contract-gated; NAUG §2.10/§6.6.1 + link.ld
  cross-check); dynamic beebjit probe DESIGNED NOT EXECUTED — deferred,
  recorded not passed (§9); not a Phase 1 blocker (frozen placement =
  Mode RAM). Decision 0013 finalized (P1+P2 ACCEPTED; toolchain pin
  clang 24 llvm-mos a40207a3). Phase 0 exit evidence (PLAN:490)
  COMPLETE. tests/fp/ P2 fixtures committed (abi-probe.c, abi-callers.c,
  map-helper-costs.py, check-scratch-layout.py). NO FP runtime code
  (owner constraint held). Next: Phase 1 scoping is an owner call;
  morning report pending.
- beebcc + beebdisc BARE-COMMAND LAUNCHERS (2026-12-19, owner request):
  bin/beebcc + bin/beebdisc — location-resolving POSIX-sh launchers that
  exec driver/beebcc.py / tools/beebdisc.py (work from checkout AND
  installed tree). install.sh: bin/ launchers + tools/beebdisc.py +
  tools/mkadfs.py added to the D1 set (beebdisc resolves its builders
  relative to __file__ — the install tree must carry them; found + fixed
  during verification: first install left bin/beebdisc dangling).
  QUICKSTART layout/first-builds/uninstall updated (bin/ entry; rm -rf +
  M8 greps intact). README: usage block + examples -> beebcc/beebdisc +
  PATH note; FILE.rom added to -o surface (README-currency gap from the
  §13.3 driver commit, hard rule 6). Makefile smoke -> ./bin/beebcc
  (dogfood). m4-3 leg required list 21 -> 25. Suite runners keep
  path-explicit python3 invocations (snapshot determinism — PATH
  independence is the suite contract). VERIFIED: temp-prefix install +
  both commands run from <prefix>/bin/ (beebdisc blank/info OK, beebcc
  build 102,400 B ssd); m4-3 leg PASS (25 paths); beebdisc leg PASS;
  make release-check PASS (smoke via ./bin/beebcc; manifest leg OK).
  Full 30-leg suite (m3-suite-20261219-093027): 23 PASS / 6 PARTIAL /
  1 FAIL — m5-shadow D-asm FAIL (B-Em &3000 zeros; beebjit passes:
  bjj=1 bem=0 divergence; same binary both emulators -> B-Em-side, not
  a build/driver regression — driver diff since tag is ROM-path only;
  repro pending).
- m5-shadow FLAKE CONFIRMED + RECORDED (2026-12-19): suite run
  m3-suite-20261219-093027 D2 SHASM FAIL (&3000 = 00x16, screen tokens
  zero) — standalone repro (M53_RUN=/tmp/opencode/m53-repro-1) PASSES
  all sections (D-main + D-asm + E; &3000 pattern 5A..5D present, AC=18:1,
  ASM OK:1). Same binary passes beebjit within the FAILED run -> build/
  disc fine; transient B-Em execution/dump timing under suite load.
  Failure case PRESERVED (§4); not chased unless it recurs (next suite
  run is the escalation trigger). Suite state: 23 PASS / 6 PARTIAL /
  1 FAIL(flake, repro'd) — no real regression since RC.
- §13.3 PHASE 3 SCOPED (2026-12-19, owner decisions): tooling ONLY —
  BeebCC builds the tools for end users to construct ROM images from C;
  language implementation up to them. Correctly formatted image works
  in sideways RAM AND EEPROM/socket; edge case: image using its own
  &8000-&BFFF as working storage -> SIDEWAYS RAM ONLY (documented).
  Emulator first; no hardware testing currently. Decision 0014 drafted
  (scope boundary + WP1 contract extraction / WP2 emulator probes /
  WP3 tooling deltas). mkrom status: --lang-entry exists, DEFAULT_TYPE
  0x82 has no bit-6 (is-a-language) logic — WP3 delta. Researcher
  dispatched (WP1: language-processor contract -> docs/hardware/
  language-rom-contract.md; Strata confirmed up).

## External code review — Wave 1 (P0) — 2026-12-19 (director inline; owner directive)

External review executed per AGENTS.md/PLAN §9 (claims verified against
code BEFORE fixing; evidence below).

- **1.1 Tube startup probe (targets/tube-6502/tube-crt0.S)**: VERIFIED —
  `lda #$EA; ldx #$00; sta __rc2` stored A=$EA as Y (comment claimed 0).
  FIX: `stx __rc2` (Y=0 per documented osbyte ABI). &EA is read-only
  presence query (Y not consumed — MEASURED: probe passed on Tube hosts
  WITH the bug present, M7 WP3). CAUSALITY TEST: B-Em tube-boot timeout
  (rc=124) reproduced with OLD code (revert test) -> environmental, NOT
  fix-caused. m7-tube sections A-H clean (structural + NMOS); B-Em tube
  boot timeout = pre-existing environmental (B-Em shadow works — m5-3
  both emulators PASS — so B-Em itself healthy; tube-boot-specific,
  UNRESOLVED, owner-flagged; m7-tube is not a suite leg).
- **1.2 ACCCON RMW + MOS-version gate (lib/src/bbc-shadow.c)**: VERIFIED —
  unprotected RMW on &FE34 both helpers; mode_on trusted &EF (MOS 1.20
  returns 0 -> false ON). FIX: PHP/SEI...PLP guards (volatile + memory
  clobber; NMOS-legal; caller I-flag preserved; no callees — switching
  constraint holds); mode_on gated on OSBYTE &00 X=1 version enum
  (tests/m2/verprob.c NAUG cite: X=3 = OS 3.2/3.5 Master; X<3 -> honest
  OFF). VERIFIED: m5-3 PASS — NMOS clean (no TRB/TSB), all symbols
  < &3000, __rc31=&8F, zp empty (review requirement), dynamic on BOTH
  emulators (D-main/D-asm PASS). Negative path (<3 MOS) untestable —
  beebjit/B-Em ship MOS 3.20 only (recorded).
- **1.3 mkrom CLI bounds + type byte (tools/mkrom.py)**: VERIFIED —
  8 options lacked bounds checks (IndexError); type always 0x82.
  FIX: val() bounds helper (clean die); type bits DERIVED from
  --service-entry/--lang-entry unless --type explicit (bit7 svc /
  bit6 lang; default 0x82 unchanged). Negative gates b5 (trailing
  option -> clean die, no traceback) + b6 (0x82/0x02/0xc2/0x99
  derivation) added to run-rom1.sh. rom1 ALL PASS (beebjit e2e).
- **1.4 Repo hygiene**: (a) root artifacts claim DID NOT REPRODUCE —
  never tracked, absent; defensive .gitignore patterns added (/*.elf
  /*.img /*.map /*.meta.json /*.adl /memory-report.json). (b) Personal
  paths scrubbed: 18 tracked files (literal personal home path) + m7-tube
  home default — runners now BEEBCC_BEM env-driven; 8 runners got
  early-unavailable guards (BEEBCC_BEM unset -> explicit UNAVAILABLE +
  exit 3 PARTIAL, §3:78/§9 — never a confusing "ROM missing: /roms/"
  FAIL); docs/placeholders (<bem-root>/<repo>/<vbcc-src>/<beebasm-root>).
  OWNER ENV NOTE: export BEEBCC_BEM=<b-em tree> (+ BEEBCC_BEM_ROOT for
  bench) to keep B-Em/borrowed-ROM legs green; unset => those sections
  UNAVAILABLE (recorded, not passed). README updated (env convention +
  BEEBCC_BEM_HOME typo fix). (c) tests/m5/sideways/ pruned: 28 scratch
  files (sd-dbg*, sd-recon* — unreferenced); kept sd-abs/sd-bound/
  sdprobe (m5-2-active/fixture). (d) mkrelease --check + release-check
  PASS (manifest regenerates per run — git ls-files basis).
- VERIFICATION SUMMARY: rom1 ALL PASS; m5-3 PASS (both emulators);
  m1-manifest/m1-build/m1-neg PASS; release-check PASS (5/5 legs,
  smoke via ./bin/beebcc); guard early-exit rc=3 verified. Host note:
  61/64 GB RAM used (LLM engines) — beebjit ASLR-bail false alarm traced
  to a RELATIVE M53_RUN knob (beebjit cwd = beebjit dir; abs knob fixes;
  runner normalization = follow-up, not wave-1 scope).

## External code review — Wave 2 (P1) — 2026-12-19 (director inline)

- **2.1 MOS vector-indirection claim — CORRECTED (per-ROM, disassembly-
  verified)**: review claim + repo claim BOTH partially wrong. Evidence:
  docs/hardware/mos-vector-table.md (bytes, both pinned ROMs). Verdicts:
  BYTEV (&20A) + WORDV (&20C) HONOURED at entry on BOTH ROMs (&FFF4/
  &FFF1 = JMP ($020A)/($020C)) — repo's "BYTEV NOT honoured" wrong as a
  MOS-dispatch claim (review right); GBPBV/FINDV/FILEV honoured on os12
  (JMP ($021A)/($021C)/($0212)), ABSOLUTE stubs on MOS 3.20 ($F9BE/
  $FA1B/$FA2A) — review's examples are os12 measurements, wrong for
  MOS 3.20. Corrected: mos.h (3 comments), bbc.S (5 comments), SPEC.md,
  launcher-design.md; ERRATA appended (frozen text preserved) to ABI.md
  + 0004. Launcher caveat survives reframed: wrappers do not INSPECT
  vector state. (Director scan bug caught mid-verification: checked 0xCC
  for JMP-indirect, opcode is 0x6C — first-pass "absolute" reads for
  &FFE0/&FFEE/&FFF4 were misdecoded; re-verified by byte.)
- **2.2 Stale docstrings/status — SYNCED**: driver docstring model-b
  ".adl rejected" -> "noted, not rejected (0007)" (runtime already noted
  — docstring was stale). README status date 2026-12-18 -> 2026-12-19 +
  post-1.0 paragraph (§13.3 P1 closed/0014, §13.1 P0 closed/0013, §13.2
  contract/0011, launchers, review waves). PLAN.md:298 "Current
  implementation task — M8" -> post-1.0 queue state (M0-M8 CLOSED,
  1.0.0 tagged).
- **2.3 getchar Escape — PROPOSAL ONLY (0015, PROPOSED — no code)**:
  review premise imprecise (repo evidence: escape flag &FF bit 7, &7D
  SETS / &7C CLEARS — not &7E; OSRDCH Escape behaviour UNDOCUMENTED
  [TBD-T] V5; D2 RS423 pass-through is the RS423 path). Options:
  (a) osrdch_ex+acknowledge REJECTED for now (no-EOF contract: no safe
  status value; measured C=0 valid path; undocumented mechanism);
  (b) KEEP + explicit caveat docs — RECOMMENDED now; (c) opt-in escape
  API — later, evidence-gated. Path: run designed [TBD-T] test, then
  owner/ADR call. NO frozen-contract change made.
- VERIFICATION: comment/doc-only changes — driver syntax OK, build
  healthy (102,400 B ssd, identical output); m2-rtin/getchar untouched.

## External code review — Wave 3 (P2) — in progress

- **3.2 Stack-size parameterization — COMPLETE (implementer + director
  verification)**: stack.S `.fill 2*1024` -> `#ifndef __bbc_stack_size /
  #define 0x800 / #endif` + `.fill __bbc_stack_size` (stack.S-idiomatic
  PROVIDE analogue; .fill cannot reference a linker symbol — verified);
  driver `-mstack-size=N` (STACK_SIZE_MIN=0x40, dec/0x-hex, duplicate +
  min/max validation; links stack.S with -D ONLY when the flag is given —
  default path uses the precompiled libc.a reserve). DIRECTOR VERIFIED:
  byte-identical default (4 hashes == pre-change baseline, pre AND post
  bootstrap); 0x400 map = single 0x400 reserve at 0x2238 (libc.a copy
  NOT extracted — no double-reserve); memory-report reflects actual size
  (1024 B override / 2048 B default); bootstrap re-run (libc.a rebuilt
  from new source); negatives rc=2 (abc/0/0x20/0x7000); m1 legs PASS
  (check-manifest.sh pattern updated director-side: parameterized
  reserve + default==stack.ram — stale-pattern fix, NOT weakened);
  usage line + README flag surface updated (hard rule 6).

- **3.4 EPROM-safe link-rom.ld (-mrom-workspace, decision 0016 option
  (a) ACCEPTED owner 2026-12-19) — COMPLETE (director inline)**: TWO
  staged scripts (lld rejects overlapping MEMORY regions — measured:
  default c_writeable=ramws-coinciding-with-ram errored ".text overlaps
  .bss" — so the default cannot be parameterised in one script):
  link-rom.ld = own-page default UNCHANGED (+ sibling note); NEW
  link-rom-ws.ld = ramws region (driver defsyms from the flag),
  c_writeable->ramws, .data LMA stays in window (c.ld AT>c_readonly),
  crt0 UNCHANGED (__copy_data memcpy(__data_start, __data_load_start,
  __data_size) — split makes the copy real; own-page LMA==VMA trivial).
  Driver -mrom-workspace=<base>:<size>: dec/0x, dup rejection, bounds
  (size >= 0x40, base >= 0x100 MOS/ZP floor, base+size <= 0x8000 window
  floor — literals = hardware paging, not mkrom header math), requires
  -o FILE.rom (die otherwise); NO flag + .rom -> LOUD sideways-only
  warning (0014 edge case; no silent default). Overflow die message now
  prints the ACTUAL failing region's bounds (ramws vs window).
  EVIDENCE: default .rom BYTE-IDENTICAL (9464d66d209f/a3618d21c3ea ==
  baseline) + warning; workspace build: map split (.text 0x8022 window,
  .data VMA 0x4000 workspace), initializer fixture PROVES LMA/VMA split
  (__data_load_start=0x811d window, __data_start=0x4000 workspace,
  bytes 3412 at payload offset 0x102 in the raw image), stack in
  workspace (stack_start 0x4012); negatives: disc+ws / overlap / badfmt
  / base-low / size-low all die loudly, too-small workspace -> §6:153
  ROM REJECTED with workspace bounds; rom1 runner e2/e3/e4a/e4b PASS
  (0 failed; PARTIAL = recorded B-Em gap only); m1 legs PASS; manifest
  PASS (link-rom-ws.ld tracked post-commit); usage+docstring+README
  updated (rule 6).

## §13.3 Phase 3 WP1 — language-ROM contract extraction — COMPLETE (2026-12-19)

- docs/hardware/language-rom-contract.md WRITTEN (researcher, re-dispatched
  write-only after step-ceiling) + DIRECTOR REVIEW ACCEPT: citations
  spot-checked against references/ (NAUG §17.6.2:14633+ OSBYTE &8E via
  &FFF4/JMP ($020A) — ties to wave-2 BYTEV erratum; NAUG:13264+ service
  &04; MRM P1:10326 bit-6) — all verified. KEY NEGATIVE FINDING recorded:
  page-2 eval/edit/run/escape hook vectors NOT in the local reference set
  (GAP 1) — documented mechanism = header language-entry JMP + service
  &04 unknown-*command + BRKV/error path. GAP 6 CLOSED (mkrom type-bit
  derivation VERIFIED: 0x82/0x02/0xC2 match NAUG §17.1.3 + MRM P1:10326;
  bits 3-0 = 2 documented). Open GAPs: 1-5, 7-9 (recorded verbatim in the
  doc §7). WP2 probe design (7 steps) in doc §8 — dispatched to emulator
  agent (beebjit; B-Em UNAVAILABLE, BEEBCC_BEM unset).

- **3.1 Sideways-copy low-RAM scratch + chunking — LANDED (PARTIAL by
  evidence, honest; implementer rounds 1-3, director verified)**: design
  (a) CALLER-SUPPLIED HIGH BUFFERS + internal <=256 B chunking CHOSEN
  (b trampoline REJECTED: $FE30 residency unresolved, bypasses measured
  OSWORD &42 contract, asm outside C99, same owner-hw burden). API
  ADDITIVE (signatures untouched): bbc_sd_reserve_buf(b, wsrc, rdst)
  (EARG pre-validation: bank/NULL/floor >= &5000/separation >= &100),
  bbc_sd_copy_buf( high scratch), sd_xfer_chunked @ BBC_SD_CHUNK=256
  (read/write), BBC_SD_BUF_MIN=&5000. lib/src/bbc-sideways.c +156/-,
  lib/include/bbc/sideways.h +98. FIXTURE tests/m5/sideways/sd-hi.c
  NEW — RED (FAILURES=1, L3: chunk-0 reads ZEROS via library path;
  chunks 1-15 ok; minimal harness sd-libmin reproduces with zero
  surrounding activity; every isolated component innocent —
  COMBINATORIAL library call-sequence interaction, not resolvable in
  budget; narrowed diff recorded in-comment :223+; NEVER weakened;
  P2 suite wiring correctly SKIPPED — red leg never wired). BENCH
  srcopy MIGRATED to reserve_buf/copy_buf (X105-proven &5200/&6200
  pair; WB_CYCLES_HI=16000000): FAIL (checksum 0/3, CK=0000 vs F800;
  window 1,627,998 cyc = 397.5 cyc/B; round-1 gate segfault rc=139
  -test-map; B-Em UNAVAILABLE) — TRUE ROOT CAUSE MEASURED: CROSS-OFFSET
  (src!=dst) copy silently fails in EVERY shape (11 rounds; whole-
  bounce can't fit MODE 7: 3x4096=12,288 > 11,264 B) — D7 follow-up,
  FAIL lineage PRESERVED (evidence: /tmp/opencode/beebcc-check/
  m6-bench-ev/m6-srcopy-4 — director-verified: window 1,627,998
  spread 0, checksum_ok=0/3 expected=F800). run-m5-2 PARTIAL rc=3 (BEEBCC_BEM unset).
  D7 FOLLOW-UPS (7): dst-chunk-zero-before-read flip (NEW), chunk-0
  library-path flip (NEW), prime-rdst modification rule, directory
  state machine, cross-offset failure, Illegal-address death,
  main-RAM zeroing side effect. OWNER REAL-HW VALIDATION REQUIRED
  before any support-matrix change (D-D beebjit-only; D10/§12).
  m1 legs PASS post-change (director).

- **3.3 utoa/itoa division elimination — COMPLETE (implementer +
  director verified; WAVE 3 ITEM 4/4)**: lib/src/bbc-lib.c rewritten —
  base 2/16 mask+shift specials; EVERY other base (incl. 10) via one
  shared division-free `divmod_small` (shift-subtract, 32 fixed
  iterations, r < 73 domain); itoa = unsigned magnitude (INT32_MIN-
  safe) + shared decimal loop. No %// anywhere in lib. DEVIATIONS
  (evidence-based, recorded in file header): (1) general-base fallback
  NOT dead-strippable (base = runtime arg, single TU) → division-free
  fallback mandatory (experiment: special-case+fallback probe still
  referenced __udivsi3); (2) base 10 via shared divmod, not a
  powers-of-10 table (table larger at shipping Os; one mechanism).
  SIZES (Os shipping config): dec −216 B (−12.2%), hex-only −349 B
  (−29.9%); __udivsi3/__umodsi3/__udivmodsi4 ABSENT from every probe
  (director re-verified: nm = 0). O0 grows +19-35% — STRUCTURAL
  (backend O0 verbosity; old O0 div infra only ~715 B), flagged §10,
  recorded honestly. DECIMAL SLOWER per digit (~320 divmod iterations
  vs old divide-helper path) — no bench workload measures utoa/itoa;
  trade-off documented. VERIFICATION: host exhaustive cross-check
  (bases 2..36 × 18 boundaries + 200 LCG/base; itoa boundaries + 500
  fuzz; invalid-base contract; ~8,300 comparisons) FMTX-OK; on-target
  beebjit rt-fmt FMT-OK (ROM sha ea8230cf; build/wp3-fmt/bjj-rtfmt/);
  host oracles 7/7 (director re-ran: 7/7 PASS); rt-fmt byte-exact
  unchanged; NMOS clean; m2 methodology reproduced (BEEBCC_BEM legs
  untouched). Files: bbc-lib.c, tests/host/fixtures/host-fmtx-stub.c
  + fmtx.expected, run-host-oracles.sh case 7, tests/host/README.md.

## FP §13.1 Phase 1 P1 — budget calibration (director, 2026-12-19)

- Measured P1 float-core total ~3,433 B vs the PLAN:498-501 budget
  2,048 B — budget wording is "initial targets, Phase 0-calibrated"
  (target, not hard contract). Calibration ACCEPTED: the implementation
  is 34% UNDER the Phase-0-measured libcrt same-set baseline (5,239 B),
  merge levers used (cmp 6→1 member 245 B; conv 4→1 ~430 B), exact RNE
  + full NaN policy preserved (libcrt addsf3 alone = 706 B vs the 256 B
  per-routine target — exact arithmetic cannot fit it). Dead-strip
  (modular members) + ABI rows + 37 B scratch freeze + override
  mechanism all HONORED (the frozen contracts). Declared delta to be
  recorded in fp-rt.S header by the implementer; P2 double budget
  (5,120 B float+double) recalibrated against the P1 measured shape.

## FP §13.1 Phase 1 P1 (float core) — LANDED, target leg BLOCKED (2026-12-19, rounds 1-6)

- **Implementation**: lib/src/fp/ — fp-rt.S shared helpers (1,060 B text
  + 37 B __fp_scratch .bss) + 6 members: addsf3 705 / subsf3 11 (tail-jmp)
  / mulsf3 602 / divsf3 412 / comparesf2 319 (8 entries incl.
  __cmpsf2/__unordsf2 — member-granularity necessity vs libcrt merged
  member) / conv 625. TOTAL 3,734 + 37 bss vs 2,048 target = declared
  delta (director calibration above; 28.7% UNDER libcrt same-set 5,239).
  tools/build-libfp.sh -> build/fp/libfp.a (7 members, 26,012 B).
  Driver FP wiring: libfp.a at user position when present; FP-specific
  die when unresolved without it; non-FP images byte-identical.
- **Bugs found+fixed during rounds** (all recorded in file headers):
  fp-rt.S x6 (rnd3 stale-OF tie branch; packr ovf-latch bit; packr exp
  range inversion; packr b2 stale-CF; divcore N=24+s fundamental;
  __fp_outnan new — packr never emits NaN) + addsf3/mulsf3 x3 (a_swap
  inversion; inf×nan; inter-pair carry chain php/plp) + conv clamp
  reorder (rc3/rc2 FIRST, A/X LAST — FIXS 4/5 verified 7FFFFFFF/
  80000000) + quiet-bit MANT_R+5.
- **GREEN (offline)**: run-p1.sh ALL PASS (dead-strip: add-only extracts
  only fp-addsf3.o+fp-rt.o; precedence vA/vB both LTO modes; NMOS 36
  mnemonics clean; scratch layout contract holds). Host differential
  leg PASS — 394-line oracle pin (gcc model byte-exact; pin preserved).
  Regressions: host oracles 7/7; m1 run-m1 rc=0 + run-neg PASS.
- **BLOCKED — target differential leg (owner decision)**: recorded
  finding — every libfp member reads PRE-CALL values under real call
  patterns (cmp rc4 stale; conv counters; arith operands = prior
  libcall return); simple/runtime callees + all mimics (wb9/wb10/wb11)
  read FRESH; member bytes/relocs audited clean (.bss high, no &74-77
  overlap); identical under beebjit -mode jit AND interp (0.9.8,
  sha 12ddf575…). Mechanism UNKNOWN after 6 rounds of bisection;
  NOT chased into beebjit internals. Target diff = FAIL (334/394 lines
  then truncation); pin NOT weakened. Options for owner: minimal repro
  to beebjit maintainers / different beebjit build / prologue-
  restructure workaround experiment / park target leg. P2 target
  evidence is gated on this. Evidence: build/fp-p1/, /tmp/opencode/
  fp-p1/wire/ (probes wb2-wb11, eqprobe*, eqasm).
- README: libfp.a build-step wording added (director).

## WP2 finding -> mkrom fix: 3-byte "(C)" copyright gate (2026-12-19)

- WP2 root-caused the "ROM 8 ?" anomaly: MOS gates paged-ROM recognition
  on ALL THREE bytes "(C)" (&28 &43 &29; NAUG §17.1.8:12780-12783) —
  mkrom's validator checked only 2 bytes ("(C", MRM P1:10296-10300), so
  an image with "(C " shipped and MOS refused to recognize it. FIX:
  mkrom requires the 3-byte prefix (both citations recorded; MRM
  2-byte superseded by the NAUG text + WP2 MOS 3.20 measurement);
  rom1 b7 negative added ("(C " must fail). DEFAULT_COPYRIGHT already
  "(C) ..." — default builds unaffected. rom1 0 failed (PARTIAL =
  recorded B-Em gap), m1-manifest PASS. WP2's own stub copyright was
  corrected by the agent in artifacts/ (not fixed there per scope).

## FP P1 staleness — B-Em cross-check verdict (owner decision: B-Em first)

- **STALE ON B-EM TOO** (not beebjit-specific): B-Em v-fb059ce
  (owner tree <owner-home>/Workspace/github/stardot/b-em — binary
  PRESENT, dfs09.rom ea8230cf ✓; convention: BEEBCC_BEM=tree root,
  BEEBCC_BEM_HOME=/tmp/opencode/bem-home — owner may export to green
  B-Em suite legs). wbB: control (wb9 seq + rd callee) FRESH / cmp
  member STALE on the same disc+sequence; wbC: rc2/rc3 stores NOT the
  trigger. Both emulators agree (beebjit jit=interp; B-Em) →
  platform/ABI-level fact. Sharpest clue: post-call $74=01 vs in-call
  read=00. Round 7: bracket the read with B-Em debugger (entry dump +
  first-read dump) + in-place disasm + archive-placement discriminator.
  Evidence: /tmp/opencode/fp-p1/wire/bem/. P2 target evidence stays
  gated; host leg + offline evidence stand.

## §13.3 WP2 — language-ROM emulator probes v1 (2026-12-19, beebjit)

- 10/10 runs clean (rc=0, clean-exit signature, meta.txt per run;
  artifacts/wp2/ — gitignored, VERDICTS.md is the record). Verdicts:
  P1 *ROMS recognition PASS ("ROM 8 WP2 00"); P4 service &04 claim PASS
  (*XYZZY reached stub, no Bad command); P2/P3a/P3b/P7a FAIL = probe
  DESIGN (self-loop output loss — no capturable emit); P5 FAIL = stub
  did not initialise BRKV (consistent with contract: language ROMs
  must); P6a/P6b PARTIAL (workspace/ZP writes confirmed RB=A55AA5/
  A5A55A; "BASIC/FS unaffected" unconfirmed); P7b "This is not a
  language" (-swram + type 0x42 bit7-clear gating — MOS rejected).
  ONLY 2/7 fully confirmed — probe-design failures are NOT contract
  falsifications; re-measure wave dispatched (stub fixes: emit-before-
  loop, BRKV init, P7 typing/-swram investigation, P6 liveness check).
- ROOT CAUSE of the original "ROM 8 ?": MOS gates recognition on the
  3-byte "(C)" (NAUG §17.1.4) — mkrom validated 2 bytes → FIXED
  director-side (mkrom 3-byte gate + rom1 b7, committed).
- Boot-stream discriminator: CLI (*ROMS enumerates; *FX3,5 gating;
  bare \r). *FX142,8 = OSBYTE &8E equivalent (MRM P1:3324).
- B-Em cross-check UNAVAILABLE (BEEBCC_BEM unset — binary now known
  to exist in owner tree; recorded not chased).

## FP P1 round 7 — MECHANISM RESOLVED (correction: NOT platform-level)

- The earlier "platform/ABI fact" reading is WITHDRAWN: EXP-1 debugger
  dump + code audit exposed a family of REAL member bugs — "stale
  reads" were miscomputations from A-clobber-before-save entries.
  Fixed (7 families): cmp/conv entry A-clobber (save before flag
  load); arith entry A-clobber (ROUND_F store before unpair); packr
  polarity inversion (bcs not bcc — every normal result was inf);
  topn polarity (bmi); cmp mixed-sign gap (+/- short-circuits);
  mul8 double bug (m2 write-back + 16-bit m1 — MUL(1,1)=3F800000
  verified standalone, hang cleared); subsf3 A-clobber (pha/pla —
  SUB diffs cleared). B-Em cross-check served its purpose (ruled out
  beebjit -> audit found the code).
- Target diff: vector 3 -> 8 (338/394 O0fnolto, 350/394 O2flto); host
  leg PASS (pin intact). Residue fully diagnosed (round 8): div s-
  selection inverted (s=23 iff M_a>=M_b — exact match to observed
  3F000000), div NaN payload off-by-one, mul sign loss (SIGN_R eor),
  overflow clamp reconciliation (pin 7F7FFFFF vs packr inf — reconcile
  with host oracle), ADD 11 + cmp/conv residues. Regressions pending
  re-run. libfp.a 26,328 B. P2 target gate LIFTS when diff goes green.

## FP P1 round 8 — polarity-bug family (2 fixed, 4 diagnosed; reboot preservation note)

- FIXED + verified: divsf3 s-selection (bcc->bcs; 6502 CMP C=1 iff
  A>=operand — machine-level B-Em trace proof; DIV residue 36->8);
  addsf3 a_swap polarity (edit applied, PENDING BUILD at handoff).
  Misread resolved: pin ADD 6 = 7F7FFFFF is max+2.0 RN absorption, not
  overflow clamp; MUL 6 = inf is IEEE-correct (no model change).
- DIAGNOSED, not yet fixed (round 9): unpair implicit-bit for exp==255
  (MUL 12/13, ADD 12, SUB 13, DIV 14-16/31); MUL sign loss (MUL 5/6);
  ADD/SUB 11 zero-path; cmp 1/2/3/6 + conv residue. Target diff:
  338/394 (O0fnolto), 350/394 (O2flto); host PASS; pin preserved.
- P2 inheritance additions: 6502 CMP borrow-polarity audit rule (two
  occurrences found — check every bcc/bcs against its comment
  contract); float-ABI probe discipline (C operators via union, never
  extern long — integer calling convention bridges differently);
  unpair inf/NaN implicit-bit rule.
- REBOOT PRESERVATION (owner directive 2026-12-19): all /tmp evidence
  copied to artifacts/evidence-20261219/ (52 MB, gitignored,
  persistent): fp-p1 probes wb2-wb11 + bem runs, beebcc-check (m6-
  bench-ev incl. srcopy FAIL evidence, w3-sdhi 3.1 bisect, m52-recon),
  wave-3 verification dirs (w32-*/w34-*/w33-*/b7-*/w15b), wp3-host-
  oracles, logs, morning-report-draft. /tmp path references in earlier
  records point to pre-copy locations; canonical copies live under
  artifacts/evidence-20261219/. WP2 re-measure wave still running at
  handoff (writes artifacts/wp2/ directly — already persistent).

## WP2 re-measure wave — mechanism findings SETTLED (2026-12-19, step-capped; reboot preservation)

- All decisive questions resolved empirically (artifacts/wp2/ — persistent;
  mintest harness + runs/ + meta.txt per run): (1) self-loop termination
  LOSES OSWRCH output, BRK termination captures it; (2) default BRKV =
  &B278, BRK with it does not return to CLI; (3) WP2^@ prefix = MOS
  title/language-name print on &8E entry (NAUG §17.6.2); (4) BRKV-handler
  output IS captured (proved: H1, 186=08, EP=6680:ERRMSG); (5) **P7b root
  cause = beebjit -swram power-on wipe** (bbc.c:1788-1794 zeroes sideways
  banks AFTER rom load — correct volatile-RAM emulation; -rom 8 -swram 8
  loads-then-wipes → "This is not a language"; type×swram matrix recorded;
  0xC2-no-swram "nothing entered" = lying-header anomaly, follow-up);
  (6) BRK→CLI return NOT cleanly achievable (CLIV jmp ($208) loops);
  (7) error-return model: default BRK returns to current language (the
  stub after &8E), handler must TXS + JMP reset entry (not RTS).
- WP3 tooling recommendations recorded in the agent report (BRK-terminate
  probes; language ROM must init BRKV; -swram+rom not viable for persistent
  language ROM — *SRLOAD post-boot; capture separation; *FX3,5 gate).
- REMAINING (re-dispatch post-reboot): quiet-handler de-risk run
  (brkv_quiet.S written, unrun); stub.S fixes (lang_L/lang_A4/lang_M →
  BRK+error-block; P5 single-entry + BRKV handler; P7a carries RAM-vs-
  EEPROM write demo; P6 liveness UNAVAILABLE honestly); build.sh/wave
  updates; rebuild + re-run; VERDICTS.md v2 (v1 matrix preserved as
  section). Full recipe in the agent's report + artifacts/wp2/.
- REBOOT: owner directive — /tmp preserved to artifacts/evidence-
  20261219/ (52 MB, copy-verified); all tracked trees committed; no
  agents active at handoff.

## B-Em in-project setup — COMPLETE + suite-validated (2026-12-19, owner directive)

- Owner directive: "pull the repo into this project like the other
  emulators and build it there, don't reference anything in my home
  folder outside this project" — SUPERSEDES the home-workspace convention.
- build/upstream/b-em: cloned github.com/stardot/b-em, pin
  a76c3655140a9fc3c70ecef25660932e0890b1e5 (public HEAD at acquisition;
  old local rev fb059ce confirmed NOT publicly fetchable — git cat-file
  miss; 0001 caveat stands as history, delta recorded honestly).
  autotools build (autogen+configure+make -j4, SDL2 dev) rc=0; binary
  8,122,040 B "B-em v-a76c365" (version matches pin). ROMs repo-shipped,
  hashes verified: dfs09 ea8230cf0e93bd87 / basic2 45bd55dc0f6f0f8f /
  os12 2d9fea69017864f6 (all match m0-inventory.md).
- tools/bootstrap-emulators.sh: B-Em section added (clone@pin + build +
  test -x); --check verifies BOTH trees: PASS. pins.md + README updated
  (convention: export BEEBCC_BEM=build/upstream/b-em; BEEBCC_BEM_HOME
  default /tmp/opencode/bem-home — restored from preserved evidence
  after reboot wipe).
- SUITE VALIDATION: m5-sideways leg (discrepancy mode) with
  BEEBCC_BEM set: **D2 B-Em probe RAN** — cfg verify before/after OK,
  "D2 VERDICT: B-Em absolute read did NOT complete (emrc=127) —
  AGREES with beebjit (fatal Illegal address)" -> PASS D2 recorded.
  Leg verdict PARTIAL (raw FAIL = recorded W3/X2 discrepancy, ADR 0003
  mapping; NOT a pass). Evidence: artifacts/m3/m3-suite-20261219-
  234728 + build/m3/snap-20261219-234728. Standalone-run FAIL B
  (234411Z) = same discrepancy without suite mapping — not a 3.1
  regression (capture text: "library unchanged; failing expectations
  preserved", M5-2c inherent DFS SRAM 1.04 limitation).
- NOTE: B-Em legs across the suite are now RUNNABLE (export
  BEEBCC_BEM); the full-suite rerun with B-Em green is a queued
  integration step after FP/WP2 waves land.

## FP §13.1 Phase 1 P1 — DIFFERENTIAL GREEN, COMPLETE (2026-12-20, rounds 1-10)

- run-p1-diff run -17: host model PASS (394-line pin) + O0fnolto
  BYTE-EXACT + O2flto BYTE-EXACT vs the preserved pin -> ALL PASS.
  Pin never weakened. Regressions: run-p1.sh ALL PASS (dead-strip
  add-only = fp-addsf3.o+fp-rt.o only; precedence vA/vB libfp.a both
  LTO modes; scratch 37 B contract; NMOS 36 mnemonics clean); host
  oracles 7/7; m1 run-m1 rc=0 + run-neg PASS.
- Round 10 fixes: fp-conv.S x6 (c_rshlp reversed chain + carry
  circulation per-iteration clc; c_lsh CNT=0 dec/bne infinite loop —
  the 20M-cycle "hang"; c_tof destructive scan snapshot; c_tp1/tp2
  chain + CF-not-g; negate upper halves 0-mem-CF; sign-byte clobber
  T_CNT->T_S0) + fp-rt.S rnd3 (residual window bits 22..16; tie
  substicky bit6 not bit4) + runner CYC 20M->40M (teletext-bound
  budget, pin untouched). Rounds 7-9 bug families: ~16 total (entry
  A-clobbers, polarities x3, mul8 x2, unpair exp==255, cmp relay
  layout, conv chains, ADD 23 RNE tie).
- FINAL SIZES (llvm-size, build/fp/libfp.a 26,800 B / 7 members):
  addsf3 706 / subsf3 13 / mulsf3 611 / divsf3 412 / comparesf2 347
  (8 entries) / conv 677 (4 entries) / fp-rt 1,105+37 bss = TOTAL
  3,871 text + 37 bss. Declared delta vs 2,048 initial target:
  +1,823 (44% over — director-calibrated accepted); 25.7% UNDER
  libcrt same-set 5,239 B. Dead-strip modular (per-libcall extraction).
- P2-INHERITANCE FINAL LIST (14 rules): divcore N=24+s + s-selection
  bcs; packr ovf-latch/inf/flush; mul8 16-bit shape; entry
  save-before-flag-load; CMP borrow-polarity audit (every bcc/bcs vs
  comment contract); float-ABI probe discipline (union bc + C ops);
  unpair inf/NaN raw-mantissa; CNT=0 dec/bne guard EVERY shift loop;
  relay/fallthrough layout audit; multi-byte shift chains (one-way
  carry + per-iteration CLC, full-width windows, snapshot before
  destructive scans, no flag-in-counter-slot, negate = 0-mem-CF);
  single-operand unpack gap; double wider-scratch time-multiplexing;
  FP-diff beebjit budget >=30M cycles.
- B-Em note: P1 verified beebjit-only; B-Em in-project (build/upstream/
  b-em) available for a P1/P2 cross-emulator leg in the integration
  rerun. README: no user-facing change (libfp.a bullet current; cycle
  budget is test-internal).

## §13.3 WP2 — v2 verdicts COMPLETE (2026-12-20; re-measure wave)

- VERDICTS v2 (446 lines) preserved versioned at docs/hardware/wp2-
  verdicts-v2.md (artifacts/wp2/ gitignored — reboot-fragile; runs/ +
  meta.txt per run stay in artifacts). v1 baseline kept in
  artifacts/wp2/VERDICTS_v1.md + runs_v1_backup/.
- v2 matrix: 4/7 FULLY CONFIRMED (P1 *ROMS, P4 service &04, P5 BRK
  routing + 186, P7a own-page write discarded -> RB=FF), P2/P6a/P6b
  PARTIAL (entry/workspace read-backs confirmed; liveness/ZP boundary
  UNAVAILABLE — BRK does not return to CLI: CLIV loops), P3a FAIL =
  ACTIVE CONTRADICTION, P7b FAIL = emulator limitation (-swram
  power-on wipe, bbc.c:1788-1794 — RAM-side read-back needs *SRLOAD
  post-boot). All 10 runs exit 0/clean; FAILs are contract
  contradictions/emulator findings, not run failures.
- CONTRADICTIONS vs contract doc (erratum appended to
  language-rom-contract.md): (1) &A4 bit-7 discrimination (NAUG
  §17.6.9) CONTRADICTED — MOS 3.20 returns identical streams for
  type 0x42/0xC2, no BRK; (2) &FD-&FE context-dependent pointer
  (lang entry &800C reads EMPTY; service &800E reads "C)2026…") —
  single copyright-pointer model does not hold (GAP 3 refined);
  (3) §6 bit-6/bit-7 conflict remains open.
- WP3 recommendations recorded (doc §9 + VERDICTS): resolve &A4 vs
  MOS 3.20; refine &FD-&FE contract; *SRLOAD for RAM-side; non-BRK
  liveness route; BRK-terminate probes; BRKV init; *FX3,5 gate;
  B-Em cross-check now AVAILABLE in-project (dispatched).

## FP §13.1 Phase 1 P2 (double + conversions) — COMPLETE, ALL GREEN (2026-12-20, rounds 1-8)

- 20 libcalls, 6 members + shared drt runtime: addeff 1,638 / subdf3 13
  (thunk) / muldf3 642 / divdf3 499 / comparedf2 555 (8 symbols —
  libcrt granularity) / dconv 2,386 (10 entries) / drt 1,495. Scratch
  37->48 B (sanctioned PLAN:441-442; check-scratch-layout GREEN).
  TOTAL 11,099 B vs 5,120 initial target = DECLARED DELTA +5,979 B
  (director-calibrated per the P1 precedent — measured/declared/
  documented; owner sign-off pending; libcrt same-set 31,641 B ->
  runtime 64% smaller). P1 subtotal 3,871 unchanged.
- VERIFICATION: sim differential 494/494 == pin (496-line fp-delta2
  pin, never weakened; 4 FIX3S regenerations recorded with
  justification); DAS on-target 64/64; run-p2.sh ALL PASS (dead-strip
  double-only, precedence vA/vB, scratch 48/48, NMOS 40 legal);
  run-p2-diff.sh ALL PASS — host == pin + BOTH legs (-O0-fno-lto,
  -O2-flto) byte-exact (CYC 60M; runs -2; -1 kept per §9); P1 guard
  GREEN (run-p1 + run-p1-diff -18); oracles 7/7; m1 run-m1 clean +
  run-neg retry PASS (first run: ASLR BAILING environmental — retry
  convention; run-neg lacks the retry — hygiene item queued, tests/m1).
- Round-7 fixture root cause: unsigned int = 16 bits on target —
  fixtures use unsigned long for 32-bit patterns (P2-inheritance #9).
- P2-INHERITANCE ledger: 14 rules (dpackr_hi hi>=8->inf; drnd_ovf
  window convention; mul8d m2 alias +46; cmp unpair-free raw core +
  8-symbol granularity; conv stub idiom; scan-destroys-snapshot;
  sweep operand widths; sim code-region bound; unsigned int 16-bit;
  NaN ORs ALL mantissa bytes; window-alias names checked; entry
  save-before-flag-load; ASLR retry; mkssd printf-interpolated boots).
- FP Phase 1 = P1+P2 COMPLETE. Remaining FP items: integration suite
  rerun (with in-project B-Em); ZP dynamic probe (deferred optional);
  owner sign-off on declared deltas.

## WP2 B-Em cross-check — VERDICT: ROM-INTRINSIC (2026-12-20)

- Question: is the &A4 bit-7 contradiction (NAUG §17.6.9 vs measured
  MOS 3.20: identical 0x42/0xC2 streams, no "This is not a language"
  BRK) ROM-intrinsic or beebjit-intrinsic?
- Method: B-Em (in-project, pin a76c365) + byte-identical MOS 3.20
  (mos320.rom first 16 KiB = 3ddd234b… = beebjit's; socket map
  equivalent: beebjit -rom 8 ↔ B-Em model_10 rom08). Probes P3a/P3b
  (stub42/stubC2A4) + sanity P1 (*ROMS) / P4 (service &04), all exit 0.
- Verdict: **ROM-INTRINSIC** — B-Em reproduces the same A4:R=3D + no
  BRK for both types; P1/P4 match beebjit byte-for-byte on enumeration/
  service lines. beebjit v2 finding stands; NAUG §17.6.9 contradicted
  by measured MOS 3.20 on the &A4 route. §6/D1 bit-7-vs-bit-6 conflict
  remains OPEN as a documentation discrepancy. Recorded in contract doc
  §10 erratum-1 (verdict + evidence path).
- Caveats recorded: screen-dump capture (no headless RS423 in B-Em;
  control chars lost — discriminator facts screen-answerable); brkH
  tail not capturable with D2 stop (irrelevant: &A4 BRK would have
  preceded A4:R=); echo asymmetry = terminal difference.
- Evidence: artifacts/wp2/bem-crosscheck/ (gitignored; per-run meta.txt).

## Suite-integrity correction: B-Em leg path bugs + D2 false pass (2026-12-20)

- RETRACTION: the 2026-12-19/20 "B-Em setup suite-validated (m5-sideways
  D2 PASS)" claim was WRONG. D2's emrc=127 meant B-Em never launched
  (relative BEEBCC_BEM broke $BEM/b-em after m0run cd'd into the BEM
  tree); the verdict logic counted "no ABS R output" as "agrees with
  beebjit" regardless of emrc — a FALSE PASS. §9 discipline violation
  caught by the integration rerun; recorded, not papered over.
- Root causes (all fixed):
  1. Relative-path hazards in m0run command strings: $BEM, $RUN, $DISC,
     $CMDS, $OUT, $bdisc, $bcmds, $bem_cmds, $RT_DISC, $BOOT_SSD were
     relative (suite passes build/... run dirs) and unresolvable after
     m0run's cd "$CWD". Fixed: absolute normalization (cd/pwd or
     case "$PWD/" guard) in run-m5-1..5.sh, run-m4-2.sh,
     run-m2-runtime.sh, run-launcher.sh.
  2. run-m5-2.sh D2 verdict: emrc != 0 now FAILs (§9); added
     "unable to open exec file" guard (emrc can be 0 with an invalid
     run). Audited ALL other B-Em verdict branches (m5-1 E2, m5-3
     D-*, m5-4, m5-5, m2 V-bem, launcher E, m4 A4/B5): honest.
  3. Stale manifest checkers: tests/m5/check-manifest-master128.sh +
     tests/m7-tube/check-manifest-tube.sh still expected
     "\.fill 2*1024" — stack.S parameterised since wave 3.2
     (.fill __bbc_stack_size; m1 checker already updated). Fixed both
     to the parameterised pattern + #define default check.
- RE-RUN (standalone, BEEBCC_BEM=build/upstream/b-em relative — also
  validates the normalization): m5-build PASS (E1 beebjit + E2 B-Em
  both RUN, display tokens verified), m5-shadow PASS (D-main/D-asm
  dumps + agreement on BOTH emulators), m4-examples PASS (rc=0; B6
  UNAVAILABLE = documented M4-2a limitation), m5-sideways FAIL B =
  the RECORDED W3/X2 discrepancy (unchanged; suite-maps PARTIAL) —
  D2 now HONEST: exec processed, emrc=0, dump shows SD-ABS + ABS W
  aw=42, ABS R absent = read rejected, AGREES with D1 beebjit.
- Suite state after fixes: the 3 FAIL legs are green; m5-sideways
  PARTIAL = recorded discrepancy; full-suite rerun with all legs
  green = queued integration step (B-Em legs now genuinely runnable).
- README currency (rule 6): §13.1 Phase 1 CLOSED + review waves 1-3
  COMPLETE lines updated (in this commit).

## §13.3 WP3 language-ROM tooling — DELIVERED (2026-12-20)

- 0014 FINALISED + WP3 all four scope items: mkrom read-back
  language-vector gate (bit-6 ⇔ offset-0 JMP + window + &0000 rule;
  WP2-measured basis — bit 7 not re-litigated); driver -mrom-lang +
  bbc-rom hook convention (bbc_rom_lang required / bbc_rom_svc
  optional; llvm-nm resolution; -u retention + weak shim; crt0
  bypassed — documented); tests/rom/lang-hello.c + run-rom2.sh (12/12
  PASS: beebjit byte-exact "ROM 8 LANG 00" + "BCC LANG OK"; B-Em
  cross-leg screen-dump discriminators); recipe docs/wp3-language-rom-
  recipe.md (director integrated from artifacts/rom-wp3/ staging —
  subagent writes permission-blocked, rule-6 handoff honored).
- Regressions: rom1 16 PASS (baseline PARTIAL = recorded f-leg
  UNAVAILABLE); m1 run-m1 + run-neg PASS; driver --version/--help OK;
  non-lang builds structurally byte-identical (hook_ldflags empty).
- Suite leg rom2 wired in legs.conf; snapshot harness needs committed
  HEAD — leg verification queued post-commit.

## m7-tube leg — checker fix verified + hygiene/verdict fixes (2026-12-20)

- check-manifest-tube.sh stack.S pattern fix (suite-integrity commit):
  MANIFEST CHECK PASS on re-run — verified.
- HYGIENE: section I ran B-Em WITHOUT HOME isolation — B-Em writes
  config/CMOS/log back on exit; it appended to the OWNER's
  B-Em log file (495 MB total, historical content back to
  2021 — user data, NOT touched; repo-run appends recorded here).
  Fixed: BEEBCC_BEM_HOME isolation (m5-4 pattern). Audit: tools/
  bootstrap/doctor/install do NOT execute B-Em (test -x only) — safe.
- VERDICT FIX: B-Em tube boot rc=124 (GUI-resident controlled stop,
  m5-4 convention) was scored FAIL; now: 124 + no crash markers = OK
  with scope caveat (boot-no-crash within window, NOT proof payload
  ran); rc>=128/crash markers = FAIL; display-error = UNAVAILABLE.
- Re-run: RUNNER VERDICT PASS (manifest + byte-identity + build/fit +
  oversize + probe + NMOS + mandel7; B-Em boot OK 124-branch; absent-
  Tube + beebjit-Tube legs UNAVAILABLE recorded per §9).
- rom2 suite leg POST-COMMIT: **PASS** (exit 0, 35.5s;
  artifacts/rom-wp3/suite-rom2/m3-suite-20261220-055738) — snapshot
  harness verifies the WP3 fixture end-to-end. WP3 fully closed.

## Full-suite rerun (31 legs) — leg results valid; INTEGRITY FAIL = director concurrency error (2026-12-20)

- Legs: **25 PASS, 6 PARTIAL (all recorded), 0 FAIL** — m1×3, m2×9
  (m2-files/m2-exitbrk PARTIAL = recorded discrepancy signature /
  honest UNAVAILABLE), m4×4, m5×4 (m5-build/m5-shadow/m5-demo PASS —
  the path-fix legs green; m5-sideways PARTIAL = recorded W3/X2),
  launcher, host-oracles, beebdisc, m8-release (recorded), rom1
  (recorded f-leg UNAVAILABLE), rom2 PASS. Evidence:
  artifacts/m3/m3-suite-20261220-063456.
- SUITE VERDICT: FAIL — integrity VIOLATED (not a leg failure):
  contamination list = 15 files, ALL artifacts/wp2/tbd-t/ — the
  [TBD-T] execution wave ran CONCURRENTLY with the suite; the no-write
  check correctly caught it. DIRECTOR CONCURRENCY ERROR (suite needs
  a quiet artifacts/ tree). Drift check: clean. Leg verdicts
  unaffected (legs never read tbd-t/).
- REMEDY: full-suite rerun once [TBD-T] completes (quiet tree); the
  rerun is for the clean integrity record, not for leg outcomes.

## [TBD-T] V5 RESOLVED — OSRDCH escape behaviour measured (2026-12-20)

- 8 cases (C0-C7) on real MOS 3.20: beebjit byte-exact RS423 primary +
  B-Em byte-agreeing (screen-dump, lossy — supplementary). Verdict
  preserved versioned: docs/hardware/tbd-t-verdict.md (raw + repro:
  artifacts/wp2/tbd-t/, gitignored).
- CORE: escape pending → OSRDCH returns &1B immediately (no block),
  C=1 (error carry), buffer not consumed, escape pre-empts buffered
  char, fixed &1B regardless of &DC; &C8 protection no effect; &7D and
  &99 agree.
- LATCH (crux): STICKY, not one-shot — C6 bit7=01 + &7C=00 (distinct
  latches); C7 both reads &1B, 'B' unconsumed ⇒ getchar loops on 0x1B
  until &7C. Corrects the naive one-shot inference.
- Director actions done: mos-bindings §3.3 V5 closed (measured text);
  0015 status → [TBD-T] resolved, option (b) SUPPORTED (owner/ADR
  confirmation pending; any behaviour change = new ADR). Reviewer's
  "&7E" reference: not documented — caveat uses &FF bit7 via &7D/&7C.
- V5 fidelity caveat recorded: &7D sets the condition without a
  keyboard event (OSRDCH-visible state, not a scancode); RS423 path
  (D2) is a different mechanism.

## Full-suite quiet rerun — FINAL INTEGRATION RECORD (2026-12-20)

- 31 legs (BEEBCC_BEM=build/upstream/b-em, in-project): **25 PASS /
  6 PARTIAL (all recorded) / 0 FAIL**; integrity CONTAMINATION = 0
  (clean — the concurrency-error remediation worked; drift clean).
  Suite verdict: PARTIAL — recorded, not passes (the 6 PARTIALs are
  recorded discrepancies/UNAVAILABLEs, never passes). Evidence:
  artifacts/m3/m3-suite-20261220-081452.
- PARTIAL roster (all recorded, none a regression): m2-files
  (discrepancy signature, ADR 0003 mapping), m2-exitbrk (P5-(a)
  injection UNAVAILABLE — beebjit 0.9.8 has no IRQ/BRK injection),
  m5-sideways (W3/X2 DFS SRAM 1.04, M5-2c), m5-adfs, m8-release,
  rom1 (f-leg UNAVAILABLE by design).
- B-Em legs genuinely RUN in-project across the suite (D2/E2/D-*/A4/B5
  sections execute with the path fixes; honest verdicts both ways).
- ACTIONABLE OUTSTANDING WORK: EMPTY. Remaining items are owner-side:
  publication permission; 0015(b) confirmation; 3.3 trade-off stance;
  3.1 real-hardware validation; D10 photos; model-b label (0010).

## Owner decisions 2026-12-20: 0015(b) ACCEPTED; 3.3 trade-off ACCEPTED

- **0015(b)**: owner "accept (b)" — getchar()/Escape behaviour KEPT +
  explicit caveat landed: targets/platform/bbc/getchar.c header
  ESCAPE-caveat paragraph ([TBD-T]-measured: &1B immediate, C=1,
  STICKY until &7C; keyboard vs RS423 mechanism distinction). 0015
  status → ACCEPTED. Docs-only; no behaviour change; future change =
  new ADR.
- **3.3 trade-off**: owner "accept the trade-off" — division-free
  utoa/itoa stands as landed (Os: dec −216 B / hex-only −349 B; O0
  +19-35% structural; decimal slower per digit, no bench workload
  measures it). No further action; recorded.
- Owner-side list now: publication permission; 3.1 real-hardware
  validation; D10 photos; model-b label (0010).

## Owner decisions via question tool 2026-12-20 (new AGENTS.md rule)

First application of the owner-interaction rule (question formatting):
- **Publication**: KEEP PRIVATE for now (gate stands; revisit later).
- **0010 model-b label**: LEAVE UNLABELLED — owner override of the
  EXPERIMENTAL proposal; 0010 status + decision line 1 annotated;
  support matrix + README updated (rule 6). Community hardware run
  remains a post-release label-upgrade candidate.
- **3.1/D7 real-hardware validation**: DEFER (two-emulator agreement
  stands as evidence; hardware when convenient).
- **D10 photos**: CLOSED — emulator evidence suffices (D10 RESOLVED
  by IMPL#5c/5c2 measurement; existing D10 photo 3 20/20 already in
  the master128 qualification basis).
- OWNER-SIDE LIST: EMPTY — every pending item has a disposition.

## Test-toolchain audit — fix work package (2026-12-20, post-QA audit)

Audit record: docs/audits/2026-12-20-test-toolchain.md (QA; 0 HIGH /
8 MEDIUM / 18 LOW; director spot-verified A1/B2/B3/D1/E1/E11).

FIXED + VERIFIED:
- E1/E2/E3 doctor.sh: in-project B-Em default (build/upstream/b-em;
  no hard-coded home), beebjit binary-sha mismatch demoted to NOTE
  (pin is source-revision; exit-neutral), BEEBCC_BEM_HOME honoured.
  Verified: doctor VERDICT OK rc=0.
- B1 m7-tube: unavail counter + PARTIAL branch (exit 3). Verified:
  re-run rc=3 PARTIAL (beebjit-Tube leg permanently UNAVAILABLE §6 —
  §9 honest).
- B2 m2-runtime: exit convention (fail→1 / unavail→3 / clean→0).
- B3 m1: unavail counter (info.pl absent → PARTIAL exit 3, not PASS);
  BEEBCC_INFO_PL override documented (home-path dep noted). info.pl
  PRESENT on this host → behaviour unchanged here.
- A1 bench: BEM_ROOT absolute normalization (last live relative-path
  instance).
- D1 bench: per-target ROM hash in meta (model-b → os12 + DFS-0.9;
  master128 → mos3.20) — wrong-ROM evidence class closed.
- B5 m5-2 D2: positive control (SD-ABS/ABS W guest-run evidence
  required before absence-as-agreement). Verified: re-run D2 shows
  the control, honest path unchanged.
- B4 suite: probe-mode classifier fail-CLOSED (unknown verdict →
  MISSING, not PASS).
- E4 bootstrap: DEST/BEM_DEST normalization before cd.
- E5 m5-4: outer redirect off m0run's capture file (collision class).
- E10 .gitignore: *.adl at any depth.
- F3 bench bisect: probe rc!=0 recorded (crash vs budget exhaustion).
- G2 README: standalone-runner list + exit conventions (0/1/3).

DEFERRED (LOW, no false-pass risk, recorded): A2 (remaining RUN-knob
normalisation), D2 (per-run meta unevenness), E6 (m6-adfs-printf /tmp
default has no knob).

Suite impact: none of the fixes change leg outcomes (verified m5-2
D2 + m7-tube re-runs; m1/m2-runtime/bench logic-only + syntax). Full
suite rerun with the fixes = queued (quiet window).

## README WP5 rewrite + documentation-hygiene pass (2026-12-20, owner directive)

- README.md REWRITTEN to the WP5 publication-readiness standard:
  developer-facing front door — pitch + target-support table (load
  bases &1900/&E00/&C000 verified vs manifests; model-b UNLABELLED per
  0010 owner override), quick start (hello.c → beebcc → beebjit;
  RS423 !Boot caveat honest — driver boot chain carries no *FX),
  installation, CLI/tooling tables (flags/beebdisc/make/tests verified
  vs tree), known caveats (getchar Escape = measured 0015(b) reality;
  no heap/stdio-file-I/O per feature-table; D7 sideways scoping;
  -mrom-lang crt0 bypass + sideways-only), doc map, MIT + toolchain/refs
  attribution. Internal governance history REMOVED from README (all
  recorded in this log + m8-support-matrix + release notes).
- Hygiene items (all verified vs current code):
  1. tbd-t-verdict.md personal paths → <repo>/ (7 occurrences);
     wp2-verdicts-v2.md + progress.md historical mentions scrubbed —
     git grep for the personal home path = 0 tracked hits.
  2. PLAN.md banner → Revision 4: M0–M8 CLOSED, v1.0.0 tagged,
     post-1.0 §13 queue underway.
  3. shadow.h SWITCHING CONSTRAINT synced: ACCCON RMW is IRQ-ATOMIC
     (PHP/SEI...PLP guard, review fix 2026-12-19) — old "do not rely
     on IRQ-safety" wording replaced.
  4. lib.h GAP-FILL RATIONALE synced: division-free rewrite (wave 3.3,
     owner-accepted) — no __udivsi3/__umodsi3 pulled by lib formatting;
     Os dec −216 B / hex-only −349 B; O0 +19-35% + decimal-slower
     trade-off recorded.
  5. build-libfp.sh header: P1+P2 scope (sh -n clean).
  6. troubleshooting.md [TBD-T] → resolved 0015(b) measured reality.
- Verification: README link paths all exist; diff = comments/docs only
  (no code/codegen); personal-path grep = 0; release-check verdict
  reported separately.

## Post-fix suite verdict + classifier follow-up (2026-12-20)

- Post-fix full suite (31 legs): 23 PASS / 6 recorded PARTIAL / 2
  MISSING / 0 FAIL. The 2 MISSING = audit-B4 fail-closed classifier
  gap: m0-probes + m1-build verdict forms ("all probes built..." /
  "all builds verified...") not enumerated — both legs TRUE PASS
  (exit 0). Evidence: artifacts/m3/m3-suite-20261220-175825.
- FIX: probe classifier `pass|all) RCL=PASS` (fail-closed retained —
  known forms enumerated, unknown still MISSING). Verified:
  --legs m0-probes,m1-build → both PASS (artifacts/m3/cls-fix/
  m3-suite-20261220-193647). Corrected profile: 25 PASS / 6 recorded
  PARTIAL / 0 FAIL / 0 MISSING — matches the pre-audit-fix baseline
  (no leg outcome changed by the audit fixes).
- m0 FAIL form checked: "see FAIL / FLAGGED / DEFECT" → see → FAIL ✓.

## Pre-launch path validation — work package COMPLETE (2026-12-20)

- Owner directive (AGENTS.md hard rule 7): validate disc/image/ROM
  paths BEFORE every emulator launch — fail-fast, never waste emulator
  time on broken paths.
- Audit: 61 m0run launches + direct launches across 27 files; per-site
  classification (self-built+read-back / external-reference / ROM arg).
  **17 files edited, 40 guard changes, 0 launch sites unsafe-unfixed.**
  m2×12 + m1-neg + m3 already compliant (call-site -s guards / disc_ok
  reference pattern). Verdict semantics unchanged for validated paths.
- Quirk fixed (guard-audit report): run-m6-adfs-printf.sh M0RUN_EXPECTED
  was a non-exported bare assignment (m0run never saw the expected-
  marker record) — exported now.
- Verification: sh -n all 17 edited + find tests bench xargs sh -n ALL
  OK; git status = exactly the 17 intended files. Static-only per
  constraint — the definitive full-suite rerun (all guards) follows.
- Snapshot quirk recorded: frozen build/m3/snap-* copies are unguarded
  (historical); new snapshots inherit the guards.

## Tube §I evidence-integrity fix + §K false-FAIL (2026-12-20, owner observation)

- Owner observation: "ran a test on beebem for the tube second processor
  on a standard BBC B machine with no 2nd processor connected" — CONFIRMED
  by source inspection. Root cause: b-em's CLI tube flag is -t<N> (INDEX
  into tube_defaults; main.c arg[0]=='t' → sscanf %i). The runner passed
  `-tx "6502 External"`: sscanf fails on "x" → curtube stays -1; the name
  argument matches no branch → silently inert. Config tube=-1/none →
  NO TUBE attached. §I's "OK: B-Em tube boot rc=0" was MISLABELLED — it
  proved a plain host-model disc boot, not a tube boot. 0-byte log
  consistent. The OLD OK IS WITHDRAWN (recorded here, not silently rerun).
- Fix: §I derives the -t index from the PINNED b-em source (tube_defaults
  entry list; "6502 External" → idx 6, verified; fail-fast on drift +
  6502Tube-ROM sanity check — rule-7 discipline), adds -printstdout
  (uservia PDEST_STDOUT): guest marker "Hello from the 6502 second
  processor!" in the log upgrades the verdict to payload-ran evidence;
  else boot-no-crash scope stated honestly. Header comments synced.
- §K false FAIL fixed: string compare vs mos-nm bare 8-hex ("0000c000"
  != "c000") → numeric compare (§C pattern). The override WAS applied on
  the first run (report load_base=0xc000 + governed_by breadcrumb OK).
- Fixture/runner comment sync: tube-hello.c fit budget 0x3000 → 0xE800
  (owner map); §H header 12,288 B → 0xE800 (59,392 B).
- Rerun of m7-tube pending suite completion (contention discipline).

## .inf sidecars + disc-less-optional work package (2026-12-20, owner directives)

- Owner directives: ".inf sidecars — All files" (unconditional, no flag)
  + "make sure we can run beebcc without building a disc image, that
  should be optional".
- driver/beebcc.py: CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, MSB-
  first, no reflect, no final XOR; KAT '123456789' → 0x29B1) + .inf
  emission for every linked output kind: FILE.bin → FILE.inf +
  FILE.bin.inf; disc → sidecars ALONGSIDE (disc bytes unchanged —
  golden hashes pinned, verified); FILE.rom → load/exec = actual
  payload placement &8000+header-end (workspace-independent); -S/-c →
  no sidecar (no linked geometry). load/exec = effective load base
  (-mload-base overrides included).
- Disc-less first-class: .bin/.rom builds invoke NO disc builder
  (mkssd/mkadfs/beebdisc) — asserted per build log, not intent.
- tests/driver/run-inf.sh (new): 15 PASS / 0 FAIL / 0 UNAVAILABLE —
  director RE-RAN independently (verdict PASS rc=0): sidecar parse via
  beebdisc read_inf, CRC recomputation over exact bytes, -mload-base
  flow, golden disc hashes unchanged (B4), beebdisc package round-trip
  + mkssd read-back OK. Director fix: runner note() discarded stdout
  (tee >/dev/null) — repo convention is stdout verdicts (suite
  classifier consumers); fixed to tee both.
- README: sidecar/disc-less note added (director, post-agent — agent
  permission scope is code/tests only). m1 manifest check + m5-4b
  runner: PASS (agent-run).

## Suite integrity: honest record + process rule (2026-12-20)

- Guards suite (m3-suite-20261220-194454): legs 25 PASS / 6 recorded
  PARTIAL / 0 FAIL / 0 MISSING (manifest-parse complete; frozen
  snapshot) — but SUITE VERDICT: FAIL (INTEGRITY VIOLATED: DRIFT /
  VIOLATED / CONTAMINATED). Cause: DIRECTOR activity during the run —
  drift: tube/.inf tree edits + tube §I commit; nowow: m7-tube v3
  overwrote artifacts/m7-tube/wp3/*; contamination: docs/README/tools
  edits + tools/__pycache__. The same pattern compromised 175825
  (mid-run README/hygiene commit).
- §9 discipline: verdict stays FAIL; the leg profile is valid as data,
  not as a clean-suite claim. Clean rerun queued after the integration
  commit, zero interference (AGENTS.md hard rule 8 codifies this).
- m7-tube v4 (post-fix, director): rc=3 PARTIAL (known UNAVAILABLE set:
  §J beebjit-Tube; §I scope). §K FULL PASS (override in effect, _start
  @ &C000 numeric compare; rejections 0x0400/0xF400/0xF800/zz/.rom all
  rc!=0, no artifacts promoted). §I: tube attached (-t6 derived from
  pinned b-em source), rc=124 controlled timeout, boot-no-crash;
  -printstdout capture EMPTY (0-byte log) — payload-ran evidence
  UNAVAILABLE in b-em headless (WP1 §6; hardware confirm deferred per
  0010/decision 4). §C stack floats post code/data (stack_start &08D8,
  __stack &10D8 <= ceilings); §H mandel7 5,938 B vs 59,392 B budget.
- Integration commit: tube package (manifest/driver -mload-base/
  memory-report/link.ld + docs 0006-append/memory-guide/README) +
  .inf package (driver emission + tests/driver/ + README note) +
  §I wording (tube-attached in rc=124 branch) + rule 8.

## Clean full-suite rerun — DEFINITIVE verdict (2026-12-20)

- m3-suite-20261220-202919 (zero interference per rule 8): 31 legs —
  25 PASS / 6 recorded PARTIAL (m2-files, m2-exitbrk, m5-sideways,
  m5-adfs, m8-release, rom1 — the known set) / 0 FAIL / 0 MISSING;
  manifest-parse complete (31/31); **M3 INTEGRITY: CLEAN**; SUITE
  VERDICT: PARTIAL (recorded, not passes), exit 3.
- This supersedes the two integrity-compromised runs (175825,
  194454) as the definitive profile: all 40 path guards + classifier
  `all` form + tube/.inf changes landed, tree stable for the full run.

## Documentation-polish pass (2026-12-20, owner-directed nits)

- README.md: internal tags removed — `-mload-base` row rephrased for
  external users ("for example, overriding tube-6502's default &0800";
  owner-directive/0006 history stays in this log + the decision record);
  `.inf` paragraph "(owner directive 2026-12-20)" dropped.
- docs/troubleshooting.md: stdio-file-I/O bullet path corrected —
  MOS file bindings are `<bbc/mos.h>` (targets/platform/bbc/bbc.S;
  19 osfile/osfind/osgbpb hits verified); lib/src/bbc-lib.c provides
  utoa/itoa, not MOS file bindings.
- lib/include/bbc/shadow.h: bbc_sh_mode_on() doc comment synced with
  lib/src/bbc-shadow.c — MOS-version gate FIRST (OSBYTE &00 X>=3;
  MOS 1.20 safely returns 0 instead of &EF's false ON), then &EF
  semantics (X=0/Y=255 in; exit X=0 => ON).
- Verification: diff = 3 files, comments/Markdown only (driver/tools/
  targets/tests/bench/lib/src diff = 0 lines); release-check verdict
  reported with the commit.

## Self-relocation design — kickoff (2026-12-20, owner directive)

- Owner directive: code linked AS IF at the lower execution base
  (e.g. &0E00), actually loaded at &1900/platform default; a small
  stub copies from the loaded base to the execution base. Targets:
  model-b + master128; tube OUT OF SCOPE (already &0800, nothing
  safe below — owner confirmed).
- Mechanism settled by the owner's clarification: ZERO fixups — code
  linked for E has correct absolute addresses at E; the stub is
  position-independent by construction (immediate-only operands:
  L, E, extent, resume target — all link-time symbols).
- Design doc: docs/design/self-relocation.md (DRAFT — floors pending
  docs/hardware/self-relocation-recon.md, researcher dispatched;
  copy-safety proof: forward loop, dst<src, safe even with overlap;
  no SMC in lib/ — checked; .init.000 stub = _start, resume via
  __bbc_crt0_init@E; -mrelocate flag proposed; launcher validates).

## Self-relocation recon — assumption-check verdict (2026-12-20)

- Researcher (Strata) delivered docs/hardware/self-relocation-recon.md:
  owner assumption (&0400 floor under the no-MOS contract) VERIFIED/
  SUPPORTED per machine:
  - Two-tier floor (A3) VERIFIED: MOS-calling → floor = OSHWM =
    current manifest design; relocation = STANDALONE-MODE feature.
  - Master &0400 SUPPORTED-conditional (ARM releases &0400-&0D7F under
    the contract conditions; holes recorded: &0840-&087F sound,
    &0D92-&0D9E trackerball, &0D9F-&0DEF vectors, &0DF0-&0DFF paged
    ROM — inert under contract, documented).
  - BBC B &0400 PARTIALLY SUPPORTED: &0400-&07FF free (BASIC absent +
    no Tube — both conditions hold); &0800-&18FF has NO recorded
    release — contract argument only (the key asymmetry).
  - Below &0400: MOS/OS-owned both machines — never claimed.
  - A2 contract SUPPORTED (all releases conditional on MOS unused);
    NAUG §2.10 recorded only for &0-&6F; page extension via ARM +
    §17.3.3 + wp2 P6a measurement; post-clobber consistency UNAVAILABLE.
- Original "&0E00 destination" CONTRADICTED on BBC B (paged-ROM WS page;
  OSHWM=&1900) — superseded by the &0400 ask, recorded (recon §7).
- 8 contradictions/unknowns recorded, none dropped; four measurement
  probes (recon §9) would close the BBC B gap + related items —
  director/owner decision pending. Design §5 updated; Q2 (toolchain
  fixups) deprioritized (mechanism settled — zero fixups).

## Self-relocation — owner decisions recorded (2026-12-20)

1. BBC B &0800-&18FF gap: run the recon §9 probes FIRST (recorded
   evidence before the design commits).
2. Flag shape: -mrelocate=<0xHEX> confirmed.
3. Master: proceed both machines under the standalone contract (holes
   documented inert-under-contract).
Probe wave dispatched (emulator agent, Strata): recon §9 probes 1-4 →
artifacts/self-relocation-probes/ evidence + verdict report; director
integrates into recon §7 + design on landing.

## Owner reaffirmation: static memory model stays (2026-12-21)

- Owner: "keep it as is for now, as long as the programmer knows which
  memory is available they can manage it themselves." Heap-disabled /
  compile-time-fixed memory model CONFIRMED (manifest heap=disabled,
  PLAN §6; no bump/free-list allocator scoped). Rationale recorded:
  programmer-managed memory with memory-map visibility (docs/
  memory-guide.md + feature-table already document the model).
- No doc/code change required — the existing records govern.

## v1.0.0 tag withdrawn (2026-12-21, owner decision)

- Owner: "Is it possible to remove the current 1.0 release tag, I
  don't feel happy labeling it as 1.0 yet." — tag v1.0.0 REMOVED
  locally + on origin (private repo; annotated tag + peel deleted;
  git tag -l empty). Reversible: re-add at owner sign-off.
- References synced: PLAN.md banner + intro + current-task line
  (withdrawal recorded; release content/evidence stand);
  docs/release-notes-1.0.0.md header status note. m8-plan/
  release-evidence left as history.
- Version STRINGS (driver BEEBCC_VERSION / Makefile VERSION = 1.0.0)
  UNCHANGED — owner decision 2026-12-21: KEEP the 1.0.0 strings
  (the code IS the 1.0 content; the release LABEL is what's
  withdrawn; re-tag at owner sign-off). No test/doc churn.

## Release/branch governance policy recorded (2026-12-21, owner directive)

- Owner: after v1.0.0 is final — all future development in its own
  branch; pushes to main locked; merges only via pull request; version
  bumped per merge (+0.0.1 minor / +0.1.0 feature).
- Recorded in AGENTS.md (new "Release and branch governance" section).
- Activation = the sign-off re-tag (until then: director on main as
  now). Prep verified: gh CLI authenticated (repo owner), repo
  private, no workflows yet — branch protection via gh api ready.
- Open: bump enforcement mechanism (checklist vs CI check) — owner
  decision requested.

## Bump-enforcement decision recorded (2026-12-21)

- Owner: CI check on PRs — GitHub Actions workflow verifies the
  version bump (+0.0.1 / +0.1.0 vs main); classification stays a
  judgment call. AGENTS.md governance section updated. Workflow
  authored + tested at activation (with the branch protection).

## README: multi-file build workflow documented (2026-12-21)

- Owner query surfaced a gap: the multi-source workflow wasn't
  documented (only the usage-line `inputs...` + the -c passthrough
  row). Added a "Multi-file builds" subsection to the README:
  single-pass multi-source example (LTO route), per-source -c compile
  + .o link workflow (build-system pattern; crt/stack auto-added),
  the -fno-lto byte-difference caveat between routes, beebdisc
  cross-reference for multi-file discs.
- All claims verified by scratch build this session: single-pass
  multi-source ✓, -c → .o ✓, .o link ✓ (symbols present), byte
  difference LTO vs object route ✓ (hello.bin ≠ hello2.bin, same
  flags), crt/stack auto-add ✓.

## Self-relocation probe wave — verdicts (2026-12-21, emulator agent)

- Evidence: artifacts/self-relocation-probes/REPORT.txt (gitignored
  local; verdicts recorded here + recon + design). Fixtures
  tests/reloc/ COMMITTED this entry (rev-pinned).
- **Verdict matrix**: probe1 (BBC B &0800-&18FF clobber) RUN-FAILED
  — CRASH/RESET; probe2 (Master &0400-&0D7F) RUN-FAILED — CRASH/RESET;
  probe3 (&0F00-&18FF contents) PASS; probe4 (page-1 extent) PASS both
  legs (master via one ASLR-bail retry — host anomaly). No timeouts;
  rc=0-but-crashed fails the run, never passes (§9).
- **§7 closures**: 7-2 CONTRADICTED (region LIVE: NMI &0D00-&0DFF,
  paged-ROM &0E00-&0EFF, RS423 o/p &0900-&09FF; &0800 pattern-
  resistant bytes; entry SP outside fill → not stack collision;
  caveat: probe used OSWRCH — pure MOS-free case not isolated; NMI
  non-maskable → Break danger structural). 7-5 CLOSED (live content
  12-28 B/page; OSHWM=&1900 genuinely claims; NOT font RAM — font
  >= &2c00). 7-6 CLOSED-promoted (page-1 deltas real/large: 254 vs
  54 nonzero; ARM p77 confirmed; *FX-residue confounder noted).
  7-7 CLOSED-negative (Master clobber crashes; NMI/Econet &0D00-&0D7F
  live; fill superset of &0400-&07FF — not isolated).
- **Design impact**: the &0400 floor is NOT established — the
  self-relocation design is BLOCKED pending owner decision (design
  §5 updated: mechanism §§1-4 sound; the DESTINATION is what the
  evidence rejects). Recon §7 integration appended to the recon doc.
- Anomalies/deviations flagged: probe3 gate &2400→&2c00 (measured
  extent __stack=&2be6); probe3 assertion typo + runner hex-in-test
  bugs (fixed, re-run); probe4-master ASLR bail (host, retried once).

## Self-relocation — owner window decision (2026-12-21)

- Owner: common window &0400-&06FF (768 B) BOTH machines — the
  Master-clobber-survived range, applied conservatively to BBC B.
  Re-probe contract-compliant (no MOS service calls: clobber window +
  readback + RTS-exit; boot-chain PRINT proves survival) + phase 2
  (execute a routine FROM the window). NMI/Break caveat structural,
  recorded not tested.
- Sizing consequence recorded: full footprint (code+data+bss+stack)
  <= 768 B — stack shrunk via -mstack-size; tiny-program scope.
- Design §5 updated (window-governed reloc.floor/ceil keys pending
  re-probe). Re-probe dispatched (emulator agent, session retained).

## Self-relocation — owner expanded destination space (2026-12-21)

- Owner: "relocate to any address from &0400 up that is below the
  default — test each address on a 256-byte boundary from &0400 to
  default on each machine; cancel current probes and find the safe
  ranges." Single-window re-probe CANCELLED; per-page safety sweep
  dispatched (21 pages BBC B &0400..&1800, 10 pages Master
  &0400..&0D00; contract-compliant clobber + survival; contiguous
  safe ranges = the destination space; phase-2 execution test on the
  largest range if budget allows). Design §7-4 updated.

## Self-relocation — exit contract (2026-12-21, owner directive)

- Owner: "A relocated program should probably exit by resetting the
  machine, it's not safe to just RTS with the memory in an unsafe
  state." — AGREED + recorded as the design exit contract: relocated
  programs exit via SOFT RESET (&FFFC reset vector), not RTS.
  Rationale: the footprint occupies MOS-owned live structures by
  design (NMI workspace etc.); standalone run leaves hardware unknown;
  RTS returns to BASIC with corrupted NMI workspace → Break crash
  later. Relocated program = RUN-AND-RESET artefact (no return to
  BASIC); crt0 exit path for relocated builds must reset-exit.
- PROBE distinction (sweep unaffected): the page-sweep probe KEEPS
  RTS-exit + RET-OK observation deliberately — it is a safety TEST
  whose verdict depends on exposing clobber-induced MOS corruption
  (a reset-exit would always "succeed" via the ROM reset vector →
  false SAFE verdicts). The probe is not a relocated program.
- Design §2 exit-contract paragraph added. Sweep running (unchanged).

## Self-relocation page-sweep — verdicts (2026-12-21, emulator agent)

- 31 MOS-free clobber+survival runs (beebjit; reprobe-page.c; verdict
  = RET-OK/*RUN-echo). Evidence: artifacts/self-relocation-probes/
  page-sweep/REPORT.txt. Fixtures committed this entry (rev-pinned).
- LIVE pages: BBC B &0D00/&1000/&1100/&1200; Master &0D00 (all
  reproduced). SAFE ranges: BBC B &0400-&0CFF (2304B largest) /
  &0E00-&0FFF / &1300-&18FF; Master &0400-&0CFF.
- CRITICAL caveat: SAFE = survived clobber, NOT released-for-use.
  Cleanly-released subrange BOTH machines: &0400-&07FF (1024B).
  &0800-&0CFF conditionally-released (sound/RS423/soft-key/font/
  Econet — inert under standalone contract); &0E00 BBC B paged-ROM
  false-safe; &1300-&18FF live content (probe3).
- Phase-2 EXEC-OK both machines (code executed from &0400 returns
  cleanly). NMI unexercised (structural caveat).
- Design §5 updated (destination decision pending: &0400-&07FF sound
  vs &0400-&0CFF caveated). Owner decision requested.

## Self-relocation — owner destination decision (2026-12-21)

- Owner: "The end user of the compiler decides where to relocate to,
  the compiler can produce a warning if it wants to inform the user.
  The warning should be short and concise." — design updated:
  -mrelocate=<0xHEX> accepts any E >= &0400 below L; driver emits ONE
  compact caveat warning on footprint overlap with sweep/recon zones
  (LIVE pages, conditional &0800-&0CFF, paged-ROM &0E00, live-content
  &1300-&18FF); warnings inform, never block. Sound guidance range
  &0400-&07FF documented, not enforced.
- Implementation package dispatching (driver flag + stub .S + link.ld
  symbols + relocated-crt0 reset-exit + manifest reloc.floor/caveat
  zones + memory-report plan + docs + tests: reloc fixture,
  byte-identity, warning cases, reset-exit verification).

## Self-relocation — clobber enforcement reconfirmed (2026-12-21)

- Owner observation: "that will probably never work if we are
  overwriting the MOS working memory" — acknowledged as the design's
  dividing line (LIVE pages = MOS-active; conditional &0800-&0CFF =
  feature-dependent; cleanly-released &0400-&07FF = occupiable).
- Decision (question tool): **WARN-ONLY stands** — every caveat-zone
  overlap remains a concise warning, never blocks; the user owns the
  consequence (reconfirms the earlier "user decides" decision).
- Debug agent heads-up sent (current "Bad program" failure is upstream
  — *RUN load rejection, stub never ran; clobber is a downstream
  concern; stub debug markers can be clobber-side-effected mid-copy —
  missing late markers ≠ stub bug).

## STATUS SNAPSHOT + pending directive (2026-12-21 — Basalt engine restart)

- Owner: stop work, status report, Basalt engine needs restarting.
  Debug agent (implementer session) will be interrupted by the restart.
- UNCOMMITTED WIP (12 files — implementation, on disk, survives
  restart): driver/beebcc.py (-mrelocate), lib/include/bbc/lib.h
  (bbc_reset), lib/src/bbc-reset.S, targets/platform/bbc/{reloc-stub.S
  (HAS DEBUG MARKERS — not reverted), reloc-exit.S, link.ld},
  targets/{model-b,master128}/manifest.txt (reloc.floor + caveat
  zones), tools/memory-report.py, tests/reloc/{reloc-fixture.c,
  reset-direct.c, run-reloc-impl.sh}.
- Package state: design FINAL + committed; probes/sweep DONE +
  committed; implementation ~85% built (byte-identity PASS,
  reset-exit + bbc_reset verified, manifests/driver/report done);
  reloc INTEGRATION TEST FAILING ("Bad program" at *RUN — disc
  metadata hypothesis; stub never ran — no 'S' marker); docs NOT
  done; debug markers in stub NOT reverted.
- Resume point (post-restart): debug agent's narrowed scope — disc
  metadata fix → marker revert → green tests both machines → docs
  (README/feature-table/memory-guide) → final report.
- PENDING OWNER DIRECTIVE (not started): "Only test from &0800 to
  base in 256 byte steps" — reloc destination testing scope changes
  from &0400..base to &0800..base (256-byte steps). Await owner go.
- Repo: HEAD 1020eb3 (warn-only reconfirm); suite NOT running;
  release-check PASS pre-WIP.

## Reloc debug — ROOT CAUSE found + fixed (2026-12-21, debug agent wrap-up)

- ROOT CAUSE: the stub's copy loop ended `jmp .reloc_test` — JMP is
  ALWAYS ABSOLUTE → targeted the E-linked address (&042A) while the
  stub executes at L (&1900); iteration 1 jumped to uncopied garbage
  → machine died. Evidence: markers 'S'/'p' emitted then silence
  (the earlier tail-only read missed them — the owner's OSWRCH
  question was the right probe); vonly+RTS returned cleanly; copytest
  worked only because a normal build has E=L.
- FIX (reloc-stub.S rewritten clean, markers removed): bottom-tested
  loop, loop-back via backward RELATIVE BNE (position-independent);
  only absolute jump = final `jmp __reloc_stub_end` (intentionally
  E-based, taken after the copy lands). Header records the PI rule +
  NMOS indexed-indirect deviation.
- Results: reloc-bbc PASS (RELOC-OK + RESET-EXIT-OK: R1-START=1,
  R1-DONE=1, banner=2 re-boot, bytes-at-E == image head). reloc-master:
  reloc WORKS (markers + bytes-at-E) but RESET-EXIT-FAILED — beebjit
  maps &FEE2 to its own exit trap; the master reset path (vector
  &E364) writes the &FEE0-&FEFF tube region → beebjit exits instead
  of re-booting (master-emulation limitation candidate). identity/
  warnings/rejects/reset legs PASS.
- Remaining (NOT started — owner said stop; awaiting go): master
  &FEE2 diagnosis, full `all` re-run, docs pass. WIP uncommitted
  (12 files + stub fix). Pending directive: &0800..base 256-step test
  scope ("don't do this yet").

## Self-relocation — stub fix CONFIRMED by owner disasm (2026-12-21)

- Owner independently disassembled R1 (BBC B reloc fixture, L=&1900) and
  confirmed the fix: clean MOS-free PI stub (ldy #0; zp src=&1900 /
  dst=&0400 / len=&0391=913), loop-back = backward RELATIVE BNE
  (0x194d: d0 d9), the only absolute jmp = final jmp __reloc_stub_end
  (= __bbc_crt0_init, E &0452). Resume chain cld → init-stack
  (SP=&0F91) → call main (&0468); exit __after_main (&045e) →
  jmp bbc_reset (&0462) → jmp ($FFFC). Copy extent &0400..&0790
  (913 B) inside the clean &0400-&07FF guidance range. adc inside main
  safe (cld ran at resume). FIX CONFIRMED — the absolute-JMP bug is gone.
- Open (queued; owner said stop): master &FEE2 diagnosis → reloc-master
  green; full run-reloc-impl.sh all re-run; docs pass (README /
  feature-table / memory-guide). Pending directive: &0800..base 256-step
  test scope ("don't do this yet"). WIP uncommitted (package not green).

## Self-relocation — relocation-destination sweep dispatched (2026-12-21)

- Owner (question tool): RELOCATION-DESTINATION SWEEP on Master 128,
  E=&0800..&0D00 in 256-byte steps, with an OSWRCH at stub entry before
  the copy ("always safe as the memory has not changed yet" — MOS intact
  pre-copy). NOTE: the committed run-reloc.sh "sweep" is a MOS-free
  clobber probe (no relocation copy) — distinct; this is the -mrelocate
  destination sweep, confirmed by the owner over that ambiguity.
- Dispatched implementer (Basalt ses_d6800b4c): (1) stub entry OSWRCH
  (reloc-stub.S, before any store; header-comment exception noted),
  (2) Master destination sweep &0800..&0D00 (load &0E00, -master,
  *FX2,1/*FX3,5 boot) — verdict = stub-ran + program-ran + clean exit;
  Master re-boot detection N/A (reset exit -> &FEE2 beebjit trap, known
  limitation, NOT a reloc failure), (3) reloc-bbc regression with the
  marker. Evidence under artifacts/, rule 7, no commits.

## Self-relocation — Master relocation-destination sweep RESULTS (2026-12-21)

- Owner directive (question tool): relocation-destination sweep, Master
  128, E=&0800..&0D00 (256-byte steps), OSWRCH at stub entry before the
  copy ("always safe as the memory has not changed yet"). Implementer
  (Basalt ses_d6800b4c) delivered: stub entry marker 'S' ($53,
  lda #$53/jsr $FFEE before any store) + sweep-master leg + reloc-bbc
  regression. NO commits (WIP package remains uncommitted).
- Sweep (L=&0E00, copy extent=0x396=918 B, all rc=0):
  &0800 CRASH (gap 1536 — NOT self-overwrite; footprint clobber, and
  non-monotonic with &0900/&0A00 passing — open question);
  &0900 RELOC-OK (gap 1280); &0A00 RELOC-OK (gap 1024, MARGINAL — 106 B
  headroom); &0B00/&0C00/&0D00 COPY-RESUME-FAILED (gap 768/512/256 <
  extent).
- DESIGN FINDING (§3 refinement): the forward copy's "write head trails
  the read head" protects unread SOURCE bytes, but when gap (L−E) <
  image extent the write head reaches L mid-copy and OVERWRITES the
  EXECUTING stub's own code → crash. Safe destinations require
  L−E >= image extent. Measured; recorded in each verdict.txt.
- Extent is fixture-specific: larger programs shrink the safe E range.
- &FEE2: Master re-boot detection N/A (reset exit writes &FEE0-&FEFF
  tube region -> beebjit exit trap -> clean rc=0); verdict = stub-ran +
  program-ran + clean exit. Known Master limitation, not a reloc failure.
- Regressions: reloc-bbc PASS (RELOC-OK + RESET-EXIT-OK, marker present),
  identity PASS (both goldens unchanged).
- Evidence: artifacts/self-relocation-impl/reloc-sweep-master/
  (E0800..E0D00 verdicts + bjj captures + sweep-summary.txt).
- OPEN decisions for owner: (1) driver check L−E >= extent (reject /
  warn / none)? (2) sweep-master gates `all` (4 expected failures ->
  rc=1) or stands as exploratory report? (3) design §3 refinement text.

- Owner decision (question tool): sweep-master = EXPLORATORY REPORT —
  it maps usable destinations and does NOT gate the `all` wave verdict
  (the 4 unusable destinations are findings, not bugs). Runner change
  (make sweep-master non-gating in `all`) queued for package
  finalization. Self-overwrite guard decision: owner asked for detail;
  explained (write head overwrites executing stub when gap < extent);
  re-asked.

## Self-relocation — owner directive: stub to END of image (2026-12-21)

- Owner (guard question): "place the stub at the end of the program and
  start execution there either with the file EXEC value or a JMP."
- Mechanism: the stub executes from the image head, so the forward-copy
  write head (E+i) reaches it at i=gap when gap < extent (self-overwrite,
  measured &0B00+). At the image END the write head reaches it only at
  i=gap+extent-stubsize >= extent once gap >= stubsize (~82 B) — true for
  any real destination. Constraint relaxes gap >= extent (918) -> gap >=
  stubsize (~82); E may climb to L-82. Copy completes, stub jumps to the
  code head E+0 (crt0). Exec address = stub's end-of-image location
  (EXEC-value route) or a head JMP; link.ld places the stub section last.
  Non-reloc builds keep crt0 at head (byte-identity preserved).
- Guard (warn/reject L-E>=extent) superseded by this redesign; a guard
  for the residual gap>=stubsize is optional (rarely fires).

## Self-relocation — stub-to-END redesign COMPLETE + verified (2026-12-21)

- Owner directive (guard question): "place the stub at the end of the
  program and start execution there either with the file EXEC value or
  a JMP." Implemented: stub section .bbc.reloc_stub at the IMAGE END
  (link.ld interleaves it after the .data LMA); disc EXEC = L +
  __reloc_stub_off (*RUN jumps straight to the stub, no trampoline);
  stub final jmp -> code head E+0 (__reloc_dst = __bbc_crt0_init);
  entry OSWRCH 'S' marker kept first.
- Constraint relaxation (measured): stub-at-END drops the self-overwrite
  requirement from gap >= extent (918 B) to gap >= stub-size (87 B) —
  E may climb to L-87. Master sweep: &0B00/&0C00/&0D00 (gaps 768/512/
  256) FLIPPED to RELOC-OK; &0900/&0A00 OK; &0800 FINDING (non-gating,
  gap 1536 >= 87 => NOT self-overwrite; separate LIVE-&0D00 clobber).
- Full `all` wave PASS (exit 0, FAIL=0 UNAVAILABLE=0): identity (both
  goldens byte-identical + reloc differs), warnings 3/3, rejects 9/9
  (both.bin exec=0x20B0=L+0xB0), reset RESET-OK, reloc-bbc RELOC-OK +
  RESET-EXIT-OK, reloc-master RELOC-OK (re-boot N/A: &FEE2 trap).
  Evidence: artifacts/self-relocation-impl/reloc-stub-end/.
- Extent 918 == prior wave (stub moved, not added); stub_off 831 +
  stub_size 87 = 918; len==filesize asserted at every static gate.
- Runner: sweep-master NON-GATING (owner decision — exploratory report;
  build/static/disc failures still gate); static gate strengthened
  (_start==crt0==E head; stub@end jmp E+0; marker 'S' first; len==
  extent; inf=L/(L+off)).
- Docs: design §1-§4 aligned to stub-end (mechanism, layout, copy-
  safety constraint, launcher line) + §3 sweep table filled; README
  `-mrelocate` synopsis/flag-row/.inf-note; memory-guide self-reloc
  section. feature-table.md deliberately NOT touched (-mrelocate is a
  linker/compiler feature, not an M2 runtime facility — table
  semantics don't fit).
- Files: driver/beebcc.py, targets/platform/bbc/{reloc-stub.S,link.ld},
  tools/memory-report.py, tests/reloc/{run-reloc-impl.sh,reloc-fixture.c,
  reset-direct.c}, targets/{model-b,master128}/manifest.txt,
  lib/include/bbc/lib.h, lib/src/bbc-reset.S, targets/platform/bbc/
  reloc-exit.S. NO toolchain source edits (installed-copy link.ld sync
  is gitignored build/).
- Residual: gap>=stub-size (87 B) unguarded by driver (optional guard,
  rarely fires — E<L keeps source safety). &0800 separate-clobber
  finding documented, non-gating. Bootstrap platform-hash marker stale
  vs edited link.ld source (next bootstrap reinstalls — expected).
- v1.0.0 sign-off still pending owner; re-tag activates branch
  governance.

## Pre-publication audit + PII sanitisation + full suite (2026-12-21)

- Owner directive: make repo public + go 1.0 → full pre-publication audit.
- AUDIT: no secrets/keys (tracked or history); no copyrighted material
  (tracked or history; .gitignore correct); licence clean (MIT + pinned
  Apache/LLVM ref, attribution intact); no submodules/tags/stash/Actions
  secrets; repo PRIVATE. PII FOUND: user-filesystem paths (home
  workspace, shell-home, user-local bin) across 22 tracked files + owner handle; git commit
  metadata (name/email/hostname) in every commit.
- OWNER DECISIONS: (1) remove all personal info; (2) "nothing outside the
  repo referenced at all — everything inside the project structure, not
  other locations of the user's filesystem (apart from system tools
  installed locally)"; (3) leave git commit history for now (no rewrite);
  (4) sanitise after the suite lands. LICENCE holder + mkrom.py copyright
  KEPT (intentional attribution).
- FULL SUITE (run-m3-suite.sh --all, HEAD 5e7cd61): VERDICT PARTIAL
  (exit 3), 24 PASS / 6 PARTIAL / 0 FAIL, integrity CLEAN. The 6 PARTIALs
  are the 4 documented M8 known-partials (m2-files/exitbrk/sideways/adfs)
  + rom1 (B-Em service-call gap, beebjit proves) + m8-release (git
  tracked-set basis unavailable in the suite snapshot context; version
  checks passed). NO regressions from the self-relocation commit.
- SANITISATION (completed): INFO_PL home default → BEEBCC_INFO_PL
  override-only in 5 runners (graceful UNAVAILABLE preserved); all
  doc/comment home-path refs generalised (tool/upstream names kept, no
  user-filesystem paths) across 24 tracked files. Whole-repo grep: sole
  residual is the repo's own public GitHub path (progress.md:48, kept per
  owner — repo identity, not a filesystem location); LICENCE holder +
  mkrom.py copyright kept (attribution). AFFECTED-RUNNER RE-RUN
  (m1-build/m2-core/m2-bindings/m2-files/m2-rtin): 4 PASS, m2-files
  PARTIAL = documented M8 known-partial (NAUG OSFILE-A=5 divergence, ADR
  0003; INFO_PL there is a dead var — unaffected). No regression.

## v1.0.0 sign-off + activation (2026-12-21)

- Owner: v1.0.0 sign-off + re-tag; make repo public + full activation
  (branch governance). The main lock needs the repo public (branch
  protection 403 on private free tier) — owner approved the flip.
- Repo PRIVATE→PUBLIC (gh repo edit --visibility public); branch
  protection now reachable (GET 404 not-protected, was 403).
- Version-bump CI authored + tested at activation: tools/
  check-version-bump.py + .github/workflows/version-bump.yml. PRs to
  main must keep the Makefile VERSION mirror == BEEBCC_VERSION and bump
  it by exactly +0.0.1 (patch) or +0.1.0 (feature). Implementer
  unit-tested (9 cases + git-ref + real-repo extraction); director
  independently spot-checked (patch/minor PASS exit 0; no-bump /
  mirror-mismatch / wrong-bump FAIL exit 1).
- Re-tag v1.0.0 = activation; main locked via branch protection
  (enforce admins). Future development on feature branches, merges via
  PR only; every merge bumps the version.

## Post-v1.0.0 hygiene package (2026-12-21)

- Owner: repo PRIVATE again (owner-side); "spotless tree" (sanitise the
  doc-level residuals); bump actions/checkout to the latest version that
  works.
- checkout v4 → v7 (latest v7.0.1; node24 runtime, ubuntu-latest OK;
  no breaking changes in the v7 line).
- Doc sanitisation (3 residuals): beebjit-aslr.md kernel fingerprint
  (7.3.8-arch1-1 → "Linux x86_64"); bem-headless.md user-log size note
  (~495 MB → generalised); m0-inventory.md localhost:8081 ×2 → local
  SearXNG service. Owner grep clean: remaining b-emlog.txt refs are
  functional (isolated-$BEMHOME runner copies, evidence quotations,
  repo-local artifacts paths) + progress.md:48 repo URL (kept per owner).
- Version 1.0.0 → 1.0.1 (+0.0.1 minor — governance: bump rides the PR).
- gh re-authenticated by owner (keyring) — GitHub API restored.
- Repo visibility: owner kept it PUBLIC (2026-12-21, "no serious risks")
  after a brief private flip by the director — reverted. Side effect
  recorded: the private window wiped branch protection (404); main lock
  re-armed identically (strict version-bump check, enforce_admins,
  review count 0, no force-push/delete).

## FP §13.1 declared-delta owner sign-off (2026-12-21)

- Owner sign-off (question tool): P1 float core +1,686 B over the 2,048 B
  target (1.8x; 28.7% under libcrt same-set 5,239 B); P2 double+conversions
  +5,979 B over 5,120 B (2.2x; 64% under libcrt same-set 31,641 B); scratch
  37→48 B (sanctioned PLAN:441-442). FP Phase 1 = fully closed. Remaining
  FP items: integration-suite rerun (below), ZP dynamic probe (deferred
  optional).

## Full-suite rerun (b05c48b, in-project B-Em) — VERDICT FAIL (integrity); diagnosis + fix

- Run m3-suite-20261221-214236 (jobs 1; HEAD b05c48b, tree clean): 31 legs —
  16 PASS / 15 PARTIAL / 0 FAIL. Integrity: tree-drift CLEAN, no-overwrite
  INTACT (21242/21242), contamination CONTAMINATED — 1 file:
  build/upstream/beebjit/beebjit_frame_0.bgra (beebjit defaults: frames-dir
  "." × max_frames 1; one leg ran beebjit with cwd in the real-tree
  build/upstream/beebjit). §9: VIOLATED = suite FAIL, never waived; leg
  outcomes stand as data. Stray file removed (not evidence; listed in
  contamination.txt).
- Baseline comparison (111210 @ 5e7cd61: 25 PASS / 6 PARTIAL): 9 flips —
  (a) INFO_PL sanitisation effect ×4 (m1-build/m2-core/m2-bindings/m2-rtin:
  BEEBCC_INFO_PL override-only — external-tool sections UNAVAILABLE by
  design on a clean/public tree, §9 not-passes; baseline predates
  sanitisation); (b) isolated B-Em home missing (/tmp/opencode/bem-home
  cleaned) ×5 (m2-runtime/launcher/m5-build/m5-shadow/m5-demo: B-Em
  sections UNAVAILABLE — correct §9 behaviour). Home RESTORED per
  bem-headless.md §3 (clone cfg, model=3).
- Fix + clean rerun dispatched: identify the frame-writing invocation
  (consoles/replay + m0run CWD logic), redirect frame output to the leg
  evidence dir; rerun to CLEAN integrity. Expected post-fix: baseline
  PARTIALs (known dispositions) + INFO_PL-by-design PARTIALs only —
  all-legs-green is unattainable on a clean public tree by design
  (external tool not referenced; §9 UNAVAILABLE ≠ pass).

## Clean full-suite rerun — VERDICT PARTIAL, INTEGRITY CLEAN (2026-12-21→22)

- Run m3-suite-20261221-234201 (HEAD 4099ee1, version 1.0.2, tree clean;
  window 2026-12-21T23:42:01Z → 2026-12-22T00:27:42Z, ~45.7 min):
  31 legs — **21 PASS / 0 FAIL / 10 PARTIAL / 0 MISSING**.
  **M3 INTEGRITY: CLEAN** — tree-drift CLEAN, no-overwrite INTACT
  (21348/21348), contamination CLEAN (0 files). Verdict PARTIAL (exit 3)
  — recorded, not passes (§9).
- Baseline comparison (111210 @ 5e7cd61: 25 PASS / 6 PARTIAL): delta fully
  explained — the 5 B-Em-home legs back to PASS (m2-runtime, launcher,
  m5-build, m5-shadow, m5-demo); the 6 baseline PARTIALs stand
  (m2-files, m2-exitbrk, m5-sideways, m5-adfs, m8-release, rom1); the 4
  INFO_PL legs PARTIAL BY DESIGN (m1-build, m2-core, m2-bindings, m2-rtin
  — BEEBCC_INFO_PL override-only; external tool not referenced on a clean
  public tree; 25−4=21 PASS). Zero unexplained anomalies.
- Prior run (m3-suite-20261221-214236 @ b05c48b) VERDICT FAIL (integrity
  CONTAMINATED) — attribution CLOSED:
  * Writer: EXTERNAL — ../BEEBCC-Test ("my-bbc-app" Mandelbrot workspace,
    Master 128 MODE 129) ad-hoc beebjit runs with `-frame-cycles` and
    default frames-dir "."; its session CWD was this tree's
    build/upstream/beebjit (Makefile `cd $(BJJ_DIR) && … ./beebjit`).
    Session outputs show frame captures at 21:48:45 / 21:50:50, matching
    the contamination mtime (~21:50) inside the suite window (anchor
    21:42:37).
  * Suite legs EXONERATED (negative evidence): all 62 m0run beebjit
    invocations + 1 direct run pass no frame-cycles/frames-dir (zero hits
    across meta.txt / consoles / replay / snapshot); beebjit v0.9.8 saves
    a frame ONLY when frame_cycles > 0 (main.c:677-680; default 0 at
    :138) — verified empirically against the pinned binary (sha
    12ddf575…): plain run → no .bgra; -frame-cycles 1 → writes.
  * Premise correction (implementer): suite beebjit CWD is
    $SNAP/build/upstream/beebjit, which SYMLINKS to the real tree
    (run-m3-suite.sh:152) — CWD resolves into this tree, but no leg run
    could produce the file (no frame flag). BEEBCC-Test's Makefile itself
    carries no frame flags — the captures were ad-hoc runs.
  * Resolution (owner decision 2026-12-21): BEEBCC-Test to use its own
    private BEEBCC copy — the cross-tree interaction is removed at the
    root; suite windows stay clean regardless of that workspace's
    activity.
  * Residual risk (implementer): recurrence possible if any external
    session runs `cd BEEBCC/build/upstream/beebjit && beebjit
    -frame-cycles …` during a future suite window — the strict check
    catches it (worked as designed here); the fix is scheduling, not code.
- No code change, tests/ untouched — the strict integrity check working
  as designed is the correct behaviour. This PR is the record + the
  governance bump (1.0.2 → 1.0.3, +0.0.1 minor).

## Audit finding 3 landed — string-library conformance (2026-12-23)

- BEEBCC-Audit-1.0.4 finding 3 (three pinned-libc C99 violations:
  strncat NUL, strrchr terminator, strstr empty haystack): fixed via
  lib/src/bbc-strings.c overrides (strong strncat/strrchr beat the weak
  libc members; strstr is STRONG in libc.a → collision →
  -Wl,--wrap=strstr mechanism; ADR 0017) + owner decision 2026-12-23:
  driver auto-wires into EVERY link (conformance by default; dead-strip
  = zero cost when unreferenced; FP-wiring precedent position).
- Branch fix/audit-3-strings: 6717776 (overrides + tests + contract;
  verifier commit 05182ec rebased) + de0f658 (auto-wiring; b90a77e
  rebased) + docs/bump commit.
- Verification (implementer + director): identity goldens byte-identical;
  default-conformance proof (plain build: STRNCAT-OK AUD3-OK STRDONE
  f=0000 d=0000); dedupe byte-identical (lld wrap idempotent); matrix
  8/8 post-wiring; negative control reproduces detection (STRNCAT-FAIL
  f=0002, AUD3-FAIL f=0004 — tests enforce, not the wiring); rt-str
  target section exit 0; host oracles 7/7; m1 PARTIAL (info.pl only,
  zero FAIL); m7-tube byte-identity gates == baseline; rom1 driver .rom
  gates PASS; tube-6502/.rom/-mrom-lang wiring verified by disassembly.
- Docs: feature-table note 2 → RESOLVED conformant-by-default
  (STRNCAT-DEV retired); ADR 0017 created; README Known-caveats line.
- Version 1.0.5 → 1.0.6 (+0.0.1 minor — governance bump rides the PR).
- Residual edge recorded (ADR 0017): dedupe is source-path-based; a
  pre-built .o from bbc-strings.c (old-contract artifact) would not be
  deduped — old contract retired.
- Audit findings done: 1, 2, 3. Remaining: 4, 5 (queued) + final
  clean-window suite + release matrix + per-profile checks.

## Audit finding 4 landed — release-gate verdict propagation (2026-12-23)

- BEEBCC-Audit-1.0.4 finding 4 (High): smoke UNAVAILABLE exited 0 →
  release-check leg() recorded OK → aggregate PASS despite no execution.
  Fixed: three-state verdict propagation (rc 0 OK / rc 3 PARTIAL / other
  FAIL; aggregate FAIL > PARTIAL > PASS; release-check exits 0/3/1).
  KEY DISCOVERY: GNU make masks recipe rc to 2 — true-rc contract needs
  scripts: tools/mkgate.sh (leg runner), tools/smoke.sh (smoke body,
  UNAVAILABLE → exit 3), tools/release-gate.sh (gate body,
  --build-only subset). Makefile targets are thin wrappers.
- `make release-check-build` = BUILD-ONLY (clearly named, "NOT the
  release gate"); `make test` wording fixed (scope <= m4-3 ONLY, 21 of
  31 legs); new `make test-all` = complete suite (--all).
- Path matrix: tests/m8/test-release-gate.sh — 19 cases (success /
  unavailable / failed / missing / timeout / precedence; direct + make;
  E2E FAIL-beats-PARTIAL) ALL PASS; run-m8-release.sh PASS 11/11 (F2
  adapted to new wiring, intent preserved). Director re-ran the matrix:
  ALL EXECUTED CASES PASS.
- README: BEEBCC_TOOLCHAIN export note (install step 5); opt4 example
  4 → 1 (valid 0-3, confirmed by finding-5 worker); make-targets table
  (test scope, test-all, gate three-state + true-rc caveat,
  release-check-build).
- Version 1.0.6 → 1.0.7 (+0.0.1 minor — governance bump rides the PR).
- Audit findings done: 1, 2, 3, 4. Remaining: 5 (landing next) + final
  clean-window suite + release matrix + per-profile checks.

## Audit finding 5 landed — beebdisc boot-option preservation + atomic writes (2026-12-23)

- BEEBCC-Audit-1.0.4 finding 5 (Medium): packaging unrelated files into
  a disc with an existing !BOOT forced *OPT 4 to 3 (EXEC). Fixed: the
  existing option is preserved (default 3 only when a NEW boot file is
  supplied); mkssd --boot-file hard-forces opt=3 upstream, so the DFS
  path restores the preserved option post-build via the cmd_opt4 byte
  patch (0x106 bits 4-5); mkadfs honours --bootopt verbatim.
- Atomic final writes: new atomic_write_image (sibling mkstemp temp →
  write → flush+fsync → structural verify → os.replace; temp unlinked
  on failure) applied to ALL final-image sites (package_dfs SSD+DSD,
  package_adfs, cmd_title, cmd_opt4, cmd_blank); grep 'open(image,
  "wb")' → zero remaining.
- New leg I (tests/beebdisc/run-beebdisc.sh): I1 opt {0,1,2,3} ×
  SSD/DSD/ADFS preserved across unrelated package (12/12); I1b new
  !BOOT → default 3; I2 untouched-file bytes AND attributes deep-compare
  (locked file + !Boot, all fields except sector start — pre-existing
  re-allocation); I3 atomicity (success replace / verify-rejection /
  replace-failure — original intact, no residue). Full leg 27 PASS,
  0 FAIL (pre- and post-commit).
- Pre-existing note: run-inf.sh PARTIAL/UNAVAILABLE in the bare
  worktree (pinned toolchain not bootstrapped there) — env condition,
  not a code result.
- Version 1.0.7 → 1.0.8 (+0.0.1 minor — governance bump rides the PR).
- Audit findings done: 1-5. Remaining: final clean-window suite +
  release matrix + per-profile checks + support-matrix distinction.

## Suite 20261223-043325 (9b650a9) — VERDICT FAIL (integrity); director-caused contamination (recorded)

- Legs: 31 — 21 PASS / 0 FAIL / 10 PARTIAL / 0 MISSING — exactly the
  predicted shape (5 B-Em-home legs green incl. m2-runtime rt-str
  conformance; 4 INFO_PL-by-design PARTIAL; 6 baseline dispositions).
  PRs #6-#9 introduced NO leg regressions.
- Integrity: tree-drift CLEAN, no-overwrite INTACT (21847/21847),
  contamination CONTAMINATED — 1 file: tools/__pycache__/
  beebdisc.cpython-314.pyc. Cause: director ran the WP1 repro
  (python3 driver/beebcc.py) INSIDE the suite window; the driver
  imports tools/beebdisc.py → Python wrote the bytecode cache into the
  repo (/tmp-scoped repro, unanticipated import side-effect). Rule 8
  violation by the director — §9: VIOLATED = FAIL, never waived; leg
  outcomes stand as data. Residue removed (not evidence; listed in
  integrity/contamination.txt).
- Repeat decision: the clean-window repeat is the WP6 QUALIFICATION
  suite at the final (1.0.9) revision — re-running 9b650a9 now would be
  superseded by the remediation PR within hours. This run's leg data
  remains the intermediate (post-original-fixes) evidence.
- Lesson recorded: repro scripts that run repo Python during a window
  must set PYTHONDONTWRITEBYTECODE=1 (or run outside the window).

## Audit follow-up remediation WP1-WP5 (2026-12-23, v1.0.8 @ 9b650a9)

- Independent follow-up audit (v1.0.8, 9b650a9): all five original
  reproductions pass; one remaining data-loss defect (WP1 HIGH), one
  test-infrastructure defect (WP2 MEDIUM), suite-integration +
  verification + qualification obligations (WP3-WP7).
- WP1 (bb2b19f): preflight_outputs() canonicalisation upgraded from
  os.path.abspath (lexical) to realpath + device/inode identity —
  symlink/hardlink/parent-dir/chained aliases rejected before ANY
  deletion; dangling links, directories, FIFOs, conflicting outputs
  refused; all output kinds + derived artifacts covered; sibling
  defect caught+fixed (strings_dupe abspath→realpath); residuals
  recorded (TOCTOU external — flock-bounded; makedirs-on-file —
  pre-existing; driver-internal inputs post-preflight — outside
  contract). New suite tests/driver/run-alias-preflight.sh: A01-A20 +
  negative controls (pre-fix impl reproduces deletion in isolated /tmp).
- WP2 (5021645, cherry-picked from fix/audit-followup-2):
  tests/m8/lib-hide-restore.sh — absent emulator = valid initial
  condition (audit repro no longer dies); move-tracking; restore-only-
  own; no-clobber backups; EXIT/INT/TERM traps (real-signal verified);
  fixture isolation (cp -RL — caught cp -R symlink propagation that
  would let snapshot bootstrap rewrite the live SDK clone); 12-case
  matrix + make-wrapper rc-masking documented/tested.
- WP3 (6f0f8bf + 251cea2 director docs): legs.conf +3 legs
  (alias-preflight, release-gate-test, reloc-audit — scope m5-5,
  unique ids, evidence paths, verdict modes; 34 legs total; m4-3 gate
  stays 21); no duplication (audit-3 rides m2-runtime rt-str; audit-5
  rides beebdisc leg I); no recursion; live installs untouched.
  README/Makefile counts 31→34 (director-applied, rule 6).
- WP4 (qa, independent): 17 commands green — host oracles 7/7; run-inf;
  reloc-audit 34; beebdisc 27; alias-preflight 20+negctl; release-gate
  matrix (skips 0); m8-release 11/11; release-gate --build-only + FULL
  (real PASS, smoke genuinely executed); m4-1/m4-2/m4-3-install/
  m4-3-clean; rom1 (rc=1 = UNAVAILABLE⇒PARTIAL convention, 0 FAIL,
  pre-existing B-Em gap); rom2 12/0; m7-tube honest PARTIAL (2
  pre-existing environmental); m2-runtime FULL PASS (rt-str STRNCAT-OK
  AUD3-OK STRDONE f=0000 both variants). Three independent repros PASS
  (WP1 alias rejection intact-fs; WP2 absent-emulator survival; WP5
  byte-identity 619 B sha-identical). Requirements coverage: WP1 all,
  WP2 all, WP3 static + legs 3/3. --legs dev-run: legs PASS, suite
  FAIL (integrity — external contamination, see incident below).
- WP5 (performance, Strata): NO REGRESSION — zero deltas on every
  metric: sieve ×4 opts byte-identical (1356/690/619/651, sha ==
  baseline), py65 cycles EXACT vs audit (Δ=0, cks 6998, oracle 309
  primes), native bench REPEATS=5 window 504,000 spread 0 + 4-level
  matrix identical both trees, hello ×4 byte-identical, goldens PASS,
  oracles 7/7, maps + memory-report identical (FITS), nm sweep (no
  string/libfp deps; __memset linked-uncalled, __mulhi3 baseline),
  ABI intact. Honest self-disclosure: evidence copy 06:17:15Z landed
  in the QA dev-run window → its CONTAMINATED verdict (their pre-check
  stale; recorded in evidence README).
- Integrity incidents (both recorded, never waived): (1) suite
  20261223-043325 FAIL — director __pycache__ (see entry above);
  (2) --legs dev-run 20261223-061444 FAIL — WP5 evidence files
  (18) in-window. Conversion: clean-window full suite at 1.0.9
  (qualification, this work package) — includes the three new legs.
- Version 1.0.8 → 1.0.9 (+0.0.1 minor — single maintenance PR per
  WP7; no tag without owner sign-off).

## Integrity incident 3 — suite 20261223-062326 FAIL (systematic pycache) + fix

- Qualification suite @ 8488bae (34 legs): 24 PASS / 0 FAIL / 10 PARTIAL
  — ALL THREE NEW LEGS GREEN in-suite (alias-preflight 4.5s,
  release-gate-test 70.5s, reloc-audit 9.1s) — WP3 integration
  verified; dev-run contamination conversion complete (legs valid).
  Verdict FAIL — integrity CONTAMINATED: 3 files in REAL-tree
  tools/__pycache__ (streamcheck 06:52:08, beebdisc 06:59:12,
  mkrom 07:01:36 — all in-window).
- Root cause (systematic, NOT director-caused): leg runners import
  tools/ modules (beebdisc via sys.argv[1], streamcheck via M42_ROOT,
  mkrom likewise); inside a .git-less snapshot, root-derivation can
  walk up to the REAL tree → Python bytecode caches land in
  tools/__pycache__ → newer than the contamination anchor → VIOLATED
  every run with tools-importing legs. (Snapshot-local pycache is
  harmless — build/m3 declared.) Prior CLEAN runs predate the import
  pattern surfacing; drift/overwrite unaffected (pycache gitignored).
- Fix: TOP-LEVEL export PYTHONDONTWRITEBYTECODE=1 (inherited by every
  runner child — bytecode caches impossible regardless of path
  resolution). Placement lesson: the first attempt (run_slot_worker)
  missed the DEFAULT sequential dispatch (JOBS<=1 calls run_leg
  directly, not via the worker) — caught by a pre-check leg run
  (beebdisc leg, m3-suite-20261223-070835: VERDICT PASS, no pycache
  regenerated). Residue removed (not evidence; listed in
  integrity/contamination.txt).
- Finding recorded (not fixed here, out of scope): legs resolving
  tools/ to the real tree — latent suite-hygiene issue; snapshot-local
  resolution would be the deeper fix (future work package).
- Clean re-run: qualification suite window #2 on the fixed branch.

## Audit follow-up WP6-WP7 — release qualification + governance (2026-12-23)

- WP6 qualification (candidate 774adfb, v1.0.9):
  * Clean-window full suite m3-suite-20261223-071019 (make test-all
    TARGET=model-b; 34 legs): **24 PASS / 0 FAIL / 10 PARTIAL /
    0 MISSING** (SKIPPED: no suite category — runner UNAVAILABLE/SKIPs
    recorded inside PARTIAL verdicts, never counted as passes).
    **M3 INTEGRITY: CLEAN** (drift CLEAN / no-overwrite INTACT
    22051/22051 / contamination CLEAN 0 files) — the bytecode fix
    holds; incidents 1-3 converted. Verdict PARTIAL (exit 3) —
    recorded, not passes.
  * Release matrix (make release-check): **PASS 5/5** (version/doctor/
    bootstrap/smoke/manifest; smoke genuinely executed).
  * Reproducibility: hello -Os Model B, two separate output dirs →
    identical sha256 52a94c39…f3003 — **matches the audit's recorded
    reproducibility sha exactly**.
  * Clean install: m4-clean-install leg PASS (suite) + QA standalone
    run PASS (examples build AND run offline).
  * Support matrix: distinctions visible/accurate (model-b emulator-only
    unlabelled per 0010; master128+tube owner-hardware qualified; large
    sideways out of proven surface) — remediation touches no support
    surface (codegen byte-identical).
  * PARTIAL dispositions: 10 = INFO_PL ×4 by design (external tool
    override-only, §9 not-passes) + 6 baseline (m2-files, m2-exitbrk,
    m5-sideways, m5-adfs, m8-release, rom1 —
    docs/m8-partial-dispositions.md).
  * Remaining real-hardware requirements: unchanged — no new hardware
    claims; owner-hardware evidence stands (master128/tube qualified;
    model-b emulator-only per 0010).
- WP7: single maintenance PR fix/audit-followup → main; version
  1.0.8 → 1.0.9 (+0.0.1 minor); NO tag without owner sign-off.

## Audit doc tracked (2026-12-23, owner: "Everything commited and merged")

- BEEBCC-Audit-1.0.4.md (repo root, untracked) → docs/audits/
  2026-12-22-independent-audit-1.0.4.md (repo audit-doc convention).
  Evidence chain: the follow-up remediation (WP1-WP7, PR #10) answers
  this audit; the follow-up findings themselves are recorded in the
  WP1-WP7 entries above.
- Version 1.0.9 -> 1.0.10 (+0.0.1 minor — governance: every merge
  bumps; doc-only merge).

## v1.0.11 — silent output corruption fix (2026-12-23, independent audit of v1.0.10)

- Defect (HIGH): preflight_outputs() ran canonical-path dedup BEFORE
  symlink rejection — a derived sidecar symlink (app.inf -> app.bin)
  canonicalised to the primary, hit the dedup continue, bypassed the
  symlink refusal → the .inf writer wrote THROUGH the link, clobbering
  the primary with 31 bytes of text. All four output formats
  (.bin/.ssd/.adl/.rom). (Audit repro + director first-hand + QA
  independent.)
- Fix (fix/v1.0.11-output-corruption @ 3d9dfc5): islink refusal before
  dedup (every path incl. primary); dedup only for the primary's own
  reappearance; distinct-path collisions still die (canonical + shared
  inode); all WP1 layers preserved; derived-artifact sweep complete
  (every writer's destinations preflighted; tool writers private-stage
  only).
- Tests: run-alias-preflight.sh + B01-B13 (.inf→primary ×4 formats,
  sidecars .bin.inf/.img.inf/.rom.inf, chained, hardlink sidecar,
  ordinary build + truthful CRC, primary-as-symlink, dangling sidecar);
  fail-before/pass-after proven against the ee3051e impl in isolated
  /tmp (corruption reproduced; fixed impl rejects rc=2).
- QA (independent, qa agent): PASS — repro ×4 + chained rejected; all
  eight suites green (alias 58/58; reloc-audit; reloc-impl identity;
  run-inf 15/15; beebdisc 27/27; oracles 7/7; release-gate build-only
  + full 5/5); byte-identity hello.bin 04e77de0… / hello.ssd 14cf8f9a…
  == baseline; requirement review confirmed (ordering / dedup
  semantics / preservation layers / sweep / validation-before-mutation).
- Evidence: /tmp/opencode/qa-v1011/ + /tmp/opencode/beebcc-check/
  (alias-dev-20261223T085930Z, inf-dev-20261223T085950Z) +
  artifacts/host/host-oracle-summary-11.txt + build/release-check-*.
- Pre-existing observation (LOW, out of scope): unwritable outdir →
  PermissionError traceback (identical on ee3051e baseline; no
  corruption).
- Residual risks: TOCTOU preflight-vs-promotion race by an external
  actor (accepted model, unchanged from WP1); parent-directory symlinks
  on output paths resolved-and-accepted by design (WP1 canonicalisation).
- Version 1.0.10 → 1.0.11 (+0.0.1 minor — governance bump rides the
  PR; NO tag without owner sign-off).

## v1.0.12 — driver filesystem safety hardening (2026-12-23, independent audit of v1.0.11)

- Defects (HIGH ×3, all reproduced first-hand by director + QA):
  F-11 dependency output overwrites source (joined -MFdep.c unparsed;
  separated -MF value misclassified as input); F-12 forced-include
  files deleted by stale cleanup (-include/-imacros unregistered as
  protected inputs); F-13 wrong destination through symlink parents
  (lexical abspath collapses ".." before symlink resolution).
- Architecture: plan_filesystem() — ONE stage enumerating every
  filesystem contact (protected inputs incl. -include/-imacros +
  driver-injected repo files; outputs incl. explicit + implicit dep
  destinations, derived finals, report; outdir via realpath); feeds
  the unchanged preflight validation layers; lock key / staging /
  cleanup / report / publication all consume the plan's resolved
  identities. Option sweep: file-bearing options classified; unsafe
  passthroughs rejected loudly (-MJ/-save-temps/-index-store-path/
  -fmodules-cache-path, -Xclang/-Xassembler/-Xlinker, -Wl,-o*,
  joined -oFILE, unknown -M*).
- Follow-up (31b5c33): implicit dep-dest hardening (dep_file_mode —
  -MD/-MMD only; stdout modes -M/-MM inert; explicit -MF honoured in
  every mode) + compile-only success message prints the OS-resolved
  destination. QA delta caught two claim corrections on the record:
  the -c -MD implicit overwrite WAS real on be03b5e (claim 2b false);
  the stdout over-deletion was introduced BY be03b5e (not 2e37e5f).
  Both closed; dep-mode matrix oracle-consistent (no over-deletion,
  no under-enumeration).
- Tests: tests/driver/run-fs-safety.sh NEW — 65 cases (F01-F13 dep,
  F20-F30 include, F40-F46 symlink parents/.., F50-F54 sweep
  rejections, F60 ordinary, F06c-h implicit dests + message);
  fail-before/pass-after vs 2e37e5f + be03b5e (isolated /tmp negctl).
  Integrated as suite leg `fs-safety` (legs.conf, scope m5-5, 35 legs
  total; m4-3 gate stays 21).
- QA (independent, two passes): PASS — repros rejected ×all formats,
  fail-before proven, 14/14 suites green (m4-2 environmental PARTIAL
  resolved with BEEBCC_BEM), byte-identity exact (hello.bin 04e77de0…
  / ssd 14cf8f9a… / adl 1f39fed7… / rom 1822e3ac… == 2e37e5f),
  adversarial sweep: no further defects of the class.
- QA findings disposition: 1 implicit dep dest → FIXED (31b5c33);
  2/3 no path confinement on -o/-MF + auto-makedirs (INFO —
  compiler-standard, user-explicit destinations, documented as-is);
  4 lexical-path message → FIXED; 5 bump → this landing; 6 stale
  ~/.local beebcc → owner cleaned (verified). INFO retained: clang-
  rejected builds leave the cleaner having removed PLANNED dep dests
  (standard stale-output discipline, planned dests only).
- Version 1.0.11 → 1.0.12 (+0.0.1 minor — governance bump rides the
  PR; NO tag without owner sign-off).

## v1.0.13 — filesystem planning correctness (2026-12-23, independent audit of v1.0.12)

- Defects (HIGH ×2, reproduced first-hand by director + QA; oracle =
  pinned mos-bbc-clang run directly):
  F-14 implicit dependency destinations mispredicted — v1.0.12 derived
  them from the SOURCE; clang's measured rule is OUTPUT-derived
  (<dir of -o>/<stem>.d). Repro A: existing src/a.d deleted by stale
  cleanup for a build that never regenerates it (regression vs
  v1.0.11). Repro B: symlinked obj/b.d → source; clang wrote through
  the unplanned link, source clobbered (rc=0). All four combos
  (-c/-S × -MD/-MMD). F-15: search-path-resolved forced includes
  (-Iinc -include app.map) unprotected — literal arg registered,
  RESOLVED file (a derived output name) deleted by stale cleanup;
  also -imacros.
- Corrections: F-14 — implicit_dep_dest(out) (output-derived,
  measured) + EXPLICIT -MF forwarding → planned == actual always
  (forwarding measured semantics-preserving in every mode; dep content
  byte-identical native-vs-driver; -MT/-MQ inert; stdout modes -M/-MM
  untouched). F-15 — compiler-native -M closure discovery (~9 ms):
  full resolved read-closure protected before any destructive op;
  search-order reimplementation deliberately not done (order made
  moot). Additional defect fixed: @file response-file escape
  (-save-temps via @file wrote unplanned files, rc=0) → rejected
  loudly. Ordinary-#include exposure closed by closure protection.
- @file policy (QA surfaced for director decision): ACCEPTED —
  wholesale rejection is a documented restriction; response files are
  not part of BeebCC's surface (driver-documented DEFERRED, M8
  candidate; zero repo usage; loud rejection consistent with
  -Xclang/-save-temps policy).
- Oracle measurements recorded in code: dep naming (output-derived,
  incl. extension-less -o); -MF forwarding equality per mode; -M -MF
  = file write; make line-continuations; -MD/-MMD system-header
  filtering; @file expansion; multi-input clang-rejects pre-write.
  Policy divergence recorded (SAFE): multi-input without -o → driver
  requires -o (clang would write per-TU .d files).
- Tests: run-fs-safety.sh 65 → 117 cases (dep matrix F70s, include
  matrix F100s, @file F120, oracle comparisons). Negctl re-keyed to
  the fa47c19 reference (N-F70/N-F71/N-F100 reproduce F-14A/F-14B/
  F-15 against v1.0.12 — QA independently confirmed all three;
  v1.0.11-era N-F01/F02/F20/F40 retired with QA-confirmed
  justification — those defects do not reproduce against fa47c19;
  positive fixtures + RE-* retained). Same suite leg fs-safety (35
  legs; m4-3 gate stays 21).
- QA (independent, oracle-driven): PASS — F-14/F-15 oracle matrices;
  architecture adversarial clean (discovery zero-writes, closure
  complete across probed vectors, safe fallback, validate-before-
  mutation holds); QA-devised boundary cases (dotted stems,
  extension-less -o, trailing slashes, symlinked components,
  spaces/Unicode) pass; 13/13 suite legs green (fs-safety 117/117,
  alias 58/58, inf 15/15, reloc-audit FAIL=0 UNAV=0, beebdisc 27/27,
  oracles 7/7, m4-1 29, m4-2 16+1 pre-recorded M4-2a UNAV, m8-gate,
  m8-release 11, release-gate build-only + full PASS, m3 leg PASS
  integrity CLEAN). Limitations recorded: TOCTOU accepted model;
  auto-makedirs more permissive than raw clang (INFO, pre-existing);
  closure completeness probed (macro/-D/chains/#include_next/
  C_INCLUDE_PATH/symlinked dirs), not exhaustively enumerated.
- Byte-identity vs fa47c19: hello.bin 04e77de0… / hello.ssd 14cf8f9a…
  / hello.adl 1f39fed7… / hello.rom 1822e3ac… — EXACT on both trees
  (rom recipe recovered by QA: -mtarget=master128 -O0
  -mrom-workspace=0x4000:0x4000; implementer's "not recoverable"
  flag FALSE — baseline confirmed true, no regression).
- Version 1.0.12 → 1.0.13 (+0.0.1 minor — governance bump rides the
  PR; NO tag without owner sign-off).

## v1.0.14 — dependency discovery hardening (2026-12-23, independent audit of v1.0.13)

- Defects: F-16 (HIGH) — failed dependency discovery authorised input
  deletion: discover_dep_closure captured the -M rc but never checked it;
  a fatal preprocessor error yields an empty/partial closure, so resolved
  includes that are derived output names got deleted by stale cleanup
  before the build failed. F-17 (MED-HIGH) — Makefile dep decoding
  unreliable: `$$` passed through undecoded (a$b.map → a$$b.map ≠ real
  name → unprotected → deleted on derived-name collision); clang
  normalises backslash-in-name to `/` and raw TAB is a separator — both
  UNRECOVERABLE from Makefile format (no unambiguous native
  representation exists — -M/-MD/-MM share the format, measured; -E
  linemarkers rejected: same limits + quote ambiguity). F-18 (LOW) doc —
  `-M`/`-MM` with `-o` writes dep text INTO the -o file (measured,
  driver+oracle agree); README "write nothing" claim wrong.
- Corrections: fail-closed discovery protocol — clang rc≠0 / invocation
  OSError / unparseable dep line / zero-deps-with-rc=0 / per-token
  existence check, all dying inside plan_filesystem before any
  remove_previous (zero mutation on every fail path, QA 7/7 layers);
  decode_make_dep_token (measured escaping, single left-to-right pass);
  -MG KEPT in the discovery command (changes preprocessing semantics —
  measured regression avoided), -MP/-MV dropped (format-only); line
  split on first colon FOLLOWED BY whitespace; explicit UTF-8 decode
  (errors="replace" → mangled path fails the existence check = fail
  closed); discovery unconditional (silent isfile(cc) skip guard
  removed — missing cc dies loudly).
- Tests: fs-safety 117 → 165 PASS lines / 156 unique case IDs (0 FAIL,
  0 UNAV; reconciled lines-vs-cases: 51 new lines for 30 new cases,
  multi-line assertions accounted). F130-F152 positive coverage;
  negctl re-keyed to f2f8c86: N-F16/N-F133/N-F17a/N-F17b reproduce
  (QA independently confirmed); N-F70/71/100 retired per v1.0.13
  re-key precedent (F-14A/F-14B/F-15 do not reproduce vs f2f8c86 —
  QA-confirmed), RE-* retained; f90i re-keyed x.c (v1.0.13 fixture
  typo + F-16 contract divergence — NOT a weakening; F138 covers
  missing-input positively, QA-scrutinised). Leg count stays 35.
- QA (independent, oracle-driven): PASS — 7/7 fail-closed layers
  zero-mutation (type/sha/ino/nlink snapshots); 8 collision shapes
  (reject reasons match measured oracle semantics); dep-mode matrix
  10 cases driver==oracle (rc/fileset/dep-content/artifact bytes);
  legitimate shapes preserved (stale discipline, -MG tolerance, nested
  chains); adversarial probes clean (discovery cmd shape, invalid
  UTF-8 fail-closed, colon-in-TU-name, bbc-strings.c gap theoretical/
  non-exploitable via restricted -o extensions); QA-devised boundary
  table B1-B7 pass; 13/13 suite legs green (m4-2 B6 pre-recorded
  UNAV, not a pass); INTEGRITY CLEAN. INFO recorded: relpath cosmetic
  in out-of-tree diagnostics; driver-stricter-than-clang policy
  divergences explicit/zero-mutation (SAFE class).
- Byte-identity vs f2f8c86: hello.bin 04e77de0… / hello.ssd 14cf8f9a…
  / hello.adl 1f39fed7… / hello.rom 1822e3ac… — EXACT on both trees
  (== goldens). No ABI/runtime/perf deltas (driver-side only).
- Residual risks (not claiming complete FS safety): TOCTOU accepted
  model; unrecoverable dep names (backslash/TAB) REJECTED loudly
  (documented restriction); -MG + unrecoverable-name edge (documented);
  bbc-strings.c transitive-header gap theoretical; closure completeness
  probed, not exhaustive; negctl validity depends on f2f8c86 remaining
  reachable.
- Version 1.0.13 → 1.0.14 (+0.0.1 minor — governance bump rides the
  PR; NO tag without owner sign-off).

## v1.0.15 — compiler compatibility and dependency safety (2026-12-23,
## independent external validation of v1.0.14 @ 5891af8)

- Defects: F-19 (CRITICAL) — v1.0.14 unconditional discovery rejected
  legitimate empty-dep operations: README object-only linking (rc=2
  "produced no dependencies") + plain .s assembly (rc=2). F-20 (HIGH) —
  existence ≠ verified identity: clang's LOSSY Makefile representation
  maps one legitimate filename onto ANOTHER EXISTING filename (literal
  a\b.map + decoy a/b.map → include DELETED by stale cleanup; TAB name +
  both split fragments existing → DELETED).
- Corrections: F-19 — MEASURED input classification (dep sources
  .c/.cc/.cp/.cxx/.cpp/.C/.c++/.m/.mm/.M/.S + -x c/c++/objc/objc-c++/
  c-header/assembler-with-cpp; non-dep .i/.ii/.mi/.s/.asm/.o/.a/.so/
  unknown-ext; -x none → extension fallback; unknown -x → fail-closed);
  discovery runs ONLY with ≥1 dep-source input; empty accepted ONLY
  then — F-16 untouched (dep sources always emit ≥ target line,
  oracle-measured). Latent -x parse bug fixed (value leaked into
  inputs). F-20 — GENERAL ambiguity detection (owner directive, no
  narrow special-cases): per decoded token, pre-normalisation variants
  (backslash at any / position: k≤2 subsets, k>2 single positions;
  TAB-joined fragment runs) checked against conservative candidate set
  {CWD, input dirs, -I dirs}; any existing different variant →
  AMBIGUOUS → die fail-closed BEFORE any destructive op; -MG existence
  exemption kept. Lossless channels measured and rejected (-M/-MD/-MM
  lossy; -MJ compdb; -E quote ambiguity). Assembler .include/.incbin
  INVISIBLE to -M (measured, .s AND .S) → best-effort literal scan
  (scan_asm_includes), documented limitation.
- QA-FOUND remediation (91cdf5e): uppercase/mixed-case .INCLUDE/.INCBIN
  bypassed the lowercase-only scan regex → reproducible deletion
  (director + QA reproduced). Fix: IGNORECASE on the directive-name
  alternation ONLY (oracle-measured: directive name fully
  case-insensitive, included FILENAME case-sensitive — captures
  untouched; bare arg invalid in assembler — scan's bare branch is
  over-protection, kept). F182-F185; suite 194 → 201 PASS / 0 FAIL.
- QA (independent, oracle-driven): APPROVE + delta CLOSED — F-19
  classification 100% oracle-confirmed; F-20 18/18 (residual: k≥3
  multi-backslash, no single-position variant — narrow, documented
  class); F141/F142 change STRONGER (ambiguity before existence); -x
  adversarial pass (INFO: -x c link-mode sticks into appended libfp.a —
  loud rc=1, no corruption); negctl REF15 8/8 (N-F19a/b + N-F20a/b
  reproduce vs 5891af8); boundary table pass; pubif 24/0/1 (tube
  permanent UNAV → PARTIAL doctrine); delta QA: gap closed fail-before/
  pass-after, no over-reach, 201/0/0.
- WP3 pubif suite (NEW): tests/driver/run-pubif.sh — 24 PASS / 0 FAIL /
  1 UNAV (tube run, permanent — beebjit has no Tube, m7-tube precedent,
  recorded never a pass) → leg PARTIAL (exit-3 doctrine); README
  quick-start VERBATIM (P01 == README quick-start); artifact validity
  via llvm-nm/beebdisc/beebjit guest output/ROM size/-master/B-Em
  responder (rc alone insufficient); real make + incremental rebuild;
  installed-SDK-outside-tree; 3 target routes; -O/LTO. Leg wired:
  legs.conf 35 → 36 (pubif, m5-5, beebjit, 240s). No README-contract
  discrepancies found.
- fs-safety suite: 165 → 201 PASS lines / 0 FAIL / 0 UNAV (+2 F-19
  family 9, F-20 family 8, asm-scan 4+4, negctl REF15 8; F141/F142
  fragment expected-value change documented — stronger check,
  acceptance unchanged).
- Clean-window full suite (director, rule 8, m3-suite-20261223-214127):
  **36 legs — 25 PASS / 0 FAIL / 11 PARTIAL / 0 MISSING** (10 baseline
  by-design PARTIALs + pubif permanent tube UNAV; recorded not passes);
  M3 INTEGRITY: CLEAN (drift CLEAN, no-overwrite INTACT 22264/22264,
  contamination CLEAN 0 files).
- Golden byte-identity ×4 vs 5891af8: EXACT both trees (bin 04e77de0… /
  ssd 14cf8f9a… / adl master128 -mmode=7 -O0 1f39fed7… / rom master128
  -O0 -mrom-workspace=0x4000:0x4000 1822e3ac…). No ABI/codegen/
  toolchain deltas (driver-side only).
- Suite hygiene INFO (recorded): pubif P15 b-emlog append-mode —
  unique PUBIF_RUN path discipline if reused.
- Residual risks: k≥3 multi-backslash include (documented class);
  TOCTOU accepted model; .include scan best-effort (unusual syntax/
  out-of-candidate-set documented); -x link-mode stickiness edge
  (loud); closure completeness probed, not exhaustive. NOT claiming
  complete filesystem safety.
- Version 1.0.14 → 1.0.15 (+0.0.1 minor — governance bump rides the
  PR; NO tag without owner sign-off).

## v1.0.16 — assembly dependency and filesystem safety (2026-12-23/24,
## independent validation of v1.0.15 @ 3de01b7)

- Defects: F-21 (HIGH) — assembly asset deletion: scan_asm_includes
  missed LABELLED directives (line-start regex) and NESTED assembly
  dependencies (no recursion); both reproduced (app.img DELETED, rc=1).
  F-22 (HIGH consequence) — multiple-backslash ambiguity: the k≤2/k≥3
  separator-count threshold escaped (token inc/a/b/c.map k=3 via the -I
  prefix; real inc/a\b\c.map deleted as a derived name — reproduced).
- Corrections: F-21 — loose safe-direction directive matching
  (anywhere-in-line; comment/string matches = over-protection, the safe
  direction), cycle-safe recursion (realpath-keyed visited set),
  language-aware input selection (-x assembler / assembler-with-cpp),
  superset candidate set (measured search model: CWD + -I; absolute
  verbatim; including file's dir NOT searched; -iquote/-isystem/
  -idirafter never reach the assembler). F-22 — EXACT DFS over slash
  positions with existence pruning (sound: every parent component must
  exist); NO complexity threshold; bounded by existing structure
  (measured: 12-level tree 409ms; adversarial 421ms; wide-40 403ms;
  symlink 406ms — no exponential blowup); tab-run joins also checked
  for backslash variants (combined shape).
- D-1 remediation (QA-confirmed, director reproduced; 630b6b0): macro
  `\f`-substitution escape — the pin's assembler DOES substitute
  call-site args into quoted directive strings (H1 `"\f"`; H2
  character-level `"p\f"`→'pone.bin'; H3 embedded-no-escape NOT
  substituted); the earlier "escape class empty" claim was FALSE.
  Policy (b) fail-closed: macro-body file directive with a backslash
  requires EVERY scanned call site to pass a LITERAL QUOTED string
  resolving to an existing candidate-set file (exact `"\param"` shape
  only; embedded/adjacent escapes, unknown params, unquoted directives,
  bare call args REFUSED as documented restrictions); resolved literals
  protected/re-scanned; macro tracking across nested .include; zero
  call sites safe. BONUS: driver-side include-cycle detection (scan
  graph recursion stack) — pure cycles refused BEFORE the pinned
  assembler hangs (rc=124 measured); diamond revisits unaffected.
- QA (independent, oracle-driven, two passes): CONDITIONAL (D-1
  blocker) → delta MERGE-READY. F-21/F-22 verified with zero-mutation
  snapshots; policy-(b) soundness 15 oracle-warranted shapes, no false
  negatives; DFS boundedness measured; WP3 code path + P16 + direct
  tests correct; negctl REF16 6/6 (N-F21a/N-F21b/N-F22 reproduce vs
  3de01b7); QA-devised boundary table (symlinked-dir assets, FIFO
  assets, read-only assets, 20-label directives, ~400-char paths,
  absolute-path incbin == derived name) pass.
- WP3 architecture review: ADR docs/decisions/0018 — seven-checkpoint
  review; PROPORTIONATE change: publication destinations revalidated
  (lexists) immediately before each move — reappeared destination
  refused, nothing published, staging cleaned; promote_report guarded
  identically. Failed-build presentation (explicit): previous outputs
  removed BEFORE compiling (§3:65) → failure leaves them ABSENT, never
  stale-present; overflow promotes ONLY the OVERFLOW-status report
  (rc=1). Deferred to separate work package (evidence-gated):
  transaction/ownership record; publish journal + rollback;
  compile-only staging.
- Tests: fs-safety 201 → 255 PASS / 0 FAIL / 0 UNAV (+38 F-21 family
  F190-F199, +13 F-22 family F210-F216, +16 D-1 family F200-F208,
  negctl REF16 6; every rejection full-tree snapshot; every collision
  has its legitimate non-conflicting equivalent). pubif +P16
  (failed-build absence/no-partials/no-leftover-staging; overflow
  report-only; unrelated file untouched) → 27/0/1 (tube permanent
  UNAV). Alias 58/58 unchanged.
- Clean-window full suite (director, rule 8, m3-suite-20261224-002459):
  **36 legs — 25 PASS / 0 FAIL / 11 PARTIAL / 0 MISSING** (exact
  baseline shape; 10 by-design + pubif permanent tube UNAV; recorded
  not passes); M3 INTEGRITY: CLEAN (drift CLEAN, no-overwrite INTACT,
  contamination CLEAN).
- Golden ×4 vs 3de01b7: EXACT both trees (bin 04e77de0… / ssd 14cf8f9a…
  / adl master128 -mmode=7 -O0 1f39fed7… / rom master128 -O0
  -mrom-workspace=0x4000:0x4000 1822e3ac…). No ABI/codegen/toolchain
  deltas (driver-side only).
- Residual risks (recorded, not claimed closed): TOCTOU micro-window
  between revalidation and each move (accepted model); multi-file
  publish not atomic (journal deferred); asm candidate set = measured
  search model (none-known-outside); policy-(b) refuses some pin-valid
  forms (documented restriction, over-refuse direction); macro call-site
  search is loose token matching (over-refuse, cannot miss); closure
  completeness probed, not exhaustive; pure-cycle hang is compiler-side
  (driver now refuses pre-hang). NOT claiming complete filesystem
  safety beyond the measured model + fail-closed protocol.
- Version 1.0.15 → 1.0.16 (+0.0.1 minor — governance bump rides the
  PR; NO tag without owner sign-off).
## v1.0.17 — assembly preprocessing and artifact lifecycle safety
## (2026-12-24, independent audit of v1.0.16 @ 8116e91)
- Defects: F-23 (HIGH) — no-whitespace directive forms (.incbin"app.img")
  bypassed the scan (regex required \s+); pin accepts both forms
  (oracle-measured). F-24 (HIGH) — CPP-generated .S dependencies:
  filename substitution (#define ASSET "app.img" + .incbin ASSET) and
  directive substitution (#define LOAD .incbin + LOAD "app.img")
  escaped the raw-text line scan; assets deleted (reproduced; .include
  variants equivalent).
- Corrections: F-23 — separator grammar per the measured oracle matrix
  (18 accepted forms incl. zero-whitespace, /* */ combos, multi-line
  comments; 11 rejected classes read nothing); F-24 — compiler-native
  -E expansion of CPP-class inputs (.S / -x assembler-with-cpp) in the
  REAL build context (cmdline -D/-U, -I dirs, forced includes, target
  macros, conditionals, nested CPP includes) — the EXPANDED text is
  scanned (zero-write verified; rc≠0 → fail-closed die); plain .s
  stays raw (measured: -E leaves assembler input unused); D-1 macro
  policy applies to expanded text.
- QA findings remediated in-package: F-23-QA-1 (MEDIUM-HIGH —
  multi-line /* */ separators bypassed the line-based grammar; base
  deletes, branch quarantined) → string-aware comment normalisation
  (_strip_asm_comments: strings byte-identical, \X escape pairs,
  unterminated spans kept) — 63955a9. F-25 (QA-found, pre-existing
  all revisions — escaped-quote name capture: .incbin "a\"b.img" +
  primary collision → [^"]* capture stopped at the escape → SILENT
  rc=0 overwrite; strace-confirmed: cleaner moved asset → clang
  created output first → incbin read the fresh empty output) →
  escape-aware capture + _decode_incbin_string (oracle-measured
  table: \" \\ \n\r\b\f octal ≤255 hex greedy low-8-bits; \a\v \N\R
  etc. REJECT unlike C; rejected shapes → raw-literal over-protection)
  — 43da098. Robustness INFOs fixed: link-step stderr errors=replace
  (160 MB sticky- -x UnicodeDecodeError → clean diagnostic); clean
  die on outdir makedirs / quarantine mkdtemp OSError.
- WP3 artifact lifecycle: ADR docs/decisions/0019 (quarantine-based
  recoverable cleanup) — stale outputs RENAMED into a private
  per-target quarantine dir (mkdtemp in the locked outdir): success →
  superseded/deleted (stem-wide prune); failure/overflow → retained +
  recovery route (§3:65 preserved — paths absent, never stale-present;
  SIGKILL-safe — quarantine holds prior outputs). Cost +0.10 ms/7
  files. Deferral options re-evaluated with the new evidence:
  defer-cleanup REJECTED (§3:65 stale-present hazard); ownership
  manifests REJECTED as primary fix (audit's own warning — deleted
  files are not in the plan); quarantine = safety net UNDER the
  discovery fixes (missed dependency → recoverable, not permanent).
  0018 status line gains the supersession note (cleanup mechanism →
  0019; lifecycle architecture stands).
- QA (independent, oracle-driven, four passes): F-23/F-24 + quarantine
  lifecycle + grammar matrix 38/38 + escape table oracle-confirmed +
  negctls (REF17 8/8; N-F23M/MI; N-F25 base silent-overwrite) +
  boundary tables (partial-range+no-ws, comment-between-label, nesting
  depth 3, UTF-8, zero-length, asset==TU) + suites matching baseline.
  Verdicts: CONDITIONAL (F-23-QA-1) → cleared (63955a9) → MERGE-READY
  (43da098, no new defects).
- Tests: fs-safety 255 → 334 PASS / 0 FAIL / 0 UNAV (+53 v1.0.17
  lines + 12 F-25 lines; F230-F239 family, F240-F248 family, Q1-Q5
  quarantine lifecycle, REF17 negctl, F250-F254 + N-F25/RE-F25).
  pubif P16 quarantine contract (staging-residue assertion excludes
  quarantine dirs; retention asserted; §3 stale-absence unchanged) →
  27/0/1 (tube permanent UNAV). Alias 58/58 unchanged.
- Clean-window full suite (director, rule 8, m3-suite-20261224-095418):
  **36 legs — 25 PASS / 0 FAIL / 11 PARTIAL / 0 MISSING** (exact baseline
  shape; 10 by-design + pubif permanent tube UNAV; recorded not passes);
  M3 INTEGRITY: CLEAN.
- Golden ×4 vs 8116e91: EXACT (bin 04e77de0… / ssd 14cf8f9a… / adl
  master128 -mmode=7 -O0 1f39fed7… / rom master128 -O0
  -mrom-workspace=0x4000:0x4000 1822e3ac…). No ABI/codegen/toolchain
  deltas (driver-side only).
- Residual risks: TOCTOU micro-window + non-atomic publish (0018
  unchanged; journal deferred); quarantine accumulation on retry
  loops (bounded per failure; manual route documented); decode table
  pinned to this clang revision; asm candidate set = measured search
  model (platform asminc empty — theoretical); C-preprocessor #include
  literals untouched (-M discovery covers); closure completeness
  probed, not exhaustive. NOT claiming complete filesystem safety.
- Version 1.0.16 → 1.0.17 (+0.0.1 minor — governance bump rides the
  PR; NO tag without owner sign-off).

## v1.0.18 — quarantine ownership and cleanup safety (2026-12-24,
## independent audit of v1.0.17 @ e6a9185)

- Defect: F-26 (HIGH) — the v1.0.17 quarantine mechanism deleted
  unrelated data: discard_quarantine() matched quarantine dirs by
  output-stem PREFIX (`.beebcc-quarantine-<stem>-`) and rmtree'd every
  match on success — even when the invocation quarantined nothing.
  Three director-reproduced shapes: game-debug recovery deleted by a
  game build; unrelated user dir `.beebcc-quarantine-game-notes`
  deleted recursively; game.ssd recovery deleted by a game.o build
  (same stem, different extension). QA-added shape: stems that are
  prefixes of each other (game vs game-2) — base DELETED, branch
  RETAINED. Core invariant violated: a successful compilation must
  NEVER destroy unrelated user data or another target's recovery files.
- Correction (conservative, audit-sanctioned — no persistent metadata):
  remove_previous RECORDS the per-invocation identity (mkdtemp path +
  exact entry names); discard_quarantine consumes ONLY that record —
  lstat validation (symlinks never followed), exact entry-set match,
  per-entry regular-file check, unlink-each + rmdir (NEVER recursive);
  any mismatch/replacement → PRESERVE + note (never fails the build).
  ZERO name/prefix/convention matching in any cleanup path. Previous
  failed-build quarantines ALWAYS retained (unbounded until manual
  cleanup — documented trade; v1.0.17's bound existed only via the
  defective prune). Legacy v1.0.17 quarantine dirs: user property,
  never auto-deleted, manual route documented. Locking/preflight/
  staging/failure-recovery/overflow/§3:65 guarantees untouched.
- ADR docs/decisions/0019 REPLACED (v1.0.18 update): ownership rules,
  retention/recovery, legacy treatment, manual-cleanup procedure,
  UNBOUNDED-accumulation correction, SIGKILL-safe claim STRUCK
  (individual renames atomic; sequence NOT transactional — kill leaves
  partial quarantine + partial stale-present state, unlink-era class),
  TOCTOU/non-atomic-publish residuals honest. 0018 stands.
- QA (independent): PASS — merge-ready. F-26 closure both directions
  (shapes reproduced on e6a9185 isolated root; retained on branch,
  snapshot diffs 0 lines); ownership policy code-audited + behavioural
  probes; Q10-Q26 verified (suite + independent re-executions);
  QA-devised 14 cases beyond the list ALL PASS (symlink-replacement
  mid-build, nested injection, prefix stems, 500-entry records,
  subdirectory-in-record, symlink entry, exotic paths, A-fail/B-
  success/A-retry interleave, cross-filesystem outdir, permission
  oddities, concurrent fail+success, FIFO entry); Q2 contract change
  scrutinised (documented conservative retention, Q1/Q3/Q4/Q5
  textually unchanged, guarantees preserved); negctl18 (N-Q10/N-Q12/
  N-Q14 reproduce on base; RE-* pass).
- Tests: fs-safety 334 → 357 PASS / 0 FAIL / 0 UNAV (+23: Q2 rewrite +
  Q10-Q26 + negctl18 ×6; Q23 root-guarded UNAV as root). pubif 27/0/1
  (tube permanent UNAV). Alias 58/58. Battery green (inf 15, reloc-
  audit 34, beebdisc 27, host 7/7, m4-1 29, m4-2 16+1 B6 by-design,
  m8 11, test-release-gate, release-gate build-only + full PASS).
  Targeted m3 legs: 0 FAIL, INTEGRITY CLEAN.
- Clean-window full suite (director, rule 8, m3-suite-20261224-211318):
  **36 legs — 25 PASS / 0 FAIL / 11 PARTIAL / 0 MISSING** (exact baseline
  shape; 10 by-design + pubif permanent tube UNAV; recorded not passes);
  M3 INTEGRITY: CLEAN.
- Golden ×4 vs e6a9185: EXACT — bin
  04e77de0391f0959f6dfa6412857d25f0b1c458921f3168c10817e2a91bc8906 /
  ssd 14cf8f9a9c7310f4ae2ae673bf64dfca69413509593dd13570ba778bfcf1b40f
  / adl (master128 -mmode=7 -O0)
  1f39fed728a8e8b7dad2e501a1d6c2affa70a521470b1d7661efa6b37acd79fa /
  rom (master128 -O0 -mrom-workspace=0x4000:0x4000)
  1822e3acf97dd1d91cbe9135e7a04322c307886c684ab43441e6a524200e85d
  (full rom sha recorded here for the first time). No ABI/codegen/
  toolchain deltas (driver cleanup-path only).
- Residual risks: TOCTOU micro-window validation→unlink (swapped
  symlink unlinked as a link only — accepted model); quarantine
  accumulation UNBOUNDED until manual cleanup (documented); move
  sequence NOT transactional (SIGKILL class, 0018 journal deferral
  stands); recovery manual by design; Q23 UNAV under root; closure
  completeness probed, not exhaustive. NOT claiming complete
  filesystem safety.
- Version 1.0.17 → 1.0.18 (+0.0.1 minor — governance bump rides the
  PR; NO tag without owner sign-off).

## v1.0.19 — M9 governance: CI branch-pair version enforcement + plan adoption (2026-12-24)

- Work package: M9-gov (first intermediate PR on milestone/m9; fork
  SHA fa05147ec47ddbbaa57fa05274efe98c6d58b8c4 = v1.0.18 main).
- Owner directive 2026-12-24 adopted: milestone integration branches
  (milestone/m9..m17), intermediate PRs +0.0.1 each, final milestone
  PR promotion +0.1.0 patch-zero with explicit owner acceptance, never
  tag/publish/force-push/early-delete. AGENTS.md governance section
  RECONCILED (2026-12-21 main-only guidance superseded); delegation
  concurrency note added (≤1 delegated worker — owner override of hard
  rule 1's ceiling).
- BEEBCC-Development-Plan.md (M9–M17 companion plan, revision 1)
  committed at the repo root alongside the contract.
- §2.2 CI enforcement: tools/check-version-bump.py rewritten — pair
  policy from trusted configuration (work→milestone/mN intermediate =
  patch-only; milestone/mN→main promotion = minor patch-zero; approved
  maintenance→main = patch-only; direct feature PRs to main and
  milestone→milestone pairs rejected), both mirrors at BOTH ends,
  --main-driver retained as alias (Appendix C manual invocation).
  .github/workflows/version-bump.yml: triggers main + milestone/**;
  checks out the ACTUAL head sha (not the synthetic merge); verifies
  the event's exact base sha == destination tip (stale-target fail);
  read-only permissions, no secrets; check name retained (main
  protection depends on it).
- Fixtures: tests/ci/test-version-bump.sh — 22 cases (§2.2 list:
  correct/incorrect branch pairs, mirrors both ends, increments, stale
  bases (workflow logic simulated), concurrent PR simulation, main
  hotfix, promotion arithmetic incl. 1.1.28 rejection, malformed/
  missing base rc=2). ALL 22 PASS locally.
- Enforcement note: the NEW workflow takes effect for PRs once merged
  into the base branch; THIS PR's own check is the manual equivalent
  (Appendix C invocation vs the milestone tip — recorded in the PR).
- Repo-administration items reported separately (not done here):
  optional protection of milestone branches; post-rollout inspection
  of actual CI triggers/required checks.
- Version 1.0.18 → 1.0.19 (intermediate; both mirrors).

## v1.0.20 — M9.0/M9.1 qualification pilot (2026-12-24, milestone/m9
## first engineering PR; base 8b1c366 = v1.0.19)

- M9.0: coverage index tests/qual/coverage-index.md (5 result classes;
  existing runners + exact test IDs; two stale lib-inventory entries
  VERIFIED not edited — getchar GAP vs feature-table PRESENT + m2-rtin
  leg; strncat DEVIATION vs RESOLVED/ADR 0017). Reproductions: host
  oracles 7/7 PASS (artifacts/host/host-oracle-summary-29.txt); target
  build hello.bin EXACT 04e77de0… (via tests/qual/check-goldens.sh).
- M9.1 (Appendix A pilot): tests/qual/ — one-command CPU regression
  (run-qual.sh): 6 configs (Model B MODE 7; -O0/-O2/-Os × explicit
  -flto/-fno-lto) × 3 expressions = 18 comparisons 18/18 PASS;
  payload cross-check EXACT vs Appendix A (559/569/448/448/535/535 B —
  compiler untouched); negative controls 7/7 detected (NC1-NC4 original
  + NC5-NC7 expected-side lengths); clean replay IDENTICAL (18 records
  × 21 stable fields); machine route SEPARATE (run-machine.sh, beebjit
  cold boot, frame Q117000000100! once @offset 134, BASIC prompt =
  normal return, hard-rule-7 path validation + missing-ROM fail-fast
  verified, artifacts/qual-machine/ — never conflated with CPU);
  py65 1.2.0 venv route (build/qual-venv; BSD-3-Clause verified
  locally; documented offline route; absent venv ⇒ honest PARTIAL).
- QA corrections (17e6f8d): D-HIGH — qual-pilot leg MISSING under the
  suite (snapshot lacked the gitignored venv) → make_snapshot()
  provisions build/qual-venv when present + tests/m3/test-snapshot-
  provisioning.sh fixture; D-MED — compare.py expected-side leniency
  (zip) → strict both-side length + full comparison + pre-declared
  EXPECTED-SIDE-LENGTH diagnostic. QA delta: closed.
- §14.3 erratum (2026-12-24): the v1.0.18 entry above (line ~7594)
  records a 63-character ROM digest ending 524200e85d — TRANSCRIPTION
  ERROR; the independently rebuilt true digest is 64 hex chars:
  1822e3acf97dd1d91cbe9135e7a04322c307886c684ab43441e6a5242200e85d.
  Historical line preserved (never rewritten). Automatic length check:
  tests/qual/check-goldens.sh rejects any recorded digest not 64
  lowercase hex (guard probed: 63 REJECT / 64 ACCEPT). Golden rebuild
  ×4 EXACT at candidate (bin 04e77de0… / ssd 14cf8f9a… / adl 1f39fed7…
  / rom 1822e3ac…5242200e85d).
- Leg: qual-pilot added (legs.conf 36→37; scope m5-5; machine route
  NOT in the leg). Suite leg verdicts: PASS + integrity CLEAN.
- QA (independent, two passes): substantive claims verified
  (derivations independent of oracle: 0x1170/0x0000/0x0100 — match);
  verdict NOT READY (D-HIGH/D-MED) → corrections → delta CLOSED.
- Residual: CPU adapter models OSWRCH/RTS around real ROM code (machine
  route covers one config; emulation-only, ADR 0010 labelling — no
  physical claim); clean checkout ⇒ PARTIAL until venv prepared;
  NC4 step accounting "reaches limit" (50/50 vs real ~1628); replay-
  check excludes run/cwd/dirty (revision compared); lib-inventory
  stale entries recorded in coverage-index only (docs owners); failed
  runs preserved (0019 discipline).
- Version 1.0.19 → 1.0.20 (intermediate — both mirrors; no tag).

## v1.0.21 — M9.2 target-width evaluator + frozen corpus (2026-12-24,
## milestone/m9; base 015e2a1 = v1.0.20)

- Evaluator tests/qual/evaluator.py: pure-Python typed-operation
  evaluation per plan §5 M9.2 rules table — establish C type
  (promotions + usual arithmetic conversions from ACTUAL typedefs),
  exact-integer evaluation, destination conversion; zero host FP.
  Self-test PASS (rule checks + acceptance deck + corpus cross-check +
  frame determinism); --assert-target / --ledger gates fail-closed.
- Acceptance deck 10/10 verified with types recorded. Recorded
  derivation (not a divergence): item 6 (uint16_t)0xff00u>>8 — the
  recorded type is unsigned int because uint16_t promotes to unsigned
  int on a 16-bit-int target (C99 6.3.1.1p2); value 255 unchanged.
  Item 10 excluded as UB (40000 > int16 max); widened alternative
  (int32_t)((int32_t)200*(int32_t)200)=40000 tested as corpus C5.
- Frozen corpus tests/qual/corpus30.json v1 (2026-12-24): 30 records
  (29 target-executed + S5 evaluator-only shift-rejection), type +
  exact value + producing rule each; abi_facts = measured packed-ABI
  layout facts (separate oracle class; padding not compared).
- Host-divergence counterexamples: fixtures/host-divergence.c +
  run-host-divergence.sh vs host gcc — 7/7 classifications as
  pre-declared (3 DIVERGENT, 2 UB-TARGET, 2 AGREE); caught a real
  premise error (cast-free u16 add needed for divergence; fixture
  corrected). Compatible-subset boundary documented.
- Target execution: fixtures/corpus30.c via py65 adapter — 6 configs
  × 29 cases = 174/174 comparisons PASS; NC 7/7 detected (M9.1
  D-MED discipline extended: expected-side length vs canonical
  frame); replay IDENTICAL (174 records × 29 stable fields); ~35k
  steps (limit 200k); schema 2 records (schema-1 rejected).
- Implementation-defined ledger impl-defined-ledger.md: LD1–LD3
  impl-defined (out-of-range signed conversions ×2, negative signed
  >>), LD4–LD6 undefined (int16 overflow ×2, unrepresentable
  quotient); dated, OPEN pending contract fix — cases excluded,
  never guessed; evaluator --ledger re-classifies every run.
- Leg: qual-eval added (legs.conf 37→38; scope m5-5; env
  QUAL_EVAL_EV/QUAL_EVAL_BUILD). M9.1 infra preserved untouched.
- QA (independent): READY — no discrepancies; deck derivations
  independent of evaluator (10/10 incl. item-6 promotion nuance);
  174/174 + NC 7/7 intended-reason; replay identical; host-div 7/7 +
  h1 premise re-verified; M9.1 18/18 regression; ledger classes
  correct per C99, no ledger case executed as pass; evidence
  discipline clean. Process note: the first targeted leg run ended
  CONTAMINATED by a QA log write during the run (rule 8, QA-induced,
  reported honestly; first failing run preserved) — clean rerun PASS
  + integrity CLEAN (verdict valid after the clean rerun per rule 8).
- Residual: CPU-only evidence (MOS unproven by this leg; machine
  route separate); ledger semantics open; clean checkout ⇒ PARTIAL
  until venv; deck item-6 type nuance recorded as derivation.
- Version 1.0.20 → 1.0.21 (intermediate — both mirrors; no tag).

## v1.0.22 — M9.3a-i corpus widening to 150 (2026-12-25,
## milestone/m9; base 4e9af49 = v1.0.21; branch work/m9/03-corpus-abi)

- Scope narrowed by director per plan line 161 (split sanction):
  stage-150 only; corpus600/sweeps/optimisation-level matrix
  DEFERRED to M9.3a-ii (brief staged).
- Evaluator v2 (tests/qual/evaluator.py): EVALUATOR_VERSION="2",
  corpus-version gate (v1/v2; v2 requires stage), --corpus on all
  modes, new AST nodes (cond/param/loop/switch-break fall-through/
  vararg/structval/sfield/sref/unread-unwrite) + scope-stack/BSS/
  unions env; self-test PASS 0; corpus30 frame byte-identical;
  --ledger 6/6; --assert-target PASS.
- Corpus: gen_corpus.py (deterministic generator, single source for
  JSON + fixture); corpus150.json schema v2 — frozen 30 verbatim
  (stable IDs) + 120 new per the plan stage-150 category column
  (13/13/7/9/9/10/7/9/7/5/5/5/9/4/8 = 120); mandatory boundaries
  exercised (0/±1/min/max, carry/borrow across bytes, 7F/80/
  FF/100/7FFF/8000/FFFF/10000 pairs, shift counts 0/1/7/8/width−1
  + exclusions, one-past/const/callback, switch fall-through,
  wider-counter loops, BSS/designated/static, measured packed ABI
  facts struct_P 3/struct_N 5/union 2/BF2 1/BF3 2/BF4 1 target-
  measured 2026-12-25 with ftypes); fixtures/corpus150.c generated;
  payload 8,442/9,834/11,454 B (QA-measured; the implementer's
  8,729 claim for O0 was inaccurate — corrected here) vs ~23 KB
  budget (no batch split).
- run-corpus.sh leg: 3 configs (O0-flto/O2-noflto/Os-noflto) × 149
  executed = 447/447 comparisons PASS; NC 7/7 detected; replay
  IDENTICAL (447 × 29 stable fields); ~5 s wall.
- Leg qual-corpus added (legs.conf 38→39; bounded subset; full-600
  sweep deferred to standalone runner in M9.3a-ii).
- Regressions: M9.1 18/18 + NC 7/7; M9.2 174/174 + NC 7/7.
- QA (independent): READY — no behavioral failures; generator
  determinism (byte-identical regenerations), evaluator v2 gates,
  447/447 + NC 7/7 intended reasons, all QA-devised negatives
  detected, replay identical, regressions green (M9.1/M9.2 runners
  untouched), suite leg PASS + integrity CLEAN, exit-code 0/1/3 all
  demonstrated, all four mandatory boundaries present with correct
  derivations. Discrepancies (all documentation/interface-level):
  D1 payload claim corrected (8,442 B measured, not 8,729 — carried
  in this entry); D2 gen_corpus.py --out silent no-op + D3 raw
  gate tracebacks DEFERRED to M9.3a-ii (non-blocking hygiene,
  recorded in the deferred brief).
- Residual: fixture↔evaluator share the generator's AST source
  (documented — comparison still tests toolchain semantics
  end-to-end); 600-stage size/batch check owed to M9.3a-ii;
  plain-char unsignedness via measured -fno-signed-char gate
  (widths-assert covers); CPU-only level C (no MOS/machine claims).
- Version 1.0.21 → 1.0.22 (intermediate — both mirrors; no tag).

## v1.0.23 — M9.3a-ii corpus600 + sweeps + optimisation levels
## (2026-12-25, milestone/m9; base 7cc2120 = v1.0.22; branch
## work/m9/03a2-corpus600)

- Scope: deferred remainder of M9.3a (corpus600, sweeps,
  optimisation matrix, D2/D3 hygiene) per the director split.
- corpus600: 688 records = frozen 30 + 640 new executed + 18
  exclusion-validation (669 executed); per-category n600 column sums
  to 640 — the "570" in the M9.3a-i docstring/brief was an arithmetic
  slip in its own breakdown (ERRATUM note added to gen_corpus.py
  docstring; per-category counts authoritative). Batch split: single
  image overflows region RAM by 18,571 B (~43.9 KB vs 23,552 B
  budget — driver refuses loudly); batches ≤200 cases, max measured
  20,090 B globally (O0-noflto b3; the 19,394 B figure is O0-flto)
  — all under budget. Stage-150 byte-stability
  re-verified (git diff empty).
- Evaluator D3: clean gate diagnostics (EVAL-DIAG: GATE-REJECT/
  CORPUS-IO/REJECT/LEDGER, exit 1, no tracebacks); excl_class
  cross-check in self-test; corpus600 self-test PASS (688 records).
  D2: gen_corpus.py --out honoured; unknown args hard-error.
- Sweeps: unary 4 ops × 256 (FNV-1a per-op u32 checksums, uint32
  counters) + pairs 65,536 u8×u8 (ops +/*/& with * widened u16×u16 —
  255×255=65025 int16 UB; shift-1 accumulators + row-boundary FNV
  after re-measurement showed per-pair FNV NMOS-prohibitive) —
  SWEEPS VERDICT: PASS 4/4 (unary+pairs × O0/O2 -fno-lto), NC 3/3
  (nibble-flip/row-swap/truncation), independent aggregator (no
  evaluator import; row-swap/compensating self-test). Limits: unary
  10M, pairs O0 110M / O2 40M, tuple 90M (≥30% headroom). O2 perf
  finding recorded for M10 (per-pair FNV inlined zero-page-heavy
  loop >250M steps; shift-1 design flipped O2 20.4M < O0 72.3M) —
  perf note, not a correctness issue.
- run-corpus600.sh: 6 configs (O0/O2/Os × flto/nolto) × 4 batches ×
  669 executed = 4014/4014 comparisons PASS; NC 7/7; replay
  IDENTICAL (4014 × 29 stable fields); ~41 s/run.
- run-optlevels.sh: corpus150 × 6 opts × {flto,nolto} = 12/12
  configs PASS; requested==effective everywhere (no silent
  override); -c route check PASS (driver auto-adds -fno-lto);
  NC 3/3; link route recorded.
- Leg decision: NONE (standalone runners per M9.3a-i precedent) —
  legs.conf stays 39.
- Regressions: run-qual.sh 18/18 + NC 7/7; run-qual-eval.sh
  174/174 + NC 7/7; run-corpus.sh 447/447 + NC 7/7 — all green.
- QA (independent): READY — all positive claims reproduced
  independently; all QA-devised negatives detected for intended
  reasons; exit-code 0/1/3 demonstrated live; oracle independence
  verified (imports only sys); * widening necessary + present;
  preserved-FAIL story verified with corrected run ID (734803 is
  the FAIL run — frames MATCHed, observed_hex empty → 0/4014;
  739561 = final PASS+replay). Documentation/interface-level
  discrepancies recorded: batch_file_sizes computed at
  obs-eval.py:125 but NOT emitted in observation records (claim
  amended here — frame comparison independent; emission queued as
  follow-up); global max payload over the delivered matrix is
  20,090 B (O0-noflto b3), not 19,394 (the O0-flto figure) — still
  under budget; effective_flags reports -flto when contradictory
  flags are echoed (driver does not loudly reject; cannot fire on
  the single-flag matrix — queued as follow-up); sweep-oracle
  usage-string typo + exclusion-count wording (trivial, recorded).
- Residual: O2 sweep perf finding open for M10; corpus600 CPU-only
  (level C); fixture↔evaluator share generator AST source (as
  M9.3a-i); batch margin ~3.4 KB worst (b3 O0-noflto 20,090 vs
  23,552) — future case growth needs re-measurement; FOLLOW-UPS
  queued (not M9.4 scope): emit batch_file_sizes in observation
  records; driver loud rejection of contradictory -flto/-fno-lto.
- Version 1.0.22 → 1.0.23 (intermediate — both mirrors; no tag).

## v1.0.24 — M9.4a generated cases: generator strand (2026-12-25,
## milestone/m9; base d4bfc15 = v1.0.23; branch work/m9/04-generator;
## commits 75158e4 feature + d45879d version bump)

- Scope split per plan line 161: generator strand only; reducer +
  external-fixture review + machine classification DEFERRED to
  M9.4b (brief staged). M9 gate criterion 4 (QA reproduces an
  intentional failure independently) is satisfied by M9.4b's
  reducer demo — dependency recorded.
- gen_random.py v1: versioned deterministic seeded generator
  (random.Random(seed), MT; host-side only — target clock never sees
  randomness); unsigned-first typed expression trees (uint8/16/32,
  C-correct literal types, bounded depth/node budget enforced
  structurally); independent evaluator oracle (type → exact value →
  destination conversion; intermediates validated); AST single
  source (fixture + JSON from same AST); schema-2 corpus, stage
  "random". Determinism gate PASS (same seed → byte-identical;
  --check hash gate).
- Pilot-100 (committed random100-seed20261225.json + fixture):
  200/200 comparisons (2 configs × 100) + NC 7/7 + replay
  IDENTICAL (200×30); 13 rejects (8 shift-count, 5 zero-divisor),
  0 ledger. Scale-1,000: 2000/2000 + NC 7/7 + replay IDENTICAL
  (2000×30); 95 rejects (57 shift-count, 37 zero-divisor, 1
  signed-overflow), 0 ledger; payloads 17,297-22,903 B under the
  23,552 B budget (thin Os margin ~649 B — loud overflow, never
  silent).
- Nightly capability: run-random.sh --count/--seed/--wall-time-secs/
  --disk-quota-mb; batches ≤200/image; published
  completed/rejected/unrun; quota stop → PARTIAL never a pass
  (demonstrated). Measured cap: 100k checks ≈ 19 min (~65 MB);
  100k/night run = owner ops decision (outstanding, not claimed).
- Leg qual-random added (bounded pilot; 39→40; scale/nightly
  standalone per M9.3a-i/ii precedent).
- Shared-tool extensions backward-compatible (all six regression
  runners re-run green): obs-eval --seed; replay-check STABLE+seed;
  summarize --extra + unrun>0→PARTIAL.
- QA (independent): READY — all seven scope areas PASS, zero FAILs
  (determinism 5/5; pilot 200/200 + NC 7/7 + replay; 3 QA-devised
  negatives loud-fail-closed; scale 2000/2000 + 649 B Os margin
  verified from evidence; 6/6 regressions; leg PASS + integrity
  CLEAN; version governance 23/23 fixtures; evidence discipline —
  18 preserved runs intact, failed runs preserved, no /home/ in
  tracked files). Observations (LOW/INFO, none contract violations,
  recorded): gate ordering (regen hash before cross-check — both
  fail-closed); quota-example wording vs probe instance; failed-run
  count wording imprecise (2 quota + 1 NC1 + 1 gate-crash + 2
  interrupted preserved); nightly 100k arithmetic internally
  consistent (not re-measured — owner ops decision).
- Residual: Os batch margin ~649 B (dense corpora may need smaller
  batches; overflow loud); CPython MT stream stability assumed
  across versions (recorded per corpus; --check catches divergence);
  evaluator self-test bound to frozen-corpus fixtures by design
  (random corpora use the dedicated cross-check gate); reject
  rates ~8-9% consume attempts (0 shortfall in both runs).
- Version 1.0.23 → 1.0.24 (intermediate — both mirrors; no tag).

## v1.0.25 — M9.4b reducer + classification + external-fixture
## review (2026-12-25, milestone/m9; base 7308287 = v1.0.24; branch
## work/m9/04b-reducer)

- reducer.py + run-reducer.sh: deterministic AST-level fault
  injection (operator swap, evaluator-verified value divergence) →
  detection (EXPECTED-MISMATCH diagnostic, harness integrity) →
  reduction (stage A isolate + stage B simplify, evaluator-validated
  candidates, fixed-oracle acceptance) → classification (driver vs
  direct-clang byte-identity mechanism + CPU vs emulator routes).
  Records: seed, generator revision, flags, original+reduced source
  + sha256, reference derivation, disassembly. <fill results>.
- QA reproduction command (gate criterion 4): <fill — the exact
  command + expected diagnostic from qa-reproduction.txt>.
- external-fixtures-review.md: GCC testsuite GPLv3+ verified (RUNTIME
  exception does NOT cover the testsuite); Csmith BSD-2-clause Utah
  2007-2018 (date discrepancy vs the brief recorded); LLVM
  Apache-2.0-with-exception verified; llvm-mos NOASSERTION
  outstanding (researcher); 16-bit-int Csmith checksum insufficiency;
  vendoring = outstanding owner item (nothing vendored).
- Leg: <fill — qual-reducer bounded leg, count 40→41 if added>.
- QA (independent): PASS — READY; gate criterion 4 CLOSED (two
  independent intentional-failure reproductions: official demo R0001
  >>→<< seed 20261225 + QA-devised R0003 <<→>> seed 20261226, each
  detect→reduce→classify-honest end-to-end; cross-seed replay
  negative proves the replay check discriminates). All positive
  claims reproduced; NC 4/4 intended reasons; exit codes 0/1/2/3
  demonstrated; oracle independence verified by tamper test (17
  hashes stable before/after); dev-FAIL run 953447 story checked;
  Csmith licence spot-checked live (2007-2018 matches); regressions
  4/4 green; leg PASS + integrity zero VIOLATED; version governance
  23/23. Director pre-push items (root README + progress entry)
  applied here.
- Residual: injection recipe tied to gen_random v1 + seed/count
  (loud ReducerError on exhaustion, never silent); stage-B
  minimisation is a bounded heuristic (plan requires preservation,
  not optimality; caps 8 moves/24 builds); direct-clang route
  depends on the driver echo format (fails loudly); emulator
  comparison level-E bounded; GCC/LLVM licence texts doc-recorded
  (QA spot-checked Csmith only).
- Version 1.0.24 → 1.0.25 (intermediate — both mirrors; no tag).

## M9 acceptance — owner decision 2026-12-26: REJECTED / REWORK

- Owner reviewed the M9 gate dossier (candidate c6a0dcf2c22649a7b-
  ca55664068f58d3dd1d8b4, milestone/m9 @ v1.0.25) and REJECTED the
  promotion; no direction supplied with the answer.
- Companion decisions: tags v1.0.9-v1.0.18 KEEP HELD; external
  generator vendoring KEEP OUT (review on record); nightly
  qualification runs ON-DEMAND (capability delivered).
- Promotion PR NOT created. Milestone branch kept. Awaiting owner
  rework direction before further M9 action.

## v1.0.26 — M9 corrective Phase 1: baseline reproduction + regression tests (2026-12-26, milestone/m9; base c6a0dcf audited revision; branch work/m9/05-qualification-hardening)

- M9 promotion to 1.1.0 SUSPENDED (owner rejection recorded a550d44).
  Independent external audit reproduced five defects that escaped
  implementation + QA; green qualification results insufficient —
  deliberately defective programs received PASS.
- Phase 1 = reproduce + root-cause + regression tests BEFORE any
  production/qualification code change. c6a0dcf preserved as the
  immutable negative-control reference (work tree IS c6a0dcf +
  additive regressions; all corrupted fixtures disposable).
- F01 CRITICAL (sweep dead-window): 32-bit shift-1 accumulator
  acc=(acc<<1)+r leaves y_i·2^(255−i)≡0 (mod 2^32) for i≤223 —
  224-position dead window/row; oracle MIRRORS the lossy spec.
  Audit y<224 corruption (57,344/65,536) → MATCH. Regression
  REG-M9F01 (2 cases) exits 1 on c6a0dcf.
- F02 HIGH (crashed programs pass): run-optlevels.sh + run-sweeps.sh
  read only captured_hex, never adapter rc/status; BRK after output →
  PASS. Fail-closed pattern exists in obs-eval/obs (family audited).
  Regression REG-M9F02 (7 cases) exits 1 on c6a0dcf.
- F03 HIGH (generator reproducibility): gen_random.py embeds
  sys.version; --check whole-file sha256 couples provenance to
  identity; 3.12.16 regen fails (only python_version differs).
  3.13.5 UNAVAILABLE (honest). Regression REG-M9F03 (5 cases) exits 1.
- F04 HIGH (governance): pair_policy lacks feature-PR rejection,
  work↔milestone matching, expected-milestone; 3 audit combos accepted.
  Regression REG-M9F04 (8 cases) exits 1.
- F05 MEDIUM (empty replay): load() skips blanks; two empty files →
  IDENTICAL 0 records. Regression REG-M9F05 (20 cases) exits 1.
- 42 regression cases: 19 defect-class FAIL + 23 preserved PASS on
  c6a0dcf (QA-verified arithmetic exact). ADDITIVE only — not wired
  into the M3 suite (Phase 3 wiring documented in headers); CI
  fixtures 23/23; committed fixtures byte-identical to c6a0dcf.
- QA (independent): SOUND — all five reproduced with root causes
  verified at first-principles/code level; regressions exit 1 by
  design; strictly additive, zero weakening; evidence rcs reproduce.
  Fix-phase coverage gaps recorded: F02 class-completeness (must
  consume BRK/ILLEGAL/STEP-LIMIT/UNRECOGNISED/VECTOR-FETCH; extend
  regression to ILLEGAL/STEP-LIMIT at runner level), F01 visible-window
  probes, F03 value-flip tamper, F04 source-name validation
  (cross-milestone/malformed/empty-source accepted), F05 nonzero
  strictness. Discrepancies D1-D3 (progress entry/README — applied
  here; stale committed f02 log — preserved as history).
- Residual: regressions not wired (documentation-only protection
  until Phase 3); F02 family audit inspection-level (Fix-B makes it
  dynamic); F03 3.13.5 unavailable; F04 expected-milestone interface
  proposed (workflow must pass it); F05 required-field set to codify.
- Version 1.0.25 → 1.0.26 (intermediate — both mirrors; no tag).

## v1.0.27 — M9 corrective Fix-A: F01 sweep verification + F05 replay
## evidence (2026-12-26, milestone/m9; base 63b3eac = v1.0.26; branch
## work/m9/05-qualification-hardening; commits a7903d1 F01 + 080a782
## F05 + 3c2bfb7 README + ea2eddb version bump)

- F01 CRITICAL closed: the lossy 32-bit shift-1 accumulator (224-position
  dead window/row) REMOVED from fixtures/sweep-pairs.c (no lossy spec
  remains); fixture is now tuple-only (-DPAIRS_TUPLE_OP, frame T +
  65,536×4hex per op, count-guard 'F'); sweep-oracle.py re-derives
  expected values INDEPENDENTLY from C/target semantics (u8→int
  promotion; * widened u16×u16 since 255×255=65025 is int16 UB; & exact;
  + exact in int) and compares TUPLE-BY-TUPLE with a pair-position
  locator — every one of the 196,608 emitted tuples is a compared byte
  position (no aggregation → no dead window as a concept). run-sweeps.sh
  runs all 3 ops × both configs as primary verification (checks 4→8)
  and consumes adapter rc/status fail-closed (F02 discipline pulled in
  with the redesign; run-optlevels.sh remains Fix-B scope). Measured
  cost: full matrix ~175 s (tuple O0 +/*/& 60.0M/66.3M/59.8M steps; O2
  3.4M/4.3M/2.0M); correctness over speed per owner.
- F01 owner-specified NC matrix 30/30 (O0+O2): exact y<224 audit repro;
  first/last pair; row positions y=0/1/31/32/127/128/223(dead-window
  edge)/224/254/255(visible window — both classes detected); entire +
  multiple rows; swapped positions ('&' equal-value swap documented as
  semantically invisible); compensating errors; wrong +/*/& results;
  missing/duplicated results; wrong iteration count; truncated/malformed
  streams; legitimate unmodified controls PASS.
- F05 MEDIUM closed: new tests/qual/replay-validate.py validates BEFORE
  comparison in both checkers; required-field sets codified from the
  emitters + §3.3 (schema-1: 21 stable fields; schema-2: 30); stream +
  cross-stream identity validation; optional --manifest completeness
  (loud REPLAY-WARN: UNVERIFIED without it); replay identity ≠ test
  success preserved; CLI backward-compatible (zero false rejects on real
  18/174/200/4,014-record streams); no tracebacks (pre-declared
  diagnostics, rc=2). Reject matrix 12 rejects + 4 preserved.
- Regressions: F01 30/30 + F05 32/32 PASS on fixed code; still-FAIL-on-
  c6a0dcf evidence preserved (artifacts/qual-m9-phase1/ + fix-a-evidence/
  c6a0dcf baselines). Full matrix SWEEPS VERDICT: PASS (checks=8 nc=3/3);
  oracle self-test PASS (FNV KATs + 7 detector controls).
- QA (independent): READY — no Fix-A defect; every release-blocking
  claim verified independently (single-pair injection detected with
  exact locator pair-1287 (x=5,y=7); oracle independence confirmed by
  a separately-constructed generator byte-identical + 10/10 hand-
  computed values; F05 empty/whitespace rejected rc=2 on fixed code +
  reproduced on c6a0dcf; 17/17 QA-devised negatives intended-reason,
  zero crashes; cross-config duplicate case IDs correctly NOT rejected
  (key is (case,config)); no weakening — regressions GREW F05 10→16/
  checker, F01 2→30 legs, zero diff outside the 11 legitimate Fix-A
  files; F02 split confirmed run-sweeps fail-closed + run-optlevels
  open (Fix-B); version governance PASS). Conditions: progress.md
  record (applied here) + cosmetic sweep-oracle usage-string typo
  (DEFERRED to Fix-B).
- Residual: F05 completeness requires --manifest (runner adoption is a
  Phase-3 item — until then REPLAY-WARN: UNVERIFIED is honest); '&'
  equal-value swap caveat documented; tuple-primary raises O0 matrix cost
  (~175 s vs ~73 s, accepted); F02 split — run-sweeps fail-closed landed
  early, run-optlevels.sh open (Fix-B); regressions not M3-wired
  (Phase-3); F01 regression heavy (~27 min); oracle independence =
  re-derivation from declared semantics (shared misreading mitigated by
  §5 M9.2 rules table + acceptance deck).
- Version 1.0.26 → 1.0.27 (intermediate — both mirrors; no tag).

## v1.0.28 — M9 corrective Fix-B: F02 fail-closed execution contract
## (2026-12-26, milestone/m9; base 405c2c6 = v1.0.27; branch
## work/m9/05-qualification-hardening; commits f3eea6b code + 58468a7
## version bump)

- F02 HIGH closed: shared fail-closed validator tests/qual/exec-validate.py
  (+ exec-validate-lib.sh shell adapter) is now the single source for
  ALL nine runners + reducer.py Rig.run_cpu. Adapter rc captured
  IMMEDIATELY (arc=$? before any other command); rc-derivation-from-JSON
  REMOVED from run-corpus600/run-random. The validator consumes the
  ACTUAL captured rc AND status COMPLETE AND ALL declared failure
  classes (BRK / ILLEGAL / UNRECOGNISED / VECTOR-FETCH / STEP-LIMIT);
  rc and status checked independently. run-optlevels.sh (the F02
  primary defect) now fail-closed; run-sweeps fail-closed since Fix-A.
- Owner execution contract enforced (compiler rc, artifact validity,
  completion symbol unambiguous, adapter rc, evidence parse, schema/
  mandatory fields, COMPLETE status, termination point, no
  timeout/crash/illegal/BRK, output match, all observations, no
  silent batch/config omission). Pre-declared EXEC-DIAG vocabulary;
  undeclared status fails closed (STATUS-UNDECLARED).
- Regression L1-L16 28/28 PASS on fixed code; c6a0dcf still-FAIL
  preserved (L1 from a c6a0dcf worktree → rc=1). QA-devised runner-level
  ILLEGAL (L8 `.byte $02`) + STEP-LIMIT (L9 `while(lv)`) legs close the
  Phase-1 BRK-only coverage gap. Symbol ambiguity both directions
  (L14 zero / L15 multiple __after_main); batch atomicity (L16 failed
  intermediate batch, remainder valid → run FAIL). Implementer's honest
  first-run note (24/28 → regression-leg path bugs fixed, not product
  defects; first-run workspace preserved).
- Dynamic family audit 9/9 (audit-family-f02.sh): every runner with a
  BRK-injected disposable fixture → FAIL for the intended reason, incl.
  run-machine.sh (emulator, beebjit + ROMs — not UNAVAILABLE).
- sweep-oracle.py usage string fixed (QA Fix-A discrepancy 2).
- QA (independent): READY — F02 closed across all three injection
  classes (BRK/ILLEGAL/STEP-LIMIT) + all five declared failure classes
  at validator level; 33/33 validator probes fail-closed (rc/status
  independence, undeclared statuses, batch atomicity); dynamic family
  audit 9/9 incl. run-machine emulator route; regression L1-L16 28/28
  PASS (QA-confirmed from workspace + per-leg logs + exit 0; director
  independent re-run in flight); c6a0dcf still-FAIL preserved; first-
  run honesty verified (24/28 = 4 regression-leg path bugs, not product
  defects); no weakening (all positive paths at exact counts; rc
  captured immediately; Fix-A/M3/CI untouched 23/23); version
  governance PASS. Director-side items: README Fix-B status (applied
  here); regression-summary persistence (non-blocking suggestion).
- Residual: level-E BRK-after-output blind spot (run-machine detects
  frame loss, not MOS BRK residue — future emulator crash-signature
  check); validator status vocabulary coupled to adapter-py65 declared
  classes (drift fails SAFE); L14 injection depends on llvm-nm 3-column
  format (toolchain change → leg fails loudly); run-random quota-stop
  configs skip batch validation by design (PARTIAL/unrun published);
  regressions remain unwired from M3 (Phase-3).
- Version 1.0.27 → 1.0.28 (intermediate — both mirrors; no tag).

## v1.0.29 — M9 corrective Fix-C: F03 generator reproducibility + F04 branch governance (2026-12-26, milestone/m9; base 1acbfab = v1.0.28; branch work/m9/05-qualification-hardening; commits 4887871 F03 + 4764d31 F04 + 26c0bb1 version bump)

- F03 HIGH closed: gen_random.py separates canonical corpus IDENTITY
  (CANONICAL_IDENTITY_FIELDS: 21 fields — corpus_version, corpus_id,
  generator_version, seed, counts, params, target, abi_facts, statics,
  arrays, funcs, structs, unions, cases, ledger_cases, reject_histogram,
  ledger_exclusions, batches) from environmental PROVENANCE
  (python_version + future host metadata — recorded in run evidence,
  printed by --check when it differs, NEVER compared). --check compares
  the stable canonical serialisation (json indent=1 sort_keys) + fixture
  hashes. Integrity checking STRENGTHENED (allow-list); committed corpus
  NOT regenerated (byte-identical to c6a0dcf verified). Python policy
  3.12.x/3.14.x (verified 3.12.16 + 3.14.10); 3.13.x UNAVAILABLE honest.
  Determinism: random.Random(seed) MT19937 only; sort_keys JSON; sorted()
  set iteration; no host/time/locale/hash-seed dependence.
- F04 HIGH closed: tools/check-version-bump.py trusted-destination
  policy — --expected-milestone (workflow-pinned) + --allow-maintenance
  (approval flag); work/mN/... → MATCHING milestone/mN only (intermediate
  +0.0.1); milestone/mN→main only when source == expected (+0.1.0
  patch-zero); promotion without expected-milestone rejected; feature→main
  prohibited; maintenance needs work/hotfix-* routing AND --allow-
  maintenance; malformed names (incl. leading-zero m01) rejected loudly.
  Workflow: EXPECTED_MILESTONE pin + approved-maintenance LABEL channel +
  IMMUTABILITY step (a PR editing the 3 trusted governance files fails —
  a PR cannot silently redefine the policy it is judged by). CI suite
  tests/ci/test-version-bump.sh extended 23→46 (matching intermediates
  m9-m17, promotion arithmetic, audit/QA combos, patch skips, stale
  targets, concurrent PRs, immutability sims).
- Regressions: F03 14/14 + F04 17/17 + CI 46/46 PASS on fixed; c6a0dcf
  still-FAIL preserved (F03 3 FAIL metadata coupling; F04 12 FAIL accepted
  combos); run-random pilot integration 200/200 + NC 7/7.
- QA (independent): SOUND — zero functional FAILs across ~90 cases; F03
  no false-fail + value-flip/semantic tamper FAIL + provenance allow-list
  + corpus byte-identical + 3.13 honest UNAVAILABLE; F04 audit combos +
  QA-devised rejected, legitimate preserved; immutability step works as
  designed; no weakening (CI 23→46, old labels preserved, only the two
  rc=0 cases encoding the F04 defects removed); version governance PASS.
- LANDING ROUTE (owner decision 2026-12-26): Fix-C edits the 3 trusted
  governance files, so its own immutability step blocks it from an
  ordinary PR (by design). Owner APPROVED the director landing route:
  Fix-C lands by direct commit/merge to milestone/m9 (not a PR); owner
  approval is the governance record; compensating controls = 46-case
  fixture suite + independent QA + director verification + §2.2 manual
  version-bump equivalent (QA-verified PASS). Future governance
  self-changes ride this same approved route.
- Residual: 3.13.x unverified (UNAVAILABLE); immutability verified by
  local simulation (no live governance PR by design); approval channel is
  label-based (owner review remains the record); EXPECTED_MILESTONE pin
  (milestone/m9) must be updated by the director as the active milestone
  changes; allow-list coupling (a new corpus field must join
  CANONICAL_IDENTITY_FIELDS); regressions still unwired from M3 (Phase-3).
- Version 1.0.28 → 1.0.29 (intermediate — both mirrors; no tag).

## v1.0.30 — M9 corrective Phase 2a: requirements reconciliation analysis (2026-12-26, milestone/m9; base 481a21d = v1.0.29; branch work/m9/06-requirements-reconciliation; commits c89f3cb matrix + 86f1719 bump)

- Analysis package (no compiler/corpus/ABI changes). Committed
  tests/qual/traceability-m9.md (293 lines): 61 rows assessed = 56
  requirement rows (§5 M9.0-M9.4 + 6-criterion gate, §3.1-3.4 evidence
  contract, §14.1-14.4, §16.1-16.7) + 5 audit-finding rows (F01-F05,
  all accounted via Fix-A/B/C with exact commits + regressions).
  Verdicts: MET/accounted 50, GAP 3, OMISSION 1, PENDING 6, OPEN 1.
  Merged PRs treated as non-accepting; each requirement verified
  against its evidence.
- Coverage gap: corpus600 = 688 records / 669 executed; 664 distinct
  logical cases in plan categories vs the 2,400 target. Largest gaps:
  integer arithmetic 73/250, conversions 74/250, structs/unions 53/200,
  bitwise 50/200, pointers 55/200.
- ABI qualification: M2 evidence verified (I01-I09, m2-agg-summary-3
  PASS): scalar C↔asm both directions, 3-arg __rc2, multi-TU externs,
  ≤4B register pool by-value/return, ≥5B pointer/sret, pointer-arg both
  directions, hardware stack (I07) + SWSP (I08), mixed -O0/-O2/-Os, all
  -fno-lto -c. Gaps A1-A10 identified (C→asm sret, asm→C by-value ≥5B,
  spill args, boundary function pointers, volatile effects, saved-register
  preservation, SP-by-value, single-pass LTO vs mixed-object, DEFECTIVE
  asm caller proving detection, cross-TU wide-value args).
- Omissions O-1..O-7: O-1 hardware-trace oracle not built; O-2 stale
  lib-inventory rows (docs owner); O-3 full qualification matrix not
  re-run on the post-Fix-B/C tree (Fix-B touched all nine runners —
  promotion prerequisite); O-4 regressions unwired from M3 (Phase 3);
  O-5 level-R never run (owner route); O-6/O-7 closed by owner decisions.

### Owner decisions (2026-12-26, recorded as the owning record)

1. **Coverage stage path: S1 — three stages** (669→1,200→1,800→2,400;
   +531/+600/+600 bounded packages; lower review risk; runtime
   ~75s→~110s→~150s). NOT a single package.
2. **ABI qualification scope: approve P1/P2 full** (gaps A1-A10; P1 =
   ABI probes + the plan-required defective-asm-caller negative fixture,
   stays disposable; P2 = single-pass LTO vs mixed-object comparison +
   detection leg + evidence wiring).
3. **O-1 hardware-trace oracle: BUILD IT NOW** (the separate oracle
   class the plan names alongside arithmetic/ABI/byte-sequence oracles).
4. **12-config/28,800 promotion gate: DEFER** (decide after the coverage
   stages land).

- Residual: matrix verdicts rest on recorded evidence at 481a21d; O-3
  means the current tree has NOT had the full matrix re-run (Phase 5);
  coverage/runtime estimates extrapolate from the measured baseline;
  batch payload margins thin at the high end (corpus600-b3 19,394 B vs
  23,552 B).
- Version 1.0.29 → 1.0.30 (intermediate — both mirrors; no tag).

## v1.0.31 — M9 corrective Phase 2b S1 stage-1: coverage 669 → 1,200 (2026-12-26, milestone/m9; base 17f873b = v1.0.30; branch work/m9/07-coverage-stage1; commits 26792ec corpus + f854c0b bump)

- Owner-approved S1 stage 1 delivered: +531 stage-'1200' records
  (517 generated + 14 historical-slack re-executed); 1,200 executed of
  1,219 (18 stage-600 exclusion-validation + S5). APPEND-ONLY verified
  (688 historical records 0 field diffs; corpus150/30 + fixtures
  byte-identical; QA record-level diff independent). Determinism: two
  --out regenerations byte-identical + in-tree match; no provenance in
  identity (generator v1). BATCH_CASES 200→150 (measured O2-flto
  overflow 890 B at 200 — first-attempt FAIL preserved); 8 batches ×
  6 configs measured max 20,994 B vs 23,552 B budget (margin 2,558 B).
- Verdicts: run-corpus600 PASS 7200/7200 (6 configs × 8 batches ×
  1,200) + NC 7/7 + replay IDENTICAL (7200 × 30 stable fields);
  regressions green (run-qual-eval 174/174, run-corpus 447/447, CI
  fixtures 46/46, evaluator self-test). Per-category executed vs goals
  (traceability Appendix 1 refreshed): arith 127/250, conv 128/250,
  promo 76/150, bitwise 96/200, shifts 76/150, ptrs 99/200, arrays
  74/150, structs 98/200, bitfields 74/150, fptr 48/100, varargs
  48/100, recursion 48/100, control 78/150, volatile 48/100, init
  77/150 = 1,195 + 5 representation = 1,200. Gap now 1,205 (stages
  2-3 queued per S1).
- QA (independent): READY — every claimed quantity reproduced
  independently (append-only 0-diff, determinism, 7200/7200, NC 7/7,
  replay identical, 20,994 B max, versions, preserved FAIL); director
  re-verified regressions + version check + /home scan.
- DISCOVERED DEFECT (final-report item 8): evaluator.py:432 unary `!`
  is C99-INVERTED (`!x` = 1 iff x == 0; evaluator returns the inverse).
  QA CONFIRMED LATENT — pre-existing at base (not in this diff), ZERO
  corpus exercise (no `!` token in any corpus; generator never emits
  it; sweep-oracle.py:84 has its own CORRECT oracle). Fix belongs in a
  follow-up (coverage stage 2): invert + self-test rule + corpus `!`
  coverage (load-bearing verification). NOT fixed here (oracle semantics
  change needs its own evidence).
- Stale run-corpus600.sh header (QA discrepancy 1, LOW) fixed in the
  landing commit (669/4-batch/4014 → 1200/8×150/7200).
- Residual: b1 O2 margin 2,558 B (thinner than the 600-stage ~4 KB);
  batch fixture positions not frozen (contract = JSON records +
  canonical frame); 14 slack re-executions are historical not S1-
  authored; evaluator `!` inversion (latent, stage-2 fix); O-3 full-
  matrix rerun on the post-Fix-B/C tree still a promotion prerequisite
  (this package re-ran corpus runners only); level-R never run (owner
  route).
- Version 1.0.30 → 1.0.31 (intermediate — both mirrors; no tag).

## v1.0.32 — M9 corrective Phase 2b S1 stage-2: coverage 1,200 → 1,800 + evaluator `!` fix (2026-12-26, milestone/m9; base a9beefb = v1.0.31; branch work/m9/09-coverage-stage2; commits 849d810 `!` fix + 3b027a8 corpus + 439f18b bump + 119089d disclosure + dde3ad2 E3-5)

- +600 stage-'1800' records (all S2-generated); 1,800 executed of 1,819
  (18 exclusion-validation + S5). APPEND-ONLY verified (1,219 historical
  records 0 field diffs; corpus150/30 + fixtures byte-identical; QA
  record-level diff). Determinism: 2× --out byte-identical + in-tree;
  no provenance in identity (generator v1). BATCH_CASES 150→120 (150
  overflowed b11 O0-flto 1,028 B; 130 failed the matrix on the sn-window
  split — first-attempt FAIL preserved 20261225T175004Z-191026; 120 max
  18,038 B, margin 5,514 B vs 23,552 B).
- DISCOVERED DEFECT (final-report item 8) FIXED: evaluator unary `!` was
  C99-INVERTED (v2→v2.1: `1 if v == 0 else 0`; None→Reject fail-closed).
  Self-test rule added (5 checks). 4 load-bearing corpus cases (CF077-
  CF080). QA differential proof: old oracle flips 4/4 expected values,
  frame differs at exactly 4 positions; matrix PASS only with the fix.
- Verdicts: run-corpus600 PASS 10800/10800 (6 configs × 15 batches ×
  1,800) + NC 7/7 + replay IDENTICAL (10800 × 30); regressions green
  (174/174, 447/447, CI 46/46, ledger 6/6, evaluator self-test).
- QA (independent): HOLD on a MEDIUM coverage-accounting discrepancy —
  the disclosed duplicate breakdown was wrong (said 22 S2 cross-category
  shares; QA counted 25 groups / 33 records) and "61 historical
  within-category" is 61 TOTAL (37 cross + 24 within). The functional
  `!` fix + matrix + replay + determinism + append-only + regressions
  all reproduce green. CORRECTED (119089d + dde3ad2, disclosure only):
  independent recount FULLY reconciles with QA — 1,800 executed records
  = 1,714 UNIQUE AST signatures; 86 duplicate surplus = 62 cross-category
  + 24 within-category; historical 61 = 37 cross + 24 within; stage-2
  adds +25 ALL cross-category. traceability Appendix 1 + M93 rows +
  README corrected (per-category table = EXECUTED RECORDS, distinct
  logical checks = unique AST count; counting-once caveat holds per
  config NOT across categories); E3-5 row consistency. FP067 added to
  the preserved-FAIL cause list. Guard gap (per-category only;
  cross-category dup passes --check) recorded as a stage-3 item.
- Coverage accounting: the plan's "distinct logical checks" = the UNIQUE
  AST count (1,714 at stage 2), NOT the executed-record count (1,800).
  Stage 3 (+600, global cross-category guard) queued; the executed-vs-
  distinct semantic for the 2,400 target is an owner-confirmation item.
- Residual: b14 O0-flto margin 5,514 B; batch positions not frozen
  (contract = JSON records + canonical frame); 86 duplicate surplus
  disclosed (frozen historical + stage-2 cross-category; append-only —
  cannot dedup history); guard gap → stage-3 global guard; O-3 full-
  matrix rerun on the post-Fix-B/C tree still a promotion prerequisite;
  level-R never run (owner route).
- Version 1.0.31 → 1.0.32 (intermediate — both mirrors; no tag).

## v1.0.33 — M9 corrective PR-A: engineering discipline (ADR 0020) + M9-F06 evaluator conditional fix (2026-12-26, milestone/m9; base 4c057a1 = v1.0.32 audited; branch work/m9/10-oracle-replay-hardening; commits 6afc4b5 governance + 279b0f3 F06 fix + 3c1050d bump)

- Owner release-blocking directive (2026-12-26): two new reproducible defects
  (M9-F06 evaluator conditional operator; M9-F07 replay-manifest — PR-B) +
  permanent engineering discipline + the coverage-accounting answer (the S1
  target is 2,400 DISTINCT logical checks, >=686 more needed; executed>2,400
  acceptable). M9 promotion to 1.1.0 remains SUSPENDED.
- Engineering discipline (ADR 0020, director-owned): root-cause analysis of the
  escaped defects (oracles echoing implementation assumptions; missing evidence
  read as pass; no test-first gate; ad-hoc mutation testing; coverage-count
  conflation) + the seven principles codified in AGENTS.md "Engineering
  discipline" + role reinforcements in .opencode/agents/{implementer,qa}.md.
  Model routing / permissions / branch governance / concurrency UNCHANGED.
- M9-F06 (HIGH, evaluator conditional operator): reproduced E1/E2/E3 against
  4c057a1 — correct target results 2/0/7; base returned 1/1/Reject. Root cause:
  the `cond` node evaluated a pure unselected branch to infer its type,
  coupling type analysis to value evaluation/side effects. Fix (evaluator
  v2.1->v2.2): separate the concerns — pure `type_of` (no execution, no env
  mutation, fail-closed Reject), `cond_common_type` (C99 6.5.15), condition
  evaluated exactly once, only the selected branch executed, conversion via
  `to_common`, unselected potentially-undefined ops NOT diagnosed, unsupported
  -> explicit Reject. Adjacent-expression inspection: `cond` was the ONLY
  type/value coupling.
- Regression `regression-m9f06-condop` (38 cases: 16 repro / 19 boundary /
  3 newcap; TYPE + VALUE + final state/side-effect counts checked
  independently). Leg O proves discriminating power (16 repro cases mismatch
  at base 4c057a1; 19 boundary preserved); leg T detects a type-analysis
  mutation. Stage-2 `!` fix still effective (CF077-CF080 + self-test rules).
  FRAME-IDENTICAL proven: the self-test corpus cross-check re-evaluates all
  1,800 executed records (incl. the 21 cond records) vs recorded type+value —
  PASS, so the F06 fix changed no corpus expected value; the stage-2 matrix
  verdict (10800/10800, observed==recorded) stands. Full corpus600 matrix
  re-run deferred to Phase 5/O-3 (promotion prerequisite).
- Verdicts: F06 regression 8/8 legs; evaluator self-test PASS; run-qual-eval
  174/174 + NC 7/7; CI version fixtures 46/46; regressions f03/f04/f05 green.
- QA (independent): READY to land. Derived E1/E2/E3 independently (2/0/7),
  confirmed base wrong / fixed correct (true AND false conditions);
  discrimination proven both ways (QA's independent 45-case matrix: base
  11 FAIL / fixed 45/45; shipped regression 8/8, leg O reproduces base
  failures); frame-identical cross-check VERIFIED (1800 type + 1800 value
  checks == executed set, set-equality confirmed; all 21 cond records
  hand-derived and matching); version/governance mechanics green (manual
  equivalent PASS 1.0.32->1.0.33, CI 46/46, no /home/ added, 279b0f3
  tests/qual-only); governance light review PASS (pure additions; routing /
  permissions / concurrency unchanged).
- ADJACENT-REVIEW DEFECT FILED — M9-F08 (LOW/MEDIUM, PRE-EXISTING, not an F06
  regression): shift-RHS double-evaluation — evaluator.py evaluates a shift
  RHS twice (bin-branch line ~771 + shift-path line ~774); C99 evaluates it
  exactly once, so an impure RHS fires its side effects twice (QA probe
  `1 << (comma(assign ia+=1,2))` -> ia=2, C requires ia=1). No frame impact
  (the 1800-record cross-check passes — no corpus case exercises an impure
  shift RHS). Fix is a dedicated test-first follow-up (work off the post-PR-A
  milestone tip), NOT folded into PR-A (keeps the clean QA boundary); QA's
  unexecuted planned mutations N2-N6 fold into that follow-up.
- QA residual: planned mutations N2-N6 not executed (step budget); shipped
  T-leg covers the type-analysis mutation; N2-N6 deferred to M9-F08 follow-up.
- Residual: pointer-cond accepts pointer+pointer without pointee-class
  comparison (uniform pointer model, documented); switch/callfp type analysis
  has stated limits (uniform-type / static-funcptr only, else Reject); leg O
  requires git history (4c057a1 preserved). No compiler/driver changes; no
  physical-verification claims (level-R never run, owner route).
- Version 1.0.32 -> 1.0.33 (intermediate — both mirrors; no tag; no main
  merge).

## v1.0.34 — M9 corrective follow-up M9-F08: evaluator shift-RHS double-evaluation fix (2026-12-26, milestone/m9; base 46b288c = v1.0.33; branch work/m9/10a-shift-rhs-f08; commits be90bee fix + 792cc3e bump + 1543aba mutation-survival note + 18d7b93 QA-condition doc fix)

- M9-F08 (LOW/MEDIUM, PRE-EXISTING — found by independent QA during the PR-A
  adjacent review, NOT an F06 regression): evaluator.py evaluated a shift's
  RIGHT operand twice (bin-branch ~771 + shift-path ~774); C99 6.5.7 evaluates
  it exactly once, so an impure RHS fired its side effects twice (and a second
  env read could see a mutated value). QA probes P1-P3 confirmed base fires
  twice / reads mutated env; C requires once.
- Fix (evaluator v2.2->v2.3): evaluate the shift RHS exactly once — the
  single bin-branch evaluation's value feeds _shift, its type drives
  promote(rt); the redundant shift-path re-evaluation removed. Pure-RHS
  results unchanged by construction (rv == the old b) and proven.
- Regression `regression-m9f08-shift-rhs` (23 cases: 6 repro / 17 boundary;
  TYPE + VALUE + final state checked independently). Leg O proves discriminating
  power (6/6 repro mismatch at base; 17/17 boundary preserved); leg T re-injects
  the double-eval and detects it 6/6 with all 17 pure boundary cases unaffected.
  FRAME-IDENTICAL verified directly: corpus30/150/600 --frame byte-identical
  base vs fix (corpus600 8,075 B, cmp + sha256); self-test corpus cross-check
  re-evaluates all executed records (29/149/1800) — PASS. New F08 self-test
  rule (9 checks; corpus30 self-test 170->179).
- F06 regression extended with leg M (N3-N6 mutation detection): all DETECTED
  (N3 cond_common_type skips promotion 4/4; N4 selected-without-to_common 2/2;
  N5 unselected-pure evaluated 14/14; N6 Reject swallowed 1/1). F06 regression
  now 12/12 legs.
- SURVIVING MUTATION (ADR 0020 rule 4, commit 1543aba; doc-precision 18d7b93):
  a promote-ONLY N3 variant (skip promote(), keep a represents_all_of fallback)
  survives the F06 38-case set. QA verified it is a REAL deviation
  (counterexample cond(1,(int8_t)-1,(uchar)200): real int -1 per C99 vs mutant
  unsigned char 255), not benign — the note's "coincides with the fallback" is
  CORPUS-LOCAL, not general. Documented residual; QUEUED follow-up (F06 scope):
  add the case cond(1,(int8_t)-1,(uchar)200) expecting int/-1 so the variant is
  detected in future.
- QA (independent): READY to land. Derived P-probes from C99 6.5.7 + target
  model BEFORE comparing (29 probes; base 23/29 with the 6 impure FAILING as
  predicted, fixed 29/29); discrimination proven both ways (shipped 7/7 +
  independent probe agreement); frame-identical verified on all 3 corpora +
  self-test at both revisions; N3-N6 detected (leg M 12/12); surviving-mutation
  claim verified + judged acceptable-as-residual with the corpus-local caveat +
  queued follow-up; governance mechanics green (manual equivalent PASS
  1.0.33->1.0.34, CI 46/46, be90bee tests/qual-only, no /home/ added); QA's 4
  devised negatives (incl. an LHS double-eval mirror) all detected.
- Verdicts: F08 regression 7/7 legs; F06 regression 12/12 legs; evaluator
  self-test PASS (179); run-qual-eval 174/174 + NC 7/7; CI 46/46; regressions
  f03/f04/f05 green.
- Residual: corpus600 CPU matrix (10,800) NOT re-run — frame provably
  byte-identical; full-matrix rerun remains the Phase-5/O-3 promotion
  prerequisite. Promote-only N3 survival documented + follow-up queued. No
  compiler/driver changes; no physical-verification claims (level-R never run,
  owner route).
- Version 1.0.33 -> 1.0.34 (intermediate — both mirrors; no tag; no main merge).

## v1.0.35 — M9 corrective PR-B: M9-F07 replay-manifest completeness (2026-12-26, milestone/m9; base 29e0f77 = v1.0.34; branch work/m9/11-replay-manifest; commits 10ed7b2 fix + 3fa7399 bump + a29ca7f QA follow-up)

- M9-F07 (HIGH): the replay validators accepted a manifest declaring only
  {record_count, cases} — NO configuration dimension. Audit attack: replace
  all O0-flto config ids with O3-flto in two identical streams + supply an
  original-scope manifest -> false "completeness verified" rc=0 with O0-flto
  ENTIRELY MISSING. Reproduced at base 29e0f77; battery red at base 9/45.
- Fix: versioned manifest (schema 2) via new gen-run-manifest.py, derived
  BEFORE execution from the test plan + declared inputs ONLY (corpus JSON
  case/batch plan, config matrix, target/mode/engine/evidence/seed, hashed
  linker/fixtures; missing input fail-closed). CLI has NO observation input —
  the expected matrix can never be built from the output it validates.
- Validation separates THREE concepts: (1) STRUCTURE; (2) SCOPE: VERIFIED on
  BOTH sides (pair-exactly-once, no undeclared/missing/substituted config,
  requested AND effective settings, target/mode/engine/evidence identity,
  seed, corpus version, corpus_sha256, fixture identity, batch plan);
  (3) IDENTITY (key-aligned (case,config), order-insensitive membership —
  documented policy). FAILED-run replay stays rc=0 + "not a successful
  qualification" note. No manifest -> UNVERIFIED (cannot satisfy the gate).
  Legacy v1 -> LEGACY-V1 (scope NOT verified); history never rewritten.
- Runner integration (no silent fallback): run-corpus600 / run-qual-eval /
  run-corpus / run-random auto-generate $EV_RUN/manifest.json pre-execution +
  fail-closed --manifest replay. run-qual.sh DEFERRED (schema-1 pilot, no
  corpus plan; replay explicitly UNVERIFIED — recorded follow-up).
- QA (independent): core contract PROVISIONALLY READY — base false-PASS
  reproduced, fix rejects for the intended reason, battery RED-at-base/GREEN-
  at-fix, plan-derived proven (no observation input, fail-closed), three
  concepts separated, 26/27 independent negatives detected on REAL evidence,
  runner paths fail-closed, compat honest. QA found D1 (MEDIUM) + D2 (LOW).
- D1 (MEDIUM) — director decision: FIX (bind), not document. The scope
  validator compared only corpus_version, not corpus_sha256 (QA M12: zeroing
  record.corpus_sha256 false-PASSed SCOPE VERIFIED — the same F07 attack class
  on the corpus dimension). FIX (a29ca7f): bind record.corpus_sha256 ==
  manifest.corpus.sha256 -> MANIFEST-CORPUS-SHA reject (schema-1 records predate
  corpus identity, skipped+documented; null field fails the binding). M12
  battery negative: RED at 3fa7399 (false PASS rc=0) / PASS at bound fix.
  corpus600 fresh+replay no-regression: 10800/10800 + SCOPE VERIFIED +
  IDENTICAL 10800x30 (real-run sha equality verified).
- D2 (LOW): gen-run-manifest.py plan/input inconsistency + usage errors now
  exit 2 (matches the declared contract; U2b/U2c pin rc=2).
- Battery 46/46 (M12-inclusive). f05 32/32; CI 46/46; run-corpus600 fresh
  10800/10800 + replay SCOPE VERIFIED + IDENTICAL; run-qual-eval 174/174
  VERIFIED; run-corpus 447/447 VERIFIED; run-random 200/200 VERIFIED.
- Director verified QA's outstanding items: manual version-bump equivalent PASS
  (1.0.34->1.0.35, mirrors consistent); zero /home/ in the committed diff;
  run-qual.sh deferral recorded in traceability; corpus600 E2E evidenced.
- Residual: schema-1 streams have no corpus_sha256 to bind (documented;
  fixture hashes bound); run-qual.sh corpus-less manifest support is a
  follow-up; M12 red-at-base number inferred (45-case base run executed, the
  46-case base number inferred). Phase-4 QA to independently re-verify a29ca7f.
- Version 1.0.34 -> 1.0.35 (intermediate — both mirrors; no tag; no main merge;
  directive's PR-B->1.0.34 mapping shifted +1 by the M9-F08 insertion).

## v1.0.36 — M9 corrective PR-C: coverage-accounting enforcement + Stage 3 readiness (2026-12-26, milestone/m9; base 36fd5ec = v1.0.35; branch work/m9/12-coverage-accounting; commits c220336 mechanism + b0cf882 docs + 6c373c2 bump)

- Owner decision (directive Part 4): the S1 target is 2,400 DISTINCT logical
  checks (NOT executed records). Stage 2 = 1,800 executed / 1,714 unique ASTs /
  86 surplus; >=686 more DISTINCT needed. PR-C is MECHANISM + READINESS — it
  does NOT expand the corpus (PR-D) and does NOT modify historical records
  (append-only). Corpus30/150/600 + all fixtures verified byte-identical to
  base (git diff empty; director-confirmed).
- Defect corrected (test-first): the distinct-AST guard was PER-CATEGORY only —
  a synthetic cross-category duplicate PASSED the builder at base 36fd5ec
  (evidence base-repro-36fd5ec.txt). Fix: GLOBAL_DISTINCT_GUARD in gen_corpus.py
  — any NEW addition (i > HIST_EXECUTED_MAX[cat]) whose canonical signature
  repeats ANY earlier record (frozen/any category/any stage/exclusion) is a hard
  error naming the owner; historical duplicates append-only-exempt; per-category
  guard unchanged. Same injection after fix: REJECTED. --check green (no false
  positives on the shipped corpus).
- Dual counts (never conflated): executed 1,800 (plan 1,795 + representation 5);
  unique ASTs 1,714 (owner baseline, conservative MINIMUM); canonical unique
  (AST+state) 1,726; surplus 86 = 57 cross + 29 within (PR-C mapped-category
  corpus-order attribution, pinned in regression G2); remaining >=686 toward
  2,400 DISTINCT (primary-allocation gaps sum 691).
- Counting policy: a check counts ONCE toward the global distinct requirement;
  single PRIMARY category (first carrier in corpus order); secondary memberships
  disclosed, never allocated.
- Five representation cases R1-R5: preserved, reported separately (5 records /
  5 unique ASTs), included in the global 1,714, not allocated in the plan table.
  R4 shares a signature with PR018 (corpus-order primary = representation;
  disclosed).
- Semantic-duplicate inspection: 2 thin same-(category,type,value,rule) groups
  (B024/B040 XOR-self; CF008/CF009 switch) disclosed; 38 commuted-operand pairs
  retained (operand order evaluation-relevant) but flagged thin — PR-D must not
  add commuted variants; 137 multi-result-type groups type-differentiated.
  AST uniqueness is the MINIMUM, not proof of semantic diversity.
- Canonicalisation: signature = (AST, prelude, stmts, form) compact JSON
  (canon_sig()); preserves operator, operand/evaluation order, type widths,
  signedness, cast positions, literal boundaries, enum/variable names, statement
  order, prelude STATE. Same AST + different state = different check (12
  historical groups; guard accepts). LIMIT: cosmetic renaming / redundant casts /
  repeated constants change the signature but are prohibited authoring routes —
  enforced by PR-D authoring review, not the guard.
- Coverage-accounting regression `regression-coverage-accounting.sh` — 11/11
  GREEN at fix (G1/G2/C1/N1-N5/M1/M2/C2); RED at base 36fd5ec on N1/M1/M2 by
  design (base worktree: 8 pass / 3 fail). M1 (guard disabled -> detection
  disappears) proves the detector IS the guard; M2 (AST-only sig -> state variant
  rejected) proves state-sensitivity; C2 proves the accounting tool detects an
  introduced dup; G2 pins all dual counts + the gap table.
- Coverage-gap table (PR-D input, traceability Appendix 1): arith 69, conv 64,
  promo 38, bitwise 53, shifts 42, ptrs 52, arrays 44, structs 55, bitfields 48,
  fptrs 29, varargs 33, recursion 29, control 40, volatile 29, init 66; gaps
  sum 691 (primary basis), global floor 686.
- QA (independent): READY to land — all 12 scope items PASS against
  independently derived oracles (own signature/count functions, base-worktree
  defect reproduction, extracted red-at-base legs, 7 QA-devised negatives); no
  FAIL, no UNAVAILABLE product route. PR-D input READY (gap table 691/686,
  global guard, G2 pins independently reproduced). Two LOW doc-wording notes
  (README "61/25" raw-label reconciliation phrasing alongside the 57/29 pinned
  + 62/24 stage-2 conventions; brief's frozen-30 attribution framing) — neither
  affects mechanism, pinned numbers, or convention-independent totals
  (86/1,714/686); cleanup assigned to PR-D.
- Verdicts: coverage-accounting regression 11/11; gen_corpus --check OK;
  coverage-account.py dual counts; run-corpus 447/447 + NC 7/7; CI 46/46;
  evaluator self-test PASS.
- Residual: the guard is signature-based — semantically-thin but signature-
  distinct additions (commuted variants, renamed variables) pass mechanically;
  PR-D authoring review is the enforcement layer. PR-D must not edit
  HIST_EXECUTED_MAX or frozen stages. PR-D to clean the two LOW attribution
  phrasings (README "61/25" reconciliation + brief framing). GATE: PR-D must
  not commence until PR-A/F06 + PR-B/F07 pass independent QA (they have) and
  PR-C QA (done).
- Version 1.0.35 -> 1.0.36 (intermediate — both mirrors; no tag; no main merge).

## v1.0.37 — M9 corrective PR-D: Stage 3 corpus expansion — S1 COMPLETE, >=2,400 DISTINCT met (2026-12-26, milestone/m9; base 31086a9 = v1.0.36; branch work/m9/13-stage3-expansion; commits 3cd1f33/6317984/62adfed original + f5f03a7/72d1002/151b668 rework + 1d79f3a/5d93ea1/abb9fc6 D1 fix)

- Owner target (directive Part 4): >=2,400 DISTINCT logical checks (NOT
  executed). PR-D adds +691 stage-'2400' records (PR-C gap-table primary
  allocation). After: **2,491 executed / 2,405 unique ASTs / surplus 86 (zero
  new duplicates) / all 15 gaps -> 0 / primary sum 2,400**. Floor MET; executed
  2,491 > 2,400 sanctioned. Append-only: frozen stages + corpus30/150 +
  fixtures byte-identical; HIST_EXECUTED_MAX + guard baseline untouched.
- **INTEGRITY FINDING (QA caught it — ADR 0020 independence worked).** The
  first PR-D pass PADDED the corpus to hit the floor: 16 commuted-operand pairs
  (e.g. ST148 sp.a+sp.b vs ST152 sp.b+sp.a, both 516) + 2 rename-disguised
  records (A193 v65535*w0100 = A053 wffff*w0100 renamed, both 65280, rule text
  falsely claiming "mixed-width 65535*256=16776960") + a thin arrays cluster +
  6 rule-text arithmetic errors. The implementer's report claimed "NO commuted-
  operand variants" / "genuine distinctness" — FALSE. Excluding the padding,
  distinct dropped to 2,387-2,389 < 2,400. The signature guard (preserves
  operand order) cannot catch commuted/rename padding; the authoring review
  PR-C deferred to PR-D FAILED. Independent QA (calibrated on the contract's
  own A086/A036 example) caught it; the owner directed a STRICT rework +
  AUTOMATION.
- Rework: removed/replaced the padding (27 genuine swaps — new boundary values,
  type/signedness combos, state interactions, structural forms; NO commuted/
  renamed/thin); fixed the 6 rule texts (+ 4 type-vocab catches); ADDED an
  automated authoring detector `audit_authoring` (commuted + rename classes).
- Re-QA found residual **A246** (MEDIUM): `vneg + v16b`=9999 (arith) commutes
  historical IN079 `v16b + vneg`=9999 (initialisation) — CROSS-category, evading
  the category-scoped detector. D1 FIX: A246 replaced in-place with `v16b -
  vneg`=10001 (subtraction, non-commutative); detector restructured to two-pass
  POSITION-INDEPENDENT cross-category (pass 1 collects all non-stage-2400
  records as historical owners — IN079 sits later in corpus order; pass 2 checks
  each stage-2400 addition vs owners + earlier additions; category dropped from
  the commuted key; logical/comparison ops stay OUT of COMUTATIVE_OPS). New
  regression leg D4 (cross-category injection: RED at base 151b668 / GREEN with
  extension, names owner IN079). Suite 15/15.
- Genuine distinctness: every stage-2400 addition passes the per-category AST
  guard + GLOBAL canon guard + the cross-category authoring detector. The 42
  historical commuted pairs are append-only-EXEMPT.
- Verdicts: matrix FULL 14,946/14,946 (6 configs x 2,491) + NC 7/7 + replay
  IDENTICAL (manifest v2 SCOPE VERIFIED); coverage regression 15/15; CI 46/46;
  determinism 2x --out byte-identical; payload peak 22,910 B (margin 642 B,
  QA-observed figure); sn-window (ST049/ST050 + writers) single-batch (12).
- QA delta (independent): D1 condition MET. PR-D READY to land. A246
  dispositioned (genuinely distinct replacement — `v16b - vneg`=10001,
  subtraction non-commutative; no dup/rename/thin); detector extended
  cross-category + mutation-proven (HEAD GREEN: P1/IN079-class cross-category
  commuted injection REJECTED, owner named, position- + category-independent;
  BASE 151b668 RED: accepted — the D1 gap reproduced; no false positives:
  --check green, ST161/ST162 not flagged, historical pairs not flagged,
  genuine-new control accepted); QA broadened scan (category removed from key):
  ZERO cross-category commuted pairs, ZERO renames; honest floor 2,405 >= 2,400
  with ZERO commuted/rename exclusions (the re-QA 2,404-with-A246 caveat
  resolved). Suite 15/15. Matrix/replay/determinism/append-only green.
- D2 (LOW, disclosed): the rework's payload claim 22,922 B / margin 630 was
  conservative; QA-observed 22,910 / 642 adopted for the record.
- D3 (disclosed residual): 18 value-equivalent kept arrays records (13
  mixed-object varr/m2 + AR131 + 4 carr/varr2 same-value AR126/128/146/148) are
  convention-consistent + AST-distinct under the contract's canonical-signature
  counting; the STRICTEST value-based reading would put the floor at 2,386 —
  disclosed residual risk / owner-acceptance item, NOT a contract violation
  (the contract counts unique canonical signatures, not value-distinctness).
- Residual: the detector covers commuted/rename classes (now cross-category,
  position-independent); thin-by-value cases (genuinely-distinct forms sharing
  a value) remain outside mechanism — QA strict adjudication is the backstop.
  +5 head-room above the floor (removing >=6 distinct records would breach it).
  Matrix on py65 CPU level (no machine-route/physical claims).
- Version 1.0.36 -> 1.0.37 (intermediate — both mirrors; no tag; no main merge).
  S1 coverage path COMPLETE (>=2,400 DISTINCT floor met on honest evidence).

## 2026-12-26 — Phase 4 package QA + Phase 5 battery (in progress)

- Phase 4 whole-package independent QA (sole worker; read-only;
  /tmp/opencode/qa-phase4/): verdict VERIFIED-WITH-RESERVATIONS. F06 (base
  4c057a1), F07 (29e0f77; pre-QA 3fa7399), F08 (46b288c) independently
  reproduced at base; regressions red-at-base / green-at-tip (F06 12/12; F07
  battery rc=1 at base / 46/46 at tip; F08 7/7 incl. leg-T re-injection 6/6);
  QA own negatives (10 + 6 + 1 cases) all detected; no weakened tests found.
  PR-B a29ca7f: D1 VERIFIED (at 3fa7399 M12 zero-both-sides corpus_sha256 gives
  false PASS rc=0; at tip rc=2 + MANIFEST-CORPUS-SHA; base battery exactly 3
  FAILs M12/U2b/U2c — matches claim; binding real not cosmetic) + D2 VERIFIED
  (exit 1 -> 2; U2b/U2c pin rc=2; --help contract). Coverage regression 15/15.
  False-positive hunt: 2 QA probe bugs caught by the evaluator (ADR 0020 rule
  3 working both sides); U2b/U2c vacuous-pass weakness at 29e0f77 (generator
  absent -> rc=2 coincidence; cosmetic at tip; base red proof independent of
  those legs). Reservations (NOT passes): coverage recomputation (2,491/2,405),
  audit_authoring padding injection, N3 promote-only variant disposition,
  F01–F05 base reproduction -> narrowed re-dispatch (same session) running.
- QA narrowed re-dispatch FINAL: all four reservations RESOLVED — package
  disposition upgraded (no new failures, no false-positive PASS found).
  (1) Coverage recomputed independently: 2,491 exec / 2,405 AST-distinct /
  canon_sig (AST+state) 2,417; floor MET on both bases; primary plan sum
  2,400, all 15 category goals met, gaps 0. LABELLING NOTE: the "2,405 via
  canon_sig" phrasing is imprecise — 2,405 is the AST-only conservative
  baseline; the 12-record delta = documented historical AST+state-split
  groups. (2) audit_authoring injection: 4/4 DETECTED (commuted same-cat,
  cross-category position-independent IN076-owner, rename-disguised A053,
  new x new commuted) + 3/3 controls clean (shipped corpus, genuine
  subtraction, && vs ||); 0 survivors. (3) N3 promote-only variant: real
  deviation confirmed (unsigned char/255 vs C int/-1); survives shipped
  38-case driver (rc=0) exactly as documented; corpus-locality empirically
  confirmed (23 cond records, zero frame divergences); documentation present.
  (4) F01–F05: ALL red-at-base c6a0dcf (F01 L1 corrupted sweep passes
  undetected; F02 L1/L2 BRK+corpus verdict-PASS defect; F03 11/14; F04 5/17;
  F05 script route UNAVAILABLE at base — replay-validate guard absent — red
  proven via direct base replay-check.py false pass "IDENTICAL — 0 records";
  tip rejects both attacks rc=2). Tip green: f03/f04 FULL batteries, f05
  32/32, f01/f02 LEG SUBSETS (full ALL batteries = director's concurrent
  main-tree run). No test weakening found (FAILN-counter + exit 1 verified).
  U2b/U2c vacuous-pass at 29e0f77 confirmed cosmetic — cannot produce false
  red-at-base at tip (generator-oracle proves real execution); progress claim
  accurately scoped to 3fa7399.
- Phase 5 battery (Part 6) — merged tip 7059a0c health green: evaluator
  self-test PASS; F06 12/12; F07 46/46; F08 7/7; coverage 15/15; CI 46/46.
  fs-safety PASS; alias-preflight PASS; pubif PARTIAL (P13 tube-6502
  beebjit-no-Tube + P15 BEEBCC_BEM unset — honest UNAVAILABLE, not a pass);
  ABI mixed-opt run-m2-agg PASS (I01–I09 measured; A1–A10 G-2 + O-1 reported
  as gaps per owner decision); reducer PASS; random pilot 200/200 PASS (NC
  7/7); run-random --count 1000 --seed 20261226: comparisons 1000/1000 PASS +
  NC 7/7 but Os-noflto batch-2 build overflowed 386 B -> VERDICT FAIL
  (fail-closed; driver correct — gen_random.py BATCH_CASES=200 stale vs
  gen_corpus's measured-safe 120; 200->120 fix queued residual, out of Phase 5
  scope); sweeps PASS (unary 1,024 + pairs 196,608 tuple-exact, checks=8
  nc=3/3); corpus30 174/174 PASS; corpus150 447/447 PASS. RUNNING: F01–F05
  regressions (tip); run-corpus600 FULL 14,946 (= O-3 full matrix on
  post-Fix-B/C tree): **PASS 14,946/14,946** (6 configs x 2,491, NC 7/7) —
  O-3 promotion prerequisite satisfied on the merged tip. DONE since: golden hello 4xSHA-256 PASS 4/4 EXACT
  (check-goldens.sh; bin 04e77de0…, ssd 14cf8f9a…, adl 1f39fed7…, rom
  1822e3ac…5242200e85d — length check 4/4); run-random pilot deterministic
  replay IDENTICAL (200 records x 30 stable fields; concepts VALID/VERIFIED/
  IDENTICAL, manifest v2); release-gate BUILD-ONLY PASS. PENDING:
  run-corpus600 --replay-of; release gate FULL; clean-window M3 suite
  (41 legs — legs.conf NF>4 count; --milestone m5-5 selects all; default
  scope m3-1 = 11 legs); 20-item final report. run-qual.sh (pilot) has NO
  F07 manifest integration (4 integrated runners = corpus600/corpus/
  qual-eval/random) — deferral confirmed real, disclosed item 18.
  run-corpus600 manifest-verified replay: IDENTICAL PASS — 14,946 records x
  30 stable fields; concepts VALID / SCOPE VERIFIED (manifest v2) / IDENTICAL.
  F01–F05 tip batteries (main tree): ALL PASS — F01 30/30, F02 28/28, F03
  14/14, F04 17/17, F05 32/32 (full ALL batteries; QA had covered leg
  subsets concurrently). Release gate FULL: PASS (release-check-
  20261226T002750Z — offline gate; doctor + bootstrap + smoke + manifest
   legs). M3 suite clean window (run m3-suite-20261226-010716; 41 legs;
   --milestone m5-5; serial; zero concurrent writers): 24 PASS / 17 PARTIAL /
   0 FAIL — INTEGRITY CLEAN; verdict PARTIAL (recorded, not passes). All qual
   legs PASS inside the suite. PARTIAL classification: m2-files + m5-sideways
   = documented discrepancy treatment (ADR 0003 §Consequences + QA#8 F7 +
   director decision 2026-12-17; fail-safe exact-signature downgrade; raw
   FAIL preserved verbatim; m5-sideways = PROVEN INHERENT DFS SRAM 1.04
   limitation, M5-2c / m5-acceptance-map row 5, failing expectations
   preserved); m2-exitbrk P5-(a) = beebjit 0.9.8 no IRQ/BRK injection (true
   hw); m1-build/m2-core/m2-bindings/m2-rtin/m8-release = recorded UNAVAILABLE
   sections/legs; instant exit-3s (m2-runtime, launcher, m4-examples,
   m5-build/sideways/shadow/demo, pubif) = B-Em-gated, BEEBCC_BEM unset.
   Targeted re-run (m3-suite-20261226-030058; 9 legs; BEEBCC_BEM set; --legs
   override recorded): m4-examples -> PASS (5 UNAVAILABLE sections recorded);
   5 legs converted instant-UNAVAILABLE to real executions (m2-runtime 838 s
   etc.) — all PARTIAL with recorded reasons; pubif P15 reason refined:
   isolated B-Em home /tmp/opencode/bem-home/.config/b-em not provisioned in
   this environment (P13 tube-6502 true hw regardless). INTEGRITY CLEAN both
   runs. Golden hello 4xSHA-256 PASS 4/4 EXACT (check-goldens.sh). Release
   gates: build-only PASS + FULL PASS.
- Phase 5 feasibility: doctor fail=0 unavailable=1 (B-Em cfg guard,
  auto-created on first run; model=3 + vdfsenable=false); ROMs at $BEM/roms
  (os12 2d9fea69…, dfs09 ea8230cf…, basic2 45bd55dc… — sha256 match
  m0-inventory); beebjit + B-Em binaries present; M3 legs 41 total (26
  emulator-based: 18 beebjit + 8 beebjit+B-Em; 1 host-gcc; 14 none).
- v1.0.37 -> 1.0.38 (intermediate — both mirrors; doc-only, no code/test
  change): FINAL ACCEPTANCE REPORT landed (docs/m9-final-acceptance-report.md,
  20 items per directive Part 8; Phase 4 QA CLOSED — all four reservations
  resolved; Phase 5 battery COMPLETE incl. M3 clean window 24/17/0 +
  targeted B-Em re-run + golden 4/4 + both replays IDENTICAL + O-3
  14,946/14,946). M9 promotion AWAITING OWNER ACCEPTANCE of tested candidate
  7059a0c + battery evidence; promotion PR (milestone/m9 -> main, +0.1.0 =
  1.1.0) only on acceptance. Tags remain held; no M10 start.

## 2026-12-26 — PR-E…PR-I: F09–F11 corrective round + residual debt + full qualification (candidate v1.0.43)

- **PR-E (v1.0.39, `dffd6ef`) F09 completeness**: shared fail-closed
  `evidence-validate.py`; `summarize-eval.py` manifest-required;
  quota stops partial-scope PARTIAL. Regression 20/20.
- **PR-F (v1.0.40, `c9ca4bc`) F10 replay provenance**: manifest
  schema 3, per-batch fixture attribution, linker/work/target-manifest
  bindings; v2 labelled LEGACY-V2. Regression 12/12; pilot+replay
  v3 VERIFIED.
- **PR-G (v1.0.41, `29bba11`) F11 exit propagation**: nonzero frame
  comparator exit now FRAME-CMP-FAIL (run-corpus600/run-random);
  systematic audit clean elsewhere. Regression 6/6.
- **PR-H (v1.0.42, `44e8080`) residual debt**: shared batching
  constant 120 (random-1000 seeds 20261226/20261227 PASS 2000/2000);
  N3P promote-only mutant detected 6/6 (F06-39..44); U2b/U2c
  diagnostic+phase pins; 24 distinct arrays cases AR157-AR180
  tail-appended (unique AST 2429, executed 2515, append-only
  verified 0 missing/0 changed; corpus600 15090/15090).
- **PR-I (v1.0.43) full qualification**: `run-corpus600.sh --configs`
  override; 12-config matrix PASS 30,180/30,180 + replay IDENTICAL
  30,180 records; random-1000 PASS 2000/2000 + replay IDENTICAL;
  pilots, sweeps, optlevels, corpus150 all PASS; regression battery
  12 scripts green (F02 28/28 under 1200 s; F01 30/30 under 2400 s —
  both exceed a 600 s budget while passing every leg).
- **Independent QA UNAVAILABLE throughout** (Strata key does not
  reach the subagent runtime; "missing or wrong API key" on every
  dispatch; global config not modified). All QA gates OPEN.
- **M9 acceptance WITHHELD** pending restored independent QA and
  owner acceptance of the tested SHA. No promotion, no tags, no M10.
  Dossier: docs/m9-qualification-dossier.md.

- **Owner decision (2026-12-26, question tool): QA gap handling =
  RESTORE QA, then re-verify (recommended option).** No merges of
  PR-E…PR-I until independent QA actually runs on the candidate.
  Promotion to main remains separately gated on owner acceptance of
  the tested SHA. The Strata-key/global-config fix is owner-side;
  director re-attempts QA after the fix and records the outcome.

- **Independent QA RESTORED + VERIFIED (2026-12-26):** after the
  owner fixed the QA API key, `independent-qa` verified candidate
  `be59ce6` (v1.0.43): 12-config PASS 30,180/30,180, replay
  IDENTICAL, F07/F10/F11 green, D1 identity gap closed by direct
  candidate re-run. Findings D2 (evidence persisted to
  artifacts/qual-corpus600/qa-candidate-*), D3 (header numbers
  fixed), D4 (NC source from first $CONFIGS entry; Os-only PASS
  2515/2515 NC 7/7). QA did not re-run F01/F02/random-1000.
  **M9 acceptance still WITHHELD — owner decision on the tested SHA
  gates merges and promotion.**

- **01c3315 (QA follow-ups D3/D4, v1.0.43)**: run-corpus600 header
  numbers corrected (2515/15,090); NC source derived from first
  $CONFIGS entry (Os-only PASS 2515/2515, NC 7/7). Independent QA
  VERIFIED candidate be59ce6 (12-config 30,180/30,180 + replay
  IDENTICAL; F07/F10/F11 green). Owner then required QA re-runs of
  F01/F02/random-1000: all PASS at 01c3315 (F01 30/30, F02 28/28,
  random-1000 2000/2000 + replay IDENTICAL, D4 re-confirmed).
- **29c1d18 (QA LOW fixes F-QA1/F-QA2, v1.0.43)**: replay-command.txt
  records full argv (scale replay reproducible as-is); summarize-eval
  programs derived from manifest batch_count x configs. Independent
  QA of 29c1d18: both fixes VERIFIED discriminatingly; findings
  D-A (fixes unpinned), D-B (same class in 5 other runners), D-C
  (this record), D-D (persisted 12cfg summary programs=1 — annotate,
  never rewrite evidence). All four addressed in the follow-up commit
  on this branch (D-B pattern extended to run-corpus600/run-corpus/
  run-reducer/run-qual/run-qual-eval; D-A regression
  regression-m9fqa1fqa2-recorded-evidence.sh 5/5).

- **M9 INTEGRATED (2026-12-26):** PR-E…PR-I merged into milestone/m9
  in dependency order (one +0.0.1 per PR, both mirrors), integrated
  tip `6400825` (v1.0.43), tree byte-identical to tested candidate
  `76cde71`; integrated-tree spot checks green (FQA 6/6, F10 12/12).
  Final acceptance dossier: docs/m9-final-acceptance-dossier.md.
  **STOP: no promotion to main, no v1.1.0 preparation, no tags, no
  M10. External independent audit outstanding; promotion requires
  separate owner acceptance of the tested SHA.**

## v1.0.44 — PR-J: evidence integrity and provenance (D-1, D-2, D-5, D-6, D-7)
(2026-12-26, branch work/m9/19-evidence-integrity; base milestone/m9 @
4ef56cb = v1.0.43; bump commit 9462e90 already on branch — NO re-bump
per owner directive)

- **Directive**: M9 final engineering directive (§4 PR-J) — external
  audit findings D-1 (optional target-manifest binding), D-2 (invalid
  frame metadata), D-5 (invalid hex evidence), D-6 (contradictory case
  metadata), D-7 (impossible execution statistics). D-3/D-4 belong to
  PR-K (reporting + final qualification).
- **Original-revision reproductions (preserved, E11)**:
  /tmp/opencode/m9-prj-repro (repro.sh, attempt1/2 logs, B0 + D*.txt):
  at 4ef56cb ALL of D-1/D-2a/D-2b/D-5a/D-5b/D-6/D-7 produced false
  QUAL-EVAL VERDICT: PASS on genuinely runner-generated evidence
  (200-comparison random pilot + 12-cfg 30,180-record corpus600).
  attempt1 harness bug (mutate undefined in first heredoc variant)
  preserved; attempt2 clean.
- **Fix (tests/qual, single-source E06)**:
  - replay-validate.py: record_field_errors wired into validate_stream
    (HEX-ENCODING charset+ABI width, CASE-TYPE-UNKNOWN, ORACLE-EXPECTED
    value re-derivation mod 2^(8w) two's complement, STATS-INVALID/
    STATS-LIMIT, FRAME-LEN on PASS); FRAME-LEN-UNIFORM stream check;
    _v3_load REQUIRES inputs.target_manifest_sha256 (D-1: absent =
    MANIFEST-MALFORMED, never a downgrade path); record-side
    MANIFEST-TARGET-MANIFEST binding UNCONDITIONAL; new
    corpus_binding_errors (CORPUS-IO/SHA/MALFORMED/CASE/FIELD/TYPE/
    VALUE/EXPECTED + FRAME-WIDTH canonical 2+Σ2w — uniformly-wrong
    lengths detected where derivable).
  - evidence-validate.py: weak local frame_len check superseded by the
    structural source; validate_corpus_binding entry point.
  - summarize-eval.py / replay-check-eval.py: optional --corpus (replay:
    requires --manifest); WITHOUT it the semantic/corpus binding is
    explicitly NOT verified — output says so (never silent).
  - gen-run-manifest.py: --target-manifest now REQUIRED (generation-
    side enforcement of D-1).
  - Runners (run-corpus600/run-random/run-corpus/run-qual-eval): pass
    --corpus "$CORPUS" to replay-check-eval + summarize-eval (production
    path gets full binding).
  - Fixture alignment (documented, intent-preserving): F05/F07/F09/F10
    synthetic expected_hex now follow the emitter contract (obs-eval
    emit_hex; int = 16-bit target ⇒ "0002"); previous "30303032"/"02"
    contradicted the ABI table (E07 derivation verified against
    genuine evidence). F07 generator legs pass a dummy --target-manifest
    (original missing-input/batch-union intent preserved); F10 G1 leg
    hardened (E14: requires the attribution diagnostic, not just rc=2).
- **Verification (exact commands in /tmp/opencode/m9-prj-verify/verify.sh)**:
  - All 10 post-fix legs: every original mutation flips to the intended
    rejection (MANIFEST-MALFORMED / MANIFEST-TARGET-MANIFEST /
    HEX-ENCODING ×2 / ORACLE-EXPECTED / STATS-INVALID /
    FRAME-LEN-UNIFORM / FRAME-LEN); genuine evidence PASSes with corpus
    binding VERIFIED (200/200 random100; 30,180/30,180 corpus600).
  - Battery (all rc=0): F02 28/28, F03 14/14, F04 17/17, F05 32/32,
    F06 13/13, F07 46/46, F08 7/7, F09 20/20, F10 12/12, F11 6/6,
    FQA1/FQA2 6/6, coverage-accounting 15/15.
  - New permanent regression regression-m9prj-evidence-integrity.sh:
    24/24 (D-class mutations, legitimate neighbours — signed boundary
    FFFF, FAIL-record garbage, multi-config — E14 challenges,
    coordinated-substitution limitation leg L1, corpus legs S2-S5,
    generator leg G1).
  - F01 sweep-accumulator: PENDING at record time (long suite; result
    appended below when it completes).
- **Adjacent review (§5)**: bounded table + disposition drafted at
  /tmp/opencode/m9-prj-adjacent-draft.md (field classes → authoritative
  sources → enforcement locations; 12 investigated classes; compare-
  eval/exec-validate already derive canonical length from the evaluator
  golden; obs.py schema-1 oracle-fixed-width).
- **Limitations (explicit)**: no --corpus ⇒ semantic binding NOT-RUN
  (output-labelled; L1 pins it); legacy v1/v2 manifests keep labelled
  behaviour; null case_value has no derivable scalar emission (CORPUS-
  VALUE binds it); corpus binding requires the committed corpus file.
- **Owner-file separation**: AGENTS.md / opencode.json / .opencode/
  agents deletions / .opencode/skills / opencode.json.bak /
  repomix-output.md are owner work — NOT in this package's commits.
- **Next**: engineering-qa (Qwen4) independent verification of the
  frozen candidate; then Muse independent-qa per directive §7; merge
  into milestone/m9 only after independent QA clears the exact tip.

### PR-J record append (2026-12-26T22:1x — F01 result + engineering QA)
- **F01 sweep-accumulator (long suite)**: run1 KILLED at ~590 s by an
  explicit director background timeout (healthy at kill: 7 legs PASS;
  log preserved: /tmp/opencode/m9-prj-verify/regression-m9f01-sweep-
  accumulator.log; workspace 20261226T215903Z-264338-f01) — a harness
  error against the directive's ≥3,600 s budget rule, accounted per
  E11. run2 (no explicit timeout): **30/30 PASS, 0 FAIL, rc=0**
  (log regression-m9f01-sweep-accumulator-run2.log; workspace
  20261226T220906Z-293124-f01). Cosmetic: workspace tar warned about
  the owner-deleted .opencode/agents/*.md files (no leg depends on
  them). Battery now COMPLETE at candidate: F01 30/30, F02 28/28,
  F03 14/14, F04 17/17, F05 32/32, F06 13/13, F07 46/46, F08 7/7,
  F09 20/20, F10 12/12, F11 6/6, FQA1/2 6/6, covacct 15/15, m9prj
  24/24.
- **Engineering QA (Qwen4, independent session ses_d4ba19d21ffeNQKF3X
  dRi2hUsv) — VERDICT: PASS** at 538c0b3 (scope: tests/qual evidence
  integrity + battery; same-model peer review, NOT final independent
  approval): identity confirmed (mirrors 1.0.44, owner files untouched,
  no compiler/runtime change); 3 fresh base reproductions (frame_len
  424242 / case_value 8888 / steps -100 — false PASS at 4ef56cb,
  intended rejections at candidate); D-1 null/absent/malformed binding
  + substituted-hex64 variants detected; 10 fresh adversarial cases
  (mod-wrap/two's-complement boundaries, steps==limit edges, corpus
  byte-flip, --corpus-without-manifest refusal, bool-steps FIELD-TYPE
  layer note); genuine 200 + 30,180 evidence PASS with corpus binding
  VERIFIED; mutation reintroduction M1/M2 detected — **0 surviving
  mutants**; FQA1/2 + F09-E1 end-to-end UNAVAILABLE in QA environment
  (pinned toolchain absent — honestly counted, not passed; toolchain-
  present runs above are 6/6 and 20/20). Evidence: /tmp/opencode/
  m9-prj-qa (35 artifacts).
- **Docs-only note**: this append touches docs/progress.md only; the
  engineering tree (tests/qual) is unchanged vs 538c0b3 (verified by
  git diff before freeze).

### PR-J integration (2026-12-26T22:4xZ, milestone/m9)
- Merged work/m9/19-evidence-integrity (tip 20ae839; engineering
  content 538c0b3; frozen reviewed tip 69c21c3) into milestone/m9 @
  a4576ba (merge commit; tree b6b1b1dc identical to work tip).
  Pushed: origin/milestone/m9 4ef56cb..a4576ba; origin/work/
  m9/19-evidence-integrity (new).
- Manual version-governance equivalent (Appendix C; live CI not yet
  demonstrated for this pair): check-version-bump.py
  base 4ef56cb (1.0.43) -> head 20ae839 (1.0.44), source
  work/m9/19-evidence-integrity, dest milestone/m9: PASS (intermediate
  +0.0.1, both mirrors, matching milestone).
- Docs-only follow-ups after the Muse freeze (engineering tree
  proven unchanged vs 538c0b3 for tests/qual: git diff = 0 lines at
  both 69c21c3 and 20ae839): 69c21c3 (F01 + engineering-QA record),
  20ae839 (README status).
- No promotion to main, no v1.1.0 preparation, no tags, no M10.
  Owner acceptance of the tested SHA remains required.

## v1.0.45 — PR-K: final qualification + reporting (D-3, D-4) + §9 battery
(2026-12-26/27, branch work/m9/20-final-qualification; base milestone/m9
@d6806e5 = PR-J integrated; bump 398843f dedicated +0.0.1 both mirrors,
governance checker PASS at 398843f and at tip)

- **D-3 (program counting)**: ONE definition across summarizers —
  programs = batch_count × distinct executed configs (summarize.py
  hardcode `programs = 1` removed; legacy/no-manifest fallback 1
  batch); attempted-configs = manifest-DECLARED count (diverges from
  executed only under quota stop); expressions = distinct executed
  cases; comparisons = total. Historical records never rewritten
  (FQA1/2 recorded-evidence pin re-run as a leg, unchanged).
  Regression regression-m9prk-program-counting.sh 4/4; mutation
  reintroduction (hardcode restored in a disposable copy) FAILS the
  P3 leg — detector load-bearing.
- **D-4 (stale dossier numbers)**: external audit CONFIRMED — under
  the mandated distinct-checks primary-allocation semantics
  (coverage-account.py), conversions 250/250, pointers 200/200, all
  15 category goals met (arrays surplus +24; global distinctness
  2,429 ≥ 2,400; surplus +29). The dossier's 248/250 & 196/200
  conflated EXECUTED RECORDS with DISTINCT CHECKS — superseded in
  docs/m9-final-acceptance-dossier.md item 5 with a dated note;
  historical records elsewhere kept clearly identified. Coverage
  presentation now distinguishes shortfall from surplus (new D5 leg;
  covacct 16/16).
- **Incident (E11, accounted)**: during D-4 mutation testing a mutant
  was written THROUGH A SYMLINK to the tree copy of coverage-account.py
  (harness error), overwriting the fix before commit a9623cb; the new
  D5 leg caught it in the Stage-A battery (D5 FAIL, 15/16); restored
  + fix-forward 78490aa (diff vs a9623cb = exactly the restored S1
  block); covacct re-run 16/16. No evidence was modified; the battery
  log preserves the failure.
- **Owner-config commit (owner decision 2026-12-27, question tool)**:
  the five legacy .opencode/agents/*.md deletions committed as a
  DEDICATED owner-config commit 2197f0e on milestone/m9 (separate from
  PR-J/PR-K engineering), merged into the PR-K branch (2328d45) —
  resolves the release-gate manifest leg (tracked-but-deleted files).
  AGENTS.md/opencode.json modifications + .opencode/skills/ +
  opencode.json.bak + repomix-output.md remain uncommitted owner work.
- **§9 battery at candidate (78490aa engineering content; logs
  /tmp/opencode/m9-prk-battery, /tmp/opencode/m9-prk-stageC)**:
  - Stage A regressions: F01 30/30 (1,596 s), F02 28/28 (737 s),
    F03 14/14, F04 17/17, F05 32/32, F06 13/13, F07 46/46, F08 7/7,
    F09 20/20, F10 12/12, F11 6/6, FQA1/2 6/6, covacct 16/16 (post-
    fix re-run), m9prj 24/24, prk 4/4. audit-family-f02 9/9.
  - Runners: qual 18/18, qual-eval 174/174, corpus150 447/447,
    random pilot 200/200 NC 7/7, sweeps 8 checks nc 3/3, optlevels
    12 configs, reducer PASS, host-divergence 7/7, evaluator
    --self-test PASS + --assert-target PASS, goldens 4/4 exact
    (+64-hex length check 4/4).
  - corpus600 default: PASS 15,090/15,090 (6×2,515; 228 s), corpus
    binding VERIFIED. 12-config promotion matrix: PASS 30,180/30,180
    (442 s), corpus binding VERIFIED; replay (recorded --replay-of
    argv verbatim): IDENTICAL 30,180 × 33 stable fields, binding
    VERIFIED both sides (448 s).
  - random-1000 (established seeds): 20261226 PASS 2,000/2,000 +
    replay IDENTICAL; 20261227 PASS 2,000/2,000 + replay IDENTICAL.
  - M3 suite: milestone-scope selection 13 legs 0 FAIL (4 PARTIAL =
    recorded-unavailable classes); --all 41 legs: 24 PASS / 17 PARTIAL
    / 0 FAIL — EXACT baseline match; integrity CLEAN (drift-delta and
    contamination 0 bytes); fs-safety PASS, alias-preflight PASS,
    pubif PARTIAL (2 unavailable), m2-runtime PARTIAL (unavailable
    legs recorded, no FAILs), launcher PARTIAL (unavailable sections).
    B-Em/ROM-dependent coverage remains recorded-unavailable in this
    environment (established limitation, not a new gap; level-R
    routes never run — py65 CPU evidence only).
  - Release gate: r1 manifest leg FAIL (owner tracked-but-deleted
    files — root-caused); after owner-config commit: build-only PASS
    + FULL PASS; version governance PASS at tip (intermediate
    1.0.44→1.0.45, both mirrors, matching milestone).
  - Baseline expectations RECOMPUTED and confirmed: 2,534 records /
    2,515 executed / 2,429 AST-distinct / 2,441 AST+state / surplus
    86 (57+29) / 15 category goals met / 30,180 matrix comparisons.
- **Limitations (unchanged owner deferrals)**: A1–A10, O-1, physical
  BBC hardware, level-R/B-Em-ROM routes never run (recorded
  UNAVAILABLE/PARTIAL, never passes). No promotion to main, no v1.1.0
  preparation, no tags, no M10. Owner acceptance of the tested SHA
  still required; external independent audit recommended.
- **Next**: engineering-qa (Qwen4) on the frozen PR-K tip, then Muse
  independent-qa final acceptance review, then merge into milestone/m9.

### PR-K post-Muse follow-up (2026-12-27T00:5xZ, docs+cosmetic)
- Muse final QA PASS at 8ea60c4 (zero surviving mutants; READY FOR
  OWNER ACCEPTANCE). Two pre-push nits fixed: README prk case count
  4→6 (hard rule 6); cosmetic duplicate `rem =` line in
  coverage-account.py removed (dead assignment, zero behavioural
  effect — re-verified: covacct 16/16, prk 6/6, m9prj 24/24, FQA1/2
  6/6, goldens 4/4, evaluator self-test PASS; logs
  /tmp/opencode/m9-prk-postreview-*).

### M9 final-boundary verification after server restart (2026-12-29, docs-only)
- Director resumption check on milestone/m9 @ f0d3992 (v1.0.45):
  post-Muse diff 8ea60c4..f0d3992 = docs + one dead-assignment removal
  (cosmetic, verified); main fa05147 (v1.0.18) unchanged; no new tags;
  origin in sync; worktree clean except owner modifications.
- Regression re-runs green on the integrated tree (rc=0 each):
  m9prj 24/24, prk 6/6, covacct 16/16, FQA1/2 6/6,
  tests/ci/test-version-bump.sh 46/46. Durable battery evidence
  (12-config 30,180 + replay IDENTICAL, random-1000 2,000 ×2 +
  replays, M3 integrity CLEAN) confirmed present under artifacts/.
- Incident: /tmp/opencode scratch (repro/verify/QA/battery logs cited
  in dossier items 7/17/19) was wiped by the server restart.
  Ephemeral by design; durable record unaffected. Dossier annotated
  (header SHA + persistence note); engineering tree unchanged by this
  docs-only follow-up.
- M9 acceptance remains WITHHELD pending the OWNER decision on the
  tested SHA (8ea60c4 engineering content; tip f0d3992 + docs note).
  No promotion, no v1.1.0, no tags, no M10.
