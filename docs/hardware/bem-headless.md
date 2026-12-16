# B-Em headless operation + capture — verified recipe

Status: **RESOLVED & VERIFIED** 2026-12-16 (emulator agent root-caused the
injection failure at step budget; director completed the resolution and all
proof runs). B-Em clone: `/home/scottmoore/Workspace/github/stardot/b-em`
(rev fb059ce). M0 impact: none — beebjit was the M0 primary and its machine
configuration was always correct. M1 impact: the B-Em half of the acceptance
matrix is unblocked.

## Pitfalls resolved (each verified this session)

1. **Model flag is `-m<N>`, not `-mx=<N>`** (main.c:274-275: `argv[c][1]=='m'`
   → `sscanf(&argv[c][2], "%i", &curmodel)`). `-mx=3` passes `"x=3"` — sscanf
   converts nothing, `curmodel` silently keeps the config value. Every
   pre-fix run used the wrong machine.
2. **Config resolution overrides the clone-local cfg.** `find_cfg_file`
   (config.c:124) finds `~/.config/b-em/b-em.cfg` (Allegro standard path) —
   the clone's `./b-em.cfg` is never reached when a user config exists. The
   user config had global **`model=12`** (BBC Master Turbo, `os=mos320`,
   65c02, internal tube). B-Em **writes config + CMOS back on exit**
   (config.c:325; cmos.bin). Evidence of the wrong machine: b-emlog.txt
   "starting emulation as model #12"; runtime &C000 == mos320.rom@0x0;
   debugger entry E364 (mos320 reset) instead of os12's &D9CD.
   **All pre-fix B-Em observations are invalid as Model-B evidence**
   (test-I FFE0 hit, E364 stepping, "-autoboot doesn't fire !Boot").
3. **Isolate B-Em state**: run with
   `HOME=/tmp/opencode/bem-home XDG_CONFIG_HOME=/tmp/opencode/bem-home/.config`
   and place a cfg at `.config/b-em/b-em.cfg` (copy of the clone cfg with
   `model=3`). Gives clean config, fresh cmos.bin, and an isolated
   b-emlog.txt (the user's log is ~495 MB — never append to it).
4. **Display**: `DISPLAY=:1` is REQUIRED — liballegro links X11, not SDL, so
   `SDL_VIDEODRIVER` is ignored; without DISPLAY B-Em exits 1 ("video:
   unable to create display"). The `dummy` driver STARVES the video-tick
   loop (free-run `c` never advances — corrects the M0-era "headless
   verified" note, which only proved debugger interaction). `offscreen` or
   `x11` both run free.
5. **cwd must be the clone root**: ROM paths are CWD-relative (mem.c:51
   `roms/os`; rom13 `dfs09` → `roms/general/dfs09.rom`; rom15 `basic2` →
   `roms/general/basic2.rom`).
6. **Debugger flow**: `printf 'exec FILE\n' | ./b-em ... -debug -sp9` with
   commands (break/c/bclear/m/q). Console EOF = auto-continue
   (debugger.c:1334-1341) — never leave EOF pending with an active
   breakpoint in a loop. **Clean exit sequence: dumps → `bclear 0` → `q`**
   (`q` sets quit and falls through to continue; an active self-loop
   breakpoint cycles hits until timeout — 1743 hits observed without
   bclear, exit 124).
7. **Input injection**: `trimnl()` (debugger.c:814-819) strips ALL trailing
   CR/LF from command lines read via fgets (console + exec files) — a
   debugger `paste *RUN X^M` loses the CR. Two working routes:
   - **`|-` escape** (debugger.c:712-745): `|-` → 0x2D & 0x1F = **0x0D (CR)**;
     quoting-safe in shell (no raw CR needed).
   - **CLI `-paste ARG`** → `debug_paste` on the argv path (no trimnl).
   Paste bytes queue via `os_paste_start` and are consumed by the first
   OSRDCH hook (6502.c:276-355; hooks armed by MOS writes to &022C-&022F,
   6502.c:783-794) — paste-before-continue is safe; the queue survives to
   the prompt reader.
8. **`-autoboot` (=150 Shift-hold; cmos.c:165 fakes the CMOS boot option)
   DOES fire the DFS !Boot chain** on the correct machine (model 3 + opt-3
   disc). The M0-era negative was the model-12 artifact.
9. **MODE 7 capture**: display RAM is the **&7C00 region** (observed stream
   at &7DBA..&7DE4; the &3C00 teletext banks are zero in mode 7).
   `m ADDR` dumps 256 B (16×16). Extract + verify with
   `tools/streamcheck.py bem CAPTURE "LINE"...` (multi-region reassembly;
   the `" :"` regex excludes breakpoint disassembly lines).

## Verified proof runs (2026-12-16, ctlA.ssd rebuilt post-D1-fix)

| Run | Route | Result |
|---|---|---|
| artifacts/m0/emulator/bem-m3-boot-1 | boot chain, first proof | stream captured & PASS; exit 124 side-effect (no bclear before q) documented |
| artifacts/m0/emulator/bem-m3-boot-2 | boot chain, clean flow | **exit 0, 2.4 s, 1 hit, stream PASS (43 B)** |
| artifacts/m0/emulator/bem-m3-paste-1/-2 | injection, quoting failures | exit 2 (shell quoting) — recorded honestly |
| artifacts/m0/emulator/bem-m3-paste-3 | CLI -paste injection | **exit 0, 2.1 s, 1 hit, stream PASS (43 B)** |

## Recipes

Isolated environment (one-time):

    mkdir -p /tmp/opencode/bem-home/.config/b-em
    sed 's/^model=.*/model=3/' <clone>/b-em.cfg > /tmp/opencode/bem-home/.config/b-em/b-em.cfg

Boot-chain capture (!Boot runs the program):

    HOME=/tmp/opencode/bem-home XDG_CONFIG_HOME=/tmp/opencode/bem-home/.config \
    DISPLAY=:1 tools/m0run.sh artifacts/m0/emulator/<run-id> 60 <clone> -- \
      sh -c 'printf "exec /tmp/opencode/beebcc-check/<cmds>.txt\n" | ./b-em -m3 -autoboot -disc <abs.ssd> -debug -sp9'

exec-file content (LF-only lines):

    break 1931
    c
    m 7C00
    m 7D00
    m 7E00
    m 7F00
    bclear 0
    q

(&1931 = CTRLOOP self-loop; adjust per fixture. Dump regions per fixture's
MODE 7 text location.)

Injection capture (typed-command scenario):

    ... ./b-em -m3 -disc <abs.ssd> -debug -sp9 -paste '*BASIC|-*RUN CTRLOOP|-'

(`|-` = CR; the leading `*BASIC` makes the route robust whether bare boot
lands at the MOS prompt or in BASIC. Verify with streamcheck.py bem.)

Timing: boot + program + dumps + clean exit ≈ 2.1–2.4 s wall (-sp9).