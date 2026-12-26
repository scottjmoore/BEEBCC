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

Field-level validity BEYOND types (M9 PR-J evidence integrity — the
external audit showed type-valid but semantically impossible values
passing): expected-side encodings are ALWAYS validated (they are
oracle-derived: schema-1 expected_ascii is the fixed 4-digit uppercase
hex slice from oracle.py — value-matched for known pilot cases;
schema-2 expected_hex is uppercase hex of exactly the case-type width
from the evaluator ABI table). Observed-side encodings are validated
by the semantic layer where a PASS claim requires them (a FAIL record
may legitimately carry garbage observed bytes — that is the failure
evidence). Counters (steps/cycles/limit_steps/file_size_bytes) must be
non-negative integers; a COMPLETE record carries a limit and its steps
never exceed limit_steps x batch_count (adapter-py65 contract: the
step loop breaks at the limit; obs-eval sums per-batch steps). A PASS
record carries a positive frame_len. frame_len is uniform across a
schema-2 stream (one frame per run).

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
checker is given --manifest. M9-F07 (v1.0.35): manifests are VERSIONED
("manifest_schema"): legacy v1 {"record_count": N, "cases": [...]} is
accepted under the compat policy but establishes ONLY record-count +
case-set completeness (loudly labelled LEGACY-V1 — never execution
scope); v2 declares the FULL execution scope (work/plan identity,
corpus identity+version, case ids, CONFIG ids with requested +
effective opt/LTO settings, target/mode, engine + evidence level,
case×config membership — sparse supported — batch plan, record count,
generator, seed, immutable-input identities) and is validated on EVERY
side (original AND replay). v2 manifests are DERIVED FROM THE PLAN
BEFORE EXECUTION (gen-run-manifest.py) — never from observations.jsonl.
Without --manifest the completeness of the evidence is explicitly
UNVERIFIED (the checker says so in its output): a standalone
manifest-less comparison is a diagnostic only and cannot satisfy a
complete-replay release gate. Two equally-broken sets are rejected
whenever the manifest is declared; with no manifest the checkers can
only enforce internal consistency — recorded as a residual risk, never
silently upgraded to a completeness claim.

The three concepts are reported SEPARATELY (identical evidence can
still be incomplete/incorrect):
  (1) evidence STRUCTURAL validity (validate_stream),
  (2) execution-SCOPE completeness (manifest v1 legacy / v2 scope),
  (3) replay IDENTITY (key-aligned (case,config) stable-field compare).
A faithful replay of a FAILED run establishes reproducibility of the
FAILURE — the checkers say so; it is never a successful qualification.

Diagnostics (pre-declared §3.1 style; all rc=2 validation rejects):
  EMPTY-EVIDENCE / MALFORMED-JSON / RECORD-NOT-OBJECT /
  UNSUPPORTED-SCHEMA / MISSING-FIELD:<k> / FIELD-TYPE:<k> /
  DUPLICATE-RECORD:<case>/<config> / IDENTITY-INCONSISTENT:<what> /
  IDENTITY-INCOMPATIBLE:<field> (cross-stream) /
  MANIFEST-MALFORMED / MANIFEST-SCHEMA-UNSUPPORTED /
  MANIFEST-COUNT-CONTRADICTION / MANIFEST-COUNT / MANIFEST-CASES (v1) /
  MANIFEST-CONFIG-UNKNOWN / MANIFEST-CONFIG-MISSING / MANIFEST-MEMBERSHIP /
  MANIFEST-CONFIG-SETTINGS / MANIFEST-IDENTITY / MANIFEST-CORPUS /
  MANIFEST-SEED / MANIFEST-BATCH / MANIFEST-BATCHES / MANIFEST-FIXTURE /
  STREAM-IO /
  PR-J: HEX-ENCODING / CASE-TYPE-UNKNOWN / ORACLE-EXPECTED /
  STATS-INVALID / STATS-LIMIT / FRAME-LEN / FRAME-LEN-UNIFORM /
  FRAME-WIDTH / CORPUS-IO / CORPUS-SHA / CORPUS-MALFORMED /
  CORPUS-ORACLE / CORPUS-CASE / CORPUS-FIELD / CORPUS-TYPE /
  CORPUS-VALUE / CORPUS-EXPECTED
