# Mutation lot: web-dialogs

Small dialogs: action picker, news, health check, sequences, first run, updates. Branch `mutation/web-dialogs`. Tests: JavaScript. Rules: [README.md](README.md).

## Progress (2026-12-27, Paris time)

Branch `mutation/web-dialogs-tests`. Tests written for every file of the lot, in
`tools/test/test-mutation-*.cjs`, run by `npm run test:web-dialogs-pages`.

Scores as measured while each file was written. The survivors left were judged
unobservable by reading the code; none is recorded as an equivalent.

| File                                         |  Score | Left |
| -------------------------------------------- | -----: | ---: |
| `action_picker/script.js`                    | 94.9 % |   91 |
| `changelog/script.js`                        | 97.6 % |   36 |
| `onboarding/script.js`                       | 98.6 % |   16 |
| `onboarding/import_step_view.js`             |  100 % |    0 |
| `onboarding/practice_step_view.js`           |  100 % |    0 |
| `release_notes/script.js`                    |  100 % |    0 |
| `release_notes/pane.js`                      |  100 % |    0 |
| `healthcheck/script.js`                      | 97.9 % |   12 |
| `update_check/script.js`                     | 97.6 % |    9 |
| `field_report/script.js`                     | 97.8 % |    7 |
| `keep_awake_library/script.js`               | 99.3 % |    3 |
| `emulation_picker/script.js`                 | 96.9 % |   10 |
| `numeric_prompt/script.js`                   | 97.8 % |    2 |
| `token_prompt/script.js`                     |  100 % |    0 |
| `shortcut_sequences_editor/script.js`        | 99.4 % |    3 |
| `shortcut_sequences_editor/words.js`         |  100 % |    0 |
| `shortcut_sequences_editor/step_controls.js` | 98.4 % |    1 |
| `shortcut_sequences.js`                      | 98.9 % |    5 |
| `shortcut_sequences_engine.js`               | 96.9 % |   10 |
| `shortcut_sequences_recorder.js`             | 96.4 % |   10 |

Bugs fixed: the sequence editor's open « Options » panel moved to another
shortcut after a removal; a configuration folder picked after the wizard left its
step was kept with the previous folder's values.

Also fixed: a sequence limited to one application waited when a longer one with
the same beginning existed only for another.

Left: measure every file again in one pass after the onboarding and engine
fixes.

To resume, take the measuring scripts without committing them:

```sh
for f in web-lots.measure.cjs web-lots.trace.cjs web-dialogs.web.json; do
  git show origin/mutation/measure-web:tools/mutation/modules/$f > tools/mutation/modules/$f
done
node tools/mutation/modules/web-lots.measure.cjs web-dialogs.web.json
node tools/mutation/modules/web-lots.measure.cjs web-dialogs.web.json --report --tsv=.mutation-cache
```

## Work to do

Measured on 2026-12-26 at 17:59 (Paris time): 5,755 mutants of the 8,567 judged in the files a check loads, 3,369 killed (**59 %**), 2,098 survived, 288 that no check executes. Files judged almost in full: 14 of 20; in the others the score is that of a sample spread over the file. Files no check loads: 0. Survivors: [web-dialogs.survivors.tsv](web-dialogs.survivors.tsv) (state `uncovered`: no check executes that place; `survived-partial`: still alive after 45 s of checks, not judged further).

### Command of the writers

Once per checkout, as a normal user, with Node, `lua` 5.4 and, for the keyboard DLL, `makensis` on `PATH` (`--overlay` keeps the two scripts of this branch):

```sh
npm ci
git fetch origin mutation/layouts-windows && git restore --overlay --source=fd41cb60dc tools/mutation
export XDG_RUNTIME_DIR=$(mktemp -d)
```

Then, for the source file being worked on (any part of its path):

```sh
node tools/mutation/modules/web-lots.measure.cjs web-dialogs.web.json --file=<part of the path>
node tools/mutation/modules/web-lots.measure.cjs web-dialogs.web.json --file=<the same> --report --tsv=.mutation-cache
```

The first command traces the checks the lot's configuration lists (about two minutes, kept in `.mutation-cache/web/`), then judges every mutant. A new test must be named `tools/test/test-mutation-*.cjs` to be picked up; after **editing** any traced check, add `--retrace`; `--all-checks` searches the whole suite again (15 minutes). `--sample=50` gives a first estimate. The second command prints « file, mutants, judged, score, survived, not executed, checks » and writes the survivors to `.mutation-cache/web-dialogs.survivors.tsv`. The lot is done when every file reads 100 % without `--sample`. A test must evaluate the real file (`vm` or `require`), never read its text to assert on it. One measurement per checkout at a time.

### State per file

