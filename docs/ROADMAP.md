# bleedwire roadmap: to a complete, highly functional product

Current baseline (see `docs/RESEARCH.md`, `docs/DOGFOOD.md`, `docs/COMMANDS.md`): pure-Blood
CLI + MCP for Blood source trees — exact vendored compiler parser with M0 fallback, manifest
awareness (`package.blood`/`workspace.blood`), external/unresolved split, weighted PageRank
with edge provenance and `amb=` disclosure, Blood-aligned test planner, per-file BLAKE3 parse
cache with prune/size/entry caps, universal row-level `--max-tokens` and `--offset`/`--limit`,
quota-governed pack-task v2, 60+ flags, 42 read-only MCP tools (protocol negotiation,
tools/list pagination, universal per-tool shaping), 38 batch verbs, git history,
exact-parser-validated edit planning with call-site arity/HEAD contract checks and
`--verify[=parse|check|test|all]`, 214 tests across 31 test files, 0 lint findings/warnings,
and a four-package workspace split (pure core, host CLI, MCP, vendored parser) plus
production-hardening work: clause-correct signatures, cache semantic validation,
package-aware `--deps`, `prop`/sibling test planning, atomic stale-checked edits, subdirectory
git paths, workspace-member scoping, non-call/type/field/variant refs and dependency-aware
resolution, git-baseline `--quality-delta`, changed-set `--test-gate`, `--situ`,
`.gitignore`/`.ignore`/`--no-ignore`, `--max-file-size`, `--cache-prune`/`--cache-max-*`,
`--run-trace`, safe escaping, and startup-context MCP skipped/doctor tools. Still open:
typed/K2 resolution, parallel parse, manifest/graph cache, HTTP MCP, evals/bench gates.

This roadmap is ordered by dependency and user value. Effort is relative (S = days, M = 1–2
weeks, L = multi-week for one focused developer).

---

## Definition of done for v1.0 (Blood-only)

A release is "complete" when all of these hold:

1. **Trustworthy answers:** exact parsing for all valid Blood source; `external` vs
   `unresolved` separated; namespace/package/owner resolution documented; ambiguity weighted or
   capped with disclosure; test-gate agrees with `blood test` for the same workspace.
2. **Fast at every size:** < 0.1 s warm on a typical package (100 files), < 3 s cold on the
   Blood monorepo, < 750 MB peak RSS; deterministic byte-identical output; content-hash cache.
3. **Complete agent loop:** map/for/task-pack → navigate/impact/uses/tests → quality → edit/
   safe-delete with dry-run/apply → verify after edit; CLI, MCP, and batch share one engine.
4. **Safe by default:** read-only unless `--apply`; edit plans validated; atomic writes;
   no network, no telemetry, no daemon; untrusted source can only cost bounded time/memory.
5. **Installable and supported:** one native binary per platform (plus WASM for web/CI),
   documented install, version pinning, upgrade path for the vendored parser, CI matrix.
6. **Measured:** held-out Blood eval suite (completeness, bytes, wrong-answer count), benchmark
   gates, fuzz/differential parser tests, self-dogfood gate in CI.
7. **Documented:** generated command reference, recipes for Claude Code / Codex / opencode /
   Hermes / generic MCP, limits and honesty contract stated in `--help` and docs.

---

## Phase 0 — Product baseline and release hygiene (S–M)

**Goal:** make the current working tool reproducible and shippable.

*Status:* largely done — CI, release checklist, changelog, commands/MCP/config/security docs,
smoke script, and pinned toolchain `0.0.30` exist; no installer/publish workflow or golden
per-mode suite yet.

- Initialize the repository, CI workflow (check, fresh tests, lint, release build, smoke tests,
  byte-determinism diff, self-dogfood `--dead-code`/`--quality-panel` gate).
- Pin toolchain (`toolchain: "0.0.30"` or current) and document upgrade procedure; vendor
  parser pin/update script and license notices.
- Versioned releases, changelog, single install script, `--version`/`--help` consistency test,
  reproducible release build flags (`--release --opt 3 --lto full`).
- Add golden smoke suite for every CLI mode and MCP/batch path (exact XML/JSON plus exit codes).
- `docs/COMMANDS.md` generated from `--help` (single source of truth) + quickstart README.

**Exit:** fresh clone builds, tests, lints, and produces the same binary/output in CI.

---

## Phase 1 — Truth and accuracy (M, highest priority)

**Goal:** eliminate remaining false claims and close the gap between "heuristic map" and
"Blood-aware index".

*Status:* items 1, 2, 4, 5 (approximation), and 7 are implemented in some form (external/
unresolved split, manifest ownership/entries/deps, provenance + fan-out weights + `amb=`,
Blood-style 1-hop/sibling planner with `--all-reaching`, `--skipped`/`--doctor`). Item 3
(typed resolver/K2) and item 6 (fuzzing/differential hardening) remain open.

