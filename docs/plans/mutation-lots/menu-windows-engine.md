# Mutation lot menu-windows-engine

Branch `mutation/menu-windows-engine-fin`. Scope: `{ergoptia.windows}/menu/engine`, 13 files,
12,425 mutants (the lot list said about 9,800). Lane `windows`, configuration
`tools/mutation/modules/menu-windows-engine.mutation.json`, whose first entries come from
`menu-windows.mutation.json`: the integrator removes them there.

## Command

```
node tools/mutation/run.cjs tools/mutation/modules/menu-windows-engine.mutation.json \
  --workers=4 --quick --mutant-budget=20 --rejudge-unnamed \
  --file=apps/ergoptia/src/windows/menu/engine/<file>.ahk --report=<outside the checkout>
```

The final run takes no `--quick` and no `--mutant-budget`, and adds `--check-equivalents`.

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

## Under way

- Every file reads 100 % at its last quick measure, but for the frame path of `manifest_menu.ahk`,
  left alone: 416 of its mutants stay open. The last two of this lot have a committed test, not
  measured again yet.
- The equivalents of `manifest_menu.ahk` were read by a second reader: 60 of 280 were refuted
  by an input of theirs. Each of these has a test now, and left the list.
- Not done yet: the statements the mutation tool left out until 29 December, and the final run.

## Decisions taken

- Every entry names one mutant. Five inherited entries left the list: two called
  `0xFFFFFFFF` and `4294967296` the same number, which they are not, and three said
  no test could rebuild a menu during a walk: tests now kill all five.
- The build probe of `population.ahk` is tested from fixed samples, since Wine lacks
  one of the process counters it reads.

## Seen, not fixed

- `RegisterMenuItemInsert` has no caller in the shipped code.
- When the identifier of a row cannot be found, `RegisterMenuItem` says it degrades to
  AutoHotkey's own delivery, but the wrapper it installed then refuses every click
  (an unbound item 0): the row would do nothing. It takes two rows of one caption.
- `MenuRenderer_AppendFrameData` and its `DeclaredFrames` path are left alone: their
  removal is planned after this lot.
