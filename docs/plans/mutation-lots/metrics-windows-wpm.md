# Mutation lot metrics-windows-wpm: handover

Branch `mutation/metrics-windows-wpm-fin`, from `b573fc70b5`. Eleven files of the lot
[metrics-windows-rest](metrics-windows-rest.md), judged beside it: `metrics/ui/menu`,
`metrics/ui/wpm` without `display.ahk` and `tray_readout.ahk`, and `engine/perf`. Lane
`windows`, configuration `tools/mutation/modules/metrics-windows-rest.mutation.json`.

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows-rest.mutation.json --file=<file> --check-equivalents --rejudge-unnamed --workers=4 --report=<json outside the checkout>
```

## Decisions taken

- What the file and folder dialogs of the vault rows ask Windows for, and what the
  graph's drawing library is asked at its start, its stop and for a label, is written down
  by a child process that stands in for the system: nothing there can be read back.
- The profiler is judged over a clock that only moves when the case says so. Its short ways
  (`HotPath_Now`, `HotPath_LogIfSlow`, `HotPath_RecordLatency`) do what the methods do, only
  faster, so skipping one of the first two is an equivalent. Skipping the third is not: the
  method asks for the thread's protection, and giving that back also ends the protection the
  system gives a new thread. A test counts these requests.
- A second reader, asked to refute each new entry, read 47 claims. It refuted two, which
  tests now cover, and corrected the reasons of seven others.
- No bug of the shipped code was found, and none of it was changed.

## Seen, not changed

- `HotPath_LogIfSlow` on a stamp no segment was opened for bills its time to the segment
  around it. If that one lasts under a millisecond, the time stays in its place of the stack
  and is taken off the next segment there, which can then be slow and not be told. The only
  such call in the driver is in `menu/engine/population.ahk`, after a refused probe: it
  lasts next to nothing and no segment is around it. The Lua core clears the place when a
  segment opens.

## To try on a real Windows computer

Nothing of this lot ran on a real Windows computer: the tests run under Wine.

1. **Vault files.** In the Metrics menu, transfer the statistics to a file that exists.
   Expected: Windows asks before it is replaced, and the dialog opens in Documents. Import:
   a name that does not exist is refused by the dialog. Keep a copy: a new folder can be
   made from the dialog.
2. **Graph on a dense screen.** Show the graph on a screen at 200 %, then move it to one at
   100 %. Expected: the same graph, sharp, its label whole and centered.
3. **Size by hand.** Edit the widget in graph mode, press + up to the largest size, end the
   edit, then turn the graph off. Expected: the pill is where the graph's bottom-right
   corner was, at the same size.
4. **Drag.** Drag the pill and the graph, restart. Expected: each comes back where it was
   left.

## Pitfalls

- `engine/perf` is mounted byte for byte into the driver, and the tests load that copy: a
  change tried by hand goes there, not in the package.
- The timing of a plain character in `test_chord_engine.ahk` was red on every run here, on an
  idle host: `338e060ec9` of `dev` repairs the measure, and this branch holds the same commit.
- The tool keeps a "survived" verdict as long as the test file and what it includes are the
  same (`hashFiles` in `tools/mutation/ahk-lane.cjs`). A child script that the test starts is
  not part of that, while a kill does depend on it (`ahk-kill-state.cjs`). After a change to a
  child script alone, a mutant it now kills is still shown as a survivor, and a listed
  equivalent it now kills is not called stale. This happened to `edit.ahk`: its kept
  survivors were taken out of `.mutation-cache` and judged again.
- A run over `hotpath_profiler.ahk` or `phase_stats.ahk` takes more than an hour without
  kept verdicts: nearly every test goes through them.

## Scores

Killed over all but the equivalent and the invalid ones; a mutant that never ends counts as
killed. Final runs of 30 December, with every listed equivalent judged again: none is stale,
and `broad-equivalents.cjs` lists nothing of this configuration.

Each kept kill was then run again alone in a fresh process with the repaired tool
(`669597c3c7`, `--prove-kept`): of 3936, 3932 held and 4 of `hotpath_profiler.ahk` fell.
These four were judged again and are killed. The 30 mutants that never end are not part of it.

| File                                                      | Score    | Killed | Equivalent | Survived | First run |
| --------------------------------------------------------- | -------- | ------ | ---------- | -------- | --------- |
| `{ergoptia.windows}/metrics/ui/menu/actions.ahk`          | 100.00 % | 349    | 38         | 0        | 98.28 %   |
| `{ergoptia.windows}/metrics/ui/menu/metrics.ahk`          | 100.00 % | 41     | 0          | 0        | 100.00 %  |
| `{ergoptia.windows}/metrics/ui/menu/vault.ahk`            | 100.00 % | 342    | 3          | 0        | 96.52 %   |
| `{ergoptia.windows}/metrics/ui/wpm/category_color.ahk`    | 100.00 % | 73     | 6          | 0        | 94.67 %   |
| `{ergoptia.windows}/metrics/ui/wpm/config.ahk`            | 100.00 % | 809    | 50         | 0        | 98.89 %   |
| `{ergoptia.windows}/metrics/ui/wpm/edit.ahk`              | 100.00 % | 216    | 3          | 0        | 98.17 %   |
| `{ergoptia.windows}/metrics/ui/wpm/gdiplus_ownership.ahk` | 100.00 % | 461    | 7          | 0        | 96.77 %   |
| `{ergoptia.windows}/metrics/ui/wpm/produced_text.ahk`     | 100.00 % | 52     | 1          | 0        | 100.00 %  |
| `{ergoptia.windows}/metrics/ui/wpm/widget.ahk`            | 100.00 % | 660    | 32         | 0        | 97.48 %   |
| `{metrics}/src/windows/engine/perf/hotpath_profiler.ahk`  | 100.00 % | 771    | 30         | 0        | 94.01 %   |
| `{metrics}/src/windows/engine/perf/phase_stats.ahk`       | 100.00 % | 192    | 7          | 0        | 98.96 %   |
| Together                                                  | 100.00 % | 3966   | 177        | 0        |           |
