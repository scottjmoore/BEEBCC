#!/usr/bin/env python3
"""BeebCC M9-F05 — shared replay-evidence validation (v1.0.27).

M9 corrective F05 (MEDIUM): replay-check.py / replay-check-eval.py
previously compared two streams with NO evidence validation — two
EMPTY files produced "IDENTICAL — 0 records" rc=0 (a replay of
nothing). This module validates an observation stream BEFORE any
comparison and is imported by both checkers.

Required-field sets are CODIFIED FROM THE EMITTERS (tests/qual/obs.py
schema-1, tests/qual/obs-eval.py schema-2) + PLAN §3.3 — NOT from the
checkers' previous leniency (Phase-1 residual risk #4):

  schema-1: the 21 stable fields (case, config, opt_requested,
            lto_requested, opt_effective, lto_effective,
            expected_ascii, observed_ascii, verdict, adapter_status,
            file_size_bytes, steps, cycles, fixture_sha256,
            bin_sha256, manifest_sha256, linker_sha256, revision,
            completion, limit_steps, oracle_version)
  schema-2: the 30 fields (the 29 stable fields + seed)
  plus record identity on every record: schema (gate), work, run.

Type rules (null = explicit inapplicability / recorded crash, §3.3):
  str-ne  non-empty string          str     any string ("" allowed —
                                     a failed capture records "")
  str-null string or null           int-null integer (never bool) or
                                     null
  str-int string ("N/A") or integer (never bool)

Stream-level identity (one run = one identity):
  single run id; single manifest_sha256 (E7 class); schema-2: single
  corpus_version; no duplicate (case, config) records.

Completeness is validated against the DECLARED RUN MANIFEST when the
checker is given --manifest (JSON: {"record_count": N, "cases": [...]}
— an independent expectation of the stream content); without it the
completeness of the evidence is explicitly UNVERIFIED (the checker
says so in its output). Two equally-broken sets are rejected whenever
the manifest is declared; with no manifest the checkers can only
enforce internal consistency — recorded as a residual risk, never
silently upgraded to a completeness claim.

Diagnostics (pre-declared §3.1 style; all rc=2 validation rejects):
  EMPTY-EVIDENCE / MALFORMED-JSON / RECORD-NOT-OBJECT /
  UNSUPPORTED-SCHEMA / MISSING-FIELD:<k> / FIELD-TYPE:<k> /
  DUPLICATE-RECORD:<case>/<config> / IDENTITY-INCONSISTENT:<what> /
  IDENTITY-INCOMPATIBLE:<field> (cross-stream) /
  MANIFEST-MALFORMED / MANIFEST-COUNT / MANIFEST-CASES / STREAM-IO
"""

# --- codified required-field sets (emitters + §3.3) --------------------------

S1_REQUIRED = {
    "case": "str-ne", "config": "str-ne",
    "opt_requested": "str-null", "lto_requested": "str-null",
    "opt_effective": "str-null", "lto_effective": "str-null",
    "expected_ascii": "str", "observed_ascii": "str",
    "verdict": "str", "adapter_status": "str-null",
    "file_size_bytes": "int-null", "steps": "int-null",
    "cycles": "int-null",
    "fixture_sha256": "str-null", "bin_sha256": "str-null",
    "manifest_sha256": "str-null", "linker_sha256": "str-null",
    "revision": "str-null", "completion": "str-null",
    "limit_steps": "int-null", "oracle_version": "str-null",
}

S2_REQUIRED = {
    "case": "str-ne", "category": "str-ne", "expr_c": "str-ne",
    "config": "str-ne", "corpus_version": "str-ne", "rule": "str",
    "case_type": "str", "case_value": "int-null",
    "expected_hex": "str", "observed_hex": "str",
    "verdict": "str",
    "opt_requested": "str-null", "lto_requested": "str-null",
    "opt_effective": "str-null", "lto_effective": "str-null",
    "adapter_status": "str-null", "file_size_bytes": "int-null",
    "steps": "int-null", "cycles": "int-null",
    "fixture_sha256": "str-null", "corpus_sha256": "str-null",
    "bin_sha256": "str-null", "manifest_sha256": "str-null",
    "linker_sha256": "str-null", "revision": "str-null",
    "completion": "str-null", "limit_steps": "int-null",
    "oracle_version": "str-null", "frame_len": "int-null",
    "seed": "str-int",
}

# record identity (emitters always write these; not part of the
# 21/30 stable-field counts)
IDENTITY_REQUIRED = {"work": "str-ne", "run": "str-ne"}

# execution/generator identity fields compared ACROSS the two streams
# (mismatch = the comparison is meaningless -> validation reject)
S1_CROSS_IDENTITY = ["engine", "engine_version", "target", "mode",
                     "oracle_version"]
S2_CROSS_IDENTITY = S1_CROSS_IDENTITY + ["corpus_version"]


