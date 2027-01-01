# Release checklist

Procedure for cutting a bleedwire release (`MAJOR.MINOR.PATCH`, currently `0.1.0`) against
the pinned Blood toolchain (`0.0.30`). CI (`.github/workflows/ci.yml`) runs the build/test/
lint/smoke/cache gates; cutting and publishing a tag and artifacts is still a manual
maintainer step.

## 0. Preconditions

- [ ] Clean working tree on the release commit; all intended changes reviewed.
- [ ] Blood `0.0.30` installed and first on `PATH` (`blood --version` reports `0.0.30`).
- [ ] `BLOOD_CC` points at `clang` (`export BLOOD_CC="$(command -v clang)"`); `git` available
      for history tests; `python3` available for smoke validation.
- [ ] No local paths or machine-specific values in committed files.

## 1. Verify, lint, and build

```sh
blood check .
BLOOD_NO_VERDICT_CACHE=1 blood test . --all-reaching
blood lint .
mkdir -p target
blood build bleedwire.main --release --opt 3 --lto full -o target/bleedwire
./target/bleedwire --version
sha256sum target/bleedwire
```

- [ ] `check` prints `ok: check`.
- [ ] Fresh tests pass with `BLOOD_NO_VERDICT_CACHE=1` (expected 260 passed, 0 failed across 35 test files at
      the current `0.1.0` snapshot; do not rely on the verdict cache). Optionally also run
      `BLOOD_NO_VERDICT_CACHE=1 blood test . --all-reaching`.
- [ ] `blood lint .` (or each workspace package) reports `ok: 0 lint findings` (`blood-lint.json` allowlist is
      limited to `empty_catch_swallow` and `needless_clone`).
- [ ] Release build succeeds and produces `target/bleedwire` (~3.4 MB at the current
      `0.1.0` snapshot).

## 2. Determinism, cache, and smoke checks

```sh
./target/bleedwire --version
./target/bleedwire --help | head -n 5
bash scripts/ci-smoke.sh
```

`scripts/ci-smoke.sh` (override the binary with `BIN=/path/to/bleedwire`) checks version/help,
bad-flag exit 2, map XML/JSON, alternate flag syntax byte determinism, cache round-trip
(`--cache` + `--cache-stats` twice, stdout identical), `--deps`/`--doctor`/`--graph-query`
samples, MCP `initialize`/`tools/list`/`ping`/`exit` via `printf` (42 tools), cache limit eviction, universal pagination/shaping, and batch XML/JSON
including new verbs (`deps`, `clones`, `pack-signatures`, `graph-query`).

- [ ] Two runs with different flag spelling/order are byte-identical:
      `./target/bleedwire src --exclude=vendor/blood-syntax --top-k=5` vs
      `./target/bleedwire src --top-k 5 --exclude vendor/blood-syntax` (`cmp`).
- [ ] Cache determinism: cold run `--cache=$TMP/cache --cache-stats` (misses > 0, stores > 0),
      warm run `--cache=$TMP/cache --cache-stats` (hits > 0, load_errors=0), and `--no-cache`
      run all produce identical stdout (`cmp`).
- [ ] Cache self-heal spot check: corrupt one cache entry and confirm `load_errors=1`,
      `stores>=1`, and unchanged stdout.
- [ ] Shaped budget check: `--max-tokens=120 --top-k=10 --json` parses as JSON with
      `shown`/`withheld`/`total`/`over_ceiling` and exits `3` when rows are withheld; a
      roomy budget (`--max-tokens=2000`) fits and exits `0`.
- [ ] Map XML parses with one `<r schema='bleedwire.map/v1'>` root, includes `external`,
      and 1–5 rows; JSON parses and matches row count.
- [ ] MCP smoke returns 4 responses for initialize/tools/list/ping/exit (notifications get no
      response), 42 tools, `ping` result `{}`.
- [ ] Batch smoke on `map` + `defs VERSION` exits `0` in XML and JSON modes; new-verb batch
      (`deps`, `clones 6`, `pack-signatures 5`, `graph-query ...`) exits `0`.
- [ ] `--test-gate=parse_opts` exits `4`; `--pr-context=-bad` exits `1` with `invalid-base`.
- [ ] Record SHA-256 of `target/bleedwire` for release notes.

