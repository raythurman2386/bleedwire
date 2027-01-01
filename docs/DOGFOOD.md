# Dogfooding bleedwire on itself

Run: `./target/bleedwire src --exclude=vendor/blood-syntax` (the vendored Blood compiler parser
lives in `vendor/blood-syntax/`, outside `src/`, so the map covers bleedwire's own application
workspace: `src/core`, `src/host`, and `src/mcp`).

## What the first self-run found

- **Dead code (3):** `push_unique` (`index.blood`), `ex_word_is` (`parse_exact.blood`),
  `qt_count` (`query_tests.blood`). Removed using bleedwire's own
  `--safe-delete=NAME --apply`; `--dead-code` now reports **0**.
- **No test coverage for the CLI layer:** `--affected=src/host/main.blood` reported `tests='0'`;
  quality-panel flagged `run_mode` (cc 114, 222 lines, untested), `parse_opts` (cc 57, 107
  lines, untested), and `main` (untested).
- **Top quality hotspots:** `ex_walk_expr` in `parse_exact.blood` (cc 61, 241 lines, 4 signals),
  `around_xml`/`around_json` (4 signals), `mcp_run_tool` (cc 97, 290 lines), `batch_answer`
  (cc 55, 162 lines), `parse_items` (cc 26), `ex_emit_item` (cc 24, 301 lines), `mcp_handle`.
- **False `untested` signals (5):** four `impl std.Ord` `cmp` methods in `history.blood` and the
  `main` entry point were flagged even though trait dispatch / entry conventions reach them.

## Changes made from those findings

1. **Dead code removed with the tool itself.** Three `--safe-delete --apply` calls; all tests
   still pass; dead count → 0.
2. **`main.blood` split into testable mode helpers.** `parse_opts` now delegates static flags,
   value-flag groups, knobs and I/O flags to small helpers; `run_mode` dispatches through
   `run_map_modes`, `run_report_modes`, `run_neighbor_modes`, `run_pack_modes`,
   `run_history_modes`, and `run_target_mode` (plus `run_quality_snapshot`/`run_quality_delta`,
   `run_edit_mode`, `run_batch_file`, `load_index`, `run_cli`, `run_cli_early`).
3. **Added `src/host/main_tests.blood` (8 tests):** option parsing for every flag/mode/bad-flag path,
   map/report/neighbor/pack dispatch with `Stdio.Capture`, target modes and edit planning with
   `MemFs` + stdin capture, history snapshot/delta/git-unavailable dispatch, batch/`run_mode`/
   `load_index`/`run_cli` paths, and helper edge cases.
   Result: `--affected=src/host/main.blood` reports **7 tests** (was 0); `run_mode`/`parse_opts` no
   longer carry the `untested` signal.
4. **Quality-panel signal refinement:** `untested` now skips entry `main` and container members
   (`parent != ""`, e.g. trait/impl/service/layer members reached through dispatch), with the
   signal definition updated in XML/JSON and a regression test in `query_tests.blood`.
   Untested rows on self **5 → 0**.
5. **Dispatch-chain refactors (subagent workstreams):**
   - `batch_answer`: 162 lines / cc 55 / fan_out 55 → **19 lines / cc 4 / fan_out 8**; split into
     verb-group helpers; output byte-identical.
   - `mcp_run_tool`: 290 lines / cc 97 / fan_out 60 → **13 lines / cc 5 / fan_out 6**; split
     into 22 per-tool handlers + grouped dispatchers; output byte-identical.
   - `ex_walk_expr`: 241 lines / cc 61 → **7 lines / cc 2**; split by expression families.
   - `ex_emit_item`: 301 lines / cc 24 → **13 lines / cc 0**; split by item families.
   All differential outputs (XML/JSON on self and `blood-ttfx`) matched byte-for-byte.

## Earlier flat-package self-check state (historical)

- `blood check .` → clean; `blood lint bleedwire` → 0 findings
- `BLOOD_NO_VERDICT_CACHE=1 blood test . --all-reaching` → **75 passed, 0 failed** (historical flat-package snapshot)
- `--dead-code` → count 0
- `--affected=src/host/main.blood` → 7 tests
- `--quality-panel --json` → 198 risky rows; signals: `many_callers` 96, `high_complexity` 103,
  `high_fan_out` 36, `long_body` 33, `untested` 0 (splitting added small dispatch helpers, so
  total rows rose from 173 while the top complexity/length hotspots dropped sharply)
- Top remaining rows: `around_xml`, `around_json`, `mcp_handle`, `parse_items`, `ranked_ids`
  (next candidates if continuing the loop).

## Workspace-split + hardening self-check (current snapshot)

After splitting the single flat package into the four-package workspace (`src/core` pure
`bleedwire`, `src/host` `bleedwire.host`, `src/mcp` `bleedwire.mcp`, and vendored
`vendor/blood-syntax` `blood-syntax`), with the host CLI/MCP/batch dispatch split into cohesive
files and pure/boundary tests separated:

- `blood check .` → clean; `blood lint .` (and each package) → 0 findings and 0 warnings;
  `BLOOD_NO_VERDICT_CACHE=1 blood test . --all-reaching` → **260 passed, 0 failed** (35 test
  files: 24 core / 8 host / 3 MCP; pure core tests remain host-free; host/MCP tests split to
  match module siblings). Held-out Blood evals (`scripts/eval.sh`) and benchmark gates
  (`scripts/bench.sh`) pass (`warm_map` ~11 ms, `for-retrieval` 10/10 top-1).
