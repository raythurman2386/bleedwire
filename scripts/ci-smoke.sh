#!/usr/bin/env bash
# Portable smoke checks for a built bleedwire binary.
#
# Run from anywhere:   bash scripts/ci-smoke.sh
# Executable intent:   chmod +x scripts/ci-smoke.sh   (then ./scripts/ci-smoke.sh)
# Override the binary: BIN=/path/to/bleedwire bash scripts/ci-smoke.sh
#
# Verifies: --version/--help, bad-flag exit 2, map XML/JSON output (with external header),
# alternate flag-spelling byte determinism, row-level --max-tokens shaping, new verbs
# (--deps/--doctor/--skipped/--graph-query/--pack-task v2), parse-cache round-trip +
# --no-cache determinism, MCP initialize/tools/list/ping/exit over printf (42 tools), batch
# XML/JSON including new verbs, and self dead-code 0. Uses python3 for strict XML/JSON
# validation when available; otherwise falls back to grep checks. Works against the
# repository's own `src` tree.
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

fail() { printf 'ci-smoke: FAIL: %s\n' "$*" >&2; exit 1; }
note() { printf 'ci-smoke: %s\n' "$*"; }

[[ -x "$BIN" ]] || fail "binary not executable: $BIN (build target/bleedwire or set BIN=...)"
cd "$ROOT_DIR"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/bleedwire-smoke.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

HAS_PY=0
if command -v python3 >/dev/null 2>&1; then
  HAS_PY=1
fi

run_rc() {
  # run_rc OUTFILE-OR-EMPTY EXPECTED_RC cmd...
  local out="$1" want="$2"
  shift 2
  local rc=0
  if [[ -n "$out" ]]; then
    "$@" > "$out" || rc=$?
  else
    "$@" > /dev/null || rc=$?
  fi
  [[ "$rc" -eq "$want" ]] || fail "command exited $rc (expected $want): $*"
}

# --- version and help ---
ver="$("$BIN" --version)"
case "$ver" in
  bleedwire\ *) ;;
  *) fail "unexpected --version output: $ver" ;;
esac
"$BIN" --help > "$TMP/help.txt"
grep -q 'Usage:' "$TMP/help.txt" || fail "--help missing Usage:"
for flag in --mcp --test-gate --deps --doctor --graph-query --pack-signatures --clones --situ --run-trace --cache-prune --no-ignore --max-file-size --verify --quality-delta --offset --limit --cache-max-bytes --cache-max-entries; do
  grep -q -- "$flag" "$TMP/help.txt" || fail "--help missing $flag"
done

rc=0
"$BIN" --definitely-not-a-flag > /dev/null 2>&1 || rc=$?
[[ "$rc" -eq 2 ]] || fail "unknown flag exit code: expected 2, got $rc"
rc=0
"$BIN" src --exclude=vendor/blood-syntax --pr-context=-bad > "$TMP/badbase.txt" 2>/dev/null || rc=$?
[[ "$rc" -eq 1 ]] || fail "--pr-context=-bad expected exit 1, got $rc"
grep -q "error='invalid-base'" "$TMP/badbase.txt" || fail "--pr-context=-bad missing invalid-base"
note "version/help/unknown-flag/invalid-base ok ($ver)"

# --- ergonomics & memory guard smoke (--help-task, --wrap=list, --max-memory) ---
run_rc "$TMP/help_task.json" 0 "$BIN" --help-task='who calls parse_opts' --json
grep -q '"schema":"bleedwire.help-task/v1"' "$TMP/help_task.json" || fail "--help-task JSON schema missing"
run_rc "$TMP/wrap_list.json" 0 "$BIN" --wrap=list --json
grep -q '"schema":"bleedwire.wrap/v1"' "$TMP/wrap_list.json" || fail "--wrap=list JSON schema missing"
run_rc "$TMP/mem_guard.json" 5 "$BIN" src --exclude=vendor/blood-syntax --no-cache --max-memory=1024 --json
grep -q '"code":"memory-limit-exceeded"' "$TMP/mem_guard.json" || fail "--max-memory=1024 missing memory-limit-exceeded"
note "help-task/wrap/max-memory(exit 5) ok"

