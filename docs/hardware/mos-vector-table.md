# MOS vector-table evidence — entry dispatch, os12 vs MOS 3.20

Status: **MEASURED 2026-12-19 (external review wave 2, director inline)** —
corrects the repo-wide "MOS service vectors NOT honoured" claim (SPEC.md,
mos.h, bbc.S, ABI.md, launcher-design.md, 0004). §14 discipline: every
fact below is a byte read from the pinned ROMs; no transcription from
memory.

## Method

File-offset disassembly of the MOS entry table (`&FFC0-&FFFF`), file
offset = address − `&C000` (16 KB ROM mapped `&C000-&FFFF`):

- `build/upstream/beebjit/roms/os12.rom` (OS 1.20 — model-b target)
- `build/upstream/beebjit/roms/mos3.20/mos.rom` (MOS 3.20 — master128 target)

Opcode decode: `6C lo hi` = `JMP (lo:hi)` (indirect — dispatches through
the vector); `4C lo hi` = `JMP $lohi` (absolute — no vector at entry).

## Measured table (bytes → decode)

| Entry | Service | Vector | OS 1.20 bytes | OS 1.20 | MOS 3.20 bytes | MOS 3.20 |
|---|---|---|---|---|---|---|
| `&FFF1` | OSWORD | WORDV `&20C` | `6c 0c 02` | JMP ($020C) ✓ | `6c 0c 02` | JMP ($020C) ✓ |
| `&FFD1` | OSGBPB | GBPBV `&21A` | `6c 1a 02` | JMP ($021A) ✓ | `4c be f9` | JMP $F9BE abs ✗ |
| `&FFCE` | OSFIND | FINDV `&21C` | `6c 1c 02` | JMP ($021C) ✓ | `4c 1b fa` | JMP $FA1B abs ✗ |
| `&FFDD` | OSFILE | FILEV `&212` | `6c 12 02` | JMP ($0212) ✓ | `4c 2a fa` | JMP $FA2A abs ✗ |
| `&FFF4` | OSBYTE | BYTEV `&20A` | `6c 0a 02` | JMP ($020A) ✓ | `6c 0a 02` | JMP ($020A) ✓ |

Adjacent entries (context, not claimed by the review): `&FFE0` OSRDCH =
`6c 10 02` JMP ($0210) on both; `&FFEE` OSWRCH = `6c 0e 02` JMP ($020E)
on both.

## Verdicts

- **BYTEV (&20A) and WORDV (&20C): HONOURED at entry on BOTH ROMs.**
  The repo-wide "BYTEV NOT honoured" claim (mos.h:35-36, bbc.S:30,
  SPEC.md:76, launcher-design.md:40-44, ABI.md:235-237, 0004:118-120)
  is **incorrect as a statement about MOS entry dispatch**: a call via
  `&FFF4`/`&FFF1` dispatches through `&20A`/`&20C` — a user-installed
  interception (OSBYTE &CE sets BYTEV) receives control.
- **GBPBV/FINDV/FILEV: HONOURED at entry on os12; NOT honoured at entry
  on MOS 3.20** (absolute stubs — the entry jumps straight to code, the
  vector is bypassed at entry level). The review's examples
  (`JMP ($021C)`, `JMP ($0212)`) are the **os12** measurements; they do
  not hold for MOS 3.20, where those entries are absolute.
- Version divergence is real: the same wrapper behaviour has different
  interception consequences per target ROM.

## What survives of the original caveat (corrected scope)

The BeebCC wrappers call the entries DIRECTLY and do not inspect vector
state. That remains a true launcher caveat — but reframed: on a system
with BYTEV/WORDV interception installed, calls via `&FFF4`/`&FFF1`
(including the launcher's queries) reach the interception handler
(both ROMs dispatch through those vectors); on os12 the same holds for
FINDV/FILEV/GBPBV; on MOS 3.20 those three entries bypass their vectors
at entry level. "The wrapper does not check interception" is accurate;
"the vector is not honoured" is not.

## Scope note / not verified here

- Whether MOS 3.20's absolute-stub TARGET code (`$F9BE`/`$FA1B`/`$FA2A`)
  references its vector INTERNALLY was not traced (out of scope: the
  claim under correction is entry-level dispatch, the "direct-entry
  convention").
- Runtime interception behaviour (OSBYTE &CE on beebjit) not re-measured
  here — the correction is disassembly-level; IMPL#3 E-3's measured
  verdicts (&83/&84/&85 values) are unaffected (they do not exercise
  interception).