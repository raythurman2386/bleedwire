# bleedwire command reference

Reference for **bleedwire 0.1.0** (Blood `0.0.30`). The short card printed by `bleedwire --help`
is a summary; this file documents every flag the binary accepts, its defaults, exit behavior,
and examples. See [MCP.md](MCP.md) for the stdio server and [CONFIG.md](CONFIG.md) for cache,
environment, and planned knobs.

## Invocation and flag syntax

```text
bleedwire [PATH] [FLAGS]
```

- `PATH` defaults to `.`. It is crawled recursively for `.blood` files; a single `.blood`
  file path also works. If no `.blood` files are found, bleedwire prints
  `bleedwire: no .blood files under <PATH>` to stderr and exits `1`.
- The last bare argument that does not start with `-` becomes `PATH`.
- Crawl rules: only files ending in `.blood`; results sorted by path. Hidden directories and
  `target`, `node_modules`, `dist`, `build`, `out`, `vendor`, `__pycache__` are skipped unless a
  root `workspace.blood` explicitly includes a member beneath them. When the crawl root has a
  workspace manifest with non-empty `members`, only member files are indexed (nested unlisted
  workspaces are skipped as `non-member`). Root/per-directory `.gitignore` and `.ignore` files are honored by
  default (`--no-ignore` disables both; files/dirs are skipped as `ignored`). `package.blood` /
  `workspace.blood` files are read as manifests (data, not symbols). Unreadable/invalid-UTF-8
  files are skipped as `unreadable`; files over `--max-file-size` are `too-large`.
- `--exclude=SUBSTR` is repeatable and filters files and directories during the crawl: an
  entry is excluded when its full path contains `SUBSTR` or its basename equals `SUBSTR`.
  Because matching is substring-based, indexing the repository root with
  `--exclude=vendor/blood-syntax` excludes the whole vendored parser package (including its
  two shims). Application sources live under `src/` (`src/core`, `src/host`, `src/mcp`), so
  self-dogfood `bleedwire src --exclude=vendor/blood-syntax` indexes the application workspace
  and never reaches `vendor/`.
- Value flags accept `--flag=VALUE` or `--flag VALUE`. Toggle flags are bare words only
  (`--json=true` is parsed as an unknown value flag and exits `2`). Values containing spaces
  must be quoted (e.g. `--slice='parse_opts args'`).
- Unknown value flags print `bleedwire: unknown flag --<name>` to stderr and exit `2`.
  Unknown single-dash flags and value flags with no following value also exit `2`.
  `--batch=` and `--cache=` with empty values print a specific error and exit `2`.
- Numeric knobs (`--top-k`, `--depth`, `--max-bytes`, `--max-tokens`, `--offset`, `--limit`,
  `--max-file-size`, `--cache-max-bytes`, `--cache-max-entries`, and the optional numeric
  arguments to `--clones` / `--pack-signatures`) parse as unsigned integers; a malformed
  value silently falls back to that knob's default (or `0`/renderer default where noted).
- Mode flags are mutually exclusive: the last mode-setting flag wins (a bare toggle followed
  by a value form of the same family also follows this). `--help`/`--version` return
  immediately when encountered. Between `--apply` and `--dry-run`, the last one wins.
- Precedence after indexing: `--skipped` returns its report first; then `--mcp` overrides
  `--batch` and query modes; `--batch` overrides query modes.
- `--cache-stats` writes one line to stderr after loading; it never changes stdout.

## Shared knobs

| Flag | Default | Meaning |
| --- | --- | --- |
| `--json` | off | Emit the JSON mirror instead of XML/text. `--json-output` is an alias. |
| `--top-k=N` | `200` | Row cap for `map`, `cochange`, `hotspots`; mode-specific defaults below apply while this stays at the `200` sentinel. |
| `--depth=N` | `64` | Max depth for `--impact`; for `--detail`, the level (default sentinel `64` maps to level `1`; `0` signature, `1` graph+doc, `2` body). |
| `--max-bytes=N` | `0` → `16000` | Byte budget for `--pack-task` (v2 quota bundle). |
| `--max-tokens=N` | `0` (off) | Universal row-level token budget: whole rows are omitted and `est_tokens`/`max_tokens`/`fit_bytes`/`shown`/`withheld`/`total`/`over_ceiling` disclosed; exits `3` when rows are withheld or the empty envelope exceeds the ceiling. |
| `--offset=N` | `0` | Zero-based row offset for page/limit pagination across every query verb (XML/JSON rows; plain-text lines). |
| `--limit=N` | `0` (all) | Maximum rows per page after `--offset`; `0` means no limit. |
| `--max-file-size=N` | `0` (unlimited) | Skip non-manifest `.blood` files larger than `N` bytes with `--skipped` reason `too-large`. |
| `--max-memory=BYTES\|MB` | `0` (off) | Bound total source bytes, estimated index bytes, and (on Linux) VmRSS; emits `memory-limit-exceeded` and exits `5`. Accepts `B`/`K`/`KB`/`KiB`/`M`/`MB`/`MiB`/`G`/`GB`/`GiB` or raw bytes; invalid values exit `2`. |
| `--no-ignore` | off | Disable `.gitignore` and `.ignore` handling in the crawl. |
| `--no-config` | off | Skip loading `.bleedwirerc` defaults from the crawl root. |
| `--help-task=QUERY` | — | Early zero-index deterministic verb router (`bleedwire.help-task/v1`) recommending an exact `bleedwire` command for a task description. |
| `--wrap[=AGENT]` | `list` | Early zero-index integration recipe emitter (`bleedwire.wrap/v1`) for `claude`, `codex`, `opencode`, `cursor`, `generic`, or `list`. Exit `1` on unknown agent. |
| `--cache-prune` | off | Early standalone action: remove only `<cache_root>/v1` and report `bleedwire.cache-prune/v1` (JSON/XML); honors `--cache`/`--no-cache`/env root precedence. |
| `--cache-max-bytes=N` | `0` (off) | After cache load/store, evict oldest-mtime entries (path tie-break) until total cache size is at most `N` bytes; reported as `evicted=` in `--cache-stats`. |
| `--cache-max-entries=N` | `0` (off) | Same eviction policy capped to at most `N` cache files under `<cache_root>/v1`. |
| `--exclude=SUBSTR` | none | Repeatable path/dir substring or exact-basename exclusion. |
| `--all-reaching` | off | `--test-gate` only: use transitive reverse-call reachability instead of 1-hop direct callers (sibling tests are included in both modes). |
| `--docs-dir=DIR` | none | `--recall` only: score `.md`/`.txt`/`.markdown` files under `DIR` instead of the indexed source corpus. |
| `--cache=DIR` | env-resolved default | Use `DIR` as the parse-cache root (enabled even if `BLEEDWIRE_NO_CACHE` is set). |
| `--no-cache` | off | Disable cache reads/writes (overrides `--cache` and environment defaults). |
| `--cache-stats` | off | Print one cache counter line to stderr after loading. |
| `--help`, `-h` | — | Print usage and exit `0`. |
| `--version` | — | Print `bleedwire 0.1.0` and exit `0`. |

