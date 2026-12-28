# Mutation lot: web-hotstring-editor

Hotstring editor and its templates. Branch `mutation/web-hotstring-editor`. Tests: JavaScript. Rules: [README.md](README.md).

## Result

Finished on 27 December (Paris time), branch `mutation/web-hotstring-editor-end`. Final measure of the whole lot
with the web tool (`web-lots.measure.cjs` of `57c6b77812`, the commit of the deleted branch `mutation/measure-web`,
used with dev's `node-*.cjs` as they are): 11,071 mutants judged, 10,739 killed (97.0 % raw). Of the 332 survivors
in [web-hotstring-editor.survivors.tsv](web-hotstring-editor.survivors.tsv), 316 match a reason of
[web-hotstring-editor.equivalents.tsv](web-hotstring-editor.equivalents.tsv) and 16 « survived-partial » (out of
the tool's 45 s on a loaded host) were each applied by hand and killed by an existing check: **100 %**.
That measure ran on `eb660a2be1`, before the merge of dev `9da8cb1cf1`. The commit that then kept `script.js`
within its length moved the description of « expand at once » to `entry_form.js`: its 13 mutants, and those of
the line that listens for the strings, were applied by hand and each is killed. **Tool fault, to look at:** a
run of the web tool after that merge of dev reports about 330 more survivors in `script.js` and `entry_form.js`
that, applied by hand, are killed (the IME guards, the chips, the moved description): its mutant no longer
reaches the checks there.

Every equivalent was read again by two fresh readers on 27 December. They refuted six: three now have a test,
one hid a bug (fixed below) and its new reason was read twice again, which found a second bug. Two are kept with a
condition: `script.js` `sel.removeAllRanges()` in the paste handlers of the trigger and the output fields holds
where `getRangeAt` returns the live range of the selection (Chromium, WebView2, recent WebKit); to try on the
oldest supported WebKit (macOS 11, WebKitGTK 2.32): paste « abc » into either field, then type, and the typed
text must follow the paste. One reader counted `hotstrings_config_window/script.js` line 82 (`0` to `1`, the first
number of the generated ids) as observable in the raw DOM; the ids stay unique and the accessible names are the
same, so it is kept.

Bugs fixed with their test, on top of the six of the lot: a magic key changed while a form is open is named in its
« expand at once » description; a form opened before the strings arrived (Windows seeds only the locale) is
translated once they come.

The web tool has no `--check-equivalents`, so this page and its two lists stay for the next measure:

```sh
npm ci
git fetch origin 57c6b778127c4912646b8017f01d76633cb14c17
git restore --overlay --source=57c6b77812 tools/mutation/modules/web-lots.measure.cjs tools/mutation/modules/web-lots.trace.cjs tools/mutation/modules/web-hotstring-editor.web.json  # never committed
export XDG_RUNTIME_DIR=$(mktemp -d)
node tools/mutation/modules/web-lots.measure.cjs web-hotstring-editor.web.json
node tools/mutation/modules/web-lots.measure.cjs web-hotstring-editor.web.json --report --tsv=.mutation-cache
```

Not a defect, a gap: closing a form with unsaved text does not ask first, so no test expects it.

## Work to do

Measured on 2026-12-26 at 17:59 (Paris time): 7,848 mutants of the 10,987 judged in the files a check loads, 2,569 killed (**33 %**), 5,248 survived, 31 that no check executes. Files judged almost in full: 19 of 25; in the others the score is that of a sample spread over the file. Files no check loads: 0. Survivors: [web-hotstring-editor.survivors.tsv](web-hotstring-editor.survivors.tsv) (state `uncovered`: no check executes that place; `survived-partial`: still alive after 45 s of checks, not judged further).

### Command of the writers

Once per checkout, as a normal user, with Node, `lua` 5.4 and, for the keyboard DLL, `makensis` on `PATH` (`--overlay` keeps the two scripts of this branch):

```sh
npm ci
git fetch origin mutation/layouts-windows && git restore --overlay --source=fd41cb60dc tools/mutation
export XDG_RUNTIME_DIR=$(mktemp -d)
```

Then, for the source file being worked on (any part of its path):

```sh
node tools/mutation/modules/web-lots.measure.cjs web-hotstring-editor.web.json --file=<part of the path>
node tools/mutation/modules/web-lots.measure.cjs web-hotstring-editor.web.json --file=<the same> --report --tsv=.mutation-cache
```

The first command traces the checks the lot's configuration lists (about two minutes, kept in `.mutation-cache/web/`), then judges every mutant. A new test must be named `tools/test/test-mutation-*.cjs` to be picked up; after **editing** any traced check, add `--retrace`; `--all-checks` searches the whole suite again (15 minutes). `--sample=50` gives a first estimate. The second command prints « file, mutants, judged, score, survived, not executed, checks » and writes the survivors to `.mutation-cache/web-hotstring-editor.survivors.tsv`. The lot is done when every file reads 100 % without `--sample`. A test must evaluate the real file (`vm` or `require`), never read its text to assert on it. One measurement per checkout at a time.

### State per file

| File                                    | Mutants | Judged | Score | Survived | Not executed | Checks |
| --------------------------------------- | ------: | -----: | ----: | -------: | -----------: | -----: |
| `hotstring_editor/script.js`            |    2975 |   2975 |   5 % |     2820 |            0 |     10 |
| `hotstring_template.js`                 |    2904 |    946 |  74 % |      244 |            0 |     12 |
| `hotstring_template_text.js`            |     704 |    289 |  89 % |       30 |            2 |     11 |
| `hotstring_template_numbers.js`         |     597 |    286 |  92 % |       20 |            3 |     11 |
| `hotstrings_config_window/script.js`    |     448 |    280 |  41 % |      165 |            0 |      7 |
| `hotstring_template_picker.js`          |     429 |    276 |  57 % |      111 |            9 |      7 |
| `hotstring_template_dates.js`           |     404 |    270 |  80 % |       47 |            8 |     11 |
| `hotstring_editor/editor_store.js`      |     282 |    282 |   1 % |      278 |            0 |      9 |
| `hotstring_editor/entry_form.js`        |     272 |    272 |  30 % |      190 |            0 |     10 |
| `hotstring_trigger_conflicts.js`        |     238 |    238 |  75 % |       57 |            3 |     12 |
| `hotstring_editor/results_form.js`      |     230 |    230 |  71 % |       66 |            0 |     10 |
| `hotstring_editor/places.js`            |     188 |    188 |   7 % |      174 |            0 |      8 |
| `hotstring_editor/trigger_insight.js`   |     176 |    176 |   7 % |      163 |            0 |      8 |
| `hotstring_editor/template_tools.js`    |     167 |    167 |   3 % |      162 |            0 |      9 |
| `hotstring_editor/library_export.js`    |     114 |    114 |  30 % |       80 |            0 |      9 |
| `hotstring_editor/library_history.js`   |     111 |    111 |  14 % |       96 |            0 |      9 |
| `hotstring_template_results.js`         |     109 |    109 |  90 % |        6 |            5 |     11 |
| `hotstring_template_transform.js`       |     106 |    106 |  73 % |       28 |            1 |     12 |
| `hotstring_editor/list_keys.js`         |     104 |    104 |   1 % |      103 |            0 |      8 |
| `hotstring_editor/test_zone.js`         |      97 |     97 |   0 % |       97 |            0 |      8 |
| `hotstring_editor/clipboard_prefill.js` |      80 |     80 |   1 % |       79 |            0 |      9 |
| `hotstring_editor/backup.js`            |      72 |     72 |   0 % |       72 |            0 |      9 |
| `hotstring_editor/selected_text.js`     |      72 |     72 |   3 % |       70 |            0 |      8 |
| `hotstring_editor/entry_row.js`         |      69 |     69 |  17 % |       57 |            0 |      9 |
| `hotstring_editor/space_marks.js`       |      39 |     39 |  15 % |       33 |            0 |      8 |

Paths are below `apps/ergoptia/src/_shared/ui/` unless they start with another folder.

### Tasks for up to six agents

Each agent owns its source files and its new test files (in `tools/test/` unless said otherwise), 500 lines a file at most. Order the work inside a task from what the user types or could lose.

#### Agent A

Sources: `hotstring_editor/script.js`.
New tests: `test-mutation-editor-page-*.cjs (the entry form and the sections)`.
Imitate: test-hotstring-editor-template-tokens.cjs, test-hotstring-editor-action-entry.cjs.

- What is typed in the trigger and the replacement is saved exactly: tokens like {Enter} become chips and back, unknown braces stay literal.
- Each option (word start, expand at once, case, final result) is saved and shown again on edit.
- Add, edit, delete, disable and move an entry or a section; a refused form keeps what was typed.
- Closing with unsaved text asks first; dialogs make the page behind inert and give the focus back.
- Search, compact view, the magic key shown as configured.

#### Agent B

Sources: `hotstring_editor/editor_store.js`, `hotstring_editor/library_history.js`, `hotstring_editor/backup.js`.
New tests: `test-mutation-editor-store-*.cjs`.
Imitate: test-hotstring-editor-collapsed-sections.cjs.

- A draft is kept and reopened; a broken or missing store file loses no hotstring and is not overwritten blindly.
- Earlier versions of one hotstring are listed, capped, renamed with it and put back.
- Undo and redo of every kind of change, their button names, Ctrl+Z, Ctrl+Y, Ctrl+Shift+Z, not inside a text field.
- Back up now: one request at a time, each refusal said in words, the success names the folder and copied files.

#### Agent C

Sources: `hotstring_editor/entry_form.js`, `hotstring_editor/library_export.js`, `hotstring_editor/results_form.js`, `hotstring_editor/entry_row.js`.
New tests: `test-mutation-editor-form-*.cjs`.
Imitate: test-hotstring-editor-results.cjs, test-hotstring-editor-strict-case.cjs.

- An empty or already taken trigger is refused or asks before replacing; entries stay sorted.
- Export of a section or the ticked entries: only the options an entry has, other results included, what is left out is said, the file reads back identically.
- Other results: add, remove, reorder, swap with the first, pick mode; an empty result is refused.
- A row shows its trigger and replacement escaped.

#### Agent D

Sources: `hotstring_editor/clipboard_prefill.js`, `hotstring_editor/selected_text.js`, `hotstring_editor/list_keys.js`, `hotstring_editor/places.js`, `hotstring_editor/test_zone.js`, `hotstring_editor/trigger_insight.js`, `hotstring_editor/template_tools.js`, `hotstring_editor/space_marks.js`, `hotstrings_config_window/script.js`.
New tests: `test-mutation-editor-tools-*.cjs`.
Imitate: test-hotstring-editor-trailing-enter.cjs.

- The clipboard fills only a new, untouched form; it can be emptied; a late answer is ignored.
- Selected text opens a new entry with it; too long or a busy form keeps what was typed.
- List keys: up, down, first, last, edit, delete (with confirmation and focus on the next), duplicate.
- Category chips, « #name » search, back and forward.
- Test zone: typing the trigger expands as the form says (flags, end characters).
- Trigger insight: taken, shadowed, suggestions, conflict filter. Non-breaking spaces are marked.
- Config window: each control sends its message and nothing else.

#### Agent E

Sources: `hotstring_template.js`.
New tests: `test-mutation-template-engine-*.cjs`.
Imitate: test-hotstring-template-vectors.cjs (add cases that call the module; the shared corpus is replayed by Lua and AHK too, so a case added there must hold on the three).

- Parse and render of every variable and filter; each refusal reason with its details.
- Calculator: precedence, powers, division by zero, rounding.
- Regex subset: classes, quantifiers, groups, anchors, refusals of the unsupported.
- Dates, durations, key chords, choices and URL arguments.

#### Agent F

Sources: `hotstring_template_text.js`, `hotstring_template_numbers.js`, `hotstring_template_dates.js`, `hotstring_template_picker.js`, `hotstring_template_results.js`, `hotstring_template_transform.js`, `hotstring_trigger_conflicts.js`.
New tests: `test-mutation-template-parts-*.cjs`.
Imitate: test-hotstring-template-picker.cjs, test-hotstring-template-locales.cjs.

- Case, line, encoding and typography filters on empty, accented and multi-line text.
- Numbers read and written per language, in words and in euros; ambiguous ones refused.
- Date offsets: month end, leap year, weeks; every format token.
- Picker: search, insertion text, sample preview, did-you-mean, refusal in words.
- Several results: draw, preview, refusals. Conflicts: which of two triggers appears first or wins.

### Suspected bugs

None established by the measure; it only runs the existing checks.
