/* BeebCC — M2 launcher link script (LAUNCH dispatch; tools/launcher/).
 *
 * Derived from targets/platform/bbc/link.ld (the platform script stays
 * UNTOUCHED — it is not in the launcher's editable trees). The ONLY
 * structural change is the ram region: the launcher is placed ABOVE the
 * payload interval so the OSFILE op-255 payload load cannot overwrite the
 * running launcher (docs/launcher-design.md §Budget; the brief's placement
 * decision — payload load.base &1900, capacity &6300 to &7C00, launcher at
 * a declared high base).
 *
 * Declared launcher extent: &6400-&7BFF (6144 bytes). The launcher source
 * declares the same extent and the runtime refuses any payload interval
 * overlapping it ("launcher extent" refusal). The runner asserts the linked
 * sections end <= &7C00 (link overflow fails the build with lld's region
 * report — PLAN §6 linking rules, one level up from M1 PART 1).
 *
 * Base choice: the brief recommended "a high base (e.g. &7000-ish, chosen +
 * declared at build)". MEASURED at -O0 (this tree): the launcher footprint
 * is 5606 bytes (3557 non-stack + the platform 2 KiB .noinit stack) —
 * &7000 (extent 0xC00 = 3072) OVERFLOWS (lld region report, recorded);
 * &6800 (0x1400 = 5120) also overflows. &6400 (extent 0x1800 = 6144) fits
 * with 538 bytes margin. Consequence: max legitimate payload interval =
 * [&1900, &6400) = 0x4B00 (19,200) bytes — ample for the test payloads;
 * longer payloads are refused ("launcher extent"). The declared-extent
 * mechanism is unchanged from the &7000 sketch.
 *
 * Zero page: IDENTICAL portable profile — __rc0..__rc31 = &70-&8F with the
 * endpoint assert and the zero-length zp region (no spare scratch; any extra
 * zp allocation fails the link). Bootstrap caveat: the launcher's own base
 * is fixed by the boot chain (disc directory load/exec + *RUN) — it cannot
 * check itself against an outer authority; documented as a precondition in
 * launcher.c's header (same pattern as M1 PART 1, one level up).
 *
 * OUTPUT_FORMAT { TRIM(ram) }: raw image loadable by a DFS at &6400 (the
 * disc directory records LAUNCH at 0x6400:0x6400); NOLOAD sections (BSS,
 * .noinit stack) are not part of the load image.
 */

/* Imaginary (zero-page) registers — PLAN.md §6 portable profile. */
__rc0 = 0x70;
INCLUDE imag-regs.ld
ASSERT(__rc31 == 0x8F, "Inconsistent zero page map: __rc31 must be &8F.")

MEMORY {
    /* No zero page beyond __rc31: empty region by design (platform rule). */
    zp : ORIGIN = __rc31 + 1, LENGTH = 0

    /* Declared launcher extent &6400-&7BFF (see header). */
    ram (rw) : ORIGIN = 0x6400, LENGTH = 0x7C00 - 0x6400
}

REGION_ALIAS("c_readonly", ram)
REGION_ALIAS("c_writeable", ram)

SECTIONS { INCLUDE c.ld }

/* Raw image: the bytes that load at &7000. */
OUTPUT_FORMAT { TRIM(ram) }