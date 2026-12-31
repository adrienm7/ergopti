<!-- docs/tooling/repo-paths.md -->

# Repository paths and product names

Every repository path read across a folder boundary is defined once, in
`manifest/paths.json`; every product name and identifier once, in
`manifest/products.json` (restructure plan section 1, rename plan phase 0).
Nothing else may spell them: two ratchets hold the rest of the repository to
baselines that only shrink.

## How each consumer reads them

| Consumer                 | Mechanism                                                                                                                                               |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Node tools, gates, build | `const { rel, abs, expand } = require('#paths')`; `require('#products').name('app', 'file_stem')`. `#paths` is a package.json subpath import.           |
| Site (SvelteKit) | `vite.config.js` reads `kit.files.src` from the manifest; `kit.files.assets` is `.site-static/`, which `tools/build/site/build-site-static.cjs` (predev, prebuild) assembles from the manifest's `public` map, so URLs survive a folder move. |
| Python                   | `tools/lib/_generated/repo_paths.py` (`IDS`, `PRODUCTS`, `repo_root()`, `rel()`); `tools/lib/paths.py` derives from it.                                 |
| Lua                      | `common/core/text/_generated/repo_paths.lua` (`ids`, `products`).                                                                                          |
| AutoHotkey               | `windows/_generated/repo_paths.ahk` (`RepoPaths.Ids`, `RepoPaths.Products`, `RepoPaths.RepoRoot()`, `RepoPaths.Abs()`).                                 |
| Shell                    | `tools/lib/repo_root.sh` (`repo_root` marker walk) then `. tools/lib/_generated/paths.env` (`P_<ID>`, `PRODUCT_<PRODUCT>_<FIELD>`).                     |
| PowerShell               | `Import-Module tools/lib/RepoPaths.psm1` (`Get-RepoRoot`, `Get-RepoPath`).                                                                              |
| Swift (native launcher)  | `RepoPaths.<id>` in `RepoPaths.generated.swift`: constants a release build removes when nothing reads them; `RepoPaths.root(above:)` exists in debug builds only. |
| Java (Android tests)     | `RepoPaths.<ID>` and `RepoPaths.root()`, among the tests: the shipped keyboard holds none of them.                                                      |
| Go (mutation tool)       | `path<Id>` constants and `repositoryRoot(start)` in `tools/mutation/go/repo_paths.go`.                                                                  |
| CI workflows             | The step `uses: ./.github/actions/repo-paths`, after the checkout, gives `${{ env.P_<ID> }}` to the steps below it, on every OS; `on.*.paths` filters are rewritten by `tools/codegen/repository/codegen-workflow-path-filters.cjs`. |
| Docs (every Markdown file) | Literal paths stay so GitHub renders links (`literal_holders`); the mover rewrites them.                                                              |

All generated files are registered in `tools/build/generators/generators.cjs`, so
`npm run gen` refreshes them and `npm run gen:check` fails when one is stale.

## Ratchets

- `tools/test/test-repo-path-literals.cjs`: literal repository paths (slash,
  backslash and piecewise forms of every root and anchor, also after a root
  variable: `"$ROOT/…"`, and `escaped`: the same in a regular expression, with
  `\/`) and `../` chains that climb out of the file's root. A folder the
  repository no longer has and whose name is one common word (`src`, `static`)
  counts only after a root variable. A path below any other folder counts too
  (`held`: `…/Contents/Resources/<folder>`, a clone a test plants), but not in the
  address of a site. GitHub reads a workflow's `on.*.paths` and `uses: ./…` before
  any step, so those lines are not places. The gate is hard: no ledger, no count; it
  prints the file and line of each place and fails. In a regular expression,
  write `` matching`^{tools.test}/` `` (`tools/lib/path_pattern.cjs`).
- `tools/test/test-product-name-literals.cjs`: every current or former
  spelling of the application name, the reverse-DNS root and the Lab name. The
  bare « Ergopti » is also the project brand, so it is not ratcheted. Baseline:
  `tools/lint/baselines/product-name-literal-baseline.json`.

For the product names, a file may only go down and a new file starts at zero.
After removing some, run the test with `--shrink` and commit the lower baseline
in the same commit. The ledgers name their files by folder id
(`tools/lib/quality/ledger.cjs`), so a moved folder changes none of them.
Each test has `--self-test`, which plants a literal in a scratch copy and
asserts the gate fails.

## Replacing the literals

