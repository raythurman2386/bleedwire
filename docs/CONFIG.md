# Configuration and knobs

This page separates what the **current** `0.1.0` binary reads (CLI flags, a small set of
environment variables for the parse cache) from what is **planned** in
[ROADMAP.md](ROADMAP.md). Planned items are listed only so they are not mistaken for existing
features.

## Current runtime configuration

- **Project config file (`.bleedwirerc`):** When a `.bleedwirerc` file exists in the crawl root
  (unless `--no-config` is passed), bleedwire loads default options (`exclude`, `max-tokens`,
  `max-file-size`, `top-k`, `depth`, `max-bytes`, `no-ignore`, `no-cache`, `quality-preset`,
  `quality-cut`, `docs-dir`, `cache-max-bytes`, `cache-max-entries`; `#` comments and quoted
  values supported). Explicit CLI flags always override `.bleedwirerc`.
- **Runtime environment variables (cache only):**

| Variable | Effect |
| --- | --- |
| `BLEEDWIRE_CACHE_DIR` | Cache root when non-empty (highest env priority). |
| `XDG_CACHE_HOME` | If `BLEEDWIRE_CACHE_DIR` is empty, cache root becomes `$XDG_CACHE_HOME/bleedwire`. |
| `HOME` | If both above are empty, cache root becomes `$HOME/.cache/bleedwire`. |
| `BLEEDWIRE_NO_CACHE` | If non-empty and not `"0"`, disables the **default** cache. Empty or `"0"` leaves it enabled. An explicit `--cache=DIR` still enables caching. |

  Cache enabling precedence in `run_cli_with_cache`: (1) `--no-cache` disables; (2) else
  `--cache=DIR` uses `DIR` (even if `BLEEDWIRE_NO_CACHE` is set); (3) else the env/default root
  above unless `BLEEDWIRE_NO_CACHE` disables it; (4) if no root resolves, cache is disabled.
  `src/core/manifest.blood` parses `package.blood`/`workspace.blood` manifests, the cache
  root/resolution code lives in `src/host/cache_io.blood`, and `src/host/history.blood` runs
  `git`; no other environment variables are read.
- **No source writes outside explicit requests.** Edit verbs write indexed source files only
  with `--apply`; `--quality-snapshot=FILE` always writes the caller-named file (no `--apply`);
  the cache writes only under its resolved cache root (or `--cache=DIR`).

### Cache behavior

- **Default on when resolvable:** with `HOME` set, runs use `$HOME/.cache/bleedwire` unless
  disabled. Pass `--no-cache` or set `BLEEDWIRE_NO_CACHE=1` for cache-free runs.
- **What is cached (two tiers):**
  1. **Tier 1 — Corpus manifest/graph cache:** `<root>/v1/graph/<first 2 hex>/<64 hex>.gcache`
     (format `v1`), keyed by BLAKE3 over format version, parser mode
     (`exact-first+m0-fallback/v4`), and sorted `(path, blake3(text))` of all manifests and source
     files. Serializes `Index` with bit-exact `f64` (`to_bits`/`from_bits`) and re-attaches source
     text on decode.
  2. **Tier 2 — Per-file parse cache:** `<root>/v1/parse/<first 2 hex>/<64 hex>.cache` (format
     `v1`), keyed by BLAKE3 over format version, parser mode (`exact-first+m0-fallback/v4`),
     source path, and source content. Cache misses are parsed in parallel via `std.tasks.par_map`
     (`PoolTasks`) in deterministic order.
- **Format and safety:** magic `bleedwire.parse-cache/v1\n`, strict length-prefixed UTF-8
  text encoding with bounded item counts (`CACHE_MAX_ITEMS = 1,000,000`); a decoder rejects
  bad magic, truncation, trailing bytes, malformed numbers/lengths/bools/counts, and semantic
  inconsistencies such as an out-of-range `Ref.from` or inconsistent line/span ranges. A cached
  `Def.path` that disagrees with the requested source path is also rejected. Corrupt, invalid,
  or unreadable entries return `None`, count as `load_errors`, are reparsed, and are rewritten
  (self-heal). Stores are best-effort atomic writes (`Fs.write_atomic`) after
  `make_dir_all`; write failures silently leave the cache entry absent.
- **Stats:** `--cache-stats` writes one line to stderr after loading:
  `bleedwire: cache enabled=1 hits=<n> misses=<n> stores=<n> load_errors=<n> evicted=<n>`
  (`enabled=0` when disabled). `hits + misses` covers non-manifest source files when a cache
  root is active; manifests and excluded/skipped files are not counted; `evicted` counts files
  removed by `--cache-max-bytes`/`--cache-max-entries` during that run.
