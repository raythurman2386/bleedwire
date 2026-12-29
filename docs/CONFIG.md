# Configuration and knobs

This page separates what the **current** `0.1.0` binary reads (CLI flags, a small set of
environment variables for the parse cache) from what is **planned** in
[ROADMAP.md](ROADMAP.md). Planned items are listed only so they are not mistaken for existing
features.

## Current runtime configuration

- **No config file.** There is no `.bleedwirerc`, `bleedwire.toml`, or package-level bleedwire
  config read by the binary.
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
- **What is cached:** per-file parse results only (`Parsed`: namespace, exact flag, defs with
  spans/docs/sigs/attrs, refs). Cache key is BLAKE3 over format version, parser mode
  (`exact-first+m0-fallback`), source path, and source content (length-prefixed). Layout:
  `<root>/v1/parse/<first 2 hex>/<64 hex>.cache`. `package.blood` / `workspace.blood`
  manifests are read by the manifest reader each run and never stored in the parse cache;
graph/resolution/rank results are never cached.
- **Format and safety:** magic `bleedwire.parse-cache/v1\n`, strict length-prefixed UTF-8
  text encoding with bounded item counts (`CACHE_MAX_ITEMS = 1,000,000`); a decoder rejects
  bad magic, truncation, trailing bytes, malformed numbers/lengths/bools/counts. Corrupt or
  unreadable entries return `None`, count as `load_errors`, are reparsed, and are rewritten
  (self-heal). Stores are best-effort atomic writes (`Fs.write_atomic`) after
  `make_dir_all`; write failures silently leave the cache entry absent.
- **Stats:** `--cache-stats` writes one line to stderr after loading:
  `bleedwire: cache enabled=1 hits=<n> misses=<n> stores=<n> load_errors=<n>`
  (`enabled=0` when disabled). `hits + misses` covers non-manifest source files when a cache
  root is active; manifests and excluded/skipped files are not counted.
- **Determinism:** cached runs and `--no-cache` runs produce byte-identical stdout.
- **No pruning or parallel parse yet:** old entries accumulate under the cache root until
  removed manually; there is no `--cache-prune`, size limit, manifest/graph cache, or parallel
  crawler. `v1` entries from a different format version/parser mode simply become misses.

### CLI knobs

| Knob | Default | Notes |
| --- | --- | --- |
| `PATH` | `.` | Last bare argument; directory or single `.blood` file. |
| `--exclude=SUBSTR` | none | Repeatable; substring of full path or exact basename; applied to dirs and files during crawl. |
| `--top-k=N` | `200` | Map rows; `200` also acts as the unset sentinel for `--for` (25), `--exemplar` (10), `--hotspots`/`--cochange` (20), `--explain-rank` (10); `--recall`/`--lego` map 200→0→renderer default 10. |
| `--depth=N` | `64` | `--impact` depth; `--detail` level (sentinel `64` → level `1`; `0`/`1`/`2`). |
| `--max-bytes=N` | `0` → `16000` | `--pack-task` v2 byte budget (`0` = default 16000). |
| `--max-tokens=N` | `0` (off) | Shapes `map` and `--for` only: byte ceiling `floor(N*23/10)`, whole-row omission; exit `3` when rows withheld or `over_ceiling='1'`. Ignored by other modes/`--pack-task`/`--batch`/`--mcp`. |
| `--all-reaching` | off | `--test-gate` planner: transitive reverse-call reachability in addition to sibling tests. |
| `--docs-dir=DIR` | none | `--recall` corpus root for `.md`/`.txt`/`.markdown` files. |
| `--cache=DIR` | env default | Parse-cache root; non-empty required; explicit flag overrides default and `BLEEDWIRE_NO_CACHE`. |
| `--no-cache` | off | Disable cache (overrides `--cache` and env). |
| `--cache-stats` | off | Stderr cache counters. |
| `--json` / `--json-output` | off | JSON mirror. |
| `--apply` / `--dry-run` | dry-run | Last flag wins; only edit verbs use `--apply`. |
| `--force` | off | Only `--safe-delete` uses it (skip direct-caller refusal). |
| `--edit-payload=FILE\|-` | none | Payload source for edit verbs; `-` reads stdin; missing/unreadable file → `missing-payload` (not empty). |
| `--batch=FILE` | none | Batch query file; overrides query mode after index load. |
| `--mcp` | off | Serve MCP over stdio; overrides batch/query mode after index load (`--skipped` returns first). |

Invalid/missing numeric values silently fall back to the knob's default; unknown flags exit
`2`; empty `--batch=`/`--cache=` exit `2`.

## Hard-coded crawl and analysis constants

Compiled in and not configurable in `0.1.0` (source in parentheses):

- Only files ending `.blood` are indexed (`src/host/crawl.blood`). Manifests (`package.blood`,
  `workspace.blood`) are read as data and contribute no symbols; the package/workspace
  manifests declare the workspace members and capabilities.
- Skipped directory names: any starting with `.`, plus `target`, `build`, `dist`, `out`
  (`build` reason), `node_modules`, `vendor` (`vendor`), `__pycache__` (`cache`)
  (`src/host/crawl.blood`). There is no `.gitignore`/`.ignore` parsing and no opt-out flag yet.
  Unreadable/invalid-UTF-8 source files are skipped with reason `unreadable` and disclosed by
  `--skipped`.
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
- Cache: format `v1`, parser mode `exact-first+m0-fallback`, max decoded items `1,000,000`
  (`src/core/cache.blood`; filesystem I/O and environment root in `src/host/cache_io.blood`).
- MCP maximum inbound line: `4194304` bytes (4 MiB) (`src/mcp/server.blood`).
- Quality snapshot schema `bleedwire.quality/v1` (version `1`); delta schema
  `bleedwire.quality-delta/v1` (`src/core/quality.blood`).

## Git path expectations

History verbs (`--hotspots`, `--cochange`, `--owners`, `--pr-context`) and `--doctor`'s
`git_available` check invoke `git` from `PATH` with `git -C <PATH> ...`:

- Run bleedwire from the repository root or pass the repository root as `PATH`. Indexed file
  paths are crawl paths relative to `PATH`; `--pr-context` matches git's repo-relative changed
  paths against those indexed paths, so a subdirectory `PATH` only matches files beneath it.
- `--cochange=PATH` and `--owners=PATH` expect repo-relative paths (passed to git after `--`).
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
- `BLOOD_VERSION` (`0.0.25`) and `BLOOD_REPO` (`anomalyco/blood`): pinned in
  `.github/workflows/ci.yml` for installing the Blood toolchain.
- `BIN`: override the binary path for `scripts/ci-smoke.sh` (default `target/bleedwire`).

## Planned config and env (not implemented)

From `docs/ROADMAP.md`; none of these exist or have any effect today:

- `.bleedwirerc` project config (excludes, defaults), further `BLEEDWIRE_*` knobs.
- Cache manifest/graph hash, prune/limit command, cache size cap, parallel parse
  (`std.tasks`), and cold/warm perf gates.
- `.gitignore`/`.ignore` ingestion with `--no-ignore`; explicit `--max-file-size`,
  `--max-memory`/deadline; `--doctor` toolchain/cache/parser-vendor checks.
- `--wrap=AGENT` config recipes, `--mcp-tools` profiles, `--help-task`, shell completions,
  post-apply `blood check` verification, and an HTTP MCP transport.
