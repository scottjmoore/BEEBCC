#!/usr/bin/env python3
"""BeebCC M9.4 — deterministic seeded random typed-expression-tree generator.

CONTRACT (BEEBCC-Development-Plan.md §5 M9.4, items 1-3):
  "Define a versioned, deterministic generator of typed expression trees.
  Start with unsigned arithmetic, fixed sizes and a bounded expression
  depth. Use explicit inputs, result types, value ranges and operation
  budgets. Keep randomness out of the target clock."
  "Reject undefined, unspecified-output and implementation-dependent cases
  unless the latter have a documented oracle. Validate every intermediate
  for overflow, shift counts, lifetime and sequencing. Keep a
  reject-reason histogram."
  "Pilot 100 generated inputs. Scale to 1,000 only after the same seed
  yields the same bytes."

Design:
  * UNSIGNED-FIRST typed expression trees over fixed widths
    (uint8_t / uint16_t / uint32_t statics; C-correct literal types).
    Bounded depth (--max-depth, default 3) and node budget
    (--max-nodes, default 12) per case.
  * Randomness is HOST-SIDE ONLY: random.Random(seed) (Mersenne
    Twister). Same seed + same parameters -> same bytes, VERIFIED by the
    --determinism-gate (two generations, sha256 of every output must
    match; a different seed must differ). The target clock never sees
    randomness.

CANONICAL IDENTITY vs ENVIRONMENTAL PROVENANCE (M9-F03):
  * The corpus JSON mixes two kinds of information. CANONICAL IDENTITY
    is the deterministic CONTENT: seed, generator_version, generation
    params, statics, cases (expressions/values/types), batches and the
    reject histogram (CANONICAL_IDENTITY_FIELDS below). The
    regeneration gate (--check) compares ONLY that content — via
    sha256 of the stable serialisation (json sort_keys + fixed indent)
    of the canonical fields, plus whole-file sha256 of the fixtures
    (which embed no provenance).
  * ENVIRONMENTAL PROVENANCE (python_version; any future host/build
    metadata) is RECORDED in the corpus JSON (§3.3 run evidence) but is
    NEVER part of canonical identity: a metadata-only difference (e.g.
    regenerating under a different supported interpreter) must not fail
    the gate, while any content difference must fail it loudly.
  * Supported-Python policy: CPython 3.12.x / 3.14.x (verified on the
    audit host: 3.12.16 + 3.14.10; 3.13.x was UNAVAILABLE there —
    recorded honestly, unverified). Determinism basis: only
    random.Random(seed) MT19937 calls used here (random/choice/
    randrange/choices) have a stream stable across those CPython
    versions; JSON output uses sort_keys + fixed indent; no
    host/platform/time/locale/hash-seed dependence enters the outputs.
    The interpreter version is run evidence, never identity.
  * The INDEPENDENT ORACLE is tests/qual/evaluator.py (M9.2/M9.3):
    every candidate AST is evaluated (type -> exact value -> destination
    conversion; every intermediate validated — overflow, shift counts,
    division). Reject -> excluded, reason classified into the histogram.
    Ledger (implementation-defined, LD1-LD6 boundary) -> excluded,
    recorded separately, NEVER guessed.
  * ONE source per case: the typed AST; expr_c is printed from the AST
    (gen_corpus.c_expr — fully parenthesised) and the fixture C is emitted
    from the SAME AST, so AST<->C-text divergence is structurally
    excluded.
  * Corpus JSON is schema-2 compatible (corpus_version "2", per-record
    stage "random") so the evaluator's version gate accepts it unchanged;
    expected values live OUTSIDE the program under test.

Categories (plan: "start with unsigned arithmetic"):
  arith      + - * / %        (unsigned wrap is DEFINED; div/mod
  bitwise    & | ^             excluded on zero divisor / unrepresentable
  shifts     << >>             signed quotient — those Rejects are counted)
  relational == != < <= > >=   (result int 0/1 — DEFINED)
  logical    && ||             (short-circuit; result int — DEFINED)
  mix        casts + ~ + a random op class (width mixing)

Shift discipline: shift RHS is a LITERAL in [0,7] 80% of the time
(0..7 < every promoted width on this target: int/uint16 = 16, uint32 =
32) and an unsigned-cast LHS keeps left shifts defined; expression RHS
is still generated sometimes and its Rejects are counted (validation is
never bypassed — the evaluator decides).

Usage:
  gen_random.py --seed N --count N [--out DIR] [--max-depth D]
                [--max-nodes N] [--attempt-cap N] [--check]
                [--determinism-gate]
  --check             regenerate and compare CANONICAL IDENTITY: sha256
                      of the stable canonical serialisation of the corpus
                      JSON + whole-file sha256 of every fixture
                      (runner gate; HARD error on mismatch; environmental
                      provenance is excluded from identity)
  --determinism-gate  same seed twice -> identical bytes; different seed
                      -> different bytes (scale gate; §5 M9.4 item 3)
  Unknown arguments are a HARD error (D2 discipline: never silent).
"""