# --- map smoke (XML + JSON) ---
"$BIN" src --exclude=vendor/blood-syntax --top-k=5 > "$TMP/map.xml"
[[ -s "$TMP/map.xml" ]] || fail "map XML output is empty"
grep -q "<r schema='bleedwire.map/v1'" "$TMP/map.xml" || fail "map XML header missing"
grep -q "external='" "$TMP/map.xml" || fail "map XML header missing external"
grep -q '</r>' "$TMP/map.xml" || fail "map XML root close missing"
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum "$TMP/map.xml" > "$TMP/map.sha256"
  note "map XML sha256 $(cut -d' ' -f1 "$TMP/map.sha256")"
else
  note "map XML $(wc -c < "$TMP/map.xml" | tr -d ' ') bytes (sha256sum unavailable)"
fi

"$BIN" src --exclude=vendor/blood-syntax --top-k=5 --json > "$TMP/map.json"
[[ -s "$TMP/map.json" ]] || fail "map JSON output is empty"
grep -q '"schema":"bleedwire.map/v1"' "$TMP/map.json" || fail "map JSON schema missing"
grep -q '"external":' "$TMP/map.json" || fail "map JSON external missing"
grep -q '"rows":\[' "$TMP/map.json" || fail "map JSON rows missing"

if [[ "$HAS_PY" -eq 1 ]]; then
  python3 - "$TMP/map.xml" <<'PY' || fail "map XML is not valid XML / wrong shape"
import sys
import xml.etree.ElementTree as ET

root = ET.parse(sys.argv[1]).getroot()
assert root.tag == "r", f"root tag {root.tag!r}"
assert root.attrib.get("schema") == "bleedwire.map/v1", root.attrib
assert "external" in root.attrib, root.attrib
rows = list(root)
assert 0 < len(rows) <= 5, f"expected 1..5 rows, got {len(rows)}"
PY
  python3 - "$TMP/map.json" <<'PY' || fail "map JSON is not valid JSON / wrong shape"
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as fh:
    data = json.load(fh)
assert data.get("schema") == "bleedwire.map/v1", data.get("schema")
assert "external" in data, sorted(data.keys())
rows = data.get("rows")
assert isinstance(rows, list) and 0 < len(rows) <= 5, f"bad rows: {rows!r}"
PY
  note "map XML/JSON validated with python3"
else
  note "python3 unavailable; used grep checks for map XML/JSON"
fi

# --- deterministic alternate run (space-separated values, reversed flag order) ---
"$BIN" src --top-k 5 --exclude vendor/blood-syntax > "$TMP/map.alt.xml"
cmp -s "$TMP/map.xml" "$TMP/map.alt.xml" || fail "alternate-invocation map output differs"
note "deterministic alternate run ok"

# --- row-level --max-tokens shaping ---
run_rc "$TMP/shaped.json" 3 "$BIN" src --exclude=vendor/blood-syntax --top-k=10 --max-tokens=120 --json
grep -q '"withheld":' "$TMP/shaped.json" || fail "shaped JSON missing withheld"
grep -q '"over_ceiling":' "$TMP/shaped.json" || fail "shaped JSON missing over_ceiling"
run_rc "$TMP/shaped_ok.xml" 0 "$BIN" src --exclude=vendor/blood-syntax --top-k=5 --max-tokens=2000
grep -q "over_ceiling='0'" "$TMP/shaped_ok.xml" || fail "roomy shaped XML should not exceed ceiling"
if [[ "$HAS_PY" -eq 1 ]]; then
  python3 - "$TMP/shaped.json" "$TMP/shaped_ok.xml" <<'PY' || fail "shaped output validation failed"
import json
import sys
import xml.etree.ElementTree as ET

d = json.load(open(sys.argv[1]))
for k in ("est_tokens", "max_tokens", "fit_bytes", "shown", "withheld", "total", "over_ceiling"):
    assert k in d, k
