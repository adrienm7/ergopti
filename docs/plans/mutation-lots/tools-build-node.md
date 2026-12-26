# Mutation lot: tools-build-node

Build scripts. `tools-build.stryker.json` names what is already done: drop those files. Branch `mutation/tools-build-node`. Tests: node. Rules: [README.md](README.md).

## Work to do

Measured on 27 files: **89.4 %** (4977 mutants judged, 140 survivors, 387 no test reaches). Survivors: [tools-build-node.survivors.tsv](tools-build-node.survivors.tsv).

### Read first: the node lane and tests that use `vm`

The mutation tool serves a mutant through a module hook. A test that reads a
script and evaluates it with `vm` (most loaders under `{tools.test}/mutation`)
never receives it, so the tool as it stands reports **false survivors**: one of
them fails two tests when applied by hand. These figures were measured with a
private copy of the tool that writes every mutant to the sandbox's disk
(`const disk = true` in `node-lane.cjs`, `attack`) and counts `vm` scripts in
the coverage (`node-coverage.cjs`, `scriptsOf`: keep absolute-path URLs). Apply
the same two lines before believing a run; they are not committed (the tool is
being changed elsewhere).

The runs left out the checks longer than the ceiling (8 to 30 s): the
repository-wide gates, which judge no behavior of these files.

### Files already done

38 files named by `tools-build.stryker.json` were dropped, as the page asks.

### Unused files

None: every file here is run by `package.json`, a workflow, a generator or a test.

### No test runs them (list of behaviors, nothing to measure)

- `{tools.build}/gen-process-prediction-corpus.lua` (writes the corpus the macOS and Windows suites replay): running it on the committed inputs gives the committed corpus byte for byte; it runs from any working directory; every vector carries deletes, typed text, word count and both flags.
- `{tools.codegen}/lib/keylayout_canonical.lua` (run only through `codegen-windows-keyboard-layout`): usage, unreadable file and refused layout each exit 2 with a message and print nothing; a good layout prints the shared reader's JSON.

### Tasks (six agents, each with its files and new test files)

Tests go in new files under `{tools.test}/mutation/tools/build/`.

1. **Words in context** — `build-word-context.cjs` (almost all unreached: `{tools.test}/test-word-context.cjs` only loads it and replays committed data; `main` is the sole export, so test through it on a tiny input folder). Imitate `build-dictionaries-run.test.js`. Behaviors: sentence starts, numbers, quotes and brackets break the context; elisions split, other apostrophes kept, text normalized; a sentence differing from a measured one only by short words or a stock name is never learned; no sentence, first name or `never_suggested` word is ever offered; words mostly capitalized keep their capital; thresholds keep only clearly more likely followers; scores are zipf10; entries of equal score group; an input with a wrong SHA-256 is refused; `--check` exits non-zero on any difference and writes nothing; downloads already there are reused.
2. **AppImage update and signatures** (release safety first) — `check-appimage-update.cjs`, `update-asset-signature.cjs`. Imitate their two tests. Behaviors: a zsync file with truncated block sums, a wrong block size or a missing header is refused; the command line prints and exits as documented; a tampered asset never verifies.
3. **Count tables** — `import-count-tables.cjs`. Imitate `import-count-tables-sources.test.js`. Behaviors: tar members with long names, ustar prefixes and sizes on 512-byte boundaries; CP1252 mojibake repaired byte by byte; malformed rows refused; a gzip error fails the import; ties ordered stably; a source with no travel refused.
4. **Domain build** — `build-domain.cjs`. Behavior: each failing step reports its own output and success reports none; a missing piece is named.
5. **Layout and text imports** — `import-kla-layouts.cjs`, `import-corpus-texts.cjs`, `import-keycraft-layouts.cjs`, `site-library-ranking.cjs`, `gen-hotstrings-web-catalogue.cjs`. Behaviors: lost layouts fail the import; board order; an ebook without markers, a wrong hash, a missing credit or page citation is refused; an unknown corpus is refused; sizes are counted in bytes, not characters.
6. **Release helpers and the two Lua files** — `bench-hotstring.cjs`, `compact-lua-payload.cjs`, `macos-update-identity.cjs`, `release-minimum-system.cjs`, `gen-all.cjs`, `compact-bundle-sources.cjs`, `gen-tap-hold-web-data.cjs`. Behaviors: versions of different lengths compare as numbers; an unterminated Lua comment or string is refused; the scratch folder is removed after the identity check; the minimum system never goes down against the published one; the benchmark gate fails above its threshold.