## Exit codes

| Code | Meaning |
| --- | --- |
| `0` | Answer produced (including valid zero-row reports such as `map`, `dead-code`, `doc-drift` with rows, `metrics`, `--test-gate` with no tests, `--pack-task` even when `over_ceiling='1'`). |
| `1` | No matching definition for target/neighbor/specific verbs; input/load error (no `.blood` files, unreadable batch file); git unavailable / `diff-failed` / `invalid-base` (`--pr-context` with empty or leading-`-` base); bad/missing quality baseline; snapshot write failure; `--arch` rule file read failure; edit refusal (`ambiguous-target`, `has-callers`, `missing-payload`, `edit-plan-failed`, `parse-rejected`, `write-failed`); `--graph-query` not found / error; `--affected`/`--from-trace`/`--recall`/`--slice`/`--lego`/`--detail` with nothing found. |
| `2` | Unknown flag, bad `--batch`/`--cache`/`--max-memory` usage, `--quality-delta` reporting metric debt, or `--arch` violations (`gate='1'`). |
| `3` | `--max-tokens` shaped output withheld at least one row (`withheld > 0`) or could not fit its empty envelope (`over_ceiling='1'`) for any verb. |
| `4` | `--test-gate` found one or more tests to run. |
| `5` | `--max-memory` guard stopped the run (`memory-limit-exceeded`). |
| `6` | `--test-gate` partial verdict: zero tests selected, but `untested > 0`, ambiguous multi-def target/graph, or changed `.blood` file with no indexed definitions. |

Batch mode has its own precedence: `1` if any line errored (unknown verb, missing definition,
`graph-query`/`slice`/`recall`/`lego` not found, or an `arch` gate hit), else `4` if any
`test-gate` line found tests, else `0`. In batch, `arch` gate is error exit `1`, not `2`.

## Output formats, JSON mirror, and validity

- **XML** is the default for most modes: single-quoted, XML-escaped attributes (`&`, `<`, `>`,
  `'`) and deterministic ordering. `map` emits a leading `<!-- ... -->` legend comment followed
  by one `<r schema='bleedwire.map/v1'>` root, so it parses as one XML document. `--expand` is
  plain `//` comment/text by default (JSON mode wraps matches). Most answers carry
  `counts_floor='1'`; a zero count is a call-graph floor ("none found"), not proof of absence.
- **JSON** (`--json`) is an allow-list mirror as one JSON document per invocation with explicit
  `schema` fields where present: `bleedwire.map/v1`, `bleedwire.signatures/v1`,
  `bleedwire.skeleton/v1`, `bleedwire.pack-task/v2`, `bleedwire.deps/v1`,
  `bleedwire.external-surface/v1`, `bleedwire.doctor/v1`, `bleedwire.skipped/v1`,
  `bleedwire.graph-query/v1`, `bleedwire.clones/v1`, `bleedwire.slice/v1`,
  `bleedwire.arch/v1`, `bleedwire.recall/v1`, `bleedwire.doc-drift/v1`,
  `bleedwire.hotspots/v1`, `bleedwire.cochange/v1`, `bleedwire.owners/v1`,
  `bleedwire.pr-context/v1`, `bleedwire.quality/v1`, `bleedwire.quality-delta/v1`,
  `bleedwire.situ/v1`, `bleedwire.cache-prune/v1`, and others
  whose JSON uses direct keys. `--expand` wraps matches as `{"matches":[...]}`. Edit verbs emit
  one JSON object (one target required); `--edit-check`, `--edit-check-strong`, and
  `--edit-safety` emit one JSON object per matched definition in sequence (consume line by
  line, not as an array). Keys mirror XML attribute meanings but abbreviations differ
  (`p`/`n`/`t`).