assert d["withheld"] > 0
root = ET.parse(sys.argv[2]).getroot()
assert root.tag == "r" and "over_ceiling" in root.attrib
assert root.attrib["over_ceiling"] == "0"
PY
fi
# universal pagination/shaping on non-map verbs
run_rc "$TMP/page.json" 0 "$BIN" src --exclude=vendor/blood-syntax --no-cache --limit=2 --json
grep -q '"shown":2' "$TMP/page.json" || fail "map pagination shown missing"
grep -q '"limit":2' "$TMP/page.json" || fail "map pagination limit missing"
run_rc "$TMP/grep_page.xml" 0 "$BIN" src --exclude=vendor/blood-syntax --no-cache --grep=parse_opts --offset=1 --limit=2
grep -q "shown='2'" "$TMP/grep_page.xml" && grep -q "offset='1'" "$TMP/grep_page.xml" || fail "grep pagination missing"
note "max-tokens shaping and universal pagination ok"

# --- new verbs sample: deps, doctor, skipped, graph-query, pack-task v2, dead-code 0 ---
"$BIN" src --exclude=vendor/blood-syntax --no-cache --deps --json > "$TMP/deps.json"
"$BIN" src --exclude=vendor/blood-syntax --no-cache --doctor --json > "$TMP/doctor.json"
"$BIN" src --exclude=vendor/blood-syntax --no-cache --skipped --json > "$TMP/skipped.json"
"$BIN" src --exclude=vendor/blood-syntax --no-cache --graph-query='callers(parse_opts)' --json > "$TMP/gq.json"
"$BIN" src --exclude=vendor/blood-syntax --no-cache --pack-task=cache --max-bytes=3000 --json > "$TMP/pack.json"
"$BIN" src --exclude=vendor/blood-syntax --no-cache --dead-code --json > "$TMP/dead.json"
grep -q '"schema":"bleedwire.deps/v1"' "$TMP/deps.json" || fail "deps JSON schema missing"
grep -q '"schema":"bleedwire.doctor/v1"' "$TMP/doctor.json" || fail "doctor JSON schema missing"
grep -q '"schema":"bleedwire.skipped/v1"' "$TMP/skipped.json" || fail "skipped JSON schema missing"
grep -q '"schema":"bleedwire.graph-query/v1"' "$TMP/gq.json" || fail "graph-query JSON schema missing"
grep -q '"schema":"bleedwire.pack-task/v2"' "$TMP/pack.json" || fail "pack-task v2 schema missing"
grep -q '"count":0' "$TMP/dead.json" || fail "self dead-code count is not 0"
if [[ "$HAS_PY" -eq 1 ]]; then
  python3 - "$TMP" <<'PY' || fail "new-verb JSON validation failed"
import json
import os
import sys

tmp = sys.argv[1]
deps = json.load(open(os.path.join(tmp, "deps.json")))
assert deps["schema"] == "bleedwire.deps/v1"
doctor = json.load(open(os.path.join(tmp, "doctor.json")))
assert doctor["schema"] == "bleedwire.doctor/v1" and doctor["check_count"] == 10
skipped = json.load(open(os.path.join(tmp, "skipped.json")))
assert skipped["schema"] == "bleedwire.skipped/v1"
gq = json.load(open(os.path.join(tmp, "gq.json")))
assert gq["schema"] == "bleedwire.graph-query/v1" and gq["found"] == 1
pack = json.load(open(os.path.join(tmp, "pack.json")))
assert pack["schema"] == "bleedwire.pack-task/v2"
assert pack["bytes_used"] <= pack["bytes_limit"]
dead = json.load(open(os.path.join(tmp, "dead.json")))
assert dead["count"] == 0, dead
PY
fi
note "new verbs (deps/doctor/skipped/graph-query/pack-task v2/dead-code=0) ok"