- **Determinism:** cached runs and `--no-cache` runs produce byte-identical stdout.
- **Pruning and limits:** `--cache-prune` removes only `<cache_root>/v1` (both `graph/` and
  `parse/`) and reports removed files. `--cache-max-bytes=N` and `--cache-max-entries=N` enforce
  caps under `<cache_root>/v1` after cache load/store by evicting oldest-mtime entries first
  (path tie-break); `0` disables the corresponding cap. `v1` entries from a different parser mode
  simply become misses.

### CLI knobs

| Knob | Default | Notes |
| --- | --- | --- |
| `PATH` | `.` | Last bare argument; directory or single `.blood` file. |
| `--exclude=SUBSTR` | none | Repeatable; substring of full path or exact basename; applied to dirs and files during crawl. |
| `--top-k=N` | `200` | Map rows; `200` also acts as the unset sentinel for `--for` (25), `--exemplar` (10), `--hotspots`/`--cochange` (20), `--explain-rank` (10); `--recall`/`--lego` map 200→0→renderer default 10. |
| `--depth=N` | `64` | `--impact` depth; `--detail` level (sentinel `64` → level `1`; `0`/`1`/`2`). |
| `--max-bytes=N` | `0` → `16000` | `--pack-task` v2 byte budget (`0` = default 16000). |
| `--max-tokens=N` | `0` (off) | Universal row-level budget for single-shot query verbs: byte ceiling `floor(N*23/10)`, whole-row omission, metadata `est_tokens`/`max_tokens`/`fit_bytes`/`shown`/`withheld`/`total`/`over_ceiling`; exit `3` when rows withheld or `over_ceiling='1'`. Ignored by `--pack-task`/`--batch`; MCP tools take per-call `max_tokens`. |
| `--offset=N` | `0` | Row offset for universal pagination. |
| `--limit=N` | `0` (all) | Row limit for universal pagination. |
| `--max-file-size=N` | `0` (unlimited) | Skip source files larger than N bytes (`too-large`); manifests still load. |
| `--no-ignore` | off | Disable root/per-directory `.gitignore` and `.ignore` filtering in the crawl. |
| `--cache-prune` | off | Remove only `<cache_root>/v1` and report counts (`bleedwire.cache-prune/v1`). |
| `--cache-max-bytes=N` | `0` (off) | Evict oldest-mtime entries under `<cache_root>/v1` until total bytes <= N. |
| `--cache-max-entries=N` | `0` (off) | Evict entries until at most N cache files remain under `<cache_root>/v1`. |
| `--all-reaching` | off | `--test-gate` planner: transitive reverse-call reachability in addition to sibling tests. |
| `--docs-dir=DIR` | none | `--recall` corpus root for `.md`/`.txt`/`.markdown` files. |
| `--cache=DIR` | env default | Parse-cache root; non-empty required; explicit flag overrides default and `BLEEDWIRE_NO_CACHE`. |
| `--no-cache` | off | Disable cache (overrides `--cache` and env). |
| `--cache-stats` | off | Stderr cache counters. |
| `--json` / `--json-output` | off | JSON mirror. |
| `--apply` / `--dry-run` | dry-run | Last flag wins; only edit verbs use `--apply`. |
| `--force` | off | Only `--safe-delete` uses it (skip direct-caller refusal). |
| `--verify[=parse\|check\|test\|all]` | `parse` | With `--apply`, post-write content/parse check and optional `blood check`/`blood test` gates (`write-verify-failed` on failure). |
| `--edit-payload=FILE\|-` | none | Payload source for edit verbs; `-` reads stdin; missing/unreadable file → `missing-payload` (not empty). |
| `--batch=FILE` | none | Batch query file; overrides query mode after index load. |
| `--mcp` | off | Serve MCP over stdio; overrides batch/query mode after index load (`--skipped` returns first). |

Invalid/missing numeric values silently fall back to the knob's default; unknown flags exit
`2`; empty `--batch=`/`--cache=` exit `2`.

## Hard-coded crawl and analysis constants

Compiled in and not configurable in `0.1.0` (source in parentheses):

- Only files ending `.blood` are indexed (`src/host/crawl.blood`). Manifests (`package.blood`,
  `workspace.blood`) are read as data and contribute no symbols; root workspace members scope
  the crawl, and package/workspace manifests drive ownership/dependency tiers.
