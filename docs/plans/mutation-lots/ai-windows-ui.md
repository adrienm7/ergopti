# Mutation lot ai-windows-ui: handover

Branch `mutation/ai-windows-ui`. Scope: `apps/ergoptia/src/windows/ai/ui`. Lane
`windows`, configuration `tools/mutation/modules/ai-windows-ui.mutation.json`.
The lot's tests are in `packages/services/ai/tests/windows/unit/ui_mutation/`.

## Command

```bash
node tools/mutation/run.cjs tools/mutation/modules/ai-windows-ui.mutation.json \
    --workers=3 --mutant-budget=10 --report=report.json
```

Add `--file=<path or glob>` for one file. The module's final run is without
`--mutant-budget` and with `--check-equivalents`; it has never been done.

## State

- 20 files measured at least once; none is left unmeasured.
- No score below is current: every survivor listed was then either killed by a
  new test (applied by hand) or recorded equivalent, and the files were not
  re-run through the tool. `build_coordinator.ahk` alone was re-run at 100 %.
- Survivors at the last runs: 805; killed since: 301; recorded
  equivalent since: 503; open: 1; not judged: 234 (all in
  `menu/api_entries.ahk`).
- All files but `menu/api_entries.ahk` were measured by the first tool only.
  Their verdicts, and the equivalents written from them, must be judged again
  with the repaired tool.
- A module-wide run with the repaired tool was interrupted by the last `dev`
  merge (about 2865 of 6946 uncached mutants settled, no report).

## Decisions taken

- No shipped guard or function was removed because no test reaches it.
- Shipped changes, each in its own commit with its test: an empty application
  name is refused in profile overrides (`589001c10` on `dev`); a model browser
  message without an action is refused (`63cd5547`); the shared minimum request
  interval is loaded on Windows (`339e7170`).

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

## Scores

| File (below `ai/ui/`)                | Score at its last run | Survivors then | Killed since by a new test | Recorded equivalent since | Open | Not judged | Tool at that run                                        |
| ------------------------------------ | --------------------- | -------------- | -------------------------- | ------------------------- | ---- | ---------- | ------------------------------------------------------- |
| `menu/_index.ahk`                    | 25.74 % of 101        | 75             | 51                         | 24                        | 0    | 0          | old, before the lot's \_index tests                     |
| `menu/actions.ahk`                   | 92.50 % of 680        | 51             | 22                         | 29                        | 0    | 0          | old, one hanging test excluded                          |
| `menu/agent.ahk`                     | 97.94 % of 243        | 5              | 3                          | 2                         | 0    | 0          | old                                                     |
| `menu/api_entries.ahk`               | 97.59 % of 3564       | 86             | 19                         | 67                        | 0    | 234        | repaired (7d6e0e2101 to f5e61313e7), --mutant-budget=10 |
| `menu/aux_ownership.ahk`             | 94.17 % of 309        | 18             | 0                          | 18                        | 0    | 0          | old                                                     |
| `menu/backend_lifecycle.ahk`         | 94.19 % of 465        | 27             | 2                          | 24                        | 1    | 0          | old                                                     |
| `menu/build_coordinator.ahk`         | 100.00 % of 171       | 0              | 0                          | 0                         | 0    | 0          | old                                                     |
| `menu/enable_admission.ahk`          | 96.50 % of 371        | 13             | 0                          | 13                        | 0    | 0          | old                                                     |
| `menu/hotkey_identity.ahk`           | 94.10 % of 458        | 27             | 10                         | 17                        | 0    | 0          | old                                                     |
| `menu/init.ahk`                      | 95.74 % of 423        | 18             | 2                          | 16                        | 0    | 0          | old                                                     |
| `menu/menu_main.ahk`                 | 94.71 % of 643        | 34             | 16                         | 18                        | 0    | 0          | old                                                     |
| `menu/models/models.ahk`             | 91.89 % of 259        | 21             | 15                         | 6                         | 0    | 0          | old                                                     |
| `menu/panels/local_server_panel.ahk` | 95.13 % of 1705       | 83             | 31                         | 52                        | 0    | 0          | old                                                     |
| `menu/persist.ahk`                   | 97.90 % of 572        | 12             | 7                          | 5                         | 0    | 0          | old                                                     |
| `menu/profiles.ahk`                  | 94.90 % of 1981       | 101            | 38                         | 63                        | 0    | 0          | old                                                     |
| `menu/settings.ahk`                  | 95.13 % of 1397       | 68             | 33                         | 35                        | 0    | 0          | old                                                     |
| `menu/tab_accept.ahk`                | 96.28 % of 834        | 31             | 0                          | 31                        | 0    | 0          | old                                                     |
| `menu/transactions.ahk`              | 99.17 % of 841        | 7              | 1                          | 6                         | 0    | 0          | old                                                     |
| `model_browser/init.ahk`             | 94.99 % of 1438       | 72             | 25                         | 47                        | 0    | 0          | old                                                     |
| `prompt_editor/init.ahk`             | 93.68 % of 886        | 56             | 26                         | 30                        | 0    | 0          | old                                                     |

## Open survivor

- `menu/backend_lifecycle.ahk` line 14,
  `_LLM_BackendLifecycleReadyContinuation := 0` → `1`: observable only in a
  fresh process that resumes after tags before any lifecycle intent (child
  interpreter needed).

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
