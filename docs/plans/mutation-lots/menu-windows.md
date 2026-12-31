# Mutation lot menu-windows: handover

Branch `mutation/menu-windows`. Scope: `{ergoptia.windows}/menu`, `{ergoptia.windows}/tray`
and `{clipboard.package}/src/windows`. Lane `windows`, configuration
`tools/mutation/modules/menu-windows.mutation.json` (40 equivalents, one reason each).

## Command

```
node tools/mutation/run.cjs tools/mutation/modules/menu-windows.mutation.json \
  --workers=3 --mutant-budget=10 --shard=7/8 \
  --file={ergoptia.windows}/menu/engine/manifest_menu.ahk --report=<json>
```

Give `--file` the real path of the source. The final run takes no `--mutant-budget`
and adds `--check-equivalents`.

The tool is the one of `mutation/tool-ahk` at f5e61313e7, merged here. Shard 5
onwards also used `ahk-batch.cjs` and `ahk-compose.cjs` of f534da20ba, not committed.

## State

The lot is far from 100 %. 20628 mutants are listed. Only `manifest_menu.ahk`
was measured with the repaired tool; every other file has kills in the cache from
earlier partial runs and no survivor list.

### `manifest_menu.ahk`, by shard

| Shard | Killed       | Survived | Not judged | Equivalent | Timeout | Invalid |
| ----- | ------------ | -------- | ---------- | ---------- | ------- | ------- |
| 1/8   | 783          | 124      | 52         | 0          | 1       | 1       |
| 2/8   | 780          | 119      | 58         | 0          | 2       | 2       |
| 3/8   | 774          | 131      | 50         | 4          | 1       | 1       |
| 4/8   | 778          | 121      | 59         | 0          | 2       | 1       |
| 5/8   | 776          | 121      | 54         | 5          | 4       | 1       |
| 6/8   | 792          | 119      | 47         | 0          | 1       | 2       |
| 7/8   | not measured |          |            |            |         |         |
| 8/8   | not measured |          |            |            |         |         |

`menu-windows.survivors.tsv` lists every survivor and unjudged mutant of the measured
shards: 718 `survived` (open), 9 `new-test-not-rerun`,
8 `equivalent-recorded`, 320 `not-judged`.
347 of the 718 open survivors are in the declared frame functions; keep them
apart (see "Product work left"). Most open survivors by function: `MenuRenderer_AppendFrameData` 244, `MenuRenderer_ConstructObservedMenu` 86, `MenuRenderer_GroupReplacement` 46, `_MR_FrameReleaseChild` 34, `MenuRenderer_PersonalFolderParentRow` 28, `MenuRenderer_PersonalFileParentRow` 22, `_MR_AppendTemplateRowsAdmitted` 15, `_MR_FramePublish` 14, `_MR_RenderGroup` 13, `_MR_NumberedCommandCohort` 11, `_MR_FrameDefinitionAdmitted` 11, `_MR_ReadTranslatedCountCaption` 11.

### Other files (cache, not a score)

