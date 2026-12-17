# B-Em IRQ/BRK Injection Feasibility — Deliverable 2

Date: 2026-12-17 (UTC). Author: researcher subagent (execution-only run 3).
Scope: can B-Em's debugger surface provide the IRQ/BRK injection control that
beebjit 0.9.8 lacks, for the exitbrk P5 leg (backlog item b)?
Evidence tag legend: **[M]** measured on a running configuration or read from a
file's bytes at a pinned revision · **[D]** documented claim (source comment,
external doc, or inference from pinned source) · **[H]** hypothesis / pending.
PLAN §9: timeout/crash/missing output = FAILED; skipped ≠ pass; unavailable ≠ pass.

## 1. Test configuration (all runs identical unless stated)

| Item | Value | Tag |
|---|---|---|
| Emulator | B-Em clone @ `/home/scottmoore/Workspace/github/stardot/b-em`, rev `fb059ce` (read-only), binary sha256 `591310886c7c4cb20f61fdbf51608947732a3fc812caaab6f90709a6eb022bb3` | [M] |
| Model | `-m3` (BBC B, 8271 FDC), cfg `[model_03]` | [M] |
| OS ROM | `roms/os/os12.rom` → **MOS 1.20** (16 K), sha256 `2d9fea69017864f6962704481829f95fee08446c8c3a13826d5d4e44000ac9de` | [M] |
| Other ROMs | rom15=basic2, rom14=vdfs (loaded; `vdfsenable=false`), rom13=dfs09 | [M] |
| Fallback ROM | `roms/os/mos320.rom` (MOS 3.20), sha256 `8336c2e3cb5c8495cd30c1889dd5161da02d28b92dbab9dd518a6d07db159fcb` — present, NOT yet used | [M] |
| Fixtures | `injtest.ssd` (BRK, v1 — correct layout for B-Em), `injirq.ssd` (IRQ). `injtest2` is a WRONG mid-flight fix and must never be used. | [M] |
| Hygiene | isolated HOME `/tmp/opencode/bem-home`; fresh CMOS per run; DISPLAY=:1; `timeout 60` only (no pkill); cfg guard pre+post | [M] |
| Driving | non-interactive: stdin = `exec <cmds file>`; `-paste '*RUN INJTEST|-'` / `'*RUN INJIRQ|-'` | [M] |

**Firmware identification** [M]: taken from the running cfg `[model_03]`
(`os=os12`), not guessed. Cross-validation: the measured boot entry &D9CD
(observed at `-debug` entry) equals the os12.rom reset vector read from file
bytes (see §2). MOS 3.20 claims require their own run (mos320.rom fallback).

## 2. MOS 1.20 vector / dispatch decode (NEW this run — file-byte measurement)

Read directly from `os12.rom` bytes (B-Em maps the OS ROM at `os - 0xC000`,
6502.c `m6502_reset`; ROM tail last 8 bytes `08 02 00 0d cd d9 1c dc`):

| Vector | Addr | Target | Tag |
|---|---|---|---|
| NMI | &FFFA/&FFFB | &E508 | [M] |
| Reset | &FFFC/&FFFD | &D9CD — matches measured boot entry &D9CD (cross-validates the mapping) | [M] |
| IRQ | &FFFE/&FFFF | &DC1C | [M] |
| BRK | &FFFF | &DC1C (SAME entry as IRQ) | [M] |

**&DC1C is a shared BRK/IRQ entry.** Decoded instruction sequence [M]:

```
DC1C: 85 FC   STA $FC        ; save A
DC1E: 68      PLA            ; pull byte (top of stack)
DC1F: 48      PHA            ; re-push (stack unchanged)
DC20: 29 10   AND #$10       ; discriminator: bit 4 of pulled byte
DC22: D0 03   BNE +3  -> DC27
DC24: 6C 04 02 JMP ($0204)   ; IRQV path (bit 4 clear)
DC27: 8A      TXA            ; --- bit-4-set path ---
DC28: 48      PHA
DC29: BA      TSX
DC2A: BD 03 01 LDA $0103,X
DC2C: D8      CLD
DC2D: 38      SEC
DC2E: E9 01   SBC #$01
DC30: 85 FD   STA $FD
DC32: BD 04 01 LDA $0104,X
DC34: E9 00   SBC #0
DC36: 85 FE   STA $FE
DC38: A5 F4   LDA $F4
DC3A: 8D 4A 02 STA $024A
DC3D: 86 F0   STX $F0
DC3F: A2 06   LDX #$06
DC41: 20 68 F1 JSR $F168
DC44: AE 8C 02 LDX $028C
DC47: 20 16 DC JSR $DC16
DC4A: 68      PLA
DC4B: AA      TAX
DC4C: A5 FC   LDA $FC
DC4E: 58      CLI
DC4F: 6C 02 02 JMP ($0202)   ; BRKV path
```