def _type_ok(kind, v):
    if kind == "str-ne":
        return isinstance(v, str) and v != ""
    if kind == "str":
        return isinstance(v, str)
    if kind == "str-null":
        return v is None or isinstance(v, str)
    if kind == "int-null":
        return v is None or (isinstance(v, int) and not isinstance(v, bool))
    if kind == "str-int":
        return isinstance(v, str) or (isinstance(v, int)
                                      and not isinstance(v, bool))
    raise ValueError("unknown type kind %r" % kind)


def validate_stream(path, schema, required):
    """Returns (recs, errors). recs is [] when errors is non-empty."""
    errors = []
    recs = []
    try:
        with open(path, "r") as fh:
            lines = fh.readlines()
    except (OSError, UnicodeDecodeError) as ex:
        return [], ["STREAM-IO:%s" % ex]

    nonblank = [(i, ln) for i, ln in enumerate(lines, 1) if ln.strip()]
    if not nonblank:
        return [], ["EMPTY-EVIDENCE:0 records — empty/whitespace-only "
                    "file %s" % path]

    runs = set()
    mans = set()
    corpus_versions = set()
    seen_keys = {}
    for lineno, line in nonblank:
        try:
            rec = json_line(line)
        except ValueError as ex:
            errors.append("MALFORMED-JSON:line %d: %s" % (lineno, ex))
            continue
        if not isinstance(rec, dict):
            errors.append("RECORD-NOT-OBJECT:line %d (%s)"
                          % (lineno, type(rec).__name__))
            continue
        if rec.get("schema") != schema:
            errors.append("UNSUPPORTED-SCHEMA:line %d: got %r want %d"
                          % (lineno, rec.get("schema"), schema))
            continue
        bad = False
        for k, kind in list(IDENTITY_REQUIRED.items()) + \
                list(required.items()):
            if k not in rec:
                errors.append("MISSING-FIELD:%s:line %d" % (k, lineno))
                bad = True
            elif not _type_ok(kind, rec[k]):
                errors.append("FIELD-TYPE:%s:line %d: %r"
                              % (k, lineno, rec[k]))
                bad = True
        if bad:
            continue
        runs.add(rec.get("run"))
        if rec.get("manifest_sha256") is not None:
            mans.add(rec.get("manifest_sha256"))
        if schema == 2 and rec.get("corpus_version") is not None:
            corpus_versions.add(rec.get("corpus_version"))
        key = (rec.get("case"), rec.get("config"))
        if key in seen_keys:
            errors.append("DUPLICATE-RECORD:%s/%s:line %d (first at line %d)"
                          % (key[0], key[1], lineno, seen_keys[key]))
        else:
            seen_keys[key] = lineno
        recs.append(rec)

    if len(runs) > 1:
        errors.append("IDENTITY-INCONSISTENT:run:%s"
                      % ",".join(sorted(str(r) for r in runs)))
    if len(mans) > 1:
        errors.append("IDENTITY-INCONSISTENT:manifest:%s"
                      % ",".join(sorted(str(m) for m in mans)))
    if len(corpus_versions) > 1:
        errors.append("IDENTITY-INCONSISTENT:corpus:%s"
                      % ",".join(sorted(str(c) for c in corpus_versions)))
    if errors:
        return [], errors[:20]
    return recs, []


def json_line(line):
    import json
    return json.loads(line)


def cross_identity_errors(old_recs, new_recs, fields):
    """Execution/generator identity must match ACROSS the two streams
    (a replay compares the same identity under a fresh run)."""
    errs = []
    a, b = old_recs[0], new_recs[0]
    for f in fields:
        if f in a and f in b and a[f] != b[f]:
            errs.append("IDENTITY-INCOMPATIBLE:%s:old %r vs new %r"
                        % (f, a[f], b[f]))
    return errs


def load_manifest(path):
    """Returns (manifest_dict_or_None, errors)."""
    import json
    try:
        with open(path, "r") as fh:
            man = json.load(fh)
    except (OSError, ValueError) as ex:
        return None, ["MANIFEST-MALFORMED:%s" % ex]
    if not isinstance(man, dict):
        return None, ["MANIFEST-MALFORMED:top level not an object"]
    rc = man.get("record_count")
    if not (isinstance(rc, int) and not isinstance(rc, bool)):
        return None, ["MANIFEST-MALFORMED:record_count missing/not int"]
    cases = man.get("cases")
    if not (isinstance(cases, list) and all(isinstance(c, str)
                                            for c in cases)):
        return None, ["MANIFEST-MALFORMED:cases missing/not list[str]"]
    return man, []


def manifest_errors(man, recs, side):
    errs = []
    if len(recs) != man["record_count"]:
        errs.append("MANIFEST-COUNT:side %s:expected %d got %d"
                    % (side, man["record_count"], len(recs)))
    got = set(r["case"] for r in recs)
    want = set(man["cases"])
    missing = sorted(want - got)
    extra = sorted(got - want)
    if missing or extra:
        errs.append("MANIFEST-CASES:side %s:missing %s extra %s"
                    % (side, missing, extra))
    return errs