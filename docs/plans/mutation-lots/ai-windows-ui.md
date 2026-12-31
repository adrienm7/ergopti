# Mutation lot ai-windows-ui: handover

Branch `mutation/ai-windows-ui-fin`. Scope: `apps/ergoptia/src/windows/ai/ui`.
Lane `windows`, configuration
`tools/mutation/modules/ai-windows-ui.mutation.json`. The lot's tests are in
`packages/services/ai/tests/windows/unit/ui_mutation/`.

## Command

One file at a time, never beside another measure:

```bash
node tools/mutation/run.cjs tools/mutation/modules/ai-windows-ui.mutation.json \
    --workers=4 --rejudge-unnamed --report=report.json \
    --file=apps/ergoptia/src/windows/ai/ui/menu/agent.ahk
```

The final proof adds `--check-equivalents`, which runs the listed equivalents too.

## State

- Finished. Every file was judged with the repaired tool over the list that
  holds every AutoHotkey statement: each mutant is killed, timed out, invalid
  or listed as equivalent.
- 755 equivalents are listed, each naming one mutant, and
  `broad-equivalents.cjs` lists nothing. A second reader told to refute them
  read each one.
- `--prove-kept` ran each recorded kill again alone: 16,861 replayed, 13 did not
  hold. Twelve were killed again by other runs, the last one after its unstable
  test was repaired (`7549775d75`).
- `--check-equivalents` ran the listed equivalents of all twenty files: every one
  still listed survived. Eleven others were killed by a test and left the list.
- The entries of `menu/_index.ahk` say the shared defaults replace the
  placeholder before anything reads it. That is true of the driver. One test,
  `test_prompt_startup_owner.ahk`, copies the raw initializer into a child: it
  killed three placeholders, now off the list, and accepts the other values.
- Every result comes from Wine. See « To try on a real machine ».

## Decisions taken

- No shipped guard or function was removed because no test reaches it.
- Shipped changes, each in its own commit with its test: an empty application
  name is refused in profile overrides (`589001c10` on `dev`); a model browser
  message without an action is refused (`63cd5547`); the shared minimum request
  interval is loaded on Windows (`339e7170`).
- Two ids or models that differ only in case are two things: five comparisons of
  `api_entries.ahk` and `models.ahk` ignored the case and could edit or show the
  wrong entry. Fixed with its tests, seen red first (`33c7c12ae6`).
- The rows of an AI that is off give their reason (`f5e081b600`). The menu grayed
  them before the renderer's rule for a category that is off, which gives no
  reason to a row already gray; it now leaves that rule to act.

## Traps

- `ai/engine` is mounted from `packages/services/ai/src/windows/engine`: edit
  the package file, or run `tools/dev/coordinator/backport-mount-edits.cjs`.
- A running measurement restores any production file changed under it: stop it
  before editing or merging.
- `unit/ai/api/test_backend_lifecycle_dispatch.ahk` waits for its child with no
  deadline: some mutants of `menu/actions.ahk` hang there.
- A Windows AHK run can leave `.ergopti_native_retirement_child_*.ahk` in
  `apps/ergoptia/src/windows/tests`; `check-scans` then fails. Delete them.
- The pre-push `ahk-suite` gate passes after 900 s with files left out: run the
  listed files with `run-ahk-wine-suite.cjs --files=<list> --budget=5400`.
- The site generators count tracked files: `git add` new tests before
  `npm run gen`, then commit the generated JSON.
- An equivalent is matched by file, source line, operand and replacement: it
  can also excuse a killable look-alike on the same line (use `occurrence`).
- `menu/_index.ahk` is not loaded by the suite; its tests run it in a child.
- The `.mutation-cache` of this session is not pushed.
- `HasMethod` raises on a native COM object: an equivalent that moves such a
  question must say who can pass one.
- A stub of `FSStrictExists` also answers `ConfigFullStateCanPersist`, which asks
  first: a test meant for a later step can pass without reaching it.
- A child script the tests start needs a folder no other run can have: one named
  by process id alone is found again after a stopped run, and the test fails
  without any mutant.

## Scores

The last run over the whole configuration, on 31 December: no mutant is open.

| File (below `ai/ui/`)                | Mutants | Killed | Timeout | Invalid | Listed equivalent |
| ------------------------------------ | ------: | -----: | ------: | ------: | ----------------: |
| `menu/_index.ahk`                    |     101 |     80 |       0 |       0 |                21 |
| `menu/actions.ahk`                   |     684 |    648 |       6 |       1 |                29 |
| `menu/agent.ahk`                     |     244 |    242 |       0 |       0 |                 2 |
| `menu/api_entries.ahk`               |    3805 |   3605 |      11 |       0 |               189 |
| `menu/aux_ownership.ahk`             |     309 |    286 |       0 |       0 |                23 |
| `menu/backend_lifecycle.ahk`         |     479 |    455 |       0 |       0 |                24 |
| `menu/build_coordinator.ahk`         |     171 |    147 |       0 |       0 |                24 |
| `menu/enable_admission.ahk`          |     372 |    359 |       0 |       0 |                13 |
| `menu/hotkey_identity.ahk`           |     459 |    442 |       0 |       0 |                17 |
| `menu/init.ahk`                      |     425 |    408 |       0 |       0 |                17 |
| `menu/menu_main.ahk`                 |     647 |    623 |       3 |       1 |                20 |
| `menu/models/models.ahk`             |     261 |    255 |       0 |       0 |                 6 |
| `menu/panels/local_server_panel.ahk` |    1710 |   1640 |       0 |       0 |                70 |
| `menu/persist.ahk`                   |     581 |    567 |       0 |       0 |                14 |
| `menu/profiles.ahk`                  |    1989 |   1892 |      20 |       0 |                77 |
| `menu/settings.ahk`                  |    1407 |   1351 |      20 |       0 |                36 |
| `menu/tab_accept.ahk`                |     843 |    792 |       3 |       0 |                48 |
| `menu/transactions.ahk`              |     841 |    823 |       0 |       0 |                18 |
| `model_browser/init.ahk`             |    1461 |   1399 |       0 |       1 |                61 |
| `prompt_editor/init.ahk`             |     893 |    843 |       4 |       0 |                46 |
| **Total**                            |   17682 |  16857 |      67 |       3 |               755 |

