# Mutation lot: outside_lots_web_tools

JavaScript, Svelte and Python that no lot holds, listed on 30 December 2026 from `dev` `d7adde559a`. Branch
`mutation/outside_lots_web_tools`. Tests: Node and Python. Rules: [README.md](README.md).

## How the list was made

Every tracked `.js`, `.cjs`, `.mjs`, `.svelte` and `.py`, minus what a configuration mutates. Read: every
`*.mutation.json` of `dev` and of the open `mutation/*` branches, the Stryker configurations, the in-memory one, and
the file lists of the web lots (`*.web.json` of `57c6b77812`, whose branch is deleted). The mutants are counted by the
lister of `tools/mutation/run.cjs`; the scripts of the pages are counted the same way.

## Totals

| Part                                                |   Files |     Lines |   Mutants | Proposed owner                        |
| --------------------------------------------------- | ------: | --------: | --------: | ------------------------------------- |
| A. Pages people use                                 |      34 |      5774 |      4325 | outside_lots_web_tools (this session) |
| B. Updates, releases and their proofs               |      31 |      8680 |      9658 | outside_lots_web_tools (this session) |
| C. Builds of the phones and generators              |      36 |      6132 |      5928 | new session 1                         |
| D. What decides whether a push is green             |      50 |     14016 |     12237 | new session 2                         |
| E. Runners of the driver tests                      |      54 |      9949 |      7768 | new session 3                         |
| F. Maintainer tools and the in-memory mutation tool |      13 |      1949 |      1410 | new session 3                         |
| G. Port contracts                                   |      21 |      3862 |      1699 | new session 1                         |
| **All**                                             | **239** | **50362** | **43025** |                                       |

| Folder                      | Files | Lines | Mutants |
| --------------------------- | ----: | ----: | ------: |
| `tools/test`                |   127 | 31696 |   28955 |
| `apps/ergoptia/src/common`  |    39 |  8013 |    5407 |
| `apps/ergoptia/src/android` |    26 |  4555 |    4413 |
| `packages`                  |    15 |  1444 |     473 |
| `tools/mutation`            |     9 |  1149 |     846 |
| `tools/build`               |     8 |   953 |     856 |
| `tools/coverage`            |     7 |   841 |     613 |
| `apps/ergoptia/src/ios`     |     3 |   732 |     754 |
| `tools/dev`                 |     3 |   450 |     316 |
| `tools/maintainer`          |     1 |   350 |     248 |
| `apps/lab/src/common`       |     1 |   179 |     144 |

## Results of parts A and B

Measured on 30 and 31 December 2026, part by part, with `node tools/mutation/run.cjs <configuration>`; the
configuration of both parts was `tools/mutation/modules/outside_lots_web_tools.mutation.json`. The score counts every
mutant, the equivalent ones included. Since 31 December the pages of part A are measured once, by
`outside_lots_pages.mutation.json`; only `touch-keyboard/src/node/index.js`, which that lot leaves out, stays here.

| Part measured             |    Mutants |       Score | Equivalent |    Open |
| ------------------------- | ---------: | ----------: | ---------: | ------: |
| Pages and package entries |      1,820 |     98.46 % |         17 |      11 |
| Statistics pages          |      2,505 |     99.24 % |         14 |       5 |
| Releases and updates      |      5,090 |     96.60 % |        125 |      48 |
| Linux lanes and records   |      2,698 |     96.59 % |         53 |      39 |
| Python scripts            |      1,775 |     97.46 % |         37 |       8 |
| **Both parts**            | **13,888** | **97.43 %** |    **246** | **111** |

Seven mutants of `hotstrings/src/node/installed_catalog.js` and three of `layout-optimot/src/common/index.js` are listed
as uncovered: the files they read are laid beside them only when the package is made, so their tests run on a copy, or
by another path. Applied by hand, nine are killed and one (`'utf8'`) changes nothing.

The statistics pages were measured on a private merge with the coverage branch, whose tests hold a part of them.

### How an equivalent was admitted

Each entry has its own reason and its occurrence. A second reader, told to refute, read all the claims with experiments
and refuted or doubted about four in ten: those are tested now, or open. A check that comes later and refuses « the same
way » is no proof: the line printed, the step reached or the file left behind may differ.

