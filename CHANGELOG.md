# Changelog

All notable changes to bleedwire are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project
uses semantic versioning intent (`MAJOR.MINOR.PATCH`; pre-1.0 minor releases may change
behavior). The `0.1.0` line targets Blood `0.0.25`.

## [Unreleased]

### Fixed

- Qualified cross-package calls (`b.lib.f`) now resolve against namespace/package-qualified
  candidate names before package/workspace tiers, so same-named symbols in two packages are no
  longer misattributed to the caller's package. Dotted callees that match no candidate are
  classified external (manifest dependency/std root) or unresolved instead of binding to a
  same-name local definition. Added regression tests (151 total).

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
