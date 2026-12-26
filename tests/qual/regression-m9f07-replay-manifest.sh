#!/bin/sh
# REG-M9F07-REPLAYMANIFEST — M9-F07 regression (HIGH, M9 corrective PR-B):
# replay manifests must establish the FULL execution scope (case x config
# membership, config settings, batch plan, identities) — not just record
# counts and case sets.
#
# Finding (audit M9-F07, reproduced at 29e0f77 / v1.0.34): the manifest
# schema was ONLY {"record_count": N, "cases": [...]}. Attack: substitute
# every O0-flto record's config id with O3-flto in two identically-broken
# streams; supply a manifest declaring the original scope; the checker
# reports "IDENTICAL — 10800 records x 30 / completeness verified against
# manifest" rc=0 while the required O0-flto config is ENTIRELY MISSING
# (record count + case set unchanged). Evidence:
# build/qual-regression/f07-evidence/base-repro-29e0f77.txt.
#
# First-principles expectation (plan §3.1/§3.3/§3.4; ADR 0020 rules 2/4/6):
# a complete-replay claim requires a versioned manifest DERIVED FROM THE
# PLAN BEFORE EXECUTION (never from observations.jsonl), declaring the
# expected case x config membership, per-config requested AND effective
# compiler settings, batch plan, target/engine identity, corpus identity,
# seed and immutable-input identities. Validation must separate:
#   (1) evidence STRUCTURAL validity, (2) execution-SCOPE completeness,
#   (3) replay IDENTITY. Identical evidence can still be incomplete.
# A faithful replay of a FAILED run reproduces the FAILURE — it is never
# presented as successful qualification.
#
# Battery: N1-N27 negatives + M12 corpus_sha256 binding (QA D1) — each
# must REJECT for its intended reason; P1-P6 positives (valid
# full/sparse/reordered/legacy); U1-U2 unit legs (scope-layer
# independence; generator oracle; U2b/U2c pin the generator's rc=2
# contract — QA D2). Fails against 29e0f77 by design (v2 manifests were
# unknown there: N1/N2/N5/N7/N8/N9/N10/N11/N13/N14/N15/N16/N20/N21/
# N22/N23/N24/N25/N27/M12 reach rc=0 or a wrong diagnostic); M12/U2b/
# U2c additionally fail against 3fa7399 (pre-QA-fix: M12 false-PASSES,
# generator exits 1). Runtime < 5 s.
# Usage: regression-m9f07-replay-manifest.sh
# Exit: 0 = expectations met, 1 = regression violated, 2 = usage,
#       3 = environment unavailable.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
[ -f "$QUAL/replay-check.py" ] && [ -f "$QUAL/replay-check-eval.py" ] \
    && [ -f "$QUAL/replay-validate.py" ] || {
    echo "REG-M9F07: UNAVAILABLE (checkers missing)" >&2; exit 3; }

W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f07"
mkdir -p "$W" || exit 2

python3 - "$W" "$QUAL" <<'PYEOF'
import json, os, sys
W, QUAL = sys.argv[1], sys.argv[2]

# ---- fixture plan (schema-2): sparse membership, 2 batches ------------
CASES = ["A", "B", "C"]
CONFIGS = [
    {"id": "O0-flto", "opt_requested": "-O0", "lto_requested": "-flto",
     "opt_effective": "-O0", "lto_effective": "-flto"},
    {"id": "O2-noflto", "opt_requested": "-O2", "lto_requested": "-fno-lto",
     "opt_effective": "-O2", "lto_effective": "-fno-lto"},
]
MEMBERSHIP = {"O0-flto": ["A", "B", "C"], "O2-noflto": ["A", "B"]}  # sparse
BATCHES = [{"id": "batch-1", "cases": ["A", "B"]},
           {"id": "batch-2", "cases": ["C"]}]
CORPUS = {"id": "f07-fixture", "version": "2", "sha256": "c" * 64}
MAN_V2 = {
    "manifest_schema": 2, "work": "M9.7", "plan": "regression-f07",
    "corpus": CORPUS, "target": "model-b", "mode": 7,
    "engine": "py65", "engine_version": "1.2.0", "evidence_level": "C",
    "seed": "N/A", "generator": {"name": "gen-run-manifest.py",
                                 "version": "1"},
    "configs": CONFIGS, "cases": CASES, "membership": MEMBERSHIP,
    "batches": BATCHES, "batch_count": 2, "record_count": 5,
    "inputs": {"linker_sha256": "l" * 64,
               "fixtures": {"fix-b1.c": "f" * 64, "fix-b2.c": "e" * 64}},
}
MAN_V1 = {"record_count": 5, "cases": CASES}

