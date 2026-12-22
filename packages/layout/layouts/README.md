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
  - The most established French ergonomic layout.
  - Does better: A long-running community, standardised by AFNOR (1.1) and built into Linux and Windows 11.
  - Does better: Widely supported by trainers and tools.
  - Deliberate difference: Ergopti keeps the common shortcuts on the left hand and the digits on the top row; compare both on the generated metrics.
- **[Optimot](https://optimot.fr/)**, compared with Optimot 1.8 on 2026-12-21 (Linux, macOS, Windows; source-available, free).
  - A French layout designed to answer criticisms of Bépo.
  - Does better: A very large character repertoire for scientific and literary text.
  - Deliberate difference: Ergopti is MIT-licensed, where Optimot's licence restricts commercial use.
- **[Ergo-L](https://ergol.org/)**, compared with Ergo-L v1.0.0 on 2026-12-21 (Windows, macOS, Linux; open-source, free).
  - A modern French layout built for shortcuts and compact keyboards.
  - Does better: Built into Linux, with installers for Windows and macOS; designed for compact boards.
  - Deliberate difference: Ergopti and Ergo-L make different trade-offs; the generated metrics compare them on the same corpora.
- **[Colemak](https://colemak.com/)**, compared with no version on 2026-12-21 (Windows, macOS, Linux; public-domain, free).
  - The most popular English alternative layout.
  - Does better: Low switching cost from QWERTY and built into all three systems.
  - Deliberate difference: Ergopti is designed for French and English together.
- **[Workman](https://workmanlayout.org/)**, compared with no version on 2026-12-21 (Windows, macOS, Linux; public-domain, free).
  - An English layout that penalises lateral stretches.
  - Does better: Built into Linux; a clear design rationale.
  - Deliberate difference: Ergopti is designed for French and English together.
- **[Canary](https://github.com/Apsu/Canary)**, compared with Canary v1.0 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
- **[Engram](https://engram-layouts.xyz/)**, compared with Engram-en v2025.10.31 on 2026-12-21 (Windows, macOS, Linux, web, iOS, Android; open-source, free).
  - The former engram.dev domain now serves an online casino; never link it.
- **[Colemak Mod-DH](https://colemakmods.github.io/mod-dh/)**, compared with no version on 2026-12-21 (Windows, macOS, Linux, Android; public-domain, free).
  - Colemak with less centre-column use.
  - Does better: Variants for many keyboard shapes ship with Linux.
  - Deliberate difference: Ergopti covers French characters natively.
- **[Graphite](https://github.com/rdavison/graphite-layout)**, compared with no version on 2026-12-21 (macOS; open-source, free).
- **[Hands Down](https://sites.google.com/alanreiser.com/handsdown)**, compared with no version on 2026-12-21 (keyboard firmware, macOS; open-source, free).
  - [QMK implementations](https://github.com/moutis/HandsDown): the repository itself is GPL-3.0
- **[Bépo 1.1 (AFNOR NF Z71-300)](https://bepo.fr/wiki/Version_1.1)**, compared with Bépo 1.1 (AFNOR NF Z71-300) 1.1rc2 on 2026-12-21 (Windows, Linux; licence not stated).
  - Bépo 1.1, part of the French standard NF Z71-300.
  - Does better: Built into Windows 11 and Linux: no driver needed there.
  - Deliberate difference: Ergopti needs its own driver on each system.
- **[AZERTY (French traditional)](https://en.wikipedia.org/wiki/AZERTY)**, compared with no version found on 2026-12-21 (Windows, macOS, Linux; licence not stated).
  - The French default.
  - Does better: Already on every keyboard and computer in France: nothing to learn or install.
  - Deliberate difference: Ergopti is designed for comfort; the generated metrics show the difference in same-finger bigrams and travel.
- **[AZERTY AFNOR (NF Z71-300)](https://norme-azerty.fr/)**, compared with AZERTY AFNOR (NF Z71-300) NF Z71-300 on 2026-12-21 (Windows, macOS, Linux; licence not stated).
  - The improved AZERTY of the French standard.
  - Does better: Letters and digits stay in place, so switching costs almost nothing; built into Windows 11 and Linux.
  - Deliberate difference: Ergopti changes the letters to reduce effort, which takes relearning.
- **[QWERTY (US)](https://en.wikipedia.org/wiki/QWERTY)**, compared with no version found on 2026-12-21 (Windows, macOS, Linux; licence not stated).
  - The global reference.
  - Does better: Universal, and assumed by shortcuts and programming documentation.
  - Deliberate difference: Ergopti types French natively and keeps shortcuts on the left hand.
- **[QWERTY US-International](https://en.wikipedia.org/wiki/QWERTY)**, compared with no version found on 2026-12-21 (Windows, macOS, Linux; licence not stated).
  - QWERTY with accents through dead keys.
  - Does better: No relearning for QWERTY typists, built into every system.
  - Deliberate difference: Ergopti types accented letters directly.
- **[QWERTY-Lafayette](https://qwerty-lafayette.org/)**, compared with QWERTY-Lafayette 0.9 on 2026-12-21 (Windows, macOS, Linux; open-source).
  - QWERTY adapted for French.
  - Does better: Keeps the QWERTY letters, with drivers for all three systems.
  - Deliberate difference: Ergopti reorganises the letters for French and English comfort.
- **[Dvorak](https://en.wikipedia.org/wiki/Dvorak_keyboard_layout)**, compared with no version found on 2026-12-21 (Windows, macOS, Linux; licence not stated).
  - The oldest ergonomic alternative.
  - Does better: Standardised by ANSI and built into every system.
  - Deliberate difference: Ergopti is designed for French and keeps common shortcuts in reach.
- **[Neo 2](https://neo-layout.org/)**, compared with Neo 2 2 on 2026-12-21 (Windows, macOS, Linux; licence not stated).

<!-- competitors:end -->
