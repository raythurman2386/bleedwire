#!/usr/bin/env bash
# Benchmark harness and CI regression gate for bleedwire.
#
# Usage:
#   bash scripts/bench.sh
#   BIN=/path/to/bleedwire bash scripts/bench.sh
#   BENCH_ITERS=5 BENCH_JSON_OUT=/tmp/bench.json bash scripts/bench.sh
#
# Measures wall time (median ms) and peak RSS (max MB across iterations) on
# bleedwire's own repository across 6 core workloads:
#   1. cold_map       (--no-cache --top-k=50)
#   2. warm_map       (--cache=... --top-k=50)
#   3. for_task       (--cache=... --for=parse_cache_roundtrip)
#   4. impact         (--cache=... --impact=xml_escape)
#   5. test_gate      (--cache=... --test-gate=xml_escape)
#   6. quality_panel  (--cache=... --quality-panel)
#
# Uses /usr/bin/time -v when available for per-process peak RSS, with a portable
# Python resource.getrusage fallback. Enforces env-overridable ceilings and exits
# non-zero if any ceiling is exceeded.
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

if [[ ! -x "$BIN" ]]; then
  printf 'bench: FAIL: binary not executable: %s (build target/bleedwire or set BIN=...)\n' "$BIN" >&2
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  printf 'bench: FAIL: python3 is required to run scripts/bench.sh\n' >&2
  exit 1
fi

python3 - "$BIN" "$ROOT_DIR" <<'PY'
import json
import os
import re
import resource
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

bin_path, root_dir = sys.argv[1:3]

target = os.environ.get("BENCH_TARGET", "src")
exclude = os.environ.get("BENCH_EXCLUDE", "vendor/blood-syntax")
iters = max(1, int(os.environ.get("BENCH_ITERS", "3")))
json_out = os.environ.get("BENCH_JSON_OUT", "")

ceilings_ms = {
    "cold_map": float(os.environ.get("BENCH_MAX_COLD_MAP_MS", "2000")),
    "warm_map": float(os.environ.get("BENCH_MAX_WARM_MAP_MS", "1000")),
    "for_task": float(os.environ.get("BENCH_MAX_FOR_MS", "1000")),
    "impact": float(os.environ.get("BENCH_MAX_IMPACT_MS", "1000")),
    "test_gate": float(os.environ.get("BENCH_MAX_TEST_GATE_MS", "1000")),
    "quality_panel": float(os.environ.get("BENCH_MAX_QUALITY_PANEL_MS", "1500")),
}
max_rss_mb = float(os.environ.get("BENCH_MAX_RSS_MB", "256"))

gnu_time = "/usr/bin/time" if os.path.isfile("/usr/bin/time") and os.access("/usr/bin/time", os.X_OK) else None
rss_re = re.compile(r"Maximum resident set size \(kbytes\):\s*(\d+)")


def run_measured(args, allow_rcs=(0,)):
    cmd = [bin_path, target]
    if exclude:
        cmd.append(f"--exclude={exclude}")
    cmd.extend(args)

    t0 = time.perf_counter()
    if gnu_time:
        proc = subprocess.run(
            [gnu_time, "-v"] + cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
            cwd=root_dir,
        )
        wall_ms = (time.perf_counter() - t0) * 1000.0
        rc = proc.returncode
        m = rss_re.search(proc.stderr)
        rss_kb = int(m.group(1)) if m else 0
    else:
        proc = subprocess.run(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
            cwd=root_dir,
        )
        wall_ms = (time.perf_counter() - t0) * 1000.0
        rc = proc.returncode
        # On Linux ru_maxrss is KiB; on macOS it is bytes.
        raw_rss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
        rss_kb = int(raw_rss // 1024) if sys.platform == "darwin" else int(raw_rss)

    if rc not in allow_rcs:
        raise RuntimeError(
            f"benchmark command exited {rc} (allowed {allow_rcs}): {' '.join(cmd)}\n"
            f"{proc.stderr.strip()}"
        )
    return wall_ms, rss_kb / 1024.0


results = []
failures = []

with tempfile.TemporaryDirectory(prefix="bleedwire-bench-cache-") as cache_dir:
    # Prime cache once before warm benchmarks.
    run_measured([f"--cache={cache_dir}", "--top-k=50"])

    workloads = [
        ("cold_map", ["--no-cache", "--top-k=50"], (0,)),
        ("warm_map", [f"--cache={cache_dir}", "--top-k=50"], (0,)),
        ("for_task", [f"--cache={cache_dir}", "--for=parse_cache_roundtrip"], (0,)),
        ("impact", [f"--cache={cache_dir}", "--impact=xml_escape"], (0,)),
        ("test_gate", [f"--cache={cache_dir}", "--test-gate=xml_escape"], (0, 4, 6)),
        ("quality_panel", [f"--cache={cache_dir}", "--quality-panel"], (0,)),
    ]

    for name, args, allow_rcs in workloads:
        walls = []
        rss_vals = []
        for _ in range(iters):
            w_ms, rss_mb = run_measured(args, allow_rcs=allow_rcs)
            walls.append(w_ms)
            rss_vals.append(rss_mb)

        med_ms = statistics.median(walls)
        peak_rss_mb = max(rss_vals)
        ms_ceil = ceilings_ms[name]
        ok_time = med_ms <= ms_ceil
        ok_rss = peak_rss_mb <= max_rss_mb
        ok = ok_time and ok_rss

        if not ok_time:
            failures.append(f"[{name}] median wall {med_ms:.1f} ms exceeded ceiling {ms_ceil:.1f} ms")
        if not ok_rss:
            failures.append(f"[{name}] peak RSS {peak_rss_mb:.1f} MB exceeded ceiling {max_rss_mb:.1f} MB")

        results.append(
            {
                "name": name,
                "iters": iters,
                "median_ms": round(med_ms, 2),
                "min_ms": round(min(walls), 2),
                "max_ms": round(max(walls), 2),
                "ceiling_ms": ms_ceil,
                "peak_rss_mb": round(peak_rss_mb, 2),
                "rss_ceiling_mb": max_rss_mb,
                "passed": ok,
            }
        )

rss_source = "/usr/bin/time -v" if gnu_time else "resource.getrusage"
print(f"bleedwire benchmark summary (target={target}, exclude={exclude or 'none'}, iters={iters}, rss={rss_source})")
print(f"{'Workload':<16} {'Median(ms)':>11} {'Ceiling(ms)':>12} {'PeakRSS(MB)':>12} {'MaxRSS(MB)':>11} {'Status'}")
print("-" * 74)
for r in results:
    status = "PASS" if r["passed"] else "FAIL"
    print(
        f"{r['name']:<16} {r['median_ms']:>11.1f} {r['ceiling_ms']:>12.1f} "
        f"{r['peak_rss_mb']:>12.1f} {r['rss_ceiling_mb']:>11.1f} {status}"
    )
print("-" * 74)

payload = {
    "schema": "bleedwire.bench-result/v1",
    "target": target,
    "exclude": exclude,
    "iters": iters,
    "rss_source": rss_source,
    "results": results,
    "failures": failures,
    "passed": not failures,
}

if json_out:
    with open(json_out, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, indent=2)
        fh.write("\n")

if failures:
    print("bench: FAILURES:", file=sys.stderr)
    for msg in failures:
        print(f"  - {msg}", file=sys.stderr)
    sys.exit(1)

print("bench: ALL GATES PASSED")
PY
