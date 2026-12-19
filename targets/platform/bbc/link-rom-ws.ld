/* BeebCC — BBC Micro linker script, ROM PROFILE + EPROM-SAFE WORKSPACE
 * (decision 0016 option (a), owner 2026-12-19; external review wave 3
 * item 4). Sibling of link-rom.ld (§13.3 Phase 1; decision 0012 §4): SAME
 * ROM-window layout for the ROM-resident payload, but the WRITABLE
 * sections' VMAs move to a main-RAM workspace entirely below the window —
 * the image itself then carries only ROM-resident bytes and works in an
 * EPROM/socket (a read-only &8000-&BFFF page). The driver stages THIS file
 * as link.ld only with -mrom-workspace=<base>:<size>; without the flag it
 * stages link-rom.ld (own-page layout — writable sections share the window,
 * SIDEWAYS RAM only, decision 0014 edge case) and warns loudly.
 *
 * Why two scripts and not one parameterised one: lld rejects overlapping
 * MEMORY regions, so the default layout cannot alias c_writeable to a
 * region coinciding with ram (measured 2026-12-19: "section .text virtual
 * address range overlaps with .bss"). The workspace variant keeps the two
 * pools disjoint by construction (window vs main RAM below &8000).
 *
 * Everything else matches link-rom.ld: the driver passes
 * --defsym=__bbc_load_base / __bbc_display_ceiling (window geometry) AND
 * --defsym=__bbc_ramws_base / __bbc_ramws_size (the workspace, from the
 * flag); the platform wrapper's -Tlink.ld resolves to this staged file.
 * crt0 needs NO change: c.ld already splits .data VMA (c_writeable) from
 * LMA (AT>c_readonly), and __copy_data memcpy's
 * (__data_start, __data_load_start, __data_size) at startup — with the
 * split the copy becomes real (own-page: LMA == VMA, trivially satisfied).
 *
 * WORKSPACE CONTRACT (0016): collision with host/MOS main-RAM usage is
 * the DEPLOYER's responsibility, not the tool's guess — the driver
 * validates only the bounds (entirely below &8000, above &100, size
 * floor) and the link fails loudly if the workspace cannot hold
 * .data-VMA/.bss/.noinit (§6:153 overflow diagnostics).
 */

/* Payload base: driver --defsym override (0x8000 + header end); default =
 * 16-byte-header assumption for direct clang use. */
PROVIDE(__bbc_load_base = 0x8010);

/* ROM-window end (exclusive): driver --defsym override (0xC000); default
 * matches (the image maps &8000-&BFFF = 16KB). */
PROVIDE(__bbc_display_ceiling = 0xC000);

/* Workspace bounds: driver --defsym overrides from -mrom-workspace=<base>:
 * <size>; defaults here are a 0x4000/&1000 illustrative pair for direct
 * clang use (the driver ALWAYS overrides — the defaults never apply on
 * driver links, as with the window defsyms above). */
PROVIDE(__bbc_ramws_base = 0x4000);
PROVIDE(__bbc_ramws_size = 0x1000);

/* Imaginary (zero-page) registers — PLAN.md §6 portable profile (unchanged
 * from link.ld): __rc0..__rc31 at &70-&8F with the endpoint assert. */
__rc0 = 0x70;
INCLUDE imag-regs.ld
ASSERT(__rc31 == 0x8F, "Inconsistent zero page map: __rc31 must be &8F.")

MEMORY {
    /* No zero page beyond __rc31: empty region by design (as link.ld). */
    zp : ORIGIN = __rc31 + 1, LENGTH = 0

    /* The ROM window interval: __bbc_load_base..__bbc_display_ceiling
     * exclusive. The ROM-resident payload (.text/.rodata + the .data
     * initializers' LMA) must fit between the header end and &C000;
     * overflow fails the link with the failing region + excess bytes (lld,
     * §6:153 discipline — the driver surfaces it; mkrom.py re-checks the
     * final extent at the read-back gate). */
    ram (rw) : ORIGIN = __bbc_load_base, LENGTH = __bbc_display_ceiling - __bbc_load_base

    /* The EPROM-safe workspace: .data VMAs, .bss, and the .noinit software
     * stack live here (main RAM, entirely below the window — the driver
     * validates the bounds). Disjoint from ram by construction. */
    ramws (rw) : ORIGIN = __bbc_ramws_base, LENGTH = __bbc_ramws_size
}

REGION_ALIAS("c_readonly", ram)
REGION_ALIAS("c_writeable", ramws)

SECTIONS { INCLUDE c.ld }

/* Raw payload image: the ROM-RESIDENT bytes that follow the NAUG §17.1
 * header at __bbc_load_base — .text/.rodata + the .data initializers
 * (their LMA). TRIM(ram) trims to the used extent; the workspace-resident
 * sections (.data VMA / .bss / .noinit stack) are NOT part of the image.
 * mkrom.py prepends the header and pads to 16KB (0xFF, blank-EPROM). */
OUTPUT_FORMAT { TRIM(ram) }
