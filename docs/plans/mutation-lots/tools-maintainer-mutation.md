# Mutation lot: tools-maintainer-mutation

Maintainer scripts, the mutation tool itself, search-engine and preview scripts. Branch
`mutation/tools-maintainer-mutation-fin`. Tests: node, with the Python and Go ones of their
files. Rules: [README.md](README.md).

## Result

31 December. One run over the whole lot:

```
node tools/mutation/run.cjs tools/mutation/modules/tools-maintainer-mutation.mutation.json --workers=4 --check-ceiling=120 --check-equivalents --report=<outside the checkout>
```

**100.00 %** of 21,980 mutants in 140 files: 21,621 killed, 288 ended by the time limit, 64 equivalent,
7 invalid, no survivor. 21,062 of those verdicts were kept from earlier runs of the same sources and tests.

`tools/mutation/broad-equivalents.cjs` lists none of its entries. A second reader tried to refute
each entry added since 27 December: six fell, and became tests or simpler code.

The run needs LuaJIT, Lua, Go, Python, Chromium and the Wine of `tools/test/lib/wine-host.cjs`.
Without one of them its tests are skipped and say so, and the mutants only they see survive.

## Repaired, each with a test seen red

In the measuring tool:

- **AutoHotkey lane:** the coverage reddened tests by itself; a `static` value was credited to the
  first test alone; code after a variable named `Default` was left out of the batches; an arrow
  function followed by the hotkey of a comma stopped the weaver.
- **Lua lane:** what a child process runs behind a link, or from another folder, was dropped.
- **Python lane:** a cut list of mutants read as whole; a mutant of `python_server.py` sent SIGKILL
  to every process of the user.
- **The command:** `--file` hid the stale equivalents of the file it names; a configuration of
  thousands of plain paths took 40 s to read; a path spelled with a dot or an empty segment matched
  nothing.
- **The lister:** statements it left out, see [statement-hole.md](statement-hole.md).
- **The lots of Stryker:** a generator suite that registers no test counted as a pass; a glob of the
  site that starts with `**`, or names a hidden file, gave names no module could import.
- **Every other lane:** a kill counts only when the test
  that gave it fails again with the mutant and passes without it (`confirm.cjs`). Kept kills of
  the earlier tool carry no such proof: a run counts them, and `--rejudge-doubtful=<file>` judges
  again those of a time limit or of a test the file names.
- **Lua and Go lanes:** workers shared one `/tmp`, so two tests with the same scratch name removed
  each other's file. Each run now has a temporary folder of its own.
- **Go lane:** a run that could not start its tests hid the real error; the mutants of a file built
  for another system counted as survivors; the limit on memory was below what the Go runtime
  reserves.
- **AutoHotkey lane, slow tests:** with an empty cache, every open mutant of a file waited for one
  core. One whose tests take more than fifteen seconds now has its own process at once.
- **AutoHotkey lane, false kills:** a batch ran the killing test with, without, with and without the
  mutant in one process. A value the runs without it remembered could then make it fail each time
  (`CachedSecondKey := SecondKey` removed from `wall_clock.ahk`). Each batch kill is now proved by
  its test alone, in a fresh process; `--prove-kept` does it for the kept kills. Of 350 kept batch
  kills of code a remembered value reaches, on `mutation/integration-16`, the proof refused nine:
  eight of those mutants die by another test, one is equivalent. A sample of 763 other kills held none.
- **Kept verdicts:** one outlived a change of the fixture its test reads or starts (a Windows survivor
  or kill of its own process, and every Python, shell and Node verdict). It now ends with it.
- **AutoHotkey lane, kept kills:** a kill depended on every name its test writes, so one more row in a
  table of cases ended every kept kill of a module. It now depends on the statements that give those names a
  value, method calls included. The kills kept before are read under their new state, `--prove-kept`
  stops when none holds, and a run names the statements that ended the others.
