/* BeebCC M2 — enum layout CONTROL TU (freeze-prep P3; ABI §1 enum
 * representation row). Compile-time size proofs via the negative-array
 * canary: `char chk[(sizeof(enum EN)==N) ? 1 : -1];` — a WRONG size
 * makes the array size negative = compile error; a RIGHT size compiles.
 * The runner (tests/m2/run-m2-enum.sh) compiles this TU four ways and
 * records each outcome:
 *
 *   CTRL_CASE=1  default flags,        size==1 canary — MUST COMPILE
 *                (proves the default IS the short-enums behavior: small
 *                enums are 1 byte; the default is NOT visible in clang.cfg
 *                nor on the -v cc1 line — compiler defaults leave no flag
 *                trace, so the canary matrix is the proof)
 *   CTRL_CASE=2  -fno-short-enums,     size==2 canary — MUST COMPILE
 *                (the flag changes small-enum layout to 2 bytes = the
 *                target's 16-bit int)
 *   CTRL_CASE=3  -fno-short-enums,     size==1 canary — MUST FAIL
 *                (negative control: the flag demonstrably changes the
 *                layout; a "pass" here would mean the flag is inert)
 *   CTRL_CASE=4  default flags,        size==2 canary — MUST FAIL
 *                (negative control, reverse direction: the default is
 *                demonstrably NOT the 2-byte layout)
 *
 * Cases 3/4 are EXPECTED-FAIL controls: the runner records their compile
 * errors as PASS-of-the-control (the failure IS the evidence) and never
 * counts them as runner failures.
 *
 * Host-side discovery behind the matrix (throwaway compiles, recorded in
 * the runner summary): default — {0..3}/{ -1,0,1 }/{0,255}=1 B,
 * {0,256}/{-300,300}/{0,65535}=2 B, {0,65536}/full-int-range=4 B;
 * -fno-short-enums — small enums 2 B, >16-bit values 4 B.
 */

#if CTRL_CASE == 1
/* default + size1 — MUST COMPILE */
enum E1 { A1, B1, C1, D1 };
enum E2 { A2 = -1, B2 = 0, C2 = 1 };
enum E3 { A3 = 0, B3 = 255 };
char ctrl1[(sizeof(enum E1) == 1) ? 1 : -1];
char ctrl2[(sizeof(enum E2) == 1) ? 1 : -1];
char ctrl3[(sizeof(enum E3) == 1) ? 1 : -1];

#elif CTRL_CASE == 2
/* -fno-short-enums + size2 — MUST COMPILE */
enum E1 { A1, B1, C1, D1 };
char ctrl1[(sizeof(enum E1) == 2) ? 1 : -1];

#elif CTRL_CASE == 3
/* -fno-short-enums + size1 — MUST FAIL (negative control) */
enum E1 { A1, B1, C1, D1 };
char ctrl1[(sizeof(enum E1) == 1) ? 1 : -1];

#elif CTRL_CASE == 4
/* default + size2 — MUST FAIL (negative control) */
enum E1 { A1, B1, C1, D1 };
char ctrl1[(sizeof(enum E1) == 2) ? 1 : -1];

#else
#error "CTRL_CASE must be 1..4"
#endif