1. **`external` vs `unresolved` split.** Classify unresolved references that resolve to
   `std.*`, first-party package namespaces (`pkg/*`), or declared package deps as `external`
   instead of `unresolved`; disclose both in map headers/JSON and every answer.
2. **Package/workspace awareness.** Parse `package.blood`/`workspace.blood` (pure data:
   name, entry, src, deps, members, caps) to:
   - resolve package/namespace ownership and visibility (`pub`/`priv` boundaries),
   - label local vs dependency calls,
   - find entry points without guessing `main`,
   - map `.Path`/`.Blood` deps to external surfaces.
3. **Typed resolution from exact AST.** Use exact-parser type facts (params, `let` annotations,
   fields, return types, generics, `Self`, trait/impl owners, `@derive` impls) to resolve dot
   calls more precisely; keep explicit ambiguity/fallback disclosure. Consider optional reuse of
   Blood's resolver/check outputs (not direct K2 store reads) for compiler-grade edges where
   available, with standalone fallback.
4. **Edge provenance and weighting.** Store per-edge provenance (`call`, `dot`, `split`,
   `final-segment`, `impl`, `type`) and split/weight ambiguous edges instead of only fan-out
   capping; expose `amb=` per symbol. Keep determinism.
5. **Test planner alignment.** `--test-gate` uses Blood's real reaching-test rules (sibling
   `*_tests.blood`, 1-hop callers, `--all-reaching` semantics, inline tests/props) so its
   answer matches `blood test` target selection. Include test-only vs dead distinction.
6. **Parser hardening.** Differential exact-vs-M0 corpus + property/fuzz tests (`pkg/verify`);
   graceful fallback on malformed/partial files; byte-span line/column correctness; UTF-8
   edges; multi-namespace files; `@derive` generated defs marked `generated=1`.
7. **Honesty audit.** Every count/marker has one definition shared by XML, JSON, MCP, batch;
   `--skipped`/`--doctor` explain what was not indexed and why.

**Exit:** on Blood's own repo and `blood-ttfx`, a labeled answer audit shows zero wrong claims;
`external`/`unresolved`/`ambiguous`/`capped` reconcile; test-gate matches `blood test` targets.

---

## Phase 2 — Performance, memory, and incremental scale (M)

**Goal:** stay interactive on large workspaces and eliminate repeated work.

*Status:* per-file BLAKE3 parse cache (`--cache`, `--no-cache`, `--cache-stats`, env root
precedence, strict format, corrupt self-heal) is done; manifest/graph cache, prune/size cap,
parallel parse, compact-token/CSR work, memory/deadline limits, ignore-file parsing, symlink
policy, and benchmark gates remain open.

1. **Content-hash cache** under `~/.cache/bleedwire` (versioned, atomic): per-file parse/refs
   cache keyed by content hash + parser version; manifest hash for resolution graph; prune/limit
   command; `--no-cache`; corrupt-cache self-heal.
2. **Parallel parse/read** with `std.tasks` pools above a file-count threshold, preserving
   deterministic order; bounded worker count; measure threshold overhead.
3. **Compact data structures:** offset-based tokens/refs instead of owned strings; CSR/weighted
   adjacency; reuse buffers for grep/render; avoid repeated full-string allocations in
   XML/JSON renderers; keep output byte-identical.
4. **Memory and time budgets:** cap file size, symbol count and ambiguity edges with clear
   disclosure; enforce optional `--max-memory`/deadline; benchmark gates on self, `blood-ttfx`,
   `apps/blood-loc`, and Blood monorepo.
5. **Filesystem correctness:** `.gitignore`/`.ignore` (or `--no-ignore`), `--exclude` symmetry
   for dirs/files, symlink policy, explicit `--max-file-size`, deterministic sorted crawl
   across all roots; fix path normalization for absolute roots and git joins.

**Exit:** monorepo map under 3 s / < 750 MB; warm package run < 0.1 s; cache invalidation tested;
outputs identical with/without cache; all benchmark gates in CI.

---

## Phase 3 — Complete query surface (M–L)

**Goal:** finish the ripwire-class query set where it makes sense for Blood; explicitly cut the
rest. See `docs/PARITY.md` for exact ripwire semantics.

*Status:* universal row-level `--max-tokens` and `--offset`/`--limit` pagination across every
verb (whole-row omission, `over_ceiling`/`fit_bytes`, complete XML/JSON or plain-text
disclosure), `--pack-signatures`, `--skeleton`, `--detail`, `--deps`, `--external-surface`,
`--graph-query`, `--clones`, `--slice`, `--arch`, `--recall`, `--lego`, `--doc-drift`,
`--doctor`, `--skipped`, `--run-trace`, and `--explain-rank` are implemented. Still open:
BM25 mode, legend compression, `--wrap`, `--help-task`, shell completions.