- **Lua and Go lanes, signals:** a mutant that turns a process number into -1 killed every program of
  the user. `isolate.cjs` starts each run behind a filter that refuses that one signal. It needs
  Linux and LuaJIT; elsewhere the run says once that it is not protected.
- **Lua and Go lanes, one test red by itself:** the tests behind it in the same run never met the
  mutant, which was then said to survive. A refused run is now split file by file.
  `--rejudge-survivors` judges again the survivors kept before.
- **Lua and Go lanes, lost output:** a run ended before its last lines were read (166 of 200 in a
  test of several at once, none now).
- **Node and Python lanes, signals:** they start behind the same filter; every check of the lot still
  passes there.
- **AutoHotkey lane, values computed once:** the owner of such a value can be outside the module. It is
  now measured with it, so each of the fifteen configurations concerned measures its coverage once more.
- **Lua and Go lanes, survivors:** a test red without any mutant is named as one that did not judge. Its
  repair ends the verdict.
- **The copies:** one that failed left its folder behind.
- **Node lane:** a check registered with a pattern was never selected; its files now run one by one.
- **New:** a run first names the sources only tests left out name, see
  [blind-configurations.md](blind-configurations.md).

In the maintainer tools:

- `windows-live-checks.cjs` went on when Git failed to give the earlier sources.
- `move-to-package.cjs` could stop halfway, on a French page whose prints do not match.
- `split-folder.cjs` accepted the range `a...b`.

## Known limits

- A one-line block `if A { G() }` is read as one expression: it only costs a process.
- V8 tells nothing of what a browser runs. The tests of the site harness that open a page say it
  themselves (`page-coverage.js`); another test that opens one has to do the same.
- About 9,000 kept kills of this lot come from an earlier tool, which did not confirm them. A run
  counts them; those of a time limit were judged again.
- A state renamed twice in the cache is followed once: a kill kept under the oldest name is judged
  again.
- A run ended by SIGKILL leaves its `ergopti-mutation-*` folder in the temporary folder.

## To try on a real machine

- The Windows live checks (`tools/maintainer/windows-live-checks.cjs`): their steps are played on
  stand-ins here, never on a Windows session.
- The Lua lane on macOS: `readlink -f`, which gives the real paths of a child process, exists since
  macOS 12.3 and was only run on Linux. The 5,134 unit files of the macOS driver and the 3,204 of the
  Linux one pass through the lane, all in a Linux container.

## Left

Two other configurations hold 34 sources that pattern checks now reach. They were measured on 31 December;
[tools-maintainer-mutation.survivors.tsv](tools-maintainer-mutation.survivors.tsv) lists what no test
notices.

- `tools/mutation/modules/tools-codegen.mutation.json`, 17 sources: 66.70 % of 4,590 mutants, 899
  survivors and 610 no test reaches. All but three are in `{tools.codegen}/touch-keyboard`, a lot of its
  own: `board-designs.cjs` (644), `build-boards.cjs` (258) and `arrange.cjs` (229) first.
- `tools/mutation/modules/tools-lib.mutation.json`, 17 sources: 31 survivors of 1,133 mutants. Most change
  an encoding `JSON.parse` does not need, or the size of a buffer: to read one by one as equivalents.
  Three of `repo-paths.cjs` have no verdict: each meets 2,204 checks, about two hours.
- After the join: add `powershell_lane.cjs`, `powershell_mutants.cjs`, `powershell_mutants.ps1`,
  `c_lane.cjs`, `c_mutants.cjs`, `uncovered-tests.cjs`, `wine-host.cjs`, `private-runners.cjs` and
  `run-python-tests.cjs` to the configuration and measure them, with `go-lane.cjs`, `lanes.cjs`,
  `config.cjs` and `shell-lane.cjs` again (100 % of 589 mutants before it).
- The score above is the one of `2e578cb220`. The files changed since were measured apart, all at 100 %.
