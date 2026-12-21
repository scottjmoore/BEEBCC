# Design (PLAN ONLY) — far pointers: sideways-RAM data + code banking

**Status: FUTURE MAJOR UPDATE — planning only. No implementation, no recon,
no commits yet (owner directive 2026-12-21).**

Owner directives (verbatim, 2026-12-21):

> "create a plan for far pointers both for data and functions so we can read
> data from sideways ram and also call functions in sideways ram, one caution,
> code in 1 bank will not be able to read data directly in another bank, it
> would switch it's own code out. But a far function call helper in main ram
> would be able to be used?"

> "We may also have to come up with our own binary format to hold the different
> sections of memory in one file and then write our own *RUN called something
> else to unpack the binary and load everything into the correct memory/bank."

This document is the plan of record for that feature. It is deliberately
honest about what is *known* (the existing M5-2 sideways API, the Master
memory map, the ABI, the self-relocation stub precedent) versus what must be
*established by evidence* before any API is committed (the direct
bank-switch mechanism, the loader invocation route, compiler support). PLAN §9
evidence-not-claims discipline governs: nothing in §11 is asserted as fact.

---

## 1. Goal

Give C programs a **far pointer** abstraction over the Master's sideways RAM so
that:

1. **Far data** — a program can read/write data that lives in a sideways bank.
2. **Far functions** — a program can call a function that lives in a sideways
   bank (code banking / overlays).
3. **Deployment** — a banked program (image split across main RAM + several
   banks) can be stored as ONE file and loaded into the correct memory/banks
   by a custom unpacker, since MOS `*RUN`/`*LOAD` cannot (§8).

The owner's bank-switch caution (§2) is the central runtime constraint and the
owner's main-RAM-helper instinct is the architecture's backbone (§5). The
owner's container/loader idea (§8) is the deployment half.

## 2. The bank-switch hazard (the crux)

On the Master the CPU sees:

- **Main RAM `&0000-&7FFF`** (32 KiB) — *always* visible.
- **Sideways window `&8000-&BFFF`** (8 KiB) — shows **one** page of **one**
  16 KiB bank at a time; the rest of the 64 KiB sideways space is not
  addressable until the window is re-pointed.

Consequence, exactly as the owner put it: **code executing from a sideways
bank cannot switch the window to reach another bank, because switching unmasks
the bank the code is running from — the next instruction fetch lands on the
newly-mapped bank and execution is lost.** The switch must therefore be
performed by code that is *not* in the paged window, i.e. **main-RAM code**.

This yields the whole model:

- Main-RAM code may switch the window freely (it survives the switch).
- Sideways code may always `JSR` into main RAM (main RAM is visible) — so
  sideways code reaches main-RAM helpers, but never switches the window itself.
- Every cross-bank operation is therefore a call into a **main-RAM
  trampoline/runtime** that does *save bank state → switch → access → restore →
  return* atomically with respect to the caller.

The same principle governs the loader (§8): the unpacker must be main-RAM
resident, because it switches banks to place sections.

## 3. Background — what already exists (and what it is NOT)

### 3.1 The M5-2 sideways API is a bulk-transfer path, not pointer access

`lib/src/bbc-sideways.c` / `lib/include/bbc/sideways.h` already provide a
sideways API, but it is a **different mechanism** from what far pointers need:

- It moves data via **OSWORD &42** through the **DFS SRAM 1.04 filing system**
  (pseudo mode), i.e. **MOS-mediated** bulk read/write/copy between a main-RAM
  buffer and a sideways window — *not* direct CPU load/store into the window.
- It is **bank 4 only**: `sd_check()` returns `BBC_SD_EBUSY` for any other bank
  (multi-bank pseudo addressing measured broken in DFS 1.04 — v7/v10/v13).
- It is **data-only** — there is no code-execution-from-sideways support.
- It carries measured DFS 1.04 directory quirks (prime buffer, `>= &5000`
  buffer floor, 256 B chunking, cross-offset copy = the open D7 item).

**Far pointers must not be confused with, or built on top of, this API.** The
existing API stays as the bulk load/save surface; far pointers are a new,
direct-access layer (§4). The two are complementary.

