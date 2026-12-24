#!/usr/bin/env python3
"""BeebCC M9.1 — CPU execution adapter (py65 1.2.0, NMOS 6502 model).

Reproduces the Appendix A method on a CPU model ONLY (evidence level C —
this does NOT execute MOS, prove machine behaviour or measure real
cycles; the machine route is tests/qual/run-machine.sh, recorded
separately and never conflated with these results).

Contract (pre-declared diagnostics — tests/qual/README.md):
  COMPLETE                        PC reached the recorded __after_main
                                  boundary (documented termination point)
  BRK executed at &PC             opcode $00 reached
  UNRECOGNISED call at &PC        PC entered the MOS region (&F000+)
                                  other than the trapped &FFEE (OSWRCH)
  ILLEGAL opcode &OP at &PC       py65-unimplemented (NMOS-illegal) opcode
  VECTOR-FETCH at &PC             PC fetched an interrupt/reset vector
                                  (&FFFA/&FFFC/&FFFE) — contract violation
  STEP-LIMIT exhausted (N) — completion missing
                                  N steps ran without reaching the
                                  boundary (default 200,000)

Method:
  * bounded memory: fixed 64 KiB flat model, zero-initialised; the raw
    image is loaded at the manifest load base (&1900 default).
  * NMOS MPU: py65.devices.mpu6502 (the 65C02 model is a separate
    module and is never used here — model-b is NMOS-only, PLAN §2).
  * PC starts at the load base; py65 reset state: SP=$FF, A=X=Y=0,
    flags BREAK|UNUSED (D=0 — matches the platform contract).
  * OSWRCH trap: on entry to &FFEE, capture A (the character), then
    simulate RTS — pop the saved word from the hardware stack and add 1
    (py65 stPopWord semantics; identical to JSR/RTS push/pop).
  * stop when PC reaches the __after_main address supplied by the
    runner (the runner reads it from the linked ELF with the pinned
    llvm-nm and asserts the symbol exists exactly once).

Output: one JSON line on stdout:
  {"status": ..., "captured_hex": ..., "steps": N, "cycles": N}
Exit codes: 0 COMPLETE, 2 any declared failure status, 3 adapter
environment unavailable (e.g. py65 not importable).
"""

import json
import sys

OSWRCH = 0xFFEE
MOS_REGION_LO = 0xF000
VECTOR_NMI, VECTOR_RESET, VECTOR_IRQ = 0xFFFA, 0xFFFC, 0xFFFE


def run(bin_path, load, after_main, limit):
    try:
        from py65.devices.mpu6502 import MPU
    except ImportError as e:
        print("adapter: py65 unavailable (%s) — run via the prepared "
              "venv (tests/qual/README.md 'py65 route')" % e, file=sys.stderr)
        return 3, None

    with open(bin_path, "rb") as fh:
        data = fh.read()
    if load + len(data) > 0x10000:
        print("adapter: image does not fit at load base &%04X" % load,
              file=sys.stderr)
        return 2, {"status": "ILLEGAL", "captured_hex": "", "steps": 0,
                   "cycles": 0}

    mem = [0] * 0x10000          # bounded: fixed 64 KiB flat model
    mem[load:load + len(data)] = data
    mpu = MPU(mem, pc=load)
    # NMOS-illegal set per py65's own classification (mpu6502 module).
    illegal = {i for i, f in enumerate(mpu.instruct)
               if f is MPU.inst_not_implemented}

    captured = bytearray()
    steps = 0
    status = None
    while True:
        pc = mpu.pc
        if pc == after_main:
            status = "COMPLETE"
            break
        if pc == OSWRCH:
            captured.append(mpu.a & 0xFF)
            mpu.pc = (mpu.stPopWord() + 1) & 0xFFFF   # simulate RTS
            continue
        if pc in (VECTOR_NMI, VECTOR_RESET, VECTOR_IRQ):
            status = "VECTOR-FETCH at &%04X" % pc
            break
        if pc >= MOS_REGION_LO:
            status = "UNRECOGNISED call at &%04X" % pc
            break
        op = mem[pc]
        if op == 0x00:
            status = "BRK executed at &%04X" % pc
            break
        if op in illegal:
            status = "ILLEGAL opcode &%02X at &%04X" % (op, pc)
            break
        if steps >= limit:
            status = "STEP-LIMIT exhausted (%d) — completion missing" % limit
            break
        mpu.step()
        steps += 1

    result = {"status": status, "captured_hex": captured.hex(),
              "steps": steps, "cycles": mpu.processorCycles}
    return (0 if status == "COMPLETE" else 2), result


def hexaddr(x):
    """Accept both 0xHEX (driver/runner form) and bare HEX (llvm-nm form,
    e.g. 00001913 — leading zeros must NOT be read as octal)."""
    x = x.strip()
    if x[:2].lower() == "0x":
        x = x[2:]
    return int(x, 16)


def main(argv):
    import argparse
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--bin", required=True, help="raw image to load")
    ap.add_argument("--load", type=hexaddr, default=0x1900,
                    help="load base / start PC (default 0x1900)")
    ap.add_argument("--after-main", type=hexaddr, required=True,
                    help="__after_main address from the linked ELF")
    ap.add_argument("--limit", type=int, default=200000,
                    help="step limit (default 200000)")
    args = ap.parse_args(argv)

    rc, result = run(args.bin, args.load, args.after_main, args.limit)
    if result is not None:
        print(json.dumps(result))
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))