### What stays open, and why

The list is `outside_lots_web_tools.survivors.tsv`.

- **A question asked again between two steps** (`current()`, `admit()`, `cohortCurrent()`…): the next one refuses the
  same thing a moment later. Only a change that comes and goes between both shows the difference.
- **A file planted by a program of the same account in a folder just made** (`'wx'`), or replaced between its facts and
  its reading.
- **A bound of one more byte** (64 MiB of names, 8 MiB of a source): shown only by a file of that very size.
- **The label « Précision (%) » of the typing page** (`charts.js`): fixed on the coverage branch, and tested once both
  branches are joined.
- **Two mutants of the statistics pages**, killed by a test written after their measure (`c66f527e56`).
- **A few waits and memory effects of `run-linux-managed-http-phase.py`.**

### To know before going on

- `prepare-linux-managed-http-snapshot.py` admits 20,000 files; `apps/ergoptia/src` holds 14,349. The next bound to be
  reached will refuse every network test.
- `tools/test/scan-log-leaks.cjs` is a tool run by hand: no check and no workflow calls it. Candidate for removal.
- The Python tests of this lot run in the integration once `run-python-tests.cjs` of the coverage branch is joined. On
  `dev`, `test-linux-runtime-boundary-diagnostics.py`, `test-linux-runtime-checkpoint-flush.py`,
  `test-linux-window-visible-search-diagnostics.py` and `test-rebuild-sqlite-bridge.py` are run by nobody either.

## The files

### A. Pages people use

| File                                                              | Lines |             Mutants |
| ----------------------------------------------------------------- | ----: | ------------------: |
| `apps/ergoptia/src/common/ui/metrics_apps/charts.js`              |   863 |                 963 |
| `apps/ergoptia/src/common/ui/metrics_typing/charts.js`            |  1059 |                 744 |
| `apps/ergoptia/src/common/ui/metrics_typing/answers/answers.js`   |   462 |                 512 |
| `apps/ergoptia/src/common/ui/keyboard_map/model.js`               |   332 |                 329 |
| `apps/ergoptia/src/common/ui/metrics_apps/answers.js`             |   302 |                 286 |
| `apps/ergoptia/src/common/ui/keyboard_map/view.js`                |   177 |                 201 |
| `apps/ergoptia/src/common/ui/keyboard_map/board.js`               |   208 |                 197 |
| `apps/lab/src/common/layout_try/typing.js`                        |   179 |                 144 |
| `packages/features/dictionary/src/node/index.js`                  |   225 |                 126 |
| `packages/features/touch-keyboard/src/node/index.js`              |   134 |                  94 |
| `apps/ergoptia/src/common/ui/hotstring_palette/page/view.js`      |    89 |                  90 |
| `apps/ergoptia/src/common/ui/hotstring_import/wizard/page.js`     |   116 |                  72 |
| `apps/ergoptia/src/common/ui/home_row/model.js`                   |   109 |                  67 |
| `apps/ergoptia/src/common/ui/hotstring_palette/search/history.js` |    64 |                  58 |
| `packages/features/hotstrings/src/node/catalog.js`                |   151 |                  54 |
| `packages/analysis/corpus/src/node/index.js`                      |   104 |                  47 |
| `packages/services/i18n/src/node/index.js`                        |    79 |                  41 |
| `apps/ergoptia/src/common/ui/remap_import/core/settings.js`       |    40 |                  38 |
| `packages/features/tap-hold/src/web/keys.js`                      |    70 |                  34 |
| `apps/ergoptia/src/common/ui/hotstring_import/readers/files.js`   |    64 |                  34 |
| `apps/ergoptia/src/common/ui/hotstring_palette/search/text.js`    |    57 |                  33 |
| `apps/ergoptia/src/common/ui/hotstring_palette/page/choice.js`    |    61 |                  30 |
| `apps/ergoptia/src/common/ui/hotstring_import/plan/names.js`      |    59 |                  27 |
| `apps/ergoptia/src/common/ui/hotstring_import/readers/html.js`    |    44 |                  27 |
| `packages/core/ergopti-core/src/web/index.mjs`                    |    48 |                  26 |
| `packages/services/ai/src/common/index.js`                        |   108 |                  21 |
| `packages/layout/generator/src/node/index.js`                     |   106 |                  12 |
| `packages/features/tap-hold/src/web/index.js`                     |    41 |                   8 |
| `packages/features/hotstrings/src/node/installed_catalog.js`      |    50 |                   7 |
| `packages/layout/layout-optimot/src/common/index.js`              |    31 |                   3 |
| `packages/features/hotstrings/web/src/web/HotstringEditor.svelte` |   216 | not listed (Svelte) |
| `packages/features/keyboard-web/src/web/index.js`                 |    63 |                   0 |
| `packages/layout/generator/src/windows/index.js`                  |    18 |                   0 |
| `apps/ergoptia/src/common/ui/hotstring_palette/search.js`         |    45 |                   0 |