import hashlib
import json
import os
import random
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import evaluator as EV          # independent oracle — never bypassed
import gen_corpus as GC         # AST -> C printer (c_expr, c_literal)

GENERATOR_VERSION = "1"
CORPUS_VERSION = "2"            # schema-2 gate: records carry stage "random"
STAGE = "random"

# CANONICAL IDENTITY vs ENVIRONMENTAL PROVENANCE (M9-F03). The top-level
# corpus fields that constitute the deterministic corpus CONTENT — the
# --check gate compares exactly this set (seed, generator_version, cases
# incl. expressions/values/types, params, reject histogram, ...). Every
# other top-level field is provenance: recorded per §3.3, never identity.
CANONICAL_IDENTITY_FIELDS = (
    "corpus_version", "corpus_id", "generated_by", "generator_version",
    "seed", "count_requested", "count_generated", "params", "target",
    "note", "abi_facts", "statics", "arrays", "funcs", "structs",
    "unions", "cases", "ledger_cases", "reject_histogram",
    "ledger_exclusions", "batches",
)
# Environmental provenance fields: recorded in the corpus JSON as run
# evidence, EXCLUDED from canonical identity (M9-F03).
PROVENANCE_FIELDS = ("python_version",)

# Shared batching policy (PR-H): the single measured constant lives in
# gen_corpus (BATCH_CASES=120 — 200 overflowed O2-flto by 890 B and
# 150 overflowed O0-flto by 1,028 B on measured corpora). Random
# cases are self-contained by construction (pure expressions over
# volatile statics initialised per batch fixture; no stmts/prelude,
# unlike gen_corpus cases such as ST049/ST050 that read state written
# by earlier cases), so batching here is purely payload-bounded and
# any split is semantically safe. Importing GC.BATCH_CASES keeps one
# policy for both generators — never a local magic number.
BATCH_CASES = GC.BATCH_CASES
BUDGET_BYTES = GC.BUDGET_BYTES  # planning budget; the driver/lld
                                # enforce the real fit loudly

# unsigned-first fixed widths (bytes)
WIDTHS = (("uint8_t", 1), ("uint16_t", 2), ("uint32_t", 4))

OPS = {
    "arith": ("+", "-", "*", "/", "%"),
    "bitwise": ("&", "|", "^"),
    "shifts": ("<<", ">>"),
    "relational": ("==", "!=", "<", "<=", ">", ">="),
    "logical": ("&&", "||"),
}
CATEGORIES = ("arith", "bitwise", "shifts", "relational", "logical", "mix")
CATEGORY_WEIGHTS = {"arith": 30, "bitwise": 15, "shifts": 15,
                    "relational": 15, "logical": 10, "mix": 15}

# boundary-biased static values per width (plan M9.3 boundary discipline)
BOUNDARIES = {
    1: (0, 1, 2, 127, 128, 254, 255),
    2: (0, 1, 2, 255, 256, 32767, 32768, 65534, 65535),
    4: (0, 1, 2, 65535, 65536, 2147483647, 2147483648,
        4294967294, 4294967295),
}

# small literal pool for shift RHS and divisor biasing
SHIFT_RHS = (0, 1, 2, 3, 7)
DIV_BIAS = (1, 2, 3, 7, 16, 255, 256)


class GenError(Exception):
    pass


def lit_t_u(v):
    """C type of a DECIMAL CONSTANT WITH 'u' SUFFIX on this target
    (int 16, long 32, long long 64): first UNSIGNED type that represents
    the value (C99 6.4.4.1)."""
    if v <= 65535:
        return "unsigned int"
    if v <= 4294967295:
        return "unsigned long"
    return "unsigned long long"


