# Changelog

All notable changes to bleedwire are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project
uses semantic versioning intent (`MAJOR.MINOR.PATCH`; pre-1.0 minor releases may change
behavior). The `0.1.0` line targets Blood `0.0.30`.

## [Unreleased]

### Added

- Production-hardening fixes across parser, index, cache, host, and MCP:
  - Exact parser preserves complete `needs`/`fails`/`ensures`/`from`/`requires`/`where` clauses
    and `linear` modifiers in signatures; handles nested clause braces and literals.
  - `--deps` groups by declared package manifest (`pkg:<name>`) with namespace/directory
    fallback, so shared-namespace workspaces no longer collapse to one module.
  - Test planning includes `prop` definitions and sibling `*_spec.blood` / `tests.blood`
    conventions; `--lego` matches generic `impl<T> Trait for Type` declarations.
  - Qualified member lookups (`Service.fn`, `Type.method`, `Trait.member`) work across
    `--defs`, `--callers`, `--uses`, `--impact` and graph queries.
  - MCP tools carry `readOnlyHint: true`, unsigned integer arguments use JSON Schema
    `integer`, `bleedwire_explain_rank` defaults `top_k=10`, and missing `bleedwire_detail`
    targets return `isError: true`.

### Fixed

- Qualified cross-package calls (`b.lib.f`) now resolve against namespace/package-qualified
  candidate names before package/workspace tiers, so same-named symbols in two packages are no
  longer misattributed to the caller's package. Dotted callees that match no candidate are
  classified external (manifest dependency/std root) or unresolved instead of binding to a
  same-name local definition.
- Parse cache rejects semantically invalid entries (`Ref.from` out of range, inconsistent
  spans/lines, forged `Def.path`), avoiding traps while self-healing; parser mode bumped to
  `exact-first+m0-fallback/v2` (format `v1` unchanged).
- JSON/XML escaping handles C0 control characters so source cannot produce invalid output or
  MCP responses; `found=0`/gate/error status detection inspects real top-level fields rather
  than source substrings.
- Unknown single-dash flags and missing value arguments fail as usage errors (exit 2).
- Git history paths work from subdirectory crawl roots; `--apply` verifies on-disk freshness
  (`stale-file`) before atomic replacement.
- Added regression tests (167 total).

### Added — Wave 2

- Workspace scoping: root `workspace.blood` members filter the crawl, nested unlisted
  workspaces are skipped (`non-member`), and declared `vendor/...` members are included.
- Non-call/type/field/variant references now resolve into graph edges with receiver hints
  (paths, fields, enum variants, types), enabling callers/impact/uses/dead-code for them;
  cross-package resolution respects declared manifest dependencies; `--affected` accepts
  package/workspace manifests and package directories.
- Git workflows: bare/`=REV` `--quality-delta` builds baselines from git; bare
  `--test-gate`/`--test-gate=@changed` targets changed files; `--situ` summarizes working-tree
  changes, callers, tests, and risk. History paths work for subdirectory/absolute roots.
- Resource guards: `--max-file-size=N` (`too-large` skips), `.gitignore` support with
  `--no-ignore` (`ignored` skips), and `--cache-prune` for `<cache_root>/v1`.
- `--run-trace=CMD` executes argv-split commands and maps stdout+stderr frames; `--verify`
  re-reads applied edits to check exact content/parse (`write-verify-failed`).
- MCP: added pure `bleedwire_quality_snapshot` / `bleedwire_quality_delta`,
  protocol-version negotiation (`2025-03-26`/`2025-06-18`), `all_reaching` + witness paths on
  `bleedwire_test_gate`, and matching integer/annotation schemas.

### Added — P0/P1/P2 alignment wave (ripwire parity & Blood-native depth)

- **P0-1 (Resolution & visibility):** AST-assisted typed resolution from exact-parser param,
  `let`, field, return, and `Self` hints; synthesized `@derive` impl definitions (`generated=1`);
  cross-package `priv` visibility enforcement; cache parser mode bumped to
  `exact-first+m0-fallback/v4`.
