# Mutation configurations that miss the tests of their sources

Counted on 30 December over the 82 configurations of the mutation modules, as this branch
has them. A source is listed when unit tests of its lane name it (its module or its file, by
the last two parts of its path) and the configuration selects none of them: most of these
tests moved to the packages while the globs kept naming the driver folders. The names are read
in the text of the tests: a source only a helper loads is not seen, and a common name can be
another module. The sources, one by one: [blind-configurations.tsv](blind-configurations.tsv).

Since then every run says it first: `tools/mutation/run.cjs` prints the sources only tests
left out name (`tools/mutation/blind-sources.cjs`), and goes on. A finished lot keeps its
score: a source without its tests gives false survivors, never false kills. The globs of
`ai-common-servers`, `ai-common-policy`, `core-text-a`, `core-text-b`, `hotstrings-common`,
`shared-dictionary`, `layouts` and `shortcuts-lua` are widened here, those of
`hotstrings-linux*` on `mutation/last-hotstrings-lua-fin`. One name stays in the warning of
`layouts`: `engine.utils`, which in the tests of the metrics is another module.

`tools/mutation/uncovered-tests.cjs`, run with the checks of the tools, now refuses a
configuration that leaves out all the tests of a package or of a source: see
`repairs-updater.md`.

24 configurations, 326 sources. The figures are the sources without any selected test, then
the test files selected and the test files that name a source of the configuration.

| Configuration               | Sources whose tests are left out                                                        |
| --------------------------- | --------------------------------------------------------------------------------------- |
| `actions-macos-shortcuts`   | macos 1 of 12 (477 selected, 2 naming)                                                  |
| `actions-workflows-lua`     | macos 4 of 25 (481 selected, 28 naming)                                                 |
| `actions-workflows-windows` | windows 4 of 24 (182 selected, 6 naming)                                                |
| `ai-common-policy`          | linux 27 of 36 (3 selected, 91 naming); macos 25 of 36 (3 selected, 94 naming)          |
| `ai-common-servers`         | linux 27 of 29 (1368 selected, 97 naming); macos 16 of 29 (1837 selected, 59 naming)    |
| `core-text-a`               | linux 2 of 3 (29 selected, 536 naming); macos 2 of 3 (62 selected, 486 naming)          |
| `core-text-b`               | linux 12 of 20 (13 selected, 337 naming); macos 16 of 20 (13 selected, 311 naming)      |
| `core-windows`              | windows 3 of 105 (1075 selected, 52 naming)                                             |
| `entry-points`              | linux 1 of 10 (286 selected, 13 naming); macos 1 of 10 (1938 selected, 103 naming)      |
| `hotstrings-common`         | macos 19 of 85 (100 selected, 84 naming); linux 17 of 85 (104 selected, 133 naming)     |
| `hotstrings-linux`          | linux 16 of 46 (222 selected, 462 naming)                                               |
| `hotstrings-linux-daemon`   | linux 1 of 1 (119 selected, 5 naming)                                                   |
| `hotstrings-linux-ui`       | linux 2 of 8 (45 selected, 68 naming)                                                   |
| `keyboard-lua`              | macos 10 of 74 (2616 selected, 444 naming)                                              |
| `layouts`                   | macos 7 of 67 (214 selected, 329 naming); linux 5 of 76 (265 selected, 241 naming)      |
| `layouts-windows`           | windows 26 of 40 (1129 selected, 35 naming)                                             |
| `metrics-linux`             | linux 22 of 43 (1368 selected, 371 naming)                                              |
| `metrics-windows`           | windows 3 of 97 (412 selected, 28 naming)                                               |
| `settings`                  | linux 22 of 164 (852 selected, 726 naming); macos 10 of 160 (1230 selected, 734 naming) |
| `settings-windows`          | windows 6 of 48 (1129 selected, 26 naming)                                              |
| `shared-dictionary`         | macos 1 of 34 (12 selected, 7 naming); linux 1 of 34 (15 selected, 11 naming)           |
| `shortcuts-lua`             | macos 2 of 28 (357 selected, 167 naming); linux 1 of 41 (441 selected, 444 naming)      |
| `tap-hold`                  | linux 6 of 34 (447 selected, 497 naming); macos 2 of 28 (1135 selected, 44 naming)      |
| `updater-windows`           | windows 6 of 15 (26 selected, 6 naming)                                                 |
