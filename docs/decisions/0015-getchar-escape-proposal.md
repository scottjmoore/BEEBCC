# 0015 — getchar()/Escape handling: design PROPOSAL (no contract change)

Status: **ACCEPTED — owner confirmed option (b) 2026-12-20** ("accept
(b)"): keep getchar()/Escape behaviour + explicit caveat (landed in
targets/platform/bbc/getchar.c header + this record's Resolution
section). [TBD-T] resolution: docs/hardware/tbd-t-verdict.md. No code
behaviour changed (docs-only); any future behaviour change = new ADR.

## The review's concern (verified against repo evidence first)

Review: `__getchar()` calls `osrdch()` and discards the Carry flag, so
Escape feeds `0x1B` into getchar()/fgets() as ordinary input and leaves
"the MOS Escape condition (OSBYTE &7E)" unacknowledged.

Repo evidence (docs/hardware/mos-bindings.md §3.3, NAUG-cited):

- The Escape-condition flag is **&FF bit 7** [NAUG §6.6.1:4754];
  **OSBYTE &7D/125 SETS** it, **&7C/124 CLEARS** it [NAUG §10.1-10.4].
  The review's "&7E" is not a documented mechanism in the repo evidence
  — the premise is imprecise.
- What OSRDCH does when Escape is pressed is **UNDOCUMENTED** — the repo
  already records it `[TBD-T]` (V5) with a designed test (read &DC escape
  char first; vary &C8 protection states). The measured D2 verdict
  ("ESC passes through as data") is the **RS423 input path**, not the
  keyboard ESC key.
- Documented Escape semantics exist elsewhere: OSWORD &00 returns
  RETURN (C=0) / ESCAPE (C=1); OSBYTE &81 returns Y=&1B, C=1.

## Current design (documented, frozen)

targets/platform/bbc/getchar.c + ABI.md §6 + decision 0004:

- **No-EOF contract**: `__getchar()` returns 0..255, never -1 (0x00 → 0).
  fgets has NO EOF branch (a -1 would be stored 0xFF and loop forever).
- **PLAIN form deliberate**: a C=1 sentinel "would collide with a
  legitimate 8-bit character"; blocking input "offers no error regime to
  report". Measured: every valid RS423 read returned C=0 (D1/D2) —
  carry is not an escape signal on the measured path.

## Options

**(a) osrdch_ex carry check + escape acknowledge — REJECTED for now.**
Collides with the frozen no-EOF contract (no safe status value exists —
every 8-bit value is legitimate data); the measured C=0 verdict negates
carry-as-escape; and OSRDCH's escape behaviour is undocumented — building
on an undocumented mechanism violates §14 discipline.

**(b) Keep behaviour + explicit Escape caveat (RECOMMENDED now).**
Add a caveat to mos.h (osrdch row), README (console input), and
troubleshooting.md: Escape-key behaviour under OSRDCH is undocumented
(TBD-T V5); 0x1B may arrive as data on RS423 (measured D2); the escape
flag (&FF bit 7, set/clear via &7D/&7C) is NOT managed by __getchar.
Cheap, honest, no contract change.

**(c) Opt-in escape API (later, evidence-gated).** A NEW binding that
does not touch stdio — e.g. `__bbc_escape_pending()` reading the &FF
bit-7 flag, or an osrdch_ex-based variant — for callers that need escape
semantics. Only warranted after the [TBD-T] test shows what OSRDCH
actually does with the Escape key.

## Path to resolution (evidence before any contract change)

Run the designed [TBD-T] (V5) test: keyboard ESC → OSRDCH on beebjit +
B-Em, &DC read first, &C8 varied; record what OSRDCH returns/sets. If
the result warrants a behaviour change, that is a NEW ADR (contract
change), not an amendment to 0004.

## Recommendation

**(b) now** (caveat docs), **[TBD-T] test** as the follow-up wave,
**(c)** only if the test warrants. Owner may override.

## Resolution (2026-12-20 — [TBD-T] measured; option (b) supported)

[TBD-T] executed on real MOS 3.20 (beebjit byte-exact + B-Em
byte-agreeing; 8 cases C0-C7; evidence: docs/hardware/tbd-t-verdict.md,
raw: artifacts/wp2/tbd-t/):

- Escape pending → OSRDCH returns **&1B immediately (no block), C=1**
  (error carry, NAUG §6.2.6), buffer NOT consumed, escape PRE-EMPTS a
  buffered char, **fixed &1B regardless of &DC** (&C8 protection no
  effect; &7D and &99 injection agree).
- **Sticky, not one-shot** (C6/C7): after one read &FF bit7 stays set
  (distinct latches: bit7 sticky vs the &7C-clearable condition);
  repeated reads keep returning &1B until &7C. A getchar() loop on
  0x1B therefore LOOPS until something calls &7C — corrects the naive
  one-shot inference.
- Implications: (a) unsupported (OSRDCH genuinely returns &1B);
  **(b) supported** — caveat must add: C=1 on escape, condition is
  STICKY, mechanism is &FF bit7 via &7D/&7C (the review's "&7E" is not
  documented); (c) would need &7C or self-tracking (naive &FF bit7 read
  is not a reliable post-OSRDCH pending indicator).
- Fidelity/RS423 scope: &7D sets the condition without a keyboard event
  (measures OSRDCH-visible state, not a scancode); the D2 "ESC passes as
  data" verdict was the RS423 path — a different mechanism, not to be
  conflated.

Owner confirmed (b) 2026-12-20 — ACCEPTED. Any BEHAVIOUR change = new
ADR.