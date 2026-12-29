# Mutation lot: web-layout-editor

Layout editor page, keyboard map, layout trial, home row. Branch `mutation/web-layout-editor`. Tests: JavaScript. Rules: [README.md](README.md).

## Work to do

Measured on 2026-12-26 at 17:59 (Paris time): 372 mutants of the 7,489 judged in the files a check loads, 49 killed (**13 %**), 323 survived, 0 that no check executes. Files judged almost in full: 0 of 10; in the others the score is that of a sample spread over the file. Files no check loads: 3. Survivors: [web-layout-editor.survivors.tsv](web-layout-editor.survivors.tsv) (state `uncovered`: no check executes that place; `survived-partial`: still alive after 45 s of checks, not judged further).

### Command of the writers

Once per checkout, as a normal user, with Node, `lua` 5.4 and, for the keyboard DLL, `makensis` on `PATH` (`--overlay` keeps the two scripts of this branch):

```sh
npm ci
git fetch origin mutation/layouts-windows && git restore --overlay --source=fd41cb60dc tools/mutation
export XDG_RUNTIME_DIR=$(mktemp -d)
```

Then, for the source file being worked on (any part of its path):

```sh
node tools/mutation/modules/web-lots.measure.cjs web-layout-editor.web.json --file=<part of the path>
node tools/mutation/modules/web-lots.measure.cjs web-layout-editor.web.json --file=<the same> --report --tsv=.mutation-cache
```

The first command traces the checks the lot's configuration lists (about two minutes, kept in `.mutation-cache/web/`), then judges every mutant. A new test must be named `tools/test/test-mutation-*.cjs` to be picked up; after **editing** any traced check, add `--retrace`; `--all-checks` searches the whole suite again (15 minutes). `--sample=50` gives a first estimate. The second command prints « file, mutants, judged, score, survived, not executed, checks » and writes the survivors to `.mutation-cache/web-layout-editor.survivors.tsv`. The lot is done when every file reads 100 % without `--sample`. A test must evaluate the real file (`vm` or `require`), never read its text to assert on it. One measurement per checkout at a time.

### State per file

| File                           | Mutants | Judged | Score | Survived | Not executed | Checks |
| ------------------------------ | ------: | -----: | ----: | -------: | -----------: | -----: |
| `layout_editor/editor_page.js` |    5637 |     12 |   0 % |       12 |            0 |     10 |
| `keyboard_map/script.js`       |     291 |     60 |   0 % |       60 |            0 |      1 |
| `layout_try/try_page.js`       |     268 |     60 |   2 % |       59 |            0 |      7 |
| `keyboard_map/words.js`        |     199 |     60 |  28 % |       43 |            0 |      3 |
| `layout_editor/board_keys.js`  |     193 |     60 |   0 % |       60 |            0 |      7 |
| `keyboard_map/routes.js`       |      96 |     60 |  45 % |       33 |            0 |      1 |
| `layout_editor/standalone.js`  |      94 |     60 |   7 % |       56 |            0 |      7 |

Paths are below `apps/ergoptia/src/_shared/ui/` unless they start with another folder.

### Files no check loads

Every mutant of these survives by construction: write their tests from the behaviors of the tasks below (the browser suite was not counted).

- `home_row/script.js` (340 mutants)
- `keyboard_map/marks.js` (208 mutants)
- `keyboard_map/list.js` (163 mutants)

### Tasks for up to six agents

Each agent owns its source files and its new test files (in `tools/test/` unless said otherwise), 500 lines a file at most. Order the work inside a task from what the user types or could lose.

#### Agent A

Sources: `layout_editor/editor_page.js`.
New tests: `test-mutation-layout-editor-open-save-*.cjs`.
Imitate: test-layout-editor-levels.cjs, ui-pages/pages/keyboards-editor-page.test.cjs, test-layout-editor-package.cjs.

- Open, import and paste each format; a refused file says why and changes nothing.
- Save and export: what was edited is in the file; unsaved work asks before it is replaced.
- Autosave and restore of the workspace; a broken stored workspace is refused and kept.
- Tabs: new, rename, duplicate, close, import, export. Versions: save, restore, delete, differences.

#### Agent B

Sources: `layout_editor/editor_page.js`.
New tests: `test-mutation-layout-editor-keys-*.cjs`.
Imitate: as A.

