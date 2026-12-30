# Mutants the lister left out until 29 December

`tools/mutation/mutants.cjs` did not list some statements of AutoHotkey and Lua. The branch
`mutation/tools-maintainer-mutation-fin` lists them. The new ones, one row per configuration and
mutant, are in [statement-hole.new-mutants.tsv](statement-hole.new-mutants.tsv): 5,616 rows for
5,327 distinct mutants in 1,065 files. A mutant is `file` (its folder as the paths manifest names it), `line`, `operator`, `original`
(spaces joined, cut at 100 characters) `->` `replacement`; `occurrence` tells apart those alike.

## What was missing

- AutoHotkey: the statement after a line holding only `return`, `break`, `continue`, `throw`,
  `finally`, `catch`, `loop`, `global` or `static`, or ending in `++` or `--`.
- AutoHotkey: everything a `switch` label opens (calls, assignments, returned values,
  conditions), and `true` or `false` after any colon (`a ? b : true`, `{ a: false }`).
- Lua: the statements that share a line, and those made of a word only AutoHotkey reserves
  (`loop.run()`).
- Python, Go, JavaScript and shell are read as trees or by their own reader: probed, no such hole.

## What it changes for a lot

- **Kept verdicts stay valid:** a verdict is filed under the place and text of its mutant, which
  do not move. With its `.mutation-cache/` a run judges the new mutants alone.
- **25 mutants are replaced** by a longer one that starts at the same place: an assignment cut in
  the middle (`value = data.` for `value = data.default`) or taken with half the label below it.
- **Five equivalents without `occurrence` name one mutant more**, and hold only if it survives
  too: `Host.retired := true` in `prompt_editor/init.ahk` (ai-windows-ui); `Closed := false` in
  `file_system.ahk` and `Key := ""` in `http_client.ahk` (core-windows); `Captions := …` and
  `Frame := …`, `false -> true`, in `hotstrings.ahk` (hotstrings-windows). No entry that has an
  `occurrence` names another mutant than before.

## By configuration

| Configuration             | Before | After | New | Replaced |
| ------------------------- | ------ | ----- | --- | -------- |
| actions-macos-engine      | 9166   | 9265  | 99  | 0        |
| actions-macos-shortcuts   | 9179   | 9200  | 21  | 0        |
| actions-workflows-lua     | 7957   | 8037  | 80  | 0        |
| actions-workflows-windows | 10800  | 10931 | 131 | 0        |
| ai-common-policy          | 5970   | 5976  | 6   | 0        |
| ai-common-servers         | 9372   | 9436  | 64  | 0        |
| ai-linux-servers          | 8603   | 8672  | 69  | 0        |
| ai-linux                  | 29449  | 29587 | 138 | 0        |
| ai-macos-api              | 18053  | 18084 | 31  | 0        |
| ai-macos-engine           | 17370  | 17406 | 36  | 0        |
| ai-macos-menu             | 14274  | 14299 | 25  | 0        |
| ai-macos-models           | 18216  | 18230 | 14  | 0        |
| ai-windows-engine         | 49103  | 49372 | 269 | 0        |
| ai-windows-ui             | 17589  | 17689 | 100 | 0        |
| core-linux                | 28003  | 28147 | 145 | 1        |
| core-macos                | 29747  | 29864 | 117 | 0        |
| core-shared               | 13921  | 13948 | 28  | 1        |
| core-text-a               | 979    | 981   | 2   | 0        |
| core-text-b               | 9030   | 9031  | 1   | 0        |
| core-windows              | 48164  | 48537 | 373 | 0        |
| diagnostics-windows       | 28103  | 28396 | 293 | 0        |
| diagnostics               | 30877  | 31039 | 164 | 2        |
| entry-points              | 5808   | 5840  | 32  | 0        |
| gestures-linux            | 8012   | 8030  | 20  | 2        |
| gestures-macos            | 6267   | 6269  | 2   | 0        |
| gestures-windows          | 6812   | 6874  | 62  | 0        |
| hotstrings-common         | 18687  | 18703 | 18  | 2        |
| hotstrings-linux-daemon   | 4274   | 4314  | 40  | 0        |
| hotstrings-linux-ui       | 4800   | 4816  | 18  | 2        |
| hotstrings-linux          | 13268  | 13294 | 26  | 0        |
| hotstrings-macos          | 26773  | 26838 | 70  | 5        |
| hotstrings-windows-b      | 20331  | 20482 | 151 | 0        |
| hotstrings-windows        | 44559  | 44942 | 383 | 0        |
| keyboard-linux            | 7936   | 7956  | 22  | 2        |
| keyboard-lua              | 37556  | 37615 | 61  | 2        |
| keyboard-macos-adapters   | 9645   | 9670  | 25  | 0        |
| keyboard-macos-engine     | 10301  | 10308 | 7   | 0        |
| keyboard-macos-runtime    | 11311  | 11325 | 15  | 1        |
| keyboard-windows          | 13535  | 13676 | 141 | 0        |
| layouts-windows           | 23951  | 24143 | 192 | 0        |
| layouts                   | 37638  | 37835 | 197 | 0        |
| linux-process             | 6139   | 6173  | 34  | 0        |
| menu-windows              | 20611  | 20775 | 164 | 0        |
| menu                      | 22279  | 22371 | 92  | 0        |
| metrics-common            | 14683  | 14735 | 52  | 0        |
| metrics-linux             | 18080  | 18139 | 59  | 0        |
| metrics-macos             | 28330  | 28450 | 120 | 0        |
| metrics-windows           | 40427  | 40735 | 308 | 0        |
| platform-lua              | 31926  | 32053 | 130 | 3        |
| process-windows           | 6364   | 6382  | 18  | 0        |
| settings-windows          | 28255  | 28513 | 258 | 0        |
| settings                  | 57079  | 57231 | 152 | 0        |
| shared-dictionary         | 9030   | 9041  | 11  | 0        |
| shortcuts-lua             | 11586  | 11613 | 29  | 2        |
| shortcuts-macos           | 10771  | 10805 | 36  | 2        |
| shortcuts-windows         | 9341   | 9415  | 74  | 0        |
| tap-hold-windows          | 8960   | 9034  | 74  | 0        |
| tap-hold                  | 13478  | 13507 | 29  | 0        |
| tools-dev-bench           | 1209   | 1230  | 21  | 0        |
| tools-diagnostics-rest    | 1795   | 1825  | 30  | 0        |
| updater-lua               | 24923  | 25038 | 115 | 0        |
| updater-windows           | 13630  | 13752 | 122 | 0        |