- **P0-2 (`--test-gate` parity, untested obligation & exit `6`):** Migrated `--batch` `test-gate`
  and `history` (`--pr-context`/`--situ`) from legacy `reaching_tests` to `blood_test_plan` /
  `blood_test_gate_plan`; added `untested` impacted-symbol obligation (capped at 25, ranked by
  fan-in/cc/depth) and exit `6` partial verdict when no tests fire but untested obligations,
  ambiguous targets/graph, or def-less changed files remain.
- **P0-3 (Edit `--apply` safety):** Added automatic rollback on `--verify` failure
  (`write-verify-failed`), symlink target refusal (`lstat`), and git dirty/untracked target guards
  (overridable with `--force`).
- **P1-4 (Pure BM25F `--for` retrieval):** Replaced PPR-fused `--for` with pure lexical Okapi
  BM25F (`k1=1.5`, `b=0.75`, 5 weighted fields: name×4, doc×2.5, sig×1.5, path×1, body×1),
  camelCase/snake_case subtoken splitting, `name-exact` vs `subtoken+body` query-shape routing,
  mention anchoring, test-file demotion, and route disclosure in `--for` and `--explain-rank`.
- **P1-5 (Scale, graph cache & memory guard):** Added Tier 1 content-keyed corpus manifest/graph
  cache (`<root>/v1/graph/...gcache`, bit-exact `f64`), parallel deterministic parsing via
  `std.tasks.par_map` (`PoolTasks`, `.Scheduler` cap on host only), and `--max-memory=BYTES|MB`
  guard (exit `5`, `memory-limit-exceeded`).
- **P1-6 (`--quality-panel` & `--quality-delta` depth):** Evolved `--quality-panel` to 6
  orthogonal evidence families with `--quality-preset=strict|default|lenient` and
  `--quality-cut=N`; expanded `--quality-delta` with Blood-native `needs`/`fails` contract drift,
  dead-code, and clone checks plus `.bleedwire_quality_acks` / `--quality-ack[=REASON]`.
- **P2-7 (Evals & benchmarks):** Added held-out Blood eval suite (`evals/`, `scripts/eval.sh`)
  and CI benchmark regression gates (`scripts/bench.sh`).
- **P2-8 (Agent ergonomics):** Added zero-index `--help-task=QUERY` verb router
  (`bleedwire.help-task/v1`), `--wrap[=claude|codex|opencode|cursor|generic|list]` integration
  recipes (`bleedwire.wrap/v1`), and `.bleedwirerc` project config loader with `--no-config`.
- **Quality:** 260 tests passing across 35 test files (186 core / 54 host / 20 MCP), 0 lint
  findings, all eval and benchmark gates green.

### Added — follow-up hardening

- Universal output shaping and pagination: `--max-tokens` now trims whole rows for every
  single-shot query verb (XML/JSON metadata `est_tokens`/`max_tokens`/`fit_bytes`/`shown`/
  `withheld`/`total`/`over_ceiling`; plain-text whole-line fallback); new `--offset=N` and
  `--limit=N` page every verb; MCP tools accept the same `offset`/`limit`/`max_tokens` args.
- Contract-aware edit checks: `--edit-check` scans caller call sites for arity mismatches
  (`arity_checked`/`checked`/`incompatible`/`unread`) and compares params/visibility against
  git HEAD (`head_status`, `base_params`, `base_vis`); strong checks share HEAD enrichment.
- Post-apply verification modes: `--verify=parse|check|test|all` (bare `--verify` remains
  exact content + parse) runs `blood check`/`blood test` gates from the crawl root.
- Cache caps: `--cache-max-bytes=N` and `--cache-max-entries=N` evict oldest-mtime entries
  under `<cache_root>/v1` (path tie-break) and report `evicted=` in `--cache-stats`.
- Ignore handling: root/per-directory `.ignore` files are honored alongside `.gitignore`
  with backslash escapes and `--no-ignore` opt-out.
- MCP: 42 tools (added startup-context `bleedwire_skipped` / `bleedwire_doctor` without
  adding MCP capabilities), `tools/list` cursor/limit pagination with `nextCursor`, and
  universal per-tool `offset`/`limit`/`max_tokens` shaping properties; git history remains
  CLI-only under `caps: [.Stdio]`.