# --- parse cache round-trip and determinism ---
CACHE_DIR="$TMP/cache"
"$BIN" src --exclude=vendor/blood-syntax --top-k=5 --cache="$CACHE_DIR" --cache-stats > "$TMP/cache1.xml" 2> "$TMP/cache1.err"
"$BIN" src --exclude=vendor/blood-syntax --top-k=5 --cache="$CACHE_DIR" --cache-stats > "$TMP/cache2.xml" 2> "$TMP/cache2.err"
"$BIN" src --exclude=vendor/blood-syntax --top-k=5 --no-cache > "$TMP/nocache.xml"
cmp -s "$TMP/cache1.xml" "$TMP/cache2.xml" || fail "cache run 1 vs cache run 2 stdout differs"
cmp -s "$TMP/cache1.xml" "$TMP/nocache.xml" || fail "cache vs --no-cache stdout differs"
grep -Eq 'cache enabled=1 hits=0 misses=[1-9][0-9]* stores=[1-9][0-9]* load_errors=0' "$TMP/cache1.err" \
  || fail "cold cache stats unexpected: $(cat "$TMP/cache1.err")"
grep -Eq 'cache enabled=1 hits=[1-9][0-9]* misses=0 stores=0 load_errors=0' "$TMP/cache2.err" \
  || fail "warm cache stats unexpected: $(cat "$TMP/cache2.err")"
[[ -n "$(find "$CACHE_DIR" -type f -name '*.cache' -print -quit)" ]] || fail "cache directory has no entries"
"$BIN" src --exclude=vendor/blood-syntax --cache="$CACHE_DIR" --cache-prune --json > "$TMP/prune.json"
grep -q '"schema":"bleedwire.cache-prune/v1"' "$TMP/prune.json" || fail "cache-prune schema missing"
grep -q '"removed":[1-9][0-9]*' "$TMP/prune.json" || fail "cache-prune removed count missing"
[[ ! -d "$CACHE_DIR/v1" ]] || fail "cache-prune left v1 tree"
note "cache round-trip ok (cold misses/stores, warm hits, --no-cache identical)"
# cache size/entry cap trims entries and reports evicted
"$BIN" src --exclude=vendor/blood-syntax --cache="$CACHE_DIR" --cache-max-entries=3 --cache-stats --json > "$TMP/cap.json" 2> "$TMP/cap.err"
grep -Eq 'evicted=[1-9][0-9]*' "$TMP/cap.err" || fail "cache-max-entries did not evict: $(cat "$TMP/cap.err")"
cap_count="$(find "$CACHE_DIR/v1" -type f -name '*.cache' | wc -l | tr -d ' ')"
[[ "$cap_count" -le 3 ]] || fail "cache-max-entries left $cap_count entries"
note "cache limit eviction ok"

# --- MCP smoke via printf ---
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  '{"jsonrpc":"2.0","id":3,"method":"ping"}' \
  '{"jsonrpc":"2.0","id":4,"method":"exit"}' \
  | "$BIN" src --exclude=vendor/blood-syntax --no-cache --mcp > "$TMP/mcp.jsonl"

mcp_lines="$(wc -l < "$TMP/mcp.jsonl" | tr -d ' ')"
[[ "$mcp_lines" -eq 4 ]] || fail "MCP expected 4 response lines, got $mcp_lines"
awk 'NF && $0 !~ /^\{"jsonrpc":"2\.0",/' "$TMP/mcp.jsonl" | grep -q . \
  && fail "MCP output contains a non-JSON-RPC line" || true
grep -q '"name":"bleedwire_map"' "$TMP/mcp.jsonl" || fail "MCP tools/list missing bleedwire_map"
grep -q '"name":"bleedwire_pack_task_budget"' "$TMP/mcp.jsonl" || fail "MCP tools/list missing bleedwire_pack_task_budget"
grep -q '"name":"bleedwire_graph_query"' "$TMP/mcp.jsonl" || fail "MCP tools/list missing bleedwire_graph_query"
grep -q '"name":"bleedwire_quality_snapshot"' "$TMP/mcp.jsonl" || fail "MCP tools/list missing bleedwire_quality_snapshot"
grep -q '"name":"bleedwire_quality_delta"' "$TMP/mcp.jsonl" || fail "MCP tools/list missing bleedwire_quality_delta"
grep -q '"name":"bleedwire_skipped"' "$TMP/mcp.jsonl" || fail "MCP tools/list missing bleedwire_skipped"
grep -q '"name":"bleedwire_doctor"' "$TMP/mcp.jsonl" || fail "MCP tools/list missing bleedwire_doctor"
tool_count="$(grep -o '"name":"bleedwire_[a-z_]*"' "$TMP/mcp.jsonl" | wc -l | tr -d ' ')"
[[ "$tool_count" -eq 42 ]] || fail "MCP tools/list expected 42 tools, counted $tool_count"
ping_count="$(grep -c '"result":{}' "$TMP/mcp.jsonl" || true)"
[[ "$ping_count" -ge 2 ]] || fail "MCP ping/exit empty-result responses missing"