- **Validity caveats:** JSON escapes all C0 controls as `\u00XX`; XML replaces XML-1.0-illegal
  C0 controls with deterministic `?`, so indexed source text yields valid JSON/XML and MCP
  frames. Edit-result XML embeds the full `new_text` in an attribute (XML parsers normalize
  newlines there) — use `--json` for exact proposed text.
- **No raw truncation:** `--max-tokens` on any query verb drops whole rows and always produces a
  complete XML/JSON document with budget fields in the header (or plain-text `// bleedwire
  shaped ...` disclosure); `--offset`/`--limit` page the same rows. `--batch` ignores shaping;
  `--pack-task` keeps its own `--max-bytes` budget (truncating section rows or emitting a
  marker-only `over_ceiling='1'` document).
- **Batch output:** XML mode concatenates blocks (not a single XML document); JSON mode is one
  `{"results":[...]}` document.

## Map header, rows, and cache

Unshaped `map` (XML/JSON) header: `files`, `symbols`, `edges`, `unresolved`, `external`,
`ambiguous`, `capped`. Rows may carry `entry='1'` (name matches a manifest `entry`, or
`namespace.name`) and `amb='K'` (number of ambiguous multi-candidate refs that emitted an edge
to this definition); JSON uses `entry: true` and `amb`.

With `--max-tokens=N`, `--offset=N`, or `--limit=N`, the rendered document keeps its normal
schema/header/rows and adds `est_tokens`, `max_tokens`, `fit_bytes = floor(N*23/10)`, `shown`,
`withheld`, `total`, `over_ceiling`, `offset`, and `limit` (XML root attributes or JSON keys).
The same mechanism applies to every verb's primary row array / top-level XML elements,
including `callers`, `grep`, `quality-panel`, `metrics`, `deps`, `edit-check`, history, and
report verbs. `total` is the full row count before paging or shaping; `shown` is the emitted
row count; `withheld = total - shown`. Budget checks use both bytes and `estimate_tokens`

Cache is on by default when a root is resolvable: `BLEEDWIRE_CACHE_DIR` (non-empty) → else
`$XDG_CACHE_HOME/bleedwire` → else `$HOME/.cache/bleedwire`; disabled if none exist or
`BLEEDWIRE_NO_CACHE` is non-empty and not `"0"`. `--cache=DIR` overrides the default (and
`BLEEDWIRE_NO_CACHE`); `--no-cache` disables regardless. Two tiers are stored under `<root>/v1/`:
(1) a corpus manifest/graph cache (`<root>/v1/graph/<first2hex>/<64hex>.gcache`, format `v1`,
keyed by sorted `(path, blake3(text))` of all manifests and sources plus parser mode
`exact-first+m0-fallback/v4`, with bit-exact `f64` serialization); and (2) a per-file parse cache
(`<root>/v1/parse/<first2hex>/<64hex>.cache`, format `v1`, keyed by format version, parser mode
`exact-first+m0-fallback/v4`, path, and source content). Cache misses are parsed in parallel via
`std.tasks.par_map` (`PoolTasks`) while preserving deterministic output. Hits, misses, stores,
corrupt/unreadable entries (`load_errors`, which self-heal), and cap evictions (`evicted`) are
shown by `--cache-stats`:
`bleedwire: cache enabled=1 hits=78 misses=0 stores=0 load_errors=0 evicted=0` (stderr).
`--cache-prune` removes only `<root>/v1`; `--cache-max-bytes`/`--cache-max-entries` trim old
entries under `<root>/v1` in mtime order (path tie-break). Cached and uncached outputs are
byte-identical.

```sh
./target/bleedwire src --exclude=vendor/blood-syntax --cache=/tmp/bw-cache --cache-stats --top-k=5
./target/bleedwire src --exclude=vendor/blood-syntax --no-cache --top-k=5
BLEEDWIRE_CACHE_DIR=/tmp/bw-cache BLEEDWIRE_NO_CACHE=1 ./target/bleedwire src --cache-stats
```

## Orient / map