- Quality: zero lint findings and zero warnings across all packages; 214 tests across 31
  test files (153 core / 41 host / 20 MCP).

## [0.1.0] - 2026-12-28

First complete working release: a Blood-only, ripwire-style code map, analysis, and
change-safety toolkit for Blood source trees, written in pure Blood (toolchain `0.0.25`). One
binary, no daemon, no network, no telemetry.

### Added

- **Indexing and parsing.** Deterministic recursive crawl of `.blood` files with default
  directory skips (dot-directories, `target`, `build`, `dist`, `out`, `node_modules`, `vendor`,
  `__pycache__`) and repeatable `--exclude=SUBSTR`; unreadable/invalid-UTF-8 files skipped with
  reason `unreadable`.
  - Exact parser adapter over the vendored Blood compiler syntax parser (MIT, 28 files under
    `src/syntax/`, see `THIRD-PARTY-NOTICES.md`), with graceful fallback to the built-in M0
    structural scanner on rejected files.
  - Byte spans, docs, attributes, fields, variants, traits/services/layers/impls, tests/props,
    receiver hints, and call/dot/type references.
  - Pure-data manifest reader for `package.blood` and `workspace.blood` (`name`, `entry`,
    `src`, `deps`, `test_deps`, `members`) feeding package/workspace ownership tiers,
    dependency-aware external classification, and map `entry='1'` markers.
- **Graph and ranking.** Tiered heuristic resolution (same file → namespace → owner type →
  package/workspace → all; fan-out capped at 16 with `capped=` disclosure); edge provenance
  (`call`, `dot`, `final-segment`, `impl`, `split`) and fan-out weights; weighted outgoing
  PageRank (damping 0.85, 32 iterations) and personalized lexically seeded PPR for `--for`;
  `external` vs `unresolved` split; `amb='K'` per-symbol ambiguity counts; map
  header `external`/`ambiguous`/`capped` and row `entry`/`amb` markers in XML and JSON.
- **Blood-aligned test planner.** `--test-gate` uses 1-hop direct test callers plus sibling
  `*_tests.blood`/`*_test.blood` selection by default, with `--all-reaching` for transitive
  reverse-call reachability; output includes the planner `rules` disclosure and exits `4` when
  tests are found.
- **Content-hash parse cache.** BLAKE3-keyed per-file parse cache (format version + parser
  mode + path + source content), strict length-prefixed versioned entries, atomic best-effort
  stores, corrupt-entry self-heal, `--cache=DIR`, `--no-cache`, `--cache-stats` (stderr
  counters), and env precedence `BLEEDWIRE_CACHE_DIR` → `XDG_CACHE_HOME/bleedwire` →
  `HOME/.cache/bleedwire` plus `BLEEDWIRE_NO_CACHE`. Cached and uncached stdout are
  byte-identical. Manifests and graph state are not cached.
- **Token/bundle shaping.** Row-level `--max-tokens` for `map` and `--for`: whole rows omitted,
  never mid-document cuts, complete XML/JSON envelope with `est_tokens`/`max_tokens`/
  `fit_bytes`/`shown`/`withheld`/`total`/`over_ceiling`/`counts_floor`, exit `3` when rows are
  withheld or the empty envelope exceeds the ceiling; `--pack-task` v2 quota-governed bundle
  (default 16000 bytes; sigs 45% / callers 20% / tests 8% / bodies 25% / reserve 2%;
  `over_ceiling='1'` marker document); `--pack-signatures[=N]` (default 50), `--skeleton`,
  `--detail=NAME [--depth=LEVEL]` (0 signature, 1 graph+doc, 2 body), and
  `--explain-rank[=TASK]` score breakdown.
- **New query and analysis verbs.** `--deps` (module graph + Tarjan cycles),
  `--external-surface`, `--graph-query=EXPR` (`callers`/`callees`/`impact`/`path`/`dead`/
  `defs`), `--clones[=N]` (normalized token-skeleton fn-body clone groups), `--slice='FUNC VAR'`
  (lexical line-role slice), `--arch=FILE` (deny/allow layering rules with exit `2` gate),
  `--recall=QUERY [--docs-dir=DIR]` (lexical recall over index or markdown/text docs),
  `--lego=NAME` (trait/service implementation checklist), `--doc-drift[=FILTER]` (documented
  symbol drift with plausibility filter), `--doctor` (10 index/git checks), and `--skipped`
  (crawl-skip disclosure grouped by reason).
