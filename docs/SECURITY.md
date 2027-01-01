# Security and threat model

This document describes what bleedwire 0.1.0 does and does not guarantee when pointed at a
repository, driven by a CLI caller, or exposed to an MCP client over stdio. It describes the
current code, not the roadmap.

## Scope and trust boundaries

- **Assets:** source text read from `.blood` files and manifests, the parse cache under the
  user's cache root, optional input files (payload, batch, trace, baseline, arch/rule files),
  and files writeable by the invoking user.
- **Trusted:** the human/agent invoking the CLI, the MCP client process, the `git` executable
  resolved from `PATH`, and the Blood toolchain used to build the binary.
- **Untrusted:** contents of `.blood`/manifest files and docs scanned by `--recall`, arbitrary
  files passed to `--edit-payload`, `--batch`, `--from-trace`, `--quality-delta`, `--arch`,
  `--docs-dir`, all cache entries, and all JSON-RPC input sent to `--mcp`.
- **Deployment:** a single local process. There is no server socket, daemon, listener, or
  remote/HTTP transport.

## Guarantees

- **Read-only by default.** Query, navigation, report, analysis, history, quality snapshot,
  batch, and MCP paths never modify indexed source files. Source files are written only by
  edit verbs (`--replace-symbol-body`, `--insert-before-symbol`, `--insert-after-symbol`,
  `--safe-delete`) and only when `--apply` is given and validation accepts the result.
  Explicit caller-named non-source writes: `--quality-snapshot=FILE` writes the snapshot file
  without `--apply`; the parse cache writes under its cache root (or `--cache=DIR`) unless
  disabled. Caller-named inputs (`--batch`, `--edit-payload`, `--from-trace`,
  `--quality-delta`, `--arch`, `--docs-dir`) are read.
- **No network, telemetry, or daemon.** The bleedwire source uses only filesystem, stdio,
  `std.sys.Env` for the documented cache variables (`BLEEDWIRE_CACHE_DIR`,
  `XDG_CACHE_HOME`, `HOME`, `BLEEDWIRE_NO_CACHE`), and process calls for `git` (history/doctor),
  `--run-trace=CMD`, and `--verify=check|test|all` (`blood`). It makes no network connections,
  opens no listening sockets, starts no background service, and has no update check or
  telemetry.
- **MCP server is read-only.** `--mcp` exposes 42 read-only query/analysis tools over an index
  built once at startup (including read-only `bleedwire_edit_check_strong`,
  `bleedwire_edit_safety`, `bleedwire_quality_snapshot`, `bleedwire_quality_delta`, and
  startup-context `bleedwire_skipped` / `bleedwire_doctor`). Edit verbs, file-writing
  `--quality-snapshot`, `--batch`, cache controls, and git history verbs are not reachable
  through MCP; `bleedwire.mcp` stays `caps: [.Stdio]` and receives skipped/root/git-available
  metadata from the host at startup. `tools/list` cursor/limit pagination and universal
  `offset`/`limit`/`max_tokens` tool shaping do not write files. Protocol errors and tool
  errors never write files.
- **Output validity.** JSON escapes all C0 controls as `\u00XX`; XML replaces XML-1.0-illegal
  C0 controls deterministically with `?`, so indexed source text cannot produce malformed
  JSON or XML (or MCP JSON-RPC frames).
- **Bounded MCP framing.** Newline-delimited JSON-RPC 2.0 on stdin/stdout with a default
  maximum inbound line of 4 MiB (`MCP_MAX_LINE = 4194304`, excluding the newline). An
  oversized line is discarded through the next newline and answered with a JSON-RPC `-32600`
  error (`id: null`). Invalid UTF-8 lines get `-32700`; malformed JSON gets `-32700`; invalid
  requests get `-32600`; unknown methods get `-32601`. Responses go to stdout only; cache
  stats/startup errors go to stderr.