- Edit what a key types at each level and layer; dead keys and their terminator; Caps Lock mode.
- Copy, paste, move and empty a key; undo and redo; keyboard navigation of the board and layer bar.
- Physical remap, shortcut and tap-hold editors; magic-key table.

#### Agent C

Sources: `layout_editor/editor_page.js`.
New tests: `test-mutation-layout-editor-tools-*.cjs`.
Imitate: as A.

- Palette and name search, magnifier.
- Live preview typing with dead keys; emulate and install buttons and their reasons.
- Stickers, Windows, modifiers, fill and start panels; publish.

#### Agent D

Sources: `layout_editor/board_keys.js`, `layout_editor/standalone.js`.
New tests: `test-mutation-layout-board-*.cjs`.
Imitate: test-layout-editor-levels.cjs.

- Signs and words of each navigation key, held keys, native mappings, when the Esc/F row is drawn.
- Standalone host: open through the file picker, save as download, lazy loading of the exporters and its failure.

#### Agent E

Sources: `keyboard_map/script.js`, `keyboard_map/marks.js`, `keyboard_map/words.js`, `keyboard_map/list.js`, `keyboard_map/routes.js`.
New tests: `test-mutation-keyboard-map-*.cjs`.
Imitate: test-keyboard-map-model.cjs (model), ui-pages/pages/keyboards-editor-page.test.cjs (page fixture).

- The snapshot of the host draws every key with its marks and warnings; the list holds the same entries.
- Search, filters, choosing a key or an entry; « Change » asks the host; remembered choices.
- Words of keys, layers and effects; links never cross a label.

#### Agent F

Sources: `home_row/script.js`, `layout_try/try_page.js`.
New tests: `test-mutation-home-row-*.cjs, test-mutation-layout-try-*.cjs`.
Imitate: ui-pages/pages/paths-editor-page.test.cjs (page fixture).

- Home row: each change sends one message; times in words; a time out of range; the try field says how each letter was understood.
- Try page: the layout named by ?layout= is chosen; typing follows its levels and dead keys; a refused layout says why.

### Suspected bugs

None established by the measure; it only runs the existing checks.

## State on 2026-12-27 (Paris time)

The web measure tool does not depend on the node lane repair: measured on 2026-12-27 from 01:47.

| File                           | Mutants |     Score |                                                              Alive at 03:25 |
| ------------------------------ | ------: | --------: | --------------------------------------------------------------------------: |
| `layout_editor/board_keys.js`  |     193 |     100 % |                                                                           0 |
| `layout_editor/standalone.js`  |      94 |     100 % |                                                                           0 |
| `layout_try/try_page.js`       |     268 |     100 % |                                                                           0 |
| `keyboard_map/routes.js`       |      96 |    99.0 % |                                                                           1 |
| `keyboard_map/marks.js`        |     208 |     100 % |                                                                           0 |
| `home_row/script.js`           |     340 |    99.1 % |                                                                           3 |
| `keyboard_map/script.js`       |     294 |    95.9 % |                                                                          12 |
| `keyboard_map/words.js`        |     199 |    97.0 % |                                                                           6 |
| `keyboard_map/list.js`         |     163 |     100 % |                                                                           0 |
| `layout_editor/editor_view.js` |      56 |     100 % |                                                                           0 |
| `layout_editor/editor_page.js` |    5638 | under way | stopped 09:20: 3114 judged (to line 3639), 64.3 %, 1112 alive (722 partial) |

A second round of tests was measured at 03:25; of what stays alive, these look equivalent (one since
fixed) and wait for a second reader: `home_row/script.js` 225 (`state.reason` to true: the reason is text or
absent), 283 (`holders` callback never used by this window), 302 (`''` and a missing key post the same message);
`keyboard_map/script.js` 106 (no shortcut to compare with), 203 and 204 (a data attribute that never exists);
`keyboard_map/words.js` 61, six mutants (no reachable call passes `translate` an object);
`keyboard_map/routes.js` 90 (`<` to `<=`: line 89 already returned when the two are equal).

Editor page survivors up to line 1264 each have a killing test (checked in memory) or look equivalent: 109,
138, 217 (four), 218 (two), 222, 223 (two), 266, 322, 337, 346, 352, 359, 401, 484, 495, 565, 597, 710, 724, 729,
743 (two), 759, 816, 835, 847, 858, 1114 (two), 1149. None of them has had its second reading.

