# Ripwire parity semantics + bleedwire performance (research-b)

> **Status note (current snapshot):** this is a research document from the M0/M1 wave. Since
> then bleedwire added `external` vs `unresolved`, manifest awareness, weighted edges/provenance,
> the per-file BLAKE3 parse cache (`--cache`/`--no-cache`/`--cache-stats`) with prune and
> size/entry caps, universal row-level `--max-tokens` + `--offset`/`--limit` shaping (no raw
> truncation), `--pack-task` v2, the analysis/query verbs
> (`--deps`, `--external-surface`, `--graph-query`, `--clones`, `--slice`, `--arch`, `--recall`,
> `--lego`, `--doc-drift`, `--doctor`, `--skipped`, `--detail`, `--explain-rank`,
> `--pack-signatures`, `--skeleton`), validated edits with `--verify[=parse|check|test|all]`,
> 42 read-only MCP tools (pagination + per-tool shaping), 38 batch verbs, and 260 tests. Exit
> codes now include `2` for `--arch` violations, `3` for shaped output budget omissions on any
> verb, `4` for `--test-gate` tests, `5` for `--max-memory`, `6` for `--test-gate` partial
> verdict, and `1` for `invalid-base`/`parse-rejected`/`missing-payload`. The source
> tree is now a workspace (`src/core`, `src/host`, `src/mcp`, `vendor/blood-syntax`); Part B's
> measurements refer to the earlier 22-tool build; see `docs/COMMANDS.md`, `docs/RESEARCH.md`
> §4, and `docs/RELEASE.md` for the current state and benchmark template.

Scope: Part A extracts the exact contracts our swarm needs for the ripwire features bleedwire is
copying, with citations into `work/research/ripwire` (docs + `src/main.cpp`, `src/verbs_*.h`,
`src/mcp.h`, etc.). Part B is a measured performance review of the current M0 bleedwire sources
(`local/bleedwire/src/*.blood`), with verified experiments in `experiment/research-b/bench*`.
The original `local/bleedwire` tree was not edited.

---

## PART A — Ripwire semantics to match

### A.0 Exit codes (global contract)