### B. Updates, releases and their proofs

| File                                                   | Lines | Mutants |
| ------------------------------------------------------ | ----: | ------: |
| `tools/test/run-linux-nix-native.cjs`                  |   763 |     922 |
| `tools/test/run-linux-updater-temp-native.cjs`         |   797 |     912 |
| `tools/test/run-linux-managed-http-native.cjs`         |   784 |     869 |
| `tools/test/run-linux-updater-archive-native.cjs`      |   581 |     688 |
| `tools/test/run-linux-managed-http-phase.py`           |   490 |     686 |
| `tools/test/desktop-ci-evidence.cjs`                   |   807 |     635 |
| `tools/test/prepare-linux-lua54-native-provider.cjs`   |   447 |     564 |
| `tools/test/linux-managed-http-evidence.cjs`           |   301 |     460 |
| `tools/test/compiled-upgrade-contract.cjs`             |   460 |     455 |
| `tools/test/linux-ci-evidence.cjs`                     |   387 |     441 |
| `tools/test/prepare-linux-updater-archive-snapshot.py` |   230 |     365 |
| `tools/test/run-linux-fd-sha256-native.cjs`            |   371 |     327 |
| `tools/test/linux_distro_suite_diagnostic.py`          |   173 |     283 |
| `tools/test/linux-unit-failure-excerpt.cjs`            |   240 |     250 |
| `tools/test/prepare-linux-managed-http-snapshot.py`    |   190 |     235 |
| `tools/test/run-linux-archive-source-controls.cjs`     |   239 |     233 |
| `tools/test/macos-layout-bundle-native.cjs`            |   227 |     221 |
| `tools/test/run-linux-runtime-native.cjs`              |   177 |     215 |
| `tools/test/generated-linux-native-artifacts.cjs`      |   192 |     201 |
| `tools/test/export-macos-managed-http-test-deps.py`    |    94 |     138 |
| `tools/build/remap_runtime_engine_folders.py`          |   108 |      95 |
| `tools/test/linux-updater-archive-evidence.cjs`        |    76 |      94 |
| `tools/test/run-linux-network-runtime.cjs`             |   137 |      90 |
| `tools/test/run-linux-nix-git-inventory.py`            |    65 |      68 |
| `tools/test/run-linux-portable-network-native.cjs`     |    60 |      58 |
| `tools/test/linux-network-runtime-evidence.cjs`        |    31 |      40 |
| `tools/test/run-linux-http-stream-receipts.cjs`        |    60 |      39 |
| `tools/test/lib/macos-launch-records.cjs`              |    58 |      33 |
| `tools/test/lib/update-proof.cjs`                      |    72 |      29 |
| `tools/test/lib/updater-run-end.cjs`                   |    37 |      11 |
| `tools/test/lib/installed-macos-engine.cjs`            |    26 |       1 |

### C. Builds of the phones and generators

