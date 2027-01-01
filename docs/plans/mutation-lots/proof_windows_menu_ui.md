# Mutation lot: proof_windows_menu_ui

Branch `mutation/proof_windows_menu_ui`, started from `mutation/integration-22` with
`mutation/tools-maintainer-mutation-fin` (`111fc556f4`) merged. It measures again, from an empty
cache, two finished lots whose kills had not each been proved in a fresh process:
[menu-windows-ui](menu-windows-ui.md), whole, and `tray_readout.ahk` of
[metrics-windows-display](metrics-windows-display.md). It changes no shipped code; two test repairs of
`mutation/integration-23` (`f483fc36a8`) came with it, without which the Windows suite is red under Wine.

## State on 31 December, 22:50 (Paris)

| File                             | Mutants | Killed | Equivalent | Not judged yet |
| -------------------------------- | ------: | -----: | ---------: | -------------: |
| `builder/rebuild.ahk`            |     694 |    626 |         57 |             11 |
| `builder/engine.ahk`             |     591 |    578 |         13 |              0 |
| `builder/menu_init.ahk`          |     784 |    772 |         11 |              1 |
| `builder/submenus.ahk`           |     269 |    269 |          0 |              0 |
| `builder/language_rows.ahk`      |     170 |    165 |          5 |              0 |
| `builder/hotstring_app_rows.ahk` |      79 |     76 |          3 |              0 |
| `builder/actions.ahk`            |     108 |    108 |          0 |              0 |
| `builder/tray_shortcut_hint.ahk` |      12 |     12 |          0 |              0 |
| `tray_menu.ahk`                  |      44 |     44 |          0 |              0 |
| `tray_readout.ahk`               |     268 |    266 |          2 |              0 |
| Total                            |   3,019 |  2,916 |         91 |             12 |

No survivor. Each kill names its test; 15 of `rebuild.ahk` are time limits: the mutant never ends.
Each equivalent was judged again, and its reason read against the code. No entry is stale, refused
or broad.

## Open

Twelve values the script sets as it loads. Each has to meet the whole suite, about 12,300 tests:

- `rebuild.ahk`, lines 27, 33, 34, 35, 39, 40 and 41, and `menu_init.ahk`, line 265: each has an entry
  in the configuration, whose reason still holds in the code, but no run has proved it here.
- `rebuild.ahk`, lines 42, 550, 551 and 552: no entry, and no verdict yet. They may be killed or survive.

## Resume

`proof_windows_menu_ui.store.tar.gz`, beside this page when its commit is kept, holds the verdicts,
the runs without a mutant and the scripts. The same verdicts are on the branch `coordination`, in
`replay/proof_windows_menu_ui/`. As the user `runner`, at the root of a clean checkout of this branch:

```sh
tar -xzf docs/plans/mutation-lots/proof_windows_menu_ui.store.tar.gz -C $HOME
mkdir -p .mutation-cache && cp $HOME/proof_store/cache/*.jsonl .mutation-cache/
cp $HOME/proof_store/baselines.*.jsonl $HOME/proof_store/long_judge.cjs $HOME/
node -r $HOME/long_judge.cjs tools/mutation/run.cjs tools/mutation/modules/menu-windows-ui.mutation.json \
  '--file=**/builder/{rebuild,menu_init}.ahk' --rejudge-unnamed --check-equivalents --workers=4 \
  --report="$HOME"/proof_menu_ui.json
```

`long_judge.cjs` only keeps on disk the runs without a mutant, which the tool holds in memory: a run
cut before its first verdict otherwise pays for all of them again. It names its file after the trees
of `apps`, `packages` and `tools`: a change there starts from nothing.
