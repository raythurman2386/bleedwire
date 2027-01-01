# bleedwire

A ripwire-style code map and change-safety toolkit for **Blood source trees**, written in pure
**Blood** (0.0.30). One binary, no daemon, no network server, no network, no telemetry, Blood-only.

Documentation:

- [docs/COMMANDS.md](docs/COMMANDS.md) — complete flag/mode reference, defaults, exit codes
- [docs/MCP.md](docs/MCP.md) — stdio MCP server (42 tools)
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
blood check .                            # workspace: all packages, Blood 0.0.30
BLOOD_NO_VERDICT_CACHE=1 blood test . --all-reaching  # 260 tests, fresh
blood lint bleedwire                     # 0 lint findings (also lint bleedwire.host,
                                         # bleedwire.mcp, blood-syntax, or `blood lint .`)
mkdir -p target
blood build bleedwire.main --release --opt 3 --lto full -o target/bleedwire
```

## Use

```sh
# orient / map / task bundles
./target/bleedwire [PATH]                            # ranked map (XML, top 200, external/amb/entry)
./target/bleedwire [PATH] --top-k=25 [--max-tokens=N] [--offset=N --limit=N]  # bound/paginate any verb
./target/bleedwire [PATH] --for='TASK WORDS' [--max-tokens=N]  # pure BM25F + name-exact/subtoken+body router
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
./target/bleedwire [PATH] --run-trace='CMD ARGS'     # run argv command, map stdout+stderr frames
./target/bleedwire [PATH] --affected=PATH            # file/path suffix or package.blood/workspace.blood
./target/bleedwire [PATH] --graph-query='callers(NAME)'

# tests / quality / analysis
./target/bleedwire [PATH] --test-gate[=NAME|@changed] [--all-reaching]  # Blood planner + untested obligation (exit 4/6)
./target/bleedwire [PATH] --dead-code
./target/bleedwire [PATH] --metrics
./target/bleedwire [PATH] --quality-panel [--quality-preset=strict|default|lenient] [--quality-cut=N]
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
./target/bleedwire [PATH] --situ[=FILE]             # working-tree changed files/defs/callers/tests/risk
./target/bleedwire [PATH] --quality-delta[=FILE|REV] [--quality-ack[=REASON]]  # snapshot/git baseline + acks; exit 2 on debt
./target/bleedwire [PATH] --edit-check=NAME                # arity + HEAD contract surface
./target/bleedwire [PATH] --edit-check-strong=NAME
./target/bleedwire [PATH] --edit-safety=NAME
./target/bleedwire [PATH] --replace-symbol-body=NAME --edit-payload=FILE|- [--apply [--verify[=parse|check|test|all]]]
./target/bleedwire [PATH] --insert-before-symbol=NAME --edit-payload=FILE|- [--apply [--verify]]
./target/bleedwire [PATH] --insert-after-symbol=NAME --edit-payload=FILE|- [--apply [--verify]]
./target/bleedwire [PATH] --safe-delete=NAME [--force] [--apply [--verify]]

