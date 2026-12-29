# Vendored Blood compiler syntax parser

This is the isolated third-party workspace package `blood-syntax` (directory
`vendor/blood-syntax/`). It packages the Blood compiler's `compiler/syntax` subset used by the
exact parser adapter in `src/core/parse_exact.blood`, plus two small compatibility shims. The
vendored code is MIT licensed, Copyright (c) 2026 Anomaly, https://github.com/anomalyco/blood.

## Layout and dependency direction

- `package.blood` declares the pure, dependency-free package `blood-syntax` (`caps: []`,
  `src: "."`).
- `parse.blood`, `parse_foreign.blood`, `surface.blood`, `surface/companion.blood`, and `parse/**`
  are the 28 copied compiler files (namespace `blood`). Compiler-only test files and the
  later-stage `ast.blood`, `canon.blood`, `items.blood`, `nodes.blood`, `tests.blood` are omitted.
- `syntax_shim.blood` (namespace `blood`) supplies the small compiler-root types the parser
  references (`Rejected`, `Diag`, `Code`, `Site`, `DiagArg`, `Binder`, `DeclOwnership`,
  `DeferKind`, `Ordinal`, `primitive_type`, `builtin_self_member`).
- `syntax_codec_shim.blood` (namespace `blood.codec`) supplies the numeric-literal helpers
  (`IDENT_MAX`, `scalar_spelled`, `scalar_row`, `numeric_suffix_bytes`, `integer_radix`,
  `integer_magnitude_limit`) from `compiler/codec/type/derive.blood` and `codec/nominal.blood`.
- `LICENSE.blood.txt` is the upstream MIT license text; repository
  `THIRD-PARTY-NOTICES.md` records attribution.

Dependency direction is one-way: `vendor/blood-syntax` is a pure leaf package with no
dependencies; `src/core` (`bleedwire`) depends on it and owns the exact adapter
(`parse_exact.blood`) that translates `blood.Surface` into bleedwire's `Parsed` model; `src/host`
and `src/mcp` depend on `src/core` and never import the vendored package directly. The M0 scanner
in `src/core/parse.blood` remains the fallback when the exact parser rejects a source file.

## Snapshot and local patch

- Snapshot: anomalyco/blood `dev` branch commit `634792a` (2026-12-28), API-compatible with the
  installed Blood 0.0.25 toolchain; the same parser exists at tag `v0.0.25` (`427981f4`).
- Files copied: `parse.blood`, `parse_foreign.blood`, `surface.blood`, `surface/companion.blood`,
  and `parse/**` (28 files).
- Local patch: `priv` on structs/enums and their fields was widened to `pub` because the 0.0.25
  compiler refuses cross-file private field/literal access when this subset is built as a normal
  user package (privacy is preserved in practice: the namespace `blood` is internal to bleedwire).
  Function visibility is otherwise the original `pub fn` / `priv fn`.

Do not edit the copied parser files or shims by hand for bleedwire feature work; update from a
matching Blood compiler snapshot and re-apply the `priv` -> `pub` patch if needed.