`tools/maintainer/derive-repo-paths.cjs` rewrites the literals the ratchet
counts into reads of the manifest, in every language with a reader. Comments name the id in braces: `{tools.test}/x.cjs`.

```sh
node tools/maintainer/derive-repo-paths.cjs                        # dry run
node tools/maintainer/derive-repo-paths.cjs --area=tools/build --apply
node tools/maintainer/derive-repo-paths.cjs --report=left.json     # what is left, and why
```

A second run changes nothing. It leaves what it cannot decide with its reason:
data whose reader must expand the ids first, a driver script that does not load
its reader (a shell or PowerShell tool gets the line that loads it), a former
path, a climb from another start than the file. Format the files after it, then
lower the baseline.

### Paths in data

A data file writes `{tools.test}/x.cjs`, and its reader expands it:
`repoPaths.readData(file)` in Node, `Expand-RepoPath` in PowerShell, the `ids`
table in Lua and AutoHotkey. Then add the file to `EXPANDED` in
`tools/lib/path-literals/data.cjs`, and the codemod converts it. A tool that
writes such a file writes the ids too (`repoPaths.toTemplate`). A `description`,
or a key that starts with `$` or `_`, is read by people only and needs no reader.

### Paths kept as written

A path that states a fact (the source a capture was taken from, the command of a
receipt, a path at a named commit) is not a reference: neither the ratchet nor a
move touches it. A source marks the line `move-folder: history`; a data file is
declared in `tools/lib/path-literals/history.cjs`, by field when its other fields
are references, with the reason. A declaration that hides no path fails its test.

## Moving a folder

`tools/maintainer/move-folder.cjs` moves a root or anchor in one command; see
[move-folder.md](move-folder.md).

## Renaming a product

```sh
node tools/maintainer/rename-product.cjs --product app --to-target           # dry run
node tools/maintainer/rename-product.cjs --product app --set display=Ergoptia --apply
```

See [rename-product.md](rename-product.md). It edits `manifest/products.json` (the replaced values go to `former`),
regenerates, runs the product-name ratchet and prints the manual checklist of
`manual_actions`.

## Rename drill

`tools/ci/drills/rename-drill.cjs` copies the tracked tree to a scratch folder and
moves every movable root to a throwaway name with the mover: first those no file
spells any more, with the manifest alone, then the others (the application) with
their literals rewritten. It then builds the site and runs a fast subset.
`--list` prints the roots it moves and, for each other one, why it stays: a module
root (a folder with `module.json`) keeps its folder, which is its name. It runs in
the Common integration lot `integration-generators-and-parity`. A root the public
map serves moves inside the folder that serves it, so the generators that derive its
URLs still resolve it. `npm run test:rename-drill:linux` runs it with the product
rename on a Linux host; the pre-push hook does when the change touches what the
workflow below runs for.

`.github/workflows/rename-drill.yml` runs it in every complete run of CI and on every `dev` push
that changes `manifest/`, the mover or the drill: a Linux job moves and
regenerates (some generators need Linux tools) and keeps the moved tree
(`--emit`), then a Windows job (`--moved <tar> --platform windows`: the
PowerShell builds of the native helpers, the AutoHotkey suite's load gate and
meta group) and a macOS job (`--platform macos`: the Lua meta group and
`swift build` of the native launcher) run their gates in it.

## Path table

<!-- BEGIN GENERATED: repo-paths table -->