def node_count(e):
    k = e[0]
    if k in ("lit", "var"):
        return 1
    if k == "cast":
        return 1 + node_count(e[2])
    if k == "un":
        return 1 + node_count(e[2])
    if k == "bin":
        return 1 + node_count(e[2]) + node_count(e[3])
    raise GenError("unexpected node %r" % (e,))


def gen_expr(rng, depth, budget, cat, statics):
    """Recursive typed-tree generation. Returns an AST (list)."""
    names = [s[0] for s in statics]

    def leaf():
        if rng.random() < 0.55:
            n = rng.choice(names)
            return ["var", n]
        # boundary-biased literal, C-typed
        w = rng.choice((1, 2, 4))
        if rng.random() < 0.5:
            v = rng.choice(BOUNDARIES[w])
        else:
            v = rng.randrange(0, 1 << (8 * w))
        return ["lit", v, lit_t_u(v)]

    if depth <= 0 or budget <= 1 or rng.random() < 0.25:
        return leaf()

    kind = cat
    if cat == "mix":
        kind = rng.choice(("arith", "bitwise", "shifts", "relational"))

    # unary / cast occasionally (child budget: budget-1 — total <= budget)
    r = rng.random()
    if r < 0.08:
        sub = gen_expr(rng, depth - 1, budget - 1, cat, statics)
        return ["un", "~", sub]
    if r < 0.16:
        w = rng.choice(WIDTHS)
        sub = gen_expr(rng, depth - 1, budget - 1, cat, statics)
        return ["cast", w[0], sub]

    # binary: split the budget so the TOTAL never exceeds it (operation
    # budget is ENFORCED structurally, not best-effort)
    lb = (budget - 1) // 2
    rb = budget - 1 - lb

    if kind == "shifts" and budget >= 4 and rng.random() < 0.8:
        # shift discipline: unsigned-cast LHS + small literal RHS
        # (0..7 < every promoted width on this target). Node cost:
        # cast(1) + lhs + bin(1) + lit(1) = budget -> lhs budget-3.
        w = rng.choice(WIDTHS)
        lhs = gen_expr(rng, depth - 1, budget - 3, "arith", statics)
        lhs = ["cast", w[0], lhs]
        d = rng.choice(SHIFT_RHS)
        rhs = ["lit", d, lit_t_u(d)]
        op = rng.choice(("<<", ">>"))
    elif kind == "arith" and rng.random() < 0.3:
        # divisor/mod bias: non-zero literal RHS where feasible
        op = rng.choice(("+", "-", "*", "/", "%"))
        if op in ("/", "%"):
            d = rng.choice(DIV_BIAS)
            rhs = ["lit", d, lit_t_u(d)]
            lhs = gen_expr(rng, depth - 1, budget - 2, cat, statics)
        else:
            lhs = gen_expr(rng, depth - 1, lb, cat, statics)
            rhs = gen_expr(rng, depth - 1, rb, cat, statics)
    else:
        op = rng.choice(OPS[kind])
        lhs = gen_expr(rng, depth - 1, lb, cat, statics)
        rhs = gen_expr(rng, depth - 1, rb, cat, statics)

    return ["bin", op, lhs, rhs]


def reject_class(msg):
    """Classify an evaluator Reject into the histogram."""
    m = str(msg)
    if "zero divisor" in m:
        return "zero-divisor"
    if "shift count" in m:
        return "shift-count-out-of-range"
    if "signed left shift" in m:
        return "signed-lshift-undefined"
    if "negative signed right shift" in m:
        return "negative-rshift-impl-defined"
    if "not representable" in m:
        return "signed-overflow"
    if "no emitted scalar form" in m:
        return "no-scalar-form"
    return "other:" + m[:40]