def s2f(case, config, **over):
    c = next(x for x in CONFIGS if x["id"] == config)
    r = {"schema": 2, "work": "M9.7", "run": "r1", "case": case,
         "category": "arith", "expr_c": "(uint8_t)1+1", "config": config,
         "corpus_version": "2", "rule": "promote", "case_type": "int",
         "case_value": 2,
         # PR-J fixture alignment: emit_hex contract (int = 16-bit ->
         # "0002" for value 2); previous "30303032"/"02" widths
         # contradicted the ABI table. Leg intent unchanged.
         "expected_hex": "0002",
         "observed_hex": "0002", "verdict": "PASS",
         "opt_requested": c["opt_requested"],
         "lto_requested": c["lto_requested"],
         "opt_effective": c["opt_effective"],
         "lto_effective": c["lto_effective"],
         "adapter_status": "COMPLETE", "file_size_bytes": 512,
         "steps": 100, "cycles": 1000, "fixture_sha256": "f" * 64,
         "corpus_sha256": "c" * 64, "bin_sha256": "b" * 64,
         "manifest_sha256": "m" * 64, "linker_sha256": "l" * 64,
         "revision": "r" * 40, "completion": "__after_main@1900",
         "limit_steps": 1000000, "oracle_version": "1.0", "frame_len": 10,
         "seed": "N/A", "target": "model-b", "mode": 7, "engine": "py65",
         "engine_version": "1.2.0", "evidence_level": "C",
         "batch_count": 2, "rc": 0}
    r.update(over)
    return r

def s1f(case, config, **over):
    c = next(x for x in CONFIGS if x["id"] == config)
    r = {"schema": 1, "work": "M9.1", "run": "r1", "case": case,
         "config": config, "derivation": "hand", "target": "model-b",
         "mode": 7, "opt_requested": c["opt_requested"],
         "lto_requested": c["lto_requested"],
         "opt_effective": c["opt_effective"],
         "lto_effective": c["lto_effective"], "whole_program": True,
         "evidence_level": "C", "engine": "py65", "engine_version": "1.2.0",
         "revision": "r" * 40, "dirty": "0",
         "fixture_sha256": "f" * 64, "bin_sha256": "b" * 64,
         "manifest_sha256": "m" * 64, "linker_sha256": "l" * 64,
         "completion": "__after_main@1900", "limit_steps": 1000000,
         "seed": "N/A", "oracle_version": "1.0",
         # PR-J fixture alignment: schema-1 expected_ascii is a fixed
         # 4-digit uppercase hex slice (oracle.py widths.c contract);
         # the previous 8-char value violated the encoding.
         "expected_ascii": "0002", "observed_ascii": "0002",
         "verdict": "PASS", "adapter_status": "COMPLETE",
         "file_size_bytes": 512, "steps": 100, "cycles": 1000}
    r.update(over)
    return r

# schema-1 plan: single batch, Cartesian membership (6 records)
MAN_V2_S1 = json.loads(json.dumps(MAN_V2))
MAN_V2_S1.update({"batch_count": 1,
                  "batches": [{"id": "batch-1", "cases": CASES}],
                  "membership": {"O0-flto": CASES, "O2-noflto": CASES},
                  "record_count": 6})
MAN_V1_S1 = {"record_count": 6, "cases": CASES}

def valid_recs(mk):
    if mk is s2f:
        return [s2f("A", "O0-flto"), s2f("B", "O0-flto"),
                s2f("C", "O0-flto"), s2f("A", "O2-noflto"),
                s2f("B", "O2-noflto")]
    return [mk(c, k) for k in ("O0-flto", "O2-noflto") for c in CASES]

