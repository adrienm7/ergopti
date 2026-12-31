<!-- docs/plans/restructure-by-product.md -->

# Restructure the repository by product

Plan only; nothing here is implemented. Measured on `origin/dev` at
`0f3aa633d8`, 2026-12-14 Paris time. It builds on
[rename-ergopti-products.md](rename-ergopti-products.md) (names settled on
2026-12-14 in `da790b60b9`: layout « Ergopti » / « Ergopti+ » unchanged, app
« Ergoptia » on every OS, editor/analyser/installer « Ergopti Lab » at `/lab`,
identifier root `fr.ergopti`) and on the phase 2 structure migration
(complete; its lessons are in
[workflow memory](../memory/workflow-and-verification.md#project-structure-step-runner)), whose
`tools/audit/structure/` engine already moves files and rewrites their
references.

Today 11,638 of the 18,916 tracked files live under `static/`: the
application (`apps/ergoptia`, 11,079 files, about 70 % of them tests),
the layout (`static/ergopti`, 186), the layout catalogue (`static/layouts`,
192), corpora, benchmarks, images and documents. `src/` (186 files) is only
the SvelteKit site. Because SvelteKit copies `static/` verbatim, every driver
source and test file is also published on ergopti.fr.

The target is a root `src/` with one folder per product, while the site build
still receives every asset it serves. The first principle, and phase 1, is
that every repository path is defined exactly once.

## 1. First principle: one definition per repository path

### 1.1 The rule

A repository path is any path that starts at the repository root, or a
relative path whose `..` hops leave the product folder of the file that
spells it. Each such path is defined once, in a paths manifest; every
consumer derives it from there, through a generated constant or a resolver
call. Paths inside one product (an AutoHotkey `#Include` of a sibling, a Lua
`require` name, a page loading its own `script.js`) are module paths, not
repository paths, and are untouched: they survive a move of the product root.

### 1.2 The manifest

`manifest/paths.json`, beside `manifest/products.json` (the product-names
source of the rename plan's phase 0a). Both move out of
`apps/ergoptia/src/common/core/text/data/`, where phase 0a placed the
names source, because a source of paths cannot live inside a path it defines.
`manifest/paths.json` is the only literal repository path the ratchet allows
(the bootstrap); every resolver finds the repository root by walking up from
its own location to the first folder holding it, which also removes the
depth-dependent hops (`..\..\..`, `parents[3]`, `dirname(dirname(...))`) that
broke at each structure step (S36, S37).

```json
{
	"schema": 1,
	"roots": {
		"site": "apps/site/src/web",
		"ergopti": "src/ergopti",
		"ergoptia": "src/ergoptia",
		"lab": "src/lab",
		"shared": "src/shared",
		"tools": "tools",
		"docs": "docs"
	},
	"anchors": {
		"ergoptia.shared": "{ergoptia}/common",
		"ergoptia.windows": "{ergoptia}/windows",
		"ergoptia.macos": "{ergoptia}/macos",
		"ergoptia.linux": "{ergoptia}/linux",
		"ergoptia.hotstrings_catalogue": "{ergoptia.shared}/hotstrings/data/catalogue",
		"layouts.registry": "{shared}/layouts/registry",
		"corpus": "{shared}/corpus",
		"lab.ui": "{lab}/ui"
	},
	"public": [{ "url": "ergopti_plus/common/ui/", "from": "lab.ui", "exclude": ["**/tests/**"] }],
	"remote_contracts": {
		"layouts.registry": { "frozen": ["src/shared/layouts/registry"], "until": "D8" }
	},
	"literal_holders": [
		"docs/**/*.md",
		"tools/ci/windows/windows-key-combination-cohort-original-inputs.json"
	]
}
```

- `roots` are the product folders; `anchors` are the folders and files that
  are read across a product boundary (around 150 expected, not every file).
  A file inside an anchor is `anchor + relative suffix`, and the suffix is
  the owner's module path.
- `public` maps site URL prefixes to anchors (section 4).
- `remote_contracts` lists repository paths that published clients fetch
  from `raw.githubusercontent.com` on a branch (section 1.6).
- `literal_holders` lists the files allowed to keep literal paths because
  their reader is a human or a frozen format (section 1.4); the mover
  rewrites them and an existence gate checks every path they name.

### 1.3 How each consumer derives paths

| Consumer                          | Mechanism                                                                                                                                                                                                                                                                                       |
| --------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Node tools and gates, Playwright  | `require('#paths')`, a package.json subpath import (the `#lib/*` pattern the site already uses), so no relative hop reaches it.                                                                                                                                                                 |
| Site (SvelteKit, Vite, prerender) | `vite.config.js` reads the manifest for `kit.files.src`, `kit.files.assets` and the public map; server loads (`site-data.server.js`) and `import.meta.glob` roots come from a generated `apps/site/src/web/lib/_generated/paths.js` (glob patterns must be literal: the generator writes them). |
| AutoHotkey drivers and tests      | Generated `_generated/repo_paths.ahk` per driver (AHK has no JSON reader at include time), plus `RepoRoot()` that walks up to the manifest. `#Include` across a product boundary is refused by the ratchet.                                                                                     |
| Lua (macOS, Linux, shared)        | The test runners build `package.path` from the manifest; source-run code reads the generated `identifiers.lua` table, which gains a `repo` block.                                                                                                                                               |
| Python                            | `ergopti_paths`, an editable package declared in `pyproject.toml` and installed by `uv sync`, so `import ergopti_paths` needs no `sys.path` hop.                                                                                                                                                |
| Shell                             | Generated `tools/lib/_generated/paths.env`, sourced after a marker walk (`repo_root` function in `tools/lib/repo_root.sh`).                                                                                                                                                                     |
| PowerShell                        | Marker walk plus `ConvertFrom-Json` of the manifest (`tools/lib/RepoPaths.psm1`).                                                                                                                                                                                                               |
| Swift, Objective-C, C, Go         | Build scripts pass paths in; a generated C header serves the native DLL and owned-runtime builds. Source fingerprints (`native-source-pins.json`, `managed_ollama_runtime.json`) store anchor-relative paths.                                                                                   |
| Drivers at run time               | Installed apps read install-relative paths, not repository paths. Source runs and the registry `folder` read generated constants; `defaults.json` values become templates (`"{paths:layouts.registry}"`) resolved by `codegen-identifiers.cjs`.                                                 |
| Packaging and updaters            | `homebrew-cask.cjs`, `render-arch-pkgbuild.cjs`, the Flatpak, deb, rpm and AppImage scripts, `build_macos_app.sh`, the Windows bundle manifest and the updater seals read the manifest. No winget manifest is tracked today; when one is added it is generated.                                 |
| CI workflows                      | A first step runs `node tools/ci/runner/paths-env.cjs >> "$GITHUB_ENV"`; `working-directory`, `run`, artifact paths and `hashFiles(format(...))` use `env.P_*`. `on.*.paths` filters cannot read env: `codegen-workflow-path-filters.cjs` rewrites marked blocks, under the no-drift gate.      |
| Hooks and lint configs            | `.husky/pre-commit` calls a Node helper instead of a literal regex; `stryker.config.mjs` and ESLint import the manifest; ignore files (`.prettierignore`, `.eslintignore`, `.luacheckrc`) get generated blocks.                                                                                 |
| Docs                              | Literal paths stay (GitHub must render links), as `literal_holders`: the mover rewrites them and the existing link check verifies each one exists.                                                                                                                                              |

### 1.4 Measured inventory

`git ls-files` plus a scan of every tracked text file for literal repository
paths, by consumer kind (count of occurrences, files in parentheses).
`static/*` covers the `static/` roots in slash form; backslash and piecewise
forms (`'apps', 'ergoptia'`) are counted apart; `src/*` is the site;
`tools/*` covers tool subfolders. Script:
`git ls-files -z` then per-file regex counts, recorded in the phase 1a commit
as `tools/lint/baselines/repo-path-literal-baseline.json`.

| Consumer                     | `static/*` slash | backslash | piecewise | `src/*` | `packages/` | `tools/*`     |
| ---------------------------- | ---------------- | --------- | --------- | ------- | ----------- | ------------- |
| Node (tools, gates)          | 3,166 (651)      | 7 (6)     | 534 (372) | 95 (24) | 2 (2)       | 3,563 (1,215) |
| Data and config (JSON, TOML) | 3,373 (85)       | 0         | 1 (1)     | 315 (4) | 3 (2)       | 2,449 (201)   |
| Docs (live)                  | 3,232 (93)       | 0         | 0         | 14 (7)  | 3 (2)       | 641 (126)     |
| CI workflows                 | 350 (17)         | 0         | 0         | 0       | 0           | 912 (20)      |
| Python                       | 535 (194)        | 0         | 0         | 0       | 0           | 693 (270)     |
| Lua                          | 422 (239)        | 0         | 0         | 0       | 0           | 290 (235)     |
| Other text                   | 303 (43)         | 0         | 0         | 2 (2)   | 0           | 104 (79)      |
| AutoHotkey                   | 266 (245)        | 1 (1)     | 0         | 0       | 0           | 115 (101)     |
| Shell                        | 204 (76)         | 0         | 0         | 0       | 0           | 267 (57)      |
| Native (Swift, ObjC, C)      | 105 (69)         | 0         | 0         | 0       | 0           | 69 (52)       |
| Site (Svelte, Vite)          | 84 (28)          | 0         | 0         | 84 (83) | 18 (18)     | 12 (12)       |
| PowerShell, cmd              | 41 (22)          | 0         | 2 (2)     | 0       | 0           | 79 (51)       |
| Playwright                   | 15 (10)          | 0         | 7 (2)     | 3 (3)   | 0           | 24 (20)       |
| Packaging manifests          | 10 (3)           | 0         | 0         | 2 (2)   | 0           | 19 (5)        |
| History: `docs/audits`       | 17,843 (772)     | 0         | 0         | 77 (40) | 0           | 1,904 (200)   |
| History: structure-plan      | 34,684 (6)       | 0         | 154 (1)   | 6 (1)   | 0           | 977 (7)       |

Depth-dependent repository-root hops (two or more `../`, `parents[N]`,
nested `dirname`), outside `docs/audits`: AutoHotkey 753 (398 files), Node
371 (209), Python 257 (192), Lua 190 (143), shell 47 (40), PowerShell 20
(12), Swift/C 5 (5).

What the numbers say:

- Live consumers (without history) hold about 12,100 `static/*` literals in
  about 1,780 files, plus about 1,640 depth-dependent hops. History holds
  52,500 and stays as it is (allowlisted, never rewritten).
- A few path-keyed ledgers dominate the data row:
  `tools/ci/windows/windows-key-combination-cohort-original-inputs.json` (1,963),
  `linux_evidence.json` (318), `windows_bundle_manifest.json` (140),
  `studio-semantic-html-allowlist.json` (106). Ledgers that a generator owns
  store anchor-relative keys (`ergoptia.windows:shortcuts/x.ahk`); frozen
  replay inputs become `literal_holders`.
- The heaviest Node files are the gate registries (`verify-change.cjs` 247,
  `generators.cjs` 227, `lint-conventions.js` 182): converting these few
  files removes a large share of the Node count.
- Remote contracts exist (section 1.6), so not every literal is internal.

### 1.5 Ratchet

`tools/test/test-repo-path-literals.cjs`, modeled on
`test-repo-url-single-source.cjs` and run by the convention gate:

1. It reads the roots, anchors, every legacy root (`apps/ergoptia`,
   `static/ergopti`, `static/layouts`, `packages/analysis/corpus`, and the rest) and the
   `former` paths from the manifest.
2. It scans every tracked text file and fails on a literal repository path
   (slash, backslash and piecewise forms), on a `..` chain that resolves
   outside the file's product, and on a depth hop to the repository root,
   outside the manifest, generated outputs (read from `generators.cjs`),
   `literal_holders` and history globs (`docs/audits/**`,
   `docs/design/structure-plan/**`, dated entries of
   `maintainer-decisions.md`, ADRs).
3. `tools/lint/baselines/repo-path-literal-baseline.json` records the count per file
   and kind. A file may only go down; a new file starts at zero; a decrease
   must be committed to the baseline in the same commit (the
   `identifier-literal-baseline.json` mechanism). Phase 1 drives it to zero
   for code; only `literal_holders` remain.
4. A self-test plants one literal of each kind in a temporary file and
   asserts the gate fails, so the ratchet cannot be a false green.

### 1.6 Remote contracts

Published clients read three repository paths over
`raw.githubusercontent.com` on a branch:

- `src/shared/layouts/registry/` (`index.json`, each `<id>.keylayout`), from
  `common/layouts/data/defaults.json` `registry.folder`, on every OS;
- the parent of the `corpus` folder (built-in corpus texts for the Lab
  window of the app; until 2026-12-16 `static/` as `corpus_text_folder`,
  moved without a mirror by the maintainer's decision, so older apps lose
  the typed corpus texts);
- `static/install.sh` and `apps/ergoptia/src/linux/layouts/adapters/xkb_installation/install.sh`,
  pasted by users from the site's Linux instructions.

Moving these folders breaks every installed app. The plan: the drivers read
the folder from the generated constant from the bridge release on; the old
folder stays as a generated mirror on `main` and `dev` (a copy that
`build-remote-mirrors.cjs` writes and the no-drift gate checks) until the
rename plan's D8 window (two stable releases or 60 days) closes, after which
`remote_contracts` drops it.

Maintainer decision of 2026-12-20: the D8 window is not waited for. The
registry mirrors at `src/shared/layouts/registry` and
`static/layouts/registry` are removed now (listed as `dropped` in the
contract), and `static/ergopti/linux` moves without a mirror, so `static/`
and `src/` leave the repository at once. Installed v1.2.0 and v1.2.1-dev apps
lose the remote layout catalogue until they update, and the Linux `curl`
command pasted from the site before the move stops working; the site shows
the new command. The current registry path stays a contract, so a later move
needs a mirror again. Recommended later step (not in this campaign):
serve the registry from ergopti.fr through the public map, so a repository
move never again touches a client URL.

### 1.7 One-command mover

`node tools/maintainer/move-path.cjs --id <root-or-anchor> --to <new path>
[--dry-run]` (dry run by default; `--apply` to act), and `--plan
moves.json` for a batch applied as one unit. It reuses the
`tools/audit/structure/` engine (`edits.cjs`, `census.cjs`):

1. refuses when any path it will touch has staged or unstaged changes;
2. `git mv` of the folder;
3. updates `manifest/paths.json` (the old value goes to `former`, so the
   ratchet refuses its reappearance);
4. rewrites `literal_holders` and adds the old path to `remote_contracts`
   when the anchor is remote-facing;
5. runs `npm run gen` (generated constants, workflow path filters, ignore
   blocks, mirrors), then the ratchet and the path-existence gate;
6. stages exactly the paths it touched and commits nothing.

The dry run prints the moves, the files it would rewrite with a diffstat,
and the generators it would run. `docs/tooling/move-path.md` documents it in
the same commit; a test runs a dry run on a throwaway target and asserts
that the would-be diff touches only the manifest, the moved files, the
`literal_holders` and generated outputs.

### 1.8 Rename drill in CI

A job that proves the principle on every run rather than once:

1. Copy the checkout to a scratch folder (`tools/build/mounts/copy-tracked-tree.cjs`
   already does this) and `git init` it so `git mv` works.
2. `move-path.cjs --plan` with every root mapped to a throwaway name
   (`src/zz_site_<run id>`, `src/zz_ergoptia_<run id>`, …), `--apply`.
3. Assert: no tracked text file outside history still contains an old root
   or the old name; the ratchet passes.
4. Build the site and compare its output file list with the unmoved
   build's (the public map keeps URLs stable, so they must match).
5. Run a fast subset: Node unit gates, shared Lua contracts under LuaJIT,
   Python units, the shell lint, and one Playwright page smoke.

The Linux job runs in the common stage of every CI run (target under 15
minutes); a Windows job (AutoHotkey fast subset, PowerShell build scripts)
and a macOS job (Lua runner, `swift build` of the native helpers) run
in every complete run and on any change to `manifest/` or the mover.

## 2. Current map

| Path                                                                                 | Files | What it is                                                                                                  |
| ------------------------------------------------------------------------------------ | ----- | ----------------------------------------------------------------------------------------------------------- |
| `apps/site/src/web/routes`, `apps/site/src/web/lib`, `apps/site/src/web/app.html`    | 186   | SvelteKit site (`/ergopti/*`, `/ergopti-plus/*`, `/studio`, legacy redirects)                               |
| `apps/ergoptia/src/{windows,macos,linux}`                                            | 8,780 | Ergoptia drivers (6,592 of them tests)                                                                      |
| `apps/ergoptia/src/common`                                                           | 2,196 | Shared app code and data (1,055 tests); includes the Lab UI (`ui/layout_*`, about 125 files)                |
| `apps/ergoptia/old`, `docs`, `extensions`                                            | 103   | Old Kalamine layout files, app ADRs, extensions                                                             |
| `static/ergopti`                                                                     | 186   | Ergopti layout per OS (kbe/exe, keylayout bundles, XKB) and Python utilities                                |
| `static/layouts`                                                                     | 192   | Layout catalogue (`registry/`, remote contract), KLA files, visualizations, `sources/ergopti.toml`, `0_old` |
| `packages/analysis/corpus`, `static/benchmarks`                                      | 141   | Corpora (Lab analysis, app corpus texts), benchmark data                                                    |
| `apps/site/src/web/static/img`, `media`, `documents`, `demo`, `CNAME`, `favicon.ico` | 92    | Site-only assets                                                                                            |
| `packages/features/hotstrings/web`                                                   | 24    | Hotstring editor package used by the site                                                                   |
| `apps/video/`                                                                        | 58    | Remotion promotional video project                                                                          |
| `tools/`                                                                             | 2,062 | Gates (1,215 in `tools/test`), builds, codegen, diagnostics                                                 |
| `docs/`                                                                              | 4,685 | Audits (4,604), design, memory, plans, tooling                                                              |
| `_generated/` folders                                                                | 155   | Committed generator outputs beside their consumers                                                          |

## 3. Target tree

Superseded on 2026-12-17 by section 9 (apps and packages); kept for the
history of M1 to M3.

```
manifest/
  paths.json            the only repository-path definition
  products.json         product names (rename plan phase 0a)
src/
  site/                 SvelteKit: routes/, lib/, app.html, static/ (CNAME, favicon, img, media, documents, demo)
  ergopti/              the layout: sources/ (ergopti.toml), windows/, macos/, linux/ (generators, installers, bundles),
                        kla/, visualisation/, benchmarks/, archive/ (layouts/0_old, kalamine old), utilities/
  ergoptia/             the app: windows/, macos/, linux/, common/ (minus the Lab UI), extensions/, docs/adr/
                        tests stay beside each driver (windows/tests, …) as today
  lab/                  Ergopti Lab: ui/ (layout_editor, layout_analysis, layout_optimizer, layout_try,
                        layout_composer, layer_editor), its pure JS engine and analysis data
  shared/               cross-product data: layouts/registry/ (catalogue, remote contract), corpus/
packages/features/hotstrings/web/   its folder moved on 2026-12-25 (independent npm package and lockfile)
video/                     unchanged
tools/  docs/  .github/    unchanged roots; their paths come from the manifest
.site-static/              generated, gitignored: the site's public tree (section 4)
```

Notes:

- The app hosts Lab windows: the hosts (Lua `layouts/engine/composer`,
  AutoHotkey `layout_manager/editor_window.ahk`) stay in Ergoptia; the pages
  and their engine move to `src/lab`, and Ergoptia's packaging copies
  `lab.ui` through the manifest, as the site does.
- `common` keeps its name in this campaign (13,500 live mentions spell it);
  renaming it to `shared` later is one mover command once phase 1 is done.
- Folder names are product names, not role names: rename plan D5
  recommended role names (`static/app/`) so a rename would not move folders;
  with the manifest and the mover, a future rename is one command, so the
  folders say what they hold. This supersedes rename plan step 0d.

## 4. How the site gets its assets

Options:

| Option                                                 | For                                                                            | Against                                                                                                                                                                                  |
| ------------------------------------------------------ | ------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| A. `kit.files.assets` on one product folder            | No code                                                                        | One folder only; the site needs four products.                                                                                                                                           |
| B. Vite aliases, `?url` and `import.meta.glob` imports | Already used for downloads (`getVersions.js`)                                  | Fingerprinted names break the app UI pages, which load sibling files relatively and are also loaded by the drivers; URLs change at each build; a whole tree cannot be imported this way. |
| C. Vite plugin copying at build, serving in dev        | Live edits in dev                                                              | Prerender crawls before a late copy; two code paths unless one map drives both.                                                                                                          |
| D. Generated static dir                                | One explicit public map; URLs independent of repository layout; excludes tests | One build step; dev needs a refresh path.                                                                                                                                                |

Recommended: D, with C's dev middleware driven by the same map.
`tools/build/site/build-site-static.cjs` assembles `.site-static/` (gitignored)
from `manifest/paths.json` `public` (URL prefix, source anchor, include and
exclude globs) and `apps/site/src/web/static/`; `kit.files.assets` points there and
`kit.files.src` to `apps/site/src/web` (both options exist in SvelteKit 3.1.1).
`predev` and `prebuild` run it; in dev a small Vite plugin serves the same
map straight from the sources, so an edit shows without a rebuild. Copies,
never junctions: a junction inside a worktree is what `git worktree remove`
follows and deletes (see the worktree junction memory).

Consequences:

- The public URLs are a contract of the map, not of the folders: the first
  version reproduces today's URLs exactly (`/ergopti_plus/common/ui/…`,
  `/layouts/…`, `/ergopti/windows/*.exe`), and the proof of that commit is an
  identical file list in `build/` minus the excluded tests. URL renames
  (`/ergoptia/…`) then follow the rename plan's D4 with aliases in the map.
- Tests and tools stop being published: about 7,600 driver test files leave
  the deployed site.
- `CNAME` keeps its byte check (`cmp apps/site/src/web/static/CNAME build/CNAME`
  through the paths env).

## 5. Sequencing with the Ergoptia rename

Recommended order:

1. Preconditions: structure steps S35 to S38 landed on `dev`, outside a
   release qualification (a `dev` push cancels its CI run).
2. Paths phase 1 (this plan, section 1) together with rename phase 0a to 0c:
   both create `manifest/`, extend `codegen-identifiers.cjs`, and add a
   literal ratchet; one set of commits, two sources.
3. Product moves (section 6) with the mover, straight to the final names
   (`src/ergoptia`, not an intermediate `src/ergopti_plus`). Folder names
   are internal, so they can precede the user-visible rename.
4. Rename phase 1 (bridge release) also ships the drivers that read the
   registry folder from the generated constant, which starts the remote
   mirrors' window.
5. Rename phase 3 (user-visible « Ergoptia ») and the URL changes; phase 4
   closes both windows (old asset names and old raw paths) together.

Moving before the rename would leave the folders named `src/ergopti_plus`;
moving after it would make the rename edit thousands of literal paths that
phase 1 is about to remove anyway.

## 6. Batch migration mechanics and rollback

M1 to M3 are done. M4 to M7 are replaced by the order of section 9.8; the
mechanics and the rollback below still apply to each move.

Each batch is one `move-path.cjs --plan` run, one atomic commit, CI-green,
with the site build file list compared with the previous one:

| Batch | Moves                                                                                                                           | Main risk                                                                |
| ----- | ------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------ |
| M1    | `src/{routes,lib,app.html}` to `src/site/`; `kit.files.src`; `#lib/*` import                                                    | `enhanced:img` relative sources, the benchmark glob root                 |
| M2    | Site-only assets (`img`, `media`, `documents`, `demo`, `CNAME`, `favicon.ico`) to `src/site/static/`; generated `.site-static/` | Deploy CNAME check                                                       |
| M3    | `src/shared/layouts/registry`, `corpus` to `src/shared/`; remote mirrors                                                        | Installed clients (mirror), source-run registry detection                |
| M4    | `static/ergopti`, layout parts of `static/layouts`, `static/benchmarks`, `apps/ergoptia/old` to `src/ergopti/`                  | `linux-layout.yml` filters, the XKB and keylayout generators             |
| M5    | Lab UI and its engine from `common/ui/layout_*` to `src/lab/`                                                                   | Cross-imports with app UI helpers (`a11y_prefs.js`, i18n), packaging     |
| M6    | `apps/ergoptia` to `src/ergoptia/`                                                                                              | Updater seals and source pins (reseal in the same commit), signing paths |
| M7    | Remove the empty `static/`; the ratchet's legacy roots become `former`                                                          | None                                                                     |

M5 is a split rather than a move: its own short step list (shared helpers
first go to `src/shared/ui/`, then the pages move), reviewed like a
structure step.

Rollback: a batch is one commit, so `git revert` of that commit is the
rollback; the mover's inverse plan (`--to` the old paths) is equivalent and
is what the drill exercises. Generated outputs and `.site-static/` are
regenerated, never reverted by hand. A batch already in a release is not
reverted; the next batch fixes forward, since the mirrors keep old clients
working.

## 7. Decisions for the maintainer

- **R1. `src/site` or `src/web`?** Recommended: `src/site`. « web » already
  names the app's webview pages and `packages/features/hotstrings/web`, so it would be
  ambiguous; « site » names exactly ergopti.fr.
- **R2. Layout of `src/`?** Recommended: one folder per product
  (`site`, `ergopti`, `ergoptia`, `lab`) plus `shared` for data read by
  several products (layout catalogue, corpora); OS folders inside each
  product. Alternative: OS at the top (`src/windows/{ergopti,ergoptia}`),
  which splits each product and its shared code.
- **R3. Where do generated artifacts live?** Recommended: committed outputs
  stay in `_generated/` beside their consumers (AutoHotkey `#Include`, Lua
  `require` and packaging need them in the runtime tree), with their paths
  in the manifest; build-only outputs (`.site-static/`) are gitignored and
  rebuilt. Alternative: one central `generated/` tree, which needs a second
  include path per language.
- **R4. Tests beside products or in a central tree?** Recommended: beside
  products (`src/ergoptia/windows/tests`), as today: the runners, the
  harness and the structure plan are built on it, and the public map keeps
  them off the site. Repository gates stay in `tools/test`. Alternative: a
  top-level `tests/<product>/`, which doubles every move.
- **R5. Where does the paths manifest live?** Recommended: `manifest/` at the
  root, with `products.json` moved there from `common/core/text/data/`
  (amends rename plan 0a), because a path source cannot sit inside a path it
  defines.
- **R6. Keep `common` as a name?** Recommended: yes for this campaign; a
  later one-command move to `shared` once phase 1 is done.
- **R7. `packages/features/hotstrings/web` and `video/`?** Recommended: unchanged
  roots (independent npm projects with their own lockfiles), listed in the
  manifest like any root.
- **R8. Remote raw paths after the window?** Recommended: mirrors for the D8
  window, then serve the registry and install scripts from ergopti.fr
  through the public map in a later release.

## 8. Phase 1 commits

1. `manifest/paths.json` with today's paths (values unchanged), resolvers for
   Node, Python, Lua, AutoHotkey, shell and PowerShell, the generated outputs;
   every output byte-identical where it replaces a literal.
2. The ratchet with its measured baseline and self-test.
3. Consumers by kind, one commit each, largest first: gate registries
   (`verify-change.cjs`, `generators.cjs`, `lint-conventions.js`), Node
   gates, CI workflows and generated path filters, Python, Lua, AutoHotkey
   (hops included), shell and PowerShell, native builds and packaging, site,
   Playwright, hooks and lint configs, path-keyed ledgers. Each lowers the
   baseline.
4. The mover and its documentation page.
5. The rename drill (Linux in the common stage; Windows and macOS in a complete run).

Phase 1 changes no path. It is done when the baseline is zero outside
`literal_holders` and the drill is green on all three OS; only then does M1
start.

## Decided by the maintainer (2026-12-14)

R1 to R8 follow the recommendations: `src/site`; one folder per product plus
`src/shared`, OS folders inside each product; committed generated files in
`_generated/` beside their consumer; tests beside each product, repo-wide
checks in `tools/test`; the paths manifest in a root `manifest/` folder;
`common` keeps its name; `packages/` and `video/` stay; after the D8 window,
installed apps download the registry and install scripts from ergopti.fr.

## 9. Target architecture: apps and packages (maintainer, 2026-12-17)

Decided by the maintainer on 2026-12-17. This section replaces the target
of section 3 and batches M4 to M7 of section 6 where they conflict; what is
already done (phase 1, the manifest, the mover, the rename drill, M1 to M3)
stays, and the folders it created move again with the same mover.

### 9.1 Tree

```
apps/
  <app>/                the app, named by its slug:
                        src/{common,windows,macos,linux}/ (today its
                        current root)
  lab/                  the Lab: assembles editor, keyviz, analyzer,
                        optimizer and generator
  site/                 ergopti.fr (moved from src/site; code in src/web/)
  video/                the promotional video (today video/)
packages/
  layout/
    format/             spec, schema, reader and validator of the Ergopti
                        source format: a keylayout with tap-holds,
                        hotstrings, magic and repeat keys
    layouts/            the layout and its variant sources
                        (today static/ergopti, static/layouts)
    generator/          format to .keylayout, XKB, KLC and DLL
    editor/
    keyviz/             SVG keyboard display from a .keylayout or an
                        Ergopti source
  analysis/
    corpus/
    analyzer/           SFB, distances, rolls
    optimizer/
  features/
    hotstrings/         engine in src/, hand-edited lists in catalog/
                        (@ergopti/hotstrings-catalog)
    shortcuts/          catalog/ is @ergopti/shortcuts-catalog
    workflows/          catalog/ is @ergopti/workflows-catalog
    tapholds/  gestures/
    actions/            the OS actions the app triggers (brightness,
                        volume, media, scrolling, windows): catalog/,
                        code in src/<os>/ (today
                        common/shortcuts/data/actions)
  services/
    metrics/
    ai/                 local Ollama and MLX models: catalogue, install on
                        the three OS
    updater/            signed updater on the three OS, Sparkle on macOS
    i18n/               locale mechanics only: loading, fallback,
                        {@app} and {@layout} placeholders, grammar rules,
                        locale list
manifest/  tools/  docs/   unchanged roots
```

`src/`, `static/` and `video/` leave the root. Each package is published
under a flat name, `@ergopti/<name>` (`@ergopti/keyviz`,
`@ergopti/metrics`); the four group folders are not part of the name.

### 9.2 Inside a module

Hand-edited data never sits loose beside `locales/` and `src/`; the code
goes under `src/`, with `src/common/` for what all platforms share and one
`src/<platform>/` per platform the module has (`windows`, `macos`, `linux`,
`web`). Each module also has `locales/`, `tests/`, a `package.json` and a
`README.md`. Python parts may offer pip extras. Example:

```
packages/features/hotstrings/            @ergopti/hotstrings (the engine)
  catalog/              @ergopti/hotstrings-catalog, its own package.json
    languages/{common,french,english,…}/ common: valid in every language
                                         (symbols, arrows, emojis)
    categories.json     categories and their defaults
    locales/            category names and descriptions shown in menus
    README.md
  src/{common,windows,macos,linux,web}/
  tests/                engine tests, and the catalog's format,
                        duplicate and conflict tests
  package.json  README.md
```

A feature with hand-edited data keeps it in a nested `catalog/` package
inside the feature folder, published separately: the French hotstrings
are in `packages/features/hotstrings/catalog/languages/french/`, with no
`core/data/catalogue` nesting. The same shape gives `shortcuts/catalog/`
(`@ergopti/shortcuts-catalog`), `workflows/catalog/`
(`@ergopti/workflows-catalog`) and `actions/catalog/` (its engine needs
per-OS code). A catalog is usable without its engine (exports to espanso
or AutoHotkey later). The engine reads its catalog, never the reverse, and
a gate enforces that direction. `corpus` and `layouts` stay full modules
because several modules share their data: `corpus/languages/{french,
english,…}/`, and `packages/layout/layouts/` holds the layout folders
directly (`ergopti/` and its variants). Other hand-edited data gets one
explicitly named folder (`keyviz/geometries/`). Final shape validated by
the maintainer on 2026-12-17; it replaces an earlier `core/` plus platform
folders shape and a separate `hotstrings-catalog` module.

A feature's engine for the browser may be a nested `web/` package of its own, as
`packages/features/hotstrings/web/` is (`@ergopti/hotstrings-web`, 2026-12-25): it
installs alone, without the feature's catalog.

A feature becomes a package when it has its own engine that is reusable
outside the app. Settings and views (Debug, Settings, Language, About,
Pause) stay in the app.

### 9.3 Locales

A string lives in the folder of the code that shows it: shared UI strings
in `locales/` at the module root, platform-only strings in
`src/<platform>/locales/`, and a large
module splits its locales by feature. The apps merge the small files at
runtime. The global gates keep key parity across the 21 locales, refuse
typed product names, check French punctuation, and a new gate refuses the
same string in two folders.

### 9.4 Boundaries

A package exposes only its public entry. Gates refuse an app that reaches
into a package's internals and a package that depends on an app. The root
npm workspaces declare `apps/*` and `packages/**`.

### 9.5 Publishing

The packages are published automatically by CI to npm (scope `@ergopti`)
and PyPI with trusted publishing (OIDC, no stored token), each with its own
version, changelog and stable public API. The maintainer creates the npm
organization and the PyPI projects and links them to GitHub trusted
publishing.

The maintainer confirmed on 2026-12-17 that creating these accounts and
building the package release CI is important.

### 9.6 Actions catalogue

`@ergopti/actions` aims at as many actions as possible, each OS exposing its
native ones: every action of the macOS Shortcuts app, and the equivalent
Windows and Linux sources.

Beyond OS actions, an action can send a key, a key combination or shortcut,
a text, run a workflow, emit a gesture, open an app, a URL or a file, run a
script or command, or chain other actions. One action model (the `src/common/`
schema and ids) serves every binding: shortcuts, tap-holds, gestures, the
magic key, hotstrings and menus.

### 9.7 READMEs

Every app and package has its own English README. The root `README.md`
becomes short and professional, in English: it links each module and app
README by audience and carries badges (CI status, latest release, npm and
PyPI, license). Its long content moves to the module READMEs and `docs/`.

### 9.8 Order of moves

After the dev prerelease, one module per green batch, each first proven
movable by the rename drill:

1. `keyviz`: done on 2026-12-19 (63fd8216fa), in `packages/layout/keyviz`; its
   geometries are code and stay in `src/common/geometries/`, since the
   structure gate allows no other module-root folder
2. `metrics` (priority: an external consumer needs it)
3. `corpus` (done 2026-12-19: `packages/analysis/corpus`, bb5e0174, its
   data in `catalog/languages/<language>/` and `catalog/common/`, 24186db6)
4. `layout/format`, `layout/layouts` and `layout/generator` (`layouts` done
   on 2026-12-19 in 8099bc7e3e: the registry in `catalog/common/`, the KLA
   exports in `catalog/platforms/web/`, the history in
   `packages/layout/layouts/docs/history/`; `format` in aef418e7f8: the source loader and
   the specification, the browser model following in a step 4; `generator`
   in 412a12fc60: the Windows KLC generator and DLL writer, and in
   9df76c7961 the macOS keylayout generator; the Linux XKB generator stays
   with its installer until the app batch)
5. `analysis` (`analyzer`, `optimizer`); `static/benchmarks`, old
   analyzer screenshots and a PDF with no code, went to
   `packages/analysis/analyzer/docs/layout-analysers/benchmarks` instead (0b4b0933,
   2026-12-19). The analyzer and the optimizer moved to
   `packages/analysis/` on 2026-12-19 (428c932a) through the module
   mounts of section 9.12, which the later batches reuse
6. `features` (started 2026-12-20: `hotstrings-web` in 4c76f773, the shared
   hotstring engine and vectors in 3b946f2d, the catalogue as
   `@ergopti/hotstrings-catalog` in 397735c8, all three through module mounts)
7. `services` (`ai`, `updater`, `i18n`); `i18n` moved first, on
   2026-12-20 (bb8f69ba), its driver code mounted byte-identical, then `ai` (cb48bbb3),
   its menus and windows left in the app as views, and `updater`
   (96a47cdd), its windows left in the app too
8. the apps: `site`, then `lab`, then the app itself, the largest,
   with its current root; the empty `static/` and `src/` are then removed.
   `site` is done (2026-12-19, 0ae6cb8e): `apps/site`, web-only, with its
   SvelteKit sources and public assets in `src/web/`. `lab` is done
   (2026-12-20, 3d4ee1e0) behind module mounts (section 9.12): the Lab's
   editor and try-a-layout pages in `apps/lab`, and the layout editor's
   model, composer and layer editor, with their eight codegen outputs, in
   `packages/layout/editor`. The app and the site still load both from
   `common/ui/{layout_editor,layout_composer,layer_editor,layout_try}/`.
   The app windows that host the editor (the layout manager and the layout
   editor window) and the metrics dashboards stay in the app tree for the
   app batch.
   The app itself moved on 2026-12-20 from `static/ergopti_plus` to
   `apps/ergoptia` (branch `restructure-app`), in two parts decided then:
   - Part 1, done: the folder move with its inner layout unchanged
     (`common`, `windows`, `macos`, `linux`, `docs`, `extensions`, `old`),
     one commit of renames by `move-folder.cjs --rewrite-literals`, then
     separate path fixes. The drivers no longer spell the folder name:
     Windows derives `_AppDir` from the manifest in a compiled run and from
     the script folder in a source run, and the Windows bundle and the macOS
     app (`Contents/Resources/apps/ergoptia`) both mirror the repository
     layout, as before the move. The site keeps the app's public URLs
     (`/ergopti_plus/…`) through a public map entry. The manifest's `legacy`
     list keeps `ergoptia`, and the structure gate accepts a legacy app
     under `apps/` without a `module.json` until it has one.
   - Part 2, next: the inner split. First the driver trees and `common`
     move together into `src/` (below: why `common` keeps its
     name for now). Then each driver's tests go to `tests/<os>/` and the
     menus and defaults to `catalog/`, with a `module.json` and a
     `package.json`, after which `ergoptia` leaves `legacy`.
   - Part 3, done (2026-12-21): `static/ergopti/linux`, which the leftovers
     batch kept for after this one, split in three without a mirror
     (maintainer decision of 2026-12-20, section 1.6). Its version folders
     joined the released layouts at
     `packages/layout/layouts/catalog/platforms/linux` (`ergopti.linux`), its
     XKB generator `packages/layout/generator/src/linux/xkb_generation`
     (`ergopti.linux.xkb_generation`) and its installer the app's Linux
     layouts adapters, `apps/ergoptia/src/linux/layouts/adapters/xkb_installation`
     (`ergopti.linux.xkb_installation`). Two mover commits of pure renames
     did it, the inner folders first (one plan cannot move a folder and one
     inside it), then separate path fixes. `install.sh` reads both folders
     from the generated `paths.env`: in a checkout it walks up to it, in a
     packaged copy it finds the version folders beside it (`xkb_system/`),
     and a pasted `curl` fetches `paths.env` first, then the two folders.
     The site's command takes the installer's folder from the manifest; the
     site keeps the `/ergopti/linux/…` URLs (the layout editor's XKB data)
     through public map entries. Both folders the command fetches are
     frozen contracts, their old paths `dropped`.

   `src/` left with the registry mirrors and `static/` with part 3: the
   `site_static` and `ergopti` roots are gone, and the site's build stamp
   (`version.json`) is written into `site.assets`.

Leftovers of `static/` and `src/` (2026-12-20, 19ddf6eb). The released
layout files of `static/ergopti` joined `@ergopti/layouts`: the KbdEdit
installers and sources in `catalog/platforms/windows/`, the macOS bundles in
`catalog/platforms/macos/bundles/` and the archived macOS keylayouts in
`catalog/platforms/macos/archive/`, named by the anchors
`layouts.windows_installers`, `layouts.macos_bundles` and
`layouts.macos_archive`; the site keeps their `/ergopti/windows/`,
`/ergopti/macos/bundles/` and `/ergopti/macos/0_old/` URLs through public map
entries. The registry mirrors `src/shared/layouts/registry` and
`static/layouts/registry` were then removed by the maintainer's decision of
2026-12-20 (section 1.6), which took `src/` and `static/layouts` with them.
`static/ergopti/linux` (the installer reads the XKB files beside it, and the
Linux driver reaches it by relative path) moves after the app batch, and
`static/ergopti_plus/old` went with the app, then on 2026-12-22 to
`packages/layout/layouts/docs/history/kalamine` (`layouts.kalamine`): the site's
Kalamine version list and the keylayout parity test read it there, and the site
keeps its `/ergopti_plus/old/kalamine/` URLs through a public map entry.

Done out of that order: `video` moved to `apps/video/` in the module
template (82ba0c93, 2026-12-19). It stays an independent project with its
own lockfile, left out of the root workspaces, which the structure gate
allows since b9713f2c.

Batch 2, `metrics`, moved to `packages/services/metrics/` (07a1e783,
2026-12-20) behind module mounts (section 9.12): the shared Lua engine, its
SQL and data and the five dashboard helper scripts, with mounts at
`common/metrics/` and `common/ui/metrics_*.js`. Three commits before it
made the engine pure (each driver hands its file reader, path resolver and
time zone in; `test-metrics-shared-purity`). The planned rename of the
shared Lua modules to a package-specific name was dropped: the mount keeps
`metrics.engine.*` resolving from the shared tree on every driver, worker
and launcher, and the driver engines keep their own `<os>/metrics/` root, so
a package-relative name is needed only once a later step removes the mount.
Each driver's engine and adapters joined it on 2026-12-22 behind mounts, once
the metrics vault had landed, and so did the shared test tables of `metrics`,
`ai` and `updater` (`tests/common/unit/`). Left for later steps: the metrics
dashboards (they load the shared UI's theme, i18n and host bridge by relative
path, so they move with the Lab), the shared metrics Lua tests and the
`keystats` corpus under `common/tests/`, and the core and settings helpers the
engine requires (listed in its README).

Each driver's own unit tests followed on 2026-12-25, for the nine modules whose
driver code already sat in a package: they live in
`packages/<group>/<module>/tests/<os>/unit/` and run in place, without a mount.
The runners, timings, groups and `--files` lists keep the name
`tests/unit/<module>/…`; `tools/lib/drivers/driver-tests.cjs` holds the one rule. What
another script starts by path stays in the driver: the PowerShell and Python
helpers, and the AutoHotkey tests a fixture includes.

Part 2 of the app, decided on 2026-12-22 after a rehearsal: `move-folder.cjs`
moves `common`, `windows`, `macos`, `linux` and `extensions` together into
`apps/ergoptia/src/`, and `common` keeps its name there. They stay beside each
other, so every relative path between them stays valid, in a checkout and in a
package. This is the one exception to the `src/common` of the template (9.9).
Renaming only the checkout's folder was rehearsed first and dropped: the same
sources run from a checkout and from a package, so every resolver in Lua,
Python, shell, Go and AutoHotkey would have to accept both names for ever.
The rename to `common` is one later change, the last one before 2.0
(maintainer, 2026-12-23; it was planned after the next release until then):
the repository, the Windows and the macOS packages say `common`, while the
Linux package keeps writing that one folder as `common`. The Linux updaters
already installed accept a package only when its top level is exactly `linux`,
`common`, `bin` and `install.sh`, so another name would block every one of
them. The exception ends when updates from 1.x are no longer supported.

Drill readiness of the runtime modules (2026-12-19). The shared
`hotstrings`, `ai`, `updater` and `i18n` folders have their own anchors and,
like `lab.ui`, no literal left in the tools, tests and codegen beyond the
ones each commit lists (workflows, frozen data, hash-pinned or fixture-run
sources). None is in `movable`: the drivers still reach them relative to the
app's shared folder (Lua `require` by module name, AHK `#Include
../common/...`, page URL hops), so the complete run's Windows and macOS drill
gates would fail on a move. The drivers must resolve module roots through the
module-mount mechanism before these ids join `movable`.

### 9.9 Universal module template (maintainer, 2026-12-18)

Validated by the maintainer on 2026-12-18; it makes section 9.2 precise.
Every package and every app follows one template, uses only the folders it
needs, and never invents others:

```
<module>/
  catalog/              hand-edited data
    common/             valid everywhere
    languages/<lang>/   per language
    platforms/<os>/     per OS
    defaults.toml
  schema/               the format of each catalog file, validated
  locales/              shared UI strings
  docs/                 the module's own research and screenshots (2026-12-20)
  src/
    common/             pure shared code: no OS call
    windows/  macos/  linux/  web/   each may hold its own locales/
    node/               the npm entry that reads the package's files (2026-12-24)
  tests/
    common/  windows/  macos/  linux/  web/
                        each with unit/, integration/, e2e/
  module.json  package.json  CHANGELOG.md  README.md
```

`tests/common/` tests the platform-agnostic code of `src/common/`; there
is no `cases/` folder. A table shared across implementations (input →
expected, needed because the same logic exists in AutoHotkey, Lua and
JavaScript) is a `*.cases.json` file inside `tests/common/unit/`, which
each platform's unit tests read from there.

One name only for what is shared: `common` (`src/common/`,
`catalog/common/`, `tests/common/`), never `core` (maintainer correction,
2026-12-18). The `core` folders of the Ergoptia application are not that shared
folder: they hold its logger, files, processes and start, and stay (section 9.13).
They are the one common code that calls the system, and only by the calls that
section lists. Its windows, in `src/common/ui/`, are pages: their scripts may call the browser,
and nothing else that common code may not. Three axes: data in `catalog/` against code in `src/`; what is common
(`src/common/`, `catalog/common/`) against per-OS folders; common against
`languages/<lang>/`. Where a catalog is published apart (section 9.2), it
keeps its own `package.json`. Apps follow it too:
`apps/<app>/src/common/` holds the shared app code and
`apps/<app>/catalog/` holds the menus (today's `menu.toml`) and the
defaults.

Gates:

- an unknown folder at a module root is refused;
- `src/common/` stays pure, by generalizing the macOS OS-API purity ledger;
- each module declares its OS parity in `module.json`, with a written
  reason for every gap;
- every platform's unit tests replay the shared
  `tests/common/unit/*.cases.json` tables;
- the same entry points everywhere: `src/common/index` and `src/<os>/index`. Nothing
  imports the side of an application, so its `module.json` names in `starts` the
  file each system starts;
- generated files live only in `_generated/`; in the Ergoptia application, a file
  written by hand around a generated block stays in place, as does a file a Go
  package embeds (its published program is proven by the hash of its sources), a copy of a package
  or a mirror of a published address counts for its package only, and a
  third-party file whose bytes match its pinned hash is not judged as its code;
- `npm run new:module` scaffolds the template.

Mutation testing per module: a mutation config at the module root lists
the code to mutate, and the score must be 100 %. Beyond JavaScript
(Stryker), an in-house mutator covers Lua (macOS, Linux) and AutoHotkey
(Windows) and reruns that OS's unit tests; it starts with `hotstrings`,
`tapholds`, `updater` and `actions`.

### 9.10 Engineering platform (maintainer, 2026-12-18)

Validated by the maintainer on 2026-12-18. First come 1, 2, 6 and 7, and
item 1 is the top priority right after the prerelease (« 2 h of CI each
time is untenable »).

1. A monorepo task runner with a dependency graph and a cache (Turborepo
   or Nx): local runs and CI run only the affected modules.
2. Changesets for per-package versions and changelogs, publishing to npm
   and PyPI from CI; the Conventional Commit scope is the module name,
   enforced.
   The scope is one entry of a closed list: exactly the repository's
   modules, derived from the `module.json` files (no hand-kept list), plus
   a minimal explicit set of root scopes (`ci`, `repo`, `docs`, `deps`,
   `release`). The commit-msg hook and CI refuse any other scope. Several
   scopes may be given, comma-separated (`feat(ci,docs,hotstrings): …`),
   each from the list, at most 3, in alphabetical order (a gate checks
   it); atomic commits stay the rule. The same
   source generates a commitlint configuration and the VS Code and Zed
   scope lists, so editors offer the scopes as a dropdown.
3. A controlled public API: published types (TypeScript or typed JSDoc)
   and breaking-change detection that forces a major bump.
4. Versioned formats (the Ergopti source format, the metrics journal, the
   catalogs) with written evolution and migration rules.
5. A generated dependency graph, `docs/architecture.svg`, and a gate that
   refuses cycles and forbidden edges.
6. One file pins the toolchain (mise, for instance: Node, Python, Lua,
   LuaJIT), and `npm run doctor` reports missing host prerequisites (the
   Microsoft Store `python3` stub, `pwsh`, symlink rights).
7. Shared lint, format and TypeScript configuration at the root, which
   every module extends.
8. A documentation site at ergopti.fr/docs generated from the module
   READMEs and how-tos.
9. Supply chain: npm provenance, an SBOM per release, Dependabot grouped
   per module, the OpenSSF Scorecard badge.
10. Contributor onboarding: issue and PR templates with module labels,
    good-first-issue, CODEOWNERS.
11. A deprecation policy (a warning for at least one major version before
    removal), checked by a gate.

### 9.11 Affected-only CI now, a cached task runner later (2026-12-18)

Item 1 of section 9.10 lands in two steps, because a task runner needs
modules with their own `package.json` and today almost everything still sits
in the application tree.

**Step 1, done: one change impact planner.** `tools/ci/scope/change-impact.cjs`
decides, from the files a push or a pull request changes, which native OS
lanes CI runs; verify-change uses its file-to-lane rule and prints its plan in
the pre-push hook, so there is no second map. A dev push measures each lane
from that lane's last green verdict, a pull request from its base. Shared
infrastructure (workflows, `manifest/`, `tools/ci`, `tools/lib`, the lockfile,
toolchain pins) and every unclassified path run the full matrix; main, manual
runs and every publishing run (dev prerelease included) are complete runs and
keep every lane; no timer starts one (maintainer, 2026-12-24). The run summary gives the reason of every lane. Common
always runs.

**Step 2, done (2026-12-18): narrow inside a lane and inside Common.**

1. Unit scope (`tools/ci/scope/unit-scope.cjs`): when every file a running lane
   reads is a feature source or a runnable test, the lane's Unit stage runs
   only the rows that hold verify-change's selection (the features' tests,
   each changed test, the tests loading a feature's helpers), each with that
   file list (`run_all.ahk --files`, `ERGOPTI_TEST_FILES` for the Lua
   runners). Windows takes its matrix rows from the plan; Linux and macOS keep
   their static rows and a row outside the scope runs nothing, Linux recording
   a scoped-out envelope `linux-ok` admits only against the persisted plan.
   Integration, E2E, Build and Install and launch still run whole: they are
   what catches a broken package. The JS gate is not narrowed yet: Common's
   Unit stage is off the critical path once the site chain is skipped.
2. The site chain (`common-e2e`, `common-e2e-studio`, Build, browser tests,
   accessibility shards and judge) runs only when a changed file reaches a
   site page or a shared UI window: the web sources, the shared tree's UI,
   data and locales, the tools the site jobs run (pre and post npm hooks
   included), and a docs or driver file a web source reads by a quoted path,
   a glob (`import.meta.glob`) or a manifest id. It counts from the newest dev
   push whose site judge passed. The JS completeness check moved from
   `common-e2e` to the Common verdict, which also requires every site job
   skipped or successful as the persisted plan says (`common-site-verdict.cjs`).
   A dev push that skipped the chain deploys the site the named green run
   tested (`site_source_run` in the plan): its site inputs are the same, and
   its own superseded deployment would otherwise never publish.

**Step 3, after the moves of section 9.8: Turborepo.** Chosen over Nx for this
repository: it adds one `turbo.json` and reads the npm workspaces section 9.4
declares, while Nx brings its own project graph, plugins and generators that
duplicate `module.json`. Design:

- Tasks per module: `lint`, `test:unit`, `test:integration`, `build`, each a
  `package.json` script; `dependsOn: ["^build"]` orders them along the
  workspace graph, the same graph `docs/architecture.svg` (item 5) draws.
- Inputs: each task hashes its module's `src/`, `catalog/`, `schema/`,
  `locales/` and `tests/`, plus the root toolchain pins (`.node-version`, the
  mise file of item 6) and `package-lock.json` as global dependencies.
- Cache: local in `node_modules/.cache/turbo` for the hook; in CI, GitHub's
  Actions cache keyed by the task hash (no external remote cache, no account,
  no stored token).
- Affected selection: `turbo run test:unit --filter=...[<base>]` with the
  base the planner already computes (last green verdict, or the pull request
  base); the planner then hands Turborepo the module list and keeps the lane
  decision for the native drivers, which stay outside the JS graph.
- AutoHotkey and Lua suites become module tasks that call their runners with
  the module's test folder, so a module cached green is not re-run on any OS.
- Not before: until at least `keyviz`, `metrics` and `corpus` are packages, a
  task runner would cache one giant workspace and save nothing.

### 9.12 Module mounts: app code that lives in a package (2026-12-19)

The analyzer and the optimizer were the first package code the app itself
runs, and every later batch (`metrics`, `features`, `services`, the Lab)
has the same shape, so they share one mechanism.

**Why a copy.** The consumers reach the Lab pages in four ways, and each one
needs the files at the app-tree path. On Windows the WebView2 host maps
`common` to a virtual host, so the page's relative `../layout_analysis/…`
URLs resolve only inside that folder. The macOS and Linux hosts inline every
`<script src>` and stylesheet by reading the file at its relative path. The
installers and the release ship the app tree as it is, and the site
publishes it through the public map at unchanged URLs. A host-side
resolution would need a custom URL scheme or a request handler in all three
drivers (Hammerspoon's webview has no URL scheme handler) plus the workers'
`importScripts` and the release packaging, with no way to check Windows and
macOS from a Linux change.

**The mechanism.** `manifest/paths.json` lists `mounts`. Each one names a
`to` folder in the app tree and the package folders (`from`) whose files it
receives, merged (`src/common/` and `src/web/` land side by side, so the
relative links stay as they were). `tools/build/mounts/build-module-mounts.cjs`
writes exact bytes and modes, removes any other file from a mount folder,
and refuses two sources naming one file, a missing source or a source inside
a mount. A `from` that is one file is copied to `to` itself and owns only
that file, so a single script can join a folder other code still holds
(`common/ui/i18n.js`). Files Git ignores are neither copied nor removed, so
a runtime cache beside a mounted file stays and a package's bytecode never
reaches the app tree. The generator runs first in the registry, so every
generator that still reads a mounted path reads the package's current bytes;
a mount marked `"generated": true` (a package's `_generated/` folder) is
copied by `build-generated-mounts.cjs`, after the generators that fill it.
It is a declared generator: the registry lists every mount file, so
the no-drift gate refuses a hand edit, and the pre-commit hook rewrites the
mount when a package file is staged. Git stores a mount file and its source
as one blob, so a mount costs nothing in history. `tools/test/test-module-mounts.cjs`
checks the generator, that each mount is complete and exact, and that every
script, stylesheet and worker a mounted page or the Lab window loads exists
at the relative path the hosts resolve.

**Rules for the next batches.**

- Move the code into `src/common/` (pure: no DOM, no fetch, no OS call) and
  `src/<platform>/`, its generated files into `_generated/` and its
  hand-edited data into `catalog/`; then declare a mount at the old folder.
  Do not use the folder mover for code a mount serves: its relative-link
  rewrite would point the mount at the package.
- Point every generator and importer that writes the module's files at the
  package (`repoPaths.abs('<id>', …)`), and mark a mount of generated files
  `"generated": true`. Readers may keep the mounted path: the mounts of
  hand-edited files are rewritten before any generator runs.
- Rekey the literal baselines (repo paths, product names) from the old paths
  to the new ones; the mounts are generated outputs, so the ratchets skip
  them; with no Git rename to follow, take the pairs from `mountFiles()`.
  The header audit skips a mount. Web code may name its package file in its
  header; driver code (Lua, AutoHotkey) moves byte-identical and keeps the
  header of the path it runs from, so the Windows source seals, the in-driver
  header tests and the module names stay untouched.
- Point the instructions that say where to edit (skills, READMEs, design
  notes) at the package: an edit made in a mount is overwritten.
- Prepare a move as data and apply it with
  `node tools/maintainer/move-to-package.cjs <prepared folder>` (2026-12-22):
  it keeps the files byte-identical, declares the mounts, carries the ratchet
  counts and the prose, regenerates and stages one commit. `git log --follow`
  crosses that commit, so no separate rename commit is needed.
- A branch born before the move edits the old path, now a copy, and Git reports
  no conflict. `tools/lint/check-mount-edits.cjs` refuses such an edit in the
  commit hook and over a pushed range, and
  `tools/dev/coordinator/backport-mount-edits.cjs` carries it to the package.
- A mount is removed when its consumers read the package directly: the site
  through an npm workspace import or a public-map entry, the app once
  `apps/<app>` assembles its tree at build time.

### 9.13 What stays in the application (maintainer, 2026-12-23)

A folder of `apps/ergoptia/src/` becomes a package when it is a function of the
product that has its own rules and data. These stay in the application, since
they hold it together and mean nothing without it:

| Folder        | Why it stays                                                            |
| ------------- | ----------------------------------------------------------------------- |
| `core`        | Logger, files, processes, network and start, which every module uses    |
| `ui`          | The windows, their theme and the bridge to each system                  |
| `settings`    | One configuration file, its schema and its migrations                   |
| `menu`        | One menu, assembled from the rows the modules declare                   |
| `tray`        | The icon and its states                                                 |
| `platform`    | Input devices, focus and the system calls of each OS                    |
| `diagnostics` | Reports and health checks that read the whole application               |
| `onboarding`  | The first start, which presents every function                          |
| `launcher`    | The macOS application that owns the permissions, the engine and Sparkle |
| `install`     | The Linux installation and its permissions                              |

The `core` of the application calls the system for every other module, since
something has to (settled on 2026-12-31): its common code opens, renames and
removes files, reads the clock and the time zone, and loads the file adapters of
the driver. `CORE_CALLS` in `tools/lib/modules/module-template.cjs` lists these
calls one by one, and a new kind is refused until it is listed. No package may do
the same, and outside `core` the common code of the application makes no system
call at all.

Everything else moves, one module per batch, behind a mount: `dictionary`,
`clipboard` and `apps` first, then the rest of `hotstrings`, `tap_hold`,
`gestures`, `shortcuts` with its workflows, `keyboard` and `layouts`, each once
the work in progress on it has landed.