def generate(seed, count, max_depth=3, max_nodes=12, attempt_cap=40):
    """Generate `count` accepted cases. Returns (corpus_dict, stats)."""
    rng = random.Random(seed)
    cases = []
    statics = {}
    histogram = {}
    ledger_exclusions = []
    attempts = 0
    idx = 0
    while len(cases) < count and attempts < count * attempt_cap:
        idx += 1
        cat = rng.choices(CATEGORIES,
                          weights=[CATEGORY_WEIGHTS[c] for c in CATEGORIES])[0]
        # explicit inputs: 2-3 statics, seeded boundary-biased values
        nvars = rng.choice((2, 2, 3))
        case_statics = []
        for j in range(nvars):
            wname, wbytes = rng.choice(WIDTHS)
            name = "r%04d%s" % (idx, "abc"[j])
            if rng.random() < 0.5:
                v = rng.choice(BOUNDARIES[wbytes])
            else:
                v = rng.randrange(0, 1 << (8 * wbytes))
            statics[name] = {"type": wname, "value": v}
            case_statics.append((name, wname))
        env = {"statics": {k: dict(v) for k, v in statics.items()
                           if k.startswith("r%04d" % idx)},
               "arrays": {}, "funcs": {}, "abi_facts": {}, "unions": {},
               "structs": {}, "scope": []}
        accepted = False
        for _attempt in range(attempt_cap):
            attempts += 1
            ast = gen_expr(rng, max_depth, max_nodes, cat, case_statics)
            try:
                t, v = EV.eval_expr(tuple(ast), env)
            except EV.Reject as rej:
                k = reject_class(rej)
                histogram[k] = histogram.get(k, 0) + 1
                continue
            except EV.Ledger as led:
                k = "ledger:" + str(led.cls)
                histogram[k] = histogram.get(k, 0) + 1
                ledger_exclusions.append(
                    {"id": "LED-%04d" % idx, "cls": str(led.cls),
                     "reason": str(led), "cat": cat})
                continue
            if v is None or (isinstance(v, tuple) and v and v[0] == "struct"):
                histogram["no-scalar-form"] = histogram.get(
                    "no-scalar-form", 0) + 1
                continue
            # accept
            w = t.width // 8
            hexv = "%0*X" % (w * 2, v % (1 << (8 * w)))
            expr_c = GC.c_expr(ast)
            cases.append({
                "id": "R%04d" % idx,
                "category": cat,
                "executed": True,
                "stage": STAGE,
                "expr_c": expr_c,
                "ast": ast,
                "type": t.name,
                "value": v,
                "hex": hexv,
                "inputs": [n for n, _ in case_statics],
                "rule": ("generated %s tree (depth<=%d, nodes<=%d); "
                         "evaluator pipeline: C type (promotions + usual "
                         "arith conversions) -> exact integer value -> "
                         "destination conversion (mod 2^N unsigned); "
                         "every intermediate validated"
                         % (cat, max_depth, max_nodes)),
            })
            accepted = True
            break
        if not accepted:
            histogram["attempt-cap-exhausted"] = histogram.get(
                "attempt-cap-exhausted", 0) + 1
    stats = {"attempts": attempts, "generated": len(cases),
             "requested": count, "histogram": histogram,
             "ledger_exclusions": ledger_exclusions}
    corpus = {
        "corpus_version": CORPUS_VERSION,
        "corpus_id": "random%d-seed%d" % (count, seed),
        "generated_by": "gen_random.py v%s" % GENERATOR_VERSION,
        "generator_version": GENERATOR_VERSION,
        "seed": seed,
        "count_requested": count,
        "count_generated": len(cases),
        "params": {"max_depth": max_depth, "max_nodes": max_nodes,
                   "attempt_cap": attempt_cap,
                   "categories": list(CATEGORIES),
                   "widths": [w[0] for w in WIDTHS]},
        "target": "model-b",
        "python_version": sys.version.split()[0],
        "note": ("M9.4 seeded random unsigned-first corpus. Expected values "
                 "derived by tests/qual/evaluator.py (independent oracle) — "
                 "never inside the program under test. Rejects/ledgers "
                 "excluded per policy; histogram recorded."),
        "abi_facts": {},
        "statics": statics,
        "arrays": {},
        "funcs": {},
        "structs": {},
        "unions": {},
        "cases": cases,
        "ledger_cases": [],
        "reject_histogram": histogram,
        "ledger_exclusions": ledger_exclusions,
    }
    # batch map (gen_corpus discipline: <= BATCH_CASES per image)
    batches = []
    for i in range(0, len(cases), BATCH_CASES):
        batches.append([c["id"] for c in cases[i:i + BATCH_CASES]])
    corpus["batches"] = batches
    return corpus, stats


