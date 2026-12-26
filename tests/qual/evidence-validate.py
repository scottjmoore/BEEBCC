#!/usr/bin/env python3
"""BeebCC M9-F09 — shared fail-closed evidence validation for summarizers.

The summarizers (summarize-eval.py / summarize.py) previously counted
whatever records happened to be present: empty streams, duplicate
records, missing observations and duplicated negative controls all
returned PASS. This module is the single completeness contract used
by BOTH summarizers before any verdict is written:

  1. Observation stream structure — delegated to replay-validate.py
     (validate_stream): non-empty, well-formed JSON objects, schema
     gate, required fields + types, duplicate (case, config) reject,
     stream-level run/manifest/corpus identity. BUILD records are
     validated separately (they are failure evidence, never comparisons).
  2. Identity against the invocation: every record's run/revision must
     match the summarizer's --run-id/--rev.
  3. Semantic consistency: verdict must be PASS or FAIL; a PASS must
     have expected == observed (non-empty), adapter_status COMPLETE
     and rc 0; a FAIL must not have all of those (a "FAIL" with a
     perfect execution is contradictory evidence, not a failure).
  4. Execution-scope completeness against the pre-execution plan
     manifest (manifest_schema 2 via replay-validate.manifest_scope_
     errors; legacy v1 via manifest_errors) — when a quota stop is
     declared the check runs in partial mode (present records must be
     a declared subset; missing records are PARTIAL, never PASS).
  5. Negative controls: every expected NC id exactly once, no unknown
     ids, every status DETECTED (SKIPPED only under a declared quota
     stop). NOT-DETECTED / NOT-RUN / malformed / missing / duplicate
     controls are validation failures.

Any validation error => FAIL (exit 1 from the summarizer), never
PASS. A PASS string in the data is not sufficient evidence.
"""

import importlib.util
import json
import os
import re
import tempfile

_here = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "replay_validate", os.path.join(_here, "replay-validate.py"))
rv = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rv)

EXP_FIELD = {1: "expected_ascii", 2: "expected_hex"}
OBS_FIELD = {1: "observed_ascii", 2: "observed_hex"}


def _is_int(v):
    return isinstance(v, int) and not isinstance(v, bool)


def validate_summary_stream(path, schema, required, run_id, rev):
    """Returns (comparison_recs, build_recs, errors)."""
    try:
        with open(path, "r") as fh:
            lines = fh.readlines()
    except (OSError, UnicodeDecodeError) as ex:
        return [], [], ["STREAM-IO:%s" % ex]
    nonblank = [(i, ln) for i, ln in enumerate(lines, 1) if ln.strip()]
    if not nonblank:
        return [], [], ["EMPTY-EVIDENCE:0 records — %s" % path]
    errors, build_recs, kept = [], [], []
    for lineno, line in nonblank:
        try:
            rec = json.loads(line)
        except ValueError as ex:
            errors.append("MALFORMED-JSON:line %d: %s" % (lineno, ex))
            continue
        if not isinstance(rec, dict):
            errors.append("RECORD-NOT-OBJECT:line %d" % lineno)
            continue
        if rec.get("schema") != schema:
            errors.append("UNSUPPORTED-SCHEMA:line %d: got %r want %d"
                          % (lineno, rec.get("schema"), schema))
            continue
        if rec.get("case") == "BUILD":
            # Failure evidence only: must be an explicit FAIL with a
            # diagnostic and a config; it is never a comparison.
            if rec.get("verdict") != "FAIL" or not isinstance(
                    rec.get("diagnostic"), str) or not rec.get("diagnostic") \
                    or not isinstance(rec.get("config"), str) \
                    or not rec.get("config"):
                errors.append("BUILD-RECORD-INVALID:line %d" % lineno)
                continue
            if run_id and rec.get("run") != run_id:
                errors.append("IDENTITY-INCONSISTENT:BUILD run line %d: "
                              "%r != %r" % (lineno, rec.get("run"), run_id))
            build_recs.append(rec)
            continue
        kept.append(line.rstrip("\n"))
    if errors:
        return [], build_recs, errors[:20]
    # Structural validation of the comparison records (replay-validate).
    fd, tmp = tempfile.mkstemp(prefix="evidence-validate-",
                               suffix=".jsonl")
    try:
        with os.fdopen(fd, "w") as fh:
            for ln in kept:
                fh.write(ln + "\n")
        recs, serrs = rv.validate_stream(tmp, schema, required)
    finally:
        try:
            os.unlink(tmp)
        except OSError:
            pass
    if serrs:
        return [], build_recs, serrs
    # Identity vs invocation + semantic consistency.
    expf, obsf = EXP_FIELD[schema], OBS_FIELD[schema]
    for r in recs:
        tag = "%s/%s" % (r.get("case"), r.get("config"))
        if run_id and r.get("run") != run_id:
            errors.append("IDENTITY-INCONSISTENT:%s:run %r != %r"
                          % (tag, r.get("run"), run_id))
        if rev and r.get("revision") != rev:
            errors.append("IDENTITY-INCONSISTENT:%s:revision %r != %r"
                          % (tag, r.get("revision"), rev))
        v = r.get("verdict")
        if v not in ("PASS", "FAIL"):
            errors.append("VERDICT-INVALID:%s:verdict %r" % (tag, v))
            continue
        good = (r.get(expf) and r.get(expf) == r.get(obsf)
                and r.get("adapter_status") == "COMPLETE"
                and r.get("rc") == 0)
        if v == "PASS" and not good:
            errors.append("VERDICT-INCONSISTENT:%s:PASS with expected=%r "
                          "observed=%r adapter_status=%r rc=%r"
                          % (tag, r.get(expf), r.get(obsf),
                             r.get("adapter_status"), r.get("rc")))
        if v == "FAIL" and good:
            errors.append("VERDICT-INCONSISTENT:%s:FAIL with matching "
                          "expected/observed, COMPLETE adapter and rc 0"
                          % tag)
        # PR-J D-2: the previous local frame_len check (positive int when
        # present) was too weak — 999 and null passed (reproduced at
        # 4ef56cb). Frame validity now lives in the SINGLE structural
        # source (replay-validate.validate_stream): FRAME-LEN on PASS
        # records, FRAME-LEN-UNIFORM across the stream, and — where a
        # corpus is supplied — FRAME-WIDTH against the independently
        # derived canonical length. No local duplicate here (E06).
    if errors:
        return [], build_recs, errors[:20]
    return recs, build_recs, []