## 3. Self-dogfood gates

Run against bleedwire's own source (the vendored parser package lives outside `src/`; the
explicit exclude is harmless, leaving 81 indexed `.blood` files: 78 parsed sources plus 3
`package.blood` manifests and 35 test files):

```sh
X='--exclude=vendor/blood-syntax'
./target/bleedwire src $X --dead-code --json
./target/bleedwire src $X --quality-panel --json
./target/bleedwire src $X --affected=src/host/main.blood
./target/bleedwire src $X --metrics --json
./target/bleedwire src $X --doctor --json
./target/bleedwire src $X --skipped --json
./target/bleedwire src $X --doc-drift --json
./target/bleedwire src $X --clones --json
```

- [ ] `--dead-code --json` → `count: 0` (no unreferenced private top-level functions).
- [ ] `--quality-panel --json` succeeds and is reviewed: record `risky` and the per-signal
      counts (`many_callers`, `high_complexity`, `high_fan_out`, `long_body`, `untested`,
      `dead_candidate`). The final Wave 2 self-check recorded 653 risky rows (`many_callers` 252,
      `high_complexity` 268, `high_fan_out` 356, `long_body` 96, `untested` 0,
      `dead_candidate` 0); broad type/field reference edges and the new shaper/verifier helpers
      account for much of the fan-out/complexity rise. Explain large jumps in release notes
      rather than treating small drift as failure.
- [ ] `--affected=src/host/main.blood` reports `defs='6' tests='10'` at the current snapshot;
      the split host entry companion files report `src/host/cli.blood` (`defs='51' tests='25'`)
      and `src/host/dispatch.blood` (`defs='45' tests='24'`), confirming CLI-layer tests exist.
- [ ] `--metrics` totals reviewed (final Wave 2 self-check: 1,444 defs, 26,489 lines, 6,922
      approximate complexity); `--doctor` has no unexpected `warn`; `--skipped` shows only
      expected exclusions; `--doc-drift` rows are reviewed for false positives; `--clones`
      top groups reviewed.
- [ ] `--test-gate=parse_opts` exits `4` (12 tests; `--all-reaching`: 24 tests, 12 witness paths);
      `--doctor` reports git availability.

## 4. Benchmark table template

Record release measurements on a named machine in the release notes or PR. Measure cold
(`--no-cache` or fresh cache dir) and warm (second run with the same `--cache=DIR`) runs; run
each at least twice on a quiet machine and report median/best wall time and peak RSS. Counts
come from `--json`; time/RSS from `/usr/bin/time -v` (`Elapsed (wall clock) time`,
`Maximum resident set size`) or shell `time`; cache counters from `--cache-stats` stderr.

Environment: CPU `____`, RAM `____`, OS `____`, filesystem `____`, Blood `0.0.30`,
bleedwire binary SHA-256 `____`.

| Corpus | Mode | Files | Symbols | Edges | Unresolved / External / Ambiguous / Capped | Wall time | Peak RSS | Cache hits/misses |
| --- | --- | ---: | ---: | ---: | --- | ---: | ---: | --- |
| bleedwire self (`src --exclude=vendor/blood-syntax`) | `--no-cache` | | | | | | | — |
| bleedwire self (`src --exclude=vendor/blood-syntax`) | `--cache=DIR` cold | | | | | | | |
| bleedwire self (`src --exclude=vendor/blood-syntax`) | `--cache=DIR` warm | | | | | | | |
| `blood-ttfx` | `--no-cache` | | | | | | | — |
| `apps/blood-loc` | `--no-cache` | | | | | | | — |
| Blood monorepo (all `.blood`) | `--no-cache` | | | | | | | — |

Reference historical numbers (different hardware, informational only) live in
`docs/RESEARCH.md` §4; do not copy them into a release claim without re-measuring. Verify
`--cache` stdout equals `--no-cache` stdout for every corpus row.

## 5. Vendored parser pin update (only when upgrading Blood)

The vendored parser under `vendor/blood-syntax/` is pinned to a Blood compiler snapshot (see
`vendor/blood-syntax/README.md`, `THIRD-PARTY-NOTICES.md`, `vendor/blood-syntax/LICENSE.blood.txt`). Never edit
`vendor/blood-syntax/**` for feature work. To move the pin (normally together with a Blood toolchain
upgrade):

