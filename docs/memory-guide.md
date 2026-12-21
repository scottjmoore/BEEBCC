# Memory guide — BeebCC targets (1.0)

Consolidated from PLAN §6, the target manifests, decision 0006
(tube), ABI §1-§2, and the measured records. The authoritative
per-target values live in `targets/*/manifest.txt`; the driver's
memory report (`tools/memory-report.py`, linked into every build's
report output) reflects the manifest-governed values.

## Load bases and capacity

| Profile | Load base | Exclusive ceiling | Capacity (MODE 7) |
|---|---|---|---|
| `model-b` | `&1900` | `&7C00` | 25,344 B |
| `master128` | `&E00` (ADR 0005 — Master relocates the disc workspace) | `&7C00` | 28,160 B |
| `master128` shadow modes 128–135 | `&E00` | `&8000` (LYNNE) | 29,184 B |
| `tube-6502` | `&0800` (owner override 2026-12-20 — 0006 amended; was `&C000`) | `&F800` (software-stack top) | 61,440 B = 0xE800 code+data + 0x800 stack |

Mode ceilings (model-b, PLAN §6): modes 0/1/2 `&3000` (5,888 B);
mode 3 `&4000` (9,984 B); modes 4/5 `&5800` (16,128 B); mode 6
`&6000` (18,176 B); mode 7 `&7C00` (25,344 B). master128 adds
+2,816 B at every mode (load base `&E00`); shadow modes 128–135 =
modes 0–7 with the screen in LYNNE (model-b rejects 128–135 — no
shadow hardware, same rule as `-mshadow`).

Overflow fails the link with the failing region + excess bytes
reported (link.ld `ram` region; `REGION_ALIAS` c_readonly/
c_writeable); `TRIM(ram)` keeps the raw image at the used extent.

## Zero page

- The portable profile owns **exactly `&70–&8F`** = `__rc0`–`__rc31`
  (SDK imaginary-register mechanism; `link.ld` zp region LENGTH=0;
  `-mlto-zp=0`; `ASSERT(__rc31 == 0x8F)`). No spare scratch — any
  zp object beyond the range fails the link.
- MOS coexistence with `&70–&8F`: verified INTACT (NAUG §2.10
  scenarios, beebjit 0.9.8, MOS 1.20 + DFS 0.90 + BASIC II — M0).
  NAUG §2.10: `&0–&6F` is BASIC's workspace — available to a machine
  code program **only if BASIC is not required while the code runs**
  (the §6 standalone-host row; the FP plan's optional Mode ZP,
  §13.1, is gated on that contract).
- Save classes (ABI §1 C-2): caller-saved = A/X/Y/C/N/V/Z +
  `__rc2`..`__rc19`; callee-saved = `__rc0/__rc1` (software SP) +
  `__rc20`..`__rc31`.

## Stacks

- **Hardware stack** `&0100–&01FF`: MOS/interrupt-owned; JSR/RTS
  depth + nested MOS calls + interrupt headroom budget (page-one
  budget = known-unknown, decision 0009/SPEC §2:51). SP is an
  8-bit index — stack top `&01F1` in range (docs/hwsp-adjudication.
  md). Descending LIFO; addressing `&0100+SP`.
- **RAM software stack**: manifest `stack.ram = 0x800` (2 KiB,
  MODE 7); loaded via crt0 into `__rc0/__rc1` (`__stack`); 3 B/frame
  measured; headroom 2,018 B at depth 8 (m2-stack evidence). Placed
  by the linker after code/data/BSS inside the ram region (tube: the
  0006 `&F000–&F7FF` window).
- **Heap**: disabled by design (manifest; no malloc symbols in any
  image — M1 neg section D).

## Tube client (decision 0006, owner-amended 2026-12-20)

Code+data `&0800–&EFFF` (59,392 B = 0xE800; owner directive 2026-12-20 —
was `&C000–&EFFF` 12,288 B in 0006; start address overridable via
`-mload-base=0xHEX`); stack `&F000–&F7FF` (top
`&F800`); MOS copy `&F800+` reserved; Tube registers `&FEF8–&FEFF`
NEVER touched by client code (read-sensitive); `__rc` `&70–&8F` as
the host profile. Identity probe: OSBYTE `&EA` at startup — loud
failure on absent/disabled Tube. Display is host-owned (`-mmode`/
`-mshadow` rejected for this target).

## Self-relocation (`-mrelocate`, post-1.0)

`-mrelocate=0xHEX` links the program as if it executes at a lower
destination base E, but loads it at the platform load base L (model-b
`&1900`, master128 `&E00`); a small position-independent stub at the
IMAGE END copies `[L, L+extent)` → `[E, E+extent)` at load time, then
jumps to the code head E+0. Disc metadata records load = L, exec =
L + stub offset. No relocation fixups (the code is linked for E).

- **Destination**: user-chosen E ≥ `reloc.floor` (&0400) and < L; the
  sound guidance range &0400-&07FF (language workspace, cleanly
  released) is documented, not enforced. The driver emits ONE concise
  warning when the footprint `[E, E+extent+stack)` overlaps a per-target
  caveat zone (informs, never blocks).
- **Copy safety**: the stub executes from its loaded position, so the
  forward copy is self-overwrite-safe iff **gap = L−E ≥ stub size
  (~87 B)** — the write head reaches the end-of-image stub only after
  the copy completes (stub-at-HEAD instead required gap ≥ extent).
- **Exit contract**: relocated programs exit by SOFT RESET (`&FFFC`),
  not RTS — a run-and-reset artefact (the footprint occupies MOS-owned
  live structures by design).
- Tube-6502: out of scope (already at &0800). Default (non-reloc)
  builds are byte-identical. Design: docs/design/self-relocation.md.

## Reporting and checks

- Every build prints the footprint/stack/capacity report
  (`tools/memory-report.py`): runtime extent, status FITS/overflow,
  per-section bytes.
- Link-time: non-overlap assertions, zp endpoint assert, region
  overflow with failing interval + excess bytes (PLAN §6).
- Load boundary: the launcher checks OSHWM (`>=`, OSBYTE &83), mode
  verify (&84), HIMEM bound (32-bit), excluded intervals + own
  extent, catalogue cross-check — refusal = diagnostic + load
  NOTHING (ABI §4; artifacts/launcher/).
- FP scratch (post-1.0, §13.1): RAM window `__fp_scratch` (37 B,
  Mode RAM default; Mode ZP `&0–&6F` only under the standalone
  language contract) — not part of the 1.0 claim.