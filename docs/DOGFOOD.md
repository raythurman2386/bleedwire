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

## Final self-check state

- `blood check .` → clean; `blood lint bleedwire` → 0 findings
- `BLOOD_NO_VERDICT_CACHE=1 blood test . --all-reaching` → **75 passed, 0 failed**
- `--dead-code` → count 0
- `--affected=src/host/main.blood` → 7 tests
- `--quality-panel --json` → 198 risky rows; signals: `many_callers` 96, `high_complexity` 103,
  `high_fan_out` 36, `long_body` 33, `untested` 0 (splitting added small dispatch helpers, so
  total rows rose from 173 while the top complexity/length hotspots dropped sharply)
- Top remaining rows: `around_xml`, `around_json`, `mcp_handle`, `parse_items`, `ranked_ids`
  (next candidates if continuing the loop).

## Workspace-split self-check (current snapshot)

After splitting the single flat package into the four-package workspace (`src/core` pure
`bleedwire`, `src/host` `bleedwire.host`, `src/mcp` `bleedwire.mcp`, and vendored
`vendor/blood-syntax` `blood-syntax`), with the host CLI/MCP/batch dispatch split into cohesive
files and pure/boundary tests separated:

- `blood check .` → clean; `blood lint .` (and each package) → 0 findings;
  `BLOOD_NO_VERDICT_CACHE=1 blood test . --all-reaching` → **151 passed, 0 failed** (28 test
  files; pure core tests remain host-free; host/MCP tests split to match module siblings).
- Self map (`src --exclude=vendor/blood-syntax`; vendor lives outside `src/`):
  75 files (72 parsed sources + 3 package manifests), 1,177 printable symbols, 2,584 edges,
  **1,473 unresolved / 5,574 external**, 0 ambiguous, 0 capped. `--dead-code` → **0**.
  `--doctor` → 10 checks (8 ok, 0 warn, 2 info: unresolved and the 3 zero-def manifests).
- Before/after workspace split on the same source corpus: 42 files / 1,172 symbols / 2,582
  edges / 1,414 unresolved before; 75 files / 1,177 symbols / 2,584 edges / 1,473 unresolved
  after (the follow-up split `query`, `budget`, `parse_exact`, and host/MCP test files into
  cohesive internal files; external corpus outputs remained byte-identical).
  Symbol names are unchanged (the +5 definitions are test-helper copies needed because core and
  host tests are now separate packages); the remaining differences are file paths, line numbers,
  package manifests, and the split files.
- `--affected=src/host/main.blood` → `defs='6' tests='2'`; the split host companion files
  `src/host/cli.blood` and `src/host/dispatch.blood` report `tests='8'` and `tests='7'`
  respectively, confirming CLI-layer tests. `--test-gate=parse_opts` exits `4` (4 tests);
  with `--all-reaching` it expands to 8 tests and annotates the 4 extra rows with their
  shortest witness paths, e.g. the cache test row carries
  `hops='2' path='... -> run_cli_with_cache -> parse_opts'`, and the dispatch tests show
  `... -> mt_capture_modes -> parse_opts`. Local-plan tests (sibling/direct) stay
  unannotated. Sibling-test attribution also resolves the split MCP modules:
  `--test-gate=mcp_tool_map` reports 6 tests, `mcp_arg_str` 3, and `handle_request` 7.
- `--quality-panel --json` → **343 risky rows** (before split: 344); signals: `many_callers` 152
  (before 153), `high_complexity` 200, `high_fan_out` 69, `long_body` 68, `untested` 0,
  `dead_candidate` 0. Untested did not regress.
- `--metrics` → 1,177 defs, 20,723 lines, 5,244 approximate complexity (before: 1,172 / 20,655
  / 5,244; fixed 151 test definitions unchanged).
- `--clones` → 55 clone groups; `--doc-drift` (with plausibility filter) → 45 candidates;
  `--deps` → one namespace module (`bleedwire`) with no cross-module edges on self;
  `--external-surface` → 6,985 external call/dot references across 80 unique names.
- Cache round-trip on self (`--cache=$TMP --cache-stats` twice): first run 72 misses / 72
  stores, second run 72 hits / 0 stores / 0 load errors, stdout byte-identical; corrupting one
  entry yields `load_errors=1 stores=1` and identical stdout; `--no-cache` stdout identical.
- `--max-tokens` shaped map/`--for` outputs parse as complete XML/JSON with `withheld` /
  `over_ceiling`; omitted rows exit `3`. `--pack-task` v2 obeys its byte budget.
- External-corpus golden diff (unchanged `small` = `landnav-osm` and real workspace `skywatch`)
  is byte-identical before/after for map, `--for --json`, `--defs`, `--callers`, `--outline`,
  `--metrics`, `--pack-task`, `--max-tokens`, MCP tools/list + 2 calls, and batch XML/JSON.

## Next loop (from the wave-2 report)

- Retire remaining name-heuristic gaps with typed/K2-assisted resolution and align
  batch/MCP `test-gate` with the CLI Blood-planner semantics.
- Triage `--doc-drift` false positives (e.g. env-var names in doc comments) and review top
  quality-panel rows (`edit_check_strong_*`, `detail_*`, `around_*`, `explain_rank_*`).
- Add manifest/graph cache + prune, then parallel deterministic parse and cache benchmark
  gates; measure cold vs warm on self and larger corpora.
- Add post-apply `blood check`/`blood test` verification and atomic write/backup for edits.
- Extend MCP hardening (tool annotations, pagination/caps, error taxonomy) and `--wrap`
  recipes; keep CLI primary.