- Self map (`src --exclude=vendor/blood-syntax`; vendor lives outside `src/`):
  81 files (78 parsed sources + 3 package manifests), 1,444 printable symbols, 7,886 edges,
  **2,068 unresolved / 7,376 external**, 0 ambiguous, 1 capped. `--dead-code` → **0**.
  `--doctor` → 10 checks (8 ok, 0 warn, 2 info: unresolved and the 3 zero-def manifests).
- Before/after workspace split on the same source corpus: 42 files / 1,172 symbols / 2,582
  edges / 1,414 unresolved before; after the consolidation and Wave 1/2 production-hardening
  passes: 81 files / 1,444 symbols / 7,886 edges / 2,068 unresolved. The growth is added
  regression tests plus non-call/type/field/variant reference edges, member-qualified and
  prop/test resolution, workspace/dependency gating, universal output shaping, and the
  call-site arity/HEAD edit-check helpers; signature-clause extraction was fixed and 0
  truncated clause signatures remained on the bloodshot corpus (1,178 files).
  Symbol names are unchanged (the +5 definitions are test-helper copies needed because core and
  host tests are now separate packages); the remaining differences are file paths, line numbers,
  package manifests, and the split files.
- `--affected=src/host/main.blood` → `defs='6' tests='10'`; the split host companion files
  `src/host/cli.blood` and `src/host/dispatch.blood` report `defs='51' tests='25'` and
  `defs='45' tests='24'` respectively, confirming CLI-layer tests. `--test-gate=parse_opts`
  exits `4` (12 tests); with `--all-reaching` it expands to 24 tests and annotates the 12
  extra rows with their shortest witness paths, e.g. the cache test row carries
  `hops='2' path='... -> run_cli_with_cache -> parse_opts'`, and dispatch tests show
  `... -> mt_capture_modes -> parse_opts`. Local-plan tests (sibling/direct) stay
  unannotated. Test-like planning includes `prop` definitions and sibling `_spec.blood` /
  directory `tests.blood` conventions; bare `--test-gate` targets changed files and `--situ`
  reports working-tree changes with defs/callers/tests/risk.
- `--quality-panel --json` → **653 risky rows**; signals: `many_callers` 252,
  `high_complexity` 268, `high_fan_out` 356, `long_body` 96, `untested` 0,
  `dead_candidate` 0. Untested did not regress; fan-out rose with non-call/type/field
  reference edges and the new shaping/verify/edit-check helpers.
- `--metrics` → historical baseline at 214-test snapshot was 1,444 defs, 26,489 lines, 6,922
  approximate complexity (now 260 tests across 35 test files / 51 modules).
- `--clones` → 62 clone groups; `--doc-drift` (with plausibility filter) → 75 candidates;
  `--deps` → **3 package modules, 3 edges, 1,189 calls, 0 cycles** (core ← host/MCP);
  `--external-surface` → 9,379 external call/dot references across 86 unique names.
- Cache round-trip on self (`--cache=$TMP --cache-stats` twice): first run 78 misses / 78
  stores, second run 78 hits / 0 stores / 0 load errors, stdout byte-identical; corrupting one
  entry or injecting semantically invalid cache data (`Ref.from` out of range / forged path)
  self-heals; `--no-cache` stdout identical. Parser mode is
  `exact-first+m0-fallback/v4` (format v1 unchanged, plus Tier 1 corpus graph cache under
  `v1/graph/` and parallel `std.tasks.par_map` on misses); `--cache-prune` removes only `v1`;
  `--cache-max-entries`/`--cache-max-bytes` evict oldest-mtime entries and report `evicted=`.
- `--max-tokens`, `--offset`, and `--limit` shape/page every query verb's rows (complete
  XML/JSON with `shown`/`withheld`/`total`/`over_ceiling`/`offset`/`limit`; plain-text fallback
  uses whole lines); omitted rows exit `3`. `--pack-task` v2 obeys its byte budget.
- External-corpus golden diff (unchanged `small` = `landnav-osm` and real workspace `skywatch`)
  is byte-identical before/after for map, `--for --json`, `--defs`, `--callers`, `--outline`,
  `--metrics`, `--pack-task`, `--max-tokens`, MCP tools/list + 2 calls, and batch XML/JSON.

## Next loop (after the follow-up wave)

- Retire remaining name-heuristic gaps with typed/K2-assisted resolution and align batch
  `test-gate` with the CLI Blood-planner semantics.
- Triage `--doc-drift` false positives (e.g. env-var names in doc comments) and review top
  quality-panel rows (`edit_check_*`, `detail_*`, `around_*`, `explain_rank_*`).
- Add manifest/graph cache + parallel deterministic parse and cache benchmark gates; measure
  cold vs warm on self and larger corpora.
- Consider multi-file edit transactions/backup/rollback and dirty/untracked edit guards.
- Add `--wrap` agent recipes and optional git-history MCP only if the MCP capability boundary
  (`caps: [.Stdio]`) is deliberately revisited; keep CLI primary.