| Id                               | Path today                                                               | Defined as                                                 |
| -------------------------------- | ------------------------------------------------------------------------ | ---------------------------------------------------------- |
| `site`                           | `apps/site/src/web`                                                      | root                                                       |
| `ergoptia`                       | `apps/ergoptia`                                                          | root                                                       |
| `packages`                       | `packages`                                                               | root                                                       |
| `layouts`                        | `packages/layout/layouts`                                                | root                                                       |
| `corpus`                         | `packages/analysis/corpus`                                               | root                                                       |
| `site.assets`                    | `apps/site/src/web/static`                                               | `{site}/static`                                            |
| `site_img`                       | `apps/site/src/web/static/img`                                           | root                                                       |
| `site_media`                     | `apps/site/src/web/static/media`                                         | root                                                       |
| `site_documents`                 | `apps/site/src/web/static/documents`                                     | root                                                       |
| `site_demo`                      | `apps/site/src/web/static/demo`                                          | root                                                       |
| `tools`                          | `tools`                                                                  | root                                                       |
| `docs`                           | `docs`                                                                   | root                                                       |
| `github`                         | `.github`                                                                | root                                                       |
| `agents`                         | `.agents`                                                                | root                                                       |
| `lab`                            | `apps/lab`                                                               | root                                                       |
| `ergotype`                       | `apps/ergotype`                                                          | root                                                       |
| `video`                          | `apps/video`                                                             | root                                                       |
| `ergoptia.shared`                | `apps/ergoptia/src/common`                                               | `{ergoptia}/src/common`                                    |
| `ergoptia.windows`               | `apps/ergoptia/src/windows`                                              | `{ergoptia}/src/windows`                                   |
| `ergoptia.macos`                 | `apps/ergoptia/src/macos`                                                | `{ergoptia}/src/macos`                                     |
| `ergoptia.linux`                 | `apps/ergoptia/src/linux`                                                | `{ergoptia}/src/linux`                                     |
| `ergoptia.android`               | `apps/ergoptia/src/android`                                              | `{ergoptia}/src/android`                                   |
| `ergoptia.ios`                   | `apps/ergoptia/src/ios`                                                  | `{ergoptia}/src/ios`                                       |
| `ergoptia.docs`                  | `apps/ergoptia/docs`                                                     | `{ergoptia}/docs`                                          |
| `ergoptia.catalog`               | `apps/ergoptia/catalog/common`                                           | `{ergoptia}/catalog/common`                                |
| `ergoptia.schema`                | `apps/ergoptia/schema`                                                   | `{ergoptia}/schema`                                        |
| `ergoptia.extensions`            | `apps/ergoptia/src/common/extensions`                                    | `{ergoptia.shared}/extensions`                             |
| `layouts.kalamine`               | `packages/layout/layouts/docs/history/kalamine`                          | `{layouts}/docs/history/kalamine`                          |
| `ai`                             | `apps/ergoptia/src/common/ai`                                            | `{ergoptia.shared}/ai`                                     |
| `i18n`                           | `apps/ergoptia/src/common/core/i18n`                                     | `{ergoptia.shared}/core/i18n`                              |
| `updater`                        | `apps/ergoptia/src/common/updater`                                       | `{ergoptia.shared}/updater`                                |
| `ergoptia.hotstrings_catalogue`  | `apps/ergoptia/src/common/hotstrings/data/catalogue`                     | `{ergoptia.shared}/hotstrings/data/catalogue`              |
| `lab.ui`                         | `apps/ergoptia/src/common/ui`                                            | `{ergoptia.shared}/ui`                                     |
| `layouts.registry`               | `packages/layout/layouts/catalog/common`                                 | `{layouts}/catalog/common`                                 |
| `layouts.web`                    | `packages/layout/layouts/catalog/platforms/web`                          | `{layouts}/catalog/platforms/web`                          |
| `layouts.reference`              | `packages/layout/layouts/_generated/reference`                           | `{layouts}/_generated/reference`                           |
| `layouts.kbdedit`                | `packages/layout/layouts/catalog/platforms/macos/raw_kbdedit_keylayouts` | `{layouts}/catalog/platforms/macos/raw_kbdedit_keylayouts` |
| `site.routes`                    | `apps/site/src/web/routes`                                               | `{site}/routes`                                            |
| `site.lib`                       | `apps/site/src/web/lib`                                                  | `{site}/lib`                                               |
| `site.learn`                     | `apps/site/src/web/content/learn`                                        | `{site}/content/learn`                                     |
| `site.app_html`                  | `apps/site/src/web/app.html`                                             | `{site}/app.html`                                          |
| `site.cname`                     | `apps/site/src/web/static/CNAME`                                         | `{site.assets}/CNAME`                                      |
| `site.favicon`                   | `apps/site/src/web/static/favicon.ico`                                   | `{site.assets}/favicon.ico`                                |
| `tools.test`                     | `tools/test`                                                             | `{tools}/test`                                             |
| `tools.build`                    | `tools/build`                                                            | `{tools}/build`                                            |
| `tools.codegen`                  | `tools/codegen`                                                          | `{tools}/codegen`                                          |
| `tools.lint`                     | `tools/lint`                                                             | `{tools}/lint`                                             |
| `tools.ci`                       | `tools/ci`                                                               | `{tools}/ci`                                               |
| `tools.lib`                      | `tools/lib`                                                              | `{tools}/lib`                                              |
| `tools.maintainer`               | `tools/maintainer`                                                       | `{tools}/maintainer`                                       |
| `docs.audits`                    | `docs/audits`                                                            | `{docs}/audits`                                            |
| `docs.memory`                    | `docs/memory`                                                            | `{docs}/memory`                                            |
| `docs.plans`                     | `docs/plans`                                                             | `{docs}/plans`                                             |
| `docs.tooling`                   | `docs/tooling`                                                           | `{docs}/tooling`                                           |
| `github.workflows`               | `.github/workflows`                                                      | `{github}/workflows`                                       |
| `hotstrings`                     | `packages/features/hotstrings`                                           | `{packages}/features/hotstrings`                           |
| `hotstrings_web`                 | `packages/features/hotstrings/web`                                       | `{hotstrings}/web`                                         |
| `hotstrings.catalog`             | `packages/features/hotstrings/catalog`                                   | `{hotstrings}/catalog`                                     |
| `actions.catalog`                | `packages/features/actions/catalog`                                      | `{packages}/features/actions/catalog`                      |
| `keyviz`                         | `packages/layout/keyviz`                                                 | `{packages}/layout/keyviz`                                 |
| `format`                         | `packages/layout/format`                                                 | `{packages}/layout/format`                                 |
| `generator`                      | `packages/layout/generator`                                              | `{packages}/layout/generator`                              |
| `generator.kbd_dll`              | `packages/layout/generator/src/common/kbd-dll`                           | `{generator}/src/common/kbd-dll`                           |
| `editor`                         | `packages/layout/editor`                                                 | `{packages}/layout/editor`                                 |
| `analyzer`                       | `packages/analysis/analyzer`                                             | `{packages}/analysis/analyzer`                             |
| `metrics`                        | `packages/services/metrics`                                              | `{packages}/services/metrics`                              |
| `ergotype.engine`                | `packages/features/ergotype-engine`                                      | `{packages}/features/ergotype-engine`                      |
| `optimizer`                      | `packages/analysis/optimizer`                                            | `{packages}/analysis/optimizer`                            |
| `ai.package`                     | `packages/services/ai`                                                   | `{packages}/services/ai`                                   |
| `updater.package`                | `packages/services/updater`                                              | `{packages}/services/updater`                              |
| `i18n.package`                   | `packages/services/i18n`                                                 | `{packages}/services/i18n`                                 |
| `corpus.common`                  | `packages/analysis/corpus/catalog/common`                                | `{corpus}/catalog/common`                                  |
| `corpus.languages`               | `packages/analysis/corpus/catalog/languages`                             | `{corpus}/catalog/languages`                               |
| `ergopti.linux`                  | `packages/layout/layouts/catalog/platforms/linux`                        | `{layouts}/catalog/platforms/linux`                        |
| `ergopti.linux.xkb_generation`   | `packages/layout/generator/src/linux/xkb_generation`                     | `{generator}/src/linux/xkb_generation`                     |
| `ergopti.linux.xkb_installation` | `apps/ergoptia/src/linux/layouts/adapters/xkb_installation`              | `{ergoptia.linux}/layouts/adapters/xkb_installation`       |
| `layouts.windows_installers`     | `packages/layout/layouts/catalog/platforms/windows`                      | `{layouts}/catalog/platforms/windows`                      |
| `layouts.macos_bundles`          | `packages/layout/layouts/catalog/platforms/macos/bundles`                | `{layouts}/catalog/platforms/macos/bundles`                |
| `layouts.macos_archive`          | `packages/layout/layouts/catalog/platforms/macos/archive`                | `{layouts}/catalog/platforms/macos/archive`                |
| `dictionary.package`             | `packages/features/dictionary`                                           | `{packages}/features/dictionary`                           |
| `apps.package`                   | `packages/features/apps`                                                 | `{packages}/features/apps`                                 |
| `clipboard.package`              | `packages/services/clipboard`                                            | `{packages}/services/clipboard`                            |
| `backup.package`                 | `packages/services/backup`                                               | `{packages}/services/backup`                               |
| `workflows`                      | `packages/features/workflows`                                            | `{packages}/features/workflows`                            |
| `actions`                        | `packages/features/actions`                                              | `{packages}/features/actions`                              |
| `gestures`                       | `packages/features/gestures`                                             | `{packages}/features/gestures`                             |
| `keyboard.package`               | `packages/features/keyboard`                                             | `{packages}/features/keyboard`                             |
| `shortcuts`                      | `packages/features/shortcuts`                                            | `{packages}/features/shortcuts`                            |
| `tap_hold.package`               | `packages/features/tap-hold`                                             | `{packages}/features/tap-hold`                             |

<!-- END GENERATED: repo-paths table -->