## Lines no test runs

`coverage_windows_missed.tsv` (branch `coordination`, 30 December) lists 39 lines
of the AI folders. Line numbers are those of that list.

Run by new tests (8): `engine/api/remote.ahk` 1270, 1826, 1844
(`api/remote/test_remote_default_transport.ahk`); `managed_bootstrap.ahk` 1033,
1687 (`servers/managed/test_managed_window_owner.ahk`); `engine/bridge.ahk` 1213
(`prediction/bridge/test_bridge_fallback_rollback.ahk`); `parser.ahk` 953, 1108
(`prediction/parser/test_parser_bare_answers.ahk`).

Already run on this branch (3): `profiles.ahk` 352, `menu/init.ahk` 199, and
`_index.ahk` 227, which runs in a child process the measure may not see.

Not run, and why (28):

| Lines                                  | Why no test runs them                                                                                                                        |
| -------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| `api_entries.ahk` 508, 659, 2563       | The entry was just counted or selected by the same getter, so the loop above always finds it.                                                |
| `api_entries.ahk` 1369                 | An entry with a field that is no text was refused two lines above.                                                                           |
| `api_entries.ahk` 2175                 | The same question was answered just before, with no call to a port between.                                                                  |
| `api_entries.ahk` 2219, 2222           | `_ConfigProjectionCanonical` already refuses a document whose `llm` or `llm.models` is no table.                                             |
| `local_server_panel.ahk` 278           | `_PreparationCurrent`, asked just above, already requires that no write runs.                                                                |
| `local_server_panel.ahk` 1024          | `_DropRepair` answers true or throws.                                                                                                        |
| `profiles.ahk` 499                     | Every whole number found in the document has its row, inside an inline table too (tried).                                                    |
| `persist.ahk` 201                      | A modifier text the normalizer accepted always splits into a list.                                                                           |
| `nav_event_owner.ahk` 2687, 2688       | Nothing outside the owner is called between the previous same check and this one, in an uninterruptible thread.                              |
| `nav_event_owner.ahk` 3418             | The body of the key-press port: it answers only while the native hook owner runs. To try on a real machine.                                  |
| `nav_event_owner.ahk` 4019             | Both callers ask `IsObject` first.                                                                                                           |
| `nav_event_owner.ahk` 4304, 4352, 4533 | The branch for a native library that is not the issued one. The step before loads or requires that library, or refuses.                      |
| `parser.ahk` 805, 814, 1102, 1103      | The answer has already lost its leading blanks, and an answer without any word was refused. 372,724 random answers reached none of the four. |
| `parser.ahk` 1245                      | `LLM_Parser_SplitBlocks` was given the same limit and never returns more blocks.                                                             |
| `remote.ahk` 1462                      | The request was read from the table one line above, in the same thread.                                                                      |
| `remote_backboard_exchange.ahk` 183    | The same ownership was required a few lines above, with no call out between.                                                                 |
| `prediction/engine.ahk` 307            | An object, a text, a whole and a decimal number are every type AutoHotkey has.                                                               |
| `local_server_auth.ahk` 118            | The pattern only lets digits through, and `Integer` never throws on digits.                                                                  |
| `off_variant.ahk` 143                  | Only a compiled driver runs it; the tests run the script.                                                                                    |

## To try on a real machine

Nothing here was tried: this lot only ran under Wine.

- Run the tests of `ui_mutation/` on Windows. Some listed equivalents rest on
  answers of AutoHotkey probed under Wine: `Critical("")` counts as « On »,
  `HasMethod(1, "Call")` is 0, `SubStr("", 1, -1)` is empty.
- With two API entries whose ids differ only in case, edit, test and delete each
  one from the menu: only the chosen one may change (`33c7c12ae6`).
- Open the model browser and the prompt editor, close each while it loads, then
  open it again: one window, and no answer from the closed one.
- Accept a suggestion with its key while the native keyboard hook runs: the
  key-press port of `nav_event_owner.ahk` (line 3418) only answers there.
- Turn the AI off, then open its menu: the text of each gray settings row ends
  with the name of the category that is off (`f5e081b600`).

## Product work left

- `menu/settings.ahk`: the local `n` in `_LLM_Menu_DisplayRows` is never read.
- `LLM_Menu_GetProfileLabel` throws on a user profile that is not a Map;
  `_LLM_Menu_ProfileSourceIdentity` throws instead of returning false without
  `present`; `_LLM_Menu_TestActiveApiEntry` shows nothing when `LLM_AuxBegin`
  throws. Seen while writing tests, not fixed.
- Linux has no minimum request interval setting read from the shared defaults;
  not checked whether it should.
- `ai/ui/menu` still holds branches the reports of the writers called dead
  (`local_server_panel.ahk` rechecks); none was removed.