| File                                                      | Lines | Mutants |
| --------------------------------------------------------- | ----: | ------: |
| `apps/ergoptia/src/android/tools/type-on-systems.cjs`     |   397 |     458 |
| `apps/ergoptia/src/android/tools/run-tests.cjs`           |   439 |     418 |
| `apps/ergoptia/src/ios/tools/make-resources.mjs`          |   406 |     410 |
| `apps/ergoptia/src/android/tools/type-with-keyboard.cjs`  |   367 |     367 |
| `tools/build/train-next-word.py`                          |   274 |     324 |
| `apps/ergoptia/src/ios/tools/run-simulator.mjs`           |   275 |     310 |
| `apps/ergoptia/src/android/tools/make-system-layouts.cjs` |   211 |     254 |
| `apps/ergoptia/src/android/tools/compare-keyboards.cjs`   |   218 |     226 |
| `apps/ergoptia/src/android/tools/bench.cjs`               |   253 |     225 |
| `apps/ergoptia/src/android/tools/emoji_font.py`           |   234 |     220 |
| `apps/ergoptia/src/android/tools/make-data.cjs`           |   217 |     215 |
| `apps/ergoptia/src/android/tools/make-emoji-fonts.mjs`    |   182 |     206 |
| `apps/ergoptia/src/android/tools/build-bundle.cjs`        |   175 |     185 |
| `apps/ergoptia/src/android/tools/store-pictures.cjs`      |   174 |     178 |
| `apps/ergoptia/src/android/tools/type-in-fields.cjs`      |   169 |     176 |
| `apps/ergoptia/src/android/tools/phone.cjs`               |   162 |     165 |
| `apps/ergoptia/src/android/tools/key-places.cjs`          |   145 |     153 |
| `tools/build/gen-tap-hold-android-data.cjs`               |   204 |     152 |
| `apps/ergoptia/src/android/tools/make-emoji.mjs`          |   182 |     145 |
| `apps/ergoptia/src/android/tools/measure-frames.cjs`      |   138 |     138 |
| `apps/ergoptia/src/android/tools/lint-app.cjs`            |   123 |     110 |
| `apps/ergoptia/src/android/tools/libraries.cjs`           |   144 |      90 |
| `apps/ergoptia/src/android/tools/type-from-bundle.cjs`    |    79 |      84 |
| `tools/build/android.cjs`                                 |    67 |      80 |
| `apps/ergoptia/src/android/tools/make-pictures.cjs`       |    88 |      74 |
| `apps/ergoptia/src/android/tools/build-probe.cjs`         |    81 |      72 |
| `apps/ergoptia/src/android/tools/measure-opening.cjs`     |    99 |      68 |
| `tools/build/build-module-roots.cjs`                      |   111 |      68 |
| `apps/ergoptia/src/android/tools/layout-pack.mjs`         |    62 |      63 |
| `tools/build/build-site-seo.cjs`                          |    96 |      62 |
| `tools/build/ios.cjs`                                     |    47 |      61 |
| `apps/ergoptia/src/android/tools/emoji-font-sources.mjs`  |   107 |      58 |
| `apps/ergoptia/src/android/tools/word-files.cjs`          |    58 |      36 |
| `apps/ergoptia/src/ios/tools/make-project.mjs`            |    51 |      34 |
| `apps/ergoptia/src/android/tools/tap-hold-cases.mjs`      |    51 |      29 |
| `tools/build/feature-generators.cjs`                      |    46 |      14 |

### D. What decides whether a push is green