- **No raw output truncation.** `--max-tokens` on any query verb omits whole rows and emits a
  complete bounded XML/JSON envelope with `withheld`/`over_ceiling` disclosed (plain-text
  fallback prefixes a shaped header and whole lines); it is never a byte cut. `--offset`/
  `--limit` page the same whole rows. `--pack-task` keeps its own byte budget and emits a
  complete envelope or marker-only `over_ceiling='1'` document; `--batch` ignores shaping.
- **Deterministic error answers.** Missing git, failed git commands, invalid `--pr-context`
  base, missing definitions, unreadable index roots, corrupted cache entries (self-healed),
  and refused edits produce structured XML/JSON error blocks and non-zero exit codes rather
  than trapping.

## Parse cache: security and privacy

- **Location:** cache is enabled by default when a root is resolvable:
  `BLEEDWIRE_CACHE_DIR` → `$XDG_CACHE_HOME/bleedwire` → `$HOME/.cache/bleedwire`. `--cache=DIR`
  overrides the root (even when `BLEEDWIRE_NO_CACHE` is set); `--no-cache` disables cache
  reads and writes entirely. `--cache-stats` reports counters to stderr.
- **What is stored:** per-file parsed metadata only (`Parsed`: namespace, exact flag, defs
  with names/kinds/docs/signatures/attrs, refs with names/receivers/qualifiers) under
  `<root>/v1/parse/<2hex>/<64hex>.cache`. Source file bodies are not stored, but signatures,
  doc comments, symbol names, and structure are derived from source and may be sensitive.
  Manifests are never cached; graph/resolution/rank state is never cached.
- **Key:** BLAKE3 over format version, parser mode, path, and full source content
  (length-prefixed). Changing content, path, format version, or parser mode misses rather
  than reuses stale data. Paths are part of the key, not used as cache filenames.
- **Integrity and self-heal:** entries use a strict length-prefixed text encoding with magic
  `bleedwire.parse-cache/v1\n`, exact end-of-input check, bounded lengths and item counts
  (`CACHE_MAX_ITEMS = 1,000,000`), strict numeric/bool validation, and semantic validation
  (`Ref.from < defs.len()`, line/span consistency, cached `Def.path` matches the requested
  source path). A corrupt, truncated,
  oversized, or unreadable entry is ignored (`load_errors`), the file is reparsed, and the
  entry is rewritten. Cache contents are data only; nothing from a cache file is executed or
  interpreted as a path/command. Writes are best-effort atomic (`Fs.write_atomic` after
  `make_dir_all`); failures silently leave the entry absent.
- **Permissions and placement:** cache directories/files are created with the process umask
  and no special hardening. Do not point `--cache` at a world-readable/shared directory if
  source metadata is sensitive. `--cache-prune` removes only `<cache_root>/v1`;
  `--cache-max-bytes`/`--cache-max-entries` evict oldest-mtime files only inside that same
  `<cache_root>/v1` tree (they do not walk elsewhere). There is no manifest/graph cache or
  parallel parse yet. `--no-cache` makes runs independent of cache contents and writes nothing.

## Edit safety

- **Explicit apply required.** Edit verbs are dry-run by default and return the proposed
  `new_text`; `--apply` is required to write source. `--dry-run` clears
  `--apply` (last flag wins).
- **Validated before write.** Every edit plan is checked by parsing the complete resulting
  file with the exact Blood parser before output/write. If parsing rejects the result, the
  verb emits `error='parse-rejected'` with `detail` and a diff preview (capped at 80 changed
  lines) and exits `1`; no write occurs even with `--apply`. Pre-write validation is
  **syntax-only** — no type check or compiler run; `--edit-check` reports call-site arity
  mismatches (`arity_checked`/`incompatible`) and, in a git checkout, HEAD contract changes
  (`git show HEAD:<path>`). `--verify=check|test|all` additionally runs `blood check`/
  `blood test` against the written file from the crawl root after writing (see below).