| File                                         | Mutants | Judged | Score | Survived | Not executed | Checks |
| -------------------------------------------- | ------: | -----: | ----: | -------: | -----------: | -----: |
| `action_picker/script.js`                    |    1782 |   1782 |  59 % |      730 |            0 |      6 |
| `changelog/script.js`                        |    1489 |     60 | 100 % |        0 |            0 |     22 |
| `onboarding/script.js`                       |    1157 |   1157 |  98 % |       19 |            0 |     16 |
| `healthcheck/script.js`                      |     576 |     60 |  92 % |        5 |            0 |      6 |
| `shortcut_sequences_editor/script.js`        |     544 |    544 |   2 % |      531 |            0 |      2 |
| `keep_awake_library/script.js`               |     453 |    453 |   3 % |      439 |            0 |      4 |
| `shortcut_sequences.js`                      |     444 |    444 |  80 % |       79 |           11 |      3 |
| `update_check/script.js`                     |     372 |     60 |  80 % |       12 |            0 |      4 |
| `shortcut_sequences_engine.js`               |     327 |    327 |  78 % |       41 |           32 |      1 |
| `emulation_picker/script.js`                 |     326 |     60 |  60 % |       24 |            0 |      3 |
| `field_report/script.js`                     |     316 |     60 |   0 % |       60 |            0 |      1 |
| `shortcut_sequences_recorder.js`             |     275 |    275 |  71 % |       68 |           12 |      2 |
| `shortcut_sequences_editor/words.js`         |     172 |    172 |   0 % |        3 |          169 |      1 |
| `numeric_prompt/script.js`                   |      93 |     60 |   0 % |       60 |            0 |      1 |
| `shortcut_sequences_editor/step_controls.js` |      64 |     64 |   0 % |        0 |           64 |      1 |
| `token_prompt/script.js`                     |      55 |     55 |  65 % |       19 |            0 |      3 |
| `onboarding/import_step_view.js`             |      54 |     54 | 100 % |        0 |            0 |     15 |
| `onboarding/practice_step_view.js`           |      33 |     33 | 100 % |        0 |            0 |     15 |
| `release_notes/script.js`                    |      24 |     24 |  75 % |        6 |            0 |      2 |
| `release_notes/pane.js`                      |      11 |     11 |  82 % |        2 |            0 |      4 |

Paths are below `apps/ergoptia/src/_shared/ui/` unless they start with another folder.

### Tasks for up to six agents

Each agent owns its source files and its new test files (in `tools/test/` unless said otherwise), 500 lines a file at most. Order the work inside a task from what the user types or could lose.

#### Agent A

Sources: `action_picker/script.js`.
New tests: `test-mutation-action-picker-*.cjs`.
Imitate: ui-pages/fixes/escape-input-composition.test.cjs.

- The catalogue is drawn with its headings; folding, table of contents, search by name and other names.
- Arrows and Enter pick; confirm sends the id once, cancel sends cancel; an unconfirmable action cannot be picked.
- Each parameter (text, key, shortcut, AI prompt) is parsed, captured, edited from the current one; a bad value is refused.

#### Agent B

Sources: `changelog/script.js`, `release_notes/pane.js`, `release_notes/script.js`.
New tests: `test-mutation-changelog-*.cjs`.
Imitate: test-changelog-security.cjs, test-release-body-sections.cjs.

- Releases injected by the host or fetched are listed with date and channel; a failed load offers retry.
- Subscribing to a channel asks first; install and backup messages to each host.
- Release notes show only the changelog section; no HTML or unsafe link from the body.

#### Agent C

Sources: `onboarding/*`.
New tests: `test-mutation-onboarding-*.cjs`.
Imitate: mutation/onboarding-wizard-page.test.js, mutation/onboarding-wizard-operations.test.js.

- Page order, back and forward, the step bar.
- Each choice gives the operations written at the end; current user values are kept and locked ones are not changed.
- Magic key validation; import and practice steps.

#### Agent D

Sources: `shortcut_sequences.js`, `shortcut_sequences_engine.js`, `shortcut_sequences_recorder.js`, `shortcut_sequences_editor/*`.
New tests: `test-mutation-shortcut-sequences-*.cjs`.
Imitate: test-shortcut-sequences-corpus.cjs, test-shortcut-sequences-recorder.cjs.

- Trigger grammar and every refusal; clashes between scopes; reserved shortcuts.
- Double tap and sequence timing at the exact limit.
- Recording from keydown/keyup: left and right modifiers, leader token.
- Editor: each change sends one message; composer, groups, settings, words of a problem.

#### Agent E

Sources: `healthcheck/script.js`, `update_check/script.js`, `field_report/script.js`.
New tests: `test-mutation-diagnostics-pages-*.cjs`.
Imitate: test-update-check-dialog.cjs, test-webview-host-strings-survive-failed-fetch.cjs.

- Diagnostics: the preview equals what is copied, saved or reported; collect again, cancel, failures.
- Update check: up to date, new release, no release, failure; other channels.
- Field report: step states, counts, buttons; a late or repeated message.

#### Agent F

Sources: `keep_awake_library/script.js`, `emulation_picker/script.js`, `numeric_prompt/script.js`, `token_prompt/script.js`.
New tests: `test-mutation-small-dialogs-*.cjs`.
Imitate: ui-pages/pages/paths-editor-page.test.cjs.

- Anti-sleep presets: edit, create, duplicate, delete, make active, export, import; an invalid document is refused and nothing is lost.
- Layout picker: search, keyboard, apply once with its session token.
- Numeric and token prompts: invalid values refused with their message; OK and cancel answer once.

### Suspected bugs

None established by the measure; it only runs the existing checks.
