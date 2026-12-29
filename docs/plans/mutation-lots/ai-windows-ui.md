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

- Every file was judged again with the repaired tool. 17 of 20 have their
  full measure: each mutant there is killed or listed as equivalent.
- The other files have a first look only; their full measure is under way.
- 731 equivalents are listed, each naming one mutant, and
  `broad-equivalents.cjs` lists nothing. A second reader told to refute them
  read each one; four fell and became tests.
- `--check-equivalents` has not been run yet: that no test kills a listed
  equivalent is not proved by the tool so far.
- `ai-windows-ui.survivors.tsv` dates from the earlier measures and is stale.

## Decisions taken

- No shipped guard or function was removed because no test reaches it.
- Shipped changes, each in its own commit with its test: an empty application
  name is refused in profile overrides (`589001c10` on `dev`); a model browser
  message without an action is refused (`63cd5547`); the shared minimum request
  interval is loaded on Windows (`339e7170`).
- Two ids or models that differ only in case are two things: five comparisons of
  `api_entries.ahk` and `models.ahk` ignored the case and could edit or show the
  wrong entry. Fixed with its tests, seen red first (`33c7c12ae6`).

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

## Scores

« Full »: every test that reaches the mutant ran, without a time limit. « First
look »: `--quick --mutant-budget=10`, where « open » only means not judged yet.

| File (below `ai/ui/`)                | Mutants | Killed | Timeout | Invalid | Listed equivalent | Open | Measure    |
| ------------------------------------ | ------: | -----: | ------: | ------: | ----------------: | ---: | ---------- |
| `menu/_index.ahk`                    |     101 |     75 |       0 |       0 |                 0 |   26 | first look |
| `menu/actions.ahk`                   |     681 |    635 |       6 |       1 |                26 |   13 | first look |
| `menu/agent.ahk`                     |     243 |    241 |       0 |       0 |                 2 |    0 | full       |
| `menu/api_entries.ahk`               |    3798 |   3472 |       7 |       1 |                67 |  251 | first look |
| `menu/aux_ownership.ahk`             |     309 |    286 |       0 |       0 |                23 |    0 | full       |
| `menu/backend_lifecycle.ahk`         |     465 |    441 |       0 |       0 |                24 |    0 | full       |
| `menu/build_coordinator.ahk`         |     171 |    147 |       0 |       0 |                24 |    0 | full       |
| `menu/enable_admission.ahk`          |     371 |    358 |       0 |       0 |                13 |    0 | full       |
| `menu/hotkey_identity.ahk`           |     458 |    441 |       0 |       0 |                17 |    0 | full       |
| `menu/init.ahk`                      |     423 |    406 |       0 |       0 |                17 |    0 | full       |
| `menu/menu_main.ahk`                 |     649 |    625 |       3 |       1 |                20 |    0 | full       |
| `menu/models/models.ahk`             |     260 |    254 |       0 |       0 |                 6 |    0 | full       |
| `menu/panels/local_server_panel.ahk` |    1705 |   1635 |       0 |       0 |                70 |    0 | full       |
| `menu/persist.ahk`                   |     576 |    565 |       0 |       0 |                11 |    0 | full       |
| `menu/profiles.ahk`                  |    1981 |   1883 |      20 |       0 |                78 |    0 | full       |
| `menu/settings.ahk`                  |    1397 |   1341 |      20 |       0 |                36 |    0 | full       |
| `menu/tab_accept.ahk`                |     834 |    780 |       3 |       0 |                51 |    0 | full       |
| `menu/transactions.ahk`              |     841 |    823 |       0 |       0 |                18 |    0 | full       |
| `model_browser/init.ahk`             |    1440 |   1377 |       0 |       1 |                62 |    0 | full       |
| `prompt_editor/init.ahk`             |     886 |    836 |       4 |       0 |                46 |    0 | full       |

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