| Flag | Argument | Behavior / defaults |
| --- | --- | --- |
| *(default)* | `[PATH]` | Ranked symbol map by weighted PageRank, up to 200 rows (`--top-k=N`); shaped when `--max-tokens>0`. |
| `--for=TASK` | task words | Pure lexical Okapi BM25F (`k1=1.5`, `b=0.75`, 5 weighted fields: name×4, doc×2.5, sig×1.5, path×1, body×1; not fused with PageRank) with camelCase/snake_case subtoken splitting, `name-exact` vs `subtoken+body` router (`route=`), mention anchoring, and test-file demotion. Default 25 rows; shaped when `--max-tokens>0`. |
| `--exemplar=TASK` | task words | Non-test definitions ranked for the task with signatures, callees, caller counts; default 10 rows (`--top-k=0` also means 10). Exit `1` if no rows. |
| `--pack-task=TASK` | task words | Quota-governed v2 bundle (`schema='bleedwire.pack-task/v2'`), `--max-bytes=N` default 16000 (`0` = default). Section quotas: signatures 45%, callers 20%, tests 8%, bodies 25%, envelope reserve 2%; excess drops bodies → tests → callers → sigs. If even the header exceeds the budget, emits a marker-only doc with `over_ceiling='1'` (still exit `0`). |
| `--outline` | — | All printable definitions grouped by file path then line. |
| `--tree` | — | Per-directory file/definition/edge summary. |
| `--skeleton` | — | All printable definitions grouped by file, signature-only (`bleedwire.skeleton/v1`). |
| `--pack-signatures[=N]` | optional top-k | Body-elided ranked signatures (`bleedwire.signatures/v1`); default 50 (`0` = default). |
| `--detail=NAME` | symbol | Detail view for first match: `--depth=0` signature only; default/`--depth=1` adds doc, callers, callees, reaching tests; `--depth=2` (or higher) adds body text. Exit `1` when not found. |
| `--explain-rank[=TASK]` | optional task | Why-ranked breakdown for top-k by `rank_for(task)`: terms, `base`, `lex`, `seed`, matched hits/fields/weights, PPR method. Default top-k 10; bare form uses an empty task (global rank explanation). |
| `--around=NAME` | symbol | Callers with sites, callees, reaching tests, namespace neighbor count for first match. Exit `1` if absent. |
| `--uses=NAME` | symbol | Call sites plus whole-word textual mentions. Exit `1` if absent. |
| `--path='SRC->DST'` | two names | Shortest directed call path; accepts `SRC->DST`, `SRC DST`, or `SRC,DST`. Exit `1` when not found/truncated. |
| `--connect='A,B,C'` | comma names | Connecting subgraph over the undirected call graph; `reason` is `ok`, `need_two_terminals`, `missing`, `disconnected`, or `truncated`; exit `1` unless found. |
| `--recall=QUERY` | query terms | Lexical recall (no embeddings). Default corpus: indexed `.blood` source lines plus definitions (name/doc/signature). With `--docs-dir=DIR`: scans `.md`/`.txt`/`.markdown` files under `DIR` instead. Terms lowercase, length ≥2, no stopword removal; default 10 rows (`--top-k`); exit `1` when no rows/terms. |
| `--lego=NAME` | trait/service name | Implementation checklist for a trait (`impl <Trait> for <Type>`) or service (layers naming the service): operations, `done`/`missing`, implementors with members. Default 10 implementors (`--top-k`); heuristic owner+final-name matching; exit `1` when not found/not a trait or service. |

```sh
bleedwire [PATH] --top-k=25
bleedwire [PATH] --for='parse options' --max-tokens=400
bleedwire [PATH] --pack-task='safe delete' --max-bytes=8000
bleedwire [PATH] --detail=parse_opts --depth=2
bleedwire [PATH] --explain-rank='cache root' --top-k=5
bleedwire [PATH] --recall='cache root' --docs-dir=docs
bleedwire [PATH] --lego=Eq
```

## Navigate

| Flag | Argument | Behavior |
| --- | --- | --- |
| `--defs=NAME` | symbol | Declarations matching `NAME` (name, final segment, or namespace-qualified); exit `1` if none. |
| `--callers=NAME` | symbol | Direct callers with call-site lines; exit `1` if no definition matches. |
| `--callees=NAME` | symbol | Resolved callees; exit `1` if no definition matches. |
| `--impact=NAME` | symbol | Transitive callers, depth-ordered; `--depth=N` (default 64); exit `1` if no definition matches. |
| `--grep=TEXT` | literal text | Case-insensitive literal search with enclosing definition per hit; exit `0` even with zero hits. |
| `--expand=NAME` | symbol | Definition source plus callee signatures as `//` text; with `--json`, `{"matches":[...]}`. |
| `--from-trace=FILE` | file or inline trace | Maps `path:line` stack frames to definitions. If the argument names a readable non-empty file, its contents are used as the trace; otherwise the argument itself is scanned as inline trace text. Exit `1` when no frame resolves. |
| `--affected=PATH` | path suffix / manifest | Definitions in files whose path ends with `PATH`, or in the package/workspace selected by `package.blood`/`workspace.blood` or a declared package directory, plus their reaching tests (transitive reverse call graph); exit `1` if none. |
| `--run-trace=CMD` | command | Execute `CMD` (whitespace/quote-split argv, no shell) and map stdout+stderr `path:line` frames through the `--from-trace` renderer; spawn/malformed command failures emit `error='run-failed'` exit `1`. |
| `--graph-query=EXPR` | query expression | Tiny call-graph query language (below). Exit `0` when found, `1` on no match/error. |

### `--graph-query` forms

Forms (case-insensitive head; whitespace around args stripped; optional extra parentheses around an
argument are unwrapped): `callers(NAME)` (with sites), `callees(NAME)`, `impact(NAME)` or
`impact(NAME,DEPTH)`, `path(A,B)` (directed shortest path with `step`/`via_line`), `dead()`,
`defs(SUBSTRING)` (case-insensitive substring of name/final name/namespace). Errors emit a
`<graph-query ... found='0' error='...'>` (or JSON) and exit `1`: `unparseable`,
`unknown-form`, `missing-arg`, `bad-arity`, `bad-arg`, `bad-depth`, `no-definition`, `no-match`,
`no-path`. `dead()` is `found='1'` even when the list is empty.

```sh
bleedwire [PATH] --defs=json_escape
bleedwire [PATH] --callers=parse_opts
bleedwire [PATH] --uses=xml_escape
bleedwire [PATH] --impact=load_index --depth=2
bleedwire [PATH] --from-trace='src/host/dispatch.blood:422'
bleedwire [PATH] --graph-query='impact(parse_opts,1)'
```

## Tests, quality, and analysis

