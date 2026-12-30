# Mutation lot updater-windows-b: finished

Branch `mutation/updater-windows-b-fin`, started from `3f092d1691` of
`mutation/updater-windows-fin` with the tool of `4de056270d`. Seven files of the
updater of Windows, taken from the lot [updater-windows](updater-windows.md), which
keeps every other file. Lane `windows` (AutoHotkey under Wine), configuration
`tools/mutation/modules/updater-windows.mutation.json`.

## Scores

Measured on 30 December with an empty cache, no budget, every recorded equivalent
judged again, one file at a time:

```
node tools/mutation/run.cjs tools/mutation/modules/updater-windows.mutation.json \
  --file=<path of the source> --check-equivalents --rejudge-unnamed --workers=4 \
  --report=<file.json>
```

| File                                                              | Mutants | Killed | Timeout | Equivalent | Invalid | Survived | Score |
| ----------------------------------------------------------------- | ------: | -----: | ------: | ---------: | ------: | -------: | ----: |
| `packages/services/updater/src/windows/adapters/curl_capture.ahk` |     844 |    823 |       0 |         20 |       1 |        0 | 100 % |
| `packages/services/updater/src/windows/engine/config_backup.ahk`  |     621 |    612 |       1 |          8 |       0 |        0 | 100 % |
| `packages/services/updater/src/windows/engine/schedule.ahk`       |     382 |    381 |       0 |          1 |       0 |        0 | 100 % |
| `packages/services/updater/src/windows/engine/channels.ahk`       |     334 |    329 |       5 |          0 |       0 |        0 | 100 % |
| `packages/services/updater/src/windows/engine/changelog.ahk`      |     364 |    357 |       0 |          7 |       0 |        0 | 100 % |
| `packages/services/updater/src/windows/engine/minimum_system.ahk` |      56 |     56 |       0 |          0 |       0 |        0 | 100 % |
| `apps/ergoptia/src/windows/updater/ui/download_window/init.ahk`   |     575 |    546 |       0 |         29 |       0 |        0 | 100 % |
| Total                                                             |   3,176 |  3,104 |       6 |         65 |       1 |        0 | 100 % |

- No mutant was left out or not judged. No equivalent is stale, refused or broad:
  each of the 65 entries names one mutant, and none was added or changed.
- The six timeouts are loops that never end, not a slow machine. In `config_backup`
  every subfolder is read as the root again (line 156); in `channels` a loop loses its
  only exit (lines 250 and 302) or forgets a refused release (lines 207, 252, 304).

## Added

`test_manual_check_across_pause.ahk`: a click on the menu row during a pause, or a
pause that begins while the servers are asked. The release is offered and a second
click installs it, an up-to-date driver is told so, and a check without network gives
its answer. No test clicked the row during a pause before. Each of the three was seen
red with an answer dropped because the driver is paused.

## To try on a real machine

None of this was tried. Wine cannot rename a file by its handle, so the tests that put
settings back for real are on its ledger (`rename-by-handle`): those of
`test_config_restore_custody.ahk` and of `test_release_install.ahk`. The mutants of
`config_backup.ahk` are killed here by tests that replace that last step.

- Install another version from the Versions window, change a setting, then restore:
  the former settings come back, and the replaced ones are in a `pre-restore` backup.
- The same while another program holds `config.toml` open: the restore says it failed
  and names the folder that holds the replaced settings.

## Pitfall

A bug planted by hand in a file of the package changes nothing: the driver loads the
mounted copy in `apps/ergoptia/src/windows/updater`. Plant it in both.
