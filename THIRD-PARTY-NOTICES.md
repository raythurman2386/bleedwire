# Third-party notices

bleedwire vendors the Blood compiler's syntax parser source (MIT License, Copyright (c) 2026
Anomaly) under `src/syntax/`, with small local compatibility shims in
`src/syntax_shim.blood` and `src/syntax_codec_shim.blood`.

- Source: https://github.com/anomalyco/blood (`compiler/syntax`, `compiler/codec` helpers)
- Snapshot: `dev` commit `634792a` (2026-12-28), API-compatible with Blood 0.0.25; the same
  parser is in tag `v0.0.25` (`427981f4`).
- License text: `src/syntax/LICENSE.blood.txt` (MIT). Local patch notes: `src/syntax/README.md`.
