# Mutation lot: diagnostics-menu-lua-fin

The broad equivalents of the smaller Lua and Go lots: `diagnostics`, `menu`, `linux-install`, `keyviz`, `keyboard-lua`, `keyboard-linux` and `go`. Branch `mutation/diagnostics-menu-lua-fin`. Rules: [README.md](README.md).

An equivalent without `occurrence` covered every mutant that looked alike, so a real
survivor could hide behind it. Each is now split: one entry names one mutant, with its
own reason, read by a second reader told to refute it. What that reader refuted is
killed by a test or has a corrected reason. `broad-equivalents.cjs` lists none of the
seven configurations.

## Measures

Each is the whole configuration with `--check-equivalents`, as a normal user on Linux.

| Configuration    | Mutants | State on 29 December 2026                                                         |
| ---------------- | ------: | --------------------------------------------------------------------------------- |
| `go`             |   3,321 | 100 % of those judged; 246 are in Windows or macOS files and were not run         |
| `linux-install`  |   1,984 | 100 %; two entries whose line is gone were dropped since: to run once more        |
| `keyviz`         |   7,202 | 99.94 %, four survivors in `mount.js`, killed by tests since: to run once more    |
| `keyboard-linux` |   7,936 | 100 %; three entries the tests now kill were dropped since: to run once more      |
| `keyboard-lua`   |  37,556 | under way: the Linux lane is judged, the macOS lane is not                        |
| `menu`           |  22,279 | under way: not measured since the split, only the entries' own mutants were tried |
| `diagnostics`    | ~30,800 | under way: not measured since the split, only the entries' own mutants were tried |

## Bug fixed

- `fix(diagnostics): type no selftest key once the typing check has ended`: on macOS a
  key of the check could still be typed after its end. Windows and Linux have no such
  check.

## Seen, not fixed

- A key release queued while `modifier_custody.lua` commits stays pending until the
  next key edge.
- macOS global actions: a reset asked from inside the "rolled back exactly" log line is
  overtaken by the outer request, and the inner one is never settled.
- The Node lane drops, without a word, a check registered with a glob whose script is
  no real path: the 44 test files of `keyviz` were ignored and its score read 24 %.
  They were measured with each file listed as its own check.
- The Go lane hides the real error behind `ENOTEMPTY` when it clears its sandbox, and
  ends with status 1 on every host, since the files of the other systems are "not run".

## To try on a real machine

- Go, 246 mutants: the Windows files (`run_windows`, `sspi_windows`,
  `network_bootstrap_unsupported`) on a Windows PC, `worker_darwin` on a Mac.