def validate_corpus_binding(man, recs, corpus_path):
    """PR-J D-6/D-2 adjacent: corpus + oracle binding for the summary
    path (delegates to replay-validate.corpus_binding_errors — single
    source shared with the replay checkers). Returns an error list."""
    return rv.corpus_binding_errors(recs, man, corpus_path, schema=2)


def validate_manifest_scope(man, recs, partial=False):
    """Scope errors for summarizer use. partial=True: quota stop —
    present records must be a declared subset, missing is not an
    error here (the caller returns PARTIAL)."""
    if man.get("manifest_schema") in (2, 3):
        return rv.manifest_scope_errors(man, [("summary", recs)],
                                        partial=partial)
    if partial:
        # v1 legacy: only reject undeclared cases in partial mode.
        want = set(man.get("cases", []))
        extra = sorted({r.get("case") for r in recs} - want)
        return ["MANIFEST-CASES:summary:extra %s" % extra] if extra else []
    return rv.manifest_errors(man, recs, "summary")


_NC_RE = re.compile(r"^(NC\d+)(?:-(NC\d+))?[^:]*:\s*(.*)$")


def validate_negctl(path, expected_ids, quota_stop=False):
    """Returns (detected_ids, skipped_ids, errors)."""
    try:
        with open(path, "r") as fh:
            lines = [l.rstrip("\n") for l in fh if l.strip()]
    except (OSError, UnicodeDecodeError) as ex:
        return [], [], ["NEGCTL-IO:%s" % ex]
    if not lines:
        return [], [], ["NEGCTL-EMPTY:0 control lines in %s" % path]
    errors, seen, detected, skipped = [], {}, [], []
    for lineno, line in enumerate(lines, 1):
        m = _NC_RE.match(line)
        if not m:
            errors.append("NEGCTL-MALFORMED:line %d: %r" % (lineno, line))
            continue
        first, second, rest = m.group(1), m.group(2), m.group(3)
        ids = []
        if second:
            a, b = int(first[2:]), int(second[2:])
            if b < a:
                errors.append("NEGCTL-MALFORMED:line %d: reversed range "
                              "%s-%s" % (lineno, first, second))
                continue
            ids = ["NC%d" % n for n in range(a, b + 1)]
        else:
            ids = [first]
        if "NOT-DETECTED" in rest:
            status = "NOT-DETECTED"
        elif "NOT-RUN" in rest:
            status = "NOT-RUN"
        elif "SKIPPED" in rest:
            status = "SKIPPED"
        elif "DETECTED" in rest:
            status = "DETECTED"
        else:
            errors.append("NEGCTL-MALFORMED:line %d: no recognised "
                          "status in %r" % (lineno, line))
            continue
        if second and status != "SKIPPED":
            errors.append("NEGCTL-MALFORMED:line %d: range only allowed "
                          "for SKIPPED" % lineno)
            continue
        for cid in ids:
            if cid in seen:
                errors.append("NEGCTL-DUPLICATE:%s:line %d (first line %d)"
                              % (cid, lineno, seen[cid]))
            else:
                seen[cid] = lineno
            if cid not in expected_ids:
                errors.append("NEGCTL-UNKNOWN:%s:line %d" % (cid, lineno))
        if status == "DETECTED":
            detected.extend(ids)
        elif status == "SKIPPED":
            if not quota_stop:
                errors.append("NEGCTL-SKIPPED:%s:line %d (no quota stop "
                              "declared)" % (first, lineno))
            skipped.extend(ids)
        else:  # NOT-DETECTED / NOT-RUN
            errors.append("NEGCTL-%s:%s:line %d" % (status, first, lineno))
    missing = [c for c in expected_ids if c not in seen]
    if missing:
        errors.append("NEGCTL-MISSING:%s" % ",".join(missing))
    return detected, skipped, errors


def load_manifest_checked(path):
    """Returns (manifest, errors)."""
    if not path:
        return None, ["MANIFEST-ABSENT:no --manifest given"]
    man, errs = rv.load_manifest(path)
    if errs:
        return None, errs
    return man, []