High-value additions:
- **Token-budgeted shaping:** real row-level `--max-tokens`/`--token-budget` (omit rows/bodies
  by priority, emit `over_ceiling`/`fit_bytes`, never cut XML/JSON mid-token), `--detail=N`,
  `--pack-signatures` (bodies elided), `--skeleton`.
- **Task bundle polish:** `--pack-task` with explicit section quotas (map/callers/tests/bodies),
  `--for` output bundle with route explanation (`--explain-rank`), optional lexical BM25 mode
  to match ripwire's non-PPR ranking where desired.
- **Understanding:** `--recall` over `docs/` and `///` docs, `--lego` (trait/service
  implementation checklist), `--deps` (package/module dependency graph + cycles via Tarjan),
  `--external-surface` (std/pkgs referenced by this workspace).
- **Structure & quality:** `--clones` (fingerprints/normalized AST), `--slice` (variable
  def-use within a function), `--communities` (clusters), `--arch=FILE` layering rules,
  `--doc-drift` (documented claims vs definitions), `--owners` per dir, `--map-diff` between
  snapshots/revisions, `--graph-query` small query language, `--explain-rank`.
- **Runtime diagnostics:** `--from-trace` refinements (inlining, relative paths, multiple
  workspaces), `--run-trace=CMD` (run a command, map compiler/test failure frames to defs),
  optional compiler check diagnostics ingestion.
- **Diagnostics & setup:** `--doctor` (toolchain, cache, parser vendor, git availability),
  `--skipped`, `--flags` (Blood env vars from `std.sys.Env` usages/shell tools), `--whereis`,
  `--batch` coverage for history/edit verbs where capabilities allow.

Non-goals (documented): 28 other languages, tree-sitter grammars, C/C++ preprocessing,
K2 store binary parsing, persistent server/daemon, ML/embedding ranker, remote multi-user
service.

**Exit:** each advertised flag is implemented, documented, tested, JSON/XML-validated, and
covered by `--help`; no unimplemented flags in help.

---

## Phase 4 — Change safety and edit workflow (M)

**Goal:** make edits trustworthy rather than just line-range planners.

*Status:* byte-span/line edit planning, exact-parser validation before writes (`parse-rejected`
+ capped diff), `missing-payload` refusal, call-site arity + HEAD contract `--edit-check`,
`--edit-check-strong`, `--edit-safety`, atomic stale-checked writes, `--verify[=parse|check|test|all]`
post-apply gates, `--pr-context` base validation, `--situ` working-tree briefing, and
`--run-trace=CMD` are done. Still open: backup/rollback transactions, expanded quality-delta
kinds, `--merge-scout`, dirty/untracked guards.

- Use exact byte `span_lo/span_hi` (not only line ranges) for `--replace-symbol-body`,
  insert, delete; preserve comments/formatting/CRLF precisely; validate syntax with
  exact parser after planning; reject edits that produce `blood.Rejected`.
- Post-apply checks: optional `--verify` running `blood check`/`blood test` (or fast parse)
  and reporting regressions; atomic write + rollback on failure; `--diff` preview.
- Stronger `--edit-check`: parameter/arity counts from exact signatures, `needs`/`fails` /
  contract changes, caller migration hints; outcomes as data in JSON.
- Expand `--quality-delta` kinds (complexity, coupling, clones, missing tests, new dead code,
  nonlocal state) with baseline from git revision or snapshot file; exit-code gate stable.
- History workflows: `--situ` (blast radius + co-changes), `--merge-scout` (conflict order),
  `--cochange-groups`, merge-base PR context with tests-to-run rollup.
- Safety: refuse edits on untracked/dirty paths unless `--force`, backup/restore manifest,
  path-traversal guards, clear dry-run default.

**Exit:** edit/safe-delete plans verified by parse+check; round-trip tests on real Blood
packages; no write without `--apply`; all safety refusals tested.

---

## Phase 5 — Agent integration and workflow ecosystem (S–M)

**Goal:** make agents use it correctly and cheaply.

*Status:* MCP exposes 42 read-only tools (analysis/edit-inspection, pure quality/tests parity,
and startup-context skipped/doctor) with bounded stdio framing, protocol negotiation,
`tools/list` cursor/limit pagination, universal per-tool `offset`/`limit`/`max_tokens` shaping,
`readOnlyHint` annotations, integer schemas, and the same renderers as the CLI; CLI-first docs
and generic client stanza exist. Git history/edit-mutation tools and batch stay CLI-only while
MCP is `caps: [.Stdio]`. Still open: `--wrap=AGENT` recipes, skill/hook installers,
`.bleedwirerc`/`BLEEDWIRE_*`, `--help-task`.

