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
| 1 | master128 manifest + explicit NMOS-subset instruction list; backend emission checked (§2 prose); HAZEL/ANDY excluded from allocator; MOS 3.20 ROM ids + hashes recorded | M5-1 records | OPEN |
| 2 | CLI: -mtarget=master128 supported (M4 rejection flipped), -mshadow, mode validation, CPU-derived (no escape hatch), ADFS-default packaging (D2) | M5-1/M5-4 records | OPEN |
| 3 | Flat Model-B-compatible code builds + runs on BOTH emulators (beebjit -master + B-Em model_10 / -m10); 65C12 qualification: short-branch range + NMOS fallback individually tested (D8) | M5-1 records | OPEN |
| 4 | Sideways discovery: OSBYTE &44/&45; missing/occupied/non-contiguous banks tested; owner allocation respected (notes 3) | M5-2 records | OPEN |
| 5 | Sideways API boundary tests: zero length, final byte, 16 KiB crossing, rejected overflow, restoration after errors (notes 5) | M5-2 records | OPEN |
| 6 | *SRDATA vs *SRROM distinction + OSWORD &42 mapping established EXPERIMENTALLY before API exposure (notes 4) | M5-2 records | OPEN |
| 7 | Shadow screen: LYNNE &3000-&7FFF distinct patterns; CRTC-display vs CPU/MOS-VDU separation verified independently; switching routine + callees + stack + data + interrupts accessible through the transition (notes 2) | M5-3 records | OPEN |
| 8 | MOS calls still work after shadow restoration (§8:199) | M5-3 records | OPEN |
| 9 | ADFS builder: L format (655,360 B) .adl read-back on beebjit + B-Em; gw acorn.adfs.640 + HXC conformance; !Boot boots the demo (D10); S/M = stretch recorded | M5-4 records | OPEN |
| 10 | Demo: >32 KiB combined assets, checksummed read-back, keyboard/screen/disk verified afterwards; MODE 2; dual-emulator; streamcheck (D6/notes 6) | M5-5 records | OPEN |
| 11 | Suite v4 integration: 5 m5 legs green with --jobs parallel; B-Em HOME provisioning gate held; -fast guest-layer gate respected (D7) + QA#11 close audit | M5-5/QA#11 records | OPEN |