**Interpretation** [M, source+measurement — RESOLVED this run]: MOS 1.20
discriminates BRK vs IRQ in the shared &DC1C entry by bit 4 (the **B flag**) of
the FLAGS byte it PLA's from the stack top (PLA pulls the pushed flags, NOT the
return address). B-Em pushes BRK with `pack_flags(0x30)` → B=1 (6502.c:1320) and
IRQ with `pack_flags(0x20)` → B=0 (6502.c:4022). Therefore:
  - BRK → B=1 → `BNE` taken → &DC27 stack/event fixup → `CLI; JMP ($0202)` (BRKV).
  - IRQ → B=0 → fall through → `JMP ($0204)` (IRQV).
Measured confirmation: P1 (BRK) dispatched via BRKV &0202→&0300; P2 (IRQ)
dispatched via IRQV &0204→&0400. B-Em matches real hardware — NO divergence.
This resolves the P2 v1 "IRQ taken but handler not reached" anomaly: delivery
worked; the handler was mis-encoded (`E6` zero-page INC instead of `EE` absolute),
so it self-BRK'd at &0404 before re-arming. (Corrects the earlier draft reading
that the discriminator tested the return address's low byte.)

**Fallback basis** [M]: mos320.rom IRQ/BRK vector = &E59E (ROM tail read);
MOS 3.20 dispatch would need its own isolation run if fallback (b) is used.

## 3. B-Em BRK/IRQ semantics at pinned rev fb059ce (source-verified)

- **BRK push semantics — CORRECTION (retracts the earlier PC+1 claim)** [M,
  source]: 6502.c:1314–1324 — the BRK **debug trap fires BEFORE BRK semantics**
  (`debug_trap` precedes `pc++`/push). `fetch_opcode` (6502.c:357–359) reads the
  opcode and does `pc++` (pc=BRKaddr+1); case 0x00 then does `pc++` (pc=BRKaddr+2)
  and pushes pc. **B-Em pushes PC+2 — identical to the real 6502.** Measured: at
  the trap PC=BRKaddr+1 (&191B); push target &191C. There is NO PC+1/PC+2
  divergence; the v1 fixture layout (BRK at &191A) stands and the `injtest2`
  "fix" discussion is moot. Flags pushed 0x30 (B=1), vector &FFFE/&FFFF, `p.i=1`.
- **Reset** [M, source]: pc from &FFFC/&FFFD (6502.c ~:1037) — matches the
  measured &D9CD debug entry.
- **IRQ (takeint)** [M, source]: pushes return address + `pack_flags(0x20)`
  (B=0; 6502.c:4020–4022) — 3 pushes measured (S F8→F5 in P2 v1), vector
  &FFFE/&FFFF, `p.i=1`; RTI restores I=0. Distinct from BRK only by the B flag
  (BRK pushes 0x30 → B=1), which is what MOS 1.20 &DC1C tests (§2).
- **NMI**: vector &FFFA/&FFFB; **not injectable via the debugger** — NMI is
  FDC-only in B-Em (i8271.c:49) [D]. NOT needed for P5; recorded as a surface
  limit.
- **No injection command exists**: debugger dispatch cases are
  `# b q c d e h ? m n p r s t v w`, default "Bad command" [M]. `irq`, `brk`,
  `inject` → "Bad command" (measured, P0). Injection is achieved indirectly:
  `rset PC` + `writem` to sysvia/vectors, then `c`/`s`.
- **rset** [M, source]: reg_names `{"A","X","Y","S","P","PC"}`; `rset PC <addr>`
  works (prefix-parse verified in P1 v1).

## 4. Hazards (all measured; must be recorded in the P5 contract)

1. **nmi-misparse** [M]: `nmi` is silently misparsed as the `n` command
   (step-to-next; dispatch case 'n' does no name check). An exec file expecting
   rejection gets a step instead. Exec files must not use commands starting with
   'n' expecting rejection.
2. **q-falls-through-to-c** [M]: `q` = `main_setquit()` falls through to `c`;
   quitting is only checked in the SDL event loop (main.c:627). A trap storm can
   outlive `q`. End exec files deterministically (bclear before q).
3. **EOF-continue trap storms** [M, observed in P2 v1]: when the exec file runs
   out, the debugger prints "Treating EOF on console as 'continue'" and resumes;
   combined with hazard 2 this produced a BRK-trap storm until the timeout.
4. **cfg rewrite caveat** [M]: B-Em rewrites `b-em.cfg` on exit — the file
   sha256 changes between pre/post guards while the `model`/`vdfsenable` VALUES
   are preserved. Guards must compare values, not the file hash.
5. **IRQ injection overrides the MOS 100 Hz scan timer** (T1 reprogramming)
   [M]: post-boot sysvia under MOS 1.20 is IER=0x73 (T1 IRQ enabled by MOS),
   T1 latch 0x270E (~10 ms, 100 Hz scan), ACR=0x60, IFR=0x00. Reprogramming T1
   is scratch/emulator-harness use only; never in a product run.

