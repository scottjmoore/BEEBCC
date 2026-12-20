# [TBD-T] V5 — OSRDCH Escape-Condition Probe: VERDICT

**Task:** Measure, on real MOS 3.20, what `OSRDCH` ($FFE0) does when an ESCAPE
condition is pending — return value (A/X/Y), Carry/V flags, keyboard-buffer
consumption, and the `&FF` bit-7 flag state — plus Escape+normal-char ordering.
Resolves the `[TBD-T] V5` flag in `docs/decisions/0015` and `docs/progress.md`
§review-wave-2 item 2.3.

**Date:** 2026-12-20 · **Primary emulator:** beebjit 0.9.8 (byte-exact RS423
capture) · **Cross-check:** B-Em v-a76c365 — **COMPLETE, all 11 lines
byte-identical** (§12).

---

## 1. Method

| Item | Value |
|---|---|
| OS ROM | MOS 3.20 Master, `mos.rom` sha256 `3ddd234beca13cef755cb7be9dbefe66511b2aec1a30f906ac8b82fdb864bb17` (byte-identical first 16KiB in B-Em `mos320.rom`) |
| Probe ROM | `tbd.rom` sha256 `3e17dadbb79ca71884e3d49da51d59b319e9800ed711f756ee0eebfc6967016e` (lang_T, type 0x42) |
| Boot disc | `tbd.ssd` sha256 `b19b5d5e9502f30934ba4e40c5202fd181a81c925b7450b89380603e4dbd1c07` |
| Boot prefix | `*FX2,0` (keyboard-only input) · `*FX3,5` (screen+RS423 output gate) |
| Entry | `*FX142,8` → `TBDT` → BRK-terminated stub |
| Injection route | **OSBYTE documented paths**: `&0F` flush, `&7C` clear-escape, `&7D` set-escape, `&8A` buffer-insert, `&99` insert-escape-as-typed, `&DC` escape-char, `&C8` protection, `&FF`/`&80 X=&FF` inspection. **Not a physical scancode** (see §7). |
| Capture | beebjit `-terminal` RS423 stream (byte-exact), `\r`-delimited lines |
| Flag capture | `PHP`/`PLA` immediately after `OSRDCH` |
| Timeout / exit | 100 s wall, 40 M-cycle cap; run ended **rc=0, clean=1** (`BBC thread exited`), 20 007 ms |

**Case-line format:** `id:cntB:flgB:A:st:X:cntA:flgA` (hex). `cntB`=keyboard-buffer
count before (`&80 X=&FF`), `flgB`=`&FF` bit7 before, `A`=OSRDCH return, `st`=status
byte after (PHP/PLA), `X`=OSRDCH X, `cntA`=buffer count after, `flgA`=`&FF` bit7 after.
Status decode: bit0=C, bit1=Z, bit2=I, bit4=B, bit5=1, bit6=V, bit7=N.

---

## 2. Full measured dataset (beebjit, clean run)

```
CTX:1B:00:00:00:0        &DC=1B &C8=00 &E5=00 &E6=00 &FF=00
1:00:01:1B:37:00:00:01   C1  escape-only, empty buffer
0:01:00:41:34:01:00:00   C0  baseline 'A', no escape
2:01:01:1B:35:01:01:01   C2  escape + buffered 'A' (ordering)
4:00:01:1B:37:00:00:01   C4  &99 insert-escape-as-typed
R:5A                     C3  &DC read-back = 5A
3:00:01:1B:37:00:00:01   C3  &DC set, OSRDCH still returns 1B
5:00:01:1B:37:00:00:01   C5  &C8 protect + &7D
6:1B:37:01:00            C6  A:st:bit7:&7C  (latch question)
7:1B:1B:01:00            C7  A1:A2:cntA:&7C (one-shot vs sticky)
```

---

## 3. C1 — THE CORE ANSWER (escape pending, empty buffer)

`1:00:01:1B:37:00:00:01`

- **A = $1B** — OSRDCH returns ESCAPE as `0x1B` in the accumulator.
- **Does NOT block.** With an empty keyboard buffer and only the escape condition
  set, OSRDCH returns immediately; no hang, no wait-for-keypress.