| Flag | Argument | Behavior |
| --- | --- | --- |
| `--test-gate=NAME` | symbol or changed set | Blood-aligned planner over the index graph (`blood_test_gate_plan`): a test-like target (`test` or `prop`) selects itself; default selects test-like definitions with a direct (1-hop) call edge to a target plus every test/prop in sibling `<stem>_tests.blood`/`<stem>_test.blood`/`<stem>_spec.blood` and directory-local `tests.blood` files of non-test target files; `--all-reaching` selects test-like definitions that transitively reach any target (annotating extra rows with shortest witness `hops`/`path`) and still adds sibling tests. Also computes the `untested` impacted-symbol obligation (capped at 25 rows, ranked by fan-in/cc/depth, disclosing `impacted`, `untested`, `untested_capped`, `partial`, `partial_reason`). Bare `--test-gate` (or `--test-gate=@changed`) targets working-tree changed/untracked `.blood` files. Exit `4` when tests found, `6` on partial verdict (`count==0` with `untested>0`, ambiguous target/graph, or changed file with no defs), `0` when clean/covered, `1` when missing or git error. |
| `--dead-code` | — | Unreferenced private top-level `fn` definitions (excludes `pub`, `main`, container members, non-fn kinds). |
| `--metrics` | — | Per-definition line count, approximate complexity, params, fan-in/out, plus kind totals and grand totals. |
| `--quality-panel` | — | Risky definitions ranked by agreement across 6 orthogonal evidence families (`structural`, `lexical`, `coupling`, `testability`, `contract`, `duplication`). Configurable with `--quality-preset=strict\|default\|lenient` and `--quality-cut=N`. |
| `--deps` | — | Module/package dependency graph (`bleedwire.deps/v1`). Module key = nearest declared `Package` manifest (`pkg:<name>`/`pkgdir:<dir>`), else namespace when non-empty, else source directory (`module_key='package-else-ns-else-dir'`). Edges are resolved call edges between modules (`calls` weighted call sites, `unique` def pairs); cycles are Tarjan SCCs of ≥2 modules. Exit `0`. |
| `--external-surface` | — | Names referenced by call/dot refs with no in-tree definition, with occurrence counts (`bleedwire.external-surface/v1`). Heuristic floor: excludes type refs, implicit calls, and prelude operations; includes unresolved method names like `len`/`push`. Exit `0`. |
| `--clones[=N]` | optional min lines | Function-body clone groups (`bleedwire.clones/v1`): lexer tokens of `fn` bodies, comments/whitespace stripped, non-keyword identifiers renamed `v1..vN`, numbers `N`, literals `S`; groups of ≥2 sharing a skeleton; default min body lines 4 (`0` = default); `exact='1'` when normalized tokens also match exactly. Exit `0`. |
| `--slice='FUNC VAR'` | function and variable | Lexical slice of lines mentioning `VAR` inside `FUNC` body (`FUNC:VAR` or `FUNC VAR`); classifies each line `def`/`return`/`control`/`call`/`use`, records nearest control keyword and direct callee; max 120 rows (`truncated`). Exit `1` on unparseable spec or missing function; found function with zero matching lines exits `0`. |
| `--arch=FILE` | rule file | Layering rules over resolved call edges. Lines: `deny <from-glob> -> <to-glob>` or `allow <from-glob> -> <to-glob>` (`#`/`//` comments; `*` matches any bytes; literal patterns also match children at `/` or `.` boundaries). Only `deny` produces violations; same-file edges skipped; up to 8 samples per rule; malformed lines become warnings. `gate='1'` and exit `2` when any violation; file read failure emits `arch-read-failed`/`read-failed` and exits `1`. |
| `--doc-drift[=FILTER]` | optional filter | Heuristic scan of `///` doc comments (backticked identifier/path tokens and bare `name(` mentions) against indexed definition names; missing symbols reported as `bleedwire.doc-drift/v1`, with a plausibility filter (ignores prose words lacking `_`/`.`/digit/camelCase and file-extension tokens). `FILTER` restricts rows to path/in-name/token substrings; header reports filtered `drift` and `total_drift`. Exit `0` even with drift. |
| `--doctor` | — | Ten health checks (`bleedwire.doctor/v1`): `files_indexed`, `symbols_indexed`, `edges`, `unresolved`, `ambiguous`, `capped`, `dead_defs`, `zero_def_files`, `empty_files`, `git_available` (runs git). Statuses `ok`/`info`/`warn`; exit `0` regardless. Does not check toolchain/cache/parser vendor. |
| `--skipped` | — | Discloses crawl skips grouped by reason (`bleedwire.skipped/v1`): `excluded` (`--exclude`), `hidden` (dot-directories), `build` (`target`/`build`/`dist`/`out`), `vendor` (`node_modules`/`vendor`), `cache` (`__pycache__`), `ignored` (`.gitignore`), `non-member` (workspace member filter), `too-large` (`--max-file-size`), `unreadable` (source read/UTF-8 failure). Handled before `--mcp`/`--batch`; exit `0`. |

```sh
bleedwire [PATH] --test-gate=parse_opts --all-reaching
bleedwire [PATH] --deps
bleedwire [PATH] --external-surface
bleedwire [PATH] --clones=6
bleedwire [PATH] --slice='parse_opts args'
bleedwire [PATH] --arch=layer-rules.txt
bleedwire [PATH] --doc-drift=src/host
bleedwire [PATH] --doctor
bleedwire [PATH] --skipped
```

## History and change safety (git)

