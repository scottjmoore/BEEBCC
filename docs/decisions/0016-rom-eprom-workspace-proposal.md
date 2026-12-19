# 0016 — §13.3 ROM image EPROM-safety: workspace-region design

Status: **ACCEPTED — option (a), owner 2026-12-19 (external review wave 3
item 4); IMPLEMENTED same day**: required user-specified workspace
(`-mrom-workspace=<base>:<size>`), no silent default; building without it
keeps the current own-page layout WITH a loud sideways-RAM-only warning
(0014 edge case). Evidence: driver/link-rom-ws.ld/tests/rom changes +
docs/progress.md review-wave-3 entry (byte-identical default, map split
proof, negatives, rom1 e2-e4 + m1 PASS).

## The defect (review-verified)

`targets/platform/bbc/link-rom.ld` places `.data`, `.bss`, and `.noinit`
(the 2 KiB software stack) inside the `&8000-&BFFF` ROM window. That
works ONLY in writable Sideways RAM; in a real EPROM/cartridge socket
the page is read-only — `.data` init-copy targets, `.bss` zeroing, and
stack writes all fail. Decision 0014 (owner): a correctly formatted
image works in BOTH RAM and EEPROM; the edge case is an image using its
own `&8000-&BFFF` as working storage — sideways RAM only.

## The design question the review leaves open

"Separate ROM-resident `.text`/`.rodata`/`.data` LMA (`&8000-&BFFF`)
from a RAM workspace region for `.data` VMA / `.bss` / `.noinit` stack"
— but WHICH RAM region is the workspace? A language ROM selected at
`&8000` still has main RAM `&0000-&7FFF` available, but a FIXED region
collides with whatever else uses main RAM (host app, MOS language
workspace). No evidence in-repo fixes a safe default region (the WP1
language-workspace extraction was halted before it landed).

## Options

**(a) Required user-specified workspace (RECOMMENDED).** The driver gains
a ROM-workspace flag (e.g. `-mrom-workspace=<base>:<size>`); link-rom.ld
gets a workspace MEMORY region (`.data` VMA / `.bss` / `.noinit` there,
`.data` LMA + `.text`/`.rodata` in the window, crt0 copies). NO silent
default: building without it produces the current sideways-RAM layout
(own-page workspace) WITH a loud warning that the image is sideways-RAM
only (0014 edge case). EPROM deployment = explicit region. Collision is
the deployer's contract (documented), not the tool's guess.

**(b) Fixed default main-RAM region.** Rejected: any fixed region
collides with host usage; a language ROM's safe workspace depends on the
language contract (undocumented — WP1 halted).

**(c) Status quo + documentation only.** Current layout + a documented
"sideways-RAM only" caveat. Weakest: the review explicitly asks for the
LMA/VMA separation.

## Implementation sketch (after owner picks)

- link-rom.ld: add `ramws` MEMORY region (ORIGIN/LENGTH from driver
  defsym, default = the current own-page layout); `.data` split LMA
  (window) / VMA (ramws); `.bss` + `.noinit` stack -> ramws; ASSERTs for
  bounds; crt0 `.data` copy LMA->VMA (crt0.S already copies — verify it
  covers the split).
- Driver: `-mrom-workspace` flag (validation; `.rom` output only) + the
  loud sideways-only warning when unset.
- Tests: rom1 leg extension (build with/without workspace; map checks:
  stack in ramws when set; own-page + warning when not); a negative
  (workspace overlapping the window rejected).
- 0014 alignment: document the workspace contract (own-page = sideways
  only; explicit ramws = EPROM-safe).

## Placement guidance (WP1 evidence, 2026-12-19)

The MOS-sanctioned language RAM region is **&0400-&07FF** (NAUG
§17.3.3:13112-13128 — four pages of language workspace + 144 bytes of
language ZP &00-&8F; MRM P2:5526 WORK_START &0400). A language-ROM
deployer that wants the workspace inside the sanctioned region should
combine flags: the default 2 KiB stack does NOT fit the 1 KiB region —
e.g. `-mrom-workspace=0x400:0x400 -mstack-size=0x200`. Any other
main-RAM region below &8000 is equally valid (collision contract = the
deployer's). The language ZP &00-&8F is MOS-reserved (ties to the FP
§5 standalone-host gating of &0-&6F and the 0016 workspace contract —
recorded tension, see language-rom-contract GAP 4).

## Owner decision requested

Which option — (a), (b), (c), or another region policy? And if (a):
flag spelling (canonical-spelling rule §2:39 — propose
`-mrom-workspace=<base>:<size>`).