| File                                         | Lines | Mutants |
| -------------------------------------------- | ----: | ------: |
| `tools/test/verify-change.cjs`               |  2393 |    2109 |
| `tools/test/find-false-greens.cjs`           |  1457 |    1484 |
| `tools/test/ci-full-default.cjs`             |   869 |     838 |
| `tools/test/ci-pipeline.cjs`                 |   700 |     689 |
| `tools/test/report.cjs`                      |   477 |     515 |
| `tools/test/lib/learn-content-check.cjs`     |   373 |     478 |
| `tools/test/run-js-suite.cjs`                |   491 |     457 |
| `tools/test/validate-ahk-suite-manifest.cjs` |   229 |     323 |
| `tools/test/lib/js-feature-inventory.cjs`    |   257 |     301 |
| `tools/test/record-check-scans.cjs`          |   406 |     298 |
| `tools/test/find-unstable-tests.cjs`         |   280 |     297 |
| `tools/test/stress-tests.cjs`                |   295 |     268 |
| `tools/test/lib/gate-evidence.cjs`           |   353 |     265 |
| `tools/test/linux-feature-parity.cjs`        |   233 |     262 |
| `tools/test/push-verdict.cjs`                |   342 |     262 |
| `tools/test/lib/change-verdict.cjs`          |   322 |     256 |
| `tools/test/lib/js-feature-results.cjs`      |   207 |     242 |
| `tools/test/lib/change-baseline.cjs`         |   322 |     208 |
| `tools/test/lib/learn-translation-check.cjs` |   271 |     206 |
| `tools/test/lib/host-prerequisites.cjs`      |   201 |     191 |
| `tools/test/validate-ahk-e2e-manifest.cjs`   |   147 |     191 |
| `tools/test/lib/job-slots.cjs`               |   200 |     183 |
| `tools/test/lib/change-features.cjs`         |   297 |     160 |
| `tools/test/lib/gate-failures.cjs`           |   202 |     158 |
| `tools/test/scan-log-leaks.cjs`              |   136 |     131 |
| `tools/test/lib/check-outputs.cjs`           |   145 |     109 |
| `tools/test/lib/host-toolchain.cjs`          |   138 |     105 |
| `tools/test/lib/stress-conditions.cjs`       |   139 |     105 |
| `tools/test/lib/check-scans.cjs`             |   244 |     103 |
| `tools/test/lib/file-naming.cjs`             |   139 |     101 |
| `tools/test/lib/stress-plan.cjs`             |   139 |      98 |
| `tools/test/lib/module-reads.cjs`            |   174 |      95 |
| `tools/test/layout-matrix-summary.cjs`       |    89 |      79 |
| `tools/test/lib/carried-evidence.cjs`        |   140 |      79 |
| `tools/test/lib/read-guard.cjs`              |   156 |      76 |
| `tools/test/lib/known-debt.cjs`              |   157 |      75 |
| `tools/test/lib/driver-test-readers.cjs`     |   158 |      69 |
| `tools/test/lib/read-watch.cjs`              |    78 |      69 |
| `tools/test/lib/ci-beside-jobs.cjs`          |    89 |      60 |
| `tools/test/lib/static-gates.cjs`            |    77 |      50 |
| `tools/test/lib/check-sources.cjs`           |    61 |      39 |
| `tools/test/lib/host-capabilities.cjs`       |    90 |      39 |
| `tools/test/lib/js-suite-spawn.cjs`          |    41 |      29 |
| `tools/test/run-writer-in-private-copy.cjs`  |    50 |      28 |
| `tools/test/lib/isolated-git-env.cjs`        |    68 |      19 |
| `tools/test/lib/source-bound-gates.cjs`      |    40 |      12 |
| `tools/test/lib/scratch-copies.cjs`          |    58 |      10 |
| `tools/test/lib/bound-measurements.cjs`      |    38 |       9 |
| `tools/test/lib/gate-interruption.cjs`       |    30 |       6 |
| `tools/test/lib/hang-bound.cjs`              |    18 |       1 |

### E. Runners of the driver tests