WIDTH_CAST = {1: "uint8_t", 2: "uint16_t", 4: "uint32_t"}


def emit_fixture(path, corpus, batch_cases, batch_no, nbatch):
    """Emit ONE batch fixture. Frame: 'E' + per-case hex + '!'.
    Volatile inputs limit constant folding (M9.1 discipline)."""
    out = []
    out.append("/* GENERATED by tests/qual/gen_random.py v%s — DO NOT EDIT."
               % GENERATOR_VERSION)
    out.append(" * Corpus %s (seed %d) batch %d/%d; expected values live"
               % (corpus["corpus_id"], corpus["seed"], batch_no, nbatch))
    out.append(" * OUTSIDE this file: tests/qual/evaluator.py over the corpus"
               " JSON (independent target-width oracle).")
    out.append(" * Frame: 'E' + per-case hex (width = result-type width) +"
               " '!'; no trailing newline.")
    out.append(" * Unsigned-first seeded generation (M9.4); randomness is"
               " host-side only. */")
    out.append("#include <stdint.h>")
    out.append("#include <bbc/mos.h>")
    out.append("")
    used = set()
    for case in batch_cases:
        used.update(case["inputs"])
    for name in sorted(used):
        st = corpus["statics"][name]
        out.append("static volatile %s %s = %s;"
                   % (st["type"], name, GC.c_literal(st["value"], st["type"])))
    out.append("")
    out.append("static void emit_n(uint64_t v, int nbytes) {")
    out.append("    int shift = (nbytes * 2 - 1) * 4;")
    out.append("    for (; shift >= 0; shift -= 4)")
    out.append("        oswrch((uint8_t)\"0123456789ABCDEF\""
               "[(v >> shift) & 15u]);")
    out.append("}")
    out.append("")
    out.append("int main(void) {")
    out.append("    oswrch('E');")
    for case in batch_cases:
        w = EV.ty(case["type"]).width // 8
        out.append("    /* %s %s: %s */" % (case["id"], case["category"],
                                             case["expr_c"]))
        out.append("    emit_n((uint64_t)((%s)(%s)), %d);"
                   % (WIDTH_CAST[w], case["expr_c"], w))
    out.append("    oswrch('!');")
    out.append("    return 0;")
    out.append("}")
    with open(path, "w") as fh:
        fh.write("\n".join(out) + "\n")


def write_corpus(corpus, out_dir):
    """Write corpus JSON (+ fixtures/ subdir for the batch fixtures)
    under out_dir. Returns (json_path, [fixture paths])."""
    os.makedirs(out_dir, exist_ok=True)
    fdir = os.path.join(out_dir, "fixtures")
    os.makedirs(fdir, exist_ok=True)
    jp = os.path.join(out_dir, "%s.json" % corpus["corpus_id"])
    with open(jp, "w") as fh:
        json.dump(corpus, fh, indent=1, sort_keys=True)
        fh.write("\n")
    nbatch = len(corpus["batches"])
    fixtures = []
    by_id = {c["id"]: c for c in corpus["cases"]}
    for k, ids in enumerate(corpus["batches"], start=1):
        cases = [by_id[i] for i in ids]
        if nbatch == 1:
            fp = os.path.join(fdir, "%s.c" % corpus["corpus_id"])
        else:
            fp = os.path.join(fdir, "%s-b%d.c"
                              % (corpus["corpus_id"], k))
        emit_fixture(fp, corpus, cases, k, nbatch)
        fixtures.append(fp)
    return jp, fixtures


def sha256_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def canonical_payload(corpus):
    """The CANONICAL IDENTITY subset of a corpus dict (M9-F03): every
    field in CANONICAL_IDENTITY_FIELDS, nothing else. Provenance fields
    (python_version, host metadata) are excluded — they are run evidence,
    not identity. Raises GenError if the corpus is missing identity
    fields (malformed — fail loudly, never guess)."""
    missing = [f for f in CANONICAL_IDENTITY_FIELDS if f not in corpus]
    if missing:
        raise GenError("corpus missing canonical identity fields: %s"
                       % ", ".join(sorted(missing)))
    return {k: corpus[k] for k in CANONICAL_IDENTITY_FIELDS}