def write(name, recs_a, recs_b, manifest=None, raw=False):
    d = os.path.join(W, "ev", name)
    os.makedirs(d, exist_ok=True)
    for tag, recs in (("a", recs_a), ("b", recs_b)):
        p = os.path.join(d, tag + ".jsonl")
        if raw:
            open(p, "w").write(recs)
        else:
            with open(p, "w") as fh:
                for r in recs:
                    fh.write(json.dumps(r, sort_keys=True) + "\n")
    if manifest is not None:
        with open(os.path.join(d, "manifest.json"), "w") as fh:
            json.dump(manifest, fh, sort_keys=True)
    return d

def sub_cfg(recs, old, new):
    return [dict(r, config=new) if r["config"] == old else dict(r)
            for r in recs]

def drop_cfg(recs, cfg):
    return [r for r in recs if r["config"] != cfg]

def drop_pair(recs, case, cfg):
    return [r for r in recs if not (r["case"] == case
                                    and r["config"] == cfg)]

# ---- schema-2 fixtures (replay-check-eval.py) -------------------------
V = valid_recs(s2f)
M = MAN_V2
write("s2-N1-substitution", sub_cfg(V, "O0-flto", "O3-flto"),
      sub_cfg(V, "O0-flto", "O3-flto"), M)
write("s2-N2-missing-config", drop_cfg(V, "O2-noflto"),
      drop_cfg(V, "O2-noflto"), M)
write("s2-N3-missing-pair", drop_pair(V, "C", "O0-flto"),
      drop_pair(V, "C", "O0-flto"), M)
write("s2-N4-dup-replaces-missing",
      [s2f("A", "O0-flto"), s2f("A", "O0-flto"), s2f("B", "O2-noflto")],
      [s2f("A", "O0-flto"), s2f("A", "O0-flto"), s2f("B", "O2-noflto")], M)
# N5: total count CORRECT (5) but membership WRONG (O2 side {B,C} not {A,B})
n5 = [s2f("A", "O0-flto"), s2f("B", "O0-flto"), s2f("C", "O0-flto"),
      s2f("B", "O2-noflto"), s2f("C", "O2-noflto")]
write("s2-N5-count-ok-membership-wrong", n5, n5, M)
write("s2-N6-wrong-opt-id", [dict(r, config="O1-flto") if r is V[0] else r
                             for r in V],
      [dict(r, config="O1-flto") if r is V[0] else r for r in V], M)
write("s2-N7-wrong-effective",
      [dict(r, opt_effective="-O2") if r is V[0] else r for r in V],
      [dict(r, opt_effective="-O2") if r is V[0] else r for r in V], M)
write("s2-N8-wrong-lto",
      [dict(r, lto_requested="-fno-lto") if r is V[0] else r for r in V],
      [dict(r, lto_requested="-fno-lto") if r is V[0] else r for r in V], M)
write("s2-N9-wrong-target",
      [dict(r, target="master-65c12") if r is V[0] else r for r in V],
      [dict(r, target="master-65c12") if r is V[0] else r for r in V], M)
write("s2-N10-wrong-engine",
      [dict(r, engine="beebjit") if r is V[0] else r for r in V],
      [dict(r, engine="beebjit") if r is V[0] else r for r in V], M)
write("s2-N11-missing-batch",
      [dict(r, batch_count=1) if r is V[0] else r for r in V],
      [dict(r, batch_count=1) if r is V[0] else r for r in V], M)
write("s2-N12-dup-batch", V, V,
      json.loads(json.dumps(MAN_V2).replace(
          '{"id": "batch-2", "cases": ["C"]}',
          '{"id": "batch-1", "cases": ["C"]}')))
write("s2-N13-wrong-corpus-version",
      [dict(r, corpus_version="9") for r in V],
      [dict(r, corpus_version="9") for r in V], M)
write("s2-N14-missing-case", drop_pair(drop_pair(V, "B", "O0-flto"),
                                       "B", "O2-noflto"),
      drop_pair(drop_pair(V, "B", "O0-flto"), "B", "O2-noflto"), M)
write("s2-N15-extra-case", V + [s2f("Z", "O0-flto")],
      V + [s2f("Z", "O0-flto")], M)
write("s2-N16-identical-incomplete", drop_cfg(V, "O2-noflto"),
      drop_cfg(V, "O2-noflto"), M)
write("s2-N17-identical-malformed", "not json at all\n",
      "not json at all\n", M, raw=True)
write("s2-N18-empty", [], [], M)
write("s2-N19-empty-manifest", V, V, {})
write("s2-N20-contradictory-count", V, V,
      dict(MAN_V2, record_count=99))
