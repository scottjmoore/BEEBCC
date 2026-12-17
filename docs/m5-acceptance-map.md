# M5 Acceptance Map — Master 128 (fill per dispatch; evidence-not-claims)

Close gate: every row CLOSED with recorded evidence (or explicitly
PARTIAL/OPEN with reason) before QA#11. §9 discipline: timeout/crash/
missing = FAILED; skipped ≠ pass; unavailable ≠ pass; PARTIALs recorded.
OWNER DIRECTIVE 2026-12-17: M5 MUST NOT CLOSE until the owner has
tested a compiler-produced ADFS disc image on a real Master 128 machine
(row 9 + the close record carry this gate; QA#11 audits the artifacts
that enable it).

| # | Deliverable | Evidence (fill per dispatch) | Status |
|---|---|---|---|
| 1 | master128 manifest + explicit NMOS-subset instruction list; backend emission checked (§2 prose); HAZEL/ANDY excluded from allocator; MOS 3.20 ROM ids + hashes recorded | M5-1: manifest.txt (109 L, cpu.list NMOS allowlist, ROM sha prefixes, HAZEL/ANDY excluded, LYNNE/sideways declared); check-manifest PASS; backend emission MEASURED (NMOS 6502 default); MOS 3.20 ZP+&1900 validated (E1 "42 x1") | CLOSED |
| 2 | CLI: -mtarget=master128 supported (M4 rejection flipped), -mshadow, mode validation, CPU-derived (no escape hatch), ADFS-default packaging (D2) | M5-1: driver flips M4-1 leg-C rejection; CLI acceptance verified (master128 .ssd set, -mshadow, rejections explained, model-b regression); M4-1 stale case inverted to flip-guard (RC=0 PASS). ADFS-default packaging = M5-4b (D10) — OPEN | PARTIAL |
| 3 | Flat Model-B-compatible code builds + runs on BOTH emulators (beebjit -master + B-Em model_10 / -m10); 65C12 qualification: short-branch range + NMOS fallback individually tested (D8) | M5-1: E1 beebjit -master Hello x1/QUAL OK x1/FAIL x0/42 x1; E2 B-Em -m10 Hello x1/QUAL OK x1/FAIL x0; short-branch d0 80/d0 7f + NMOS-fallback fixtures; runner PASS (24/0); 42-check asymmetry recorded (beebjit-only) | CLOSED |
| 4 | Sideways discovery: OSBYTE &44/&45; missing/occupied/non-contiguous banks tested; owner allocation respected (notes 3) | M5-2 records | OPEN |
| 5 | Sideways API boundary tests: zero length, final byte, 16 KiB crossing, rejected overflow, restoration after errors (notes 5) | M5-2 records | OPEN |
| 6 | *SRDATA vs *SRROM distinction + OSWORD &42 mapping established EXPERIMENTALLY before API exposure (notes 4) | M5-2 records | OPEN |
| 7 | Shadow screen: LYNNE &3000-&7FFF distinct patterns; CRTC-display vs CPU/MOS-VDU separation verified independently; switching routine + callees + stack + data + interrupts accessible through the transition (notes 2) | M5-3: RUNNER PASS (exit 0, legs 0/A/B/C/D/E green, run m53-dev-20261217T184045Z); separation proven on BOTH emulators (PG/DP/XR/VD/RS pass; &3000 CPU-view restores A5^i/5A^i); agreement diff AGREE (beebjit + B-Em ACCCON baseline &18); switching constraint enforced (symbols < &3000, no TRB/TSB, zp empty, __rc31=8f); recon §7-4/§7-5 closed. CRTC pixel-level proof deferred M5-5 (no headless video dump) — recorded. lib/src/bbc-shadow.c + shadow.h + run-m5-3.sh + fixtures. | CLOSED |
| 8 | MOS calls still work after shadow restoration (§8:199) | M5-3: post-restoration verdict via MOS services + beebjit 42-after-exit (PRINT 6*7 -> 42); MOS healthy confirmed both emulators. | CLOSED |
| 9 | ADFS builder: L format (655,360 B) .adl read-back on beebjit + B-Em; gw acorn.adfs.640 + HXC conformance; !Boot boots the demo (D10); S/M = stretch recorded | M5-4a: builder 9/9 PASS (golden L sha 31d80c85… DIRECTOR-REPRODUCED byte-identical; determinism ×2; S/M/L matrix 163840/327680/655360; phys skew9/7 ARM conformance + data fidelity; negatives). B-Em -m10 native .adl load PASS (ADFS-L 80t DD interleaved 16×256). beebjit container accepted, boot read-back UNAVAILABLE (emulator gap: !Boot non-execution — control-proven: DFS+M5-1 E1 pass same invocation, real MasterWelcome silent, bootopt 0-3 silent). gw companion diskdefs (interleave 9) documented, NOT gw-live-tested (owner gw run = verification). HARDWARE-TEST.md close-gate doc done. S/M structural only. **OWNER HARDWARE TEST = CLOSE GATE (pending).** | PARTIAL |
| 10 | Demo: >32 KiB combined assets, checksummed read-back, keyboard/screen/disk verified afterwards; MODE 2; dual-emulator; streamcheck (D6/notes 6) | M5-5 records | OPEN |
| 11 | Suite v4 integration: 5 m5 legs green with --jobs parallel; B-Em HOME provisioning gate held; -fast guest-layer gate respected (D7) + QA#11 close audit | M5-5/QA#11 records | OPEN |