| Code | Meaning | Citation |
| --- | --- | --- |
| 0 | Answer completed (even a `count="0"` answer, and `--quality-panel`/`--dmm` verdicts). | `docs/REFERENCE_GUIDE.md:417-428` |
| 1 | Refusal. Reason on stderr. `--callers/--callees/--uses/--impact/--path` with a non-matching selector also print `<callers of=... found="0" ...>` etc on stdout with a retry name. JSON-unsupported verbs refuse exit 1. | `docs/REFERENCE_GUIDE.md:424`, `docs/REFERENCE_GUIDE.md:430-437`, `docs/COMMANDS.md:810-822`, `:5161-5180` |
| 2 | Policy gate fired: `--arch` layering violation, `--scan-skill` CRITICAL, `--quality-delta` unacked gating debt. | `docs/REFERENCE_GUIDE.md:425`; `src/verbs_quality.h:3019-3022` |
| 3 | Output exceeded explicit token budget (`--token-budget`'); artifact withheld, stdout only carries the withheld record. | `docs/REFERENCE_GUIDE.md:426`, `docs/COMMANDS.md:159-182` |
| 4 | `--test-gate` found an open obligation. | `docs/REFERENCE_GUIDE.md:427`; `src/situ.h:2057-2073`; `src/verbs_change.h:415-457` |
| 5 | Memory guard stopped the run (over `--max-memory`, or partial index for non-map verbs). | `docs/REFERENCE_GUIDE.md:428` |
| 6 | Partial verdict: source-level addition to the guide's table — `--quality-delta` with skipped/unread history, and `--test-gate` when a listed item was unusable but no row gates. "Partial, never 0." | `src/verbs_quality.h:3019-3022`; `src/situ.h:2057-2073`; `docs/COMMANDS.md:1260-1264`, `:3092-3096` |

Disclosure rules for every answer (`docs/REFERENCE_GUIDE.md:438-475`): zero = "none found", never
"none exists"; any count that can be incomplete carries `counts_floor="1"`; truncations carry
`total=`/`shown=`/`capped=` (or verb-specific `shown_*`/`*_capped=`); refusals are not zeros; token
estimates are labelled approximations; counting units are named (`--callers` counts distinct symbols,
`--uses` counts use sites). Determinism is byte-identity across runs/threads (`docs/REFERENCE_GUIDE.md:488-519`).

### A.1 `--for` ranking, schema, knobs, `--explain-rank`

**Semantics**
- `--for=TASK` is the task lens: ranked signatures + metrics (and by default bodies), not the default
  PageRank map. It prints `<ctx task= route= root= confidence= margin_pct= ... schema="ripwire.for/v1" bundle=...>`.
  `docs/COMMANDS.md:213-247` (answers/example), `docs/REFERENCE_GUIDE.md:333-353`.
- Ranking is **lexical BM25, deliberately not fused with PageRank** (`src/lexical.h:5-7`: "the
  relevance path is lexical and is NOT fused with PageRank"). Defaults are BM25 `k1 = 1.5`, `b = 0.75`
  (`src/lexical.h:201-202`) over a symbol document = name subtokens + callees' names + doc-comment and
  body text; there are two lanes (`src/lexical.h:1889-1908`): **name-exact BM25** (whole-name) when the
  query names a symbol, and **subtoken+body BM25** (camelCase/snake_case split, body/doc vocabulary)
  otherwise. `src/verbs_for.h:396-438` picks `lexicalScoresNameExactRanked` vs `lexicalScoresTiered`;
  path/dir tier multipliers apply (`src/verbs_for.h:406-438`, `docs/ARCHITECTURE.md:546-556`).
- The deterministic confidence-gated router prints which lane won in `route=`:
  `name-exact(X); anchors: ...` or `subtoken+body[:broad|:declined(word;N-carriers,M-defs)]`.
  `--no-route` forces plain subtoken+body BM25 and disables shape demotion/route notes
  (`docs/COMMANDS.md:351-356`). Shape demotion down-weights documents only, never excludes.
- Mention boost is on by default: named files/modules/`Type.method`/identifier-shaped symbols are
  lifted; `--no-mention-boost` disables it; `--no-doc-mention` disables backtick doc lifting
  (`docs/COMMANDS.md:429-479`). `--given=SYM[,SYM]` reranks around confirmed sites
  (`docs/COMMANDS.md:334-349`). `--adaptive` cuts at the relevance cliff floor 5 / ceiling top-k
  (`docs/COMMANDS.md:381-406`).
- Learned stage-2 pass re-sorts the head using body terms; on by default (`RIPWIRE_STAGE2=0` off) and
  only on routed rankings (`src/verbs_for.h:263-273`, `356-357`, `660-716`).
- `--for` reads task from file/stdin with `--for=@FILE`, `--for=-`, literal `--for=@@TEXT`
  (`docs/COMMANDS.md:217`).
- Output shape: `<ctx ...><sigs rseq="1" set="exact"><![CDATA[<d l= e= n= sc= p= cx= ccx= in= churn= amp= r= next="--expand=FILE:NAME"> <doc>...</doc>signature</d> ...]]></sigs><tail total=...>...</tail> ... </ctx>`.
  `--top-k` is inert for `--for`'s own bundle (use `--pack-top-n`; `--limit/--offset` is the
  file-grain widening page); `--sections=lego,compose`, `--signatures-only`, `--auto-bodies`,
  `--with-graph` shape it (`docs/COMMANDS.md:59-63`, `:248-332`, `:4380-4402`). Terminal default is
  auto bodies up to 6 (`bundle="auto"`); conceptual route default is `<hops>` signatures only
  (`bundle="compact"`); `--json` serves no bodies (`bundle:"sigs"`). Soft ~7.5KB payload target,
  30KB runaway ceiling; `--token-budget` is a soft target in fixed shed order (blocks outside
  `est_tokens`, sig optional attrs, tail/hops, fold bodies, bodies, docs, worst sigs; ranks 1..4 always
  ship) (`docs/COMMANDS.md:163`, `:217`).
- `--token-budget` is a **gate** for default map/`--query`/`--recall` (exit 3, withheld record) and a
  **soft target** for `--for`/`--pack-task`/`--from-trace`/`--run-trace` (always exit 0, disclosed).
  `docs/COMMANDS.md:159-182`.
- `--explain-rank[=all]` (with `--for`/`--pack-task`; MCP `explain_rank="head"|"all"`) appends
  `<stage2_explain>` before `</ctx>`: per scored row exact learned score, place before/after stage 2,
  and top-3 moving features (`rows=` scored, `listed=` shown, `why=` cut; `=all` lists every scored
  row). When no learned pass ran (e.g. `RIPWIRE_STAGE2=0`, task <200 chars, `--no-route`, routed to a
  verb) it emits `ran="0" why=...`; outside `est_tokens`; without the flag output is byte-identical.
  `docs/COMMANDS.md:408-427`; `src/verbs_for.h:263-273`, `:669-716`.
- Route-to-verb (`verbs_forroute.h`: when a `--for` question names a symbol and asks who calls /
  what it reaches / what breaks, it is answered by `--callers`/`--uses`/`--impact`/`--defs`/`--grep` as
  the routed answer, disclosed): `src/verbs_forroute.h:12-67`, `:125-152`, `:397-455`.

**bleedwire action (M0 now)**
- Already: lexical terms + personalized PageRank teleport (`src/core/index.blood:334-370`), deterministic
  top-k, `<for task= top_k=><s t= n= sc= p= k= sig=/></for>`, JSON twin (`src/core/render.blood:240-250`,
  `:424-435`). This is *not* ripwire's ranker: our score is substring name×4/doc×2/sig×1/path×1 fed
  as PPR teleport; ripwire `--for` is BM25 lexical-only (no PPR) with subtoken splitting and name-exact
  lane.
- Cheap copies: keep `route=`/`task=` echo, label confidence/limits; add `<d>`-style rows with
  `l=/e=` span, `r=` rank, `next="--expand=FILE:NAME"`; emit `est_tokens` and a soft budget with
  `shown/total/capped`; add `--top-k` default 25 already; add `--explain-rank` cheaply as a
  `<stage2_explain ran="0" why="no learned pass">` stub now and later a real per-row lexical term
  breakdown (our lexical weights are transparent).
- Deliberate simplifications: no BM25/stage-2 learned tree, no query-shape router, doc-mention
  surfacing, `--sections=lego,compose`, `<tail>`/`<hops>` Mermaid or file-grain `--limit` page in M0;
  use substring terms (or upgrade later to subtoken tokenization); decide whether to drop PPR from
  `--for` to match ripwire's lexical-only semantics or disclose "lexical + PPR" in our legend. Keep
  `--no-route`/`--signatures-only`/`--auto-bodies` as flags accepted/ignored-with-disclosure or skip
  outside M2.

### A.2 `--impact`, `--callers`, `--callees`, `--uses` shapes + count disclosures

**Semantics / schemas**
- `--callers=SYM`: 1-hop in-edges. Header:
  `<callers of="SYM" defs="1" count="7" root="." hop_tested="0" hop_untested="7" graph_ambiguous="..." graph_unresolved="..." graph_unindexed="..." counts_floor="1" next="--uses=SYM">`; rows
  `<s t="fn" n="getIndex" p="src/mcpindex.h:1165" sites_at="1268"/>`.
  `count` = distinct caller symbols (a floor), `sites_at` = call-site lines in the caller's own file
  (or `file:line` if elsewhere), capped 16 with `sites_total=`; declined candidate call sites appear as
  `<dc in= p= via="declined">` rows (never edges/counts, ≤16, `shown_dc=`, `dc_next=`). Selector
  `file:name` disambiguates same-named defs; unknown symbol exits 1 with `<callers ... found="0"
  text_hits="..." text_files="..."><text p=.../></callers>` (plain-text hits only, never calls).
  `docs/COMMANDS.md:802-831`; `docs/REFERENCE_GUIDE.md:394-415`; `docs/REAL_RUNS.md:31-60`;
  `src/verbs_navigate.h` callers arm.
- `--callees=SYM`: 1-hop out-edges, same header family with `defs= count= hop_tested= hop_untested=
  declined_calls= graph_* counts_floor="1" next="--expand=SYM"`, rows `<s t= n= p= role= tested=
  asserted= prov=/>`; `<stdm>`, `<unres>`, `<dc>` rows disclose declined sites and unresolved names.
  `docs/COMMANDS.md:832-867`.
- `--uses=SYM`: all statically resolvable use sites, `role=call|macro|read|write|import|extends|type`,
  `p=file:line`, `in_id=` enclosing symbol; header `<uses of= defs= external="0|1" count= root=
  graph_* counts_floor="1">`, `<def ix= t= sc= p=>` then `<u role= p= in_id=/>`. `count` counts use
  sites (a floor), not distinct symbols; `file:name`/`Owner.field`/canonical id narrows resolution;
  unresolved/ambiguous/import-only/declined are disclosed. `docs/COMMANDS.md:868-902`;
  `src/verbs_navigate.h:1391-1508`.
- `--impact=SYM`: transitive reverse call-graph blast radius. Header:
  `<impact of="SYM" defs="1" reaches="104" by_depth="1:7,2:55,..." importers="85" shown_importers="40" importers_capped="1" importers_next="--impact=SYM --limit=85" importers_tests="2" importers_dirs="src:83,test:2" radius_tested="0" radius_untested="..." ...>` plus optional
  `<def>`, `<files files= shown_files=><rf p= syms= d= via=/></files>` (whole reach set by file),
  `<f p= importers= lazy=/>` (second weaker file-import tier, never added to `reaches=`; `lazy="1"`
  means closure-only imports), and rows `<s t= n= p= d=N>` nearest first, non-tests then PageRank
  within a depth. Window fields `shown/total/capped/has_more/next_offset/offset/limit`; rows past
  row 10 fold into `<t p= sym="name:L,...">` with `rows_next=` unless `--offset` pages unfolded.
  `docs/COMMANDS.md:1053-1089`; `src/verbs_navigate.h:3722-4334`.
- Full disclosure vocabulary: `counts_floor="1"` precedes rows; graph gauges `graph_ambiguous=`,
  `graph_unresolved=`, `graph_unindexed=`; `amb="K"` on a symbol row means K call sites split over
  several same-named defs with weight 1/k each (never guessed); `hop_tested`/`hop_untested` split rows
  by whether an indexed test reaches them; `next=` is always one pasteable follow-up.
  `docs/REFERENCE_GUIDE.md:403-415`, `:438-475`; `docs/REAL_RUNS.md:62-88`.
- `--uses`/call-graph counts are compile-time name-based floors: dynamic dispatch, callbacks, macro
  calls produce no edge; counts are floors, not totals. `docs/REAL_RUNS.md:53-59`.

**bleedwire action (M0)**
- Already: `<callers ... defs= count= counts_floor='1'>` with `sites_at=` (all lines, unsorted? we
  sort in `join_lines`), `<callees ...>`, `<impact ... count= counts_floor='1'>` depth-ordered by rank
  (`src/core/render.blood:175-238`; `src/host/main.blood:198-211`), missing-selector `found='0'` + exit 1
  (`src/host/main.blood:154-169`).
- Cheap next: add `next=` on every header (`--uses=SYM`/`--expand=SYM`/`--test-gate=SYM`); cap
  `sites_at` at 16 and emit `sites_total=` when cut; add `amb=` per symbol from
  `idx.ambiguous` tallies (we have only total; track per-ref or per-def `amb` in `finish`); add
  `hop_tested`/`hop_untested` by computing `reaching_tests` once; add `<def>` row and `by_depth=` to
  impact (we have per-row depth; one pass counts histogram fits cheaply). Add `--uses=SYM` by making
  `Site` use-site roles (`call`/`dot`/`type` already stored in parser refs) and exposing all sites,
  with `count` = sites. Our `index.blood` already retains `type_refs` count and sites; parser refs
  carry kind.
- Deliberate simplify: skip `<dc>`/`<stdm>`/`<unres>` declined-site records and `importers`/`<files>`
  tiers in M0; disclose in legend "unresolved includes external std calls; ambiguous counts
  candidate-split refs". Do not claim exact counts; keep `counts_floor='1'` and document units
  (symbols vs sites). `--callers/--callees` currently include type refs? Only call/dot become sites;
  grep/Callers test expects. Keep `--uses` M1/M2.

### A.3 `--test-gate` exit 4, obligations, scope

- `--test-gate[=FILES]`: names the tests to run + the **untested blast radius**; exit 4 while either
  obligation exists. Default change set = git diff of working tree (`changed="N"`); explicit
  `--test-gate=F1,F2` or `file:LINE`/`file:N-M` list uses those files (never narrowed by diff).
  `docs/COMMANDS.md:1260-1284`; `docs/REAL_RUNS.md:91-218`; `src/verbs_change.h:415-457`.
- Root: `<test-gate changed="1" impacted="80" tests="2" untested="76" untested_modscope="N"
  shown_tests="2" tests_capped="0" shown_untested="25" untested_capped="1"
  script_gates_unmodelled="..." script_gates_registered=... script_gates_mapped=...
  script_gates_unresolved_dynamic=... ccx_bar=... at=...>`; test rows `<t p= run="cmd"/>` or
  `run_unknown="1"` (never guessed); untested rows `<u sym= p= l= ccx=/>`; optional grouped
  `<g hops= n= p=.../>` for adjacent identical runner-less rows; `run=` only when derivable from
  evidence (matching test-dir script/harness name or manifest runner for TS/JS). `docs/REAL_RUNS.md:103-218`.
- Scope/open obligations: `impacted=` = symbols transitively calling the change (changed symbols
  excluded); `tests=` tests to run; `untested=` impacted symbols no indexed test reaches (excluding
  `<file-scope>` module scope counted separately in `untested_modscope=`); `script_gates_unmodelled=`
  discloses script-to-binary tests the call graph cannot see. Exit: 4 if either obligation nonempty;
  else 6 if a `--test-gate=FILES` item resolved to nothing indexed/unused (answer still covers usable
  items); else 0 clean; exit 1 only if no usable item / no git diff / unparseable list.
  `src/situ.h:2012-2073`; `docs/COMMANDS.md:1260-1264`, `:1281`; `docs/REAL_RUNS.md:94-102`.
- Note: `untested=0` when only untestable module-scope owners exist is explained by
  `untested_modscope=N`; zero is always "none found". `docs/REAL_RUNS.md:139-147`.

**bleedwire action (M0)**
- Already: `--test-gate=NAME` computes transitive reverse reach to test defs and prints
  `<test-gate of= count= counts_floor='1'><s t='test' n= p=/></test-gate>`, exits 4 when tests > 0,
  0 when none, 1 missing def (`src/host/main.blood:212-216`; `src/core/index.blood:432-449`). Note our M0 takes
  a symbol selector, not a file list/git diff.
- Cheap next: add `next="--test-gate"`? Keep `next=` to test command; accept `--test-gate=FILE`/list
  by resolving defs in those files and seeding `reaching_tests`; emit
  `untested=`/`impacted=` counts from `impact_rows` minus tested; add `run_unknown="1"` on test rows
  (we don't derive runners) and `changed=`; use exit 4 semantics exactly; when a listed file matches
  nothing indexed, emit `unused=` and exit 6 (matching partial rule).
- Deliberate simplify: no `run=` derivation, no shell-gate registry, no `script_gates_*` scanning, no
  grouping `<g>` initially; simpler: tests are `test`/`prop` defs in indexed files. Be explicit in
  legend that only in-corpus test definitions are visible; call-graph edges are name-based.
- Keep one important invariant: if tests == 0 and no untested obligation, exit 0; never exit 4 for an
  unknown selector (that is exit 1 refusal with found=0).

### A.4 Quality family: `--quality-panel`, `--quality-delta`, `--hotspots`, `--metrics`

**`--quality-panel[=PRESET]`**
- Six independent evidence families: **structural** (complexity/size/nesting/params/body depth),
  **lexical** (naming rules), **confusion** (syntactic idiom atoms), **historical** (git churn),
  **colocation** (cross-file/local reasoning ratio), **state** (non-local mutable state touched).
  Ranked by **count of distinct families agreeing**, never a weighted composite; a row appears at
  agreement >= cut (default 2 of 6). `docs/QUALITY_PANEL.md:10-37`, `:39-82`;
  `docs/REFERENCE_GUIDE.md:558-576`; `docs/COMMANDS.md:2080-2116`.
- Presets select/cut only: `strict` = four stable families (structural/lexical/confusion/state) cut 2;
  `default` = all six cut 2; `lenient` = all six cut 1; unknown preset refuses exit 1; unavailable
  family reported UNAVAILABLE and `of=` is enabled evaluable families. `docs/QUALITY_PANEL.md:29-37`;
  `src/qualitypanel.h:53-70`, `:176-201`; `src/verbs_quality.h:4553-4571`.
- Extra: `join="deep+untested"` annotation for rows with sustained nesting (`deep=`) unreached by any
  test, not a seventh family; root `tested_scope=`/`deep_untested=`. `docs/QUALITY_PANEL.md:72-80`.
- Header/shape: `<quality_panel schema="ripwire.quality-panel/v1" preset="default" families="6"
  enabled=... enabled_n=... cut="2" cut_reachable="1" eligible=... ranked=... below_cut=...
  no_family=... bar_ccx="15" bar_loc="60" bar_nest="4" bar_params="5" rcut= hcut= ... shown= total=
  capped= ...>`; rows `<s p= n= fam= of= fired="structural,lexical,..."><e f= counted="1" why="..."/>
  ...</s>`. `docs/COMMANDS.md:2080-2106`.

**`--quality-delta[=REV|A..B]`**
- Reports **only what the change made worse** vs a baseline (default working tree vs git HEAD) in
  **16 kinds**: `complexity`, `verbosity`, `nesting`, `params`, `duplication`, `dead-code`,
  `api-surface`, `error-masking`, `short-horizon-churn`, `new-clone-of-reused-helper`, `placeholder`,
  `defect-shape`, `tangle`, `coupling`, `super-linear`, `perf-shape`. `docs/QUALITY_DELTA_KINDS.md:1-37`;
  `docs/COMMANDS.md:3066-3071`, `:3118-3140`.
- Gating: exit 2 only when a row is unacked, in scope, major, and (pre-existing-worse OR defect-shape
  `format-arity`/`npos-wrap`/`unsigned-wrap` OR a new function at ceiling (4× bar: ccx 60 / 240 lines)
  OR new tangle >= 6). `placeholder`, `super-linear`, `perf-shape` never gate. New-symbol rows print
  but don't gate except those exceptions; minor numeric deltas are `sev="minor"` and don't gate;
  `--quality-kinds=K[,...]` runs a subset and discloses `kinds_skipped=`; `--quality-off=` kills
  super-linear; `--quality-ack[=REASON]`/`--ack-only=`/`--scope=` ratchet/partition.
  `docs/QUALITY_DELTA_KINDS.md:3-7`; `docs/COMMANDS.md:3068-3071`, `:3118-3233`, `:3178-3251`.
- Header: `<quality-delta schema="ripwire.quality-delta/v1" baseline="git-HEAD" regressions="N"
  minor="N" acked="N" stale="N" preexisting-worse="N" new-symbol="N" gating="N"
  register-macro-excluded="N" api-new-surface="N" at="..." ...>`; rows
  `<r kind="complexity" sym="canonical id" was="1" now="67" bar="15" p="file:line" [origin=
  "new-symbol|moved"] [sev="minor"] [gating="1"] [surface="contract-change"] .../>`; `<sa>` stale
  acks. Exit code `2` if gating > 0, else `6` if partial (degraded/history unread/changed-files
  subset/skipped kinds), else `0`; `--quality-delta=A..B` refuses `A...B`, `=A..` compares working
  tree to A, `A==B` empty exit 0. `docs/COMMANDS.md:3078-3140`; `src/verbs_quality.h:3019-3022`.

**`--hotspots`**
- Rank files by `churn × cognitive complexity` over a git window (default 12mo@HEAD); requires git
  (without git refuses exit 1, most history commands do). Header `<hotspots schema="ripwire.hotspots/v1"
  window="12mo@HEAD" files= ranked= unranked_no_churn= unranked_no_complexity=
  unranked_extent_suspect= shown= capped= total= has_more= next_offset= offset= limit= root= at=
  extent_suspect_syms=...>`; rows `<f p= churn= ccx= score= top= top_ccx= top_l=/>` where `top=` is
  worst function's bare name, `top_l=` its line. `docs/COMMANDS.md:1915-1945`;
  `docs/REFERENCE_GUIDE.md:141-146`. Churn is file-level, inherited by every symbol in that file
  (`docs/QUALITY_PANEL.md:22`).

**`--metrics`**
- Annotates ranked map rows with metrics: `<r schema="ripwire.metrics/v1" root= est_tokens= pr_iters=>`
  grouped `<f p= layer=>` then `<s t= n= sc= in= out= cx= ccx= role="hub" loc= params= nest= locals=
  locals_floor= cbo= amp= tested= k=>` and `<c n= prov=/>`. `in=` direct callers, `out=` callees,
  `cx` cyclomatic, `ccx` SonarSource-style cognitive complexity, `loc`, `params`, `nest`, `locals`
  (floor), `cbo` distinct in-repo targets, `amp=` direct callers + file co-change partners (degrades
  to callers-only without git), `ev=` essential complexity floor, `nest/humps/deep` profile.
  `docs/COMMANDS.md:1819-1855`; `docs/QUALITY_PANEL.md:19,39-68`.

**bleedwire action (M2/M3)**
- `--metrics`: highest value/cheapest. We already have `in_adj`/`out_adj` degree, kind, line spans
  (`Def.line/end_line`), name, path; add `loc = end_line - line + 1`, `in=`/`out=` degrees, param
  count (from `sig` or parser tokens), simple `cx`/`nest` from token/brace scan, `cbo` distinct
  callee def ids; emit metrics in rows. Risk low, semantics disclosed as approximations.
- `--quality-panel`: implement a Blood-only subset of families: structural (metrics bars:
  ccx/loc/nest/params), lexical (naming rules over def names), historical (git churn via `pkg/git` or
  our own log parser), colocation (cross-file ref ratio from existing `sites`), state (mutable
  non-local cells: requires expression/use-site analysis; defer). Rank by `fam=` count, emit
  `of=`/`fired=`/`why=`; presets strict/default/lenient; unavailable families explicitly listed, never
  silently "did not fire". Confusion atoms can be skipped/honestly unavailable.
- `--quality-delta`: defer until baseline/git support; when built, use baseline snapshot/git HEAD,
  emit only worsened metrics (`complexity/verbosity/nesting/params/dead-code/placeholder` cheaply),
  keep 16-kind vocabulary but disclose `kinds_skipped`, exit 2 for gating, 6 partial, 0 clean.
- `--hotspots`: cheap once metrics exist + git churn; window and `at=` disclosure; if no git, refuse
  exit 1 with reason.

### A.5 Edit/change verbs: `--edit-check`, replace/insert, payload, dry-run/apply

- `--edit-check=SYM`: fast per-symbol post-edit contract check vs git HEAD: contract = param count +
  publicness NOW vs HEAD; status `unchanged|new-symbol|contract-change` (`was=`/`now=`); lists its
  1-hop callers with any provably arity-incompatible call flagged (`incompatible="1"`, `sites_l=`);
  header `<edit-check schema="ripwire.edit-check/v1" sym= t= p= status= defs= callers=
  incompatible= at= graph_* counts_floor="1" root= next="--test-gate=FILE" est_tokens=>`, rows
  `<c n= p= incompatible=1 sites_l=/>`. Contract is **per definition**: selector matching several
  definition sites REFUSES exit 1 and lists file:name spellings (unlike callers/uses may not union).
  Preview form: `--edit-check=SYM --edit-payload=FILE|- --dry-run` splices payload over the
  definition span in memory, re-parses that one file, rebuilds graph, emits same document with
  `preview="1"` + `<overwrite l= end= bytes=>` (head + shown/capped/elided_lines over 4KB); writes
  nothing; refuses unreadable/empty/oversize/NUL payload, parse-error splice, payload not defining
  SYM, stale span. `docs/COMMANDS.md:3253-3284`; `src/verbs_quality.h:5317`; `src/main.cpp:519-570`
  preview guard; `src/editcheck.h` contract/arity facts.
- Write verbs:
  - `--replace-symbol-body=TARGET --edit-payload=FILE|-` atomically replaces the **whole definition**
    (signature included; a payload of only `{...}` deletes the signature and receipt discloses
    `post_check_unavailable`). One trailing newline on payload folds into the existing span newline
    (`trailing_newline_folded=true`); a deliberate second newline is kept.
    `docs/COMMANDS.md:3285-3305`; `docs/REFERENCE_GUIDE.md:605-613`.
  - `--insert-before-symbol=TARGET` / `--insert-after-symbol=TARGET`: insert payload immediately
    before/after definition; both pad with newlines to match surrounding blank-line run
    (`separator_padded=N`), never overwrite (`replaced_bytes=0`); a payload with more redacted markers
    than the replaced bytes refuses. `docs/COMMANDS.md:3306-3367`.
  - `--edit-payload=FILE|-` is required exact bytes; `-` = stdin; empty payload refuses (never delete).
    `docs/COMMANDS.md:3368-3388`. `--edit-target-file=PATH` disambiguates same-named definitions
    (relative path substring or absolute resolved path); `--no-post-check` skips folded verification.
    `docs/COMMANDS.md:3389-3446`.
  - Receipt (JSON on success, exit 0): `applied` (`replace_symbol_body|insert_before_symbol|
    insert_after_symbol`), `symbol`, `file`, `span={start,end}` (POST-edit byte range), `lines=
    {start,end}`, `replaced_bytes`, `old_file_bytes`, `new_file_bytes`, `file_eol`,
    `eol_normalized`, `trailing_newline_folded`, `separator_padded`, `region={start,end,context,text,
    head,tail,elided_lines,capped}` (post-edit on-disk bytes, 3 context lines, >2KB capped), `blob_sha`
    (= git blob id of written bytes), `edit_check={status,callers,incompatible,sites}`,
    `tests_to_run` (array of `{p,hops[,run|run_unknown|n,p[]]}`), `counts_floor:true`; exactly one
    `next=` (contract-change with broken callers → `--uses=FILE:SYM`; else first runner recipe;
    else `--test-gate=FILE`; under `--no-post-check` → `--edit-check=FILE:SYM`).
    `docs/COMMANDS.md:3389-3425`; `docs/REFERENCE_GUIDE.md:614-630`; `src/editplan.h:399-433`.
  - Safety: stale file hash refuses; ambiguous selector refuses; symlink target refuses; preserves
    file mode; writes temp file + fsync + atomic rename (failure leaves original unchanged); three
    edit verbs share MCP edit engine (`docs/REFERENCE_GUIDE.md:623-630`); refusing leaves file
    byte-identical. `src/editplan.h:240-260`.
  - `--edit-plan=FILE` multi-edit transaction: JSON `{version:1, edits:[{op,target,file?,payload}]}`
    with op one of three; `--dry-run|--apply` exactly one required; payload paths confined to plan
    dir (reference canonicalizes, refuses symlink/`..`/absolute escapes); preflight all
    targets/payloads/spans before any write; overlaps refuse; apply holds sorted per-file locks,
    re-verifies bytes before each write, atomically renames each, rolls back prior files on failure
    (disclosed limit: crash between renames not multi-file atomic); receipt
    `schema=ripwire.edit-plan/v1`, `mode`, `edits`, `files`, `rollback_on_write_error`,
    `recheck_before_each_write`, `multifile_crash_atomic:false`; exit 0 on apply. `docs/COMMANDS.md:3447-3487`;
    `src/editplan.h:428-540`.
  - `--safe-delete=SYM` and `--slice` are separate composition/slice verbs (docs COMMANDS:3488-3603)
    out of scope for M0 copy.

**bleedwire action (M3, parser already stores line spans)**
- Store byte `lo/hi` spans on `Def` (or derive from line + line index) and `file_id`; our parser
  already knows `line`/`end_line`, `vis`, `sig`, and fields are currently not stored as source spans.
- Implemented: `--edit-check=SYM` reports full-signature params, call-site arity counts
  (`checked`/`incompatible`/`unread`), and HEAD param/visibility contract status
  (`head_status`/`base_params`/`base_vis`) when git is available; strong check reports clauses,
  visibility, test sibling, caller breakdown, warnings; post-apply `--verify` supports exact
  parse and `blood check`/`blood test` gates (no rollback/multi-file transaction yet).
- Edits: implement replace/insert-before/after with strict refusals (unknown/ambiguous selector,
  empty payload, symlink target, stale file mtime/hash if we keep baseline, payload parse error),
  preserve mode, temp+rename; emit JSON receipt with `applied/file/span/lines/replaced_bytes/
  old_file_bytes/new_file_bytes/blob_sha` (can compute sha256 or git blob SHA-1; if no git, emit
  content SHA-256 and disclose), `edit_check`, `tests_to_run` (our `reaching_tests`), one `next=`.
  `--edit-payload` from file/stdin, trailing newline fold rule; insert newline padding rule.
  `--dry-run` preview with `<overwrite l= end= bytes=>` for edit-check, and plan `--dry-run`/`--apply`.
- Deliberate simplify: no MCP edit engine reuse yet (implement core in Blood pure helper + host file
  writer), no `@FILE:LINE` seeds/handles/redaction markers/git rename ack/provenance, no overload
  fold; per-definition ambiguity refusal is easy and important — copy it.

### A.6 `--pack-task` budget/output shape

- `--pack-task="TASK"` is one budget-shared bundle; default **16,000 tokens**, `--token-budget`
  overrides (explicit 16000 = default); refuses without task. Fixed section order:
  **(1)** `--for`'s 40-row ranked head (pointer rows past first 10), **(2)** ONE full key body (symbol
  task names, else top-ranked; other candidates as `<b next=--expand=...>` pointers), **(3)** that
  body's 1-hop caller signatures, **(4)** field notes, **(5)** `tests_to_run`, **(6)** `--for`
  file-grain tail filled last. Fixed up-front proportional quotas of budget:
  **rank 45 / body 20 / caller 8 / note 2 / test 5 / tail 20%**; unspent section quota rolls forward
  to next section. Every truncation is disclosed; each section truncates rank-adaptively; tiny budget
  degrades to ranking-only with truncation note. `docs/COMMANDS.md:4311-4346`;
  `src/packtask.h:233-307`, `:409`, `:2691-2829`.
- Output shape: `<ctx schema="ripwire.pack-task/v1" task= route= root= dropped_positive=
  est_tokens= budget_tokens=><sigs shown= total= capped= ...><d l= e= n= sc= p= cx= ccx= in= r=
  next=...>...</d></sigs><bodies><b t= n= p= l=><calls><c n= l= p=/></calls><bn t= n= p= l=
  next=/></bodies><callers><s rel="caller" .../></callers><notes>...<tests><test p= run=/>...
  </tests><tail><t p= sym=/>...</tail></ctx>`; `--pack-task` also accepts `--partition=N` fan-out
  (2..16: shared core + N agent slices carved by Louvain modules) and `--with-graph` mermaid; `--json`
  is supported. `docs/COMMANDS.md:4311-4402`, `:4347-4378`.
- File view (on by default, `RIPWIRE_PACK_FILE_VIEW=0` opts out): when 3 of top 5 body candidates sit
  in key body's file, (2) becomes that file (verbatim if fits, else whole-line symbol runs with
  `<fv>` and `<gap l= e=/>`, no partial lines; not with --json/--compress). `docs/COMMANDS.md:4315`;
  `src/packtask.h:2672-2691`, `:1932`.

