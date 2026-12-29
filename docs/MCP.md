# MCP server guide

bleedwire ships a hand-rolled stdio Model Context Protocol (MCP) server exposing **38
read-only tools** (`src/mcp`, package `bleedwire.mcp`, `caps: [.Stdio]`) over a bleedwire index. It speaks newline-delimited JSON-RPC 2.0 (one JSON
object per line), not `Content-Length` framing. The server has no network transport, no
authentication, no session state, and no write tools.

## Launch

```sh
bleedwire [PATH] --exclude=SUBSTR --mcp
```

- `PATH` defaults to `.`; `--exclude` is repeatable and applies to the crawl, exactly as in
  CLI mode. The parse cache applies normally (`--cache=DIR`, `--no-cache`,
  `BLEEDWIRE_CACHE_DIR` / `BLEEDWIRE_NO_CACHE`; see [CONFIG.md](CONFIG.md)). `--cache-stats`
  prints its counter line to stderr before serving.
- The index is built once at startup. File edits made afterward are not observed until the
  server is restarted.
- If no `.blood` files are found, bleedwire prints `bleedwire: no .blood files under <PATH>`
  to stderr and exits `1` without serving.
- `--mcp` takes precedence over `--batch` and query-mode flags after the index loads (only
  `--skipped` returns earlier). `--json` and `--max-tokens` do not apply to MCP framing: each
  tool takes its own `json` argument, and MCP output is never token-shaped.

Generic stdio client configuration (adapt to your client's schema):

```json
{
  "mcpServers": {
    "bleedwire": {
      "command": "/absolute/path/to/bleedwire",
      "args": ["/absolute/path/to/repo", "--exclude=vendor/blood-syntax", "--mcp"]
    }
  }
}
```

## Framing and lifecycle

- stdin/stdout carry one JSON-RPC 2.0 object per line (`\n`-terminated; a trailing `\r` is
  stripped; a final line without a newline is processed at EOF).
- Blank/whitespace-only lines are ignored (no response).
- **Line bound:** 4 MiB (`MCP_MAX_LINE = 4194304` bytes, excluding newline). An oversize line
  is discarded through the next newline and answered once with
  `{"jsonrpc":"2.0","id":null,"error":{"code":-32600,"message":"request line exceeds 4194304 bytes"}}`.
- Invalid UTF-8 on a line → `-32700` `"parse error: invalid UTF-8"` with `id: null`.
- Malformed JSON → `-32700` `"parse error"` with `id: null`.
- No diagnostics are written to stdout. The server runs until EOF, an `exit` request or
  notification, or a read/write failure; clean EOF/`exit` returns `0`, I/O error returns `1`.

## Protocol methods

Requests are handled independently (no handshake state is required before `tools/list` or
`tools/call`). Notifications (messages without `"id"`) never receive a response, except that
a notification whose method is exactly `"exit"` stops the loop. `id` must be a JSON number
or string; anything else is an invalid request (`-32600`, `id: null`).

| Method | Request shape | Result |
| --- | --- | --- |
| `initialize` | `params.protocolVersion` optional string | `{"protocolVersion": <echoed request string or "2025-03-26">, "capabilities": {"tools": {}}, "serverInfo": {"name": "bleedwire", "version": "0.1.0"}}`. The version is echoed, not validated; non-string/missing falls back to `"2025-03-26"`. No `instructions` field. |
| `ping` | none | `{}` |
| `tools/list` | none | `{"tools":[...]}` — all 38 tools with `name`, `description`, `inputSchema` (`type: "object"`, `properties`, `required`). No pagination cursor. |
| `tools/call` | `params: {"name": <string>, "arguments": <object|null|omitted>}` | `{"content":[{"type":"text","text":"<answer>"}],"isError":<bool>}`. Omitted/null `arguments` are treated as `{}`. |
| `shutdown` | none | `{}` (does not stop the loop) |
| `exit` | request or notification | Request with id: `{}` then stop. Notification: no response, stop. |
| any other method | — | JSON-RPC error `-32601` `"method not found"`. |
| `notifications/initialized`, `notifications/cancelled`, other notifications | — | No response, ignored (except method `"exit"` stops). |

Envelope errors:

- Non-object JSON, `jsonrpc != "2.0"`, or missing/non-string `method` → `-32600` invalid
  request (`"invalid request"`, `"invalid request: jsonrpc must be \"2.0\""`, or
  `"invalid request: method must be a string"`).
- `tools/call` parameter problems (missing/non-object params, missing/non-string tool name,
  `arguments` neither object nor null) are **not** protocol errors: they return a normal
  JSON-RPC result whose `isError` is `true` and whose text names the problem.

## tools/call result shape and error behavior

Success (XML default):

```json
{"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text","text":"<r schema='bleedwire.map/v1' ...>...</r>\n"}],"isError":false}}
```

With `"json": true` in the tool arguments, `text` is the JSON document string (clients must
decode the inner `text` string separately). The same renderers as the CLI are used, so XML/
JSON answers match the CLI for the same verb and parameters, with these differences:

- The CLI's Blood-planner `--test-gate` (1-hop + sibling tests, `--all-reaching`, and its
  shortest witness `hops`/`path` annotations for all-reaching extras) is **not** used by
  `bleedwire_test_gate`; the MCP tool uses legacy transitive reverse-call reachability
  (`reaching_tests`), has no `all_reaching` argument, and emits no path fields.