- **C = 1** (`st=$37`, bit0 set). Per NAUG §6.2.6, C=1 = "error/invalid" for
  OSRDCH. So the escape return is signalled as an *error* carry, yet `$1B` is
  still placed in A.
- **Buffer NOT consumed** (`cntB=00 → cntA=00`; buffer was empty, nothing taken).
- **`&FF` bit7 NOT cleared** (`flgB=01 → flgA=01`). OSRDCH leaves the escape
  condition flag set.

**Conclusion:** OSRDCH, with a pending escape and no buffered char, returns
`A=$1B, C=1` immediately and does **not** acknowledge (clear) the escape
condition. This is the measured answer to `[TBD-T] V5`.

## 4. C0 — baseline control

`0:01:00:41:34:01:00:00` — buffered `'A'`, no escape: returns `A=$41, C=0`
(`st=$34`), buffer consumed (`cntB=01 → cntA=00`), `&FF` bit7 stays 0.
Confirms the normal path is unaffected; the C=1 in escape cases is specific to
the escape condition, not a general OSRDCH state.

## 5. C2 — ordering: escape beats a buffered char

`2:01:01:1B:35:01:01:01` — escape set **and** `'A'` buffered: OSRDCH returns
`A=$1B, C=1` (`st=$35`), and the buffered `'A'` is **NOT consumed**
(`cntB=01 → cntA=01`). The escape condition pre-empts the keyboard buffer;
OSRDCH returns the escape without touching the buffer.

## 6. C3 — return is fixed $1B, not the &DC escape char

`R:5A` then `3:00:01:1B:37:00:00:01` — with `&DC` set so the escape char reads
back as `$5A`, OSRDCH still returns **`$1B`**, not `$5A`. The OSRDCH escape
return is the fixed `0x1B` code, independent of the `&DC` escape-character value.

## 7. C4 / C5 — corroborating paths

- **C4** `4:00:01:1B:37:00:00:01` — `&99` (insert escape *as-if-typed*, which
  generates a real ESCAPE event): returns `A=$1B, C=1`, bit7 set. **Agrees with
  the &7D path** — the closest-to-physical injection reproduces the same result.
- **C5** `5:00:01:1B:37:00:00:01` — `&C8` protection set + `&7D`: same result
  (`A=$1B, C=1`). Protection state does not change the OSRDCH escape return.

## 8. C6 / C7 — the latch question (crux of 0015)

The review's concern is whether OSRDCH *acknowledges* the escape. Two distinct
state elements exist: the **`&FF` bit-7 flag** and the **`&7C` clearable
condition**. C6/C7 separate them.

- **C6** `6:1B:37:01:00` — after `&7D` + ONE OSRDCH: `A=$1B, st=$37 (C=1)`,
  **`&FF` bit7 = 01 (still set)**, **`&7C` = 00 (no condition left to clear)**.
  → The two are **distinct latches**: OSRDCH's read consumes the `&7C`-style
  clearable condition while `&FF` bit7 stays sticky.
- **C7** `7:1B:1B:01:00` — buffer `'B'`, set escape, read TWICE: `A1=$1B`,
  **`A2=$1B`** (read 2 *also* returns escape), `cntA=01` (`'B'` **not consumed**),
  `&7C=00`. → **The escape is STICKY, not one-shot.** Consecutive OSRDCH reads
  both return `$1B` and never reach the buffered char.

**Combined finding:** with the escape condition set, OSRDCH returns `$1B` on
*every* read (it re-pre-empts via the sticky `&FF` bit7), never consumes the
keyboard buffer, and never clears bit7. Only `&7C` clears the condition. A
`getchar()`-style loop built on OSRDCH would therefore **loop on `0x1B`** until
something calls `&7C` — it does not self-terminate after one escape.

> **Anomaly note (resolved):** the first C6/C7 attempts produced truncated or
> missing output because a *pending escape condition drops VDU output* in the
> beebjit terminal capture. Fixed by clearing `&7C` **before** emitting each line
> (C6) / before the C7 line. The final runs are clean (`DONE` + `BBC thread
> exited`, rc=0). This is a capture artifact, not a probe bug, and is itself
> evidence that a pending escape suppresses VDU output.

---

## 9. Flag finding (C / V)

