# Vendored Blood compiler syntax parser

These files are copied, unmodified in behaviour, from the Blood compiler's `compiler/syntax`
directory (MIT licensed, Copyright (c) 2026 Anomaly, https://github.com/anomalyco/blood).

- Snapshot: anomalyco/blood `dev` branch commit `634792a` (2026-12-28), API-compatible with the
  installed Blood 0.0.25 toolchain; the same parser exists at tag `v0.0.25` (`427981f4`).
- Files copied: `parse.blood`, `parse_foreign.blood`, `surface.blood`, `surface/companion.blood`,
  and `parse/**` (28 files). Compiler-only test files and the later-stage `ast.blood`,
  `canon.blood`, `items.blood`, `nodes.blood`, `tests.blood` are omitted.
- Local patch: `priv` on structs/enums and their fields was widened to `pub` because the 0.0.25
  compiler refuses cross-file private field/literal access when this subset is built as a normal
  user package (privacy is preserved in practice: the namespace `blood` is internal to bleedwire).
  Function visibility is otherwise the original `pub fn` / `priv fn`.
- `../syntax_shim.blood` (namespace `blood`) supplies the small compiler-root types the parser
  references (`Rejected`, `Diag`, `Code`, `Site`, `DiagArg`, `Binder`, `DeclOwnership`,
  `DeferKind`, `Ordinal`, `primitive_type`, `builtin_self_member`).
- `../syntax_codec_shim.blood` (namespace `blood.codec`) supplies the numeric-literal helpers
  (`IDENT_MAX`, `scalar_spelled`, `scalar_row`, `numeric_suffix_bytes`, `integer_radix`,
  `integer_magnitude_limit`) from `compiler/codec/type/derive.blood` and `codec/nominal.blood`.
- License: see `LICENSE.blood.txt` (MIT) and repository `THIRD-PARTY-NOTICES.md`.

Do not edit these files by hand; update from a matching Blood compiler snapshot and re-apply the
`priv` -> `pub` patch if needed.
