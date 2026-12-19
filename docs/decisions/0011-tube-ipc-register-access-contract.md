# 0011 — Tube IPC client register-access contract (vs 0006 never-touch)

Status: **ACCEPTED (contract)** — director, 2026-12-19, overnight
post-1.0 planning under the owner's go-ahead (owner directive listed
§13.2 Tube IPC in the overnight sequence; owner may override any line).
**Contract only — implementation is gated** on PLAN §13.2 Phase 0
evidence + owner go-ahead (PLAN:298 "post-1.0 queue (owner go-ahead
required)"; §13.2:641-646 "contract changes required before
implementation"). No IPC implementation code is written by this record.

## Context

Decision **0006** froze the `tube-6502` client memory model: the Tube
registers `&FEF8–&FEFF` are **NEVER touch** for a MOS-managed BeebCC
client program (0006 memory-map line "Tube registers &FEF8–&FEFF —
hardware — NEVER touch (read-sensitive)"; MRM §12 read-sensitive). That
rule is the discipline for the **normal client application model**
(std BASIC resident, code &C000, MOS-managed services).

PLAN **§13.2** defines a Tube IPC layer — client→host launch +
concurrent-program IPC over the Tube — that follows the **MRM parasite
protocol**. The parasite protocol itself operates the Tube registers
(client startup waits for data in R2DATA; byte &80 → execute from the
R4 type-4 transfer address). §13.2:604-609 states the consequence
explicitly: "An IPC client layer is a **separate contract** following
the parasite protocol — a new decision record is required before
implementation." This record is that decision record.

## Decision

Two disjoint register-access contracts, separated **by program layer**:

1. **MOS-managed BeebCC tube-6502 programs** (0006 model): the
   `&FEF8–&FEFF` **NEVER-touch** rule is **UNCHANGED and absolute**.
   A MOS-managed client never accesses the Tube registers; all I/O is
   via MOS services over the MOS-owned channels. 0006 is not amended.

2. **Tube IPC client layer** (`tube-client` library, §13.2 Phase P2):
   a **separate, narrower** contract. Access to `&FEF8–&FEFF` is
   permitted ONLY under ALL of:
   - **(a) Layer**: the code is the IPC client layer (not a
     MOS-managed application), running under the MRM parasite protocol.
   - **(b) Channel scope**: IPC uses **R3 (data) + R4 (control)** only.
     **R1/R2 stay MOS-owned** (R1 = OSWRCH params P°H/ESCAPE/parasite
     IRQ source; R2 = MOS call/command data) — the collision-avoidance
     rule (§13.2:627-630). The IPC layer never drives R1/R2.
   - **(c) Protocol discipline**: register access follows the documented
     MRM parasite handshake. Read-sensitive registers are read only per
     protocol (reads consume/clear state — e.g. reading R4DATA clears
     the H°P action byte; the layer must not poll-read them speculatively).
   - **(d) Identity precondition**: the 0006 startup **Tube identity
     probe (OSBYTE &EA)** remains mandatory — no register access on an
     absent/disabled Tube (loud failure, 0006 discipline preserved).

3. **Host side** (`tube-host` library, §13.2 Phase P1): claim/release
   the Tube via `&0406` with **ID &F (independent manufacturer)** — the
   documented third-party high-speed route (NAUG §18.8 + MRM §12). Host
   = **polling server loop** (the documented mode; the chip's host-IRQ
   Q bit is "not used" — IRQ-driven host service is an undocumented
   experiment and is out of contract). Host claim discipline interacts
   with MOS Tube sessions (a co-processor language session owns R1/R2 +
   session state; the MOS error-string path uses R4 H°P + R2) — the
   **collision analysis is a Phase 0 open item** (§13.2:643-646), not
   resolved by this record.

## Semantics (the §13 principles hold)

- Data copied through **bounded buffers** — pointers have meaning only
  in their originating address space (no shared-pointer IPC).
- **Default half-duplex** request/response (avoids R3 bi-directional
  collision); full-duplex = separate R3/R4 directions with sequencing
  rules (a later extension, not in this contract).
- **Timeouts + P-bit parasite reset** (R1STATUS P bit, active low) for
  hung clients; failed transfers modelled explicitly (§13 "model a hung
  client and failed transfer explicitly").
- **RPC optional** — both sides detect absence (client: OSBYTE &EA;
  host: claim failure / no client).

## Consequences

- `lib/tube/` (or `targets/platform/bbc/` + client counterpart) is
  split into `tube-host` + `tube-client`; the client layer is compiled
  as a **distinct program layer** from MOS-managed clients (the
  register-access contract is layer-gated, so the two never coexist in
  one image's discipline).
- The 0006 memory model (code &C000, stack &F000-&F7FF, MOS copy
  &F800+, ZP &70-&8F) is **unchanged** for both layers; the IPC layer
  adds register access, not memory-map changes.
- UG ch10 rule preserved: **no OS calls inside event routines** on the
  SP — IPC receive inside NMI/IRQ must not call MOS (§13.2:624-626).

## Open items — Phase 0 evidence REQUIRED before implementation

(PLAN §13.2:648-662; this contract does not substitute for them)

1. Full MRM parasite-protocol extraction (MRM ~line 4388) — exact R3/R4
   handshake sequences for a claimed high-speed protocol.
2. 65tube/PiTube Direct R3/R4 behaviour (two-byte mode? NMI/IRQ on the
   Pi core?) — M7 verified client startup; high-speed protocol
   behaviour UNVERIFIED.
3. MOS claim interaction: Tube session state with a co-processor
   language session active; error-string path collision during IPC.
4. Host workspace/OSHWM interaction for a Tube-active host program
   (OSBYTE &B4 interrogation; DNFS pages 4–7).
5. Client NMI/IRQ discipline under the 0006 memory model (event-routine
   restrictions above).

## Rejected alternatives

- **(a) Amend 0006 to allow register access for all tube-6502
  programs** — rejected: it would dissolve the MOS-managed client
  discipline (read-sensitive registers, collision with MOS-owned R1/R2)
  for programs that have no reason to touch them. The two-contract,
  layer-separated model keeps 0006 absolute for MOS-managed code.
- **(b) IPC over R1/R2** — rejected: R1/R2 are MOS-owned (OSWRCH
  params/MOS commands); driving them collides with MOS. R3/R4 are the
  documented "claim the Tube" high-speed channels.
- **(c) IRQ-driven host service** — rejected for the contract: the MRM
  documents host polling ("will normally poll R1STATUS"; Q bit "not
  used"). IRQ-driven host service is an undocumented experiment.
- **(d) Implement now, decide later** — rejected: §13.2 requires the
  decision record BEFORE implementation, and the Phase 0 evidence
  (above) is not yet collected.