| Case | st | C | Z | Meaning |
|---|---|---|---|---|
| C0 normal 'A' | $34 | **0** | 0 | valid char |
| C1/C3/C4/C5/C6 escape | $37 | **1** | 1 | escape "error" return |
| C2 escape + buffer | $35 | **1** | 0 | escape pre-empts buffer |
| C7 (A2=$1B) | *(st not emitted)* | — | — | read 2 returned `$1B`; C expected 1 (all escape cases) but not captured in the emitted line |

- **Carry: escape ⇒ C=1, normal ⇒ C=0.** NAUG §6.2.6 documents C=0 = valid,
  C=1 = error. So MOS 3.20 treats the escape return as an *error* carry while
  still putting `$1B` in A. **`__getchar()` discards C**, so it receives `$1B`
  and treats it as an ordinary character — consistent with the review's premise.
- **Z varies** (C1 Z=1 vs C2 Z=0) but is not load-bearing here; NAUG lists Z as
  undefined for OSRDCH. V (bit6) is 0 in all measured cases.

---

## 10. Fidelity caveat & RS423 scope statement

- **`&7D` "partially simulates" a press.** `&7D` sets the escape *condition*
  without generating a keyboard ESCAPE *event*. It measures the flag/buffer state
  OSRDCH sees when the condition is set — not a literal physical scancode replay.
  A real ESC key produces the same escape condition via the ESCAPE event, so the
  measurement is representative of what `getchar()` would observe, but it is not
  a hardware keystroke.
- **`&99` (C4) is the closer-to-physical cross-check** (insert-as-typed → real
  ESCAPE event) and **agrees**: `A=$1B, C=1`. This bounds the caveat: the
  programmatic and event-driven paths give the same OSRDCH result.
- **RS423 scope.** The earlier D2 verdict ("ESC passes through as data") was the
  **RS423 input path** — a `$1B` *byte* arriving over the serial line. That is a
  different mechanism from the keyboard-derived escape *condition* measured here.
  This verdict is about the escape condition (keyboard/OSBYTE state), not RS423.
  The two must not be conflated in 0015's caveat wording.

---

## 11. Implications for `docs/decisions/0015` options

Measured facts feeding the decision:
1. OSRDCH **does** return `$1B` for a pending escape (C=1), and `__getchar`
   discards C ⇒ `$1B` reaches the caller as data. (Current behaviour.)
2. The escape condition is **sticky** (C7): OSRDCH loops on `$1B`, never clears
   `&FF` bit7, never consumes the buffer. Only `&7C` clears it.
3. The escape return is fixed `$1B`, independent of `&DC` (C3).

- **(a) `__getchar` consumes ESC and suppresses `0x1B`** — would **deviate from
  measured OSRDCH behaviour** (OSRDCH genuinely returns `$1B`; suppressing it is
  a policy choice, not what the ROM does). Not supported by this measurement.