- **Span/line containment.** When the target has a valid exact byte span, edits splice bytes
  at the target's source-line span, preserving bytes outside it and the file's CRLF/LF
  convention; otherwise a line-range planner is used. The written path is the indexed path of
  the matched definition (`defs[id].path`) from crawling `PATH`; symbol names are matched
  against the in-memory index and never used as filesystem paths. `PATH` itself is
  caller-controlled (parent directory, symlink, or `..` is followed as the OS resolves it);
  the edit layer does not re-canonicalize or reject paths outside an explicit workspace root.
- **Single target.** Any edit verb requires exactly one matching definition (multiple matches
  → `ambiguous-target`, exit `1`). `--safe-delete` refuses with `has-callers` when the target
  has direct callers unless `--force` is passed.
- **Payload refusal.** `--edit-payload=FILE` reads `FILE` through a fallible reader; a
  missing, unreadable, or invalid-UTF-8 file refuses with `error='missing-payload'` (exit `1`)
  instead of substituting an empty payload. An existing empty file is a valid empty payload
  (for replace, that plans removal of the target's lines and is still parse-validated).
  `--edit-payload=-` reads all of stdin.
- **Atomic write with stale, symlink, git, and rollback guards.** Before writing, `--apply`
  refuses symlink targets (`lstat` → `symlink-target`), refuses dirty/untracked git targets
  unless `--force`, re-reads the target and refuses `stale-file` (exit `1`) if missing or changed
  since indexing, then rewrites the whole file atomically via `std.sys.Fs.write_atomic` (temp
  sibling + rename). `--verify` re-reads the written file and checks exact content; bare
  `--verify`/`--verify=parse` also requires exact-parser acceptance, `--verify=check` runs
  `blood check <path>`, `--verify=test` runs `blood test <path>`, and `--verify=all` runs all
  three. If `--verify` fails, bleedwire rolls back the file to its pre-edit bytes and emits
  `write-verify-failed`. The `blood` executable is resolved from `PATH` with argv only and the
  caller's environment; treat it as trusted input. There is no multi-file transaction lock.
- **Unconfined output path.** `--quality-snapshot=FILE` writes to any path the user can write,
  without `--apply` or containment checks.

## Git process invocation

- Git is invoked as an argv array (`std.sys.command("git")` with `-C <root>` and arguments);
  no shell is spawned, so source paths and query strings are not shell-interpreted.
- Read-only git subcommands are used: `rev-parse`, `--version`, `log --numstat`,
  `log --name-only`, `log --format`, and `diff --name-only`. Churn/hotspots scan at most the
  last 500 commits; co-change scans at most 300. Path arguments for `co-change` and `owners`
  are passed after `--`.
- `--pr-context=BASE` validates `BASE` in `src/host/dispatch.blood` before invoking git: empty or
  leading-`-` values are refused with `error='invalid-base'` (exit `1`). Otherwise `BASE` is
  passed as a single argument to `git diff --name-only BASE...HEAD` (fallback `BASE`). It is
  not shell-expanded; use trusted refs/commit ids.
- Git inherits the caller's environment and user/system git configuration; a missing git
  binary or failed command yields a deterministic `git-unavailable`/`diff-failed` answer and
  exit `1`. Git output is parsed and XML/JSON-escaped before rendering.

## Untrusted source: bounded-cost caveat

bleedwire is a source analyzer, not a sandbox. It runs with the invoking user's privileges
and reads every in-scope `.blood`/manifest file under `PATH` into memory.

- **Cache is not a security or resource bound.** The cache avoids reparsing unchanged files
  (per-file parse only, no manifest/graph cache), but every invocation still crawls, reads
  all in-scope files, and rebuilds the full index sequentially. There is no parallel parse.
- **Bounded file and memory guards.** `--max-file-size=N` skips oversized sources,
  `.gitignore`/`.ignore`/`--no-ignore` control crawl scope, `--cache-max-entries`/
  `--cache-max-bytes` bound cache disk use, and `--max-memory=BYTES|MB` enforces a portable
  total-source + estimated-index ceiling (plus Linux `/proc/self/status` `VmRSS:` when readable),
  exiting `5` (`memory-limit-exceeded`) if exceeded. There is still no per-query timeout.
- **User-supplied processes.** `--run-trace=CMD` executes an argv-split command via
  `std.sys.Process` without a shell; `--verify=check|test|all` executes `blood` from `PATH`;
  both inherit the caller's privileges and environment and are callable only from the trusted
  CLI, not MCP. Treat these command strings and `PATH` executables as trusted input.
- **Parser exposure.** Each file is tried with the exact vendored Blood parser first and
  falls back to the M0 scanner on rejection. Deeply nested or adversarial syntax is handled by
  those recursive-descent parsers without a dedicated recursion/depth limit; treat untrusted,
  hostile source as capable of causing slow runs or stack exhaustion. There is no fuzz corpus
  or sanitizer gate in this release.
- **Graph/analysis blow-up controls.** Resolution caps fan-out per reference (16, disclosed
  as `capped=`), deduplicates edges, and `--path`/`--connect`/`graph-query path` cap searches
  at 200,000 popped nodes (`truncated='1'` for path/connect). `--max-tokens` bounds any
  single-shot query response (row-structured; plain-text fallback whole lines); `--offset`/
  `--limit` page rows; `--pack-task` bounds its byte budget; `--slice` caps shown lines at 120;
  `--clones` scans fn bodies; doc-drift checks doc tokens; recall over `--docs-dir` reads all
  matching text files. `--batch` output is not token-shaped; without `--max-tokens`, responses
  (`--expand`, `--edit-check*`, `--grep`, `--metrics`, maps with large `--top-k`, `--skeleton`,
  `--detail=NAME --depth=2`) are not size-capped.
- **Filesystem errors are handled explicitly.** Unreadable/invalid-UTF-8 source files are
  skipped with reason `unreadable` (disclosed by `--skipped`); directory listing errors yield
  empty listings. Cache errors are ignored and self-healed. This avoids traps but can omit
  files silently unless `--skipped`/`--doctor` are checked.
- **MCP session bounds.** Inbound line length is bounded; per-call `max_tokens`/`offset`/
  `limit` and `tools/list` pagination are available, but number of requests and total output
  are not otherwise bounded. There is no authentication, authorization, rate limit, or
  per-tool timeout, and tool responses can be large (except pack-task byte budgets or when the
  client passes `max_tokens`). Rely on the stdio parent/child boundary for isolation and
  terminate the process to stop a long query.

## Secrets and data handling

- bleedwire has no secret handling, redaction, authentication, or credential storage. Its
  only environment reads are the cache variables above. It does not read config files or
  dot-directories (`.git`, etc.) during crawl, though `git` history verbs inspect the git
  repository itself.
- Outputs intentionally echo source text: `--expand`, `--pack-task`, `--detail=2`, and
  `--slice` include definition bodies/lines, `--grep`/`--uses`/`--recall` include matching
  lines/snippets, edit dry-runs include the full proposed file, and error/result rows include
  paths. Anything indexed can appear in stdout/JSON, logs, cache-derived output, or MCP client
  context. Do not point it at source whose contents must not reach the caller or MCP client,
  and do not commit generated `*.jsonl`, snapshots, or cache directories.
- The parse cache stores derived metadata (names, docs, signatures, structure) under the
  cache root; treat it with the same sensitivity as the source it was derived from.
- `git` history answers expose commit counts, changed paths, and author names (`--owners`);
  treat that as repository metadata disclosure to whoever receives the output.

## Reporting policy

- Report suspected vulnerabilities privately to the maintainers (for example via the
  repository host's private vulnerability reporting/security advisory channel) rather than
  opening a public issue with exploit details.
- Include the bleedwire version (`bleedwire --version`), platform, exact command/input, and a
  minimal reproduction (source tree, trace, batch file, cache entry, or MCP line sequence),
  and state whether the issue is memory-safety, data loss, path/write confinement, cache
  parsing, MCP framing, or information disclosure.
- This release has no formal response SLA; fixes and advisories will be listed in
  `CHANGELOG.md` and release notes.