write("s2-N21-unsupported-schema", V, V, dict(MAN_V2, manifest_schema=99))
write("s2-N22-missing-field", V, V,
      {k: v for k, v in MAN_V2.items() if k != "configs"})
write("s2-N23-invalid-type", V, V, dict(MAN_V2, configs="O0-flto"))
write("s2-N24-unknown-field", V, V, dict(MAN_V2, bogus=True))
write("s2-N25-cross-seed", [dict(r, seed="99999") for r in V],
      [dict(r, seed="99999") for r in V], dict(MAN_V2, seed="20261225"))
good_text = "".join(json.dumps(r, sort_keys=True) + "\n" for r in V)
write("s2-N26-truncated", good_text, good_text[:-14] + '{"case": "B",',
      M, raw=True)
write("s2-N27-wrong-fixture-hash",
      [dict(r, fixture_sha256="d" * 64) if r is V[0] else r for r in V],
      [dict(r, fixture_sha256="d" * 64) if r is V[0] else r for r in V], M)
# M12 (QA D1): corpus_sha256 zeroed on both sides — a declared immutable
# input (the corpus) MUST be bound like the fixtures (MANIFEST-FIXTURE);
# a corpus content change must not replay "SCOPE: VERIFIED"
write("s2-M12-corpus-sha", [dict(r, corpus_sha256="0" * 64) for r in V],
      [dict(r, corpus_sha256="0" * 64) for r in V], M)
# positives
write("s2-P1-valid", V, V, M)
write("s2-P2-reorder", [V[2], V[4], V[0], V[3], V[1]], V, M)
write("s2-P3-failed-run", [dict(r, verdict="FAIL") for r in V],
      [dict(r, verdict="FAIL") for r in V], M)
write("s2-P4-config-reorder-manifest", V, V,
      dict(MAN_V2, configs=list(reversed(CONFIGS))))
write("s2-P5-legacy-v1", V, V, MAN_V1)
write("s2-P6-legacy-missing", V, V,
      dict(MAN_V1, cases=CASES + ["D"]))
# ---- schema-1 fixtures (replay-check.py) -------------------------------
V1 = valid_recs(s1f)
M1 = MAN_V2_S1
write("s1-N1-substitution", sub_cfg(V1, "O0-flto", "O3-flto"),
      sub_cfg(V1, "O0-flto", "O3-flto"), M1)
write("s1-N2-missing-config", drop_cfg(V1, "O2-noflto"),
      drop_cfg(V1, "O2-noflto"), M1)
write("s1-N3-missing-pair", drop_pair(V1, "C", "O0-flto"),
      drop_pair(V1, "C", "O0-flto"), M1)
write("s1-P1-valid", V1, V1, M1)
write("s1-P2-reorder", [V1[5], V1[2], V1[0], V1[3], V1[1], V1[4]], V1, M1)
write("s1-P3-failed-run", [dict(r, verdict="FAIL") for r in V1],
      [dict(r, verdict="FAIL") for r in V1], M1)
write("s1-P5-legacy-v1", V1, V1, MAN_V1_S1)
write("s1-P6-legacy-missing", V1, V1,
      dict(MAN_V1_S1, cases=CASES + ["D"]))

# ---- U-leg fixtures -----------------------------------------------------
# U2 generator oracle: hand-built corpus + hand-derived expected manifest
corpus = {"corpus_id": "oracle", "corpus_version": "7",
          "cases": [{"id": "A", "executed": True},
                    {"id": "B", "executed": True},
                    {"id": "C", "executed": True},
                    {"id": "X", "executed": False}],
          "batches": [["A", "B"], ["C"]]}
with open(os.path.join(W, "oracle-corpus.json"), "w") as fh:
    json.dump(corpus, fh)
BATCHES_V3 = [{"id": "batch-1", "cases": ["A", "B"],
               "fixture": "fix-b1.c", "fixture_sha256": "f" * 64},
              {"id": "batch-2", "cases": ["C"],
               "fixture": "fix-b2.c", "fixture_sha256": "e" * 64}]
