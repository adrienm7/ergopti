<!-- packages/layout/layouts/README.md -->

# @ergopti/layouts

The keyboard layouts Ergopti publishes: the registry the apps download, each
layout's .keylayout and Ergopti source, and the exports the site serves.

## Purpose

This package holds layout data only, no code. The apps on Windows, macOS and
Linux download their layout catalogue from `catalog/common/`, and the website
serves the KLA exports of `catalog/platforms/web/`. Reading and validating the
Ergopti source format belongs to `@ergopti/format`. Turning a layout into
`.keylayout`, XKB, KLC or DLL files belongs to `@ergopti/generator`.

## Public API

The public entry is `catalog/common/index.json`, the generated catalogue: one
entry per layout with its file, checksum, size, licence and metadata. Each
layout folder it names is part of the API too: `<id>/<id>.keylayout`,
`<id>/meta.toml`, `<id>/manifest.toml` and its extension files. Installed
apps read this folder over raw.githubusercontent.com at the path their
`registry.folder` names, so moving it cuts the catalogue of every app released
before the move (the maintainer dropped the earlier paths' mirrors on
2026-12-20), and the site serves it at `/layouts/registry/`.

## Data

- `catalog/common/<id>/`: one folder per registry layout, described in
  `catalog/common/README.md`. `<id>/sources/*.toml` is the layout in the
  Ergopti source format (`packages/layout/format/schema/layout-source-format.md`).
- `catalog/common/index.json`: generated from every `meta.toml` by
  `npm run build:layouts-index`. Do not edit it.
- `catalog/platforms/web/kla_iso/` and `catalog/platforms/web/kla_ergodox/`:
  each Ergopti version exported for Keyboard Layout Analyzer, served by the site
  under `/layouts/`.
- `catalog/platforms/macos/bundles/`: the released macOS keyboard-layout
  bundles (written by `tools/build/generate_macos_keylayouts.py`, one
  `Ergopti_vX.Y.Z.bundle` per version, zipped in `zipped_bundles/`); the macOS
  build packages the newest one, and the Linux XKB generator converts them.
- `catalog/platforms/macos/archive/`: the frozen .keylayout files of older
  Ergopti versions, which the site draws.
- `catalog/platforms/windows/`: the KbdEdit installers (`.exe`) and sources
  (`.kbe`) of each released Ergopti version; the Windows build releases the
  newest installer.

The site keeps serving these three folders at their former URLs,
`/ergopti/macos/bundles/`, `/ergopti/macos/0_old/` and `/ergopti/windows/`,
through entries of the public map of `manifest/paths.json`.

## Tests

Run the module's tests from the repository root:

```sh
npm test --workspace @ergopti/layouts
```

`tests/common/unit/` checks that the catalogue names exactly the layout
folders, that each folder holds its `.keylayout` and `meta.toml`, and that every
source and KLA export parses. The deeper checks (a source reproduces its
`.keylayout`, the drivers type what the layout says) are the repository's
layout gates, such as `node tools/test/test-layout-sources.cjs`. Neither needs
anything installed for a given platform.

## How to add…

- How to add a layout: create `catalog/common/<id>/` with `<id>.keylayout`,
  `meta.toml` and `manifest.toml` (copy `ergol/`), then run
  `npm run build:layouts-index`.
- How to change a layout's source: edit `catalog/common/<id>/sources/<id>.toml`,
  then rebuild the `.keylayout` with `node tools/layout-source.cjs`.
- How to publish a KLA export: add the JSON file to
  `catalog/platforms/web/kla_iso/` or `catalog/platforms/web/kla_ergodox/`.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/codegen-competitors-readme.cjs`.

- **[Bépo](https://bepo.fr/wiki/Accueil)**, compared with no version found on 2026-12-21 (Linux, Windows, macOS; open-source, free).
- **[Optimot](https://optimot.fr/)**, compared with Optimot 1.8 on 2026-12-21 (Linux, macOS, Windows; source-available, free).
- **[Ergo-L](https://ergol.org/)**, compared with Ergo-L v1.0.0 on 2026-12-21 (Windows, macOS, Linux; open-source, free).
- **[Colemak](https://colemak.com/)**, compared with no version on 2026-12-21 (Windows, macOS, Linux; public-domain, free).
- **[Workman](https://workmanlayout.org/)**, compared with no version on 2026-12-21 (Windows, macOS, Linux; public-domain, free).
- **[Canary](https://github.com/Apsu/Canary)**, compared with Canary v1.0 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
- **[Engram](https://engram-layouts.xyz/)**, compared with Engram-en v2025.10.31 on 2026-12-21 (Windows, macOS, Linux, web, iOS, Android; open-source, free).
  - The former engram.dev domain now serves an online casino; never link it.
- **[Colemak Mod-DH](https://colemakmods.github.io/mod-dh/)**, compared with no version on 2026-12-21 (Windows, macOS, Linux, Android; public-domain, free).
- **[Graphite](https://github.com/rdavison/graphite-layout)**, compared with no version on 2026-12-21 (macOS; open-source, free).
- **[Hands Down](https://sites.google.com/alanreiser.com/handsdown)**, compared with no version on 2026-12-21 (keyboard firmware, macOS; open-source, free).
  - [QMK implementations](https://github.com/moutis/HandsDown): the repository itself is GPL-3.0

<!-- competitors:end -->