| File                                                          | Mutants | Killed (cache) | Not judged or open |
| ------------------------------------------------------------- | ------- | -------------- | ------------------ |
| `{clipboard.package}/src/windows/adapters/clipboard.ahk`      | 2030    | 149            | 1881               |
| `{ergoptia.windows}/tray/adapters/menu_font.ahk`              | 1001    | 0              | 1001               |
| `{ergoptia.windows}/menu/engine/dispatcher.ahk`               | 841     | 714            | 127                |
| `{ergoptia.windows}/menu/engine/population.ahk`               | 793     | 546            | 247                |
| `{ergoptia.windows}/menu/ui/builder/menu_init.ahk`            | 778     | 554            | 224                |
| `{ergoptia.windows}/menu/ui/builder/rebuild.ahk`              | 693     | 0              | 693                |
| `{ergoptia.windows}/menu/engine/item_ref.ahk`                 | 684     | 68             | 616                |
| `{ergoptia.windows}/menu/engine/manifest_reader.ahk`          | 657     | 575            | 82                 |
| `{ergoptia.windows}/menu/engine/reload_replay.ahk`            | 644     | 0              | 644                |
| `{ergoptia.windows}/tray/adapters/menu.ahk`                   | 610     | 46             | 564                |
| `{ergoptia.windows}/menu/ui/builder/engine.ahk`               | 567     | 397            | 170                |
| `{ergoptia.windows}/tray/adapters/notify_icon.ahk`            | 521     | 14             | 507                |
| `{clipboard.package}/src/windows/adapters/editor_replace.ahk` | 415     | 37             | 378                |
| `{ergoptia.windows}/menu/engine/helpers.ahk`                  | 326     | 0              | 326                |
| `{ergoptia.windows}/menu/engine/startup_commands.ahk`         | 282     | 246            | 36                 |
| `{ergoptia.windows}/menu/ui/builder/submenus.ahk`             | 265     | 163            | 102                |
| `{ergoptia.windows}/tray/adapters/menu_style.ahk`             | 258     | 14             | 244                |
| `{ergoptia.windows}/tray/adapters/startup_click.ahk`          | 224     | 19             | 205                |
| `{ergoptia.windows}/menu/engine/manifest.ahk`                 | 223     | 191            | 32                 |
| `{ergoptia.windows}/tray/bootstrap.ahk`                       | 178     | 11             | 167                |
| `{ergoptia.windows}/menu/ui/builder/language_rows.ahk`        | 170     | 159            | 11                 |
| `{ergoptia.windows}/tray/adapters/startup_commands.ahk`       | 148     | 17             | 131                |
| `{ergoptia.windows}/menu/engine/manifest_descriptions.ahk`    | 134     | 112            | 22                 |
| `{ergoptia.windows}/menu/ui/builder/actions.ahk`              | 108     | 32             | 76                 |
| `{ergoptia.windows}/menu/engine/row_entries.ahk`              | 103     | 99             | 4                  |
| `{ergoptia.windows}/tray/state_tip.ahk`                       | 100     | 3              | 97                 |
| `{ergoptia.windows}/menu/ui/builder/hotstring_app_rows.ahk`   | 79      | 72             | 7                  |
| `{ergoptia.windows}/menu/ui/tray_menu.ahk`                    | 44      | 17             | 27                 |
| `{ergoptia.windows}/menu/engine/row_order.ahk`                | 43      | 41             | 2                  |
| `{ergoptia.windows}/menu/ui/builder/tray_shortcut_hint.ahk`   | 12      | 12             | 0                  |
| `{ergoptia.windows}/menu/engine/command_origin.ahk`           | 9       | 9              | 0                  |

"Never measured" means no kill in the cache: those rows show 0. The cache itself
(`.mutation-cache`) is not pushed and is lost with the session.

## Decisions taken

- No guard leaves safety, privacy, history, capture, update or write code because no
  test reaches it. Three removals were restored for that: the child refusal in
  `menu/engine/helpers.ahk`, the unread row state in `menu/engine/item_ref.ahk`, the
  rebuilt-menu refusal in `menu/engine/reload_replay.ahk`.
- A branch proven unreachable by a test was removed (a tick kept for two rows of one
  caption: such a fill is refused before).
- A set built as a `Map` whose values nothing reads is listed as equivalent.
- Dev was last merged at ca25e18581. It has not been merged since.

## Traps

- A dev merge can drop a restoration silently when dev took only the removal: compare
  the lot's shipped files with the branch before the merge. dev at ca25e18581 lacks the
  `helpers.ahk` and `item_ref.ahk` guards; the integrator was told.
- The pre-push AHK suite stops at its time budget and still prints that every gate
  passed. Read the "time budget left" line and run those files with
  `run-ahk-wine-suite.cjs --files=<list> --budget=5400`.
- Survivors found by a batch are judged alone afterwards and cached only then: a run of
  the whole of `manifest_menu.ahk` does not finish in two hours. Run it in eighths.
- Wine runs as a non-root user. A stopped run can leave unreadable session folders
  under `.cache/ergopti-wine/sessions`; remove them before the next run.
- A native AHK menu keys its rows by caption: two identical captions are one row.
- A handshake file read the moment it appears can be refused as shared (error 32);
  this made `test_plain_native_cas_owner.ahk` flaky.

## Product work left

- `MenuRenderer_AppendFrameData`, which had no production caller, was removed afterwards
  with its helpers, the frame receipt of the tray adapter and the stamps of the sealed rows.
- Rows differing only by case were merged into one on Windows; fixed here. macOS and
  Linux were not tested for case twins.
- To do, no test yet: the high-contrast branch of `menu_style.ahk` (Wine cannot set it),
  the Notepad launch and today's log rows of the actions menu, the application picker's
  save, the unpaused touchpad auto-configure, the LLM staging row and a full published
  `initMenu`.