expected = {
    "manifest_schema": 3, "work": "M9.7", "plan": "oracle",
    "corpus": {"id": "oracle", "version": "7",
               "sha256": __import__("hashlib").sha256(
                   open(os.path.join(W, "oracle-corpus.json"),
                        "rb").read()).hexdigest()},
    "target": "model-b", "mode": 7, "engine": "py65",
    "engine_version": "1.2.0", "evidence_level": "C", "seed": "N/A",
    "generator": {"name": "gen-run-manifest.py", "version": "2"},
    "configs": CONFIGS, "cases": CASES,
    "membership": {"O0-flto": CASES, "O2-noflto": CASES},
    "batches": BATCHES_V3, "batch_count": 2, "record_count": 6,
    "inputs": {"linker_sha256": "l" * 64,
               "fixtures": {"fix-b1.c": "f" * 64}},
}
with open(os.path.join(W, "oracle-expected.json"), "w") as fh:
    json.dump(expected, fh, sort_keys=True, indent=1)
# inconsistent corpus: batch union misses B -> generator must refuse
bad = json.loads(json.dumps(corpus))
bad["batches"] = [["A"], ["C"]]
with open(os.path.join(W, "bad-corpus.json"), "w") as fh:
    json.dump(bad, fh)
PYEOF

PASSN=0; FAILN=0
chk() { # chk <side: s1|s2> <case> <expect-rc> <diag-grep>
    side=$1; name=$2; exprc=$3; diag=$4
    d="$W/ev/$side-$name"
    [ -d "$d" ] || { echo "REG-M9F07: missing fixture $d"; exit 2; }
    if [ "$side" = s1 ]; then c="$QUAL/replay-check.py"; else c="$QUAL/replay-check-eval.py"; fi
    mflag=""
    [ -f "$d/manifest.json" ] && mflag="--manifest $d/manifest.json"
    # shellcheck disable=SC2086
    out=$(python3 "$c" --of "$d/a.jsonl" --new "$d/b.jsonl" $mflag 2>&1); rc=$?
    if [ "$rc" = "$exprc" ] && { [ -z "$diag" ] || printf '%s' "$out" | grep -q "$diag"; }; then
        PASSN=$((PASSN + 1))
        printf 'PASS: %s %s (rc=%s, diag "%s")\n' "$side" "$name" "$rc" "$diag"
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s %s (rc=%s expected %s, diag "%s") out: %s\n' \
            "$side" "$name" "$rc" "$exprc" "$diag" "$out"
    fi
}

# ---- schema-2 battery ---------------------------------------------------
chk s2 N1-substitution 2 MANIFEST-CONFIG-UNKNOWN
chk s2 N2-missing-config 2 MANIFEST-CONFIG-MISSING
chk s2 N3-missing-pair 2 MANIFEST-MEMBERSHIP
chk s2 N4-dup-replaces-missing 2 DUPLICATE-RECORD
chk s2 N5-count-ok-membership-wrong 2 MANIFEST-MEMBERSHIP
chk s2 N6-wrong-opt-id 2 MANIFEST-CONFIG-UNKNOWN
chk s2 N7-wrong-effective 2 MANIFEST-CONFIG-SETTINGS
chk s2 N8-wrong-lto 2 MANIFEST-CONFIG-SETTINGS
chk s2 N9-wrong-target 2 MANIFEST-IDENTITY
chk s2 N10-wrong-engine 2 MANIFEST-IDENTITY
chk s2 N11-missing-batch 2 MANIFEST-BATCH
chk s2 N12-dup-batch 2 MANIFEST-BATCHES
chk s2 N13-wrong-corpus-version 2 MANIFEST-CORPUS
chk s2 N14-missing-case 2 MANIFEST-MEMBERSHIP
chk s2 N15-extra-case 2 MANIFEST-MEMBERSHIP
chk s2 N16-identical-incomplete 2 MANIFEST-CONFIG-MISSING
chk s2 N17-identical-malformed 2 MALFORMED-JSON
chk s2 N18-empty 2 EMPTY-EVIDENCE
chk s2 N19-empty-manifest 2 MANIFEST-MALFORMED
chk s2 N20-contradictory-count 2 MANIFEST-COUNT-CONTRADICTION
chk s2 N21-unsupported-schema 2 MANIFEST-SCHEMA-UNSUPPORTED
chk s2 N22-missing-field 2 MANIFEST-MALFORMED
chk s2 N23-invalid-type 2 MANIFEST-MALFORMED
chk s2 N24-unknown-field 2 MANIFEST-MALFORMED
chk s2 N25-cross-seed 2 MANIFEST-SEED
chk s2 N26-truncated 2 MALFORMED-JSON
chk s2 N27-wrong-fixture-hash 2 MANIFEST-FIXTURE
chk s2 M12-corpus-sha 2 MANIFEST-CORPUS-SHA
chk s2 P1-valid 0 "LEGACY-V2"
chk s2 P2-reorder 0 IDENTICAL
chk s2 P3-failed-run 0 "not a successful qualification"
chk s2 P4-config-reorder-manifest 0 "LEGACY-V2"
chk s2 P5-legacy-v1 0 "LEGACY-V1"
chk s2 P6-legacy-missing 2 MANIFEST-CASES
# ---- schema-1 battery ---------------------------------------------------
chk s1 N1-substitution 2 MANIFEST-CONFIG-UNKNOWN
chk s1 N2-missing-config 2 MANIFEST-CONFIG-MISSING
chk s1 N3-missing-pair 2 MANIFEST-MEMBERSHIP
chk s1 P1-valid 0 "LEGACY-V2"
chk s1 P2-reorder 0 IDENTICAL
chk s1 P3-failed-run 0 "not a successful qualification"
chk s1 P5-legacy-v1 0 "LEGACY-V1"
chk s1 P6-legacy-missing 2 MANIFEST-CASES