- **CLI modes (60+ flags).** Ranked map (`--top-k`), `--for`, `--exemplar`, `--pack-task`
  (`--max-bytes`), `--outline`, `--tree`, `--around`, `--path`, `--connect`; navigation with
  `--defs`, `--callers`, `--callees`, `--uses`, `--impact` (`--depth`), `--grep`, `--expand`,
  `--from-trace`, `--affected`; tests/quality with `--test-gate`, `--dead-code`, `--metrics`,
  `--quality-panel`.
- **Git-backed history and quality baselines.** `--hotspots`, `--cochange`, `--owners`,
  `--pr-context` (empty or leading-`-` base refused as `invalid-base`),
  `--quality-snapshot`, and `--quality-delta` (exit `2` on metric debt). History caps: last
  500 commits for churn/hotspots, last 300 for co-change.
- **Validated edit planning.** `--edit-check`, `--edit-check-strong`, `--edit-safety`,
  `--replace-symbol-body`, `--insert-before-symbol`, `--insert-after-symbol`, `--safe-delete`
  with `--edit-payload=FILE|-`. Byte-span splices (fallback line-range planner) preserve
  outside bytes/EOL; every plan is exact-parser validated and refuses `parse-rejected` with a
  capped diff preview (no write even with `--apply`); missing/unreadable payload file refuses
  `missing-payload` instead of planning an empty payload; dry-run by default, writes only with
  `--apply`, caller-gated deletes (`--force` overrides).
- **Agent surfaces.** Hand-rolled stdio MCP server (`--mcp`) over newline-delimited JSON-RPC
  2.0 with 38 read-only tools, 4 MiB inbound line bound, protocol/error framing, and JSON/XML
  answers matching CLI renderers; `--batch=FILE` line-oriented runner with 38 verbs in XML or
  one JSON document.
- **Documentation and release hygiene.** `--help`/`--version`, this changelog, command
  reference (`docs/COMMANDS.md`), MCP guide (`docs/MCP.md`), configuration/cache notes
  (`docs/CONFIG.md`), security/threat model (`docs/SECURITY.md`), release checklist
  (`docs/RELEASE.md`), CI workflow, and portable smoke script.
- **Tests.** 149 Blood tests across 20 test files (lexer/parser, exact/M0 differential,
  manifests, resolution/ranking, cache format/self-heal, queries, shaping/budget,
  insights/arch/clones/slice/recall/lego/doc-drift, history with temp git repos, validated
  edit planning/verification, MCP stdio framing, batch, optimization regressions, main/CLI
  dispatch); `blood lint bleedwire` reports 0 findings.

### Known limits

- Resolution remains heuristic: no full type inference, cross-package visibility enforcement,
  compiler K2 store, or typed resolver; `external` vs `unresolved` is qualifier/builtin/
  manifest-dependency heuristic; `--external-surface` is a call/dot-name floor.
- Cache is per-file parse only: no manifest/graph cache, no prune/size cap, no parallel parse;
  old entries accumulate until removed manually. No config file; runtime env vars are limited
  to cache root/disable controls.
- Only `.blood` source files are symbol sources; manifests are data; docs are scanned only by
  `--recall --docs-dir`.
- Edit validation is exact-parser syntax only (no type check/compile); `--apply` writes the
  whole file non-atomically with no backup or post-apply `blood check`/`blood test`.
- `doc-drift`, `clones`, `slice`, `arch`, `lego`, `recall`, `deps`, and `doctor` are heuristic
  acyclic helpers with their disclosures; `doctor` covers 10 index/git checks, not toolchain
  or cache diagnostics.
- `--max-tokens` shapes `map` and `--for` only; other modes ignore it. `--pack-task` reports
  `over_ceiling='1'` without changing exit code.
- MCP exposes read-only query/analysis tools only: no git history, snapshot/delta, actual
  edit verbs, batch, `--doctor`, `--skipped`, or cache controls; no HTTP transport,
  pagination, authentication, or tool annotations.
