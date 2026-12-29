# bleedwire

A ripwire-style code map and change-safety toolkit for **Blood source trees**, written in pure
**Blood** (0.0.25). One binary, no daemon, no network server, no network, no telemetry, Blood-only.

Documentation:

- [docs/COMMANDS.md](docs/COMMANDS.md) — complete flag/mode reference, defaults, exit codes
- [docs/MCP.md](docs/MCP.md) — stdio MCP server (38 tools)
- [docs/CONFIG.md](docs/CONFIG.md) — cache, environment, knobs, git paths, planned config
- [docs/SECURITY.md](docs/SECURITY.md) — threat model, guarantees, edit/cache safety
- [docs/RELEASE.md](docs/RELEASE.md) — release checklist, benchmarks, parser pin updates
- [docs/RESEARCH.md](docs/RESEARCH.md) — design and measurements
- [docs/ROADMAP.md](docs/ROADMAP.md) — phase plan and what remains
- [docs/DOGFOOD.md](docs/DOGFOOD.md) — running bleedwire on itself
- [docs/PARITY.md](docs/PARITY.md) — ripwire semantics + performance review
- [docs/PARSER_REUSE.md](docs/PARSER_REUSE.md) — compiler parser/K2 reuse study

## Build and test

```sh
export BLOOD_CC="$(command -v clang)"   # clang required by the Blood toolchain
blood check .                            # Blood 0.0.25 toolchain
BLOOD_NO_VERDICT_CACHE=1 blood test .    # 149 tests, fresh
blood lint bleedwire                     # 0 lint findings
mkdir -p target
blood build bleedwire.main --release --opt 3 --lto full -o target/bleedwire
```

## Use

```sh
# orient / map / task bundles
./target/bleedwire [PATH]                            # ranked map (XML, top 200, external/amb/entry)
./target/bleedwire [PATH] --top-k=25 [--max-tokens=N]# cap rows; shape map rows to a token budget
./target/bleedwire [PATH] --for='TASK WORDS' [--max-tokens=N]  # lexical seeds + weighted PPR
./target/bleedwire [PATH] --exemplar='TASK'          # existing code worth imitating
./target/bleedwire [PATH] --pack-task='TASK' [--max-bytes=N]   # quota-governed bundle v2 (16000)
./target/bleedwire [PATH] --outline | --tree | --skeleton
./target/bleedwire [PATH] --pack-signatures[=N]      # body-elided ranked signatures (default 50)
./target/bleedwire [PATH] --detail=NAME [--depth=LEVEL]        # 0 sig / 1 graph+doc / 2 body
./target/bleedwire [PATH] --explain-rank[=TASK] [--top-k=N]    # why-ranked score breakdown
./target/bleedwire [PATH] --around=NAME | --uses=NAME
./target/bleedwire [PATH] --path='SRC->DST' | --connect='A,B,C'
./target/bleedwire [PATH] --recall=QUERY [--docs-dir=DIR]      # lexical recall over index or docs
./target/bleedwire [PATH] --lego=NAME                # trait/service implementation checklist

# navigate / graph queries
./target/bleedwire [PATH] --defs=NAME
./target/bleedwire [PATH] --callers=NAME | --callees=NAME
./target/bleedwire [PATH] --uses=NAME
./target/bleedwire [PATH] --impact=NAME [--depth=N]
./target/bleedwire [PATH] --grep=TEXT
./target/bleedwire [PATH] --expand=NAME
./target/bleedwire [PATH] --from-trace=FILE          # or inline `path:line` text
./target/bleedwire [PATH] --affected=PATH
./target/bleedwire [PATH] --graph-query='callers(NAME)'

# tests / quality / analysis
./target/bleedwire [PATH] --test-gate=NAME [--all-reaching]    # Blood-aligned planner (exit 4)
./target/bleedwire [PATH] --dead-code
./target/bleedwire [PATH] --metrics
./target/bleedwire [PATH] --quality-panel
./target/bleedwire [PATH] --deps | --external-surface
./target/bleedwire [PATH] --clones[=N] | --slice='FUNC VAR'
./target/bleedwire [PATH] --arch=FILE                # layering gate (exit 2 on violations)
./target/bleedwire [PATH] --doc-drift[=FILTER]       # documented-symbol drift heuristic
./target/bleedwire [PATH] --doctor | --skipped

# history / change safety (git)
./target/bleedwire [PATH] --hotspots[=N]
./target/bleedwire [PATH] --cochange=PATH [--top-k=N]
./target/bleedwire [PATH] --owners=PATH
./target/bleedwire [PATH] --pr-context=BASE          # invalid/option-like BASE -> invalid-base
./target/bleedwire [PATH] --quality-snapshot=FILE
./target/bleedwire [PATH] --quality-delta=FILE       # exit 2 when metrics worsened
./target/bleedwire [PATH] --edit-check=NAME
./target/bleedwire [PATH] --edit-check-strong=NAME
./target/bleedwire [PATH] --edit-safety=NAME
./target/bleedwire [PATH] --replace-symbol-body=NAME --edit-payload=FILE|- [--apply]
./target/bleedwire [PATH] --insert-before-symbol=NAME --edit-payload=FILE|- [--apply]
./target/bleedwire [PATH] --insert-after-symbol=NAME --edit-payload=FILE|- [--apply]
./target/bleedwire [PATH] --safe-delete=NAME [--force] [--apply]

# agent / batch / output / cache knobs
./target/bleedwire [PATH] --mcp                      # stdio MCP JSON-RPC server (38 tools)
./target/bleedwire [PATH] --batch=FILE               # one query per line (38 verbs)
./target/bleedwire PATH --json [--top-k=10]          # JSON mirror
./target/bleedwire PATH --exclude=SUBSTR             # repeatable path/dir exclusion
./target/bleedwire PATH --no-cache | --cache=DIR | --cache-stats
./target/bleedwire --help | --version
```