## 5. Capability requirements — exitbrk P5 leg contract

| # | Requirement | Status (pre-v3) | Tag |
|---|---|---|---|
| (a) | break-at-address | WORKING (P0/P1/P2): `break`/`bclear`/`c`/`s` | [M] |
| (b) | inject IRQ | **FEASIBLE — MEASURED end-to-end** (P2 v3b: timer IRQ → &DC1C → IRQV &0204 → handler; counter &0500=0x0005, re-arm + RTI work, clean exit). Generation via VIA timer; no direct inject cmd. v1 "unresolved" was a handler-encoding bug (E6 vs EE) | [M] |
| (b) | inject BRK | **FEASIBLE — MEASURED end-to-end** (P1 v3b: `rset PC` to a 0x00 byte + `c`; BRK executes → &DC1C → BRKV &0202 → handler; counter &0310=01, deterministic resume, clean exit). Caveats: stale trap addr after rset; handler encoding must be EE not E6 | [M] |
| (b) | inject NMI | NOT injectable via debugger (FDC-only, i8271.c:49) [D]; not needed for P5 | [D] |
| (c) | deterministic resume | **FEASIBLE** — `c`/breakpoint re-hit [M]; BRK resume is **PC+2** (matches real 6502; PC+1 claim RETRACTED). `trace` suppressed during `s`/`c N` stepping (tooling caveat) | [M] |
| (d) | non-interactive driving | exec-file via stdin + `q` exit WORKS [M], with hazards 1–3 above | [M] |

## 6. Verdict

**FEASIBLE** (BRK and IRQ injection on B-Em), per PLAN §9 — both legs
MEASURED end-to-end on a running configuration, not inferred:

- **(a) break-at-address** — working (P0/P1/P2): `break`/`bclear`/`c`/`s`. [M]
- **(b) inject BRK** — FEASIBLE (P1 v3b): `rset PC` to a 0x00 byte + `c` → BRK
  executes → &DC1C → BRKV(&0202) → handler ran (counter &0310=01) → RTI →
  deterministic resume, clean exit. Caveats: stale trap address after `rset`;
  handler must be encoded `EE` (abs INC), not `E6` (zp INC). [M]
- **(b) inject IRQ** — FEASIBLE (P2 v3b): reprogram sysvia T1/IER → timer fires →
  IFR bit → IRQ taken → &DC1C → IRQV(&0204) → handler (counter &0500=0x0005,
  five deliveries) → re-arm + RTI work, clean exit. No direct inject command;
  generation is via the VIA timer; overrides the MOS 100 Hz scan timer
  (harness-only). [M]
- **(b) inject NMI** — NOT injectable via the debugger (FDC-only, i8271.c:49)
  [D]; not needed for P5.
- **(c) deterministic resume** — FEASIBLE; BRK resume is PC+2 (matches real 6502;
  PC+1 claim RETRACTED). `trace` suppressed during stepping. [M]
- **(d) non-interactive driving** — FEASIBLE (exec-file via stdin + `q`), with
  hazards: nmi-misparse, q-falls-through-to-c, EOF-continue trap storms. [M]

The v1/v3 "anomalies" (counter=00, handler-not-reached, IRQ not delivered) were
FIXTURE-ENCODING bugs (`E6` vs `EE`), not injection limitations; corrected probes
v3b confirm both legs. MOS 1.20 &DC1C BRK/IRQ discrimination is by the B flag
(BRK B=1 → BRKV; IRQ B=0 → IRQV), matching real hardware. **No leg wiring done —
backlog (b) disposition is the director's call.**

## 7. Evidence pointers

- Deliverable 1 (full probe log): `emu-injection-report.txt` (same directory).
- v1 captures: `v1-evidence/` (p0/p1-run1/p1-run2/p2 outs + meta + cfg-guard).
- v3 artifacts: `cmds-p1v3.txt`, `cmds-p2v3.txt`, `p1v3-run1.out`,
  `p1v3-run2.out`, `p2v3.out`, `p2v3.trace` (same directory).
- v3b probes (additional, decisive): `cmds-p1v3b.txt`/`p1v3b.out`/`p1v3b.meta.txt`
  (BRK leg: counter &0310=01, resume to &1928) and `cmds-p2v3b.txt`/`p2v3b.out`/
  `p2v3b.meta.txt` (IRQ leg: counter &0500=0x0005). cfg-guard-v3.txt (pre+post).
- Fallback (a): overwrite &FFFE/&FFFF direct-to-handler — LESS FAITHFUL
  (bypasses MOS dispatch); record as such if used.
- Fallback (b): mos320.rom isolation run (MOS 3.20) — only if (a) fails.
