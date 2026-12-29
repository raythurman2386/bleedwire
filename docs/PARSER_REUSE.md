# bleedwire M1 parser / compiler-reuse research

> **Status note (current snapshot):** the recommended route (vendor the `compiler/syntax`
> subset under `vendor/blood-syntax/` with the M0 fallback) is implemented; see `vendor/blood-syntax/README.md`
> and `THIRD-PARTY-NOTICES.md`. Manifests (`package.blood`/`workspace.blood`), edge
> provenance/weights, `external` vs `unresolved`, the Blood-style 1-hop/sibling test planner,
> and the per-file parse cache are also implemented. Typed resolution from exact AST facts and
> compiler K2/typed-resolver reuse remain future work; K2 was not adopted. Paths and line
> numbers below are historical research artifacts, not current source references.

Research agent: `parser-reuse` (workdir `experiment/research-a`).
Targets: bleedwire M0 (pure Blood 0.0.25, std-only, hand-written structural parser) → M1
(compiler-grade parsing / typed resolution).
Toolchain on this machine: `the Blood 0.0.25 toolchain/blood` (`blood 0.0.25 (store
vintage #e480e909)`), `BLOOD_CC=clang`.

Sources inspected:

| Source | Revision / notes |
| --- | --- |
| `anomalyco/blood` | `dev` branch, commit `634792a` (2026-12-28 23:02 UTC), depth-1 clone |
| `anomalyco/blood/compiler/syntax/**` | exact parser (dev branch) |
| `experiment/research-a/blood-v0.0.25-src` | sparse checkout of tag `v0.0.25` (`427981f4`, 2026-12-26), fetched from `origin` during this research (network was available) |
| `the Blood 0.0.25 toolchain` | installed 0.0.25 binary + precompiled `std-store` only (no compiler source) |

Everything below with line numbers is in the **dev** tree unless marked `v0.0.25`.

---

## 1. Exact parser API (`compiler/syntax`)

### 1.1 Entry points

`compiler/syntax/parse.blood`:

- `pub fn parse(src: str) -> Surface fails { Rejected }` — line 320 (delegates to
  `parse_scoped(src, "")`, line 436).
- `pub fn parse_scoped(src: str, inherited_ns: str) -> Surface fails { Rejected }` — line 436.
  `inherited_ns` is the lexical namespace supplied by an enclosing parse (K2 re-parses item
  fragments in their namespace).
- `pub fn parse_leading_namespace(src: str) -> Option<str>` — line 300.
- `pub fn parse_lex(src: str) -> Vec<LexToken> fails { Rejected }` / `parse_lex_for_parse` —
  `syntax/parse/lex.blood:252,255`; `LexToken { text, kind, span, newline }` (`parse.blood:4`).
- `pub fn parse_scoped_with_scratch(src, inherited, mut scratch: ParseScratch)` — line 444,
  reusable token/scratch buffers (`ParseScratch.keep_doc_text`, `skip_bodies` in dev; see below).
- `pub fn parse_data_expr(src)` — line 674 (expr fragments).

v0.0.25 has the same public surface entry points
(`blood-v0.0.25-src/compiler/syntax/parse.blood:282,398`), with one dev addition:
`ParseScratch.skip_bodies` (`parse.blood:186-190` in dev) skips balanced `{...}` bodies of
top-level/member `fn`/`test`/`prop` for fast outline/shape parses while preserving the exact
`{...}` span. This is useful for bleedwire's default map if expressions are not needed, but note
the accepted bodies are not checked for syntax errors until a full parse.

On refusal: `Rejected { diags: Vec<Diag> }` (`compiler/ir/diag.blood:1312`); `Diag { code: Code,
site: Site, args: Vec<DiagArg> }` (`ir/diag.blood:152`), `Site.Text { lo, hi }` (byte span,
`ir/diag.blood:16`), `DiagArg.Word { text }` (`ir/diag.blood:140`), `Code.Syntax` etc.
(`ir/codes.blood:6`). The parser produces one diagnostic for the first syntax fault; `parse`
widens its site to the offending token (`parse_widen_sites`, `parse.blood:453`) and attaches a
gloss/hint (`parse_gloss`, line 504).

**Important for reuse:** in the compiler package `Rejected.diags`, `Diag.code/site/args` are
*not* `pub`. A package that path-depends on the real compiler cannot read the diagnostic list
except via compiler-side render functions; our vendored shim makes them `pub` (see §2).

### 1.2 `Surface` shape

`compiler/syntax/surface.blood:43-55`:

```blood
pub struct Surface {
    pub ns: str
    pub ns_span: Option<TextSpan> = .None
    pub docs: Vec<SurfaceDoc> = []
    pub items: Vec<SurfaceItem>
    pub members: Vec<SurfaceItem> = []   // trait/service/layer/impl members, source order
    pub scopes: Vec<SurfaceScope> = []   // each later `namespace` line
    pub exprs: Vec<SurfaceExpr>
    pub types: Vec<SurfaceType>
    pub pats: Vec<SurfacePat>
}
```

- **Spans are UTF-8 byte offsets**, `TextSpan { lo: u32, hi: u32 }` (surface.blood:5), half-open.
  There are no line numbers; the adapter converts with a line-start table.