- Default crawl skips hidden dirs plus `target`, `build`, `dist`, `out` (`build`),
  `node_modules`/`vendor` (`vendor`), `__pycache__` (`cache`); root `workspace.blood` can
  include explicit `vendor/...` members. `.gitignore` and `.ignore` rules (including backslash
  escapes) are honored unless `--no-ignore` (`ignored` reason); non-member files are
  `non-member`, oversized sources `too-large`, unreadable/UTF-8 failures `unreadable` (all
  disclosed by `--skipped`). Max file size is `--max-file-size=N`.
- Resolution: tiered heuristic (same file → namespace → owner type → package/workspace →
  all), candidate fan-out cap `MAX_FANOUT = 16` (`capped=` disclosure), weighted edges
  (`weight = 1/limit` for multi-candidate refs, provenance `call`/`dot`/`final-segment`/`impl`/
  `split`). PageRank damping `0.85`, `32` fixed iterations, weighted outgoing edges
  (`src/core/index.blood`).
- `--path`/`--connect`/`graph-query path` search budget: `200000` popped nodes
  (`src/core/query.blood`, `src/core/insights.blood`).
- History: churn/hotspots scan at most `500` commits; co-change at most `300`; owners show
  top `10` authors; PR risk thresholds `churn >= 100`, `commits >= 10`, `callers >= 5`
  (`src/host/history.blood`). `--pr-context` rejects empty or leading-`-` bases.
- Pack-task: CLI `--pack-task` uses the v2 quota bundle with default `16000` bytes and quotas
  sigs 45% / callers 20% / tests 8% / bodies 25% / envelope reserve 2% (`src/core/budget.blood`).
  Classic pack-task (batch `pack-task`, MCP `bleedwire_pack_task`) defaults to `12000`
  (`src/core/query.blood`). Token estimate is `bytes * 10 / 23`.
- Shaping/analysis defaults: `--clones` min body lines `4`; `--pack-signatures` top-k `50`;
  `--slice` shows at most `120` matching lines; `--recall`/`--lego` default `10` rows;
  `--explain-rank` default top-k `10`; edit diff preview cap `80` changed lines (`EV_DIFF_MAX_LINES`).
- Cache: format `v1`, parser mode `exact-first+m0-fallback/v4`, max decoded items `1,000,000`
  (parse) / `2,000,000` (graph) (`src/core/cache.blood`, `src/core/graph_cache.blood`; filesystem
  I/O, parallel parse, and environment root in `src/host/cache_io.blood`).
- MCP maximum inbound line: `4194304` bytes (4 MiB) (`src/mcp/server.blood`).
- Quality snapshot schema `bleedwire.quality/v1` (version `1`); delta schema
  `bleedwire.quality-delta/v1` (`src/core/quality.blood`).

## Git path expectations

History verbs (`--hotspots`, `--cochange`, `--owners`, `--pr-context`) and `--doctor`'s
`git_available` check invoke `git` from `PATH` with `git -C <PATH> ...`:

- Run bleedwire from the repository root or pass any subdirectory/absolute root as `PATH`;
  history converts git repo-relative paths to the crawler's indexed path spelling (and back to
  `:(top,literal)` pathspecs for `--cochange`/`--owners`).
- `--cochange=PATH` and `--owners=PATH` accept indexed path spellings (and legacy repo-relative
  paths); `--pr-context` matches changed files in the crawl subtree.
- `--hotspots` checks `git rev-parse --show-toplevel` from `PATH` (falling back to its parent
  when `PATH` is a file) before running `git log`.
- `--pr-context=BASE`: empty or leading-`-` base is refused with `invalid-base` (exit `1`);
  otherwise git runs `diff --name-only BASE...HEAD` with fallback `diff --name-only BASE`.
- Missing git or failed git commands render deterministic error answers and exit `1`; git
  inherits the caller's environment and user/system git configuration.

## Build, test, and CI environment (tooling, not runtime)

- `BLOOD_CC`: C compiler used by the Blood toolchain when building (locally `clang`).
- `BLOOD_NO_VERDICT_CACHE=1`: forces fresh `blood test` execution by disabling the Blood test
  verdict cache.
- `BLOOD_VERSION` (`0.0.30`) and `BLOOD_REPO` (`anomalyco/blood`): pinned in
  `.github/workflows/ci.yml` for installing the Blood toolchain.
- `BIN`: override the binary path for `scripts/ci-smoke.sh` (default `target/bleedwire`).

## Planned config and env (not implemented)

From `docs/ROADMAP.md`; none of these exist or have any effect today:

- Further `BLEEDWIRE_*` knobs beyond cache env vars.
- `--doctor` toolchain/cache/parser-vendor diagnostics beyond index/git.
- `--mcp-tools` profiles, shell completions, and an HTTP MCP transport.