| File                                              | Lines | Mutants |
| ------------------------------------------------- | ----: | ------: |
| `tools/test/screen-reader/run.cjs`                |   765 |     591 |
| `tools/test/ahk-parallel.cjs`                     |   527 |     514 |
| `tools/test/screen-reader/phrases.cjs`            |   446 |     498 |
| `tools/test/screen-reader/readers.cjs`            |   595 |     461 |
| `tools/test/run-ahk-wine-suite.cjs`               |   444 |     377 |
| `tools/test/lib/wine-host.cjs`                    |   447 |     363 |
| `tools/test/lib/windows-owned-runtime.cjs`        |   513 |     335 |
| `tools/test/lib/windows-real-ollama.cjs`          |   482 |     323 |
| `tools/test/lib/lua-shards.cjs`                   |   350 |     271 |
| `tools/test/run-linux-window-switch-receipts.cjs` |   234 |     255 |
| `tools/test/lib/pe-export-forwards.cjs`           |   210 |     214 |
| `tools/test/lib/nearest-ahk-tests.cjs`            |   174 |     194 |
| `tools/test/run-macos-tooltip-canvas-tests.cjs`   |   128 |     177 |
| `tools/test/ahk-session-resources.cjs`            |   201 |     168 |
| `tools/coverage/lua/sources.cjs`                  |   173 |     160 |
| `tools/test/lib/wine-boot.cjs`                    |   200 |     151 |
| `tools/test/lib/portable-c-compiler.cjs`          |   164 |     146 |
| `tools/coverage/lua/run.cjs`                      |   150 |     140 |
| `tools/test/run-hs274-diagnostics-tests.cjs`      |   178 |     132 |
| `tools/coverage/lua/record.cjs`                   |   201 |     131 |
| `tools/test/lib/ahk-wine-ledger.cjs`              |   159 |     120 |
| `tools/test/run-linux-lua.cjs`                    |   134 |     120 |
| `tools/test/run-lua-shards.cjs`                   |   135 |     110 |
| `tools/test/screen-reader/transcript.cjs`         |   196 |     109 |
| `tools/test/run-nav-event-owner-portable.cjs`     |   148 |     100 |
| `tools/test/find-order-culprit.cjs`               |   120 |      95 |
| `tools/test/lib/wine-batch-results.cjs`           |   128 |      94 |
| `tools/test/update-unit-durations.cjs`            |    91 |      90 |
| `tools/test/lib/app-window-host.cjs`              |   156 |      83 |
| `tools/test/lib/wine-gate.cjs`                    |   135 |      81 |
| `tools/test/ahk-machine-lock.cjs`                 |   126 |      76 |
| `tools/test/lib/ahk-startup-fixture.cjs`          |   131 |      76 |
| `tools/test/fetch-real-ollama.cjs`                |   118 |      74 |
| `tools/coverage/lua/reasons.cjs`                  |    90 |      73 |
| `tools/test/run-go-proxy-relay.cjs`               |   106 |      73 |
| `tools/test/lib/onboarding-tap-holds.cjs`         |    89 |      71 |
| `tools/test/run-python-network-tests.cjs`         |    79 |      70 |
| `tools/test/lib/script-assembly.cjs`              |   149 |      65 |
| `tools/test/run-go-route-plan.cjs`                |    90 |      61 |
| `tools/coverage/lua/combine.cjs`                  |   109 |      54 |
| `tools/test/run-macos-swift-launcher.cjs`         |    70 |      48 |
| `tools/test/lib/order-culprit.cjs`                |    55 |      45 |
| `tools/test/run-windows-terminal-output-plan.cjs` |    84 |      45 |
| `tools/test/run-windows-hook-trace-core.cjs`      |    78 |      44 |
| `tools/test/run-windows-replay-route-core.cjs`    |    81 |      44 |
| `tools/test/lib/app-dirs.cjs`                     |    87 |      41 |
| `tools/test/run-linux-xkb-source.cjs`             |    51 |      33 |
| `tools/test/run-xkb-python-tests.cjs`             |    52 |      32 |
| `tools/test/lib/wine-batches.cjs`                 |    57 |      29 |
| `tools/coverage/lua/ledger.cjs`                   |    75 |      28 |
| `tools/coverage/lua/file-names.cjs`               |    43 |      27 |
| `tools/test/lib/private-runners.cjs`              |    53 |      25 |
| `tools/test/lib/wine-kernel32.cjs`                |    53 |      18 |
| `tools/test/lib/unit-durations.cjs`               |    39 |      13 |

### F. Maintainer tools and the in-memory mutation tool