### 3.2 Master geometry (targets/master128/manifest.txt)

- 32 KiB main `&0000-&7FFF` + 64 KiB sideways = **4 × 16 KiB banks** (ROM
  sockets 4–7) seen through the **8 KiB** window `&8000-&BFFF` + 20 KiB LYNNE +
  12 KiB private (HAZEL/ANDY).
- Because a 16 KiB bank is **twice** the 8 KiB window, reaching a whole bank
  needs an in-bank page select on top of the bank select — this is the
  `*SRROM` (absolute) vs `*SRDATA` (pseudo) distinction PLAN §8 note 4 draws.
  The exact hardware-level paging is a **recon item** (§11), not assumed here.
- Banks are discovered at runtime (OSBYTE `&44` present / `&45` allocated) and
  **never assumed disposable** (existing owner may hold a bank).
- Prior art for sideways loading: MOS/DFS already expose `*SRLOAD`/`*SRROM`/
  `*SRDATA` for sideways **ROM images** (see docs/wp3-language-rom-recipe.md).
  Those target ROM images, not general banked programs; the container/loader
  (§8) is broader. Recon confirms what (if anything) the loader can reuse.

### 3.3 ABI facts that constrain the design (ABI.md)

- Pointers are **16-bit**, passed as RS pairs from `__rc2` (RS1); function
  pointers are 16-bit with indirect call via `__call_indir`. A far pointer
  therefore **cannot be a plain near pointer** — it needs a wider or tagged
  representation (§6).
- Hardware stack is page-one-fixed (`&0100+SP`, main RAM) — a sideways callee's
  hardware stack is safe. The **software** stack (`__rc0/__rc1` → `__stack`)
  must also live in main RAM for a far callee (§5.4).
- Zero page `__rc0..__rc31` = `&70..&8F`; RS0 is the callee-saved software SP.

### 3.4 The self-relocation stub is the load-time-repositioning precedent

docs/design/self-relocation.md already ships a small **main-RAM stub** that
runs at load time and repositions the image (copy L→E, jump to the head). The
banked loader (§8) is that pattern generalised: instead of "move one image
lower," it is "distribute many sections across main RAM + banks, then jump to
the entry." The stub's discipline (main-RAM resident, position-independent,
restore/clean-exit) carries over.

## 4. Two sideways mechanisms — keep them distinct

| | M5-2 bulk API (exists) | Far-pointer direct access (new) |
|---|---|---|
| Path | OSWORD &42 via DFS SRAM (MOS-mediated) | Direct CPU load/store into `&8000-&BFFF` after a hardware window switch |
| Granularity | Buffered read/write/copy (len bytes) | Per-access (byte/word/pointer) |
| Banks | 4 only (measured) | All discovered banks (recon to confirm) |
| Code exec | none | far functions run from a bank |
| Hazard | none (MOS does the work) | **the §2 bank-switch hazard** |
| Role | bulk load/save | fine-grained banking + overlays |

The plan's novelty is in the right-hand column plus the container/loader (§8);
the left-hand column is unchanged and must not regress.

## 5. Proposed architecture — a main-RAM trampoline/runtime

A small **main-RAM-resident** runtime (call it the *far runtime*) owns every
window switch. Sideways code never switches the window; it calls the runtime.

### 5.1 Bank-state discipline
The runtime keeps the **current window bank/page** in a main-RAM variable and
every helper does *save → switch → access → restore*. Restoration is guaranteed
even on the error paths (mirrors the existing sideways restoration contract).

### 5.2 Far data access
- `far_read(bank, off, dst, len)` / `far_write(bank, off, src, len)` /
  `far_copy(...)`: main-RAM helpers that switch to `(bank, page(off))`, move
  bytes between main RAM and the window, and restore. Callable from **either**
  main-RAM or sideways code (sideways code reaches them by `JSR` to main RAM).
- Direct `*far_ptr` dereference (Tier 2, §7) lowers to exactly these helpers.

### 5.3 Far function call
`far_call(bank, off, args...)`: a main-RAM trampoline that
1. saves window state (+ any register/stack state the callee needs),
2. switches the window to `(bank, page(off))`,
3. `JSR`s to `off` — the callee now runs **from sideways**,
4. on the callee's `RTS`, restores the window and `RTS`es to the original
   caller.

