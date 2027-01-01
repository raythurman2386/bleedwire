# Building ripwire for Blood, in Blood

Research notes and design for a **Blood-only** version of [ripwire](https://github.com/redhat-et/ripwire),
written in [Blood](https://github.com/anomalyco/blood). This document was produced alongside a
working M0 prototype in this directory (`bleedwire`) that compiles and passes its tests with the
local Blood toolchain (research baseline was `0.0.25`; the workspace is now pinned to `0.0.30`).

---

## 1. What ripwire is (the thing to port)

ripwire describes itself as "the ripgrep of AI context": a zero-dependency C++23 CLI + MCP server
that parses a repository, builds a ranked code graph, and answers agent questions without reading
whole files. Key properties from `docs/ARCHITECTURE.md` and `docs/REFERENCE_GUIDE.md`:

- **Pipeline:** `ingest → graph → rank → serialize → cli/mcp` (five stages, plain data between
  them, no back edges).
- **Scale in the reference implementation:** 476k lines of C++/headers in `src/`, ~1.5k entries in
  `test/`, 214 long flags, 33 MCP verbs, 29 vendored tree-sitter grammars (languages/formats).
- **Ingest:** deterministic sorted crawl, denylist + `.gitignore`, per-language tree-sitter
  `tags.scm` queries, parallel parse pool, idempotent incremental cache.
- **Graph + rank:** name-based call edges (heuristic; ambiguity split rather than guessed),
  Personalized PageRank over symbol graph; `--for` adds lexical/embedding-free ranking signals.
- **Answers (representative):** default ranked map; `--for`, `--pack-task`, `--exemplar`,
  `--lego`, `--recall`; `--defs`, `--callers`, `--callees`, `--uses`, `--impact`, `--path`,
  `--around`, `--expand`, `--grep`, `--from-trace`, `--verify`, `--graph-query`; `--test-gate`,
  `--affected`, `--edit-check`, `--replace-symbol-body`, `--insert-before/after-symbol`,
  `--safe-delete`, `--slice`; `--quality-panel`, `--hotspots`, `--clones`, `--lint`,
  `--quality-delta`, `--metrics`, `--deps`, `--arch`, `--dead-code`, `--doc-drift`.
- **Output discipline ("honesty contract"):**
  - every answer carries a legend; counts name their unit;
  - a zero means "none found", never "none exists";
  - `amb=K`, `ambiguous=`, `unresolved=`, `external=`, `declined=`, `counts_floor="1"`,
    `shown_*`/`*_capped=` disclose what the graph does not know;
  - XML is deterministic and XML-escaped; `--json` is an allow-list mirror;
  - exit codes: `0` answer, `1` refusal/no match/input/git error, `2` policy gate or bad
    usage, `3` token-budget shaping withheld rows/over ceiling, `4` open test gate.

The differentiator is not any single feature but **graph + ranking + honest disclosure + cheap
default output + edit-time safety**.

---

## 2. What Blood is (the implementation language)

Blood is a self-hosting, ownership-checked, compiled language (pre-alpha, MIT). From the repo's
`README.md`, `skills/blood/SKILL.md`, `docs/guide/language.md`, `compiler/README.md`:

- **Build targets:** native (x86-64/arm64) and WebAssembly; compiler itself is written in Blood.
- **Syntax/semantics relevant to this work:**
  - files are `.blood`; `namespace a.b` spans to the next `namespace`; **no imports** — dotted
    paths (`p.thing`) or prelude names; dot paths, never `::`;
  - items: `fn`, `struct`, `enum`, `const`, `test`, `prop`, `trait`, `service`, `layer`,
    `bundle`, `impl`, `type ... where ...`, `@derive(...)`, `@attr(...)`;
  - methods are ordinary top-level functions with dotted names, e.g. `fn Cart.total(c: Cart)`;
    trait/impl members are written `fn eq(a: Self, b: Self)`;
  - functions declare services and failures: `fn f() -> T needs { ... } fails { ... }`;
  - ownership: borrows by default, `mut`/`move` at call sites, `@derive(Copy)` for copy types,
    `linear` for move-once types; no `let mut`; closures passed inline; no `unsafe`;
  - tests live beside code in `*_tests.blood`; `blood test` uses a reachability planner
    (sibling tests + 1-hop callers, widening with `--all-reaching`), and supports services
    replacement (`provide { std.sys.MemFs }`), property tests, and model checking.
- **Tooling/packages useful here (all in the repo):**
  - `pkg/graph`: `DiGraph`/`CsrDiGraph`, BFS/DFS, Dijkstra/A*, Tarjan SCC, toposort;
  - `pkg/mcp` + `pkg/mcp/stdio`: MCP server core/transport (dual-era protocol) — ready for the
    ripwire MCP surface;
  - `pkg/regex`, `pkg/diff`, `pkg/jsonrpc`, `pkg/walk`, `pkg/git`, `pkg/fuzzy`, `pkg/trie`,
    `std.json`, `std.cli`, `std.sort`, `std.sys.*`, `std.r#test`;
  - compiler front end: `compiler/syntax` (~31.6k lines including tests) exposes
    `blood.parse(src) -> Surface` (full Blood AST, docs, attributes, spans) and
    `compiler/ingest` + `compiler/drive/read` expose the K2 read model;
  - Blood's own CLI already has `blood map` (modules, deps, cycles, hotspots, smells, outline,
    `--sig`, `--docs`, `--deps`, `--kind`, `--json`), `blood show --callers/--expanded/--sig`,
    `blood lint --dead`, `blood test` reachability;
  - compiler graph (`compiler/drive/read/graph_map.blood`) already classifies typed edges:
    `K2_USE_CALL`, `K2_USE_IFACE`, `K2_USE_BODY`, `K2_USE_DOT` (proven), `K2_USE_DOT_CAND`
    (conservative multi-target).

### Why a Blood-only version can be much smaller than ripwire

ripwire's bulk exists to handle 29 grammars, each with different AST shapes, name-resolution
quirks, and parse caches. For Blood there is **one language, one grammar, and an exact parser plus
typed semantic store already written in Blood**:

- No tree-sitter tables/vendoring needed for the long-term design (the compiler's Blood parser is
  the grammar);
- Resolution has Blood's own semantics: dotted methods, impl/trait members, namespaces with no
  imports, MIR/type info available from the compiler store (K2), sibling test files, `@derive`
  generated impls, package/workspace manifests;
- Blood's service/ownership model matches the tool's needs: a pure core (`caps: []`) and a thin
  host for Fs/Stdio/Env, like `apps/blood-loc` and `blood-ttfx`.

---

## 3. Strictly-for-Blood design

### 3.1 Scope boundary

- **Indexed inputs:** `.blood` files only (skip `.git/`, dot-dirs, `target/`, `node_modules/`,
  `build/`, `dist/`, `out/`, `vendor/`, `__pycache__/`). `package.blood` and `workspace.blood`
  are now read as pure-data manifests (ownership, entries, deps) but are not symbol sources;
  docs are scanned only by `--recall --docs-dir`.
- **Out of scope:** all other languages, tree-sitter, C/C++ build system, CMake/PGO, Windows
  variants, LSP bridging, skill-scanning (unless later wanted), ripwire's `.ripwire_*` caches.
- **Compatible where cheap:** XML element/attribute vocabulary and exit-code meanings
  (`counts_floor`, `unresolved`, `ambiguous`, exit 4 for test gate) so ripwire habits transfer.

### 3.2 Pipeline

```
crawl .blood files
  → lex (doc tokens, strings/raw/chars folded, UTF-8 safe)
  → parse items + members + fields/variants + tests
  → resolve refs by Blood namespaces/files/methods
  → graph (out/in adjacency, call sites)
  → rank (uniform PageRank; lexical + personalized PageRank for --for)
  → render (deterministic XML / JSON)
  → host CLI; optional MCP over pkg/mcp
```

### 3.3 Two parser tiers (M0 fallback + M1 exact, both shipped)

**M0 — standalone structural scanner (~2,150 lines incl. tests; kept as fallback).**
A pure-Blood lexer + parser that knows Blood's item grammar and brace structure. It extracts
defs (`fn`, methods, `struct`/fields, `enum`/variants, `trait`, `service`, `layer`, `impl`,
`type`, `const`, `bundle`, `test`/`prop`), signatures (with doc comments and spans), and refs
(call, dot call, upper-case type mentions). Resolution is name-based with tiers: same file →
same namespace → owner type → package directory → capped at 16 (`capped=` disclosed); methods
preferred for dot calls.

**M1 — exact Blood front end (implemented).** Research (`docs/PARSER_REUSE.md`) compared three
routes: vendoring the compiler syntax parser, path-depending on `compiler/`, and reading the
compiler K2 store (`~/.cache/blood/v1/ws/.../k2`, internal store_v2 format). Path-dependency
fails on version skew/trust (compiler is 1,132 files / 766k LOC, dev uses newer std APIs); the
K2 store is not a stable standalone format. The working route is now integrated:

- `vendor/blood-syntax/` vendors 28 Blood `compiler/syntax` files (~12.8k LOC, MIT, snapshot/patch notes
  in `THIRD-PARTY-NOTICES.md`) with two small compatibility shims (`vendor/blood-syntax/syntax_shim.blood`,
  `vendor/blood-syntax/syntax_codec_shim.blood`); only `priv` declarations were widened to `pub` for 0.0.25.
- `src/core/parse_exact.blood` adapts `Surface` (items, members, fields, variants, impl/member owner
  types, docs, attrs, expression and type arenas, byte spans) to the existing `Parsed`/`Def`/
  `Ref` contract, adding `span_lo`/`span_hi`/`attrs` and `Parsed.exact`.
- `parse_source` tries the exact parser first and falls back to `parse_source_scan` (M0) on
  `blood.Rejected` (malformed source, manifest files, etc.).
- Still heuristic: name/type resolution (no full resolver), receiver hints from written
  annotations/fields, generic args not part of owner type, field reads not emitted as call refs.

No tree-sitter: the repo ships a generic `pkg/tree_sitter` runtime but no Blood grammar table;
the vendored compiler parser is exact, in Blood, and compiles as a normal package.

### 3.4 Data model

Implemented in `src/core/parse.blood` and `src/core/index.blood`:

```text
Def { name, final_name, kind, ns, path, parent, line, end_line, vis, doc, sig, is_method }
Ref { from, name, kind ("call" | "dot" | "type"), line }
Index {
  files: Vec<FileRec>,          # path, ns, text, lines
  defs: Vec<Def>,
  sites: Vec<Site>,             # from, to, line, kind
  out_adj/in_adj: Vec<Vec<u64>>,
  unresolved, ambiguous, type_refs,
  rank: Vec<f64>,               # uniform PageRank baseline
}
```

Current M1/M2 additions beyond that base shape: edge provenance (`call`, `dot`,
`final-segment`, `impl`, `split`), per-site fan-out weights feeding weighted PageRank, an
`external` vs `unresolved` split, pure-data `package.blood`/`workspace.blood` manifest ownership
and entry names, byte spans, call-site lines, and the Blood-aligned test planner
(`blood_test_plan`). Still future: K2/compiler-store ids, a typed resolver, typed uses, and
generated-from-`@derive` marks.

### 3.5 Ranking

- Default: PageRank on weighted call edges, caller → callee (importance flows along calls, so
  widely used definitions rise), damping 0.85, 32 fixed iterations, deterministic. Multi-candidate
  refs split weight `1/fanout` across resolved targets (capped at 16) and outgoing weights are
  normalized per source; edge provenance (`call`/`dot`/`final-segment`/`impl`/`split`) is retained
  on sites.
- `--for="task words"`: pure lexical Okapi BM25F (`k1=1.5`, `b=0.75`, 5 weighted fields:
  name×4, doc×2.5, sig×1.5, path×1, body×1; deliberately NOT fused with PageRank) with
  camelCase/snake_case subtoken splitting (`src/core/bm25.blood`), `name-exact` vs
  `subtoken+body` query-shape routing, mention anchoring, and test-file demotion.
  `--explain-rank` exposes the route, terms, per-field BM25 scores, boosts/demotions, and hits.
- Both are deterministic; no stray timestamps/order dependence (crawl sorted, defs source order,
  edges sorted by def id insertion, top-k ties by id).

### 3.6 Output and honesty

- XML attributes are single-quoted and XML-escaped; graph answers carry `counts_floor='1'` where
  applicable and map headers disclose `unresolved`, `external`, `ambiguous`, `capped`; rows may
  carry `entry='1'` (manifest entry) and `amb='K'` — a zero is "none found".
- `--json` is an allow-list mirror as one document per invocation (`files`, `symbols`, `edges`,
  `unresolved`, `external`, `ambiguous`, `capped`, rows; tests, callers, etc.), with explicit
  `schema` fields on structured answers.
- Exit codes: `0` answer, `1` no matching def / refusal / bad input / git error / invalid
  `--pr-context` base / edit refusal (`parse-rejected`, `missing-payload`, `symlink-target`,
  `dirty-target`, ...), `2` unknown flag, `--quality-delta` debt, or `--arch` violation, `3`
  `--max-tokens` shaped output withheld rows or exceeded its ceiling (any verb), `4` `--test-gate`
  found tests to run, `5` `--max-memory` exceeded (`memory-limit-exceeded`), `6` `--test-gate`
  partial verdict (`untested > 0` or ambiguous target/graph with 0 tests selected). Batch
  precedence is `1` > `4` > `0`.
- `--max-tokens` and `--offset`/`--limit` apply universal row-level shaping/pagination to every
  query verb (whole rows omitted, complete XML/JSON envelope with
  `est_tokens`/`fit_bytes`/`shown`/`withheld`/`over_ceiling`/`offset`/`limit`), never raw
  truncation; `--pack-task` v2 enforces a quota-governed byte budget and `--batch` ignores shaping.
- Disclosed limits: resolution is heuristic (no type inference/K2); `external` vs `unresolved`
  is qualifier/builtin/manifest heuristic; edit validation is exact-parser syntax only.

### 3.7 Feature map: ripwire → Blood

| ripwire area | Blood-only plan | M0 status |
| --- | --- | --- |
| 29-language ingest | Blood lexer/parser (M0) → compiler parser/K2 (M1) | M0 done |
| Default ranked map | PageRank + deterministic XML/JSON | done |
| `--defs`, `--callers`, `--callees`, `--impact`, `--expand`, `--grep`, `--dead-code` | same, Blood-aware kinds (fields, variants, traits, impls, tests) | done |
| `--for`, `--exemplar`, `--pack-task`, `--recall` | lexical + PPR; exemplar = nearest callee/type; pack-task = quota-governed map + bodies + tests; recall over index/docs | done (pack-task v2, recall lexical) |
| `--test-gate`, `--affected` | Blood-aligned 1-hop/sibling planner (`--all-reaching`) with shortest witness paths for extra tests, `*_tests.blood` naming | done (heuristic graph approximation) |
| `--uses` (read/write/import) | call sites + whole-word textual mentions; typed uses from K2 | call/textual done; typed uses future |
| `--quality-panel`, `--hotspots`, `--clones`, `--lint`, `--metrics` | approximate complexity, signals, Tarjan cycles, token-skeleton clones | quality-panel/hotspots/metrics/clones done; `--lint` not a bleedwire verb |
| `--quality-delta`, `--edit-check`, `--replace-symbol-body` | deterministic snapshots, span edits validated by exact parser, strong edit checks/safety | done (call-site arity + HEAD contract surface; `--verify[=parse|check|test|all]` post-apply gates; no rollback) |
| `--path`, `--connect`, `--around`, `--graph-query`, `--batch` | BFS on the same adjacency; tiny query grammar; batch input file (38 verbs) | done |
| `--pr-context`, `--merge-scout`, `--situ`, `--owners`, `--cochange` | git history + changed-file call graph seeds | pr-context/owners/cochange/situ done; merge-scout future |
| `--from-trace`, `--run-trace` | parse compiler/backtrace frames (`path:line`), map to defs via `def_at` | from-trace and argv-only `--run-trace=CMD` done |
| `--scan-skill(s)` | json/grammar heuristics; optional, Blood-only repo skills use `skills/blood` | M3 (optional) |
| MCP server (42 tools) | hand-rolled stdio JSON-RPC in `src/mcp/server.blood`; same renderers as CLI; keep CLI primary | done (read-only tools, 4 MiB line bound, tools/list pagination, universal tool offset/limit/max-tokens, protocol negotiation) |
| `--json` | JSON allow-list mirror of XML | done across verbs |
| Edit verbs / safe-delete / slice | byte-span replace/insert/delete + line fallback; lexical slice | done (syntax-validated edits; lexical slice) |
| `--arch`, `--doc-drift`, `--flags` | layering rules file; `///` docs vs defs; `--flags` not implemented | arch/doc-drift done; flags future |

### 3.8 Blood-specific adaptations (what "strictly for Blood" changes)

1. **Resolution is cheaper and sharper:** namespaces without imports, `fn Type.method` naming,
   `impl Trait for Type` containers, `var.method()` dot calls, `@derive` impls, `pub`/`priv`
   visibility as written. Method candidates can be matched by final segment plus owner context.
2. **Test gate matches Blood's workflow:** tests are `test "..."`/`prop` definitions, normally in
   sibling `*_tests.blood`; `blood test` computes reaching tests (sibling + 1-hop callers by
   default, `--all-reaching`). `--test-gate` across CLI, MCP, `--batch`, and `history` now shares
   `blood_test_plan` / `blood_test_gate_plan` (including `untested` impacted-symbol obligations
   and exit `6` partial verdicts); consuming the real compiler K2 planner remains future work.
3. **Quality signals pick Blood-native facts:** `needs`/`fails` rows and `requires`/`ensures`
   contracts, `@derive` artifacts, `linear`/`Copy` ownership kinds, layer/service architecture
   (`provide`, bundles, `caps`), wrapper functions (small call-through), cycle/SCCs, test-only
   code. Skip C/C++-only surfaces (preprocessor macros, includes, CMake).
4. **Packages/workspaces are first-class:** read `package.blood`/`workspace.blood` to find
   members, entry points (`entry: "pkg.mod.main"`), `.Path`/`.Blood` deps so external vs local
   calls can be labeled; `std` and `pkg/*` can be mounted read-only for `--external-surface`.
5. **Runs anywhere Blood runs:** native and WASM targets; core `caps: []` pure functions make
   the index testable under `std.sys.MemFs` and the whole answer set deterministic in tests.

### 3.9 MCP and agent integration

`src/mcp/server.blood` implements the MCP stdio front door directly (newline-delimited JSON-RPC 2.0
over a bounded 4 MiB line reader) rather than depending on `pkg/mcp`. It exposes 42 read-only
tools over the same renderers as the CLI: `bleedwire_map`, `bleedwire_defs`, `bleedwire_callers`,
`bleedwire_callees`, `bleedwire_impact`, `bleedwire_for`, `bleedwire_grep`,
`bleedwire_dead_code`, `bleedwire_test_gate`, `bleedwire_expand`, `bleedwire_outline`,
`bleedwire_tree`, `bleedwire_path`, `bleedwire_connect`, `bleedwire_around`, `bleedwire_uses`,
`bleedwire_exemplar`, `bleedwire_pack_task`, `bleedwire_metrics`, `bleedwire_quality_panel`,
`bleedwire_affected`, `bleedwire_from_trace`, `bleedwire_deps`, `bleedwire_external_surface`,
`bleedwire_graph_query`, `bleedwire_clones`, `bleedwire_pack_signatures`, `bleedwire_skeleton`,
`bleedwire_slice`, `bleedwire_arch`, `bleedwire_pack_task_budget`, `bleedwire_recall`,
`bleedwire_lego`, `bleedwire_doc_drift`, `bleedwire_detail`, `bleedwire_explain_rank`,
`bleedwire_edit_check_strong`, `bleedwire_edit_safety`, `bleedwire_quality_snapshot`,
`bleedwire_quality_delta`, `bleedwire_skipped`, and `bleedwire_doctor`. Git history, actual edit
verbs, batch, and cache/ignore/size controls remain CLI-only because `bleedwire.mcp` stays
`caps: [.Stdio]`; skipped/doctor use startup context passed from the host. Keep the CLI primary
(same reason ripwire does: MCP schemas cost context every session). A `wrap`-style recipe that
prints, never edits, agent configs remains future work.

---

## 4. What was built and measured

Implemented modules (all pure Blood 0.0.30, std-only, plus the vendored MIT syntax parser):

- `src/core/lex.blood`, `src/core/parse.blood`, `src/core/parse_exact.blood` + `parse_exact/{syntax,types,expr,item}.blood`, `vendor/blood-syntax/**` — exact-first
  Blood parser with M0 fallback, byte spans, attrs, docs, receiver/owner hints.
- `src/core/manifest.blood` — pure-data `package.blood`/`workspace.blood` reader (names, entries, deps, members).
- `src/core/index.blood` — tiered resolution with manifest ownership (same file → namespace → owner
  type → package/workspace → all), `external` vs `unresolved` split, edge provenance and weights,
  weighted + personalized PageRank, `amb` counts, Blood-aligned test planner (`blood_test_plan`),
  core queries.
- `src/core/query.blood` + `query/{graph,context,task,quality,trace}.blood` — outline, tree, path,
  connect, around, uses, exemplar, classic pack-task, metrics, quality-panel, affected, from-trace.
- `src/core/budget.blood` + `budget/{packs,task_pack}.blood` — signature pack, skeleton, detail,
  explain-rank, quota-governed pack-task v2; `src/core/shape.blood` owns universal row-level
  `--max-tokens` shaping and `--offset`/`--limit` pagination across every verb.
- `src/core/insights.blood` — pure `--deps`, `--external-surface`, `--skipped`, `--graph-query`;
  `src/core/doctor.blood` owns pure doctor rendering with supplied git availability (host adds
  `git_available`, MCP receives startup context); `src/core/ignore.blood` is the pure
  `.gitignore`/`.ignore` matcher (including backslash escapes) for workspace-aware host crawling.
- `src/core/clones.blood`, `src/core/slice.blood`, `src/core/recall.blood`, `src/core/lego.blood`, `src/core/docdrift.blood`,
  `src/core/arch.blood` — clone groups, lexical slice, recall (index/docs), trait/service checklist,
  doc-drift heuristic, layering rules gate; `src/core/quality.blood` owns the pure quality
  snapshot/delta.
- `src/host/history.blood` — git hotspots, co-change, owners, PR context (validated base), situ
  working-tree briefing, and git-revision quality baselines.
- `src/core/edit.blood`, `src/core/edit_verify.blood` — byte-span/line edit planning,
  call-site arity + contract probing, exact-parser validation + diff preview, strong edit-check,
  edit-safety.
- `src/core/cache.blood` — pure BLAKE3 key/format/strict codec (`v1`); `src/host/cache_io.blood`
  owns environment root resolution, atomic Fs load/store, cached index builds, prune, and
  oldest-mtime size/entry eviction.
- `src/mcp/` (`server.blood`, `schema.blood`, `tools.blood`) — `bleedwire.mcp` package
  (`caps: [.Stdio]`); hand-rolled stdio MCP JSON-RPC server with 42 read-only tools, protocol
  negotiation, tools/list pagination, and universal per-tool shaping.
- `src/core/batch/` (`runner.blood`, `answers.blood`) — batch query runner over XML/JSON
  answers (38 verbs).
- `src/core/render.blood`, `src/host/` (`main.blood`, `cli.blood`, `crawl.blood`, `output.blood`,
  `loader.blood`, `dispatch.blood`) — deterministic XML/JSON renderers, 60+ flags, argv, crawl,
  cache/env wiring, `--json`, `--max-tokens`, `--max-bytes`, `--apply`/`--dry-run`/`--force`.
- Docs: `docs/COMMANDS.md`, `docs/MCP.md`, `docs/CONFIG.md`, `docs/SECURITY.md`,
  `docs/RELEASE.md`, plus research artifacts `docs/PARITY.md`, `docs/PARSER_REUSE.md`,
  `docs/DOGFOOD.md`.

Verification with Blood 0.0.30 (current wave snapshot):

- `blood check .` → `ok: check`
- `BLOOD_NO_VERDICT_CACHE=1 blood test . --all-reaching` → 260 tests passed, 0 failed across
  35 test files (186 core / 54 host / 20 MCP; exact/M0 differential, AST-typed resolution +
  `@derive` + `priv` visibility, manifests, two-tier graph/parse cache + parallel `par_map`,
  BM25F `--for` router, orthogonal quality-panel + Blood-native quality-delta acks, rollback edit
  safety, ergonomics/config, MCP stdio capture, batch, host CLI capture; pure core tests use no
  host capabilities); `scripts/eval.sh` (held-out Blood evals, `for-retrieval` 10/10 top-1) and
  `scripts/bench.sh` all pass.
- `blood lint .` (or each package `bleedwire`, `bleedwire.host`, `bleedwire.mcp`, `blood-syntax`)
  → 0 findings
- release build `--release --opt 3 --lto full` → one ~3.4 MB binary
- self-dogfood on `src --exclude=vendor/blood-syntax` (81 indexed files: 78 parsed sources plus
  3 package manifests, including 31 test files; the vendored parser package lives outside `src/`):
  1,444 printable symbols, 7,886 edges, 2,068 unresolved, 7,376 external, 0 ambiguous, 1 capped;
  `--dead-code` 0; `--quality-panel` 653 risky rows; `--doc-drift` 75 candidates; `--clones` 62
  groups; `--metrics` 1,444 defs / 26,489 lines / 6,922 approximate complexity; cache
  cold→warm round-trip (78 misses/stores → 78 hits) produces byte-identical stdout; `--deps`
  reports 3 package modules, 3 edges, 1,189 calls, 0 cycles; `--test-gate=parse_opts` 12 base
  / 24 all-reaching tests with 12 witness paths.

Historical measurements below predate the cache and newer verbs (re-measure before citing as
current release numbers; see `docs/RELEASE.md` for the benchmark template). They were taken on
this machine with the release binary and exact parser:

| Corpus | Files | Symbols | Edges | Unresolved | Ambiguous | Capped | Time | Peak RSS |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `blood-ttfx` | 93 | 1,588 | 6,288 | 3,744 | 228 | 122 | 0.03 s | 14 MB |
| `apps/blood-loc` | 7 | 392 | 691 | 1,387 | 0 | 0 | 0.01 s | 11 MB |
| Blood monorepo (all `.blood`) | 6,552 | 233,053 | 2,730,436 | 34,753 | 574,073 | 129,792 | 5.95 s | 1.51 GB |

History: the original M0 stress run had 15M edges / 54–58 s; tiering + cap + linear edge build
brought that to 2.31M edges / 4.55 s before the exact parser, which resolves many more references
(222k → 35k unresolved) at 6.5 s. The optimization pass (allocation-free build/dedup, single-pass
caller/grep/uses, heap top-k, faster escapes, linear line/span handling) reduced the exact-parser
monorepo run to 5.95 s / 1.51 GB and cut `blood-ttfx --metrics` 40.5 → 29.5 ms with byte-identical
output on 126 corpus/verb combinations. Since then: weighted ambiguity edges (fan-out split +
provenance) and the per-file BLAKE3 parse cache are implemented; the cache affects repeated runs
only (crawl/read and graph/resolution are not cached), and manifest/graph cache, cache pruning,
and parallel parse remain future work (see `docs/PARITY.md` Part B).

---

## 5. Roadmap

**M0 — validated.** Pure-Blood lexer/parser, name-resolution graph, PageRank + personalized
lexical rank, XML/JSON, unit tests, measured baseline.

**M1 — truth/accuracy (mostly done).** Done: vendored exact parser with M0 fallback, spans/attrs/
docs, edge provenance + fan-out weighting + `amb=`, `external` vs `unresolved` split,
`package.blood`/`workspace.blood` manifests (ownership, deps, entries), Blood-aligned 1-hop/
sibling test planner with `--all-reaching`, `--skipped`/`--doctor` disclosures, per-file
content-hash parse cache. Still open: typed resolution from exact AST, compiler K2/typed resolver
integration, generated `@derive` marks, manifest graph cache, alignment with the real Blood test
planner (`test_plan_k2`).

**M2 — graph/agent bundle verbs (done, with limits).** `--for`, `--exemplar`, `--pack-task` v2
quotas, `--path`/`--connect`/`--around`, `--uses`, `--outline`/`--tree`, `--metrics`,
`--quality-panel`, `--affected`, `--from-trace`, universal row-level `--max-tokens` and
`--offset`/`--limit`, `--max-bytes`, `--recall` (index/docs, lexical), `--lego`, `--graph-query`,
`--clones`, `--slice`, `--deps`, `--external-surface`, `--arch`, `--doc-drift`,
`--pack-signatures`, `--skeleton`, `--detail`, `--explain-rank`, `--batch` (38 verbs), 42-tool
read-only MCP. Still open: legend/dictionary compression, `wrap` recipes, BM25, batch shaping.

**M3 — change safety + history (mostly done).** `--edit-check` (call-site arity + HEAD contract),
`--edit-check-strong`, `--edit-safety`, byte-span/line edit verbs with dry-run/apply,
exact-parser validation + parse-rejected diff preview and `missing-payload` refusal,
`--safe-delete` caller gate, `--verify[=parse|check|test|all]` post-apply gates, git
`--hotspots`/`--cochange`/`--owners`/`--pr-context` (invalid-base refusal), `--situ`,
`--quality-snapshot`/`--quality-delta` (file/git baseline), `--from-trace`/`--run-trace`.
Still open: backup/rollback transaction, dirty/untracked guards, `--merge-scout`,
`--slice-flow`.

**M4 — scale and ecosystem (partially done).** Done: allocation/algorithm optimization pass,
exact parser spans, `--exclude=SUBSTR`, `.gitignore`/`.ignore` with `--no-ignore`,
`--max-file-size`, per-file BLAKE3 content-hash cache with env override, `--no-cache`,
`--cache-stats`, corrupt-entry self-heal, `--cache-prune`, `--cache-max-bytes`/
`--cache-max-entries`, 42-tool MCP with pagination/shaping, 38-verb batch. Still open:
parallel parse/read, manifest/graph cache, WASM build, HTTP MCP, held-out Blood eval harness,
multi-file edit transactions.

---

## 6. Open questions / risks

- **Compiler API churn:** Blood is pre-alpha with no back-compat before 1.0; coupling to
  `compiler/` or K2 store needs a version pin (`toolchain` in `workspace.blood`) and an adapter
  seam so M0 scanner fallback survives changes.
- **Dependency shape:** reusing `compiler/syntax` via a workspace/path dep vs vendoring a subset
  (MIT permits either, with attribution); the parser references `Rejected`/`Code`/diag types and
  `std.meta`, so a clean subset needs a small compatibility shim.
- **Ambiguity policy:** Blood's method names (`clone`, `len`, `new`, `get`) are heavily repeated.
  Multi-candidate refs are now weight-split (`1/fanout`, capped at 16) with provenance and `amb=`
  disclosure, but resolution is still name/type-hint based; typed resolution/K2 edges remain
  future work.
- **Test semantics:** `--test-gate` across CLI, MCP, `--batch`, and `history` shares Blood's
  planner rules (`blood_test_plan` / `blood_test_gate_plan`: sibling tests + 1-hop callers by
  default, transitive with `--all-reaching`, plus `untested` obligations and exit `6` partial
  verdicts) over bleedwire's AST-assisted graph, not the compiler K2 planner
  (`compiler/drive/test_plan_k2`).
- **Generated code:** `@derive` impls are synthesized; decide whether to index generated members
  (mark `generated=1`) to keep callers complete while not polluting the map.
- **Output compatibility:** strict XML-parity with ripwire's schema is not a goal; keeping
  vocabulary and honesty markers familiar is.

---

## 7. Sources

- ripwire: <https://github.com/redhat-et/ripwire> — `README.md`, `docs/ARCHITECTURE.md`,
  `docs/REFERENCE_GUIDE.md`, `docs/COMMANDS.md`, `src/model.h`, `src/graph.h`, `src/ingest.cpp`.
- Blood: <https://github.com/anomalyco/blood> — `README.md`, `skills/blood/SKILL.md`,
  `docs/guide/language.md`, `docs/guide/packages.md`, `docs/guide/testing.md`, `compiler/README.md`,
  `compiler/syntax/parse.blood`, `compiler/drive/read/graph_map.blood`,
  `compiler/drive/read/query.blood`, `pkg/mcp/README.md`, `pkg/graph/README.md`,
  `apps/blood-loc/`.