- `bleedwire_edit_check_strong` and `bleedwire_edit_safety` target the **first** match;
  the CLI loops over every match.
- `bleedwire_arch` takes rule text inline via `rules`; the CLI `--arch=FILE` reads a file.
- `bleedwire_pack_task` is the classic renderer (default 12000 bytes); the CLI `--pack-task`
  uses the v2 quota renderer, also exposed as `bleedwire_pack_task_budget` (default 16000).
- There is no `docs_dir` argument for `bleedwire_recall`; it always searches the indexed
  source corpus. There is no `all_reaching` or `max_tokens` argument anywhere.

Tool failures are reported as `content[0].text` with a plain message and `isError: true`:

- Unknown tool → `"unknown tool '<name>'"`.
- Bad/missing argument → e.g. `"missing or invalid argument 'name' (expected string)"`,
  `"argument 'json' must be a boolean"`, `"argument 'top_k' must be a non-negative integer"`,
  `"missing or invalid argument 'names' (expected string or array of strings)"`,
  `"argument 'filter' must be a string"`.
- Missing definition → `"no definition matches '<name>'"`. This applies to `bleedwire_defs`,
  `bleedwire_callers`, `bleedwire_callees`, `bleedwire_impact`, `bleedwire_test_gate`,
  `bleedwire_expand`, `bleedwire_edit_check_strong`, and `bleedwire_edit_safety`.
- All other tools return `isError: false` with a zero/empty/miss answer (`found='0'` or
  `"found":0`, `error='not-found'`/`not-trait-or-service` for lego, error attrs for graph
  query/slice, `gate` field for arch).

`json` is accepted by every tool (boolean, default `false`); a non-boolean value is a tool
error. Unknown extra keys in `arguments` are ignored.

## Tools (38)

| Tool | Required arguments | Optional arguments (defaults) | CLI equivalent |
| --- | --- | --- | --- |
| `bleedwire_map` | — | `top_k` (200), `json` | default map / `--top-k` |
| `bleedwire_defs` | `name` string | `json` | `--defs=NAME` |
| `bleedwire_callers` | `name` string | `json` | `--callers=NAME` |
| `bleedwire_callees` | `name` string | `json` | `--callees=NAME` |
| `bleedwire_impact` | `name` string | `depth` (64), `json` | `--impact=NAME --depth` |
| `bleedwire_for` | `task` string | `top_k` (25), `json` | `--for=TASK --top-k` |
| `bleedwire_grep` | `text` string | `json` | `--grep=TEXT` |
| `bleedwire_dead_code` | — | `json` | `--dead-code` |
| `bleedwire_test_gate` | `name` string | `json` | `--test-gate` (legacy transitive reachability) |
| `bleedwire_expand` | `name` string | `json` | `--expand=NAME` |
| `bleedwire_outline` | — | `json` | `--outline` |
| `bleedwire_tree` | — | `json` | `--tree` |
| `bleedwire_path` | `src`, `dst` strings | `json` | `--path='SRC->DST'` |
| `bleedwire_connect` | `names` string or non-empty string array | `json` | `--connect='A,B,C'` |
| `bleedwire_around` | `name` non-empty string | `json` | `--around=NAME` |
| `bleedwire_uses` | `name` non-empty string | `json` | `--uses=NAME` |
| `bleedwire_exemplar` | `task` non-empty string | `top_k` (10; `0` also 10), `json` | `--exemplar=TASK` |
| `bleedwire_pack_task` | `task` non-empty string | `max_bytes` (0 → 12000), `json` | classic `pack-task` renderer |
| `bleedwire_metrics` | — | `json` | `--metrics` |
| `bleedwire_quality_panel` | — | `json` | `--quality-panel` |
| `bleedwire_affected` | `path` non-empty string | `json` | `--affected=PATH` |
| `bleedwire_from_trace` | `trace` non-empty string (inline) | `json` | `--from-trace=` inline |
| `bleedwire_deps` | — | `json` | `--deps` |
| `bleedwire_external_surface` | — | `json` | `--external-surface` |
| `bleedwire_graph_query` | `expr` non-empty string | `json` | `--graph-query=EXPR` |
| `bleedwire_clones` | — | `min_lines` (4; `0` also 4), `json` | `--clones[=N]` |
| `bleedwire_pack_signatures` | — | `top_k` (50; `0` also 50), `json` | `--pack-signatures[=N]` |
| `bleedwire_skeleton` | — | `json` | `--skeleton` |
| `bleedwire_slice` | `spec` non-empty string (`FUNC VAR` / `FUNC:VAR`) | `json` | `--slice='FUNC VAR'` |
| `bleedwire_arch` | `rules` string (inline rule lines; empty allowed) | `json` | `--arch=FILE` (inline rules) |
| `bleedwire_pack_task_budget` | `task` non-empty string | `max_bytes` (0 → 16000), `json` | `--pack-task=TASK --max-bytes` (v2) |
| `bleedwire_recall` | `query` non-empty string | `top_k` (10; `0` also 10), `json` | `--recall=QUERY` (index corpus) |
| `bleedwire_lego` | `name` non-empty string | `top_k` (10; `0` also 10), `json` | `--lego=NAME` |
| `bleedwire_doc_drift` | — | `filter` (string, default `""`), `json` | `--doc-drift[=FILTER]` |
| `bleedwire_detail` | `name` non-empty string | `level` (1; `0` sig, `1` graph+doc, `2` body), `json` | `--detail=NAME --depth=LEVEL` |
| `bleedwire_explain_rank` | `task` non-empty string | `top_k` (**handler default 0**; pass e.g. 10), `json` | `--explain-rank=TASK --top-k` |
| `bleedwire_edit_check_strong` | `name` non-empty string | `json` | `--edit-check-strong=NAME` (first match) |
| `bleedwire_edit_safety` | `name` non-empty string | `json` | `--edit-safety=NAME` (first match) |