A sideways callee that needs data in **another** bank calls back into the
far-data helpers (§5.2) — it never switches the window itself. A sideways
callee that needs to call **another** far function goes through `far_call`
again (a nested main-RAM trampoline); the runtime's save/restore makes this
re-entrant as long as window state is stack-saved per call (§5.5).

### 5.4 Stack placement (a hard ABI requirement)
A far callee's **hardware** stack is page-one (main RAM) — safe. Its
**software** stack must be main RAM too: if `__stack` lived in a sideways bank,
any window switch would relocate the stack under the callee. The far runtime
therefore pins the software stack (and any callee-visible scratch) in main RAM,
or the trampoline swaps to a main-RAM stack for the duration of the call. This
is a contract the compiler/linker must enforce for far code (§13).

### 5.5 Re-entrancy, recursion, interrupts
- Window state is saved **on the (main-RAM) stack per `far_call`**, so nested /
  recursive far calls restore correctly.
- **Interrupts**: an ISR firing while the window is on a non-default bank can
  be disturbed if the ISR or its data is banked. PLAN §7 already flags
  "restoration of any changed bank" for async calls. The plan adopts: far
  helpers run with interrupts handled explicitly (either `SEI`/`CLI` around the
  switch, or a documented rule that ISRs stay in main RAM/ROM and are
  bank-agnostic). Exact policy is a design decision (§16) + recon item (§11).

## 6. Far-pointer representation (DECIDED: 24-bit)

A near pointer is 16 bits and addresses main RAM. A far pointer must encode
**bank + offset**. Options:

- **(a) 24-bit `(bank, offset)`** — `struct { uint8_t bank; uint16_t off; }`,
  `off` within the 16 KiB bank (page derived as `off >> 13`). Clear, roomy,
  but 3 bytes/pointer and a non-native width on a 16-bit pointer ABI.
- **(b) Tagged 16-bit** — pack bank (2 bits) + page (1 bit) + offset (13 bits)
  into 16 bits. Fits the native pointer width but is tight and constrains the
  offset encoding; awkward for arithmetic.
- **(c) Handle (existing PLAN §8 direction)** — an opaque bank handle + a near
  pointer; "explicit handles prevent stale pointers" (PLAN §8/§12 row 1). Not
  pointer syntax, but the already-endorsed model.

**DECIDED (owner, 2026-12-21): (a) 24-bit `(bank, offset)`** — `struct {
uint8_t bank; uint16_t off; }`, `off` within the 16 KiB bank (page derived as
`off >> 13`). Tagged-16 and handle rejected. Ordinary near pointers stay stable
per PLAN §8:199; the far type is opt-in. Tier 1 exposes it via the library API
(explicit `bank`/`off` params, §12); Tier 2, if recon-passing, as the language
`far` pointer.

## 7. Two delivery tiers

**DECIDED (owner, 2026-12-21): Tier 1 ships first**; Tier 2 (language far
pointers) is gated on the FP-0 compiler-feasibility recon (§11 item 5) and
treated as a later major.

- **Tier 1 — library API (no compiler change).** `bbc_far_*` functions +
  `bbc_far_call` in `lib/`, callable from ordinary C. Deliverable with only
  the far runtime + recon. This is the pragmatic foundation and the likely
  first shipped surface.
- **Tier 2 — language far pointers (compiler work).** A `far` pointer type via
  an LLVM **address space** (`__attribute__((address_space(N)))`), with the
  compiler lowering far deref/call to the §5 helpers, giving `*fp`, `fp->x`,
  `fp(...)` syntax. **This is frontend/backend work** — PLAN §8:24 lists
  "a new frontend" as deferred. Feasibility on the pinned llvm-mos clang is a
  **recon gate** (§11): if clang cannot emit the expected lowering, Tier 2 is
  deferred and Tier 1 stands.

## 8. Container format + custom loader (banked-image deployment)

