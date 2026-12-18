# 0005 — master128 load/exec base &E00 (was &1900)

Date: 2026-12-18 · Status: ACCEPTED + OWNER-HARDWARE-VERIFIED
(2026-12-18, real Master 128 — F1-F3 gold standard). Owner: a program
loading at &E00 works correctly; the only caveat is that any BASIC
program loaded at the time is overwritten — EXPECTED (the payload
deliberately takes the BASIC heap at PAGE=&E00; native *RUN does not
need the BASIC dynamic area). · Directive: owner,
2026-12-18 ("future task should be to change Master 128 builds to load
and execute from E00 not 1900").

## Decision

master128 flat-profile payloads load and execute at **&E00**; model-b
stays **&1900** (owner: "unlike the BBC B" — the two floors differ).

Capacities (PLAN §6 ceilings): MODE 7 = &7C00 - &E00 = **28,160 B**;
MODE 2 = &3000 - &E00 = **8,704 B** (+2,816 B vs the &1900 convention).

## Context

Owner hardware fact (docs/hardware/owner-hardware-facts.md §3): the
Master relocates the disc workspace, so programs CAN load/run from &E00
(unlike the BBC B); BASIC PAGE starts at &E00 there. The payload
deliberately takes the BASIC heap: *RUN loads via the filing system and
JSRs to exec; the BASIC dynamic area is not needed during payload
execution. MOS workspace (&00-&FF), vectors and the hardware stack
(&0100-&01FF) are below the base — unaffected (zero page + stack
verified untouched; MOS health post-return verified: next command
completes).

## Mechanism

Base is manifest-governed end-to-end: the driver passes
`-Wl,--defsym=__bbc_load_base=<manifest load.base>` on every link;
`targets/platform/bbc/link.ld` MEMORY regions consume it
(`PROVIDE(__bbc_load_base = 0x1900)` default = model-b convention for
direct clang use). No literal base remains in the link path. Mechanism
A/B-proven (no-defsym -> &1900; defsym=e00 -> &e00).
`memory.excl.low` = 0x0000-0xDFF (ends exactly below the base; new
consistency check in check-manifest-master128.sh).

## Consequences

- +2,816 B MODE 7 headroom vs &1900 (25,344 -> 28,160).
- PLAN §6 capacity table amended with a master128 exception note
  (table stays correct for model-b).
- M5 master128 evidence is historical (&1900) — valid as history, not
  re-measured; M6 bench is mostly model-b (div-hw model-b) —
  unaffected. No re-measurement required for M6 close.
- Runners derive master128 load addresses from the manifest (no
  hard-coded &1900); run-m5-4 golden-sha fixture intentionally left at
  &1900 (synthetic fixture data — changing it breaks GOLD_ADL).
- Owner real-hardware re-verification: DONE (2026-12-18, real Master
  128) — a program loading at &E00 works correctly; any BASIC program
  loaded at the time is overwritten (expected: payload takes the BASIC
  heap at PAGE=&E00). The change is hardware-qualified.
- Full-suite re-run post-commit (D6 cadence) — the change touches
  m5-1/2/3/5 + m6-adfs-printf runners.

## Rejected alternatives

- Keeping &1900: owner directive explicit.
- Per-target link.ld copies: platform sharing breaks (D1 flat profile
  reuses the model-b platform).
- Driver-side image relocation: link-time geometry is the contract.

## Evidence

- Implementer report: /tmp/opencode/beebcc-check/m6-e00-report.txt
  (verification: manifest checks rc=0, straddle rc=0, T1/PCT two-stage
  @ &E00 rc=0, model-b control unchanged, overflow REJECTED intact).
- Director spot-verify (2026-12-18): m5/m1 manifest checks rc=0,
  straddle-roundtrip rc=0, owner t1.c printf @ &E00 two-stage = digits
  0-9 + MOS healthy post-return (bytes 30 0a 0d ... 39 0a 0d).
- m5-2 runner rc=1 = RECORDED inherent W3/X2 signature (base-
  independent, A/B-proven; exit-1 by design, suite treatment PARTIAL).