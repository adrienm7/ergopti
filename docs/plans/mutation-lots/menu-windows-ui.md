# Mutation lot menu-windows-ui: handover

Branch `mutation/menu-windows-ui-fin`. Scope: `{ergoptia.windows}/menu/ui`, nine files. Lane
`windows`, configuration `tools/mutation/modules/menu-windows-ui.mutation.json` (97
equivalents, one mutant and one reason each). It was cut out of [menu-windows](menu-windows.md).

## Command

```
node tools/mutation/run.cjs tools/mutation/modules/menu-windows-ui.mutation.json \
  --workers=3 --check-equivalents --rejudge-unnamed --file=<path> --report=<json>
```

One file at a time. While writing tests, `--quick --mutant-budget=40` lists the survivors of a
file in one to eighteen minutes; it leaves out the tests that only load beside a mutant.

## State

No survivor is open: 100 % over the 2,751 mutants the repaired lister gives
([statement-hole](statement-hole.md)), 52 of them new. Runs of 2026-12-29:

| File                             | Mutants | Killed | Equivalent |
| -------------------------------- | ------- | ------ | ---------- |
| `builder/rebuild.ahk`            | 694     | 630    | 64         |
| `builder/engine.ahk`             | 591     | 577    | 13         |
| `builder/menu_init.ahk`          | 784     | 770    | 12         |
| `builder/submenus.ahk`           | 269     | 269    | 0          |
| `builder/language_rows.ahk`      | 170     | 165    | 5          |
| `builder/hotstring_app_rows.ahk` | 79      | 76     | 3          |
| `builder/actions.ahk`            | 108     | 108    | 0          |
| `tray_menu.ahk`                  | 44      | 44     | 0          |
| `builder/tray_shortcut_hint.ahk` | 12      | 12     | 0          |

One mutant of `engine.ahk` and two of `menu_init.ahk` do not compile. Fifteen kills of `rebuild.ahk`
are timeouts: the mutant never ends.

Two limits of these runs:

- The equivalents of `rebuild.ahk` and `menu_init.ahk` were judged by the command above just before
  the repaired tool was merged, and not again after it: more than six hours for the two files. Their
  other mutants, and the seven other files in full, were judged after the merge.
- A value a module starts with meets the whole suite, and some tests of that suite fail under Wine
  without any mutant: they judge nothing. For seven values of `rebuild.ahk` (lines 27 to 41) and one
  of `menu_init.ahk` (line 265), the entry rests on its written reason and on the tests that pass here.

`MenuRenderer_AppendFrameData` and its `DeclaredFrames` path are in `menu/engine/manifest_menu.ahk`,
which is not in this lot: none of their mutants is here.

## How the files are judged

Six child processes load the shipped source with recorded doubles of its neighbors
(`tests/fixtures/menu/tray_{actions,rebuild,feature_rows,submenus,root,menu}_body.ahk`), each run by a
`*_child.ahk` test of `tests/unit/menu/builder/children/`. A case reads the calls a row, a click or a
rebuild makes, in their order, and what it answers. They also see what the suite's own process
cannot: the values a module starts with, because the suite has already rebuilt the tray when a
test reads them.

## Traps

- A mutant whose code runs as the script loads meets the whole suite when it is judged alone:
  more than ten minutes each. A child process that loads the file kills it at once.
- An arrow function made in a `for` loop shares the loop variable, and finds it unset once the
  loop moved on: bind the value or build the arrow in a helper.
- `global Name := value` is refused inside an arrow function.
- A double must not carry the name of a function the source includes: `t` is real in the tray
  root and tray table children, over a catalog left empty, so a text is its own key.

## To try on a real machine

- The touchpad row on a PC with a precision touchpad: a click configures it, and the dialog
  appears when the registry or the restart of the device refuses.
- A complete published tray on Windows: each of its rows opens, the languages are complete
  after the boot, and one toggle under a pause shows in the menu at once.

## Left

- `menu/ui/README.md` names files that no longer exist (`init.ahk`, `menu_llm.ahk`,
  `menu_shortcuts.ahk` and others) and says the menu is rebuilt at every click.