**Why this is needed.** MOS `*RUN`/`*LOAD` load a file **linearly into main RAM
at one address**. A banked program's image is split across main RAM + several
sideways banks; a single linear load cannot express "this section → bank 4,
that section → bank 5, this section → main RAM." Banked programs therefore need
(a) a **container format** that records the sections and their targets in one
file, and (b) a **custom loader/unpacker** that reads it and distributes the
sections into the correct memory/bank. This is the owner's second directive.

**Precedent.** The self-relocation stub (§3.4) is this pattern in miniature — a
main-RAM stub that repositions the image at load time. The banked loader
generalises "move L→E" to "distribute sections across main RAM + banks, then
jump to the entry." Its discipline (main-RAM resident, clean exit, validated
paths) carries over. **Relationship to relocation (owner decision 2026-12-21):**
the stub and the loader are the same idea and share placement logic, but the
`-mrelocate` stub is **kept as a fast-path** for the single-image case while the
loader is the general banked path (§8.4); the loader's own load home needs the
care set out in §8.5.

### 8.1 Container format (sketch — details are a design decision)
- A **self-describing single file**: header + section table + section bytes.
- **Header**: magic, format version, section count, **entry point** (a
  main-RAM address, or a far `(bank, off)`), flags.
- **Section table** (per section): a target descriptor — `main` (RAM base) or
  `side` `(bank, offset)`; length; file offset; CRC-16 (reuse the existing
  mmb_utils CRC-16/CCITT-FALSE discipline from the `.inf` sidecars).
- **Section data**: concatenated section bytes.
- **Relationship to existing metadata**: the current disc/`.inf` machinery
  describes a *single* load/exec image. The container is a *multi-section*
  format; banked programs use it instead of the single load/exec sidecar (the
  `.inf` row then just points at the container, or a banked sidecar variant is
  added). Design decision (§16).
- **Naming/placement**: TBD — a new `-o` output kind, or a packaging step over
  the linked sections (alongside `beebdisc package`).

### 8.2 Custom loader/unpacker
- A **main-RAM** program (always visible; can switch banks) that reads the
  container from disc and, per section, copies it to main RAM or switches to
  the target bank (via the far-runtime §5 primitives) and writes it, then
  transfers control to the entry point (a main-RAM entry, or `far_call` to a
  far entry).
- **Invocation — DECIDED (owner, 2026-12-21): (b) custom `*` command** (the
  owner's "*RUN called something else"). MOS CLI hooking is fragile, so FP-0
  recon item 7 gates feasibility; (a)/`!Boot` and (c)/stub-first are the
  fallbacks if hooking proves infeasible. Command name TBD (§16). Options:
  - **(a) `!Boot`-driven** — the disc's `!Boot` runs the loader with the
    container's name; the loader reads it via DFS. Least fragile; the driver
    already emits `!Boot` chains.
  - **(b) custom OSCLI command** — the owner's "our own `*RUN` called something
    else": a `*` command (name TBD, e.g. `*BANKRUN`/`*XRUN`) that unpacks the
    named container. Most elegant UX, but hooking MOS's CLI parser is
    advanced/fragile — a recon item before committing.
  - **(c) `*RUN`-able stub-first** — put a tiny main-RAM unpacker stub first in
    the file; `*RUN` loads+runs it; it reads the rest of the file (its own file
    via DFS) and unpacks the remaining sections. Mirrors self-relocation; needs
    no custom command.
- The loader depends on the far runtime's bank-switch primitives (or embeds
  them), so it lands after FP-0/FP-1. Restoration/interrupt discipline is the
  same as §5.

### 8.3 Linker/driver support
- **Linker**: place sections per target (main RAM vs bank) — segment/section
  assignment for banked code — and emit the container.
- **Driver**: package the container + loader onto the disc; set up `!Boot`/
  entry; the memory report reflects the banked layout.
- This is significant new tooling (linker segments + container emitter +
  packaging) — a major-scope item, its own milestone (FP-3).

### 8.4 Relocation: stub kept as a fast-path, loader as the general path