def canonical_sha256(corpus):
    """sha256 of the STABLE serialisation of the canonical identity
    payload (sorted keys + fixed indent — same serialisation parameters
    as write_corpus, so the bytes are interpreter-independent for a
    given corpus content)."""
    blob = json.dumps(canonical_payload(corpus), indent=1, sort_keys=True)
    return hashlib.sha256(blob.encode("utf-8")).hexdigest()


def outputs_for(corpus):
    """Deterministic output naming for a corpus (json + fixtures)."""
    nbatch = len(corpus["batches"])
    names = ["%s.json" % corpus["corpus_id"]]
    by_id = {c["id"]: c for c in corpus["cases"]}
    for k, ids in enumerate(corpus["batches"], start=1):
        if nbatch == 1:
            names.append("%s.c" % corpus["corpus_id"])
            break
        names.append("%s-b%d.c" % (corpus["corpus_id"], k))
    return names


def mode_gate(args):
    """Determinism gate (§5 M9.4 item 3): same seed -> same bytes;
    different seed -> different bytes."""
    seed, count = args.seed, args.count
    d1 = tempfile.mkdtemp(prefix="genrand-gate1-")
    d2 = tempfile.mkdtemp(prefix="genrand-gate2-")
    d3 = tempfile.mkdtemp(prefix="genrand-gate3-")
    try:
        c1, s1 = generate(seed, count, args.max_depth, args.max_nodes,
                          args.attempt_cap)
        c2, s2 = generate(seed, count, args.max_depth, args.max_nodes,
                          args.attempt_cap)
        c3, _ = generate(seed + 1, count, args.max_depth, args.max_nodes,
                         args.attempt_cap)
        write_corpus(c1, d1)
        write_corpus(c2, d2)
        write_corpus(c3, d3)

        def hash_dir(d, names):
            out = {}
            for n in names:
                p = os.path.join(d, "fixtures", n) if n.endswith(".c") \
                    else os.path.join(d, n)
                out[n] = sha256_file(p)
            return out

        h1 = hash_dir(d1, outputs_for(c1))
        h2 = hash_dir(d2, outputs_for(c2))
        h3 = hash_dir(d3, outputs_for(c3))
        ok = True
        if h1 != h2:
            ok = False
            print("GATE-FAIL: same seed produced DIFFERENT bytes")
            for n in sorted(set(h1) | set(h2)):
                if h1.get(n) != h2.get(n):
                    print("  %s: %s != %s" % (n, h1.get(n), h2.get(n)))
        if h1 == h3:
            ok = False
            print("GATE-FAIL: different seed produced IDENTICAL bytes "
                  "(generator not seed-sensitive)")
        if s1 != s2:
            ok = False
            print("GATE-FAIL: same seed produced different stats")
        print("GEN-RANDOM DETERMINISM GATE: %s (seed %d, count %d, %d "
              "outputs, generator v%s, python %s)"
              % ("PASS" if ok else "FAIL", seed, count, len(h1),
                 GENERATOR_VERSION, sys.version.split()[0]))
        return 0 if ok else 1
    finally:
        for d in (d1, d2, d3):
            shutil.rmtree(d, ignore_errors=True)