History verbs shell out to `git` via `std.sys.Process.run_status` (argv array, no shell). They
expect `PATH` to be the repository root (or a directory inside it) and read at most 500 commits
for churn/hotspots and 300 for co-change. Missing git or failed git commands render
`error='git-unavailable'` / `error='diff-failed'` answers and exit `1`.
`--cochange=PATH` and `--owners=PATH` accept indexed path spellings (and legacy repo-relative
paths); subdirectory/absolute roots are converted to `:(top,literal)` git pathspecs.

| Flag | Argument | Behavior |
| --- | --- | --- |
| `--hotspots[=N]` | optional limit | Files ranked by churn/commits with defs/edges/max-cc. Default `20` (or `--top-k=N` when set; `0` = default). |
| `--cochange=PATH` | indexed or repo-relative path | Files that changed in the same commits as `PATH`; limit `--top-k=N` (default `20`). Empty path reports `found='0'` (exit `1`). |
| `--owners=PATH` | indexed or repo-relative path | Top authors of `PATH` by commit count (top 10 shown). Exit `1` on git error/empty path. |
| `--pr-context=BASE` | git rev/ref | Diff `BASE...HEAD` (fallback `BASE`) against the index: changed files, changed defs, outside callers, reaching tests, risk flags (`churn>=100 \| commits>=10 \| callers>=5`). Empty or leading-`-` `BASE` is refused with `error='invalid-base'` (exit `1`) before invoking git. |
| `--quality-snapshot=FILE` | output file | Write the deterministic quality snapshot JSON (`schema: bleedwire.quality/v1`, version 1) to `FILE` and print a confirmation. Writes without `--apply`; failure exits `1`. |
| `--quality-delta[=FILE\|REV]` | snapshot or git rev | With an existing snapshot file, compare against it. Bare or `=REV`/`A..B` (using right side `B`) builds a baseline snapshot from git via `git ls-tree`/`git show`; `HEAD` is the bare default. Reports rows whose lines/cc/fan-in/fan-out grew, test coverage regressed, or Blood-native `needs`/`fails` contracts, dead-code, or clones regressed; new defs are `new_count`, not debt. Supports `.bleedwire_quality_acks` ledger and `--quality-ack[=REASON]`. Exit `2` on unacked debt, `1` on `git-unavailable`/`diff-failed`/bad baseline. |
| `--situ[=FILE]` | optional path filter | Working-tree briefing (`bleedwire.situ/v1`): changed files, changed defs, outside callers, reaching tests, and churn/commit/caller risk summary; git errors render deterministic error answers exit `1`. |

### Edit inspection and edit verbs

Edit inspection (`--edit-check`, `--edit-check-strong`, `--edit-safety`) is read-only. Edit
verbs (`--replace-symbol-body`, `--insert-before-symbol`, `--insert-after-symbol`,
`--safe-delete`) plan exactly one target (multiple matches → `error='ambiguous-target'`
`matches=`, exit `1`), validate the result, and write only with `--apply`.

- **Byte-span planning:** when the target has a valid exact byte span (`span_lo`/`span_hi`),
  replace/insert/delete splice bytes at the covered source lines, preserving bytes outside the
  span and the file's CRLF/LF convention. Targets without a usable exact span use the line-range
  planner. Insert-before/after anchor at the target's first/last line; replace/delete cover
  `[line..end_line]`.
- **Validation:** before any write, the planner builds a unified-style diff preview (headers,
  range, `-`/`+` lines, capped at 80 changed lines with an omission line) and parses the entire
  resulting file with the exact parser (`parse_source_exact`). If parsing rejects the result,
  the verb emits `<edit error='parse-rejected' detail='parse-rejected' diff='...'/>` (or JSON
  `{"error":"parse-rejected","detail":...,"diff":...}`) and exits `1`; nothing is written, even
  with `--apply`. Pre-write validation is syntax-only; `--verify=check|test|all` adds optional
  post-write `blood check`/`blood test` gates.
- **Dry-run output:** a valid plan prints the edit result (`path`, `start_line`, `end_line`,
  `old_lines`, `new_lines`, `new_text`); the diff preview is only included on `parse-rejected`
  errors. `--apply` refuses symlink targets (`symlink-target`), refuses dirty/untracked git
  targets unless `--force`, re-reads the file (`stale-file` if missing/changed since indexing),
  rewrites the whole file atomically via `std.sys.Fs.write_atomic`, and rolls back to the original
  file bytes if `--verify` fails (`write-verify-failed`).
- **Payload:** replace/insert verbs require `--edit-payload=FILE` or `-` (stdin). A missing or
  unreadable `FILE` returns `error='missing-payload'` (exit `1`); an existing empty file is a
  valid empty payload. `--safe-delete` takes no payload and refuses with
  `error='has-callers'` (exit `1`) when direct callers exist unless `--force`.