The tests of lines 3800 to 4899 of `editor_page.js` (`test-mutation-layout-editor-L3800-*`, 88 alive when they
stopped) were brought in from `mutation/web-layout-editor-3800-tests` on 2026-12-27 at 11:50; 4900 to the end is
held by the `web-metrics` session.

Killed since the survivors file was written, so to skip there: lines 2233 to 2238, the keys of the tab bar
(`test-mutation-layout-editor-tab-arrows.cjs`, each replayed). `test-mutation-layout-editor-kind-fields.cjs` covers
the labels and button of lines 3517 to 3531 but its mutants were not replayed. Next: the other rows in state `survived`, then the partial ones.
`test-mutation-layout-editor-{layers,panels}.cjs` already cover many rows of lines 2399 to 2935, which the
file still lists: replay a row before writing a test for it.

`editor_view.js` exists because the fixes that keep typed text and choices over a redraw did not fit under the
length limit of `editor_page.js`: it is new code, not a split of existing behavior.

`editor_page.js` measures at about five mutants a minute on 4 cores (about 18 hours in full); verdicts are kept
in `.mutation-cache/web/`, so a rerun resumes, but a new container starts from nothing.
The survivors file beside this page holds the judged mutants only. A faster local copy of the measure tool (not
committed) tries the checks that killed the nearest lines first and judges new mutants before old survivors: about
nine a minute. « survived-partial » means the 45 s budget ran out, so some were killed by no check yet tried.

Tests live in `tools/test/web-layout-editor-mutation/` (about 600 `node:test` cases), behind the one check
`tools/test/test-web-layout-editor-mutation.cjs`; shared harnesses are `tools/test/lib/mutation-*` and
`tools/test/ui-pages/support/mutation-{home-row,layout-try,tree-dom}*.cjs`.

| Source                                         | Tests                                                      |
| ---------------------------------------------- | ---------------------------------------------------------- |
| `layout_editor/editor_page.js`                 | `layout-editor-{open-save,keys,tools,fix}-*`               |
| `layout_editor/board_keys.js`, `standalone.js` | `layout-board-*` (a private in-memory run left none alive) |
| `keyboard_map/*.js`                            | `keyboard-map-*`                                           |
| `home_row/script.js`, `layout_try/try_page.js` | `home-row-*`, `layout-try-*`                               |

`layout_editor/editor_view.js` is new (redraw state kept, split off to hold `editor_page.js` under its length
limit): **add it to the lot's files before measuring.**

Fixed, each with a `test-mutation-layout-editor-fix-*` test (shared page: website, Windows, macOS, Linux):
dead-key rules typed by a dead key crashed the board and « Remove » dropped all of them; paste before any copy
erased the key and « Paste » was off after copying an empty key; level names never used; Tab and F1 unnamed; a
refused « Add a layer » changed the layer shown; « Compare » showed « nothing » for an OS override; the source and
level of « Fill » and the text typed in the key editor were lost on a redraw.

Also fixed: « Add » in « Dead keys » with an existing id erased its name, and its terminator when the field was empty.

Seen, not fixed: text typed in other panels is lost on a redraw; « Compare » names a saved version's dead keys
from the current layout.

Stopped on 2026-12-27 at 09:20 (Paris time), the quota nearly spent. The measure verdicts were not kept beyond
the survivors file: a new run starts from nothing.

Left to do:

1. Measure file by file (the measure tool is on
   `origin/mutation/measure-web`; do not commit it), then kill the survivors:

```sh
git fetch origin mutation/measure-web && git restore --source=FETCH_HEAD -- tools/mutation/modules/web-lots.measure.cjs tools/mutation/modules/web-lots.trace.cjs tools/mutation/modules/web-layout-editor.web.json
node tools/mutation/modules/web-lots.measure.cjs web-layout-editor.web.json --file=<part of the path>
node tools/mutation/modules/web-lots.measure.cjs web-layout-editor.web.json --file=<the same> --report --tsv=.mutation-cache
```

Known gaps with no test: preserved `.keylayout` branches of the key inspector; error branches no real input
reaches (serialization failure in « Export all » and autosave).