The self-relocation stub (§3.4) and the banked loader are the **same idea** — a
main-RAM, load-time repositioner, and relocation is conceptually just section
placement (a section targeted at a lower main-RAM base). **DECIDED (owner,
2026-12-21): keep the `-mrelocate` stub as a fast-path** for the single-image
case; the loader is the general banked path. The two **share the placement
logic / bank-switch primitives** (the loader's section placement subsumes the
stub's L→E move as a special case), but the stub is **not** retired — this
avoids refactoring the shipped, green `-mrelocate` feature (commit 5e7cd61),
whose standalone `*RUN` contract stays intact.

- **Fast-path (stub):** single-image `-mrelocate` — unchanged, qualified as-is.
- **General path (loader):** banked containers — the loader places sections; a
  relocation-to-E is just one section's target.
- Shared: main-RAM residency, validated paths (rule 7), clean reset exit,
  caveat-zone awareness, and the bank-switch primitives (§5) the loader uses.

### 8.5 Where the binary helper loads — the caution

The loader (and its staging buffer) must run **before** the image it places, so
it needs a stable, collision-free home in **main RAM**. Care points:
- **Loader load address**: fixed and known to `!Boot`/`*RUN`; must not collide
  with (a) the container's target sections, (b) MOS/DFS/BASIC workspace,
  vectors, hardware stack (page 1), (c) its own staging buffer.
- **Staging buffer**: the loader reads the container from disc into a main-RAM
  buffer (or streams section-by-section); that buffer also needs a safe,
  reserved range.
- **Reservation + validation**: the container format reserves a **loader region**
  (code + staging) that no section targets; the driver/linker place the loader
  there and validate it against the MOS-owned caveat map (the self-relocation
  page-sweep map is directly reusable) — rule 7 fail-fast before any launch.
- **Open**: which main-RAM range on master128 is free/reservable for the loader
  without colliding with the &E00-&7C00 application region — a recon item (§11).

### 8.6 Selected at build time (opt-in — owner directive 2026-12-21)

The container/loader path is **opt-in per build**, following the project's
existing flag discipline (`-mrelocate`/`-mstack-size`/`-mload-base`: default
builds stay byte-identical). A program that fits main RAM — no sideways banking
— is built the **normal flat way** and never sees the loader or the container
(byte-identical to today). Only programs that actually exceed main RAM / use
sideways banking opt in via a build flag (name TBD, §16 — candidates
`-mbanked` / `-msideways` / `-mcontainer`); the driver then emits the container
+ loader and the program is expected to use the far runtime (§5). An optional
refinement: the driver could **auto-detect** banking (footprint over main RAM /
far-pointer use) and enable — or at least warn — the path; the owner's direction
is an explicit, compile-time-selectable flag.

## 9. Relationship to PLAN §8 guidance

- PLAN §8:199 "keep ordinary pointers stable … use explicit handles for banked
  data" — far pointers are an **opt-in extension**; near pointers are untouched.
  Tier 1's handle/explicit-bank shape is consistent with the guidance; Tier 2's
  pointer syntax is a deliberate, owner-approved departure to be recorded.
- PLAN §8:24 "automatic code banking" remains **deferred** — far pointers are
  *explicit* banking (the programmer names the bank), a stepping stone, not
  automatic placement.
- PLAN §7:210 "restoration of any changed bank" for async calls — adopted as the
  interrupt policy input (§5.5).

## 10. Target scope

- **master128 only** (owner-confirmed 2026-12-21; sideways RAM is a Master
  feature in this contract).
- **model-b**: out of scope (32 KiB, no sideways in the manifest).
- **tube-6502**: out of scope.
- Emulator qualification: beebjit `-master` primary, B-Em secondary; owner
  real-hardware spot check (the M5 pattern).

## 11. Recon step (FP-0) — establish BEFORE any API is committed

Evidence-first (PLAN §9); nothing below is assumed:

1. **Direct window-switch mechanism** on the Master: is there an OSBYTE/OSWORD
   call, or a hardware write (which register/page)? How does bank select (4–7)
   compose with the in-bank 8 KiB page select (the `*SRROM`/`*SRDATA` paging)?
2. **Emulator + hardware**: does direct switching work under beebjit `-master`
   and B-Em, and on the owner's real Master (with the actual fitted banks)?
3. **MOS/DFS interaction**: does switching disturb MOS/DFS state; what is the
   restoration contract; interaction with the existing bank-4 pseudo window.
4. **Bank discovery/allocation** reuse: confirm `&44`/`&45` semantics carry over
   to the direct path; never assume banks disposable.
5. **Compiler feasibility (Tier 2 gate)**: does the pinned llvm-mos clang
   support an address space for this target, and can its backend be made to
   lower far deref/call to the §5 helpers? Probe emission before committing.
6. **Interrupt/ISR behaviour** across a switch (§5.5).
7. **Loader invocation route (§8.2)**: feasibility of hooking MOS's CLI for a
   custom `*` command (option b) vs `!Boot` (a) vs stub-first (c); what (if
   anything) `*SRLOAD`/`*SRROM` already provides that the loader can reuse; the
   DFS/ADFS read path the loader uses to pull the container.
8. **Loader home region (§8.5)**: which main-RAM range on master128 is free to
   host the loader + staging buffer without colliding with the &E00-&7C00
   application region or MOS-owned memory; how `!Boot`/`*RUN` reach it.

Output: a recon record (docs/hardware/ + artifacts/) that FP-1/FP-3 build on.

## 12. Proposed API surface (Tier 1, indicative — refined after FP-0)

```c
/* far runtime — main-RAM resident; bank-state save/restore guaranteed */
int  bbc_far_read (uint8_t bank, uint16_t off, void *dst, uint16_t len);
int  bbc_far_write(uint8_t bank, uint16_t off, const void *src, uint16_t len);
int  bbc_far_copy (uint8_t dst_bank, uint16_t dst_off,
                   uint8_t src_bank, uint16_t src_off, uint16_t len);
/* far function call — main-RAM trampoline; callee runs from `bank` */
typedef ... bbc_far_fn;                       /* (bank, off) function ref */
int  bbc_far_call(bbc_far_fn fn, ...);         /* args per ABI; returns callee rc */
/* discovery reuse: bbc_sd_present()/bbc_sd_alloc() (OSBYTE &44/&45) */
```

Error codes mirror the existing `BBC_SD_E*` checked-API style; zero length is a
no-op; every path restores the window. The far pointer is the 24-bit
`struct { uint8_t bank; uint16_t off; }` (§6); Tier 1 passes `bank`/`off`
explicitly. Exact signatures settle after FP-0. The container/loader (§8) adds
a packaging surface (driver/`beebdisc`), not C API.

## 13. ABI / linker / manifest impact (for FP-1/FP-2/FP-3)

- Far callees: software stack + callee scratch pinned to **main RAM** (§5.4);
  the linker must place far-code support data accordingly.
- `far_call` argument/return following the CC_MOS pool; the trampoline is the
  ABI boundary (sideways callee sees a normal main-RAM call).
- **Banked linking (FP-3)**: section→target assignment (main RAM vs bank) +
  container emission; the linker script grows banked-segment support.
- Manifest: a `memory.decl.far`/bank-budget note if needed; sideways stays an
  M5-2-owned declared region (never allocator space).
- Tier 2 would add an address-space lowering + a `far` type to the frontend —
  the largest-scope item; gated on FP-0 recon item 5.

## 14. Testing & qualification

- Bank-boundary tests (page 0/1 within a bank, across banks), zero-length,
  final-byte, overflow rejection, **restoration after every error path**.
- Far data round-trips (checksum) across all discovered banks; far call
  (main→sideways, sideways→main, nested/recursive far calls).
- **Container/loader (FP-3)**: container round-trip (pack → unpack → compare);
  loader places every section in the right bank/RAM; banked entry runs; MOS/DFS
  health after unpack.
- MOS/DFS health after exit (next command completes) — the M5 pattern.
- Emulator matrix (beebjit `-master`, B-Em secondary) + owner real-hardware
  spot check. Failing cases preserved, never weakened (PLAN §9).

## 15. Milestones (proposed)

- **FP-0 — recon** (§11): hardware switch mechanism + loader-invocation route +
  compiler-feasibility gate. Evidence record. *No API yet.*
- **FP-1 — Tier 1 library API**: far runtime (main-RAM trampolines) +
  `bbc_far_*`/`bbc_far_call`, master128, emulator-qualified.
- **FP-2 — Tier 2 language far pointers** *(only if FP-0 item 5 passes)*:
  address-space type + compiler lowering; otherwise deferred.
- **FP-3 — container + custom loader**: container format + pack/unpack +
  custom-`*`-command loader (FP-0-gated; `!Boot`/stub-first fallback) + banked
  linking + opt-in build flag (§8.6). Depends on FP-0 (switch mechanism,
  invocation route) + FP-1 (far-runtime primitives).
- **FP-Q — owner real-hardware qualification** + feature-table/memory-guide/
  README rows.

Each milestone is a separate work package with its own evidence + a version
bump on merge (post-sign-off branch governance applies).

## 16. Owner decisions (recorded 2026-12-21 via question tool)

RESOLVED:
1. **Scope**: master128-only (model-b/tube out). → §10.
2. **Representation**: **24-bit `(bank, offset)`** — `struct { uint8_t bank;
   uint16_t off; }`. Tagged-16 and handle rejected. → §6.
3. **Tier order**: **Tier 1 (library API) first**; Tier 2 gated on the FP-0
   compiler-feasibility recon, treated as a later major. → §7.
4. **Loader invocation**: **custom `*` command** (owner's "*RUN called
   something else") — most elegant UX; MOS CLI hooking is fragile, so FP-0
   recon item 7 gates feasibility, with `!Boot`/stub-first as fallbacks.
   Command name TBD. → §8.2.
5. **Relocation unification**: **keep the `-mrelocate` stub as a fast-path**
   for the single-image case; the loader is the general banked path; the two
   share placement logic / bank-switch primitives. Full "loader-only" fold
   rejected — avoids refactoring the shipped green feature. → §8.4.

STILL OPEN (deferred to FP-0 recon / FP-3 design):
- **Interrupt policy** (§5.5): `SEI`/`CLI` around switches vs "ISRs stay
  main-RAM/ROM and bank-agnostic".
- **Container format micro-details** (§8.1): self-describing file vs
  `.inf`-sidecar variant; new `-o` kind vs a packaging step; section target
  descriptor encoding; the custom `*` command's name.
- **Build-flag name + detection (§8.6)**: the opt-in flag selecting the
  container/loader path (candidates `-mbanked` / `-msideways` / `-mcontainer`);
  explicit flag vs driver auto-detection of banking.
- **Loader home region** (§8.5): which master128 main-RAM range hosts the
  loader + staging (empirical — FP-0 recon item 8).

## 17. Risks

- **Compiler support (Tier 2)** is the biggest unknown — a frontend feature
  PLAN §8:24 already defers; FP-0 item 5 is a hard gate, not an assumption.
- **Hardware mechanism unverified** — the direct switch path (vs the MOS-mediated
  OSWORD &42 path) must be established on emulator *and* real hardware before
  any API is promised.
- **Loader invocation (FP-3)** — the owner chose the custom `*` command, but
  hooking MOS's CLI is fragile; FP-0 recon item 7 gates feasibility, with
  `!Boot`/stub-first as the fallbacks if hooking fails.
- **Banked linking (FP-3)** — section→target assignment + container emission is
  significant new linker/driver tooling.
- **DFS 1.04 quirks** (bank-4-only pseudo, directory flips, D7 cross-offset
  copy) show how fragile the sideways surface is; the direct path must be
  characterised with the same rigour.
- **Stack/bank interaction** (§5.4) is a subtle ABI trap — a far callee with a
  banked software stack corrupts itself on the first switch.
- **Interrupts** across a switch can corrupt ISRs if the policy is left vague.
- **Two placement paths to keep in sync (§8.4)** — the owner kept the
  `-mrelocate` stub as a fast-path beside the loader, so the shipped feature is
  NOT refactored; the residual risk is the stub and loader drifting apart
  (shared placement logic must stay consistent).
- **Loader load-address collision (§8.5)** — the loader/staging home must not
  overlap the sections it places or MOS-owned memory; unvalidated, it corrupts
  its own targets.

---

*Plan of record only. No code, no recon runs, no commits until the owner
advances this from "future" to "active".*