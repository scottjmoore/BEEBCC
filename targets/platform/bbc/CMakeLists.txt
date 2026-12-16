# BeebCC — smallest BBC Micro platform (PLAN.md §4.2, §6).
#
# COMPLETE: produces whole loadable images; link.ld must be present (the
#   SDK installs it automatically for COMPLETE platforms).
# HOSTED:   uses the implemented C library fragment from the common parent
#   (putchar/stdio/stdlib reachable; the freestanding core is unaffected).
# PARENT common: builds on the shared crt0/libc/ldscript pieces.
#
# crt0 choice (provisional; M1 fixes the launch/return contract):
#   common-init-stack   soft stack pointer from __stack (stack.S)
#   common-copy-data    initialised-data copy (subsumes common-copy-zp-data
#                       via merge_libraries in common/crt0/CMakeLists.txt)
#   common-zero-bss     BSS clearing
#   common-exit-return  __after_main -> finalise -> return from _start
#                       (cx16 precedent; suits a JSR-entered program)
# The compiler emits references to __do_copy_data / __do_zero_bss /
# __do_init_stack only as a program needs them, so merged crt0 members are
# pulled in on demand (verified on sim, artifacts/m0/platform-build.txt).

platform(bbc COMPLETE HOSTED PARENT common)

if(NOT CMAKE_CROSSCOMPILING)
  return()
endif()

add_platform_library(bbc-crt0)
merge_libraries(bbc-crt0
  common-init-stack
  common-copy-data
  common-zero-bss
  common-exit-return
)

# Platform sources: MOS wrappers (oswrch/osnewl), the software stack, and
# the M1 startup addition (cld, .init.050 — pulled in deterministically via
# -Wl,-u,__bbc_crt0_init in clang.cfg).
add_platform_library(bbc-c
  putchar.c
  bbc.S
  stack.S
  crt0.S
)
target_include_directories(bbc-c SYSTEM BEFORE PUBLIC .)

# Public MOS bindings (PLAN.md §5 program: #include <bbc/mos.h>). The SDK's
# native mechanism (cf. cpm65's cpm.h) installs platform headers under
# mos-platform/bbc/include, which mos-bbc.cfg already puts on -isystem.
# Explicit DESTINATION keeps the bbc/ subdirectory (TYPE INCLUDE alone would
# preserve the source's include/ prefix and double the directory).
install(FILES include/bbc/mos.h
        DESTINATION ${CMAKE_INSTALL_INCLUDEDIR}/bbc)