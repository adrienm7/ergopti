<!-- docs/tooling/rename-product.md -->

# Renaming a product

Every product name and identifier is defined once, in
`manifest/products.json` (rename plan phase 0). Each product has:

- `current`: the names shipped today (display name, slug, file and asset
  stems, cask, route, repository folder name, environment prefix);
- `target`: the names the maintainer settled on (2026-12-14: application
  « Ergoptia », tool « Ergopti Lab » at `/lab`, reverse-DNS root
  `fr.ergopti`; the layout keeps « Ergopti » and « Ergopti+ »);
- `former`: every value a rename replaced, which the product-name ratchet
  keeps refusing.

## Command

```sh
node tools/maintainer/rename-product.cjs --product app --to-target            # dry run
node tools/maintainer/rename-product.cjs --product app --to-target --apply
node tools/maintainer/rename-product.cjs --product lab --set display="Ergopti Lab" --apply
node tools/maintainer/rename-product.cjs --reverse-dns-to-target --apply
```

The dry run (the default) prints each change and the files it would write.
`--apply` refuses when one of those files has uncommitted changes, writes the
manifest (replaced values go to `former`), formats it, regenerates the
projections (`tools/codegen/repository/codegen-repo-paths.cjs`), stages exactly those
files, runs `tools/test/test-product-name-literals.cjs` and prints the manual
checklist from `manual_actions` (SignPath, Homebrew cask renames, Flatpak
end-of-life, AUR, macOS TCC notice, release asset aliases, external listings).
It commits nothing.

## Literal holders, folders and the drill

The folder, App Cloner and registry migrations are permanent (maintainer
decision, 2026-12-17): they read every `former` name, newest first, and are
never removed, so this command is the whole rename on the user side.

A few files must spell the application's name: Markdown read by users, helpers
shipped without the generated files, shared corpora and the Windows `#Include`
resolved at load time. `manifest/products.json` lists them as
`literal_holders` (history excluded), and `--apply` rewrites every replaced
value in them, then regenerates the repository paths and the application
folders (`tools/codegen/app/codegen-app-dirs.cjs`). Every replaced value goes to
`former`, and each driver's folder migration moves the folders of every former
name at the next start (maintainer decisions, 2026-12-16).

`node tools/ci/drills/rename-drill.cjs --product [--platform linux|macos|windows]`
renames the application to a dummy name (its current name reversed) in a scratch copy of HEAD and runs the
product gates and the folder-migration tests there; the Rename drill workflow
runs it on the three OS. It must pass with no other edit: a failure is a file
that spells the name instead of deriving it, or a literal holder missing from
the list.

## Reading the names

| Consumer   | Read                                                                        |
| ---------- | --------------------------------------------------------------------------- |
| Node       | `require('#products').name('app', 'display')`                               |
| Python     | `PRODUCTS["app.display"]` in `tools/lib/_generated/repo_paths.py`           |
| Lua        | `require(...).products["app.display"]` (`repo_paths.lua`)                   |
| AutoHotkey | `RepoPaths.Products["app.display"]` (`_generated/repo_paths.ahk`)           |
| Shell      | `$PRODUCT_APP_DISPLAY` from `tools/lib/_generated/paths.env`                |
| CI         | `node tools/ci/runner/paths-env.cjs >> "$GITHUB_ENV"`, then `env.PRODUCT_*` |

## Ratchet

`tools/test/test-product-name-literals.cjs` counts, per file and product family
(`app`, `reverse_dns`, `lab`), every current and former spelling of the
application name (« Ergoptia », `ergoptia`, `ERGOPTIA` and the former
« Ergopti+ », `ErgoptiPlus`, `ergoptiplus`, `ergopti-plus`, `ergopti_plus`,
`ERGOPTI_PLUS`), the reverse-DNS root and the Lab's display name, against
`tools/lint/baselines/product-name-literal-baseline.json`. A count may only go down;
after removing literals, run it with `--shrink` and commit the lower baseline
in the same commit. A rename that changes the current names rebuilds the
baseline once (`--init` after deleting it), since the counted spellings change. The bare « Ergopti » is also the brand and the layout, so
it is not counted; « Ergopti+ » still names both the application and the
layout variant until rename phase 0b tells them apart.

A hit followed by a lowercase letter is a longer word (`ergoptialtgr`), not a
spelling. Replacing one spelling with another of the same family in a file
(`ErgoptiPlus.exe` with `Ergoptia.exe`) keeps the count, even when a rename
gives several fields one literal; adding a new literal fails
the gate: derive it from the manifest instead.
