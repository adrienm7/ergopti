# Mutation lot: web-dialogs

Small dialogs: action picker, news, health check, sequences, first run, updates.
Branch `mutation/web-dialogs-tests`. Tests: JavaScript. Rules: [README.md](README.md).

## State (2026-12-27, Paris time)

Every file measured again from scratch, every mutant judged, none left
unexecuted: 8,564 mutants, 215 survivors (**97.5 %**). The tests are
`tools/test/test-mutation-*.cjs`, run by `npm run test:web-dialogs-pages`.

| File                                         | Mutants |  Score | Left |
| -------------------------------------------- | ------: | -----: | ---: |
| `action_picker/script.js`                    |    1782 | 94.9 % |   91 |
| `changelog/script.js`                        |    1489 | 97.6 % |   36 |
| `onboarding/script.js`                       |    1163 | 98.6 % |   16 |
| `onboarding/import_step_view.js`             |      54 |  100 % |    0 |
| `onboarding/practice_step_view.js`           |      33 |  100 % |    0 |
| `healthcheck/script.js`                      |     576 | 97.9 % |   12 |
| `shortcut_sequences_editor/script.js`        |     542 | 99.4 % |    3 |
| `shortcut_sequences_editor/words.js`         |     172 |  100 % |    0 |
| `shortcut_sequences_editor/step_controls.js` |      64 | 98.4 % |    1 |
| `keep_awake_library/script.js`               |     453 | 99.3 % |    3 |
| `shortcut_sequences.js`                      |     444 | 98.9 % |    5 |
| `shortcut_sequences_engine.js`               |     320 | 96.9 % |   10 |
| `shortcut_sequences_recorder.js`             |     275 | 96.4 % |   10 |
| `update_check/script.js`                     |     372 | 97.6 % |    9 |
| `emulation_picker/script.js`                 |     326 | 96.9 % |   10 |
| `field_report/script.js`                     |     316 | 97.8 % |    7 |
| `numeric_prompt/script.js`                   |      93 | 97.8 % |    2 |
| `token_prompt/script.js`                     |      55 |  100 % |    0 |
| `release_notes/script.js`                    |      24 |  100 % |    0 |
| `release_notes/pane.js`                      |      11 |  100 % |    0 |

Paths are below `apps/ergoptia/src/_shared/ui/`.

## Bugs fixed

Each with a test seen red first, in pages Windows, macOS and Linux share.

- The sequence editor's open « Options » panel moved to another shortcut after a
  removal or a reorder.
- A configuration folder picked after the wizard left its step was kept with the
  previous folder's values.
- A sequence limited to one application waited, then timed out, when a longer one
  with the same beginning existed only for another. The Lua and AutoHotkey
  engines belong to the shortcuts lots.

## What is left

The [survivors](web-dialogs.survivors.tsv) were judged unobservable by reading
the code; the web measure has no list of equivalents, so none is recorded.

- Values that are overwritten before anything reads them: the initial state of
  the pages, load tokens, fields of a request record only a failure reads.
- Defaults that give the same result (`'info'` status class, `-1` compared only
  with `< 0`, an empty phase drawn like `'off'`), and guards another check makes.
- `action_picker/script.js`: the language editor can never open, because
  `canEdit` refuses `llm_language`. That code and the header comment naming it
  are candidates for removal.

## Measure again

The measuring scripts are on `origin/mutation/measure-web`; do not commit them.

```sh
for f in web-lots.measure.cjs web-lots.trace.cjs web-dialogs.web.json; do
  git show origin/mutation/measure-web:tools/mutation/modules/$f > tools/mutation/modules/$f
done
node tools/mutation/modules/web-lots.measure.cjs web-dialogs.web.json
node tools/mutation/modules/web-lots.measure.cjs web-dialogs.web.json --report --tsv=.mutation-cache
```