| Flag | Argument | Behavior |
| --- | --- | --- |
| `--edit-check=NAME` | symbol | Pre-edit report for every match: full exact signature, params (`params_known`), missing signature flag, callers with sites and call-site arity facts (`arity_checked`, `checked`, `incompatible`, `unread` per caller and total), test-file flag. In a git checkout also compares the contract against `HEAD` (`head_status` = `unchanged`, `contract-change`, or `new-symbol`; `base_params`, `base_params_known`, `base_vis`, `base_rev='HEAD'`). |
| `--edit-check-strong=NAME` | symbol | Stronger facts per match: full signature, param count, textual `needs`/`fails` clauses (`has_needs`/`has_fails`), `requires`/`ensures` flags, visibility, `test_sibling`, direct-caller breakdown (`test_callers`, `other_file_callers`, per-caller sites), warning flags `pub_changed`, `no_callers`, `callers_outside_package`; package heuristic = directory. CLI output also carries the same `HEAD` contract fields when git is available. |
| `--edit-safety=NAME` | symbol | Safety summary per match: direct `has_callers`, `is_pub`, `tested_by` (transitive reaching-test count), `dead_candidate`. |
| `--replace-symbol-body=NAME` | symbol | Replace target's span/lines with payload lines. Requires `--edit-payload`. |
| `--insert-before-symbol=NAME` | symbol | Insert payload lines before target's first line. Requires `--edit-payload`. |
| `--insert-after-symbol=NAME` | symbol | Insert payload lines after target's last line. Requires `--edit-payload`. |
| `--safe-delete=NAME` | symbol | Remove target's full span/lines; direct-caller gate unless `--force`. No payload. |
| `--edit-payload=FILE\|-` | file path or `-` | Payload text; `-` reads all of stdin. Missing/unreadable file → `missing-payload`. |
| `--apply` | — | Write the validated plan. Only meaningful with an edit verb. |
| `--verify[=parse\|check\|test\|all]` | `parse` when bare | With `--apply`, re-read the written file and check exact content; `parse` also requires exact-parser acceptance, `check` runs `blood check <path>`, `test` runs `blood test <path>`, `all` runs parse + both compiler gates (cwd = root). Failure rolls back the original file content and emits `write-verify-failed`. |
| `--dry-run` | — | Clear `--apply` (last of `--apply`/`--dry-run` wins). |
| `--force` | — | Skip the direct-caller refusal gate for `--safe-delete`. |

```sh
bleedwire [PATH] --edit-check=parse_opts
bleedwire [PATH] --edit-check-strong=parse_opts
bleedwire [PATH] --edit-safety=parse_opts
bleedwire [PATH] --replace-symbol-body=parse_opts --edit-payload=new.txt          # dry run
bleedwire [PATH] --replace-symbol-body=parse_opts --edit-payload=new.txt --apply  # write if valid
cat snippet.blood | bleedwire [PATH] --insert-after-symbol=main --edit-payload=- --apply
bleedwire [PATH] --safe-delete=old_helper --force --apply
```

## Agent, batch, and output controls

| Flag | Argument | Behavior |
| --- | --- | --- |
| `--mcp` | — | Build the index once, then serve read-only MCP over stdio (newline-delimited JSON-RPC 2.0, 4 MiB inbound line cap, 42 tools). Overrides batch and query modes (but not `--skipped`). See [MCP.md](MCP.md). |
| `--batch=FILE` | query file | Run one query per line against one index. Empty value exits `2`. `--json` wraps all answers in `{"results":[...]}`; XML mode concatenates blocks. Exit precedence `1` > `4` > `0`. |
| `--max-tokens=N` | token budget | Universal row budget: byte ceiling `floor(N*23/10)`, rows dropped whole, complete XML/JSON metadata (`est_tokens`/`fit_bytes`/`shown`/`withheld`/`total`/`over_ceiling`/`offset`/`limit`); exit `3` when `withheld>0` or `over_ceiling=1`. `--pack-task` keeps `--max-bytes`; `--batch` ignores it; MCP tools accept `max_tokens` per call. |
| `--offset=N`, `--limit=N` | pagination | Apply to every single-shot query verb (same row extraction as `--max-tokens`); output metadata adds `offset`/`limit`/`shown`/`withheld`/`total`. |
| `--cache-max-bytes=N`, `--cache-max-entries=N` | unlimited | Evict oldest-mtime cache entries under `<cache_root>/v1` after load; `evicted=` in `--cache-stats`. |
| `--max-bytes=N` | byte budget | `--pack-task` v2 budget, default `16000` (`0` = default). |
| `--json` | — | JSON mirror for single-shot modes (alias `--json-output`). In `--batch`, switches the whole output to one JSON document. Ignored by `--mcp`. |
| `--exclude=SUBSTR` | substring/name | Repeatable crawl exclusion. |

### Batch file syntax and verbs

- Blank lines and lines starting with `//` or `#` are skipped.
- Every other line is `<verb> [arg...]`; the argument is the trimmed rest of the line (one
  matching pair of surrounding double quotes is stripped; no escape processing).
- Verbs (38): `map`, `defs`, `callers`, `callees`, `impact`, `for`, `grep`, `dead-code`,
  `test-gate`, `expand`, `outline`, `tree`, `path`, `connect`, `around`, `uses`, `exemplar`,
  `pack-task`, `metrics`, `quality-panel`, `affected`, `from-trace`, `deps`,
  `external-surface`, `graph-query`, `clones`, `pack-signatures`, `skeleton`, `slice`, `arch`,
  `pack-task-budget`, `recall`, `lego`, `doc-drift`, `detail`, `explain-rank`,
  `edit-check-strong`, `edit-safety`.
- Fixed batch defaults: `map` top-k 200; `for` top-k 25; `exemplar` top-k 10; `impact` depth
  64; `clones` min-lines 0→4; `pack-signatures` top-k 0→50; `pack-task` uses the classic
  renderer (default 12000); `pack-task-budget` uses the v2 quota bundle (default 16000);
  `recall` top-k 0→10; `lego` top-k 0→10; `explain-rank` top-k 10; `detail` level 1;
  `edit-check-strong`/`edit-safety` target the first match. `arch` takes inline rule text (no
  file access); `from-trace` takes inline trace text; `doc-drift` takes an optional filter;
  `slice`/`graph-query` take their spec/expression.