- **(b) Keep behaviour + explicit Escape caveat (0015's RECOMMENDED)** —
  **supported.** `$1B` really does arrive as data; the caveat must now also state
  (i) C=1 on the escape return, (ii) the condition is **sticky** (a getchar loop
  repeats `$1B` until `&7C`), and (iii) the mechanism is `&FF` bit7 via
  `&7D`/`&7C` — **not** the review's "&7E" (which is not a documented mechanism).
- **(c) Opt-in escape API (evidence-gated)** — the measurement shows a naive
  `&FF` bit-7 read is **not** a reliable "escape pending" indicator *after* an
  OSRDCH (bit7 stays set). Any `__bbc_escape_pending()` must either use `&7C`
  (clear-and-report) or track state itself. Worth noting if (c) is ever pursued.

**Net:** the measurement confirms 0015 option **(b)** as the behaviour-preserving
choice, and supplies the precise caveat text (sticky condition, C=1, `&FF` bit7
not `&7E`, RS423-vs-keyboard scope). Any behaviour change would be a NEW ADR.

---

## 12. B-Em cross-check — COMPLETE, CONFIRMS all beebjit findings

**Run:** B-Em v-a76c365, binary sha256 `0dcca4ba…`, Master + MOS 3.20
(`mos320.rom`, first 16KiB `3ddd234b…` — byte-identical to beebjit `mos.rom`),
same `tbd.rom` / `tbd.ssd`. rc=0, 11 674 ms, BRK trap stopped at `8308` (end of
lang_T). Capture via `-debug` screen dump (`m 7C00..7F00`, MODE-7 page).

**Result — all 11 data lines byte-identical to the beebjit capture:**

```
CTX:1B:00:00:00:0
1:00:01:1B:37:00:00:01   C1
0:01:00:41:34:01:00:00   C0
2:01:01:1B:35:01:01:01   C2
4:00:01:1B:37:00:00:01   C4
R:5A                     C3 &DC read-back
3:00:01:1B:37:00:00:01   C3
5:00:01:1B:37:00:00:01   C5
6:1B:37:01:00            C6
7:1B:1B:01:00            C7
DONE
```

Verified programmatically: each expected line is a **contiguous byte-match** in
the reconstructed screen buffer (`ALL 11 LINES PRESENT: True`).

**Capture caveat:** the B-Em `-debug` screen dump is **lossy** (drops CR/NUL
control chars; lines wrap across 16-byte dump rows) and is **supplementary
evidence only** per the capture rules. The **primary** evidence remains the
byte-exact beebjit RS423 stream (§2, `runs/tbd/log.txt`). The cross-check's
value here is that both emulators run the **same** MOS 3.20 OS and produce
**identical** OSRDCH/OSBYTE results — ruling out an emulator-specific artifact
in the primary measurement.

**Artifacts:** `bem/runs/tbd-bem/{meta.txt,stdout.txt,b-emlog.txt,cmds.txt,
screen-reconstructed.txt,repro.txt}`, `bem/cfg-tbd.cfg`.

**Repro (B-Em):**
```sh
(cd '/home/scottmoore/AI/Projects/BEEBCC/build/upstream/b-em' && \
 printf 'exec %s\n' '.../bem/runs/tbd-bem/cmds.txt' | \
 env HOME=/tmp/opencode/bem-tbd-home XDG_CONFIG_HOME=/tmp/opencode/bem-tbd-home/.config \
     DISPLAY=:1 timeout 45 ./b-em -m10 -autoboot \
 -disc '.../discs/tbd.ssd' -cfg '.../bem/cfg-tbd.cfg' \
 -log '.../bem/runs/tbd-bem/b-emlog.txt' -debug -sp9 \
 > '.../bem/runs/tbd-bem/stdout.txt' 2>&1)
```

---

## 13. Reproduction commands

**Build the probe ROM:**
```sh
sh /home/scottmoore/AI/Projects/BEEBCC/artifacts/wp2/tbd-t/build.sh
```

**Run (beebjit, byte-exact capture):**
```sh
sh /home/scottmoore/AI/Projects/BEEBCC/artifacts/wp2/tbd-t/run.sh tbd
```

**Exact emulator invocation (from `runs/tbd/meta.txt`):**
```sh
(cd '/home/scottmoore/AI/Projects/BEEBCC/build/upstream/beebjit' && \
 timeout 100 ./beebjit -master -rom 8 \
 '/home/scottmoore/AI/Projects/BEEBCC/artifacts/wp2/tbd-t/tbd.rom' \
 -headless -terminal -autoboot \
 -disc0 '/home/scottmoore/AI/Projects/BEEBCC/artifacts/wp2/tbd-t/discs/tbd.ssd' \
 -cycles 40000000) \
 > '/home/scottmoore/AI/Projects/BEEBCC/artifacts/wp2/tbd-t/runs/tbd/log.txt' 2>&1
```

Run artifacts: `runs/tbd/log.txt` (byte-exact stream), `runs/tbd/meta.txt`
(emulator+version, ROM/disc/binary hashes, flags, injection route, timeout,
exit status, timing, full repro command).

---

## 14. Anomalies & run integrity

- **Run status:** rc=0, `clean=1` (`BBC thread exited` present), `DONE` marker
  present, 20 007 ms, well under the 100 s timeout and 40 M-cycle cap. **PASS.**
- **VDU-drop artifact (resolved):** pending escape suppresses VDU output in the
  capture; fixed by clearing `&7C` before emit. Final dataset is complete.
- **No self-loop / BRK-terminate:** stub terminates via BRK trap; no case hung.
- **No skipped case reported as pass:** all of C0–C7 emitted and decoded.
- **ROMs/emulators referenced by path only**, outside version control; nothing
  committed.