## Exit codes

`0` answer; `1` refusal / no match / input or git error / invalid `--pr-context` base /
`parse-rejected` edit; `2` unknown flag, bad `--batch`/`--cache` usage, `--quality-delta` debt, or
`--arch` violation; `3` `--max-tokens` shaped map/`--for` output withheld rows or exceeded its
ceiling; `4` `--test-gate` found tests to run.

Batch mode uses `1` for any errored line (unknown verb, missing definition, or `arch` gate) else
`4` if any `test-gate` line found tests, else `0`.

## What the index knows

- **Parsing:** exact adapter over the vendored Blood compiler syntax parser (MIT, 28 files under
  `src/syntax/`; see `THIRD-PARTY-NOTICES.md`), with M0 structural-scanner fallback on rejected
  files. Byte spans, docs, attributes, fields, variants, traits/services/layers/impls,
  tests/props, receiver hints, call/dot/type refs.
- **Manifests:** `package.blood` and `workspace.blood` are data, not symbols. `Package` fields
  (`name`, `entry`, `src`, `deps`, `test_deps`) and `Workspace.members` drive package/workspace
  ownership tiers, external-call classification, and map `entry='1'` markers.
- **Resolution and graph:** qualified callee paths (`b.lib.f`, `Type.method`) are matched
  against namespace/package-qualified candidate names before tiering, so cross-package calls in
  an indexed workspace resolve to the named package even when another package defines the same
  symbol name; a dotted callee that matches no candidate is classified external/unresolved
  rather than falling back to a same-name local definition. Otherwise tiered heuristic
  resolution (same file → namespace → owner type → package/workspace → all, capped at 16 with
  `capped=`), edge provenance (`call`, `dot`,
  `final-segment`, `impl`, `split`) and 1/fan-out weighting into weighted PageRank, `amb='K'`
  ambiguity counts per symbol, and an `external` vs `internal/unresolved` split.
- **Cache:** per-file content-hash (BLAKE3) parse cache, enabled by default when a cache root is
  resolvable (`BLEEDWIRE_CACHE_DIR` → `XDG_CACHE_HOME/bleedwire` → `HOME/.cache/bleedwire`),
  disable with `--no-cache` or `BLEEDWIRE_NO_CACHE`, override with `--cache=DIR`; `--cache-stats`
  prints hit/miss/store/load-error counters to stderr. Cache output is byte-identical to
  uncached; corrupt entries self-heal. See [docs/CONFIG.md](docs/CONFIG.md).
- **Map disclosure:** `<r schema='bleedwire.map/v1' ... unresolved='N' external='N' ambiguous='N'
  capped='N'>`; rows carry `entry='1'` for manifest entry definitions and `amb='K'` for
  ambiguous fan-out. JSON mirrors this (`external`, `entry:true`, `amb`).

## Layout