- Batch `test-gate` now uses the same Blood-aligned planner (`blood_test_gate_plan`, including
  sibling tests and `untested` obligation) as the CLI and MCP. `graph-query`, `slice`, `recall`,
  and `lego` set the error flag (exit `1`) when their found marker is zero.
- `arch` violation (`gate='1'` / `"gate":1`) sets batch error exit `1` (CLI uses `2`).
  Report verbs that exit 0 on empty (`doc-drift`, `deps`, `external-surface`, `clones`,
  `pack-signatures`, `skeleton`, `explain-rank`, `pack-task-budget`) keep `error=false`.
- Missing definitions on name verbs emit the zero block / `{"error":"no-definition-matches",...}`;
  unknown verbs emit `<!-- error='unknown-verb' -->` / `{"error":"unknown-verb",...}` (exit `1`).
- Batch ignores `--max-tokens`, cache flags (cache still applies to the shared load via CLI
  flags/env), and query-mode flags; `--json` switches output format.

```sh
printf 'map\ndefs parse_opts\ntest-gate parse_opts\n' > queries.txt
bleedwire [PATH] --batch=queries.txt
bleedwire [PATH] --batch=queries.txt --json
printf 'deps\nclones 6\npack-signatures 5\ngraph-query callers(parse_opts)\n' > extra.txt
bleedwire [PATH] --batch=extra.txt --json
```

### MCP tools (42, read-only)

`bleedwire_map`, `bleedwire_defs`, `bleedwire_callers`, `bleedwire_callees`,
`bleedwire_impact`, `bleedwire_for`, `bleedwire_grep`, `bleedwire_dead_code`,
`bleedwire_test_gate`, `bleedwire_expand`, `bleedwire_outline`, `bleedwire_tree`,
`bleedwire_path`, `bleedwire_connect`, `bleedwire_around`, `bleedwire_uses`,
`bleedwire_exemplar`, `bleedwire_pack_task`, `bleedwire_metrics`,
`bleedwire_quality_panel`, `bleedwire_affected`, `bleedwire_from_trace`,
`bleedwire_deps`, `bleedwire_external_surface`, `bleedwire_graph_query`,
`bleedwire_clones`, `bleedwire_pack_signatures`, `bleedwire_skeleton`, `bleedwire_slice`,
`bleedwire_arch`, `bleedwire_pack_task_budget`, `bleedwire_recall`, `bleedwire_lego`,
`bleedwire_doc_drift`, `bleedwire_detail`, `bleedwire_explain_rank`,
`bleedwire_edit_check_strong`, `bleedwire_edit_safety`, `bleedwire_quality_snapshot`,
`bleedwire_quality_delta`, `bleedwire_skipped`, `bleedwire_doctor`.

MCP exposes read-only query/analysis tools only: no git history, actual edit verbs, batch,
cache/ignore/size controls, `--situ`, or `--run-trace`; pure `bleedwire_quality_snapshot`,
`bleedwire_quality_delta`, and startup-context `bleedwire_skipped` / `bleedwire_doctor` are
exposed. Every tool accepts optional `offset`, `limit`, and `max_tokens` arguments for
universal shaping/pagination, and `tools/list` accepts cursor/limit pagination. `bleedwire_pack_task`
is the classic renderer (default 12000); `bleedwire_pack_task_budget` is the v2 quota bundle
(default 16000). `bleedwire_graph_query` requires `expr`, `bleedwire_arch` takes inline
`rules`, `bleedwire_slice` takes `spec`, `bleedwire_test_gate` accepts optional
`all_reaching`, and `bleedwire_explain_rank` defaults `top_k` to 10. See [MCP.md](MCP.md).

## Quick flag index

`--help`, `-h`, `--version`, `--json`, `--json-output`, `--top-k`, `--depth`, `--max-bytes`,
`--max-tokens`, `--all-reaching`, `--exclude`, `--docs-dir`, `--cache`, `--no-cache`,
`--cache-stats`, `--for`, `--exemplar`, `--pack-task`, `--outline`, `--tree`, `--skeleton`,
`--pack-signatures`, `--detail`, `--explain-rank`, `--around`, `--uses`, `--path`, `--connect`,
`--recall`, `--lego`, `--defs`, `--callers`, `--callees`, `--impact`, `--grep`, `--expand`,
`--from-trace`, `--affected`, `--graph-query`, `--test-gate`, `--dead-code`, `--metrics`,
`--quality-panel`, `--deps`, `--external-surface`, `--clones`, `--slice`, `--arch`,
`--doc-drift`, `--doctor`, `--skipped`, `--hotspots`, `--cochange`, `--owners`, `--pr-context`,
`--quality-snapshot`, `--quality-delta`, `--situ`, `--edit-check`, `--edit-check-strong`,
`--edit-safety`, `--replace-symbol-body`, `--insert-before-symbol`, `--insert-after-symbol`,
`--safe-delete`, `--edit-payload`, `--apply`, `--dry-run`, `--verify`, `--force`, `--mcp`, `--batch`,
`--max-file-size`, `--max-memory`, `--no-ignore`, `--no-config`, `--cache-prune`,
`--cache-max-bytes`, `--cache-max-entries`, `--offset`, `--limit`, `--run-trace`,
`--quality-preset`, `--quality-cut`, `--quality-ack`, `--help-task`, `--wrap`.