### Suspected bugs

None seen.

### Per file

| File                                              | Mutants |        Score | Survivors | Unreached | Not judged |
| ------------------------------------------------- | ------: | -----------: | --------: | --------: | ---------: |
| `{tools.build}/build-word-context.cjs`            |     432 |        6.0 % |        20 |       386 |            |
| `{tools.build}/import-count-tables.cjs`           |     880 |       95.6 % |        38 |         1 |            |
| `{tools.build}/build-domain.cjs`                  |     220 |       93.6 % |        14 |         0 |            |
| `{tools.build}/import-kla-layouts.cjs`            |     380 |       97.1 % |        11 |         0 |            |
| `{tools.build}/import-corpus-texts.cjs`           |     358 |       97.2 % |        10 |         0 |            |
| `{tools.build}/check-appimage-update.cjs`         |     402 |       97.8 % |         9 |         0 |            |
| `{tools.build}/bench-hotstring.cjs`               |     252 |       96.4 % |         9 |         0 |            |
| `{tools.build}/site-library-ranking.cjs`          |      44 |       86.4 % |         6 |         0 |            |
| `{tools.build}/compact-lua-payload.cjs`           |     154 |       97.4 % |         4 |         0 |            |
| `{tools.build}/macos-update-identity.cjs`         |     146 |       97.3 % |         4 |         0 |            |
| `{tools.build}/gen-hotstrings-web-catalogue.cjs`  |     133 |       97.0 % |         4 |         0 |            |
| `{tools.build}/update-asset-signature.cjs`        |     228 |       98.7 % |         3 |         0 |            |
| `{tools.build}/release-minimum-system.cjs`        |     101 |       97.0 % |         3 |         0 |            |
| `{tools.build}/import-keycraft-layouts.cjs`       |     130 |       98.5 % |         2 |         0 |            |
| `{tools.build}/gen-tap-hold-web-data.cjs`         |     258 |       99.6 % |         1 |         0 |            |
| `{tools.build}/compact-bundle-sources.cjs`        |      60 |       98.3 % |         1 |         0 |            |
| `{tools.build}/gen-all.cjs`                       |      51 |       98.0 % |         1 |         0 |            |
| `{tools.build}/generators.cjs`                    |     400 |      100.0 % |         0 |         0 |            |
| `{tools.build}/gen-process-prediction-corpus.lua` |     386 | not measured |           |           |            |
| `{tools.build}/web-generators.cjs`                |     104 |      100.0 % |         0 |         0 |            |
| `{tools.build}/render-arch-pkgbuild.cjs`          |      92 |      100.0 % |         0 |         0 |            |
| `{tools.build}/build-remote-mirrors.cjs`          |      44 |      100.0 % |         0 |         0 |            |
| `{tools.build}/build-site-islands.cjs`            |      43 |      100.0 % |         0 |         0 |            |
| `{tools.codegen}/lib/keylayout_canonical.lua`     |      35 | not measured |           |           |            |
| `{tools.build}/site-layout-library.cjs`           |      31 |      100.0 % |         0 |         0 |            |
| `{tools.build}/hotstring-generators.cjs`          |      12 |      100.0 % |         0 |         0 |            |
| `{tools.build}/run-generator.cjs`                 |      10 |      100.0 % |         0 |         0 |            |
| `{tools.build}/shortcut-generators.cjs`           |      10 |      100.0 % |         0 |         0 |            |
| `{tools.build}/build-generated-mounts.cjs`        |       2 |      100.0 % |         0 |         0 |            |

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
