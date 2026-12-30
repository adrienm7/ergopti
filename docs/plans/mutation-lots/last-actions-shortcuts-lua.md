# Last pass: actions, shortcuts and platform in Lua

Until 29 December the tool did not list some statements of Lua ([statement-hole.md](statement-hole.md)).
This pass judged the ones it adds to seven configurations, then their broad equivalents. The other
verdicts of these lots stand. `updater-lua` and `tools-diagnostics-rest` have the same pass on
[their](updater-lua.md) [pages](tools-diagnostics-rest.md).

## New mutants

| Configuration             | New | Killed | Equivalent | Code removed |
| ------------------------- | --: | -----: | ---------: | -----------: |
| `actions-macos-engine`    |  99 |     98 |          1 |            0 |
| `actions-macos-shortcuts` |  21 |     21 |          0 |            0 |
| `actions-workflows-lua`   |  80 |     80 |          0 |            0 |
| `shortcuts-lua`           |  29 |     29 |          0 |            0 |
| `shortcuts-macos`         |  36 |     36 |          0 |            0 |
| `platform-lua`            | 130 |    129 |          1 |            0 |
| `tools-dev-bench`         |  21 |     20 |          0 |            1 |

Twelve survived the tests that existed; each new test was seen red on its mutant. No bug was found
in shipped code. A second reader tried to refute the two equivalents, and refuted a third one, which
a test kills now.

## Broad equivalents

`shortcuts-macos` held the only ones: six entries for 40 mutants, all in `shortcuts/ui/menu/shortcuts.lua`.

- Four entries, and 34 others beside them, covered code nobody could see: the menu built a row for every
  shortcut and kept only the one that wraps the selection. It builds that row alone now.
- The two others named 32 `return true` and `return false`. Without them the whole file was run
  again: 933 killed of 941, and the eight listed equivalents. None had to be written back.

## Command

```sh
node -r <only-new-mutants.cjs> -r <nearest-killers.cjs> tools/mutation/run.cjs \
  tools/mutation/modules/<configuration>.mutation.json --file='**/*.lua' --report=<report.json>
```

Both loaders are on the branch `coordination`. The filter does not find a statement of several lines
longer than 100 characters; the three such rows were tried by hand or in the run of their file.

## To try on a real machine

Nobody tried this: on a Mac, the row « Taper un symbole encadre la sélection » of the Shortcuts menu
reads as before, its tick follows a click, and the notification names it.
