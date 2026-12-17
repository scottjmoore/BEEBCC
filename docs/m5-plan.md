# M5 PLAN — Master 128 (shadow screen + sideways data + ADFS output)

STATUS: FINALIZED 2026-12-17 (owner directive: "Complete M5 now with all
the information discussed and the faster testing, make no mistakes").
Contract sources: PLAN.md §2 target table + §2 prose (65C12 explicit
supported instruction list; "check what the selected backend CPU
actually emits"), §3:61 invocation form, §8:199 acceptance, M5
implementation notes 1-6, docs/m4-plan.md deferrals (M4-1 Q3 linker
geometry, -mtarget=master128 rejection flip), owner directives 2026-12-17
(D10 ADFS: at-least-L format; Greaseweazle + Gotek physical compatibility).
Design inputs verified: references/Master_Reference_Manual.txt = Watford
*Advanced* Reference Manual (1988, ISBN 0 948663 05 7, sha 4cdc5e0b...
per m0-inventory; naming caveat recorded); beebjit roms/mos3.20/ complete
Master set (adfs.rom = Advanced DFS 1.50, strings-identified); B-Em tree
has roms/os/mos320.rom (researcher run-4 sha 8336c2e3...); repo roms/
empty by design (user-supplied discipline); b-em discs collection holds
5x ARMEvaluationSystem .adl @ 655,360 B (= L format) + MasterWelcome.adl
+ Blank-ADFS.adl (read-only test material).

## Decisions (RESOLVED — dispatch authority)

- **D1 target manifest + targets/master128/ — RESOLVED.** Machine: Master
  128. CPU: 65C12, NMOS SUBSET FIRST (explicit supported-instruction list
  in the manifest; M5-1 recon: what the llvm-mos backend actually emits
  for the Master CPU selection; exclude undocumented + CMOS-only
  instructions, §2 prose). MOS: 3.20 (beebjit roms/mos3.20/mos.rom; B-Em
  roms/os/mos320.rom — hashes recorded in M5-1 evidence). Filing systems:
  ADFS default (D10), DFS selectable. Tube: disabled. Memory map: 32 KiB
  main; LYNNE 20 KiB (shadow); HAZEL 8 KiB + ANDY 4 KiB = 12 KiB private
  (EXCLUDED from the application allocator); sideways RAM 64 KiB (banks
  discovered at runtime via OSBYTE &44/&45 — never assume all four
  disposable). Load/exec: flat Model-B-compatible profile (&1900 base —
  M5-1 validates against MOS 3.20); zero page: model-b ownership contract
  (&70-&8f rc regions) VALIDATED on MOS 3.20 in M5-1 (MOS 3.x differences
  flagged where stated, NAUG precedent). Entry: MOS boot (ADFS !Boot /
  DFS *BASIC — D10b). Modes: VDU 0-7 (same VDU family); demo form MODE 2
  (§3:61). Manifest fields per §2 (machine, legal CPU instructions, MOS,
  filing system, ROM ids, tube state, entry, display, load/exec addresses,
  zero-page ownership, stack budgets, memory exclusions).
- **D2 CLI — RESOLVED.** -mtarget=master128 SUPPORTED (flip the M4-1 leg-C
  rejection: "planned for M5" -> real); -mshadow flag (shadow-screen API
  selection); -mmode=0..7 validation inherited; CPU derived from target
  (no escape hatch — S2:39 discipline); packaging default for master128 =
  ADFS disc output, DFS selectable (canonical spelling decided in M5-4
  under D2 discipline — proposal: -mfs=adfs|dfs with target-driven
  default; implementer confirms no collision with M4 reserved flags).
- **D3 memory-report master128 rows — RESOLVED.** Mode ceilings identical
  to model-b (same VDU) — rows added to tools/memory-report.py capacity
  table; sideways/LYNNE accounting = DECLARED budgets only (no fabricated
  measurements — D3 discipline); schema v1 additive (M6 consumer recorded).
- **D4 sideways RAM API (lib/) — RESOLVED.** Discovery: OSBYTE &44 (bank
  presence) + &45 (allocation modes) — respect the existing owner's
  allocation; test missing/occupied/non-contiguous banks (notes 3).
  Mapping: OSWORD &42 control blocks + lengths + boundary behaviour
  established EXPERIMENTALLY against the selected MOS + dedicated test
  banks BEFORE exposing the API (notes 4). API: checked read/write/copy
  with explicit lengths + error returns; physical bank IDs kept separate
  from logical pseudo-addresses; *SRDATA pseudo vs *SRROM absolute
  distinguished (notes 4-5). Boundary tests: zero length, final byte,
  crossing a 16 KiB boundary, rejected overflow, restoration after errors.
- **D5 shadow screen (lib/) — RESOLVED.** LYNNE over &3000-&7FFF with
  distinct main/shadow patterns; CRTC-display vs CPU/MOS-VDU-access
  separation proven independently (notes 2 + §8:199); switching routine,
  its callees, active stack, data and interrupt dependencies accessible
  throughout the transition (notes 2 constraint). Controls: existing
  shadow-screen + sprite fixtures where available; small independent
  assembly reference per mapping operation (notes 6).
- **D6 demo (M5 acceptance) — RESOLVED.** >32 KiB combined assets via an
  explicitly provisioned fixture; read each block back + checksum compare;
  verify keyboard, screen and disk operations afterwards (notes 6);
  MODE 2 form (§3:61); dual-emulator convention (beebjit + B-Em);
  streamcheck marker convention; ADFS !Boot boot route (D10b).
- **D7 suite v4 integration — RESOLVED.** m5-N scope vocabulary extends
  the suffix-generic whitelist (m5-1..m5-5); legs wired with --jobs
  parallel from day one (B-Em HOME provisioning gate BEFORE B-Em parallel
  legs — speedup handoff 6b; m2-runtime/launcher gate before any
  full-suite parallel close); -fast adoption per the guest-observable
  gate (director decision 2026-12-17, legs.conf note). Legs: m5-build,
  m5-sideways, m5-shadow, m5-adfs, m5-demo (scope tags per step).
- **D8 65C12 qualification — RESOLVED.** NMOS subset first: flat
  Model-B-compatible code on the Master; 65C12 instructions qualified
  INDIVIDUALLY (short-branch range, NMOS fallback tests — notes 1);
  CMOS output qualified SEPARATELY (§2 table); MOS 3.50 = separate test
  row, NOT in the M5 first configuration.
- **D9 exitbrk leg (backlog (b)) — RESOLVED: DEFERRED TO M6, reason
  recorded.** Feasibility is measured (docs/hardware/b-em-injection-
  feasibility.md — B-Em BRK+IRQ injection end-to-end); leg BUILDING
  (3-run confirmation + tests/m2 runner extension + QA audit) is a
  test-infrastructure package. M5 scope discipline ("make no mistakes":
  target + sideways + shadow + ADFS + demo + suite is the full milestone)
  — the deferral is honest, recorded, and M6-scheduled, not a silent skip.
- **D10 ADFS disc output — RESOLVED (owner directive 2026-12-17).**
  Builder: NEW tools/mkadfs.py, PHYSICAL-FIRST pipeline: logical layout
  (files, catalogue, !Boot) -> physical sector representation per the
  ARM track-layout table (WD1770, MFM double-density, SIXTEEN 256-byte
  sectors per track, first sector of every track OFFSET BY 7, skew 9 on
  the real Master 128, GAP/IDAM/DAM/CRC positions per ARM ~:6200-6240
  [GAP1 4E×60 post-index, IDAM FE+trk+hd+sec+size(01)+CRC, GAP2 4E×22,
  DAM FB+data+CRC, GAP3 4E×43, GAP4 4E-to-index; "F7" cells = CRC
  placeholders, no F7 byte — beebjit/gw confirm]). DECODED LOGICAL
  LAYOUT (builder spec; NAUTH 16.3.4 + Yellow Pig + empirical decode of
  MasterWelcome.adl; checksum verified against both real discs): FS map
  sectors 0-1 (82×3-byte LE start/size; &FE = 3×block count; stale
  remnants tolerated; total sectors @&FC-&FE; checksum = carry-sum of
  bytes 0..254 → &FF); root directory sectors 2-6 (cycle BCD @0, "Hugo"
  @1-4, 47×26-byte entries @5, name @&4CC, parent @&4D6 (root=2), title
  @&4D9, cycle @&4FA, "Hugo" @&4FB, 0 @&4FF). Entry = name+attr 10 B
  (attributes = top bits of first 5 name bytes: R/W/L/dir/E) + load 4 B
  + exec 4 B + len 4 B + start 3 B + cycle 1 B. .adl container = logical,
  TRACK-MAJOR SIDES ALTERNATING (track t side s at (t·2+s)·4096, logical
  sectors 0-15), L = 655,360 B (beebjit disc_adl.c + Yellow Pig + gw
  img.py — three sources agree).
  -> outputs: (a) **.adl PRIMARY** (L format: 655,360 B = 80 tracks x 2
  sides x 16 x 256 — the COMMON container: beebjit reads .adl natively
  (disc_adl.c 16x80x256) AND HXC/Gotek firmware reads/writes Acorn *.ADL
  natively — web-verified 2026-12-17); (b) **gw acorn.adfs.640** raw
  sector image for Greaseweazle physical writing — MEASURED locally
  (gw 1.22 installed): 80×2×16×256, ibm.mfm, gap3=57, rate=250,
  DEFAULT interleave=1 (no interleave param); ARM offset 7 / Master-128
  skew 9 → parameterize interleave + companion diskdefs; IMG layout =
  cylinder-major/head-minor = BYTE-IDENTICAL to .adl; write syntax
  `gw write --format= --diskdefs=` (gw 1.22 has NO --rate — #601's
  --rate=250 was a commenter suggestion; #601 itself = Watford DFS
  misidentified as ADFS, correction to earlier recon); (c) **B-Em reads
  .adl NATIVELY** (sdf-geo.c:421 → adfs_l 80×16×256) → NO conversion
  needed; .adl is the UNIVERSAL container (beebjit + B-Em + HXC/Gotek).
  (The earlier "11-sector/112,640 B .ssd" was a BRIEF ERROR — found
  nowhere in B-Em source; test.ssd = 204,800 = 80×10×256 DFS.) Sizes:
  AT LEAST L (640K, most popular); S (160K/40-track) + M
  (320K/80-track SS) = stretch. *FORMAT semantics per ARM ~:8260 (S/M/L
  = 40-track / 80-track SS / 80-track DS). CLI: master128 packaging
  defaults to ADFS (D2). Boot RESOLVED (M5-4a recon): ADFS !Boot
  root-directory mechanism — ARM :7932 "Software should always have an
  auto-boot file which sets the language and screen mode… (The machine
  may NOT be in Mode 7 or in BASIC at disk Boot-up)"; empirical
  MasterWelcome !Boot = sector 7, load 0, exec 0xFFFFFFFF, attr RL;
  boot option 0-3 (Yellow Pig). ADFS ROM RESOLVED: beebjit
  roms/mos3.20/adfs.rom (1.50) present; B-Em mos320.rom/mos320p.rom
  both contain "Advanced DFS 1.50" = parity ✓ (user-supplied
  discipline). PHYSICAL-DISC VERIFICATION — OWNER
  DIRECTIVE 2026-12-17 (SUPERSEDES the recorded boundary): **M5 MUST NOT
  CLOSE until the owner has tested a compiler-produced ADFS disc image
  on a real Master 128 machine.** Consequences: (a) builder outputs
  owner-testable artifacts — gw acorn.adfs.640 (Greaseweazle physical
  write) + .adl (HXC/Gotek native read/write); (b) a hardware-test
  README (what to write where; expected on-screen result) is a
  close-gate artifact; (c) the ONE-COMMAND pipeline (beebcc
  -mtarget=master128 ... -o demo.ssd -> owner-testable image) is M5-4b/
  M5-5 integration scope; (d) the M5 close record requires the owner's
  hardware-test result recorded (QA#11 + owner gate). Test material:
  b-em discs ARMEvaluationSystem .adl x5 (655,360 B) + MasterWelcome.adl
  (read-only).

## Recon delegation (scoped into the briefs, owner trees)

- M5-1: llvm-mos backend emission for the Master CPU selection; MOS 3.20
  zero-page + &1900 profile validation; B-Em model_10 (-m10; Master 128 per provisioned b-em.cfg + model.c —
  M5-1 recon correction 2026-12-17) config + ROM need.
- M5-2/3: OSBYTE &44/&45 + OSWORD &42 behaviour on MOS 3.20 (ARM +
  experimental mapping); LYNNE bank behaviour in both emulators.
- M5-4: B-Em ADFS .ssd exact geometry (disc.c/sdf-geo.c); gw acorn.adfs
  format family + write syntax + rate options; ARM boot-section wording;
  B-Em Master ADFS ROM availability.
- All recon: measured evidence into /tmp dev dirs + findings notes;
  docs/hardware/ updates are the researcher's tree (director relays).

## Milestone table

| Step | Deliverable | Trees | Acceptance |
|---|---|---|---|
| M5-1 | manifest + CPU subset + CLI + report rows (D1/D2/D3/D8) | targets/master128/, driver/, tools/memory-report.py, tests/m5/run-m5-1.sh | NMOS-subset flat code builds + runs on BOTH emulators; check-manifest PASS; CLI accepts master128 + -mshadow; report rows additive |
| M5-2 | sideways mapping + API (D4) | lib/, tests/m5/ (run-m5-2.sh) | mapping established experimentally; discovery respects allocation; boundary tests pass |
| M5-3 | shadow screen (D5) | lib/, tests/m5/ (run-m5-3.sh) | LYNNE/CRTC separation verified independently; switching constraint holds; MOS calls restored |
| M5-4 | ADFS output (D10) | tools/mkadfs.py, driver/ packaging, tests/m5/adfs/ + run-m5-4.sh | L-format .adl read-back beebjit+B-Em; gw/HXC conformance; !Boot demo boots |
| M5-5 | demo + suite v4 (D6/D7) | examples/, tests/m3/legs.conf | >32 KiB demo dual-emulator + checksums; 5 legs green with --jobs |
| QA#11 | M5 close audit | read-only | symmetric to QA#10 (§11.6) |

M5 close record: acceptance map + progress.md; no freeze ADR (M5 is not
an ABI gate — ABI frozen per ADR 0004; ABI-affecting discoveries route to
deferral + ADR process). Faster-testing mandate (owner): M5 legs run with
--jobs parallel + the adopted -fast trio from day one (D7).