# agent / batch / output / cache knobs
./target/bleedwire [PATH] --mcp                      # stdio MCP JSON-RPC server (42 tools)
./target/bleedwire [PATH] --batch=FILE               # one query per line (38 verbs)
./target/bleedwire PATH --json [--top-k=10]          # JSON mirror
./target/bleedwire PATH --exclude=SUBSTR             # repeatable path/dir exclusion
./target/bleedwire PATH --no-cache | --cache=DIR | --cache-stats | --cache-prune
./target/bleedwire PATH --cache-max-bytes=N | --cache-max-entries=N
./target/bleedwire PATH --max-file-size=N --max-memory=N --no-ignore --no-config
./target/bleedwire --help-task='QUESTION' | --wrap[=claude|codex|opencode|cursor|generic|list]
./target/bleedwire --help | --version
```

## Exit codes

`0` answer; `1` refusal / no match / input or git error / invalid `--pr-context` base /
`parse-rejected` edit; `2` unknown flag, bad `--batch`/`--cache`/`--max-memory` usage,
`--quality-delta` debt, or `--arch` violation; `3` `--max-tokens` shaped output withheld rows or
exceeded its ceiling for any verb; `4` `--test-gate` found tests to run; `5` `--max-memory`
budget exceeded (`memory-limit-exceeded`); `6` `--test-gate` partial verdict (no tests found, but
`untested > 0`, ambiguous target/graph, or changed file with no indexed definitions).

Batch mode uses `1` for any errored line (unknown verb, missing definition, or `arch` gate) else
`4` if any `test-gate` line found tests, else `0`.

## What the index knows

- **Parsing:** exact adapter (`src/core/parse_exact.blood`) over the vendored Blood compiler
  syntax parser (MIT, 28 parser files plus 2 compatibility shims in the isolated
  `vendor/blood-syntax/` workspace package; see `THIRD-PARTY-NOTICES.md`), with M0
  structural-scanner fallback (`src/core/parse.blood`) on rejected files. Byte spans, docs,
  attributes, fields, variants, traits/services/layers/impls, tests/props, receiver hints,
  call/dot/type refs.
- **Manifests:** `package.blood` and `workspace.blood` are data, not symbols. `Package` fields
  (`name`, `entry`, `src`, `deps`, `test_deps`) and `Workspace.members` drive package/workspace
  ownership tiers, external-call classification, and map `entry='1'` markers.
- **Resolution and graph:** AST-assisted receiver/return/field/`Self` hints, synthesized `@derive`
  impls (`generated=1`), and cross-package `priv` visibility enforcement. Qualified callee paths
  (`b.lib.f`, `Type.method`) are matched against namespace/package-qualified candidate names before
  tiering, so cross-package calls in an indexed workspace resolve to the named package even when
  another package defines the same symbol name; a dotted callee that matches no candidate is
  classified external/unresolved rather than falling back to a same-name local definition.
  Otherwise tiered resolution (same file → namespace → owner type → package/workspace → all,
  capped at 16 with `capped=`), edge provenance (`call`, `dot`, `final-segment`, `impl`, `split`)
  and 1/fan-out weighting into weighted PageRank (default map), `amb='K'` ambiguity counts per
  symbol, and an `external` vs `internal/unresolved` split. `--for` uses pure lexical Okapi BM25F
  (`k1=1.5`, `b=0.75`) with camelCase/snake_case subtoken splitting and `name-exact` vs
  `subtoken+body` routing (not fused with PageRank).
- **Cache and parallelism:** two-tier BLAKE3 cache enabled by default when a cache root is
  resolvable (`BLEEDWIRE_CACHE_DIR` → `XDG_CACHE_HOME/bleedwire` → `HOME/.cache/bleedwire`):
  Tier 1 corpus manifest/graph cache (`<root>/v1/graph/...gcache`, bit-exact `f64`) and Tier 2
  per-file parse cache (`<root>/v1/parse/...cache`, mode `exact-first+m0-fallback/v4`), with
  parallel deterministic parsing via `std.tasks.par_map` (`PoolTasks`). Disable with `--no-cache`
  or `BLEEDWIRE_NO_CACHE`, override with `--cache=DIR`; `--cache-stats` prints counters to stderr.
  Cache output is byte-identical to uncached; corrupt entries self-heal. See
  [docs/CONFIG.md](docs/CONFIG.md).
- **Map disclosure:** `<r schema='bleedwire.map/v1' ... unresolved='N' external='N' ambiguous='N'
  capped='N'>`; rows carry `entry='1'` for manifest entry definitions and `amb='K'` for
  ambiguous fan-out. JSON mirrors this (`external`, `entry:true`, `amb`).

## Layout

The repository is a Blood workspace (`workspace.blood`, `toolchain: "0.0.30"`) with four
packages and a one-way dependency DAG:
`blood-syntax` (vendored, `caps: []`) ← `bleedwire` core (`caps: []`) ←
`bleedwire.mcp` (`caps: [.Stdio]`) ← `bleedwire.host` (`caps: [.Fs, .Stdio, .Env, .Process, .Scheduler]`,
entry `bleedwire.main`). The host and MCP packages share namespace `bleedwire` with core so the
public CLI/API surface and `bleedwire.main` entry stay stable, while capability and visibility
boundaries stay per package. Every package uses the default automatic test batch (sibling
`*_tests.blood`); no custom `Package.batches` are needed because package boundaries already
isolate pure/host/MCP tests and there is no build cycle.

| Package / path | Role |
| --- | --- |
| `workspace.blood` | Workspace members `src/core`, `src/host`, `src/mcp`, `vendor/blood-syntax` |
| `src/core/package.blood` | Pure `bleedwire` package: `caps: []`, `test_caps: []`, dep `blood-syntax` |
| `src/core/lex.blood`, `src/core/parse.blood` | Tokenizer + M0 structural Blood parser fallback |
| `src/core/parse_exact.blood` + `src/core/parse_exact/{syntax,types,expr,item}.blood` | Exact parser adapter over vendored `blood.Surface` (core → vendor only) |
| `src/core/manifest.blood` | `package.blood` / `workspace.blood` pure-data manifest reader |
| `src/core/index.blood` | Resolution tiers, external split, provenance/weights, weighted PPR, queries, Blood test planner |
| `src/core/query.blood` + `src/core/query/{graph,context,task,quality,trace}.blood` | Outline/tree and query graph/context/task/quality/trace answers |
| `src/core/budget.blood` + `src/core/budget/{packs,task_pack}.blood` | Signature pack/skeleton/detail/explain-rank, pack-task v2 |
| `src/core/shape.blood` | Universal row-level `--max-tokens` shaping + `--offset`/`--limit` pagination over rendered XML/JSON/plain output |
| `src/core/insights.blood` | Pure `--deps`, `--external-surface`, `--skipped`, `--graph-query` |
| `src/core/doctor.blood` | Pure doctor check rows and XML/JSON rendering with supplied git availability |
| `src/core/ignore.blood` | Pure `.gitignore`/`.ignore` matcher (rule parsing, escapes, globs, negation) for the host crawler |
| `src/core/clones.blood`, `src/core/slice.blood` | Token-skeleton clone groups; lexical variable slice |
| `src/core/recall.blood`, `src/core/lego.blood`, `src/core/docdrift.blood`, `src/core/arch.blood` | Recall (index/docs), trait/service checklist, doc drift, layering rules |
| `src/core/quality.blood` | Pure quality snapshot + delta over an index |
| `src/core/edit.blood`, `src/core/edit_verify.blood` | Byte-span edit planning, call-site arity + contract probe, validated edit planning, strong edit-check, edit-safety |
| `src/core/cache.blood` | Pure BLAKE3 cache key, entry paths, strict encode/decode codec (`v1` format) |
| `src/core/batch/runner.blood`, `src/core/batch/answers.blood` | Batch line runner and per-verb handlers (38 verbs over one index) |
| `src/core/render.blood` | Deterministic XML/JSON renderers and usage text |
| `src/core/*_tests.blood` | 21 pure test files (no host services) |
| `src/host/package.blood` | Host CLI package: entry `bleedwire.main`, `caps: [.Fs, .Stdio, .Env, .Process]`, deps core + MCP |
| `src/host/main.blood`, `src/host/cli.blood`, `src/host/crawl.blood`, `src/host/output.blood`, `src/host/loader.blood`, `src/host/dispatch.blood` | Entry, argv/model, filesystem crawl, stdout/stderr + exit shaping, load pipeline, mode dispatch |
| `src/host/cache_io.blood` | Environment-driven cache root, Fs cache load/store, `parse_source_cached`, `build_with_cache`, prune + size/entry LRU eviction |
| `src/host/history.blood`, `src/host/doctor.blood` | Git process history answers (hotspots/co-change/owners/PR-context/situ/quality baseline); doctor wrappers over pure core rendering |
| `src/host/*_tests.blood` | 7 host test files, 41 tests (`Stdio.Capture`, `MemFs`, `Env.Fixed`, `SystemFs`/`SystemProcess`) |
| `src/mcp/package.blood` | `bleedwire.mcp`: `caps: [.Stdio]`, `test_caps: [.Stdio]`, dep core |
| `src/mcp/server.blood`, `src/mcp/schema.blood`, `src/mcp/tools.blood` | JSON-RPC/stdio server loop, 42-tool schema catalog + arg helpers, context-aware read-only handlers, tools/list pagination |
| `src/mcp/{server,schema,tools}_tests.blood` | 3 MCP test files (20 tests; pure dispatch + `Stdio.Capture` loop tests) |
| `vendor/blood-syntax/package.blood` | `blood-syntax`: vendored MIT parser subset, `caps: []`, no deps; shims + `LICENSE.blood.txt` + `README.md` |

The application source tree under `src/` holds 51 modules, 35 test files (186 pure-core,
54 host, 20 MCP tests = 260 total), and 3 package manifests; `vendor/blood-syntax/` holds 28 copied parser files, 2 shims, its manifest, license,
and patch notes. Self-dogfood indexes `src` (the vendor package lives outside `src`), so
`bleedwire src --exclude=vendor/blood-syntax` is equivalent to `bleedwire src`; the exclude
remains harmless and explicit if the vendor path is ever mounted under `src`.

## Limits (disclosed)

- **Resolution is AST-assisted heuristic.** Uses exact-parser param/`let`/field/return/`Self`
  hints, synthesized `@derive` impls, and cross-package `priv` enforcement, but no full Hindley-
  Milner type inference or compiler K2 store. `external` vs `unresolved` is a qualifier/builtin/
  manifest-dependency heuristic; `--external-surface` is a call/dot-name floor.
- **Cache and memory:** Tier 1 corpus graph cache (`v1/graph`) + Tier 2 per-file parse cache
  (`v1/parse`, mode `exact-first+m0-fallback/v4`) with parallel `std.tasks.par_map` on misses.
  `--cache-prune` removes `<root>/v1`; `--cache-max-bytes=N`/`--cache-max-entries=N` evict
  oldest-mtime entries first (path tie-break) and report `evicted=`. `.gitignore`/`.ignore`
  (`--no-ignore`), `--max-file-size`, `--max-memory` (exit `5`), and `.bleedwirerc` (`--no-config`)
  bound crawl and memory.
- **Git history caps:** last 500 commits for churn/hotspots, last 300 for co-change; `.`,
  subdirectory, and absolute roots convert history paths to indexed/repo spellings. `--pr-context`
  rejects an empty or leading-`-` base (`invalid-base`).
- **Heuristic analysis verbs:** `--doc-drift` (backtick/bare-call token checks, no type info),
  `--clones` (token-skeleton Type-2), `--slice` (lexical line roles, no dataflow), `--arch`
  (resolved call edges, glob path/namespace matching, no type checks), `--recall` (lexical only,
  no embeddings), `--lego` (owner/parent + final-name matching), `--doctor` (10 index/git checks;
  no toolchain/cache diagnostics yet).
- **Edit plans are syntax-validated before write.** Byte-span edits preserve surrounding
  bytes/EOL when exact spans exist, otherwise line-range fallback; resulting text is checked
  with the exact parser (`parse-rejected` refuses with a diff preview). `--edit-check` adds
  call-site arity facts (`arity_checked`, `checked`, `incompatible`, `unread`) and, when git
  is available, HEAD contract comparison (`head_status`, `base_params`, `base_vis`,
  `base_rev='HEAD'`). `--apply` refuses symlink targets (`symlink-target`), refuses dirty/untracked
  git targets unless `--force`, re-reads the file (`stale-file` refuses), writes atomically, and
  rolls back to the original content if `--verify[=parse|check|test|all]` fails
  (`write-verify-failed`).
- **`--max-tokens` and `--offset`/`--limit` work across verbs.** Treating each verb's primary
  XML/JSON row array (or top-level elements) as rows, they omit or select whole rows and add
  `est_tokens`/`max_tokens`/`fit_bytes`/`shown`/`withheld`/`total`/`over_ceiling` plus
  `offset`/`limit`; plain-text output pages lines with a `// bleedwire shaped ...` header.
  `--pack-task` keeps its own v2 byte budget (`--max-bytes`, default 16000); `--batch` ignores
  shaping. Exit `3` fires when `--max-tokens` withholds rows or overflows the envelope.
- **MCP is read-only and stdio-only.** 42 tools cover query/analysis helpers, pure quality
  snapshot/delta, Blood test-gate parity, and startup-context `bleedwire_doctor`/`bleedwire_skipped`;
  git history, actual edit verbs, batch, `--situ`, `--run-trace`, and cache/ignore/size flags stay
  CLI-only because `bleedwire.mcp` remains `caps: [.Stdio]`. `tools/list` supports cursor/limit
  pagination and every tool accepts `offset`/`limit`/`max_tokens`; tools carry `readOnlyHint`
  and integer schemas. No HTTP transport or resources/prompts/logging.
- **quality-delta** compares only against this tool's deterministic snapshot format (v1).
- **Tests/behavior:** 260 tests pass with Blood 0.0.30 across 35 test files (`blood lint .` or
  each package name reports 0 findings); held-out Blood evals (`scripts/eval.sh`) and benchmark
  gates (`scripts/bench.sh`) pass.