# ---- U1: scope layer flags the N4 membership independently of the
# structural duplicate rejection (the two detectors must not mask each
# other — ADR 0020 rule 4)
u1=$(python3 - "$W" "$QUAL" <<'PYEOF'
import importlib.util, json, os, sys
W, QUAL = sys.argv[1], sys.argv[2]
spec = importlib.util.spec_from_file_location(
    "rv", os.path.join(QUAL, "replay-validate.py"))
rv = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rv)
d = os.path.join(W, "ev", "s2-N4-dup-replaces-missing")
man, merrs = rv.load_manifest(os.path.join(d, "manifest.json"))
assert not merrs, merrs
recs = [json.loads(l) for l in open(os.path.join(d, "a.jsonl"))]
errs = rv.manifest_scope_errors(man, [("a", recs)])
print("SCOPE-ERRS:" + ";".join(errs))
sys.exit(0 if any("MANIFEST-MEMBERSHIP" in e for e in errs) else 1)
PYEOF
) && { PASSN=$((PASSN + 1)); echo "PASS: U1-scope-layer-independence ($u1)"; } \
   || { FAILN=$((FAILN + 1)); echo "FAIL: U1-scope-layer-independence ($u1)"; }

# ---- U2: generator oracle — manifest derived from the PLAN (corpus +
# config matrix + batch plan), matching a hand-derived expectation; and
# refuse an inconsistent batch plan / missing declared input. The
# generator CLI has NO observation input: the expected matrix can never
# be built from the output.
printf 'dummy linker\n' > "$W/link.ld"
printf 'dummy fixture\n' > "$W/fix-b1.c"
printf 'dummy fixture 2\n' > "$W/fix-b2.c"
# PR-J D-1: gen-run-manifest.py now REQUIRES --target-manifest (the
# binding is part of the current production contract); the dummy keeps
# each leg's ORIGINAL test intent (missing input / batch-union refusals).
printf 'dummy target manifest\n' > "$W/tm.txt"
u2out=$(python3 "$QUAL/gen-run-manifest.py" \
    --corpus "$W/oracle-corpus.json" --work M9.7 --plan oracle \
    --config "O0-flto:-O0:-flto" --config "O2-noflto:-O2:-fno-lto" \
    --target model-b --mode 7 --engine py65 --engine-version 1.2.0 \
    --evidence-level C --linker "$W/link.ld" --target-manifest "$W/tm.txt" \
    --fixture "$W/fix-b1.c" --fixture "$W/fix-b2.c" --out "$W/oracle-actual.json" 2>&1); u2rc=$?