"""

import os
import sys

# PR-J: oracle.py / evaluator.py are oracle-side modules imported lazily
# from record_field_errors / corpus_binding_errors; they live next to
# this file (same discipline as obs-eval.py).
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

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
                     "oracle_version", "work"]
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


# --- field-level validity beyond types (M9 PR-J evidence integrity) ----
# The external audit reproduced: type-valid but semantically impossible
# values passing validation — "bogus"=="bogus" hex evidence, an
# 80-character hex result for a 4-byte case, case_value 9999 against
# expected_hex "00000001", steps -1, frame_len 999/null. The expected
# side of every comparison is ORACLE-DERIVED (never observation-
# derived), so it is always validatable; the observed side carries
# legitimate garbage only on FAIL records (the semantic layer enforces
# PASS-side encodings via expected==observed + valid expected).

_HEX_UPPER_RE = None   # lazy: re imported below with the helpers
_ASCII4_RE = None


def _lazy_res():
    global _HEX_UPPER_RE, _ASCII4_RE
    import re
    if _HEX_UPPER_RE is None:
        _HEX_UPPER_RE = re.compile(r"^[0-9A-F]*$")
        _ASCII4_RE = re.compile(r"^[0-9A-F]{4}$")
    return _HEX_UPPER_RE, _ASCII4_RE


def record_field_errors(rec, schema, lineno):
    """Encoding + counter sanity for ONE validated record. Returns a
    list of pre-declared diagnostics (empty = valid)."""
    hexre, ascii4re = _lazy_res()
    errs = []
    tag = "%s/%s" % (rec.get("case"), rec.get("config"))
    where = "line %d:%s" % (lineno, tag)
    if schema == 1:
        exp = rec.get("expected_ascii")
        if not (isinstance(exp, str) and ascii4re.match(exp)):
            errs.append("HEX-ENCODING:expected_ascii:%s:%r (fixed "
                        "4-digit uppercase hex slice)" % (where, exp))
        else:
            import oracle
            for name, hexd, _d in oracle.CASES:
                if name == rec.get("case") and exp != hexd:
                    errs.append("ORACLE-EXPECTED:%s:expected_ascii %r != "
                                "oracle %r for case %s"
                                % (where, exp, hexd, name))
    else:
        import evaluator as EV
        ct = rec.get("case_type")
        try:
            w = EV.ty(ct).width // 8
        except KeyError:
            errs.append("CASE-TYPE-UNKNOWN:%s:%r (not a target type — "
                        "expected_hex width not derivable)" % (where, ct))
            w = None
        exp = rec.get("expected_hex")
        if w is not None and not (isinstance(exp, str)
                                  and hexre.match(exp)
                                  and len(exp) == 2 * w):
            errs.append("HEX-ENCODING:expected_hex:%s:%r (uppercase hex, "
                        "width %d for case_type %r)"
                        % (where, exp, 2 * w, ct))
        # PR-J D-6: the expected side is oracle-derived — re-derive it
        # from case_value + case_type (emit_hex contract: value mod
        # 2^(8*w) as w*2 uppercase hex digits, two's complement for
        # negatives) and reject contradictions. A null case_value has
        # no derivable scalar emission (skip: the corpus binding —
        # CORPUS-VALUE — is the authoritative check where a corpus is
        # supplied); a malformed expected_hex is already rejected above.
        cv = rec.get("case_value")
        if w is not None and _is_int(cv) and isinstance(exp, str) \
                and hexre.match(exp) and len(exp) == 2 * w:
            want = "%0*X" % (2 * w, cv % (1 << (8 * w)))
            if exp != want:
                errs.append("ORACLE-EXPECTED:%s:expected_hex %r != derived "
                            "%r from case_value %r / case_type %r "
                            "(mod 2^%d)"
                            % (where, exp, want, cv, ct, 8 * w))
    # counter sanity (adapter contract: non-negative counters; COMPLETE
    # carries a limit; per-batch steps sum bounded by limit x batches)
    for f in ("steps", "cycles", "limit_steps", "file_size_bytes"):
        v = rec.get(f)
        if v is None:
            continue
        if not _is_int(v):
            errs.append("STATS-INVALID:%s:%s=%r not int" % (where, f, v))
        elif v < 0:
            errs.append("STATS-INVALID:%s:%s=%r negative counter"
                        % (where, f, v))
    st = rec.get("adapter_status")
    steps, lim = rec.get("steps"), rec.get("limit_steps")
    if st == "COMPLETE":
        if lim is None:
            errs.append("STATS-LIMIT:%s:COMPLETE with null limit_steps "
                        "(the adapter always ran with a limit)" % where)
        elif _is_int(lim) and lim >= 0 and _is_int(steps) and steps >= 0:
            bc = rec.get("batch_count")
            bc = bc if _is_int(bc) and bc >= 1 else 1
            if steps > lim * bc:
                errs.append("STATS-LIMIT:%s:steps %d > limit_steps %d x %d "
                            "batch(es) — adapter contract violated"
                            % (where, steps, lim, bc))
    if schema == 2 and rec.get("verdict") == "PASS":
        fl = rec.get("frame_len")
        if not _is_int(fl) or fl <= 0:
            errs.append("FRAME-LEN:%s:PASS with frame_len %r (the frame "
                        "was captured and compared)" % (where, fl))
    return errs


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
    frame_lens = set()   # PR-J D-2: one frame per run (schema 2)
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
        # PR-J: field-level semantic validity beyond types (encoding,
        # oracle-derived expected values, counter sanity, frame_len on
        # PASS) — the external audit showed type-valid but impossible
        # values passing (bogus==bogus, width-80 hex, case_value 9999,
        # steps -1, frame_len 999/null).
        ferrs = record_field_errors(rec, schema, lineno)
        if ferrs:
            errors.extend(ferrs)
            continue
        runs.add(rec.get("run"))
        if rec.get("manifest_sha256") is not None:
            mans.add(rec.get("manifest_sha256"))
        if schema == 2 and rec.get("corpus_version") is not None:
            corpus_versions.add(rec.get("corpus_version"))
        if schema == 2 and rec.get("frame_len") is not None:
            frame_lens.add(rec.get("frame_len"))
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
    # PR-J D-2: one frame per run — every record of a schema-2 stream
    # carries the SAME frame length (batch runners concatenate per-batch
    # frames; frame_len is the FULL frame length on every record).
    # Uniform agreement alone is NOT the contract: where a corpus is
    # supplied the canonical length is independently derived (FRAME-WIDTH
    # in corpus_binding_errors) so uniformly-wrong lengths are caught too.
    if schema == 2 and len(frame_lens) > 1:
        errors.append("FRAME-LEN-UNIFORM:stream carries frame_len values "
                      "%s (one frame per run; batch runners concatenate — "
                      "frame_len is the FULL frame length on every record)"
                      % sorted(frame_lens))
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
    """Returns (manifest_dict_or_None, errors).

    Dispatch on "manifest_schema" (M9-F07): absent/1 = legacy v1
    ({"record_count": N, "cases": [...]} — record-count + case-set only);
    2 = full execution scope (see _v2_load); anything else =
    MANIFEST-SCHEMA-UNSUPPORTED. Historical v1 manifests are ACCEPTED
    under the compat policy (loudly labelled LEGACY-V1 by the checkers —
    they cannot establish execution-scope completeness); historical
    evidence is never rewritten.
    """
    import json
    try:
        with open(path, "r") as fh:
            man = json.load(fh)
    except (OSError, ValueError) as ex:
        return None, ["MANIFEST-MALFORMED:%s" % ex]
    if not isinstance(man, dict):
        return None, ["MANIFEST-MALFORMED:top level not an object"]
    ver = man.get("manifest_schema")
    if ver is None or (isinstance(ver, int) and not isinstance(ver, bool)
                       and ver == 1):
        return _v1_load(man)
    if isinstance(ver, int) and not isinstance(ver, bool) and ver == 2:
        return _v2_load(man)
    if isinstance(ver, int) and not isinstance(ver, bool) and ver == 3:
        return _v3_load(man)
    return None, ["MANIFEST-SCHEMA-UNSUPPORTED:manifest_schema %r "
                  "(supported: 1 legacy, 2 legacy-v2, 3 full provenance)"
                  % (ver,)]


def _v1_load(man):
    rc = man.get("record_count")
    if not (isinstance(rc, int) and not isinstance(rc, bool)):
        return None, ["MANIFEST-MALFORMED:record_count missing/not int"]
    cases = man.get("cases")
    if not (isinstance(cases, list) and all(isinstance(c, str)
                                            for c in cases)):
        return None, ["MANIFEST-MALFORMED:cases missing/not list[str]"]
    return man, []


# --- manifest v2 (M9-F07): strict, versioned, plan-derived --------------
# Declares the FULL expected execution scope: work/plan identity, corpus
# identity+version, expected case ids, expected CONFIG ids with
# requested + effective opt/LTO settings, target/mode, engine + evidence
# level, case×config MEMBERSHIP (sparse supported), batch plan + count,
# expected record count, generator identity, seed and immutable-input
# identities. Unknown top-level fields are REJECTED (§3.2: a parser that
# rejects unrecognised required fields).

V2_TOP = {
    "manifest_schema": "int", "work": "str-ne", "plan": "str-ne",
    "corpus": "obj", "target": "str-ne", "mode": "int",
    "engine": "str-ne", "engine_version": "str-ne",
    "evidence_level": "str-ne", "seed": "str",
    "generator": "obj", "configs": "list", "cases": "list",
    "membership": "obj", "batches": "list", "batch_count": "int",
    "record_count": "int", "inputs": "obj",
}


def _is_int(v):
    return isinstance(v, int) and not isinstance(v, bool)


def _is_str_ne(v):
    return isinstance(v, str) and v != ""


def _v2_load(man):
    errs = []
    for k in V2_TOP:
        if k not in man:
            errs.append("MANIFEST-MALFORMED:MISSING-FIELD:%s" % k)
    for k in man:
        if k not in V2_TOP:
            errs.append("MANIFEST-MALFORMED:UNKNOWN-FIELD:%s" % k)
    if errs:
        return None, errs
    if not _is_int(man["mode"]):
        errs.append("MANIFEST-MALFORMED:mode not int")
    if not _is_int(man["batch_count"]):
        errs.append("MANIFEST-MALFORMED:batch_count not int")
    if not _is_int(man["record_count"]):
        errs.append("MANIFEST-MALFORMED:record_count not int")
    if not isinstance(man["seed"], str):
        errs.append("MANIFEST-MALFORMED:seed not str")
    corp = man["corpus"]
    if not (isinstance(corp, dict) and all(_is_str_ne(corp.get(k))
                                           for k in ("id", "version",
                                                     "sha256"))):
        errs.append("MANIFEST-MALFORMED:corpus not {id,version,sha256} "
                    "str-ne")
    gen = man["generator"]
    if not (isinstance(gen, dict) and all(_is_str_ne(gen.get(k))
                                          for k in ("name", "version"))):
        errs.append("MANIFEST-MALFORMED:generator not {name,version} "
                    "str-ne")
    cfgs = man["configs"]
    if not (isinstance(cfgs, list) and cfgs
            and all(isinstance(c, dict)
                    and all(_is_str_ne(c.get(k)) for k in
                            ("id", "opt_requested", "lto_requested",
                             "opt_effective", "lto_effective"))
                    for c in cfgs)):
        errs.append("MANIFEST-MALFORMED:configs not list[{id,"
                    "opt_requested,lto_requested,opt_effective,"
                    "lto_effective} str-ne]")
        cfgs = []
    cfg_ids = [c["id"] for c in cfgs if isinstance(c, dict)]
    if len(cfg_ids) != len(set(cfg_ids)):
        errs.append("MANIFEST-MALFORMED:configs duplicate id")
    cases = man["cases"]
    if not (isinstance(cases, list) and cases
            and all(_is_str_ne(c) for c in cases)
            and len(cases) == len(set(cases))):
        errs.append("MANIFEST-MALFORMED:cases not unique list[str-ne]")
        cases = []
    case_set = set(cases)
    mem = man["membership"]
    if not isinstance(mem, dict):
        errs.append("MANIFEST-MALFORMED:membership not object")
        mem = {}
    else:
        if set(mem) - set(cfg_ids):
            errs.append("MANIFEST-MEMBERSHIP:plan:unknown config keys %s"
                        % sorted(set(mem) - set(cfg_ids)))
        for cid, cl in mem.items():
            if not (isinstance(cl, list)
                    and all(isinstance(x, str) for x in cl)):
                errs.append("MANIFEST-MEMBERSHIP:plan:%s not list[str]"
                            % cid)
            elif not set(cl) <= case_set:
                errs.append("MANIFEST-MEMBERSHIP:plan:%s cases outside "
                            "declared case set" % cid)
        union = set()
        for cl in mem.values():
            if isinstance(cl, list):
                union.update(cl)
        if union != case_set:
            errs.append("MANIFEST-MEMBERSHIP:plan:union %s != cases %s"
                        % (sorted(union), sorted(case_set)))
    batches = man["batches"]
    if not (isinstance(batches, list) and batches
            and all(isinstance(b, dict) and _is_str_ne(b.get("id"))
                    and isinstance(b.get("cases"), list)
                    and b["cases"] for b in batches)):
        errs.append("MANIFEST-MALFORMED:batches not "
                    "list[{id str-ne, cases non-empty list}]")
        batches = []
    else:
        b_ids = [b["id"] for b in batches]
        if len(b_ids) != len(set(b_ids)):
            errs.append("MANIFEST-BATCHES:duplicate batch id %s"
                        % sorted(i for i in set(b_ids)
                                 if b_ids.count(i) > 1))
        seen = set()
        for b in batches:
            for c in b["cases"]:
                if c not in case_set:
                    errs.append("MANIFEST-BATCHES:%s case %r outside "
                                "declared case set" % (b["id"], c))
                if c in seen:
                    errs.append("MANIFEST-BATCHES:duplicate case %r in "
                                "batch plan" % c)
                seen.add(c)
        if seen != case_set:
            errs.append("MANIFEST-BATCHES:union %s != cases %s"
                        % (sorted(seen), sorted(case_set)))
    if isinstance(man.get("batch_count"), int) and not isinstance(
            man.get("batch_count"), bool):
        if len(batches) != man["batch_count"]:
            errs.append("MANIFEST-BATCHES:batch_count %d != %d batch "
                        "entries" % (man["batch_count"], len(batches)))
    if not errs and isinstance(mem, dict) and cases:
        total = sum(len(v) for v in mem.values() if isinstance(v, list))
        if total != man["record_count"]:
            errs.append("MANIFEST-COUNT-CONTRADICTION:record_count %d != "
                        "membership total %d" % (man["record_count"],
                                                 total))
    if errs:
        return None, errs[:20]
    return man, []


def _is_hex64(v):
    return isinstance(v, str) and len(v) == 64 and all(
        c in "0123456789abcdef" for c in v.lower()) and v == v.lower()


def _v3_load(man):
    """manifest_schema 3 (M9-F10): v2 scope PLUS strict provenance
    inputs and per-batch fixture bindings. Legacy v2 manifests remain
    loadable (labelled LEGACY-V2 by the checkers) but do NOT establish
    the v3 bindings."""
    man, errs = _v2_load(man)
    if man is None:
        return None, errs
    if not (isinstance(man.get("generator"), dict)
            and man["generator"].get("name") == "gen-run-manifest.py"
            and man["generator"].get("version") == "2"):
        errs.append("MANIFEST-MALFORMED:generator must be "
                    "gen-run-manifest.py version 2 for schema 3")
    inputs = man.get("inputs")
    if not isinstance(inputs, dict):
        errs.append("MANIFEST-MALFORMED:inputs not object")
        inputs = {}
    unknown = sorted(set(inputs) - {"linker_sha256", "fixtures",
                                    "target_manifest_sha256"})
    if unknown:
        errs.append("MANIFEST-MALFORMED:inputs unknown keys %s" % unknown)
    if not _is_hex64(inputs.get("linker_sha256")):
        errs.append("MANIFEST-MALFORMED:inputs.linker_sha256 missing/not "
                    "lowercase hex64")
    # PR-J D-1: the target-manifest binding is MANDATORY for schema 3
    # (the current production contract): absent / null / malformed is a
    # load rejection, never a silently-downgraded "no binding declared"
    # path. Legacy v2 manifests keep the pre-F10 behaviour and are
    # labelled LEGACY-V2 by the checkers (they never establish v3
    # provenance guarantees).
    if not _is_hex64(inputs.get("target_manifest_sha256")):
        errs.append("MANIFEST-MALFORMED:inputs.target_manifest_sha256 "
                    "missing/not lowercase hex64 (MANDATORY for schema 3 "
                    "— PR-J D-1; a missing binding is not a downgrade "
                    "path)")
    fixtures = inputs.get("fixtures")
    if not isinstance(fixtures, dict) or not fixtures or not all(
            isinstance(k, str) and k and _is_hex64(v)
            for k, v in fixtures.items()):
        errs.append("MANIFEST-MALFORMED:inputs.fixtures missing/not "
                    "non-empty {basename: hex64}")
        fixtures = {}
    for b in man.get("batches", []):
        if not isinstance(b, dict) or not _is_str_ne(b.get("fixture")) \
                or not _is_hex64(b.get("fixture_sha256")):
            errs.append("MANIFEST-BATCHES:%s missing fixture/fixture_sha256 "
                        "binding" % b.get("id") if isinstance(b, dict)
                        else "batch entry malformed")
        elif fixtures and b["fixture"] not in fixtures:
            errs.append("MANIFEST-BATCHES:%s fixture %r not declared in "
                        "inputs.fixtures" % (b["id"], b["fixture"]))
        elif fixtures and fixtures.get(b["fixture"]) != b["fixture_sha256"]:
            errs.append("MANIFEST-BATCHES:%s fixture_sha256 %r != declared "
                        "%r" % (b["id"], b["fixture_sha256"],
                                fixtures.get(b["fixture"])))
    if errs:
        return None, errs[:20]
    return man, []


def manifest_errors(man, recs, side):
    """Legacy v1 scope: record count + case set ONLY (execution scope —
    config matrix, settings, batches, identities — is NOT established by
    a v1 manifest; checkers label the result LEGACY-V1)."""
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


def manifest_scope_errors(man, sides, partial=False):
    """v2 execution-scope validation (concept 2), applied to EVERY side
    (original AND replay must each satisfy the manifest). Establishes:
    every required case/config pair exists EXACTLY once (duplicates are
    rejected earlier by the structural layer); no undeclared pair; no
    missing/substituted config; config ids agree with the declared
    requested AND effective compiler settings; target/mode/engine/
    evidence-level/seed identity; corpus version; immutable fixture
    identities; batch plan agreement.

    partial=True (M9-F09 summarizer quota-stop mode only): missing
    count/config/membership is NOT an error (the caller returns
    PARTIAL); present records must still be a declared subset with
    correct settings/identities. Replay checkers always use the
    default complete mode.

    sides: list of (label, records)."""
    errs = []
    cfg_map = {c["id"]: c for c in man["configs"]}
    fixtures = (man.get("inputs") or {}).get("fixtures") or {}
    fixture_hashes = set(fixtures.values())
    for side, recs in sides:
        if not partial and len(recs) != man["record_count"]:
            errs.append("MANIFEST-COUNT:side %s:expected %d got %d"
                        % (side, man["record_count"], len(recs)))
        got_cfgs = set(r.get("config") for r in recs)
        unknown = sorted(got_cfgs - set(cfg_map))
        missing_cfg = sorted(set(cfg_map) - got_cfgs)
        if unknown:
            errs.append("MANIFEST-CONFIG-UNKNOWN:side %s:%s"
                        % (side, unknown))
        if missing_cfg and not partial:
            errs.append("MANIFEST-CONFIG-MISSING:side %s:%s"
                        % (side, missing_cfg))
        for cid in sorted(set(cfg_map) & got_cfgs):
            want = set(man["membership"].get(cid, []))
            got = set(r.get("case") for r in recs if r.get("config") == cid)
            miss = sorted(want - got)
            extra = sorted(got - want)
            if (miss and not partial) or extra:
                errs.append("MANIFEST-MEMBERSHIP:side %s:config %s:"
                            "missing %s extra %s"
                            % (side, cid, miss, extra))
        for r in recs:
            cid = r.get("config")
            c = cfg_map.get(cid)
            tag = "%s:%s/%s" % (side, r.get("case"), cid)
            if c:
                for f in ("opt_requested", "lto_requested"):
                    if r.get(f) != c[f]:
                        errs.append("MANIFEST-CONFIG-SETTINGS:%s:%s:"
                                    "record %r declared %r"
                                    % (tag, f, r.get(f), c[f]))
                for f in ("opt_effective", "lto_effective"):
                    if r.get(f) != c[f]:
                        errs.append("MANIFEST-CONFIG-SETTINGS:%s:%s:"
                                    "record %r declared %r"
                                    % (tag, f, r.get(f), c[f]))
            for f in ("target", "mode", "engine", "engine_version",
                      "evidence_level"):
                if f not in r:
                    errs.append("MANIFEST-IDENTITY:%s:missing %s"
                                % (tag, f))
                elif r[f] != man[f]:
                    errs.append("MANIFEST-IDENTITY:%s:%s:record %r "
                                "declared %r" % (tag, f, r[f], man[f]))
            if "seed" not in r:
                errs.append("MANIFEST-SEED:%s:seed missing" % tag)
            elif r["seed"] != man["seed"]:
                errs.append("MANIFEST-SEED:%s:record %r declared %r"
                            % (tag, r["seed"], man["seed"]))
            if "corpus_version" in r and r["corpus_version"] != \
                    man["corpus"]["version"]:
                errs.append("MANIFEST-CORPUS:%s:record %r declared %r"
                            % (tag, r["corpus_version"],
                               man["corpus"]["version"]))
            # QA D1 (M12): the corpus IS a declared immutable input — bind
            # its content hash like the fixtures (same F07 attack class:
            # a declared input not validated). Schema-1 records predate
            # corpus identity (no corpus_sha256 field) and are skipped;
            # schema-2 records always carry it (a null fails the binding).
            if "corpus_sha256" in r and r["corpus_sha256"] != \
                    man["corpus"]["sha256"]:
                errs.append("MANIFEST-CORPUS-SHA:%s:record %r declared %r"
                            % (tag, r["corpus_sha256"],
                               man["corpus"]["sha256"]))
            if man.get("manifest_schema") == 3:
                # M9-F10 provenance bindings (v3 only; v2 keeps the
                # set-membership fixture check below).
                bc = man["batch_count"]
                if r.get("work") != man["work"]:
                    errs.append("MANIFEST-WORK:%s:record work %r declared "
                                "%r" % (tag, r.get("work"), man["work"]))
                _inputs = man.get("inputs") or {}
                if _is_hex64(_inputs.get("linker_sha256")) and \
                        r.get("linker_sha256") != _inputs["linker_sha256"]:
                    errs.append("MANIFEST-LINKER:%s:record %r declared %r"
                                % (tag, r.get("linker_sha256"),
                                   _inputs["linker_sha256"]))
                # PR-J D-1: _v3_load guarantees a valid hex64 binding, so
                # the record-side comparison is UNCONDITIONAL — a record
                # without manifest_sha256 (or with a substituted one) is
                # rejected, never skipped via an absent-binding path.
                if r.get("manifest_sha256") != \
                        _inputs["target_manifest_sha256"]:
                    errs.append("MANIFEST-TARGET-MANIFEST:%s:record %r "
                                "declared %r"
                                % (tag, r.get("manifest_sha256"),
                                   _inputs["target_manifest_sha256"]))
                _bmap = {b["id"]: b for b in man.get("batches", [])
                         if isinstance(b, dict) and b.get("id")}
                if "batch_id" in r:
                    _b = _bmap.get(r.get("batch_id"))
                    if _b is None:
                        errs.append("MANIFEST-BATCH:%s:unknown batch_id %r"
                                    % (tag, r.get("batch_id")))
                    else:
                        if r.get("case") not in _b.get("cases", []):
                            errs.append("MANIFEST-BATCH:%s:case %r not in "
                                        "batch %s"
                                        % (tag, r.get("case"), _b["id"]))
                        if r.get("fixture_sha256") != \
                                _b.get("fixture_sha256"):
                            errs.append("MANIFEST-FIXTURE:%s:record "
                                        "fixture %r != batch %s fixture %r"
                                        % (tag, r.get("fixture_sha256"),
                                           _b["id"],
                                           _b.get("fixture_sha256")))
                        if not _is_hex64(r.get("bin_sha256")):
                            errs.append("MANIFEST-BIN:%s:bin_sha256 %r "
                                        "not hex64 (batch artifact "
                                        "attribution)"
                                        % (tag, r.get("bin_sha256")))
                elif bc > 1:
                    errs.append("MANIFEST-BATCH:%s:batch_id absent "
                                "(plan declares %d batches)"
                                % (tag, bc))
                elif fixture_hashes and r.get("fixture_sha256") not in \
                        fixture_hashes:
                    errs.append("MANIFEST-FIXTURE:%s:record fixture %r "
                                "not among declared %s"
                                % (tag, r.get("fixture_sha256"),
                                   sorted(fixtures)))
            elif fixture_hashes and r.get("fixture_sha256") not in \
                    fixture_hashes:
                errs.append("MANIFEST-FIXTURE:%s:record fixture %r not "
                            "among declared %s"
                            % (tag, r.get("fixture_sha256"),
                               sorted(fixtures)))
            bc = man["batch_count"]
            if "batch_count" in r:
                if r["batch_count"] != bc:
                    errs.append("MANIFEST-BATCH:%s:record batch_count %r "
                                "plan %d" % (tag, r["batch_count"], bc))
            elif bc > 1:
                errs.append("MANIFEST-BATCH:%s:batch_count absent "
                            "(plan declares %d)" % (tag, bc))
    return errs[:20]


def corpus_binding_errors(recs, man, corpus_path, schema=2):
    """PR-J D-6 + D-2 adjacent — bind records to the AUTHORITATIVE corpus
    and re-derive the expected side independently (E06/E07: the oracle
    never trusts mutually consistent fields from the same observation).

    The corpus JSON is a committed oracle-side input (like evaluator.py):
    its file hash must equal the manifest's corpus.sha256. Then, per
    record: case membership, category/expr_c/rule identity, case_type,
    case_value, the expected_hex re-derivation (eval_case + emit_hex —
    the evaluator over the corpus AST, never the recorded value), and
    the CANONICAL frame length (2 + sum of 2*width_bytes over executed
    cases in corpus order — derivable from the corpus types alone, so a
    uniformly-wrong frame_len is detected too).

    A null case_value has no scalar emission: CORPUS-VALUE still binds
    it to the corpus entry; the hex re-derivation is skipped for that
    record (explicit limitation, not a silent pass).

    Schema 1 predates corpus identity — the caller must not invoke this
    for schema 1 (returns CORPUS-MALFORMED if it does).
    """
    import hashlib
    import json as _json
    import evaluator as EV
    errs = []
    if schema != 2:
        return ["CORPUS-MALFORMED:corpus binding applies to schema 2 "
                "only (got schema %r)" % schema]
    try:
        with open(corpus_path, "rb") as fh:
            raw = fh.read()
    except OSError as ex:
        return ["CORPUS-IO:%s" % ex]
    want_sha = (man.get("corpus") or {}).get("sha256")
    if not _is_hex64(want_sha):
        return ["CORPUS-MALFORMED:manifest corpus.sha256 not lowercase "
                "hex64 (%r)" % want_sha]
    got_sha = hashlib.sha256(raw).hexdigest()
    if got_sha != want_sha:
        errs.append("CORPUS-SHA:corpus file %s hashes %s != manifest "
                    "corpus.sha256 %s" % (corpus_path, got_sha, want_sha))
    try:
        corpus = _json.loads(raw.decode("utf-8"))
    except (ValueError, UnicodeDecodeError) as ex:
        errs.append("CORPUS-MALFORMED:corpus file not valid JSON: %s" % ex)
        corpus = None
    if errs:
        return errs[:20]
    try:
        corpus = EV._gate_corpus(corpus)
    except (ValueError, KeyError) as ex:
        return ["CORPUS-MALFORMED:corpus failed evaluator gating: %s" % ex]
    case_map = {}
    exec_types = []
    for c in corpus.get("cases", []):
        if not isinstance(c, dict) or not c.get("executed", True):
            continue
        cid = c.get("id")
        if not isinstance(cid, str) or cid in case_map:
            errs.append("CORPUS-MALFORMED:executed case id %r missing or "
                        "duplicate" % cid)
            continue
        case_map[cid] = c
        try:
            exec_types.append(EV.ty(c["type"]).width // 8)
        except (KeyError, ValueError) as ex:
            errs.append("CORPUS-ORACLE:case %r type %r not derivable: %s"
                        % (cid, c.get("type"), ex))
    canonical_len = 2 + sum(2 * w for w in exec_types)
    if errs:
        return errs[:20]
    cache = {}

    def derive(cid):
        """(expected_hex, err) for one corpus case — cached, oracle-side."""
        if cid in cache:
            return cache[cid]
        entry = case_map[cid]
        try:
            res = EV.eval_case(entry, corpus)
            hexd = EV.emit_hex(entry, res)
            out = (hexd, None)
        except EV.Reject as ex:
            out = (None, "CORPUS-ORACLE:case %r not emittable: %s"
                   % (cid, ex))
        except EV.Ledger as ex:
            out = (None, "CORPUS-ORACLE:case %r impl-defined/ledgered: %s"
                   % (cid, ex))
        except Exception as ex:   # fail-closed: never guess
            out = (None, "CORPUS-ORACLE:case %r derivation failed: %s: %s"
                   % (cid, type(ex).__name__, ex))
        cache[cid] = out
        return out

    for r in recs:
        cid = r.get("case")
        tag = "%s/%s" % (cid, r.get("config"))
        entry = case_map.get(cid)
        if entry is None:
            errs.append("CORPUS-CASE:%s:case not in the corpus executed "
                        "set" % tag)
            continue
        for f in ("category", "expr_c", "rule"):
            if f in r and r.get(f) != entry.get(f):
                errs.append("CORPUS-FIELD:%s:%s %r != corpus %r"
                            % (tag, f, r.get(f), entry.get(f)))
        if r.get("case_type") != entry.get("type"):
            errs.append("CORPUS-TYPE:%s:case_type %r != corpus type %r"
                        % (tag, r.get("case_type"), entry.get("type")))
        if r.get("case_value") != entry.get("value"):
            errs.append("CORPUS-VALUE:%s:case_value %r != corpus value %r"
                        % (tag, r.get("case_value"), entry.get("value")))
        # per record (a substitution may touch only some configs of a
        # case): the derivation itself is cached per case id.
        hexd, derr = derive(cid)
        if derr:
            errs.append(derr)
        elif hexd is not None and r.get("expected_hex") != hexd:
            errs.append("CORPUS-EXPECTED:%s:expected_hex %r != "
                        "oracle re-derivation %r"
                        % (tag, r.get("expected_hex"), hexd))
        if r.get("frame_len") != canonical_len:
            errs.append("FRAME-WIDTH:%s:frame_len %r != canonical %d "
                        "(2 + sum of 2*width_bytes over executed corpus "
                        "cases in corpus order)"
                        % (tag, r.get("frame_len"), canonical_len))
    return errs[:20]


def key_aligned_diffs(old, new, stable):
    """Compare two validated streams by record IDENTITY (case, config) —
    not by stream position (M9-F07: record identities compared
    consistently; membership is order-insensitive by documented policy).
    Returns (diffs, identity_error): exactly one is not None."""
    old_by = {(r["case"], r["config"]): r for r in old}
    new_by = {(r["case"], r["config"]): r for r in new}
    if len(old) != len(new):
        return None, "record count %d vs %d" % (len(old), len(new))
    only_old = sorted(k for k in old_by if k not in new_by)
    only_new = sorted(k for k in new_by if k not in old_by)
    if only_old or only_new:
        return None, ("record identity mismatch (equal counts): "
                      "only-old %s only-new %s" % (only_old, only_new))
    diffs = []
    for k in sorted(old_by):
        a, b = old_by[k], new_by[k]
        for f in stable:
            if a.get(f) != b.get(f):
                diffs.append("%s/%s.%s: %r != %r"
                             % (k[0], k[1], f, a.get(f), b.get(f)))
    return diffs, None


def failed_verdict_count(recs):
    return sum(1 for r in recs if r.get("verdict") == "FAIL")