# Third-party notices

bleedwire vendors the Blood compiler's syntax parser source (MIT License, Copyright (c) 2026
Anomaly) as the isolated workspace package `blood-syntax` under `vendor/blood-syntax/`, with
small local compatibility shims in `vendor/blood-syntax/syntax_shim.blood` and
`vendor/blood-syntax/syntax_codec_shim.blood`.

- Source: https://github.com/anomalyco/blood (`compiler/syntax`, `compiler/codec` helpers)
- Snapshot: `dev` commit `634792a` (2026-12-28), API-compatible with Blood 0.0.25; the same
  parser is in tag `v0.0.25` (`427981f4`).
- License text: `vendor/blood-syntax/LICENSE.blood.txt` (MIT). Local patch notes:
  `vendor/blood-syntax/README.md`.
- Dependency direction: pure leaf package `blood-syntax` <- pure core package `bleedwire`
  (`src/core/parse_exact.blood` adapter) <- host (`src/host`) and MCP (`src/mcp`).