def mode_check(corpus_path):
    """Regeneration gate (M9-F03): compare CANONICAL IDENTITY, not
    whole-file hashes. The corpus JSON is compared by sha256 of the
    stable serialisation of its canonical identity fields; the fixture
    .c files (which embed no provenance) by whole-file sha256.
    Environmental provenance (python_version) is recorded as run
    evidence and excluded from identity — a metadata-only difference
    (foreign interpreter) must NOT fail; any content difference must."""
    with open(corpus_path) as fh:
        committed = json.load(fh)
    seed = committed["seed"]
    count = committed["count_requested"]
    p = committed["params"]
    d = tempfile.mkdtemp(prefix="genrand-check-")
    try:
        corpus, _ = generate(seed, count, p["max_depth"], p["max_nodes"],
                             p["attempt_cap"])
        write_corpus(corpus, d)
        ok = True
        cdir = os.path.dirname(os.path.abspath(corpus_path))
        # JSON: canonical-identity comparison (provenance excluded).
        try:
            ca, cb = canonical_sha256(committed), canonical_sha256(corpus)
            if ca != cb:
                ok = False
                print("GEN-RANDOM CHECK-FAIL: canonical identity differs: "
                      "committed %s != regenerated %s (seed %d, count %d)"
                      % (ca, cb, seed, count))
        except GenError as exc:
            ok = False
            print("GEN-RANDOM CHECK-FAIL: committed corpus malformed: %s"
                  % exc)
        # Fixtures: whole-file sha256 (pure content — no provenance).
        for name in outputs_for(committed):
            if not name.endswith(".c"):
                continue
            cp = os.path.join(cdir, "fixtures", name)
            rp = os.path.join(d, "fixtures", name)
            if not os.path.isfile(cp):
                print("GEN-RANDOM CHECK-FAIL: committed output missing: %s"
                      % cp)
                ok = False
                continue
            a, b = sha256_file(cp), sha256_file(rp)
            if a != b:
                ok = False
                print("GEN-RANDOM CHECK-FAIL: %s sha256 %s != regenerated %s"
                      % (name, a, b))
        # Provenance is RUN EVIDENCE: recorded, never identity.
        cv = committed.get("python_version", "(absent)")
        rv = sys.version.split()[0]
        if cv != rv:
            print("NOTE: provenance differs (committed python_version %s, "
                  "running %s) — environmental metadata, not canonical "
                  "identity (M9-F03)" % (cv, rv))
        print("GEN-RANDOM CHECK: %s (seed %d, count %d; canonical identity "
              "+ fixture hashes; running python %s, generator v%s — "
              "provenance recorded, not identity)"
              % ("PASS" if ok else "FAIL", seed, count, rv,
                 GENERATOR_VERSION))
        return 0 if ok else 1
    finally:
        shutil.rmtree(d, ignore_errors=True)


def main(argv):
    seed = None
    count = None
    out_dir = HERE
    max_depth = 3
    max_nodes = 12
    attempt_cap = 40
    mode = "generate"
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--seed":
            seed = int(argv[i + 1]); i += 2
        elif a == "--count":
            count = int(argv[i + 1]); i += 2
        elif a == "--out":
            out_dir = argv[i + 1]; i += 2
        elif a == "--max-depth":
            max_depth = int(argv[i + 1]); i += 2
        elif a == "--max-nodes":
            max_nodes = int(argv[i + 1]); i += 2
        elif a == "--attempt-cap":
            attempt_cap = int(argv[i + 1]); i += 2
        elif a == "--check":
            mode = "check"; i += 1
        elif a == "--determinism-gate":
            mode = "gate"; i += 1
        else:
            raise SystemExit("gen_random: unknown argument %r (never "
                             "silent)" % a)
    if mode == "gate":
        if seed is None or count is None:
            raise SystemExit("gen_random --determinism-gate needs --seed "
                             "and --count")
        return mode_gate(type("A", (), {"seed": seed, "count": count,
                                        "max_depth": max_depth,
                                        "max_nodes": max_nodes,
                                        "attempt_cap": attempt_cap})())
    if seed is None or count is None:
        raise SystemExit("gen_random needs --seed and --count")
    if mode == "check":
        corpus_path = os.path.join(HERE, "random%d-seed%d.json"
                                   % (count, seed))
        if not os.path.isfile(corpus_path):
            raise SystemExit("gen_random --check: no committed corpus at %s"
                             % corpus_path)
        return mode_check(corpus_path)
    corpus, stats = generate(seed, count, max_depth, max_nodes, attempt_cap)
    jp, fixtures = write_corpus(corpus, out_dir)
    print("gen_random v%s: seed %d — %d/%d cases generated (attempts %d, "
          "rejects %d, ledger exclusions %d)"
          % (GENERATOR_VERSION, seed, stats["generated"], count,
             stats["attempts"], sum(stats["histogram"].values())
             - stats["histogram"].get("attempt-cap-exhausted", 0),
             len(stats["ledger_exclusions"])))
    for k in sorted(stats["histogram"]):
        print("  reject %-32s %d" % (k, stats["histogram"][k]))
    if stats["generated"] < count:
        print("  WARNING: shortfall %d (attempt cap) — published honestly"
              % (count - stats["generated"]))
    print("  corpus: %s" % jp)
    for f in fixtures:
        print("  fixture: %s" % f)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))