- MCP hardening: protocol versions (current modern + handshake), pagination/caps, tool
  annotations (`readOnlyHint`, `destructiveHint`), error taxonomy, structuredContent where
  useful; read/edit tool profiles (`--mcp-tools`); consider HTTP transport only behind flags.
- Extend MCP tools to git/history and edit-planning (safe dry-run first), plus batch tool.
- `--wrap=AGENT` recipes that print (never edit) configs: Claude Code SessionStart hook text,
  Codex, opencode AGENTS.md, Hermes, Cursor, generic MCP stanza — mirroring ripwire's
  install/agent guidance with Blood-specific commands.
- Skill files/hook installation, `--scan-skills` optional safety check, shell completions,
  `.bleedwirerc` config (excludes, defaults), environment variables (`BLEEDWIRE_*`), and
  `--help-task` command router.
- CLI-first workflow text and concise output profiles; `--doctor` integration checks.

**Exit:** fresh agent setup in one command/recipe; MCP conformance smoke tests across
versions; tool schemas documented; CLI and MCP outputs identical for shared verbs.

---

## Phase 6 — Portability, packaging, and security (S–M)

*Status:* CI on Ubuntu with pinned Blood 0.0.30, `docs/SECURITY.md`, `docs/RELEASE.md`,
`docs/PARSER_REUSE.md`, `THIRD-PARTY-NOTICES.md`, parser pin notes, and cache threat/limits
disclosure exist. Open: platform matrix, installers/checksums, WASM, fuzzing, SBOM.

- Platform matrix: Linux x86-64/arm64, macOS arm64, Windows (path separators, git spawning,
  line endings); WASM build path for CI/web use.
- Reproducible release pipeline, checksums, installer, upgrade/migration notes, semantic
  versioning and compatibility policy for Blood toolchain versions.
- Vendored parser lifecycle: update script, pin, differential test on upgrade, fallback
  guarantee if parser vendoring drifts.
- Security/threat model doc: read-only default; MCP stdio framing bounds; untrusted files only
  cost bounded parse time/memory; no network/telemetry; edit path containment; fuzz corpus
  for lexer/parser/MCP JSON/batch parser.
- License/notice hygiene (MIT vendored parser, THIRD-PARTY-NOTICES) and SBOM-style inventory.

**Exit:** CI matrix green, installers verified, security doc reviewed, fuzz corpus runs
cleanly (no traps).

---

## Phase 7 — Measurement, evals, and continuous quality (ongoing)

- **Held-out Blood eval suite** (like ripwire's EVALS): realistic tasks graded on completeness,
  wrong-answer count, bytes, and tool calls — for map/for/callers/impact/test-gate/pack-task/
  edit-check. Publish numbers with instrument and caveats.
- **Benchmark gates** in CI: wall time, RSS, instructions/allocs (Blood `profile`) on fixed
  corpora; regression thresholds.
- **Dogfood loop**: run bleedwire on itself on every PR (`--dead-code`, `--quality-panel`,
  `--affected`, `--test-gate`), track signal trends; keep completing the loop
  (`docs/DOGFOOD.md`).
- **Migration tests** against multiple Blood versions; vendor-parser differential snapshots;
  cache corruption/upgrade tests; deterministic-output diffs across platforms.
- **Release checklist** and changelog discipline; user feedback loop from a real Blood
  workspace; iterate on false positives/negatives before adding new verbs.

**Exit:** a new release can be cut with measured claims, reproducible benchmarks, green eval
gates, and no known claim-vs-behavior discrepancies.

---

## Suggested execution order

1. **Phase 1 accuracy** (external/unresolved, packages, test planner, typed resolution) — trust
   is the product.
2. **Phase 2 cache + parallel + memory** — makes large-repo use pleasant and unlocks Phase 3/4.
3. **Phase 3 token shaping + remaining high-value queries** (`--deps`, `--recall`, `--lego`,
   `--doctor`, `--skipped`, proper budgets) — completes the daily agent loop.
4. **Phase 4 edit verification and post-apply checks** — makes "change it safely" real.
5. **Phase 0/5/6 release, agent recipes, packaging, security** — run in parallel as soon as
   Phase 1 settles.
6. **Phase 7 evals** — start instrumentation during Phase 2–3, gate every release from then on.

Remaining high-value sequence from the current snapshot:
1. Typed/K2-assisted resolution and real Blood planner alignment (including batch
   `test-gate` parity with the CLI planner).
2. Manifest/graph cache layer and parallel deterministic parse; benchmark gates on self /
   `blood-ttfx` / monorepo.
3. Multi-file edit transactions/backups and dirty/untracked edit guards; expanded
   quality-delta kinds.
4. `--wrap` recipes, `--doctor` toolchain/cache diagnostics beyond index/git, and optional
   history MCP only if the `.Stdio` capability boundary is deliberately revised.
5. Held-out Blood eval suite + documented benchmark numbers per release.