| File                                                 | Lines | Mutants |
| ---------------------------------------------------- | ----: | ------: |
| `tools/maintainer/rename-folder.cjs`                 |   350 |     248 |
| `tools/dev/coordinator/merge-check-scans.cjs`        |   289 |     187 |
| `tools/mutation/in-memory/worker.cjs`                |   229 |     175 |
| `tools/mutation/in-memory/measure.cjs`               |   192 |     170 |
| `tools/mutation/in-memory/judge.cjs`                 |   194 |     167 |
| `tools/dev/ahk/personal-section.js`                  |   131 |     109 |
| `tools/mutation/in-memory/run.cjs`                   |    93 |      74 |
| `tools/mutation/in-memory/rank.cjs`                  |    94 |      72 |
| `tools/mutation/in-memory/store.cjs`                 |   113 |      72 |
| `tools/mutation/in-memory/pool.cjs`                  |   122 |      60 |
| `tools/mutation/in-memory/fresh.cjs`                 |    82 |      42 |
| `tools/dev/ahk/remove_ahk_personal_configuration.js` |    30 |      20 |
| `tools/mutation/in-memory/hook.cjs`                  |    30 |      14 |

### G. Port contracts

| File                                                              | Lines | Mutants |
| ----------------------------------------------------------------- | ----: | ------: |
| `apps/ergoptia/src/common/core/ports/TimerScheduler.spec.js`      |   211 |     133 |
| `apps/ergoptia/src/common/core/ports/TooltipRenderer.spec.js`     |   258 |     133 |
| `apps/ergoptia/src/common/core/ports/KeyboardHook.spec.js`        |   247 |     109 |
| `apps/ergoptia/src/common/core/ports/HotkeyRegistrar.spec.js`     |   194 |      92 |
| `apps/ergoptia/src/common/core/ports/GraphicsRenderer.spec.js`    |   197 |      91 |
| `apps/ergoptia/src/common/core/ports/FileSystem.spec.js`          |   189 |      90 |
| `apps/ergoptia/src/common/core/ports/HttpClient.spec.js`          |   187 |      89 |
| `apps/ergoptia/src/common/core/ports/Storage.spec.js`             |   194 |      87 |
| `apps/ergoptia/src/common/core/ports/TrayMenu.spec.js`            |   254 |      86 |
| `apps/ergoptia/src/common/core/ports/WindowManager.spec.js`       |   200 |      86 |
| `apps/ergoptia/src/common/core/ports/MouseControl.spec.js`        |   191 |      83 |
| `apps/ergoptia/src/common/core/ports/Clipboard.spec.js`           |   175 |      74 |
| `apps/ergoptia/src/common/core/ports/Notifier.spec.js`            |   152 |      72 |
| `apps/ergoptia/src/common/core/ports/TextSender.spec.js`          |   174 |      69 |
| `apps/ergoptia/src/common/core/ports/ProcessLifecycle.spec.js`    |   164 |      64 |
| `apps/ergoptia/src/common/core/ports/WindowInfo.spec.js`          |   166 |      60 |
| `apps/ergoptia/src/common/core/ports/KeyState.spec.js`            |   136 |      59 |
| `apps/ergoptia/src/common/core/ports/Crypto.spec.js`              |   131 |      57 |
| `apps/ergoptia/src/common/core/ports/SecureFieldDetector.spec.js` |   158 |      57 |
| `apps/ergoptia/src/common/core/ports/AppLauncher.spec.js`         |   145 |      54 |
| `apps/ergoptia/src/common/core/ports/NetworkInfo.spec.js`         |   139 |      54 |

## Left out

| Reason                                                        | Files |   Lines |
| ------------------------------------------------------------- | ----: | ------: |
| Held by a lot                                                 |  1556 |  388107 |
| Copy, byte for byte, of a file held by a lot (package mounts) |    97 |   74264 |
| Copy of a file listed above                                   |     1 |     179 |
| Test, fixture or test support                                 |  4336 | 1093503 |
| Helper only tests name, in `tools/test/lib`                   |   189 |   29107 |
| In a `_generated` folder                                      |   171 |   35279 |
| Vendored library                                              |     8 |     814 |
| Under `tools/prototypes`                                      |     2 |     362 |

Left out one by one:

- **Generated: its source is owned (`settings/data/value_schema/value_check.js`) or is data:** `apps/ergoptia/src/common/core/text/data/identifiers.py` (65), `apps/ergoptia/src/common/ui/value_check.js` (677).
- **Held by `web-packages`: 100 % on its page, moved since its configuration was written:** `packages/layout/generator/src/windows/kbd-dll/build.cjs` (120), `packages/layout/generator/src/windows/kbd-dll/installer.cjs` (636).
- **Engine that moves to Rust after 2.0:** `packages/features/tap-hold/src/web/engine.js` (320).
- **Reference in pseudocode and types, no algorithm a host runs (see `stryker.config.mjs`); the engines move to Rust:** `apps/ergoptia/src/common/core/text/data/domain/Expander.spec.js` (207), `apps/ergoptia/src/common/core/text/data/domain/GestureRecognizer.spec.js` (283), `apps/ergoptia/src/common/core/text/data/domain/Terminators.spec.js` (424).
- **Configuration of a tool without logic, or a demonstration page that is not published:** `packages/features/emulator/src/web/demo/demo.js` (299), `packages/features/emulator/vite.config.js` (53), `packages/features/hotstrings/web/stryker.config.mjs` (39), `stryker.config.mjs` (130), `tools/__init__.py` (2), `vite.config.js` (51).
- **Support of tests: only checks load it:** `tools/test/fake-network.cjs` (67), `tools/test/lib/app-window-visit.cjs` (108), `tools/test/lib/fake-network.cjs` (1066), `tools/test/lib/i18n-dynamic-keys/context.cjs` (226), `tools/test/lib/i18n-dynamic-keys/drivers.cjs` (646), `tools/test/lib/i18n-dynamic-keys/home-row.cjs` (47), `tools/test/lib/i18n-dynamic-keys/import.cjs` (89), `tools/test/lib/i18n-dynamic-keys/pages.cjs` (600), `tools/test/lib/i18n-dynamic-keys/sequences.cjs` (37), `tools/test/lib/i18n-key-sites.cjs` (473), `tools/test/lib/linux-updater-fixture-cases.cjs` (57), `tools/test/lib/site-visit.cjs` (222), `tools/test/lib/tiny-gguf.cjs` (177), `tools/test/lib/visual-geometry/findings.cjs` (87), `tools/test/lib/visual-geometry/index.cjs` (150), `tools/test/lib/visual-geometry/page/alone.js` (200), `tools/test/lib/visual-geometry/page/cards.js` (156), `tools/test/lib/visual-geometry/page/kinds.js` (130), `tools/test/lib/visual-geometry/page/model.js` (334), `tools/test/lib/visual-geometry/page/report.js` (80), `tools/test/lib/visual-geometry/page/rows.js` (180), `tools/test/lib/visual-geometry/page/shared-edge.js` (157), `tools/test/lib/visual-geometry/page/spacing.js` (210), `tools/test/lib/visual-geometry/page/tables.js` (88), `tools/test/lib/visual-geometry/page/text.js` (142), `tools/test/lib/visual-geometry/page/words.js` (209), `tools/test/lib/visual-geometry/proofs.cjs` (302), `tools/test/lib/visual-geometry/shots.cjs` (104), `tools/test/lib/visual-geometry/views.cjs` (190), `tools/test/lib/visual-geometry/walks.cjs` (403), `tools/test/lib/visual-geometry/words.cjs` (100), `tools/test/lib/word-replay-lua.cjs` (313), `tools/test/macos_native_http_client_root_controls.py` (403), `tools/test/macos_native_http_clock_contract_controls.py` (181), `tools/test/macos_native_http_clock_passive_receiving_controls.py` (360), `tools/test/macos_native_http_fixture_builder_controls.py` (414), `tools/test/menu-declaration-cases.cjs` (85).
- **A test:** `tools/test/test-linux-archive-native-lifecycle.py` (114), `tools/test/test-linux-metrics-aggregation-native.py` (131), `tools/test/test-linux-native-dialog-titles.py` (485), `tools/test/test-linux-runtime-acceptance-diagnostics.py` (395), `tools/test/test-linux-runtime-boundary-diagnostics.py` (327), `tools/test/test-linux-runtime-checkpoint-flush.py` (325), `tools/test/test-linux-updater-archive-snapshot.py` (213), `tools/test/test-linux-window-visible-search-diagnostics.py` (368), `tools/test/test-metrics-histogram-native.py` (86), `tools/test/test-rebuild-sqlite-bridge.py` (63).
