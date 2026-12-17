# M5-4 HARDWARE TEST — owner close-gate procedure (real Master 128)

Artifacts from `tools/mkadfs.py build` (deterministic; golden sha256 in
`tests/m5/adfs/golden-sha256.txt`):

| File | Container | Consumers |
|---|---|---|
| `demo.adl` | universal logical (655,360 B L format) | beebjit, B-Em, HXC/Gotek firmware |
| `demo-gw.img` | byte-identical (gw 1.22 IMG layout == .adl) | Greaseweazle physical write |

Layout facts (evidence in docs/m5-plan.md D10 + this repo's recon):
.adl = track-major sides alternating, (track*2+side)*4096 + sector*256;
logical sector numbering side-major (side 0 = sectors 0..1279 on L).

## 1. Greaseweazle write (gw 1.22 — measured locally 2026-12-17)

Format family (gw `data/diskdefs_acorn.cfg`, prefix `acorn.`):
`adfs.160` (40x1x16x256), `adfs.320` (80x1), `adfs.640` (80x2x16x256,
ibm.mfm, gap3=57, rate=250 kbit/s), plus `adfs.800/.1600` (Archimedes)
and `dfs.ss/.ss80/.ds/.ds80` (FM, rate=125, cskew=3). gw 1.22 has NO
`--rate` option (rate comes from the format definition); write syntax:

    gw write --format=acorn.adfs.640 demo-gw.img

Verify is ON by default (`--no-verify` disables). **Interleave caveat:**
the gw `adfs.*` defs carry no `interleave` parameter → default
interleave=1 → gw writes Acorn NON-interleaved. Real Acorn media is
interleaved (ARM table: offset 7; Master 128 *FORMAT skew: 9 — ARM
:8265 "Sector skew is now 4 (it was 9 in the Master 128)"). A
non-interleaved write is usually still readable (ADFS retries) but is
slower and closer to the WD1770 timing limit. For native-equivalent
physical writing, use the companion diskdefs (interleave = Master 128
value 9):

    # acorn-master128.diskdefs — pass with --diskdefs=
    prefix: acorn.
    disk adfs.640-m128
        cyls = 80
        heads = 2
        tracks * ibm.mfm
            secs = 16
            bps = 256
            gap3 = 57
            interleave = 9
            id = 0
            rate = 250
        end
    end

    gw write --diskdefs=acorn-master128.diskdefs --format=acorn.adfs.640-m128 demo-gw.img

Media: DD 5.25" (MFM), 40- or 80-track drive as configured; the Master
drive is 80-track DS.

## 2. Gotek / HXC (.adl)

HXC/Gotek firmware reads Acorn `*.ADL` natively (web-verified
2026-12-17, recorded in docs/m5-plan.md D10; flashfloppy "acorn"
config). Copy `demo.adl` to the Gotek's USB media (root or the
configured directory per your HXC config), select it as drive :4
(drive 0 side 0) on the Master, and boot. No conversion needed — the
Gotek applies its own Acorn physical format/interleave internally.

## 3. Expected on-screen result (real Master 128)

With the M5-4a fixture disc (`--boot '*CAT'`, entries !Boot + HELLO):

1. Power on holding SHIFT (or Shift-Break after boot). MOS resets;
   ADFS (ROM slot &0D, Advanced DFS 1.50) reads the disc boot option
   (sector 1 &FD = 3) and executes the root-directory `!Boot` file as
   a command sequence (ARM :7932: "Software should always have an
   auto-boot file which sets the language and screen mode... (The
   machine may NOT be in Mode 7 or in BASIC at disk Boot-up)").
2. Expected screen: the catalogue listing — disc title "BEEBCC M54",
   entries `!Boot` (R L) and `HELLO` (R L), then the BASIC prompt
   (*BASIC semantics per the boot command file).
3. Manual checks: `*CAT` shows the same listing; `*INFO` reports free
   space (first free sector 9 on the fixture); `LOAD HELLO 1900` +
   `CALL &1900` runs the fixture payload.

With the M5-5 demo disc (`examples/master128/` — one-command pipeline:
`python3 driver/beebcc.py -mtarget=master128 -mmode=2 -mshadow -O2
examples/master128/demo.c -o demo.adl` -> `demo.adl` 655,360 B L format +
byte-identical `demo-gw.img`): !Boot (`*ADFS *BASIC MODE 2 *RUN DEMO`)
sets MODE 2 and runs the demo. Expected on-screen result (single-line
stream, MODE 2 teletext — mirrors the emulator captures in
tests/m5/run-m5-5.sh leg C/D):

    <<<BC-START>>> M5-5 DEMO CK 00 C=3D6B E=3D6B V=O CK 01 C=3EDF E=3EDF
    V=O ... CK 13 C=3D07 E=3D07 V=O M5-5 CK=14 M5-5 KB=O M5-5 SH=O
    M5-5 DK=O M5-5 ALL=O <<<BC-END>>>

i.e. all 20 asset-block checksums compare (33,280 B > 32 KiB combined),
then `CK=14` (20/20 blocks OK, hex), `KB=O` (keyboard escape-simulation
route), `SH=O` (shadow-screen separation), `DK=O` (catalogue/delete disk
ops), `ALL=O`. The demo also WRITES the 20 asset files at runtime
(`*CAT` after the demo shows ASSET00..ASSET18 — ASSET19 deleted by the
demo's disk section), so the disc image changes after the run (owner
note: keep a writable copy for repeat tests). After the demo returns,
MOS stays healthy: the next command (`*CAT`, cursor + prompt) completes.
Real-hardware deltas vs the emulator legs (recorded M5-5 measurements):
the owner test is the D10 close gate for ADFS !Boot auto-execution + the
physical write path (gw interleave caveat §1 applies). Emulator evidence:
beebjit two-stage ADFS (full stream, leg C of tests/m5/run-m5-5.sh) +
B-Em native .adl load + B-Em DFS run of the same binary (leg D). B-Em
ADFS !Boot EXECUTION is NOT emulatable on current B-Em (measured: -debug +
ADFS-disc boot = BRK at 0100 incl. MasterWelcome control; native boot
leaves no execution evidence) — findings F1-F3 recorded in the runner;
real-media !Boot verification is owner-hardware-only.

## 4. Failure triage

- "Disc error" / no catalogue: image corrupted in transfer — re-copy;
  compare sha256 against golden-sha256.txt.
- Boot hangs / retries on gw-written disc: interleave — rewrite with
  the companion diskdefs (section 1).
- Emulator cross-checks (no hardware): beebjit `-master` leg and B-Em
  `-m10` leg in tests/m5/run-m5-4.sh; .adl is the same file both read.