- Arena IDs `SurfaceExprId` / `SurfaceTyId` / `SurfacePatId` / `SurfaceMemberId` wrap `u32`
  (`surface.blood:9-38`); use `.index()`.
- `SurfaceItem` (`surface.blood:66-100`): `name: str`, `name_span`, `span` (whole item incl.
  attrs, body; `parsed_span(c, lo)`), `head: u32` (byte offset of the keyword after attrs —
  e.g. fn, struct, test), `kind: SurfaceItemKind`, `private_item: bool`, `vis: Vis { Bare,
  Public, Private }`, `vis_span`, `attrs: Vec<SurfaceAttr>`, `contracts: Vec<SurfaceContract>`,
  `ns: str` (namespace in effect for this item), `generics: Vec<SurfaceGeneric>` (struct/enum),
  `ownership: DeclOwnership`, `from_clause: Option<Vec<str>>`, `local_companion: bool`.
- `doc` comments are **not** stored on `SurfaceItem`; they live in `tree.docs: Vec<SurfaceDoc
  { text, span, target: u32 }>` (`surface.blood:160`). `target` is the byte offset of the
  documented declaration (span.lo, an attribute's span.lo, or `head`), namespace, field or
  variant. Helpers in `syntax/parse/docs.blood`:
  - `pub fn item_member_docs_in(tree, src: Option<view str>, item) -> Map<str,str>` (line 454):
    member docs keyed `field`, `Variant`, `Variant.field`, `op`, `let.<name>`.
  - `pub fn item_leading_docs(src: str) -> Option<str>` (line 466): leading `///` docs for an
    item source slice (the compiler's `sourcemap_docs` uses this; `ingest/source_map.blood:100`).
  - `pub fn validate_docs(tree, namespace_offset)` (line 153).
  Item docs can also be collected directly by matching `tree.docs` targets to `item.span.lo`,
  `item.attrs[i].span.lo`, `item.head`; `SurfaceDoc.text` is the `///` text.
- `SurfaceItemKind` (`surface.blood:119-149`): `Fn { generics, params, ret, needs_row, fails_row,
  body }`, `Struct { fields }`, `Enum { variants }`, `Const { ty, value }`, `Test { params,
  body, is_prop, guard }`, `Sig { generics, params, ret, needs_row, fails_row }`, `Trait {
  generics, members }`, `Service { members, shareable, default_layer }`, `Layer { params,
  services, needs_row, fails_row, members, forward }`, `LayerLet { ty, value }`, `Bundle {
  items }`, `Impl { generics, trait_ty, for_ty, members }`, `DerivedImpl { generics, trait_ty,
  for_ty }`, `Alias { ty, rule }`, `Cleanup { kind, action }`.
- `SurfaceField` (`surface.blood:162-172`): `name, ty, span, default, attrs, private, vis,
  vis_span`. `SurfaceVariant` (`:173-182`): `name, fields, span, attrs, private, vis,
  vis_span`. `SurfaceParam`: `name, binder: Binder, ty, span, attrs, default`. `SurfaceGeneric`:
  `name, bounds, relaxed, default, span`.
- `SurfaceTypeKind` (`surface.blood:184-208`): `Unit`, `Path { name, args }`, `Slice { elem }`,
  `Buf { elem }`, `Array { elem, len }`, `Tuple { items }`, `Fn { params, ret }`, `Closure {
  params, ret, forwards_fails, from_clause }`, `Simd { lane, width }`, `View { elem }`,
  `Splice { expr }`, `Any { ty }`.
- `SurfaceExprKind` (`surface.blood:213-303`): full expression grammar. Highlights for
  bleedwire: `Path { name }` (dotted qualified path is one string; field selections are
  separate `Field` nodes), `Pinned`, `Call { callee, type_args, args }`, `DotCall { recv,
  member, member_hi, type_args, args }`, `Field { base, name }`, `Format { spelling, parts:
  Vec<SurfaceStringPart> }` where `SurfaceStringPart.Hole { expr }` holds interpolated exprs
  (`:308`), `Closure { params, ret, body }`, `Construct { head, fields, update }`,
  `Applied { base, type_args }`, `ImplicitVariant { name }`, `Let { name, ty, value, body }`,
  `LetPat`, `If/Match/Try/For/While/TailLoop/Block/...`. Every `SurfaceExpr` has `span` and
  `kind` (`:212`).
- `SurfacePatKind` (`surface.blood:321-337`): `Wildcard`, `Name { path }`, `Lit`, `Variant {
  path, fields, rest, braced }`, `Tuple`, `Or`, `Splice`, `QuoteVariant`.
- Attributes: `SurfaceAttr { path, args: Vec<SurfaceAttrArg { key, value }>, span }`
  (`:151-152`); `@derive(...)`, `@inline`, `@test` attrs etc. are all here. Contracts:
  `SurfaceContract { promise, cond }` (`:155`). `@derive` *expansion* is not in `Surface`
  (only written attrs and explicit `@derive impl` → `DerivedImpl`).

### 1.3 What is exact vs. what still needs resolution

Exact (compared to bleedwire's M0 scanner):

- every item/member/field/variant/test with exact byte spans; test names decoded (probe showed
  `'lexer ... keeps docs'` from the quoted literal), `is_prop`, `guard`, test params;
- impl owner types: `Impl { trait_ty, for_ty }` are `SurfaceTyId`s pointing at `SurfaceType.Path
  { name, args }`; trait/service/layer/impl members are real `SurfaceItem`s in `tree.members`,
  referenced by index;
- dotted method declarations (`fn Type.method`) are `item.name == "Type.method"`;
  `surface.declared_binding`/`declared_ns_label`/`declared_full`/`surface_binding`
  (`surface.blood:417,432,478,484`) implement the compiler's own ns/owner split, including
  lowercase local companions after `mark_local_companions(mut tree)` (`:388`);
- closures, trailing block args, string interpolation (`Format.parts`), generics/type args,
  qualified paths (`Path { name }`), attributes, contracts, `needs`/`fails`/`from` rows,
  `layer`/`bundle`/`service` members, pattern syntax (`Variant`, `Or`, etc.);
- namespace changes: `tree.ns` + `tree.scopes` + per-item `item.ns`;
- parse refusal with byte site (`Rejected`), so malformed files can fall back to the M0 scanner.

Not resolved (still text):

- Surface names are unresolved strings. Dotted path vs field chain and method vs qualified call
  are deliberately left to resolution (`surface.blood:40-42`). Dot-call targets, trait impl
  matching, generic instantiation, local-vs-global binding, `@derive` expansion, and type
  inference require `compiler/resolve` + `compiler/check` (or K2).
- Local `let` annotations are exact when written (`Let.ty: Option<SurfaceTyId>`) and absent when
  omitted; closure params may omit types; `Option` is explicit. So bleedwire can read written
  type annotations for owner-aware narrowing, but not inferred locals without a resolver.
- `Surface` exposes no raw signature text; build it from source at `item.head` up to the body
  expr span (`tree.exprs[body.index()].span.lo`) for `Fn`/`Test`, or reconstruct/scan for
  header-only items. (`item.span.lo` may include attributes; `head` is the keyword.)

### 1.4 Traversal needed to reproduce bleedwire's `Def`/`Ref`

Recipe (a working probe is in `experiment/research-a/experiment/vend/src/main.blood`,
built as `target/probe`):

1. `let tree = try { blood.parse(src.clone())? } catch { blood.Rejected { .. } => ... }`.
   Optionally `blood.mark_local_companions(mut tree)`.
2. Build a line-start table over `src`; map `span.lo`/`span.hi` to 1-based line numbers
   (`end_line` from `span.hi`).
3. **Defs.** Walk `tree.items`; for each item emit a `Def`:
   - `name`: item.name; for `Impl`, synthesize `impl <for_ty>`/`impl <trait> for <for_ty>`
     by reading the two type ids (`surface.blood:141`).
   - `ns`: `item.ns` (or `declared_ns_label(item, item.ns, item.name)` if you want compiler
     binding keys). For dotted names, `final_name` = last segment; `parent` = owner/impl/trait.
   - `kind`: map `SurfaceItemKind` variants: `Fn` → `fn`, `Struct` → `struct`, `Enum` → `enum`,
     `Const` → `const`, `Test { is_prop }` → `test`/`prop`, `Sig` → `fn`/signature, `Trait`,
     `Service`, `Layer`, `Bundle`, `Alias` → `type`, `Impl` → `impl`, `DerivedImpl` →
     `impl(generated)`, `Cleanup`/`LayerLet` → skip or synthetic.
   - `is_method`: `item.name.contains(".")` or item is a member of an Impl/Trait/Service/Layer.
   - Fields: for `Struct { fields }` emit `Def` kind `field` per `SurfaceField` (`span`), and for
     `Enum { variants }` emit variant `Def`s (`span`) plus their `fields` (enum
     struct-variants).
   - Members: for `Trait/Service/Layer/Impl { members, .. }`, iterate `tree.members[m.index()]`
     and emit member `Def`s with `parent` = owner item (`Impl` → `for_ty` name, trait/service/
     layer → item.name); member item names are bare (`eq`, `read`), so qualify as
     `owner.member` for `name` and set `parent`.
   - Tests: `Test { is_prop, .. }`; `item.name` is the unquoted test description; `item.span`
     covers the body (probe showed lines 16-42 for core_tests test).
   - `vis`: `item.vis` (`Bare`/`Public`/`Private`) or `private_item`.
   - `doc`: member docs via `blood.item_member_docs_in(tree, Some(src), item)`; item docs via
     `tree.docs` target matching (`item.span.lo`, attrs spans, `item.head`) or
     `blood.item_leading_docs(item_slice)`.
   - `attrs`: `item.attrs` paths (e.g. `derive`, `inline`, `skip`) for `@derive`/test metadata.
   - `sig`: slice `src[item.head .. body_open]` for Fn/Test; for others reconstruct from kind or
     scan to header end.
4. **Refs / typed mentions.** For each top-level/member item, walk its body expression(s) and
   types with a `visited` set over arena IDs (arenas can contain shared/cloned duplicate nodes;
   `push_expr` clones kinds — `parse.blood:153`). Collect:
   - `Call { callee }`: if `callee` is `Path { name }`, emit `Ref { kind: "call", name,
     span: call_expr.span }` (or the callee path span); walk `args` and `type_args`.
   - `DotCall { recv, member, .. }`: emit `Ref { kind: "dot", name: member, span:
     dotcall.span (member_hi for end) }`; walk `recv`, `args`, type_args.
   - `Field { base, name }`: emit a field ref (`kind: "field"`) if wanted; walk `base`.
   - `Construct { head, fields }`: head is a type expr (`Path`) → `kind: "type"`; field names →
     field refs; walk values.
   - `Path { name }` in expression position: emit a type/name ref (`kind: "type"` if uppercase /
     used as value constructor; a resolver would distinguish); for dotted names split final
     segment for method tables.
   - `Format`/`TaggedFormat`: walk each `SurfaceStringPart.Hole { expr }`.
   - `Closure { params, ret, body }`: walk param types and body; closure body refs belong to
     the enclosing definition (or emit synthetic local scope if wanted).
   - Pattern `Variant { path, fields }` / `Name { path }`: type/variant refs; recurse fields.
   - Types: every `SurfaceTypeKind.Path { name, args }` in item generics/params/ret, fields,
     variants, aliases, layer services/lets, impl `trait_ty`/`for_ty`, call `type_args` → type
     ref; recurse `Slice/Buf/Array/Tuple/Fn/Closure/View/Any/Applied` children.
   - Contracts (`item.contracts`) and attr argument expressions (`SurfaceAttrArg.value`) are also
     expression roots.
   - Use `expr.span` (byte range) → `line`; this is strictly better than the M0 scanner's line
     only and gives call-site columns/spans for edits.
5. **Namespaces/files**: `tree.ns` plus `tree.scopes`; per item `item.ns` already accounts for
   later `namespace` lines. For multi-namespace files, `ns` on a `Def`/`Ref` should follow the
   item's `item.ns`.

---

## 2. Standalone reuse feasibility with Blood 0.0.25

### 2.1 Transitive dependencies of `compiler/syntax`

Inventory of non-test files (33 in dev, 12,569 LOC at v0.0.25 / 14,123 LOC dev; our working
subset is 28 files / 12,808 LOC):

- Needed for `parse` + `Surface`: `syntax/parse.blood`, `syntax/surface.blood`,
  `syntax/surface/companion.blood`, and `syntax/parse/**` (lexer, tokens, expr/pratt, type, pat,
  item, signature, docs, string, quote, closure, control, construct, brackets, attr, words,
  `parse/token/{kinds,table,derive}.blood`), plus `syntax/parse_foreign.blood` (because
  `parse.blood` calls `foreign_syntax_tokens`; `parse_foreign.blood` itself supplies
  `fs_word`, `primitive_type` is imported from `ir/pat_role.blood` in the compiler, etc.).
- **Not needed**: `syntax/ast.blood`, `syntax/canon.blood`, `syntax/items.blood`,
  `syntax/nodes.blood`, `syntax/tests.blood` (the typed `syntax.Type/Expr` AST and Canon deriver
  are for the later resolve/store stages). We excluded them and the build passed.
- Shared `namespace blood` types referenced by the parser (defined outside `syntax/` in the
  compiler):
  - `Rejected`, `Diag`, `Code`, `Site`, `DiagArg` (`ir/diag.blood:16,140,152,1312`,
    `ir/codes.blood:6`). Parser only uses `Code.Syntax`, `Code.OldSyntax`, `Code.UnclosedDelimiter`,
    `Code.UnterminatedString`, `Code.UnboundName`, `Site.Text`, `DiagArg.Word`.
  - `Binder { View, Mut, Move }` (`ir/ty.blood:14`), `DeclOwnership { Affine, Copy, Linear }`
    and `DeferKind { Always, OnFail }` (`def.blood:609,158`).
  - `trait Ordinal` + `ordinal_word` (`ir/id.blood:16,27`) used by `impl Ordinal for
    SurfaceExprId/SurfaceTyId/SurfacePatId/SurfaceMemberId` in `surface.blood:11-38`.
  - `builtin_self_member` (`ir/sig.blood:226`), `primitive_type` (`ir/pat_role.blood:15`, which
    calls `type_scalar` defined in `syntax/parse/type.blood:180`).
  - `blood.codec` subset (`codec/nominal.blood:3`, `codec/type/derive.blood:114,146,189,216,228`):
    `IDENT_MAX = 128`, `scalar_spelled`, `scalar_row`, `numeric_suffix_bytes`,
    `integer_radix`, `integer_magnitude_limit`.
  - Custom derive: `@derive(blood.Tokens)` on `Keyword/ExprHead/TypeHead/ContextWord/Punct` and
    `token_word_scan` (`syntax/parse/token/derive.blood`); `@derive(syntax.Canon)` is only in
    the excluded `ast.blood`/`canon.blood`, so no Canon deriver is needed.
  - `std.meta.{Scalar, UnOp, BinOp, TyNode}` from 0.0.25 `std`; no other compiler modules.

### 2.2 Path dependency on the compiler package — tested, not practical

Experiment 1 (`experiment/research-a/experiment/pathdep`): a standalone package with
`Dep { name: "blood", source: .Path { path: "anomalyco/blood/compiler" } }`:

```
$ $BLOOD check .
error: package.blood: dependency 'blood' at 'anomalyco/blood/compiler' does not
resolve to a workspace member; declare both packages in a workspace at their common ancestor
```

So `.Path` deps must be workspace members. Experiment 2
(`experiment/research-a/experiment/ws_pathdep`): a workspace root with members
`["app", "compiler", "verify", "diff", "binfmt", "blood_core"]` (copies of
`compiler/`, `pkg/verify`, `pkg/diff`, `pkg/binfmt`, `pkg/core`; app's `package.blood` depends
on `blood` via `.Path { path: "../compiler" }`, caps `[.Fs,.Stdio,.Net]`):

```
$ $BLOOD check app
[load] rejected unbound_name: std.rt.task_live_addr (compiler/query/dag_wave.blood) at ...
[load] rejected unbound_name: std.rt.thread_cpu_ns (compiler/query/recorder.blood) at ...
[load] rejected unbound_name: bind.unpack_u8_span (compiler/store_v2/std_genesis.blood) at ...
... (many)
real 0m3.485s   exit 1
```

Findings:

- The workspace dependency shape itself **resolved and began loading** the compiler + its four
  deps in ~3.5 s; the refusal is **version skew**: dev-branch compiler source uses newer `std`
  APIs (`std.rt.task_live_addr`, `std.rt.thread_cpu_ns`, `bind.unpack_u8_span`) than the
  installed 0.0.25 std-store has.
- Even in principle: `compiler/package.blood` has `name: "blood"`, `trust: .Compiler`,
  `caps: [.Net]`, deps `verify`, `diff`, `binfmt`, `blood_core`; compiler has **1,132 non-test
  `.blood` files / 766,207 LOC** and Blood packages are loaded whole (no partial import).
  Compiling an M1 tool against the whole compiler is a massive build and couples bleedwire to
  compiler internals/trust.
- Official `.Blood` deps offline: `~/.cache/blood/pkgs` has 25 cached packages and includes
  `verify` (two versions) but **not** `diff`, `binfmt`, or `blood_core` (`pkg/core`). A network
  is available on this machine (the v0.0.25 tag fetch succeeded), but an offline build would need
  those four packages vendored; they are present in the repo clone (`pkg/{verify,diff,binfmt}`,
  `pkg/core`; ~2.5 MB total source) at dev revision, not necessarily v0.0.25.
- `Rejected`/`Diag` fields are package-private in the real compiler (`ir/diag.blood:152,1312`),
  so a path-dependent package cannot even destructure diagnostics for rendering without compiler
  helpers.
- There is a matching tag source: `v0.0.25` = `427981f4d5a53da52eaa1f70b75170bd23c2de46`
  (2026-12-26). If one insisted on path-dep, checking out tag `v0.0.25` for `compiler/` +
  workspace siblings would be the aligned version — but the monolith/dependency problem remains.

### 2.3 Vendoring the parser subset — **works** (recommended route)

Experiment (`experiment/research-a/experiment/vend`): copied the 28 dev parser files
(parse.blood, surface.blood, parse_foreign.blood, surface/companion.blood, `parse/**`, tests
deleted) into a normal user package (`name: "vend"`, no trust), plus two shim files:

- `src/shim.blood` (44 LOC, `namespace blood`): `Code` with the 5 used variants, `Site`,
  `DiagArg`, `Diag`, `Rejected` (all fields `pub`), `Binder`, `DeclOwnership`, `DeferKind`,
  `trait Ordinal` + `ordinal_word`, `builtin_copy_member`/`builtin_self_member`, `primitive_type`.
- `src/codec_shim.blood` (89 LOC, `namespace blood.codec`): `IDENT_MAX`, `ScalarRow` (without the
  compiler-only `bir` field), `scalar_row`, `scalar_spelled`/`_bytes`, `numeric_suffix_bytes`,
  `integer_radix`, `integer_magnitude_limit` (copied from `codec/type/derive.blood`, MIT).

Required mechanical patch: the dev syntax files use `priv` on fields/functions across files in
`namespace blood`; the 0.0.25 checker in an ordinary package rejected these as `privacy_violation`
/ `sealed_field_read` / `sealed_field_write` (even with `trust: .Compiler`). Replacing the
keyword `priv` with `pub` in the copied files (outside string literals!) fixed all 81 refusals.
No `trust: .Compiler` is needed in the final package.

Commands and results:

```
$ $BLOOD check .
ok: check
$ $BLOOD build vend.main -o target/probe
ok: built vend.main -> target/probe
$ ./target/probe experiment/research-a/src/parse.blood
ns='bleedwire' items=34 members=0 docs=12 exprs=2772 types=303 pats=112 scopes=0
  [0] 'Def' kind=struct(12) ns='bleedwire' lines=12-25 span=676..923 head=676 attrs=0 member_docs=0
  [1] 'Ref' kind=struct(4) ...
  [5] 'tok_punct' kind=fn ns='bleedwire' lines=57-60 span=1337..1431 head=1345 attrs=1 ...
expr arena: calls=96 dot=86 field=168 closure=0 format=3 path=1069
```

All 6 bleedwire `src/*.blood` files and all 28 vendored parser files parse with rc=0; a
malformed input (`fn f( {`) returns `rejected diags=1` (rc=1). The probe binary `target/probe`
parses render.blood (44 items, 12 members; impl items `name=''` with `Impl { for_ty, trait_ty }`
and members in `tree.members`).

Cost: ~12.9k vendored LOC + 133 shim LOC (source lines incl. comments), compile handled by the
normal `blood` toolchain. Attribution: Blood is MIT (`anomalyco/blood/LICENSE`,
`THIRD-PARTY-NOTICES.md`); add a vendored `LICENSE`/notice and patch notes. We vendored **dev**
syntax; it compiles on 0.0.25 (dev syntax doesn't use the newer std APIs that broke the compiler
path-dep). For pinning, prefer checking out `v0.0.25` syntax files (12,569 LOC, API-compatible;
the only Surface diff is 12 lines in `surface.blood` and parser changes that compiled fine in
dev). Note dev `ParseScratch.skip_bodies` is not in v0.0.25.

---

## 3. K2 / compiler query-store route

### 3.1 Where the store is and its format

- Default store is **per workspace, under the user cache**:
  `<cache>/v1/ws/<32-hex-key>/f<CACHE_FORMAT>/k2/` (observed `f37`). `origin` inside the slot is
  a small JSON record (`physical_path`, file id, birth); `drive_core/paths.blood:360-400` defines
  `v1/ws`, 32-hex keys; `drive/qv2/import.blood:26` defines `k2_store_dir(db) = "$db/k2"`.
  Sibling dirs: `k2/` (backing, backing.idx, journal, objects, HEAD, owner.info, owner),
  `k2-cache/` (tens–hundreds of MB, e.g. 143 MB), `k2-objects/`, `k2-runs/`, `k2-tests/`,
  `k2-verdicts/`, `ffi-symbols/`. `--db DIR` / `$BLOOD_DB` selects a project-local store
  (`drive/cli.blood:980-1000`). The default cache root observed was `~/.cache/blood` (with
  `v1/ws/<key>/f37/...`; on this machine several slots exist, each hundreds of MB).
- Format: `compiler/store_v2` — content-addressed packed immutable objects + snapshots/WAL
  (`store_v2/disk.blood`, `store_v2/store.blood`, `store_v2/forest.blood`, `store_v2/backing.blood`),
  using `blood_core` digests and compiler-generated codecs (`bind.Pack` on `blood.Def`,
  `blood.query.*`, `blood.ingest.*`). Records include source maps, contracts, signatures, check
  results, per-def `blood.Def` (slots/refs/types/exprs/pats/open/dots), catalogs of admitted
  declarations (`v2`), candidate buckets (`query/schema.blood: CandidateBucket`).
- **Standalone readability: not practical.** There is no public/stable store format; decoding
  needs `blood_core` + `store_v2` + `query` + `ingest` + `codec` + `ir/def` and the generated
  `std.meta` projection of `blood.Def` (and the store is explicitly moving-target pre-1.0:
  `store vintage #e480e909`, comments about schema/band changes). A third-party tool should not
  parse `k2/backing` itself; use the CLI (or vendor an enormous slice of the compiler).

### 3.2 What K2 exposes (internals)

`compiler/drive/read/model.blood:8-37` `K2Def`: `id: blood_core.DefId`, `name: DefName`,
`display`, `path`, `private`, `trust`, `tag`, `stem: Hash`, `source`, `spans: Vec<ExprSpan>`,
`prefix`, `anchor`, `line`, `slots: Vec<DefId>` (bound external targets), `attached`,
`sidecar: FormSidecar`, `def: blood.Def` (resolved: `refs`, `types`, `exprs`, `pats`),
`open: Vec<blood.Open>` (`LetType`, `TypeArgs`, `DotCall { expr, member }`, `ForType`,
`ResultType`, `ImplicitVariant`, `ClosureOpen`, …), `dots: Vec<blood.DotCandidate>` (`member`,
`owner: DotOwner`, `target: Hash`, `derived`, `sibling_impls`), `dot_sites: Vec<blood.find.ExprDots>`,
`loaded`/`bound`/`text` lazy flags.

Typed edges (`compiler/drive/read/graph_map.blood:7-12, 75-150, 160-176`):

```
K2_USE_CALL=1 (ExprKind.Call callee), K2_USE_BODY=4 (Def target),
K2_USE_IFACE=2 (StructInit/EnumInit ty + Def.types Named),
K2_USE_DOT=8 (proven unique open dot site), K2_USE_DOT_CAND=16 (multi-target dot candidates)
```

Dot candidates from `d.dot_sites`/`d.dots` are mapped through `by_id`/`by_stem`; unique candidate
sets produce `DOT`, ambiguous/unrouted pinned sets produce `DOT_CAND`. `k2_edge_kept` filters by
kind: `all`, `calls` (CALL|DOT|DOT_CAND), `types` (IFACE or non-called type targets excluding
impls), `traits` (trait/service targets excluding impls), `impls` (impl callers). Reverse
callers are built on demand (`k2_callers_graph`, `k2_direct_callers`, `k2_collect_callers` with
`CallersScope.Direct|All`).

### 3.3 What the 0.0.25 CLI exposes today (observed on our `experiment` copy of bleedwire)

`blood show --sig --docs --json SYM`:

```json
{"ok":true,"name":"bleedwire.parse_source","hash":"f226...","file":"src/parse.blood",
 "sig":"pub fn parse_source(path: str, src: str) -> Parsed","doc":"","member_docs":[],
 "text":"pub fn parse_source(path: str, src: str) -> Parsed"}
```

`blood show --docs --json bleedwire.Def` includes `member_docs: [{name, ty, doc}, ...]` and
rendered `text`.

`blood show --callers --json bleedwire.parse_source`:

```json
{"target":"bleedwire.parse_source","binding":"bleedwire.parse_source","mode":"direct",
 "edges":"all","count":2,"callers":[
  {"name":"bleedwire.parser extracts defs, ...","binding":"...","kind":"test",
   "file":"src/core_tests.blood","line":16,"depth":1},
  {"name":"bleedwire.build","binding":"bleedwire.build","kind":"fn",
   "file":"src/core/index.blood","line":98,"depth":1}]}
```

`--kind calls|types|traits|impls|all` works (`bleedwire.Def` with `--kind types` returned 31
callers). Note: `line` is the **caller definition's line**, not the call site; there is no
per-call-site span in the JSON. `mode` is `direct`; `CallersScope.All` exists internally but
is not selected by `show` flags.

`blood map --json` (default):

```json
{"modules":[{"name":"src","defs":144,"pub":90,"exprs":8894,"depth":98.82,"wrappers":5,
 "test_only":11,"max_cc":46,"max_cc_name":"bleedwire.lex","fan_in":0,"fan_out":0,
 "hubs":["bleedwire.Index","bleedwire.Def"]}],"deps":[],"cycles":[],"hotspots":[],
 "smells":[],"outline":[],"sigs":[],"skipped":0}
```

`blood map --sig --json` emits `sigs` rows `{name,file,module,kind,visibility,sig,exprs,cc,
callers,callees,wrapper}`; `--docs` adds doc; `--outline` lists defs with `in=`, `cc=`, `exprs=`;
`--deps/--hotspots/--smells/--outline/--kind/--names/--all/--limit` exist
(`blood map -h`). `blood show --expanded --json` returned `{"target":...,"count":0,"items":[]}`
for `parse_source` on 0.0.25 (expanded witness not populated for that query; not a replacement
for AST).

K2 creation: running `blood check`/`map`/`show` in a package created a warmed store under the
workspace slot (no explicit `blood load` was required for our experiment; `blood load DIR` binds
a checkout). On the whole repo this is heavy (our `k2-cache` was 143 MB for a 6-file package
because std/compiler frames are cached; `k2` 21 MB).

---

## 4. Recommendation and M1 integration plan

### Recommendation: **vendor the parser subset** (option 1), with the M0 scanner as fallback; use `blood` CLI only optionally for typed verification/test planning later.

Why:

1. It compiles and runs **now** with the installed 0.0.25 toolchain as an ordinary unprivileged
   package (`experiment/vend`: 28 files + 133-line shim; `check`/`build` pass; parsed all
   bleedwire files and its own 12.8k LOC).
2. It gives exact defs/spans/docs/attrs/generics/closures/string interpolation/members/impl
   owner types, fixing the M0 scanner's approximations and enabling call-site spans.
3. It preserves `std`-only, one-binary, deterministic, no-store, no-daemon properties; no
   workspace/compiler-version/trust coupling; works on arbitrary loose `.blood` trees.
4. It avoids the monolithic 766k-LOC compiler path-dep (workspace-only, version skew with
   0.0.25, four external deps, private diagnostic fields) and the unstable K2 store format.

Trade-off: Surface is still **name/owner-resolved only, not type-resolved**; dot-call types,
generics, local inference, and `@derive` expansion still need heuristics (M1.5) or later K2/CLI
integration. Pin the vendored copy (prefer v0.0.25 syntax or dev snapshot) with MIT notice and a
patch note (`priv`→`pub`).

Effort estimate: vendoring + shim ~1-2 h (done in experiment); Surface→`Parsed` adapter
~300-600 LOC + tests ~1-2 days; owner-aware resolution improvements (impl/trait owners from
`Impl { for_ty, trait_ty }`, `member` parent, `declared_binding`, field refs, qualified paths)
~1-2 days. Risk: API churn on upgrade (keep adapter seam + M0 fallback).

### Proposed adapter interface (keeps current `Index`/`Def`/`Ref` shape)

Extend `src/core/parse.blood` (or add `src/core/parse_exact.blood`; keep `parse_source(path, src) -> Parsed`
signature so `index.blood` needs no immediate change):

```blood
pub struct Def {
    pub name: str
    pub final_name: str
    pub kind: str          // fn|struct|enum|field|variant|trait|service|layer|impl|type|const|bundle|test|prop
    pub ns: str
    pub path: str
    pub parent: str        // impl/container owner, or type for fields/variants
    pub line: u64
    pub end_line: u64
    pub vis: str           // "pub"|"priv"|"" (Bare)
    pub doc: str
    pub sig: str
    pub is_method: bool
    // M1 additions (all optional/defaulted if needed):
    pub span_lo: u64
    pub span_hi: u64
    pub attrs: Vec<str>    // attr paths, e.g. "derive", "inline", "skip"
    pub owner_ty: str      // impl for_ty / receiver type for methods, "" if none
    pub trait_ty: str      // impl trait_ty / trait::service name, "" if none
}

pub struct Ref {
    pub from: u64
    pub name: str
    pub kind: str          // "call"|"dot"|"type"|"field"|"construct"|"trait"|"impl"
    pub line: u64
    // M1 additions:
    pub span_lo: u64
    pub span_hi: u64
    pub col: u64           // 1-based byte/UTF-8 column at span_lo
    pub receiver: str      // empty or text of dot receiver when cheap
    pub type_args: u64     // count only
}

pub struct Parsed {
    pub defs: Vec<Def>
    pub refs: Vec<Ref>
    pub ns: str
    pub exact: bool        // false when M0 fallback handled a Rejected file
    pub diags: Vec<str>    // optional rendered parser diagnostics
}

pub fn parse_file(path: str, src: str) -> Parsed
```

Implementation recipe (already proven in `experiment/vend/src/main.blood`):

```blood
let tree = try { blood.parse(src.clone())? } catch { blood.Rejected { .. } =>
    return parse_source_m0(path, src)   // or empty Parsed exact=false
}
// optionally: blood.mark_local_companions(mut tree)
// iterate tree.items; dispatch item.kind; members via tree.members[m.index()]
// docs: blood.item_member_docs_in(tree, Option<view str>.Some(src), item)
// type owners: let ty = tree.types[for_ty.index()]; match ty.kind { .Path { name, .. } => name ... }
// expr walk: recursive over tree.exprs[id.index()], visited set; span = expr.span
// lines: precompute line_starts Vec<u32>; line_of(offset)
```

Keep `lex.blood` (README says lexer; vendored parser does not need it once exact path is used,
but M0 fallback still uses it). Add a compile-time smoke test: parse bleedwire's own
`src/core/parse.blood` and assert item count/name/spans/docs, plus a fixture with closures,
interpolation, generics, impl/trait members, tests.

### Optional M2 enrichment via CLI (not M1 core)

For typed edges and Blood's test planner, when a package is present and `blood` binary is
available: run `blood show --callers --kind all --json SYM` / `blood map --sig --docs --json`
(JSON shapes above) or `blood test --list`/planner APIs, and merge into the same Index with
provenance labels (`k2`). Avoid reading `~/.cache/blood/v1/ws/*/f37/k2` directly.
Note CLI callers give def line only, not call-site line, so keep Surface spans as primary.

### Blood 0.0.25 limitations / gotchas found

- Dev compiler source is ahead of 0.0.25 std: `std.rt.task_live_addr`, `std.rt.thread_cpu_ns`,
  `bind.unpack_u8_span` unbound when compiling dev `compiler/` with 0.0.25 (use tag `v0.0.25`
  source if ever path-depending; tag is fetchable online, commit `427981f4`, 2026-12-26).
- `.Path` deps require a workspace at a common ancestor; standalone package cannot path-depend
  on `../compiler`.
- Compiler package is monolithic (1,132 non-test files / 766k LOC) and `trust: .Compiler` with
  caps `[.Net]`; its deps `diff`, `binfmt`, `blood_core` are not in the offline package cache
  (only `verify` is cached).
- In a user package, `priv` fields/functions across files sharing `namespace blood` are refused
  by 0.0.25 privacy checking; vendoring needs `priv`→`pub` (outside string literals).
- `@derive(blood.Tokens)` custom deriver **works** in a user package without `trust: .Compiler`
  (only `std.meta` available); `@derive(bind.Pack)` is not needed for the parser subset.
- 0.0.25 parser has no `ParseScratch.skip_bodies` (dev-only fast outline mode).
- Compiler diagnostics fields (`Rejected.diags`, `Diag.*`) are not public in the real compiler;
  vendored shim makes them public.
- `blood show --expanded --json` returned an empty item list for `parse_source` in 0.0.25.
- `blood show --callers --json` only returns direct caller definitions and their definition
  lines (not call-site spans or transitive mode via CLI), though `CallersScope.All` exists
  internally.
- K2 store format is pre-1.0/internal (`store_v2`, `store vintage #e480e909`), large per
  workspace (hundreds of MB with cache), and not a public interchange format.
- Blood `@prelude`/`std.meta` in 0.0.25 sufficed for dev syntax (`Scalar`, `UnOp`, `BinOp`,
  `TyNode`), but `codec/type/derive.blood`'s `ScalarRow` references `compiler.BirScalar`, so
  the shim copies a reduced `ScalarRow` without `bir`.

---

## Appendix: experiment artifacts

- `experiment/research-a/experiment/vend` — working vendored parser package
  (`vendor/blood-syntax/**` 28 files, `src/shim.blood`, `src/codec_shim.blood`, `src/main.blood` probe;
  built `target/probe`; backup demo `src/main_demo.blood.bak`).
- `experiment/research-a/experiment/pathdep` — standalone `.Path` compiler dep refusal.
- `experiment/research-a/experiment/ws_pathdep` — workspace path-dep experiment
  (members app/compiler/verify/diff/binfmt/blood_core; blocked by dev-vs-0.0.25 std skew).
- `experiment/research-a/experiment` — copy of bleedwire used for CLI `map`/`show`
  probes (`experiment/src`, `experiment/package.blood`).
- `experiment/research-a/blood-v0.0.25-src` — sparse checkout of tag `v0.0.25`
  (`compiler/syntax`, `ir/diag.blood`, `ir/codes.blood`, `ir/ty.blood`, `ir/pat_role.blood`,
  `package.blood`, `workspace.blood`).