| Path | Role |
| --- | --- |
| `src/lex.blood`, `src/parse.blood` | Tokenizer + M0 structural Blood parser fallback |
| `src/parse_exact.blood`, `src/syntax/**` | Exact vendored compiler-parser adapter + shims |
| `src/manifest.blood` | `package.blood` / `workspace.blood` pure-data manifest reader |
| `src/index.blood` | Resolution tiers, external split, provenance/weights, weighted PPR, queries, Blood test planner |
| `src/query.blood` | Outline/tree/path/connect/around/uses/exemplar/pack-task v1/metrics/quality-panel/affected/from-trace |
| `src/budget.blood` | Row-shaped map/for (`--max-tokens`), signature pack, skeleton, detail, explain-rank, pack-task v2 |
| `src/insights.blood` | `--deps`, `--external-surface`, `--doctor`, `--skipped`, `--graph-query` |
| `src/clones.blood`, `src/slice.blood` | Token-skeleton clone groups; lexical variable slice |
| `src/recall.blood`, `src/lego.blood`, `src/docdrift.blood`, `src/arch.blood` | Recall (index/docs), trait/service checklist, doc drift, layering rules |
| `src/history.blood` | Git churn/co-change/owners/PR-context, quality snapshot + delta |
| `src/edit.blood`, `src/edit_verify.blood` | Byte-span edit planning, validated edit planning, strong edit-check, edit-safety |
| `src/cache.blood` | BLAKE3 content-hash per-file parse cache (versioned, atomic, self-healing) |
| `src/mcp.blood` | Hand-rolled stdio MCP JSON-RPC server (38 read-only tools, 4 MiB line cap) |
| `src/batch.blood` | Batch line runner (38 verbs over one index) |
| `src/render.blood`, `src/main.blood` | Deterministic XML/JSON renderers; argv, crawl, cache wiring, dispatch |
| `src/*_tests.blood` | 20 test files, 149 tests |
| `src/syntax/` | Vendored Blood compiler syntax parser subset (MIT, 28 files) + license |

The source tree holds 44 top-level `src/*.blood` files (22 modules, 2 syntax shims, 20 test
files) plus the vendored `src/syntax/` parser.

## Limits (disclosed)

- **Resolution is heuristic.** No full type inference, no cross-package visibility enforcement,
  and no compiler K2 store / typed resolver. `external` vs `unresolved` is a qualifier/builtin/
  manifest-dependency heuristic; `--external-surface` is a call/dot-name floor.
- **Cache is per-file parse only.** Keyed by format version + parser mode + path + source
  content; manifests are never parse-cached; no graph/manifest cache, no prune/limit command, no
  parallel parse/read, no `.gitignore` parsing or file-size cap. Old cache entries accumulate
  under the cache root until removed manually.
- **Git history caps:** last 500 commits for churn/hotspots, last 300 for co-change; paths are
  expected repo-relative (run from the repo root or pass the repo root). `--pr-context` rejects
  an empty or leading-`-` base (`invalid-base`).
- **Heuristic analysis verbs:** `--doc-drift` (backtick/bare-call token checks, no type info),
  `--clones` (token-skeleton Type-2), `--slice` (lexical line roles, no dataflow), `--arch`
  (resolved call edges, glob path/namespace matching, no type checks), `--recall` (lexical only,
  no embeddings), `--lego` (owner/parent + final-name matching), `--doctor` (10 index/git checks;
  no toolchain/cache diagnostics yet).
- **Edit plans are syntax-validated only.** Byte-span edits preserve surrounding bytes/EOL when
  exact spans exist, otherwise line-range fallback; resulting text is checked with the exact
  parser (`parse-rejected` refuses with a diff preview) but not type-checked or compiled, and
  `--apply` writes the whole file non-atomically with no backup. Missing/unreadable
  `--edit-payload` file refuses with `missing-payload`; run `blood check`/`blood test` after
  applying.
- **`--max-tokens` shapes only map and `--for`.** Rows are omitted whole (never cut mid-document),
  with `est_tokens`/`max_tokens`/`fit_bytes`/`shown`/`withheld`/`total`/`over_ceiling` disclosed;
  other modes ignore `--max-tokens`. `--pack-task` uses its own v2 byte budget (`--max-bytes`,
  default 16000) and reports `over_ceiling='1'` without changing exit code.
- **MCP is read-only and stdio-only.** 38 tools cover query/analysis helpers; git history,
  quality snapshot/delta, actual edit verbs, batch, `--doctor`, `--skipped`, and cache flags are
  CLI-only. No HTTP transport, auth, pagination, or tool annotations.
- **quality-delta** compares only against this tool's deterministic snapshot format (v1).
- **Tests/behavior:** 149 tests pass with Blood 0.0.25; `blood lint bleedwire` reports 0
  findings.