1. Choose the target Blood release tag `vX.Y.Z` and record its commit hash.
2. Copy the same subset from `compiler/syntax` in that snapshot:
   `parse.blood`, `parse_foreign.blood`, `surface.blood`, `surface/companion.blood`, and
   `parse/**`. Omit compiler-only test files and later-stage files (`ast.blood`, `canon.blood`,
   `items.blood`, `nodes.blood`, `tests.blood`).
3. Re-apply the local visibility patch: widen `priv` structs/enums and fields that are
   accessed across files to `pub` (required because the subset is built as a normal package
   under the current toolchain). Record the diff in `vendor/blood-syntax/README.md`.
4. Update the compatibility shims `vendor/blood-syntax/syntax_shim.blood` and `vendor/blood-syntax/syntax_codec_shim.blood`
   if the parser references new/changed compiler-root types or numeric-literal helpers.
5. Update `vendor/blood-syntax/README.md` (snapshot branch/commit/date, tag, files copied, patch
   notes), `THIRD-PARTY-NOTICES.md` (source and snapshot), and confirm the MIT license text
   is current.
6. Run the full gate: `blood check .`, fresh `blood test .` (including exact-vs-M0
   differential tests), lint, release build, and verify the M0 fallback still handles
   rejected/malformed files. If the exact parser cannot be adapted cleanly, keep the previous
   snapshot and file the compatibility work separately; the M0 fallback must remain intact.
7. Note the parser pin change in `CHANGELOG.md` and release notes.

## 6. Version bump, changelog, and tag

- [ ] Bump the user-visible version in `src/host/main.blood` (`pub const VERSION = "bleedwire X.Y.Z"`).
- [ ] Bump the MCP `serverInfo.version` in `src/mcp/server.blood` (`mcp_handle` initialize response)
      and any tests/docs that assert `0.1.0` (`src/mcp/{server,schema,tools}_tests.blood`, `docs/COMMANDS.md`,
      `docs/MCP.md`, `README.md` if needed).
- [ ] Move `CHANGELOG.md` `[Unreleased]` entries under `## [X.Y.Z] - YYYY-MM-DD`; add a fresh
      empty `[Unreleased]` section; keep Added/Changed/Fixed/Removed/Security groupings.
- [ ] Re-run `blood check .` and fresh `blood test .` after the version bump.
- [ ] Confirm `./target/bleedwire --version` prints the new version (rebuild first).
- [ ] Commit, tag `vX.Y.Z`, and push the tag.
- [ ] Publish release notes: summary, breaking changes (pre-1.0 minor releases may change
      behavior), known limits, binary `target/bleedwire` plus SHA-256, benchmark table, and
      parser/toolchain pin.
- [ ] Post-release: verify a fresh clone runs CI green on the tag and that `docs/RELEASE.md`
      and `CHANGELOG.md` reflect what actually shipped.

## 7. Current release gaps (do not claim them)

- No automated release/publish workflow, installer, checksums file, or signed artifacts are
  in the repo yet; CI only verifies builds and smoke tests.
- Cache is per-file parse only: no manifest/graph cache, no parallel parse/read;
  `--cache-prune` removes `<cache_root>/v1`, and `--cache-max-bytes`/`--cache-max-entries`
  evict oldest-mtime entries under that tree.
- No config file; runtime environment variables are limited to cache root/disable controls.
- MCP exposes 42 read-only tools (including pure quality snapshot/delta, Blood test-gate
  parity, and startup-context skipped/doctor); git history, file-writing snapshot capture,
  actual edits, batch, `--situ`, `--run-trace`, and cache/ignore/size controls are CLI-only.
  `tools/list` supports cursor/limit pagination and tools accept universal `offset`/`limit`/
  `max_tokens`; there is no HTTP transport, resources, prompts, or logging.
- Edit validation is exact-parser syntax only before writing; `--edit-check` reports
  call-site arity and HEAD contract changes, and `--apply --verify[=parse|check|test|all]`
  can run exact parse and `blood check`/`blood test` post-write, but there is no backup,
  rollback, or multi-file transaction.
