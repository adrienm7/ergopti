# Mutation lot: tools-build-node

Build scripts. `tools-build.stryker.json` names what is already done: drop those files. Branch `mutation/tools-build-node`. Tests: node. Rules: [README.md](README.md).

## Work to do

Not measured yet: the measuring session of this lot fills this section.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                               | Mutants |
| -------------------------------------------------- | ------: |
| `tools/build/build-features-manifest.js`           |     881 |
| `tools/build/import-count-tables.cjs`              |     880 |
| `tools/build/build-layouts-index.cjs`              |     645 |
| `tools/build/build-menu-manifest.js`               |     613 |
| `tools/build/import-xkb-layouts.cjs`               |     597 |
| `tools/build/import-kalamine-layouts.cjs`          |     534 |
| `tools/build/macos-release-archives.cjs`           |     463 |
| `tools/build/build-dictionaries.cjs`               |     433 |
| `tools/build/build-word-context.cjs`               |     432 |
| `tools/build/macos-release-publication.cjs`        |     418 |
| `tools/build/pin-ollama-release.cjs`               |     416 |
| `tools/build/check-appimage-update.cjs`            |     402 |
| `tools/build/generators.cjs`                       |     400 |
| `tools/build/gen-process-prediction-corpus.lua`    |     386 |
| `tools/build/import-kla-layouts.cjs`               |     380 |
| `tools/build/tag-hotstring-conflicts.cjs`          |     372 |
| `tools/build/import-corpus-texts.cjs`              |     358 |
| `tools/build/macos-bundle-payload.cjs`             |     327 |
| `tools/build/publish-verified-release.cjs`         |     291 |
| `tools/build/gen-tap-hold-web-data.cjs`            |     258 |
| `tools/build/bench-hotstring.cjs`                  |     252 |
| `tools/build/check-elf-needed-closure.cjs`         |     251 |
| `tools/build/gen-keyboard-web-rules.cjs`           |     240 |
| `tools/deploy/fix-ahk-encoding.cjs`                |     231 |
| `tools/build/homebrew-cask.cjs`                    |     230 |
| `tools/build/update-asset-signature.cjs`           |     228 |
| `tools/build/build-domain.cjs`                     |     220 |
| `tools/build/check-elf-glibc-ceiling.cjs`          |     207 |
| `tools/build/build-sbom.cjs`                       |     204 |
| `tools/build/copy-tracked-tree.cjs`                |     168 |
| `tools/build/build-site-static.cjs`                |     167 |
| `tools/build/build-module-mounts.cjs`              |     165 |
| `tools/build/build-english-roll-masks.cjs`         |     164 |
| `tools/build/build-lua-export-host.cjs`            |     156 |
| `tools/build/publish-linux-rpm.cjs`                |     155 |
| `tools/build/compact-lua-payload.cjs`              |     154 |
| `tools/build/macos-update-identity.cjs`            |     146 |
| `tools/build/gen-hotstrings-web-catalogue.cjs`     |     133 |
| `tools/build/linux-release-aliases.cjs`            |     131 |
| `tools/build/import-keycraft-layouts.cjs`          |     130 |
| `tools/build/import-genkey-layouts.cjs`            |     126 |
| `tools/build/web-generators.cjs`                   |     104 |
| `tools/build/gen-layouts-web-emulation-data.cjs`   |     103 |
| `tools/build/release-minimum-system.cjs`           |     101 |
| `tools/build/gen-metrics-web-recorder-timings.cjs` |     100 |
| `tools/build/render-arch-pkgbuild.cjs`             |      92 |
| `tools/build/release-channel.cjs`                  |      87 |
| `tools/build/macos-release-aliases.cjs`            |      86 |
| `tools/build/gen-metrics-category-aliases.cjs`     |      84 |
| `tools/build/render-appimage-libc-preflight.cjs`   |      83 |
| `tools/build/generated-writes.cjs`                 |      76 |
| `tools/build/gen-keyboard-web-layers.cjs`          |      74 |
| `tools/build/macos-dev-source-guard.cjs`           |      63 |
| `tools/build/macos-engine-names.cjs`               |      62 |
| `tools/build/site-locale-packs.cjs`                |      62 |
| `tools/build/compact-bundle-sources.cjs`           |      60 |
| `tools/build/gen-all.cjs`                          |      51 |
| `tools/build/linux-package-version.cjs`            |      50 |
| `tools/build/build-remote-mirrors.cjs`             |      44 |
| `tools/build/site-library-ranking.cjs`             |      44 |
| `tools/build/build-site-islands.cjs`               |      43 |
| `tools/codegen/lib/keylayout_canonical.lua`        |      35 |
| `tools/build/site-layout-library.cjs`              |      31 |
| `tools/build/hotstring-generators.cjs`             |      12 |
| `tools/build/run-generator.cjs`                    |      10 |
| `tools/build/shortcut-generators.cjs`              |      10 |
| `tools/build/build-generated-mounts.cjs`           |       2 |
