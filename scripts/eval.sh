#!/usr/bin/env bash
# Held-out Blood evaluation suite runner for bleedwire.
#
# Usage:
#   bash scripts/eval.sh
#   BIN=/path/to/bleedwire bash scripts/eval.sh
#   EVAL_JSON_OUT=/tmp/eval-summary.json bash scripts/eval.sh
#
# Runs bleedwire against the held-out workspace in evals/corpus/ using the
# declarative cases and thresholds in evals/cases.json. Prints a structured
# summary table and exits non-zero on any metric regression or forbidden hit.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

if [[ -z "${BIN:-}" ]]; then
  BIN="$ROOT_DIR/target/bleedwire"
else
  case "$BIN" in
    /*) ;;
    *) BIN="$(pwd)/$BIN" ;;
  esac
fi

CASES_FILE="${EVAL_CASES:-$ROOT_DIR/evals/cases.json}"
JSON_OUT="${EVAL_JSON_OUT:-}"

if [[ ! -x "$BIN" ]]; then
  if [[ "${EVAL_AUTO_BUILD:-0}" == "1" ]] && command -v blood >/dev/null 2>&1; then
    mkdir -p "$ROOT_DIR/target"
    (cd "$ROOT_DIR" && blood build bleedwire.main --release --opt 3 --lto full -o "$BIN")
  else
    printf 'eval: FAIL: binary not executable: %s (build target/bleedwire or set BIN=...)\n' "$BIN" >&2
    exit 1
  fi
fi

if ! command -v python3 >/dev/null 2>&1; then
  printf 'eval: FAIL: python3 is required to run evals/cases.json\n' >&2
  exit 1
fi

[[ -f "$CASES_FILE" ]] || {
  printf 'eval: FAIL: cases file not found: %s\n' "$CASES_FILE" >&2
  exit 1
}

python3 - "$BIN" "$ROOT_DIR" "$CASES_FILE" "$JSON_OUT" <<'PY'
import json
import os
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

bin_path, root_dir, cases_file, json_out = sys.argv[1:5]

with open(cases_file, "r", encoding="utf-8") as fh:
    suite = json.load(fh)

corpus_dir = os.path.join(root_dir, suite["corpus"])
if not os.path.isdir(corpus_dir):
    print(f"eval: FAIL: corpus directory missing: {corpus_dir}", file=sys.stderr)
    sys.exit(1)

thresholds = suite["thresholds"]
failures = []


def run_bw(args, allow_rcs=(0,)):
    cmd = [bin_path, corpus_dir] + args
    proc = subprocess.run(cmd, capture_output=True, text=True, cwd=root_dir)
    if proc.returncode not in allow_rcs:
        raise RuntimeError(
            f"command exited {proc.returncode} (allowed {allow_rcs}): {' '.join(cmd)}\n"
            f"stderr: {proc.stderr.strip()}"
        )
    return proc.returncode, proc.stdout, proc.stderr


def pr_metrics(tp, fp, fn):
    prec = (tp / (tp + fp)) if (tp + fp) > 0 else 1.0
    rec = (tp / (tp + fn)) if (tp + fn) > 0 else 1.0
    return prec, rec


def eval_set_cases(category, cases, runner_fn):
    tp = fp = fn = 0
    for case in cases:
        cid = case["id"]
        got = set(runner_fn(case))
        exp = set(case["expected"])
        forb = set(case.get("forbidden", []))

        tp += len(got & exp)
        fp += len(got - exp)
        fn += len(exp - got)

        bad_forb = sorted(got & forb)
        if bad_forb:
            failures.append(f"[{category}:{cid}] forbidden symbol(s) returned: {bad_forb}")
        if got != exp:
            missing = sorted(exp - got)
            extra = sorted(got - exp)
            if missing or extra:
                failures.append(
                    f"[{category}:{cid}] mismatch missing={missing} extra={extra}"
                )
    prec, rec = pr_metrics(tp, fp, fn)
    return {
        "cases": len(cases),
        "tp": tp,
        "fp": fp,
        "fn": fn,
        "precision": prec,
        "recall": rec,
    }


# 1. --defs
def run_defs(case):
    _, out, _ = run_bw(["--no-cache", f"--defs={case['symbol']}", "--json"])
    data = json.loads(out)
    return [d["n"] for d in data.get("defs", [])]


defs_res = eval_set_cases("defs", suite["defs"], run_defs)

# 2. --callers
def run_callers(case):
    _, out, _ = run_bw(["--no-cache", f"--callers={case['symbol']}", "--json"])
    data = json.loads(out)
    return [r["n"] for r in data.get("rows", [])]


callers_res = eval_set_cases("callers", suite["callers"], run_callers)

# 3. --callees
def run_callees(case):
    _, out, _ = run_bw(["--no-cache", f"--callees={case['symbol']}", "--json"])
    data = json.loads(out)
    rows = data.get("rows", [])
    kind = case.get("filter_kind")
    if kind:
        rows = [r for r in rows if r.get("t") == kind]
    return [r["n"] for r in rows]


callees_res = eval_set_cases("callees", suite["callees"], run_callees)

# 4. --impact
def run_impact(case):
    _, out, _ = run_bw(["--no-cache", f"--impact={case['symbol']}", "--json"])
    data = json.loads(out)
    return [r["n"] for r in data.get("rows", [])]


impact_res = eval_set_cases("impact", suite["impact"], run_impact)

# 5. --for retrieval accuracy (top-1 / top-3)
for_cases = suite["for_retrieval"]
top1_hits = 0
top3_hits = 0
for_details = []
for case in for_cases:
    _, out, _ = run_bw(["--no-cache", f"--for={case['query']}", "--top-k=5", "--json"])
    data = json.loads(out)
    names = [r["n"] for r in data.get("rows", [])]
    exp = set(case["expected"])
    hit1 = bool(names[:1] and names[0] in exp)
    hit3 = any(n in exp for n in names[:3])
    if hit1:
        top1_hits += 1
    if hit3:
        top3_hits += 1
    else:
        failures.append(
            f"[for:{case['id']}] expected one of {sorted(exp)} in top-3, got {names[:3]}"
        )
    for_details.append(
        {"id": case["id"], "kind": case["kind"], "top3": names[:3], "hit1": hit1, "hit3": hit3}
    )

for_top1 = top1_hits / len(for_cases) if for_cases else 1.0
for_top3 = top3_hits / len(for_cases) if for_cases else 1.0

# 6. --test-gate
tg_tp = tg_fp = tg_fn = 0
for case in suite["test_gate"]:
    cid = case["id"]
    want_rc = case.get("expected_rc", 4)
    args = ["--no-cache", f"--test-gate={case['symbol']}"] + case.get("extra_args", []) + ["--json"]
    rc, out, _ = run_bw(args, allow_rcs=(0, 4, 6))
    if rc != want_rc:
        failures.append(f"[test-gate:{cid}] expected exit {want_rc}, got {rc}")
    data = json.loads(out)
    got = {t["n"] for t in data.get("tests", [])}
    exp = set(case["expected_tests"])
    forb = set(case.get("forbidden_tests", []))
    tg_tp += len(got & exp)
    tg_fp += len(got - exp)
    tg_fn += len(exp - got)
    bad_forb = sorted(got & forb)
    if bad_forb:
        failures.append(f"[test-gate:{cid}] forbidden test(s) returned: {bad_forb}")
    if got != exp:
        failures.append(
            f"[test-gate:{cid}] mismatch missing={sorted(exp - got)} extra={sorted(got - exp)}"
        )

tg_prec, tg_rec = pr_metrics(tg_tp, tg_fp, tg_fn)

# 7. --dead-code
dc_spec = suite["dead_code"]
_, dc_out, _ = run_bw(["--no-cache", "--dead-code", "--json"])
dc_data = json.loads(dc_out)
dc_got = {d["n"] for d in dc_data.get("dead", [])}
dc_exp = set(dc_spec["expected"])
dc_forb = set(dc_spec.get("forbidden", []))
dc_tp = len(dc_got & dc_exp)
dc_fp = len(dc_got - dc_exp)
dc_fn = len(dc_exp - dc_got)
dc_prec, dc_rec = pr_metrics(dc_tp, dc_fp, dc_fn)
if dc_got & dc_forb:
    failures.append(f"[dead-code] forbidden live symbol(s) flagged dead: {sorted(dc_got & dc_forb)}")
if dc_got != dc_exp:
    failures.append(
        f"[dead-code] mismatch missing={sorted(dc_exp - dc_got)} extra={sorted(dc_got - dc_exp)}"
    )

# 8. --clones
cl_spec = suite["clones"]
min_lines = cl_spec.get("min_lines", 6)
_, cl_out, _ = run_bw(["--no-cache", f"--clones={min_lines}", "--json"])
cl_data = json.loads(cl_out)
got_groups = {
    tuple(sorted(m["n"] for m in grp.get("rows", [])))
    for grp in cl_data.get("rows", [])
}
exp_groups = {tuple(sorted(g)) for g in cl_spec["expected_groups"]}
cl_tp = len(got_groups & exp_groups)
cl_fp = len(got_groups - exp_groups)
cl_fn = len(exp_groups - got_groups)
cl_prec, cl_rec = pr_metrics(cl_tp, cl_fp, cl_fn)
if got_groups != exp_groups:
    failures.append(
        f"[clones] mismatch missing={sorted(exp_groups - got_groups)} extra={sorted(got_groups - exp_groups)}"
    )

# 9. Deterministic XML & JSON validity + cache equivalence
det_cases = suite["determinism"]
det_passed = 0
with tempfile.TemporaryDirectory(prefix="bleedwire-eval-cache-") as cache_dir:
    for case in det_cases:
        cid = case["id"]
        base_args = case["args"]
        ok = True
        try:
            _, xml1, _ = run_bw(["--no-cache"] + base_args)
            _, xml2, _ = run_bw([f"--cache={cache_dir}"] + base_args)
            _, xml3, _ = run_bw([f"--cache={cache_dir}"] + base_args)
            if not (xml1 == xml2 == xml3):
                failures.append(f"[determinism:{cid}] XML not byte-identical across cold/cache/warm")
                ok = False
            root = ET.fromstring(xml1)
            want_root = case.get("xml_root")
            if want_root and root.tag != want_root:
                failures.append(f"[determinism:{cid}] XML root <{root.tag}> != <{want_root}>")
                ok = False

            _, js1, _ = run_bw(["--no-cache"] + base_args + ["--json"])
            _, js2, _ = run_bw([f"--cache={cache_dir}"] + base_args + ["--json"])
            if js1 != js2:
                failures.append(f"[determinism:{cid}] JSON not byte-identical across cold/warm")
                ok = False
            parsed = json.loads(js1)
            if "json_schema" in case and parsed.get("schema") != case["json_schema"]:
                failures.append(
                    f"[determinism:{cid}] JSON schema {parsed.get('schema')!r} != {case['json_schema']!r}"
                )
                ok = False
            if "json_key" in case and case["json_key"] not in parsed:
                failures.append(f"[determinism:{cid}] JSON missing key {case['json_key']!r}")
                ok = False
        except Exception as exc:
            failures.append(f"[determinism:{cid}] {exc}")
            ok = False
        if ok:
            det_passed += 1

det_rate = det_passed / len(det_cases) if det_cases else 1.0

# Gate checks against thresholds
gate_rows = [
    ("defs", f"P={defs_res['precision']:.2f} R={defs_res['recall']:.2f}",
     defs_res["precision"] >= thresholds["defs_precision_min"]
     and defs_res["recall"] >= thresholds["defs_recall_min"],
     f"P>={thresholds['defs_precision_min']:.2f} R>={thresholds['defs_recall_min']:.2f}"),
    ("callers", f"P={callers_res['precision']:.2f} R={callers_res['recall']:.2f}",
     callers_res["precision"] >= thresholds["callers_precision_min"]
     and callers_res["recall"] >= thresholds["callers_recall_min"],
     f"P>={thresholds['callers_precision_min']:.2f} R>={thresholds['callers_recall_min']:.2f}"),
    ("callees", f"P={callees_res['precision']:.2f} R={callees_res['recall']:.2f}",
     callees_res["precision"] >= thresholds["callees_precision_min"]
     and callees_res["recall"] >= thresholds["callees_recall_min"],
     f"P>={thresholds['callees_precision_min']:.2f} R>={thresholds['callees_recall_min']:.2f}"),
    ("impact", f"P={impact_res['precision']:.2f} R={impact_res['recall']:.2f}",
     impact_res["precision"] >= thresholds["impact_precision_min"]
     and impact_res["recall"] >= thresholds["impact_recall_min"],
     f"P>={thresholds['impact_precision_min']:.2f} R>={thresholds['impact_recall_min']:.2f}"),
    ("for-retrieval", f"top1={for_top1:.2f} ({top1_hits}/{len(for_cases)}) top3={for_top3:.2f} ({top3_hits}/{len(for_cases)})",
     for_top1 >= thresholds["for_top1_min"] and for_top3 >= thresholds["for_top3_min"],
     f"top1>={thresholds['for_top1_min']:.2f} top3>={thresholds['for_top3_min']:.2f}"),
    ("test-gate", f"P={tg_prec:.2f} R={tg_rec:.2f}",
     tg_prec >= thresholds["test_gate_precision_min"]
     and tg_rec >= thresholds["test_gate_recall_min"],
     f"P>={thresholds['test_gate_precision_min']:.2f} R>={thresholds['test_gate_recall_min']:.2f}"),
    ("dead-code", f"P={dc_prec:.2f} R={dc_rec:.2f}",
     dc_prec >= thresholds["dead_code_precision_min"]
     and dc_rec >= thresholds["dead_code_recall_min"],
     f"P>={thresholds['dead_code_precision_min']:.2f} R>={thresholds['dead_code_recall_min']:.2f}"),
    ("clones", f"P={cl_prec:.2f} R={cl_rec:.2f}",
     cl_prec >= thresholds["clones_precision_min"]
     and cl_rec >= thresholds["clones_recall_min"],
     f"P>={thresholds['clones_precision_min']:.2f} R>={thresholds['clones_recall_min']:.2f}"),
    ("determinism", f"pass={det_rate:.2f} ({det_passed}/{len(det_cases)})",
     det_rate >= thresholds["determinism_pass_min"],
     f"pass>={thresholds['determinism_pass_min']:.2f}"),
]

print("bleedwire held-out eval summary (corpus: evals/corpus)")
print(f"{'Category':<16} {'Metrics':<34} {'Gate':<24} {'Status'}")
print("-" * 82)
all_gates_ok = True
for name, metric_str, ok, gate_str in gate_rows:
    status = "PASS" if ok else "FAIL"
    if not ok:
        all_gates_ok = False
    print(f"{name:<16} {metric_str:<34} {gate_str:<24} {status}")
print("-" * 82)

summary = {
    "schema": "bleedwire.eval-result/v1",
    "corpus": suite["corpus"],
    "defs": defs_res,
    "callers": callers_res,
    "callees": callees_res,
    "impact": impact_res,
    "for_retrieval": {
        "cases": len(for_cases),
        "top1_hits": top1_hits,
        "top3_hits": top3_hits,
        "top1": for_top1,
        "top3": for_top3,
        "details": for_details,
    },
    "test_gate": {"precision": tg_prec, "recall": tg_rec, "tp": tg_tp, "fp": tg_fp, "fn": tg_fn},
    "dead_code": {"precision": dc_prec, "recall": dc_rec, "tp": dc_tp, "fp": dc_fp, "fn": dc_fn},
    "clones": {"precision": cl_prec, "recall": cl_rec, "tp": cl_tp, "fp": cl_fp, "fn": cl_fn},
    "determinism": {"passed": det_passed, "total": len(det_cases), "rate": det_rate},
    "failures": failures,
    "passed": all_gates_ok and not failures,
}

if json_out:
    with open(json_out, "w", encoding="utf-8") as fh:
        json.dump(summary, fh, indent=2)
        fh.write("\n")

if failures:
    print("eval: FAILURES:", file=sys.stderr)
    for msg in failures:
        print(f"  - {msg}", file=sys.stderr)

if not (all_gates_ok and not failures):
    print("eval: FAILED (one or more eval gates regressed)", file=sys.stderr)
    sys.exit(1)

print("eval: ALL GATES PASSED")
PY