**bleedwire action (M2)**
- Very cheap to clone shape over our existing `rank_for` + `callers` + `expanding`: build `<ctx
  schema="bleedwire.pack-task/v1" task= root= est_tokens= budget_tokens=>` with sections in fixed
  order; use a simple deterministic **bytes budget** (e.g. `budget_tokens * 4` or ripwire's 2.36
  B/tok conservative rate) with explicit quotas 45/20/8/2/5/20% and carry forward; print
  `shown=/total=/capped=` on every cut; `dropped_positive=` when ranked candidates cut; `next=--expand=FILE:NAME`
  on pointer rows. Start with rank+body+callers+tests+tail; skip notes/file view/partition/mermaid.
- Keep deterministic order and one budget; do not implement learned ranking; disclose `est_tokens`
  as approximation.

### A.7 `--from-trace` behavior

- `--from-trace=FILE` (`-` = stdin) parses stack trace / sanitizer / compiler-error text with
  table-driven frame extraction (python/asan/node/compiler/generic), maps frames onto indexed symbols
  **innermost-first over in-corpus frames only**; out-of-corpus frames listed/counted, never ranked.
  `docs/COMMANDS.md:4188-4218`; `docs/REAL_RUNS.md:220-233`; `src/verbs_change.h:665-725`.
