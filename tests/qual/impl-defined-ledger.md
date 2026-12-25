# BeebCC implementation-defined ledger — M9.2 (2026-12-24)

Plan §5 M9.2 (Conversion rule): "Keep out-of-range signed conversions in
the implementation-defined ledger until the contract is fixed." Plan §5
M9.2 (Shifts rule): "Treat negative signed right shift as
implementation-defined in this profile."

These cases are EXCLUDED from the numerical corpus (corpus30.json
`cases`) and from the target execution stream. They are recorded here
with their classification; the evaluator (`evaluator.py --ledger`)
re-classifies them on every `run-qual-eval.sh` invocation (startup gate
3) — a classification drift fails the leg. Machine-readable mirror:
`corpus30.json` → `ledger_cases`.

Status: **open — pending contract fix.** No BeebCC decision record fixes
out-of-range signed conversion or negative signed right-shift semantics
yet; until one exists, these values are NOT guessed, NOT asserted, and
NOT counted as passes or failures.

| ID | Expression | Class | Reason |
|---|---|---|---|
| LD1 | `(int16_t)65535u` | implementation-defined | Out-of-range signed conversion (65535 → int16_t range [-32768, 32767]). |
| LD2 | `(int16_t)-1 >> 1` | implementation-defined | Negative signed right shift (arithmetic vs logical) — implementation-defined in this profile. |
| LD3 | `(int8_t)200` | implementation-defined | Out-of-range signed conversion (200 → signed char range [-128, 127]). |
| LD4 | `(int16_t)32767 + 1` | undefined (C99) | Signed overflow: 32768 not representable in int16_t. UB — excluded from the numerical oracle; host counterexample h4 class. |
| LD5 | `(uint8_t)200 * (uint8_t)200` | undefined (C99) | Acceptance deck item 10 ORIGINAL: both operands promote to signed int (16-bit); 40000 unrepresentable. Excluded; widened alternative corpus case C5 `(int32_t)((int32_t)200*(int32_t)200)` = 40000 tested instead. Host counterexample h5 class (host int32 gives 65025 for the u8×u8 variant). |
| LD6 | `(int16_t)-32768 / -1` | undefined (C99) | Unrepresentable signed quotient (INT16_MIN / -1 = 32768). Excluded by rule (Division: "exclude ... unrepresentable signed quotients"). |

Contract-fix candidates (for the director/decision record — NOT decided
here): two's-complement wrap for out-of-range signed conversions (what
the pinned clang currently emits) vs. saturation vs. diagnostic;
arithmetic (sign-preserving) right shift for negative signed values.
Whatever is fixed must land in SPEC.md + ABI.md with target measurements
before these ledger entries can become oracle cases.