u2=""
if [ $u2rc -eq 0 ]; then
    # declared-input identities: re-hash check against independently
    # computed sha256 of the declared files; everything else compared
    # exactly against the hand-derived expectation
    u2=$(python3 - "$W" <<'PYEOF'
import hashlib, json, sys
W = sys.argv[1]
a = json.load(open(W + "/oracle-actual.json"))
e = json.load(open(W + "/oracle-expected.json"))
for k in e:
    if k in ("inputs", "batches"):
        continue
    if a.get(k) != e[k]:
        print("MISMATCH:%s got %r want %r" % (k, a.get(k), e[k]))
        sys.exit(1)
if a["record_count"] != 6:
    print("MISMATCH:record_count %r" % a["record_count"]); sys.exit(1)
def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()
if a["inputs"]["linker_sha256"] != sha(W + "/link.ld"):
    print("MISMATCH:linker_sha256"); sys.exit(1)
if a["inputs"]["fixtures"]["fix-b1.c"] != sha(W + "/fix-b1.c"):
    print("MISMATCH:fixture sha"); sys.exit(1)
if a["batches"][0].get("fixture_sha256") != sha(W + "/fix-b1.c") or \
   a["batches"][1].get("fixture_sha256") != sha(W + "/fix-b2.c"):
    print("MISMATCH:batch fixture binding"); sys.exit(1)
print("ORACLE-MATCH (plan-derived; input identities re-hashed)")
PYEOF
); u2rc=$?
fi
if [ $u2rc -eq 0 ] && [ -n "$u2" ]; then
    PASSN=$((PASSN + 1)); echo "PASS: U2-generator-oracle ($u2)"
else
    FAILN=$((FAILN + 1)); echo "FAIL: U2-generator-oracle (rc=$u2 $u2out $u2)"
fi
# U2b: a missing declared input must be refused (fail-closed, rc=2 — D2
# pin, PR-H hardened: a missing generator also exits 2, so the leg
# requires the generator to exist, the INPUT UNREADABLE diagnostic
# naming the missing path, and NO output manifest written).
rm -f "$W/oracle-actual2.json"
u2b_out=$(python3 "$QUAL/gen-run-manifest.py" --corpus "$W/oracle-corpus.json" \
    --work M9.7 --plan oracle --config "O0-flto:-O0:-flto" \
    --target model-b --mode 7 --engine py65 --engine-version 1.2.0 \
    --evidence-level C --linker /nonexistent-link.ld --target-manifest "$W/tm.txt" \
    --out "$W/oracle-actual2.json" 2>&1); u2b_rc=$?
if [ -s "$QUAL/gen-run-manifest.py" ] && [ "$u2b_rc" = 2 ] && \
   printf '%s' "$u2b_out" | grep -q "INPUT UNREADABLE.*nonexistent-link.ld" && \
   [ ! -e "$W/oracle-actual2.json" ]; then
    PASSN=$((PASSN + 1)); echo "PASS: U2b-missing-input-refused (rc=2, INPUT UNREADABLE, no manifest)"
else
    FAILN=$((FAILN + 1)); echo "FAIL: U2b-missing-input-refused (rc=$u2b_rc expected 2 + INPUT UNREADABLE diagnostic + no output) out: $u2b_out"
fi
# U2c: inconsistent batch plan (union misses B) must be refused (rc=2 — D2 pin)
rm -f "$W/bad-manifest.json"
u2c_out=$(python3 "$QUAL/gen-run-manifest.py" \
    --corpus "$W/bad-corpus.json" --work M9.7 --plan oracle \
    --config "O0-flto:-O0:-flto" --target model-b --mode 7 \
    --engine py65 --engine-version 1.2.0 --evidence-level C \
    --linker /nonexistent-link.ld --target-manifest "$W/tm.txt" --out "$W/bad-manifest.json" 2>&1); u2c_rc=$?
# PR-H hardened (as U2b): require the batch-union diagnostic and no
# output manifest — rc=2 alone could come from a missing generator.
if [ -s "$QUAL/gen-run-manifest.py" ] && [ "$u2c_rc" = 2 ] && \
   printf '%s' "$u2c_out" | grep -q "batch union" && \
   [ ! -e "$W/bad-manifest.json" ]; then
    PASSN=$((PASSN + 1)); echo "PASS: U2c-generator-refuses-inconsistent-plan (rc=2, batch-union diagnostic, no manifest)"
else
    FAILN=$((FAILN + 1)); echo "FAIL: U2c-generator-refuses-inconsistent-plan (rc=$u2c_rc expected 2 + batch-union diagnostic + no output) $u2c_out"
fi

echo "REG-M9F07-REPLAYMANIFEST: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0