- Frame binding: bind by frame's own function **name first** (`resolved_by="name"`) and fall back to
  def enclosing its line (`resolved_by="line"`) only when name absent/unknown/ambiguous; name-vs-line
  disagreement disclosed as `line_encloses=`; `p=` on frame is trace's own `path:line`, definition
  locations are in `<sigs>` `l=`. Counters close:
  `in_corpus = suspects + merged + unresolved`; `<unresolved>` per file-matched unplaceable frame.
  `src/tracelocus.h:7-20`, `:307`, `:846-861`, `:1391-1409`.
- Output: same bundle shape as `--for` (`<ctx schema="ripwire.from-trace/v1" task=...>` with
  `<trace src= format= frame_lines= parsed= in_corpus= skipped= merged= unresolved= suspects=>` and
  `<frame rank= n= t= p= resolved_by=.../>` rows plus `<sigs>` and innermost in-corpus full body);
  test-to-source hop: if innermost in-corpus frame is a test, also serves 1-hop non-test callees (or
  basename-convention source pair `foo_test.go`/`foo.go`), labelled `heuristic="1"`. `--top-k` is not
  read (frame order is trace's); composes with `--token-budget`, honors `--max-tokens=N` for bodies;
  unparseable input refuses loudly (exit 1); `--compress`/`--no-redact` shape; `--run-trace="CMD"`
  wraps it (`docs/COMMANDS.md:4219-4257`).

**bleedwire action (M3)**
- Cheap: read file/stdin, generic pattern scan for `path:line` and frame name (support
  `file:line`, `in NAME (file:line)`, `at NAME(file:line)`, rust/ts `file:line:col`); map each frame
  by name (`find_defs`) or enclosing def via line-span `def_at`; dedupe frames; rank innermost-first;
  reuse `render_expand` for body + callees; emit `<trace ... in_corpus= skipped= merged= unresolved=
  suspects=>` closing counters; disclose `resolved_by=name|line`; test-to-source hop via existing
  `out_adj` if kind test. Refuse if no frame parsed.
- Deliberate simplify: one generic extractor instead of format tables; no `--run-trace`, no
  redaction/compress, no basename heuristic initially; note out-of-corpus frames counted not listed or
  listed separately with limit.

### A.8 `--batch` format

- CLI `--batch=FILE` (`-` = stdin) runs newline-delimited `verb:arg` sub-queries in one deduped
  `<batch>` answer; caps at **16** (over-cap `capped="1"`); examples `for:task`, `grep:TEXT`,
  `callers:SYM`, `lego:Type`. Docs list served: `for/grep/callers/callees/impact/uses/mentions/analyze/
  lego/owners/cochange/exemplar`, plus `path_between:FROM,TO`; source's current `kBatchServedVerbs`
  is `for, grep, find_symbol, find_referencing_symbols, impact, uses, mentions, analyze, lego, owners,
  cochange, path_between, exemplar, fetch_body, slice, edit_check` with aliases
  `callers→find_referencing_symbols`, `callees→find_symbol`. `docs/COMMANDS.md:4425-4451`;
  `src/mcpverbs.h:6296-6320`; `src/main.cpp:6405-6470`.
- MCP `batch` takes `queries` as the same `verb:arg` strings or `{verb, ...args}` objects; one grammar
  both front doors; `batch` subqueries still reach hidden MCP tools (not access control) and excluded
  verbs are refused with list. `docs/COMMANDS.md:4427-4449`; `src/mcp.h:131-140`; `src/mcpverbs.h:6473`.
  Each sub-answer is a normal answer element inside `<q>`/`<q ...>` rows; over-output-ceiling pages by
  `<q>` rows via `--offset`; refusal for unreadable file exits 1; batch output is redaction-tallied.
  `src/main.cpp:5489-5550`, `src/batchpage.h`.

**bleedwire action (M2)**
- Cheap: `--batch=FILE|-` read lines, split at first `:` (`verb`, `arg`), skip blank/`#`? (not
  documented; keep only nonempty), dedupe identical lines preserving first-seen order, cap 16 with
  `capped='1'`; dispatch to an internal answer-string function over the already-built `Index` (avoid
  re-parsing); wrap `<batch count= capped=><q verb= ...>...</q></batch>`; support our M0 verbs
  (`map`, `for`, `defs`, `callers`, `callees`, `impact`, `grep`, `dead-code`, `test-gate`, `expand`)
  plus `uses` when added; unknown verb emits `<q ... error="unknown verb">`? Better match ripwire:
  refuse exit 1 or row `unavailable`; document. JSON twin `{"queries":[...],"rows":[...]}` if adding
  `--json`.
- Deliberate simplify: no 16-verb allow-list initially (support what exists, disclose refused rows);
  no columnar next= paging; single root only.

### A.9 `--json` allow-list; `--max-tokens` fit/disclosure; `--token-budget`

**`--json`**
- Keys mirror XML attribute names 1:1; every root attribute survives; verbs serving fewer sections
  than XML name them in `lens=` on root (e.g. `--for --json: lens="compose,lego,routes,docs"`).
  Supported allow-list: default map (bare `--json`), `--for`, `--pack-task`, `--callers`, `--callees`,
  `--impact`, `--quality-delta`, `--test-gate`, `--metrics`, `--flags`, plus JSON-native
  `--plan-lanes` and `--dump-graph`. Every other verb refuses on stderr with exit 1 (never falls back
  to XML), so new verbs refuse by default. Deterministic like XML. `docs/REFERENCE_GUIDE.md:430-437`;
  `docs/COMMANDS.md:5161-5181`; `src/main.cpp:3587-3607` (`kJsonVerbs` exact list), `:3825`
  (`jsonUnsupportedVerb`), `:5790-5805`.
- Flag guards: shape modifiers `--format=columnar`, `--format=candidates`, `--detail`, `--scip`
  refuse with `--json`; ride-along flags listed in `kJsonRideAlongFlags` (`src/main.cpp:3599-3607`).

**`--max-tokens=N`**
- Shapes the output to fit ~N tokens by binary-searching top-K; fit is a **byte ceiling**:
  `N × 2.36 B/tok (densest calibrated language) × 0.90 headroom`; map's own `est_tokens` uses
  language-weighted rate, so conformant fit reports ~10-20% below N; shaped map discloses
  `max_tokens=N` (asked) and `fit_bytes=B` (honoured); at small N fixed floor (envelope+legend) can
  exceed `fit_bytes` → `over_ceiling="1"`; XML only (JSON map has no `max_tokens`/`fit_bytes` keys,
  fits in XML bytes). On `--recall`, divides a split share across docs; on `--for --detail=N` it is a
  ceiling after posture. `docs/COMMANDS.md:129-158`.
- `--token-budget=N[K|M|G]` is a hard gate (exit 3, stdout only withheld record
  `<r ... withheld_est_tokens="10961" budget="100" withheld="1"/>`) for map/`--query`/`--recall`;
  soft target (exit 0, shed order disclosed `shed=`) for `--for`/`--pack-task`/`--from-trace`/`--run-trace`.
  `--json` gate measures the emitted JSON document and can differ either direction from XML.
  `docs/COMMANDS.md:159-182`.

**bleedwire action (M2)**
- Our `--json` currently mirrors keys for every M0 verb (`src/core/render.blood:315-475`,
  `src/host/main.blood:171-236`), which is a superset of ripwire's allow-list; keep it (useful) but add a
  legend/README line naming the allow-list and keep XML/JSON keys 1:1 (`t/n/sc/p/line/...` already).
  For unimplemented/unknown modes return exit 1 refusal on stderr as we do for bad selector; note
  unknown *flag* currently exits 2 (`src/host/main.blood:85-88`) — match ripwire usage refusal exit 1 vs
  bad flag? ripwire CLI `--help`/bad flag likely exit 1; decide and test.
- Add global `--max-tokens` shaping: render to string, estimate tokens as `bytes / 2.36` (or simple
  conservative bytes/token formula with `fit_bytes`), binary search `top-k`/rows until fit; emit
  `max_tokens`/`fit_bytes`/`over_ceiling`; XML only or also add JSON keys (disclose divergence).
  Add `--token-budget`: estimate emitted document (the final string we already build in memory) vs
  budget; if over, print withheld record and exit 3; support K/M/G suffix. Both are cheap pure
  functions over render strings and compose with `--json`. Start with map/`--for` and our top-k
  layouts; token counts labelled estimates.

### A.10 MCP surface (33 verbs, `--mcp`)

- `--mcp` is a stdio JSON-RPC 2.0 server (initialize / tools/list / tools/call; protocol
  `2025-11-25`; server info name/version; capabilities tools/resources; instructions "Map before
  reading files…"). Request root: `path=` or `paths`, else startup root, else launch cwd; `$HOME`,
  filesystem roots, system trees refused unless startup root explicitly given; memory guard errors
  carry `_memory_stop`; index freshness/`_index`/`_fresh` envelope in tool result. `docs/COMMANDS.md:5508-5551`;
  `src/mcp.h` (the file is the MCP implementation header).
- 33 advertised verbs in `src/mcp.h:70-129` (single source of truth `kMcpVerbTable`, `kMcpVerbCount=33`):
  - **Read (17):** `analyze`, `rank_by`, `find_symbol`, `find_referencing_symbols`, `grep`,
    `cochange`, `memory_recall`, `situational_awareness`, `mentions`, `for`, `lego`, `owners`,
    `fetch_body`, `batch`, `flags`, `doc_drift`, `slice`.
  - **Flagship/reflex (13):** `exemplar`, `quality_delta`, `quality_baseline`, `impact`, `uses`,
    `affected`, `path_between`, `connect`, `explore`, `from_trace`, `edit_check`, `whereis`,
    `stray_content`.
  - **Edit (3):** `replace_symbol_body`, `insert_before_symbol`, `insert_after_symbol`.
  - `pack_task` is a dispatch-only synonym for `explore` (same handler; not an advertised row);
    `callers`/`callees` are batch aliases only; `--test-gate` is CLI-only (pairs with MCP
    `quality_delta`); `merge_scout` CLI-only. `src/mcp.h:99-105`, `:63-129`; `docs/COMMANDS.md:5553-5570`;
    `docs/REFERENCE_GUIDE.md:260-293`.
- Tool profiles via `--mcp-tools=LIST` (comma names/profiles unioned): `core` =
  `explore,batch,from_trace,impact,uses,fetch_body,edit_check,quality_delta`; `no-edit` = all 30
  non-edit tools (what `ripwire wrap claude` registers); `full` default all 33. Unlisted tool call
  refused naming the flag; list is discoverability not access control (`batch` still reaches hidden
  verbs). Unknown/repeated/empty name exits 1. `src/mcp.h:131-176`; `docs/COMMANDS.md:5553-5576`;
  `docs/REFERENCE_GUIDE.md:280-288`.
- `--mcp-legend=session|inline`: session default sends legend inline first answer, then definition
  once per session + `<about legend="ref" dict= dictv=/>`; inline keeps every answer; resource
  `ripwire://legend-dict`. `docs/COMMANDS.md:5534-5551`.
- Transport options: `--listen=HOST:PORT` implies MCP over Streamable HTTP (one workspace fixed,
  127.0.0.1 default; non-loopback requires `--mcp-token`; no TLS); `--allow-remote-edits` required
  for edit verbs over `--listen`; `--mcp-tools`, `--mcp-legend`; CLI primary recommendation because
  schemas cost context (`tools/list` ~46KB / ~11.6K tokens; core subset measured 13,834 bytes vs
  46,368). `docs/REFERENCE_GUIDE.md:262-293`; `docs/COMMANDS.md:5594-5622`.
- Tool result content: `content:[{"type":"text","text":"...XML answer..."}]` with envelope fields
  (`_index`, `_fresh`) visible in MCP examples; edit verbs share engine/safety with CLI; `for`/`explore`
  serves bundles; `batch` grammar shared. `docs/COMMANDS.md:5545-5550`, `:5519-5524`.
- Argument/schema conventions (per-verb JSON Schema lives in the `tools/list` stanzas; the dispatch's
  required-field table is `kMcpVerbFields` in `src/mcp.h`): every call accepts `path` (root; optional
  when the server was started on a root, required when cwd/`$HOME` is refused), read/selector verbs
  take `symbol` (`find_symbol`, `find_referencing_symbols`, `impact`, `uses`, `edit_check`, `mentions`,
  `lego`, `exemplar`/`kind`), `task` for `for`/`explore`/`pack_task`/`exemplar`, `query`/
  `pattern` for `grep`, `handle` + `start_line`/`end_line` (1-based inclusive, body-relative) for
  `fetch_body`, `queries` (array of `verb:arg` strings or `{verb,...args}` objects) for `batch`, and
  `name`/`new_body`/`text`/`symbol`/`file?`/`post_check?` for the three edit twins; optional paging/
  shaping fields `limit`, `offset`, `format`, `legend`, `explain_rank` (`for`/`explore`/`pack_task`).
  `src/mcp.h:920-945`, `:2280-2295`, `:2830-2950`; `docs/COMMANDS.md:5553-5569`.

**bleedwire action (M3)**
- Blood repo already ships `pkg/mcp` + `pkg/mcp/stdio` (dual-era protocol); implement a minimal
  server later with `initialize`, `tools/list`, `tools/call`, `resources/read` optional for legend.
  Start with 9–12 read verbs matching our CLI dispatch: `explore` (alias pack_task), `for`, `defs`
  (or `find_symbol`), `callers` (`find_referencing_symbols`), `callees`, `impact`, `uses`, `grep`,
  `test_gate`, `expand`/`fetch_body`, `batch`; add edit twins last with the safety contract. Keep
  `--mcp-tools=core` profile cheap; don't replicate all 33 (no cochange/owners/whereis/flags/
  doc_drift/slice/situ/quality_baseline in M0/M1); document that our tool names follow our CLI verbs
  and expose `pack_task` as `explore`/`pack_task`. Keep CLI primary; same renderers as CLI (one
  output shape per verb), add per-session legend held back or inline if easy; skip HTTP/`--listen`
  and remote edits initially; MCP calls must not pay tool-schema huge JSON — keep descriptions short.

### A.11 Small consistency notes worth copying

- Header comment legend is data (`<!-- ripwire ... schema=... -->`) and every answer names its
  schema version (`docs/REFERENCE_GUIDE.md:384-392`); bleedwire map has a comment only in XML text
  mode; add `schema='bleedwire.X/v1'` attrs consistently (map already, others lack schema) and
  estimate tokens (`est_tokens=`) on every answer. `src/core/render.blood:145-160` vs ripwire examples.
- `next=` one pasteable follow-up on enumerated roots (`docs/REFERENCE_GUIDE.md:414-415`).
- `root=` echoes crawl root; paths relative to root (ripwire) vs our absolute/relative input paths
  (we currently print path as passed / joined; if user passes absolute, rows are absolute). Consider
  root-relative paths (cheap) for parity/token cost.
- `--top-k` default 200 for map; `--top-k=0` emits no ranked map (payload-only) — cheap to support.
- Determinism: sort crawl before assigning ids (we do `out.sort()` in `collect_files`; `paths` Vec
  sorted; defs source order; ties by id). Keep floats as f64 and no map iteration order output.
- XML escaping: we escape single quotes as `&apos;` and use single-quoted attrs; ripwire uses
  double-quoted attrs and escapes `& < > '`? fine, tests assert ours.

---

## PART B — Performance review of current bleedwire

### B.1 Method, toolchain, baselines

- Host: 12 logical CPUs, 60 GB RAM. Toolchain `the Blood 0.0.25 toolchain/blood`,
  `BLOOD_CC=clang` (clang + lld wrapper).
- Default `blood build` is already optimized/release-like; `--dev` is 3× slower at runtime
  (measured 56–60 ms vs 17–20 ms on ttfx). `--release --opt 3` produced a byte-identical binary to
  default (same SHA), while `--release --lto thin` shrank 469,472 → 455,736 B and gave a small (~0–3%,
  within noise) CLI improvement; build cached 0.14 s, cold LTO build 1.4 s. Use `--lto thin` for ships
  and consider `--pgo generate` / `--pgo use=` and `BLOOD_CPU=native` (guide `docs/guide/perf.md:36-39`).
- Profiling tool: `blood profile --bin target/... -- /path --top-k=5` and `--alloc` work without
  `perf` (PMU counters + alloc instrumentation); `--lines` requires `perf` or `libprof.so` (not
  installed). Measurements are medians over 6 profiled runs / 25–60 interleaved CLI runs.
- Corpora (current source, identical binaries in `experiment/research-b/bench/target`):
  - `ttfx` `local/blood-ttfx`: 93 files, 1,588 printable symbols, 9,079 unique edges,
    6,236 unresolved, 555 ambiguous (current build; `docs/RESEARCH.md` quotes 23,069 edges from an
    earlier revision — same source builds defeated).
  - `blood-loc` `anomalyco/blood/apps/blood-loc`: 7 files, 379 symbols, 610 edges,
    1,422 unresolved, 20 ambiguous.
  - Blood monorepo `anomalyco/blood`: 6,552 files, 232,231 symbols, **15,036,811 edges**,
    222,890 unresolved, 827,097 ambiguous.

### B.2 Verified experiments (copies under `experiment/research-b/bench-opt` and `bench-par`)

| Build | What changed | ttfx `--top-k=5` wall (profiled med) | ttfx CLI med (min) | blood-loc CLI med | Allocs (ttfx) | Instr (ttfx) | Monorepo wall / RSS |
| --- | --- | --- | --- | --- | --- | --- | --- |
| baseline `bw-lto` | untouched source (default release/LTO) | 17.97 ms | 18.4 ms (16.9) | 5.68 ms | 120.3 K, 97.9 MiB, 60.6 K buf-copies | 139.5 M, 2.36 IPC | 60.18 s / 3.23 GB |
| **opt1** `target/bw-opt1` | P0 index/lex fixes below | **14.86 ms** (−17%) | **15.6 ms** (14.3) | **4.57 ms** (−20%) | **20.6 K, 47.1 MiB, 2 copies** (−83% allocs, −99.997% copies) | **109.3 M (−22%)**, 2.23 IPC | **7.59 s / 2.91 GB** (7.9× faster) |
| opt2 `target/bw-opt2` | opt1 + reusable token Vec across files | 14.83–15.46 ms (neutral) | 15.9 ms (14.3) | **5.25 ms** (worse ~+0.5 ms) | 20.5 K, **17.1 MiB** | 111.3 M | not run |
| **par** `bench-par/target/bw-par` | opt1-style + parallel read+parse with `std.tasks.par_map` | 10.22 ms profiled (parallel overhead) | **9.4 ms** (8.0) **−1.8×** | 4.40 ms (3.79) | 20.6 K, 47.1 MiB | 107.1 M | **5.06 s / 3.27 GB** (1.5× over opt1) |

Notes:
- opt1 output was diffed byte-identical against baseline on 7 command/corpus combos (map, `--for`,
  callers, impact, test-gate exit 4, JSON, blood-loc) and 4 tests pass; monorepo outputs byte-identical
  between baseline/opt1/par (same header and row). opt1 is in `experiment/research-b/bench-opt`
  (currently also carrying opt2's token-reuse edit; binary `target/bw-opt1` preserved). `bench-par`
  carries the parallel `ParsedFile`/`build_parsed` experiment; `bench` is pristine copy.
- `--for` profile on ttfx: 26.3 K allocs (+5.7 K over map), ~0.5 MiB extra from lowercasing def fields
  (`std.ascii_case_str` 2,079 allocs) and PPR; `--top-k=200` adds little over top-k=5 (15.8 ms vs
  14.9 ms profiled; render not dominant at 200 rows).
- Blood monorepo was tested once per build with `/usr/bin/time`; opt1 7.59 s / 2.91 GB, parallel
  5.06 s / 3.27 GB, baseline 60.18 s / 3.23 GB (RESEARCH.md quoted 54.3 s, machine/load drift;
  ratio is what matters). Edges stayed 15,036,811 — opt changes preserve semantics.

#### Exact opt1 patch (all in `experiment/research-b/bench-opt`, no original edits)

1. `src/core/lex.blood`:
   - `lex()` computes `n` before allocation and preallocates `Vec.with_capacity<Tok>(n / 3 + 16)`
     instead of `Vec.new()` (source lines 128-131) — eliminates 833 growth reallocations copying
     52 MiB of Tok arrays for ttfx.
   - take `let bs: [u8] = src` once and use `bs[i]` everywhere; `skip_double/skip_char/skip_raw/
     raw_string_at` now take `[u8]` (source lines 36-126, 133-218) — removes repeated owned-`str`
     `.byte(i)` checks per guide `docs/guide/perf.md:60`.
2. `src/core/parse.blood`: reserve `defs`/`refs` in `parse_source` (`src.len()/512+8`, `src.len()/64+8`,
   source lines 277-288).
3. `src/core/index.blood`:
   - `map_push`: `index_of_str` + `push_at` in place on hit, `insert_str_view` on miss; no
     `lookup_str` Vec clone and no key clone (source 89-93).
   - `build`: take `move files`, move fields (`SourceFile`, `Parsed`, `Def`, `Ref`) instead of cloning
     every `Def` in `moved_def` (deleted) and cloning `text`/`path`; remove unused `paths`; line count
     via `std.bytes.count_byte(text, 10)` (source 98-147).
   - `finish`: remove dead `by_type` map + per-type-ref lookup/clone; `by_final.get_view_str(r.name)`
     with zero-copy `[u64]` view; single-candidate fast path skips `narrow`; `narrow` takes slice,
     no `cands.clone`/`src_ns`/`src_path` clones and returns a single Vec; adjacency mutated **in place**
     `out_adj[r.from].push(to)`, `in_adj[to].push(r.from)` after `contains_u64(out_adj[r.from].view_of(), to)`
     instead of clone-and-replace (source 149-252).
   - `pagerank_with`: allocate `next` once and zero it each iteration instead of 32 allocations
     (source 265-285).
   - `find_defs`: only build `"${ns}.${name}"` when name has a dot (source 375-385).
   - `contains_u64(v: [u64], x)` slice signature (was by-value Vec).
4. API consequence: `build(move files)`; `main.blood` and `core_tests.blood` call with `move sources`
   / `move [f]`. No behavior change; tests pass (`blood test .` 4/4).

#### Exact parallel experiment (bench-par)

- `src/core/index.blood`: add `pub struct ParsedFile { path: str, text: str, parsed: Parsed }` and
  `pub fn build_parsed(move items: Vec<ParsedFile>) -> Index` (moves parsed defs/refs/ns/text, no
  clones); keep `build` for tests.
- `src/host/main.blood`: in `main`, replace sequential read loop with
  `let parsed_files = std.tasks.par_map(paths.view_of()) { p: str => let t = read_text_or_empty(p); let parsed = parse_source(p, t); ParsedFile { path: p.clone(), text: t, parsed } }`;
  `provide { std.sys.Host, std.tasks.Tasks = std.tasks.PoolTasks }`.
- `package.blood`: add `.Scheduler` to `caps` (required to provide `PoolTasks`).
- Results: ttfx 14.5 → 8.0 ms min (1.8×; 25-run med 15.6→9.4); `BLOOD_THREADS=4` 9.2 ms; `BLOOD_THREADS=1`
  15.9 ms (≈1.4 ms pool overhead vs serial); blood-loc 4.0→3.8 ms min (small; T1 slower 5.2 ms);
  monorepo 7.59→5.06 s (1.5×; resolution/PPR serial remains). RSS 9.7→16.2 MiB ttfx (thread stacks +
  parallel parse buffers), monorepo 2.91→3.27 GB. Output identical. `par_map` preserves item order,
  so deterministic. Use a serial threshold (e.g. `paths.len() < 16` or total bytes < 64 KiB) to avoid
  pool startup on tiny repos; `PoolTasks` width comes from `BLOOD_THREADS`/CPU and is 1 on WASM.
- Risk: capability change `.Scheduler`; tests run under `std.tasks.Tasks.Deterministic`; ensure no
  service capture beyond `Fs` in closure (verified `std.sys.Fs` + pure `parse_source` compiles/works).

### B.3 Ranked optimization list (what to change, win, risk, exact references to original files)

**1. [P0 — verified] Resolution/build allocation & copy elimination + in-place adjacency**
- Where: `src/core/index.blood` `map_push` (89-93), `build`/`moved_def` (98-147), `finish` (149-252),
  `contains_u64` (221-226), `pagerank_with` (260-285), `find_defs` (375-385); `src/core/lex.blood`
  `lex` (128-221); `src/core/parse.blood` `parse_source` (277-289).
- What: list above (view map probes, `push_at`/`insert_str_view`, move instead of clone, drop dead
  `by_type`, single-candidate fast path, slice `narrow`, in-place `Vec<Vec>` push, reuse PageRank
  buffer, `Vec.with_capacity`).
- Win: measured −83% heap allocs, 97.9→47.1 MiB allocated, 60.6K→2 `buf-copies`, −22% instructions,
  −17–20% wall CLI/profiled; monorepo **60.2→7.6 s (7.9×)** and 3.23→2.91 GB RSS. Highest ROI, low risk.
- Risk: low; build consumes `Vec<SourceFile>` (move at call sites); byte-identical verified. Watch:
  `for r in refs` borrows elements so `Site.kind` needs `.clone()` (small, inline "call"/"dot" strings
  are inline ≤23B anyway); `by_final` capacity `n` over-allocates a little — count `fn` defs if desired.

**2. [P0/P1 — algorithmic] Ambiguity blow-up: weight-split or cap candidates, then flat CSR graph**
- Where: `src/core/index.blood` `finish` (170-205: one Site/edge per candidate; linear
  `contains_u64(out_adj[i], to)` per candidate; 2×`Vec<u64>` per def at 153-165; `Site` 48-64 B ×
  15M), `narrow` (229-252), `pagerank_with` (265-285), graph consumers in `src/core/index.blood:387-449`,
  `src/core/render.blood:191-238`.
- What: monorepo stress still has 15,036,811 edges and 2.9 GB RSS after opt1 because every candidate
  of an ambiguous name becomes an edge and each membership test scans the adjacency Vec. Copy
  ripwire's policy: resolve ambiguous names to **weighted edges 1/k** (or cap at e.g. 16 candidates
  with disclosed `amb_cut`/`candidate_total`) instead of k edges, store `out_w` weights and use them
  in PageRank; dedupe edges by sorting pairs; represent adjacency as flat CSR (`out_off: Vec<u64>`,
  `out_to/out_w: Vec<u64/f64>`, `in_off/in_from`) built from the edge list, removing 2×N small Vec
  allocations and making PageRank's 32 passes cache-linear.
- Win: expected order-of-magnitude for the Blood repo: edges collapse toward distinct resolutions
  (ambiguity is 827,097 refs × average candidates), memory from ~GB to tens of MB, PageRank/impact
  much faster; on package-scale repos neutral (few ambiguous). This is the M1 trigger already named
  in `docs/RESEARCH.md:264-269` and `README.md:60-61`.
- Risk: medium-high semantics (must disclose `amb=` per symbol, weight use, candidate caps; tests for
  15M edge case need timeout/memory guard); implement CSR only after choosing cap/split; dual
  adjacency index changes callers/impact/pagerank code. Keep deterministic pair sort order.

**3. [P1] Compact `Tok` + lexer single-pass newlines (remove token string clones)**
- Where: `src/core/lex.blood` `Tok` (14-20; 56 B: kind + `str` 24B + line/lo/hi), `lex` (128-221);
  `src/core/parse.blood` all `t.text` uses (`tok_punct` 57-60, skip_group 108-124, skip_attr 127-137,
  parse_dotted 139-149, scan_to_body 160-213, refs 215-242, parse_items 291-354, parse_struct 378-405,
  fields 426-450, enum 452-490, container 508-548, test 550-578, simple 580-603);
  `src/core/core_tests.blood:6-14` asserts `toks[i].text`.
- What: store `Tok { kind: u8, lo: u32, hi: u32, line: u32 }` (16 B) and read `src[lo..hi]` views via a
  helper; pass `src`/`[u8]` to parser helpers (many already take `src`, others only punctuation need
  `[u8]` or a `b0` byte); preallocate token Vec or keep reusable buffer (opt2 showed reuse alone
  neutral, so compact element size is the win); count newlines while `skip_double/skip_char/skip_raw`
  scans instead of re-scanning `start..end` byte loops (lines 161-165, 174-178, 187-191); use
  `std.bytes.find_byte`/`find` for line comment `//` scan (line 148) and `trim_view` before cloning
  doc body (line 150). Use `@overflow(wrap)` for SWAR/hot byte loops if any.
- Win: opt1 profile shows `lex` still allocates 31.4 MiB (93 preallocated `Tok` buffers, 56B/elem)
  of 47.1 MiB total; 16B Tok cuts that ~3.5× and removes per-token long-string clones (`<std.rt>`
  7,668 × 1B allocs / 553 KiB plus long idents/strings); ~10–20% parse wall (lex+parse is a major
  serial phase; `--lines` profile unavailable but instruction count is frontend-bound at 26% fe
  stalls). Reuse buffer is not worth it alone (opt2 regressed blood-loc ~0.5 ms).
- Risk: medium (parser signature/`view str` lifetimes, tests update; keep `lex` returning Tok public
  API for tests or adapt tests). No semantic change.

**4. [P1 — verified] Parallel read+parse with `std.tasks`**
- Where: `src/host/main.blood:238-256` (sequential read loop), `src/core/index.blood:98-128` (`build`),
  `package.blood` caps; add `ParsedFile`/`build_parsed`; `std.tasks.par_map` signature
  `anomalyco/blood/std/tasks.blood:2600-2720`, PoolTasks docs
  `docs/guide/concurrency.md` / `blood guide concurrency`.
- What: as in bench-par; only read+lex+parse parallel; merge/resolution stays serial; add
  `std.tasks.Tasks` to `needs`, provide `PoolTasks`, `.Scheduler` cap; choose serial below small
  corpus threshold.
- Win: ttfx 14.5→8.0 ms min (1.8×), monorepo 7.59→5.06 s (1.5×; resolution/PPR serial left), output
  identical; blood-loc ~neutral/slightly better (4.0→3.8 min), so threshold matters. Risk: medium-low
  (capability, WASM width 1, thread pool startup +1.4 ms, extra RSS; determinism preserved by
  `par_map` order). Alternative: `run_workers`/`par_map_dynamic` for uneven files; keep per-worker
  scratch buffers.

**5. [P2] Query-path algorithmic fixes (`grep`, `expand`, `caller_rows`, `find_defs`)**
- Where: `src/core/index.blood` `grep` (477-497), `def_at` (464-475), `expand_text` (499-514),
  `caller_rows` (387-405), `find_defs` (375-385), `reaching_tests` (432-449); `src/core/render.blood`
  `render_callers` (175-189), `render_grep` (275-284), `source_order` (93-103).
- What:
  - `grep`: hoist `low_needle = ascii_lower(needle)` out of file loop (currently recomputed per
    file); avoid `ascii_lower(f.text)` full-file copy and per-line `ascii_lower(lines[i])`; search
    bytes with `std.bytes.find` (SIMD) / case-fold helper; iterate lines with
    `std.bytes.next_line`/`std.text.lines` views instead of `f.text.split("\n")` Vec+clones;
    `def_at` currently scans all defs per hit O(hits×defs) — map `path→file_id` (store on Def) and
    per-file sorted def spans, binary search or sweep hits in line order; in `expand_text` same
    path→file lookup + line slice (avoid split whole file).
  - `caller_rows`: for each caller scans all `idx.sites` O(callers×sites); iterate sites once into a
    map/list keyed by caller, or store site lines per graph edge. `render_callers` loops `rows` for
    each ordered id O(rows²) and `join_lines` clones lines; sort rows directly and join.
  - `find_defs`: O(n) scan + qualified string until opt1; store `by_final` map in Index or sorted
    name index for O(log n)/hash lookups.
- Win: huge for `--grep`/`--expand`/`--callers` on large repos (current `grep` is O(files×bytes +
  hits×defs)); low cost on small ttfx. Risk: low (pure; test outputs). Keep `def_at` semantics (innermost
  def with line ≤ line ≤ end_line, prefer latest start, exclude field/variant).

**6. [P2] Render hot output with `std.bytes.Bytes` + no escape clones**
- Where: `src/core/render.blood`: `xml_escape` 6-27 (`return s.clone()` even when no escaping),
  `json_escape` 315-335 (allocates quoted string per attr), `fmt4` 69-75, `source_order` 93-103
  (clones `path`/`name` per row into `StrOrder`), `ranked_ids` 78-90 (sorts all n items via `Vec`
  even for top-k), `render_map`/`render_defs`/`render_callers`/etc row interpolation
  `"<s ... '${...}'>"` creates temporaries per attribute/row, `join_lines` 134-143 clones lines,
  `render_*_json` similarly builds via interpolation.
- What: use `std.bytes.Bytes.with_capacity(estimated)` and `push_str`/`push_bytes`/`push_u64`/
  `push_byte` (see `anomalyco/blood/docs/guide/perf.md:59`, `std/bytes.blood:43,632,1217,1304`);
  write XML/JSON escape directly into the output buffer taking `[u8]` (no intermediate clone/string);
  for numeric attrs use `push_u64`; avoid `fmt4` string creation by pushing fixed-point integer
  parts; sort only the top-k with a heap/partial selection or sort precomputed `(key,id)` `Copy`
  structs; `source_order` sort ids with comparator or precomputed sort keys rather than cloning
  path/name strings per row. (Note guide: sorting closures in `sort_by` don't capture; use a `Copy`
  key struct or index into an array with key structs.)
- Win: allocation/copy reduction proportional to output rows; meaningful for `--top-k=200`,
  `--grep`, `--expand`, JSON; small for top-k=5 (render not the 15 ms bottleneck there). Risk: low
  (byte-identical output tests); `Bytes` APIs need `push_str_range`/`push_u64` from `std.bytes`.

**7. [P2] `--for` lexical scoring: avoid per-query 4× lowercase per def; consider BM25/lexical-only**
- Where: `src/core/index.blood` `lexical_weights` (334-365: `ascii_lower` on name/path/doc/sig for every
  def on every query; substring `contains` over each; `query_terms` 303-320), `rank_for` (367-370,
  PPR 32 iterations).
- What: precompute lowercase `name_l`/`path_l` once per Def (or cache in Index), skip lowercase when
  raw field is empty, search with `[u8]` case-insensitive helper; tokenize doc/sig once into a
  compact term list or at least lowercase once per run. `--for` profile shows +5.7 K allocations
  (+2,079 from `ascii_case_str`) and extra ~1 ms; on large repos docs/sigs magnify this. If matching
  ripwire semantics, switch from substring×weights + PPR teleport to lexical BM25 lane over
  subtoken/body documents (BM25 k1=1.5 b=0.75) and drop PPR from `--for` (ripwire does NOT fuse
  PageRank for `--for`, `src/lexical.h:5-7`; `docs/ARCHITECTURE.md:517-519`). At minimum disclose our
  current "lexical×weights + PPR" difference.
- Win: 5–15% of `--for` on ttfx (more on doc-heavy corpora); BM25-only also avoids 32 PPR iterations;
  risk low-medium (ranking changes; tests assert widget_parser > unrelated; update expected order).

**8. [P3] Main/IO/crawl and build ergonomics**
- Where: `src/host/main.blood` `collect_files` (120-143: recursive `Fs.list` + `std.path.join` allocation
  per entry + stack of strs), sequential read loop (250-254, covered by #4), `parse_opts` (37-99:
  clones each argv string line 41, `find_eq` scans twice), `write_stdout` (one large string already
  good); `src/core/index.blood` `FileRec.lines` (computed but unused except stored; count already
  SIMD-ized in opt1), `count_lines` 61-70 (byte loop; opt1 uses `std.bytes.count_byte`).
- What: reuse path Bytes buffers / raw DirFd walker from `anomalyco/blood/pkg/walk`
  only if `.gitignore`/hidden-dir parity is wanted later; for M0/1 use `std.path.join` but avoid
  clones in `parse_opts`, use `find_sub_in`/slice; drop unused `FileRec.lines` or keep with `count_byte`.
  Do not add pkg/walk as a dep just for speed at 7 files; its value is ignore/raw-byte correctness.
- Win: small (<2–5%) for ttfx; helps monorepo crawl. Risk: low; pkg/walk adds dependency/API surface.

**9. [P3] Build/toolchain settings**
- Use `blood build bleedwire.main --release --lto thin -o target/bleedwire` (verified 455,736 B vs
  469,472 B; ~0–3% wall). `--opt 3` alone was byte-identical to default release. Try
  `--pgo generate` → merge `.profraw` with matching `llvm-profdata` (set `BLOOD_LLVM_BIN`) →
  `--pgo use=...`; `BLOOD_CPU=native` on shipping machine; never ship `--dev` (3× slower). Add
  `@budget(max_heap_allocs: N)` on private test wrappers for hot pure helpers (`lex`, `query_terms`,
  `narrow`) to lock in alloc budgets; use `blood profile --alloc` / `--against` to regression-test.
  Care: `@budget` stops inlining; only on test wrappers (`docs/guide/perf.md:44`; `std/worklist_tests.blood`
  examples). `blood test` default deterministic services; parallel code needs `provide { std.tasks.Tasks = std.tasks.PoolTasks }`
  or deterministic layer in tests (`apps/blood-loc/loc_tests.blood` provides `std.tasks.PoolTasks`).

### B.4 Blood 0.0.25 performance features/idioms confirmed from the repo

Verified by compiling/running probe in `experiment/research-b/probe` and experiments:

- **`str` is 24 B with ≤23 B inline**; `let bs: [u8] = s` auto-borrow view; use `[u8]` indexing and
  `std.bytes.*` rather than repeated `s.byte(i)` on an owned `str` (`docs/guide/bytes.md:5-24`,
  `docs/guide/perf.md:60`).
- **Vec**: `Vec.with_capacity<T>(n)`, `Vec.reserve(spare)`, `Vec.clear()` keeps capacity,
  `Vec.get_view`, `Vec.sort_by` (no-capture closures; for keys use `sort_by_key` in `std/sort.blood`
  with a key fn), `Vec.with_capacity_u8`, `Vec.push_bytes`; nested `v[i].push(x)` on
  `Vec<Vec<T>>` **works in 0.0.25** (probe verified) — the current code's
  `out_adj[r.from].clone()` replace dance is unnecessary. `Vec.get(i)` clones; `v[i]` borrows
  (`docs/guide/perf.md:56`, `std/vec.blood:170-186,465,680,779`).
- **Map**: `std.Map` is SIMD Swiss-table (groups of 16). `lookup_str` **clones the value**; use
  `get_view_str` to borrow, `index_of_str` to find an entry index (fails `NotFound`), `push_at(mut m,
  i, item)` to append into a stored `Vec<T>` in place, `insert_str_view(view, val)` to insert without
  key clone on miss, `with_capacity`, `update_or_insert_str` (one probe, view key, zero alloc on hit;
  its generic fail type was awkward to infer in a first probe), `Map.push_entry`. This is the basis
  of the opt1 `map_push` fix (`std/map/ops.blood:147-165`, `std/map/table.blood:389-460`,
  `std/map/writes.blood:350-430`).
- **Output buffers**: `std.bytes.Bytes` with `with_capacity`, `push_byte`, `push_bytes`,
  `push_str`, `push_str_range`, `push_u64`, `write_spare` (append without zero-fill), `into_str`
  (validate+transfer no copy), `next_line`, `find`, `find_byte`, `count_byte` (SIMD). Idiom from
  `pkg/walk/walk.blood` lower_ascii_into (clear + push_bytes + SIMD in-place lowercase via
  `std.simd.u8x32.to_ascii_lower`) and `blood-loc` output buffer reuse
  (`docs/guide/perf.md:59`, `std/bytes.blood:43,632,1217,1304,2723`, `docs/guide/bytes.md:16-24`).
- **SIMD/SWAR**: `std.simd.u8x32.load/splat/bitmask`, `load_u64_le`, `mask64*`, `find_byte2/3`,
  overlapping tail loads; see `apps/bgrep/prefilter.blood:57-120,156-231`,
  `apps/bgrep/search/literal.blood:25-84`, `apps/blood-loc/scan.blood:436-570`. Use `@inline`/
  `@inline(always)`/`@cold` and `@overflow(wrap)` on bit-twiddling helpers
  (`apps/blood-loc/scan.blood:158-171`; `docs/guide/perf.md:47-52`). `u8x32` preferred on x86-64-v3.
- **`std.tasks` (0.0.25)**: `par_map(items, f)` preserves order, writes results into one heap block,
  closure captures only shareable values & reaches shareable services (`std.sys.Fs`, `Stdio`,
  `Libc`, `Tasks`); `par_for`, `run_workers(n, f)`, `par_map_dynamic(items, chunk_len, f)`,
  `par_for_chunks_mut`; `Tasks.width()`; `scope`/`fork`/`Task.join_ok`. Needs `std.tasks.Tasks` in
  `needs`, `provide { std.tasks.Tasks = std.tasks.PoolTasks }`, `.Scheduler` cap in `package.blood`;
  `BLOOD_THREADS` sets width 1..4096; `Tasks.Deterministic` for tests; native 8 MiB stacks; max 64
  run chunks. `par_map` signature/notes `std/tasks.blood:2590-2720`, `run_workers:2810-2870`,
  `par_map_dynamic:3049`, `par_for_chunks_mut:2976`; guide `docs/guide/concurrency.md`. Idioms:
  `apps/blood-loc/workers.blood:1-6,360-380` (per-worker buffers + `run_workers` + merge);
  `apps/bgrep/walk/workers.blood:1-65,601`, `apps/bgrep/walk/par_sched.blood:781`,
  `apps/bgrep/file/pread_par.blood:171` (work-splitting + warm buffers); `pkg/walk/par_walk.blood`
  (shared immutable ignore snapshots; `std.sync.Mutex/Atomic`/`Shared` for shared mutable state).
  Old 0.0.25 caution: closures are inline; `for x in move xs` only on owned values/`move` params
  (compiler error otherwise); moving fields out of borrowed `Vec` elements is rejected (`view_escapes`),
  consume owned `Vec` with `for x in move v` and destructure `let S { a, b } = move s`.
- **Alloc discipline / budgets**: `@budget(max_steps:…, max_heap_allocs:…, max_buffer_copies:…)`
  works on private test wrappers (runtime traps `heap_budget_exceeded` etc; stops inlining; use on
  wrapper not hot leaf) — `docs/guide/perf.md:42-45`, `docs/guide/traps.md:23`,
  `std/worklist_tests.blood:4`, `std/vec_tests.blood:82-98`. `std.perf.now_ns`, `heap_allocs()`,
  `buffer_copies()`, `black_box` + `blood profile --alloc/--against` for regression measurement.
- **Blood build**: default `build` is optimized; `--dev` 3× slower; `--release --lto thin` with
  `BLOOD_CC` clang wrapper + lld; `--opt 3` same codegen; `--pgo generate/use=PATH` available;
  `--target`/WASM; `BLOOD_CPU` (default x86-64-v3). Release keeps overflow checks (guide perf.md:36).

### B.5 What I would do next (cheap M0→M1 sequence)

1. Apply opt1 patch to `local/bleedwire` (semantics-preserving, tests + output diff);
   keep `build` move API or add a wrapper to avoid breaking external callers/tests.
2. Add `std.tasks` parallel read+parse behind a small-corpus serial threshold (branch-protected);
   add `.Scheduler` to `package.blood` caps and test with both `PoolTasks` and `Deterministic`.
3. Fix `grep`/`expand`/`caller_rows`/`find_defs` algorithmic paths (low risk, directly improves
   answer verbs).
4. Decide on ambiguity semantics (weight 1/k vs candidate cap) and implement weighted/CSR graph
   before any large-corpus performance target; disclose `amb=` per symbol and add a `--max-candidates`
   style cap if desired. This is the only change that tames 15M-edge stress beyond opt1's 7.9×.
5. Compact `Tok` + Bytes renderer in a follow-up (both mechanical, measurable with `blood profile
   --alloc` and `--budget` tests). Add `est_tokens`/`next=`/`counts_floor` legend consistency while
   touching renderers.

### B.6 Bench artifacts produced

- `experiment/research-b/bench/` pristine copy of current bleedwire; `target/bleedwire`
  (default build), `bleedwire-release` (pre-existing copy), `bw-lto`, `bw-o3`, `bw-o3-lto`, `bw-dev`.
- `experiment/research-b/bench-opt/` opt1/opt2 experiment tree (source currently has opt2
  token-reuse edit; `target/bw-opt1` and `target/bw-opt2` preserved; diff vs `bench` shows exact
  changes). Original `local/bleedwire` untouched.
- `experiment/research-b/bench-par/` parallel read+parse experiment (`target/bw-par`),
  `package.blood` has `.Scheduler` cap, `src/core/index.blood` has `ParsedFile`/`build_parsed`.
- `experiment/research-b/probe/` small Blood syntax/ownership probes used to verify
  `Vec<Vec>::push`, `Map` view APIs, `[u8]` views.
