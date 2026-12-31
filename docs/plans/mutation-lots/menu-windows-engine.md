# Mutation lot menu-windows-engine

Branch `mutation/menu-windows-engine-fin`. Scope: `{ergoptia.windows}/menu/engine`, 13 files,
12,425 mutants at first (the lot list said about 9,800), 12,496 with the repaired lister. Lane `windows`, configuration
`tools/mutation/modules/menu-windows-engine.mutation.json`, whose first entries come from
`menu-windows.mutation.json`: the integrator removes them there.

## Command

```
node tools/mutation/run.cjs tools/mutation/modules/menu-windows-engine.mutation.json \
  --workers=4 --quick --mutant-budget=20 --rejudge-unnamed \
  --file=apps/ergoptia/src/windows/menu/engine/<file>.ahk --report=<outside the checkout>
```

The final run took no `--quick` and no `--mutant-budget`, and added `--check-equivalents`;
`manifest_menu.ahk` ran in eight parts (`--shard=<n>/8`).

## Final scores

Measured on 29 and 30 December over the repaired list of statements.

| File                        | Mutants | Killed or timed out | Equivalent | Not loading | Score   |
| --------------------------- | ------: | ------------------: | ---------: | ----------: | ------- |
| `command_origin.ahk`        |       9 |                   9 |          0 |           0 | 100 %   |
| `row_entries.ahk`           |     104 |                 103 |          1 |           0 | 100 %   |
| `row_order.ahk`             |      43 |                  41 |          2 |           0 | 100 %   |
| `manifest_descriptions.ahk` |     134 |                 134 |          0 |           0 | 100 %   |
| `manifest.ahk`              |     227 |                 220 |          7 |           0 | 100 %   |
| `helpers.ahk`               |     332 |                 324 |          8 |           0 | 100 %   |
| `startup_commands.ahk`      |     282 |                 270 |         12 |           0 | 100 %   |
| `reload_replay.ahk`         |     650 |                 639 |         10 |           1 | 100 %   |
| `item_ref.ahk`              |     693 |                 675 |         16 |           2 | 100 %   |
| `manifest_reader.ahk`       |     664 |                 652 |         12 |           0 | 100 %   |
| `population.ahk`            |     798 |                 776 |         17 |           5 | 100 %   |
| `dispatcher.ahk`            |     845 |                 805 |         38 |           2 | 100 %   |
| `manifest_menu.ahk`         |   7,715 |               6,999 |        228 |          12 | 93.63 % |

The 476 mutants still open are all on the frame path of `manifest_menu.ahk`
(`MenuRenderer_AppendFrameData` and `DeclaredFrames`, lines 221-246, 306-325, 3336-4024 and
4050-4146), left alone because its removal is planned after this lot. They are listed in
`menu-windows-engine.survivors.tsv` and go with it. Outside it the file reads 100 %.

Parts 5 to 8 were measured in two other containers from `e066d86de6`. Two of the figures above
come after them: lines 3154 and 3263 each have a test since, judged alone by the tool.

## First measures, before the tests of this branch

| File                        | Mutants | Score                       |   Open or not judged |
| --------------------------- | ------: | --------------------------- | -------------------: |
| `reload_replay.ahk`         |     644 | 97.63 %                     |                   21 |
| `item_ref.ahk`              |     684 | 93.16 %                     |                   54 |
| `helpers.ahk`               |     326 | 90.18 %                     |                   32 |
| `startup_commands.ahk`      |     282 | 87.94 %                     |                   34 |
| `dispatcher.ahk`            |     841 | 87.45 %                     |                  121 |
| `population.ahk`            |     793 | 76.43 %                     |                  190 |
| `manifest_reader.ahk`       |     657 | 94.37 %                     |                   37 |
| `row_order.ahk`             |      43 | 95.35 %                     |                    2 |
| `manifest.ahk`              |     223 | 96.62 %                     |                    7 |
| `row_entries.ahk`           |     103 | 99.00 %                     |                    1 |
| `manifest_descriptions.ahk` |     134 | 83.58 %                     |                   22 |
| `command_origin.ahk`        |       9 | 100 %                       |                    0 |
| `manifest_menu.ahk`         |   7,686 | 87.91 % on its first eighth | 1,039 over all eight |

## Decisions taken

- Every entry names one mutant. Five inherited entries left the list: two called
  `0xFFFFFFFF` and `4294967296` the same number, which they are not, and three said
  no test could rebuild a menu during a walk: tests now kill all five.
- The build probe of `population.ahk` is tested from fixed samples, since Wine lacks
  one of the process counters it reads.
- Every equivalent this branch adds to `manifest_menu.ahk` was read by a reader told to refute it:
  61 of about 290 were, by an input of theirs. Each of these has a test and left the list.
- A default that is only asked `is Map` or `is Array` counts as equivalent, although a test
  that replaces `Map.Prototype.Get` could tell it apart.

## Traps

- A closure cannot keep a loop variable: AutoHotkey says the variable was never assigned.
  Pass it through a function.
- The mutants of a line that runs as the script loads meet nearly the whole suite: about a
  hundred of them take most of the two hours of a part. Measure them once, at the end.
- The checks for a replaced owner ask `Object.Prototype.HasOwnProp` or `ObjGetBase`. The
  withdrawal sweeps count these questions and change one source at any of them: one test
  then covers every place where the source could change.

## To try on a real machine

Nothing of this lot was tried on Windows itself, only under Wine:

- the look of a grayed row, of its reason and of the ticks, in the light and dark themes;
- the filling of the submenus while the menu is open;
- the build probe of `population.ahk`, whose process counters Wine lacks in part.

## Seen, not fixed

- `RegisterMenuItemInsert` has no caller in the shipped code.
- When the identifier of a row cannot be found, `RegisterMenuItem` says it degrades to
  AutoHotkey's own delivery, but the wrapper it installed then refuses every click
  (an unbound item 0): the row would do nothing. It takes two rows of one caption.
- `MenuRenderer_AppendFrameData` and its `DeclaredFrames` path are left alone: their
  removal is planned after this lot.
