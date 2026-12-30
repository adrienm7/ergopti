# Mutation lot: outside_lots_pages

Part A, « pages people use », of the files no lot held: 34 files. Branch `mutation/outside_lots_pages`, from `dev`
`d7adde559a`. Tests: Node. Rules: [README.md](README.md).

## Result, 30 December 2026

`node tools/mutation/run.cjs tools/mutation/modules/outside_lots_pages.mutation.json --check-equivalents`

Measured with the tests of `coverage-js-python`, which hold part of the two chart files and of the package entries and are
not on `dev` yet: without that branch the score is lower. Every mutant is killed or proved equivalent, but how it was
judged differs:

| Files                                                                                                                                                               | Judged by                                                                                                                                                                                              |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 26 files with mutants: metrics, key map, home row, palette, imports, layout trial, packages                                                                         | the official command, 100 %                                                                                                                                                                            |
| `ergopti-core/src/web/index.mjs` (26), `hotstrings/src/node/installed_catalog.js` (7), `generator/src/node/index.js` (12), `layout-optimot/src/common/index.js` (3) | a script outside the repository that runs the same mutants. The official command reports 41 of them open: their tests run a copy in a temporary folder, or are registered on `coverage-js-python` only |
| `HotstringEditor.svelte` (108)                                                                                                                                      | Stryker: `npx stryker run --mutate src/web/HotstringEditor.svelte` in `packages/features/hotstrings/web`; 5 left, all equivalent                                                                       |
| `keyboard-web/src/web/index.js`, `generator/src/windows/index.js`, `hotstring_palette/search.js`                                                                    | no mutant                                                                                                                                                                                              |

The 36 equivalents are in the configuration, one mutant each. A second reader tried to refute 39: three fell and are killed by
tests, five hold only for a history the recorders wrote, which their reason says or a repair made true.

The five of the Svelte component: `open()` sets the tags and the problems before the form is shown (the first value of each, and
the one `close()` leaves), and `remove()` compares a place with the edited one only after it answered for the same place, or
with `null`, which no place is under.

## Left out

- `packages/features/touch-keyboard/src/node/index.js` (94 mutants): rewritten on `site-v2-rest`. To measure after it lands.
- `packages/layout/generator/src/windows/index.js` is a candidate for removal: neither the exports, the published files nor
  any tool names it, only `tests/common/unit/entry.test.cjs` loads it.
