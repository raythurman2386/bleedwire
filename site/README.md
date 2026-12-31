# bleedwire marketing page (local draft)

A single-page, self-contained marketing site for **bleedwire**, styled as a companion to
[blood-lang.org](https://blood-lang.org). Kept local for review — nothing is deployed or committed.

## Preview

Open `site/index.html` directly in a browser, or serve it locally:

```sh
python3 -m http.server 8080 --directory site
# http://localhost:8080
```

## Files

| Path | Purpose |
| --- | --- |
| `index.html` | the full page: hero, self-scan proof, map/graph, change safety, disclosure contract, architecture, agents, get-it, limits, footer |
| `styles.css` | dark ink/paper design system adapted from blood-lang.org (palette, grain, stamps, rail+body bands, type scale) |
| `app.js` | accessible tabs, copy buttons, interactive hero wirefield canvas |
| `assets/favicon.svg` | blood-drop mark, matching the Blood favicon |
| `assets/card.png` | 1200×630 social card (generated from the same wordmark/stamps) |
| `assets/fonts/` | self-hosted IBM Plex Mono (400/500/600) and Anton (400) — SIL Open Font License 1.1 |

No build step, no external requests at runtime (fonts, CSS, JS, images are all local).
Outbound links point only to the bleedwire GitHub repo and blood-lang.org.

## Copy / numbers provenance

Every factual claim and number on the page comes from the local repository or a fresh run of
`./target/bleedwire` on this tree at 0.1.0 (Blood 0.0.29):

- self-scan map: `files='76' symbols='1182' edges='2594' unresolved='1482' external='5605' ambiguous='0' capped='0'`
- metrics: `defs 1182 · lines 20853 · complexity 5272 · 151 tests`
- doctor: `10 checks · 8 ok · 0 warn · 2 info`
- tests/lint: 151 passed across 28 test files, 0 lint findings
- release binary: 3,436,584 bytes (~3.4 MB)
- MCP: 38 read-only tools, stdio-only; batch: 38 verbs; CLI: 60+ flags
- limits and warnings are taken verbatim/condensed from README "Limits (disclosed)" and docs/RELEASE.md §7

Historical benchmark numbers in `docs/RESEARCH.md` and `docs/PARITY.md` were intentionally left
out because those docs say to re-measure before citing them as current claims.

## Design notes

- palette: `#090909` ground, `#dc1f3a` blood red, `#f2f2f2` head ink, `#a2a2a2`/`#686868` muted, `#262626` rules
- type: Anton (wordmark) + IBM Plex Mono (body/display), lowercase copy, uppercase rail headings
- motifs: ink-displaced red drop + wordmark, red highlighter stamps with black text, film grain,
  rail+body editorial bands, thin rules, interactive terminal tabs with real outputs
- interaction: tabbed install + explorer panels, copy-to-clipboard on every command, slow
  canvas graph of wires/pulses behind the hero, `prefers-reduced-motion` respected

## Deploying to GitHub Pages

The repo includes `.github/workflows/pages.yml`, which publishes `site/` as a Pages artifact on
every push to `main` that touches `site/` (or the workflow), or on manual dispatch.

One-time setup after you approve and push:

1. **Settings → Pages → Build and deployment → Source: GitHub Actions**
   (or run `gh api -X POST repos/raythurman2386/bleedwire/pages -f build_type=workflow`)
2. Push `site/` and `.github/workflows/pages.yml`, or run the **pages** workflow from the Actions tab.
3. The site goes live at **https://raythurman2386.github.io/bleedwire/**.

Notes:
- `site/` is the artifact root, so relative URLs (`assets/...`, `styles.css`, `app.js`) work under
  the `/bleedwire/` project path; `site/.nojekyll` keeps Pages from running Jekyll.
- Canonical/OG URLs in `site/index.html` point at `https://raythurman2386.github.io/bleedwire/`.
  If you move to a custom domain, update those four URLs and add a `CNAME` in `site/`.
- No Pages site is enabled on the repository yet; nothing was pushed or enabled from this draft.

## Review notes

- Nothing was added to git; `site/` is untracked so it can be inspected/edited/removed cleanly.
- Not deployed. Suggested next step if approved: decide on the final home (repo docs, GitHub
  Pages, bleedwire.dev) and add a changelog page mirroring Blood's `/changelog.html` if wanted.