Notes:

- `bleedwire_connect` joins an array of names with commas or accepts one comma-separated
  string; empty arrays/strings are rejected.
- `bleedwire_from_trace` takes inline stack-trace text, not a file path.
- `bleedwire_detail` with `level > 2` renders the level-2 body view; a missing name returns
  `found='0'` with `isError: false`.
- `bleedwire_explain_rank` with no `top_k` passes `0` to the renderer and therefore emits zero
  rows; always pass `top_k` (for example `10`) from MCP clients.
- `bleedwire_arch` reports violations in `gate`/`violations` fields with `isError: false`;
  MCP has no exit code, so clients must check `gate`/`violations` (or `"gate":1` in JSON).
- `bleedwire_doc_drift` omitting `filter` or passing `""` returns all drift rows; a non-string
  `filter` is a tool error.
- Not exposed over MCP: git history (`--hotspots`, `--cochange`, `--owners`, `--pr-context`),
  `--quality-snapshot`, `--quality-delta`, actual edit verbs (`--replace-symbol-body`,
  inserts, `--safe-delete`, `--apply`), `--batch`, `--doctor`, `--skipped`, cache flags, and
  `--exclude` (set excludes at launch).

## Example session

```sh
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-25","capabilities":{},"clientInfo":{"name":"demo","version":"1"}}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"bleedwire_map","arguments":{"top_k":5,"json":true}}}' \
  '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"bleedwire_graph_query","arguments":{"expr":"callers(parse_opts)","json":true}}}' \
  '{"jsonrpc":"2.0","id":5,"method":"ping"}' \
  '{"jsonrpc":"2.0","id":6,"method":"exit"}' \
  | ./target/bleedwire src --exclude=vendor/blood-syntax --mcp
```

Responses (one per line, in order): initialize result, tools/list result (38 tools),
tools/call result whose `text` is a `bleedwire.map/v1` JSON document with ≤5 rows,
graph-query result, ping `{}`, and exit `{}` before the process stops. The notification
produces no line.

## Error examples

- Malformed JSON line `{` → `{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"parse error"}}`
- Unknown method → `{"jsonrpc":"2.0","id":1,"error":{"code":-32601,"message":"method not found"}}`
- `tools/call` name `nope` → JSON-RPC result with
  `{"content":[{"type":"text","text":"unknown tool 'nope'"}],"isError":true}`
- `tools/call` `bleedwire_defs` on unknown symbol → `isError: true`, text
  `"no definition matches '...'"`.

## Why MCP is secondary to the CLI

- **Context cost:** tool schemas are paid on every MCP session; the CLI costs one shell call
  and supports `--help` on demand. ripwire and bleedwire both keep the CLI primary.
- **Coverage:** git history, quality snapshot/delta, actual edit planning/apply, batch mode,
  `--doctor`, `--skipped`, and cache controls are CLI-only. MCP exposes the read-only index
  surface an agent can call without file mutation.
- **Determinism and composability:** CLI answers are byte-deterministic XML or JSON that pipes
  into `cmp`, `grep`, `jq`/`python3`, or `--batch` against one index; the MCP server keeps one
  index in memory for a long-lived session and reuses the same renderers.

## Current limitations

- Read-only tools only; no edit tools, no git tools, no batch tool, no doctor/skipped.
- No server-initiated requests, resources, prompts, logging, progress, cancellation,
  pagination, or tool annotations (`readOnlyHint`, etc.).
- No auth or transport security: stdio only; do not bridge it to a network without an
  external trusted proxy.
- Protocol version is echoed rather than negotiated; the server does not reject unfamiliar
  versions.
- Index is a startup snapshot; restart after source changes.
- No per-request timeouts or response size limits (except pack-task byte budgets).