if [[ "$HAS_PY" -eq 1 ]]; then
  python3 - "$TMP/mcp.jsonl" <<'PY' || fail "MCP response validation failed"
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as fh:
    lines = [line for line in fh.read().splitlines() if line.strip()]
assert len(lines) == 4, f"expected 4 responses, got {len(lines)}"
msgs = [json.loads(line) for line in lines]
assert [m.get("id") for m in msgs] == [1, 2, 3, 4], [m.get("id") for m in msgs]
init = msgs[0]["result"]
assert init["protocolVersion"] == "2025-03-26", init
assert init["capabilities"] == {"tools": {}}, init
assert init["serverInfo"] == {"name": "bleedwire", "version": "0.1.0"}, init
tools = msgs[1]["result"]["tools"]
assert len(tools) == 42, len(tools)
names = {t["name"] for t in tools}
for want in ("bleedwire_map", "bleedwire_test_gate", "bleedwire_graph_query", "bleedwire_pack_task_budget", "bleedwire_edit_safety", "bleedwire_quality_snapshot", "bleedwire_quality_delta", "bleedwire_skipped", "bleedwire_doctor"):
    assert want in names, want
assert msgs[2]["result"] == {}, msgs[2]
assert msgs[3]["result"] == {}, msgs[3]
PY
  note "MCP initialize/tools/list/ping/exit validated with python3 (42 tools)"
else
  note "python3 unavailable; used grep checks for MCP"
fi

# --- batch smoke (old and new verbs) ---
printf 'map\ndefs VERSION\ndeps\nclones 6\npack-signatures 5\ngraph-query callers(parse_opts)\n' > "$TMP/batch.txt"
"$BIN" src --exclude=vendor/blood-syntax --no-cache --batch="$TMP/batch.txt" > "$TMP/batch.xml"
grep -q "schema='bleedwire.map/v1'" "$TMP/batch.xml" || fail "batch XML map missing"
grep -q "<defs name='VERSION'" "$TMP/batch.xml" || fail "batch XML defs VERSION missing"
grep -q "schema='bleedwire.deps/v1'" "$TMP/batch.xml" || fail "batch XML deps missing"
grep -q "schema='bleedwire.graph-query/v1'" "$TMP/batch.xml" || fail "batch XML graph-query missing"

"$BIN" src --exclude=vendor/blood-syntax --no-cache --batch="$TMP/batch.txt" --json > "$TMP/batch.json"
grep -q '"results":\[' "$TMP/batch.json" || fail "batch JSON results missing"
if [[ "$HAS_PY" -eq 1 ]]; then
  python3 - "$TMP/batch.json" <<'PY' || fail "batch JSON validation failed"
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as fh:
    data = json.load(fh)
results = data.get("results")
assert isinstance(results, list) and len(results) == 6, results
assert results[0].get("schema") == "bleedwire.map/v1", results[0].get("schema")
assert results[1].get("name") == "VERSION", results[1]
assert results[2].get("schema") == "bleedwire.deps/v1", results[2].get("schema")
assert results[3].get("schema") == "bleedwire.clones/v1", results[3].get("schema")
assert results[4].get("schema") == "bleedwire.signatures/v1", results[4].get("schema")
assert results[5].get("schema") == "bleedwire.graph-query/v1", results[5].get("schema")
assert results[5].get("found") == 1, results[5]
PY
fi
note "batch smoke ok (6 verbs incl. deps/clones/pack-signatures/graph-query)"

note "all smoke checks passed"
