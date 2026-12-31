# Mutation lot metrics-windows-display

Branch `mutation/metrics-windows-display-fin`, started from `5897300d6d` of
[metrics-windows-rest](metrics-windows-rest.md), which held these two files before. Lane
`windows`, configuration `tools/mutation/modules/metrics-windows-display.mutation.json`:

- `{ergoptia.windows}/metrics/ui/wpm/display.ahk`, the floating speed widget;
- `{ergoptia.windows}/metrics/ui/wpm/tray_readout.ahk`, the speed in the notification area.

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows-display.mutation.json --check-equivalents --rejudge-unnamed --workers=4 --report=<json outside the checkout>
```

## Scores

Every test of the configuration, every equivalent judged again, over the list of the
repaired tool. The first run, on 30 December, started from an empty cache and
judged every mutant. The final one kept 1,049 of its verdicts and judged again the 30 the new
case could change: the two survivors, the 26 equivalents and the two kills of its test.

| File               | Mutants | First run | Final run | Killed | Equivalent | Survived |
| ------------------ | ------: | --------: | --------: | -----: | ---------: | -------: |
| `display.ahk`      |     811 |   99.75 % |  100.00 % |    786 |         25 |        0 |
| `tray_readout.ahk` |     268 |  100.00 % |  100.00 % |    266 |          2 |        0 |

`display.ahk` was measured again on 31 December, from an empty cache with the repaired tool
(`111fc556f4`), after the repairs of its color rule (`ca405c183b`): 100.00 % over 775 of 775
mutants, 750 killed, 25 equivalent, every kill named and confirmed alone.

## What this lot settled

- `display.ahk` had 33 survivors on 29 December, answered since but not confirmed. The first
  run here confirms those answers and leaves two survivors, the two below.
- Metrics switched off in the middle of a tick, before it paints: the widget must not
  flash. The code was right, and no test saw it (`display_hidden_body.ahk`).
- The default `SectionHint` of `WPMWidget_CategoryBgColor`: an equivalent, with its reason,
  read by a second reader.
- No entry is stale, and none stands for more than one mutant. No bug was found in this
  lot; the two of `display.ahk` were fixed by its parent (`86ccde165d`, `1e8cfa2d8b`).

## Seen, not changed

- `WPMWidget._last_hs`, `_last_ai` and `_last_ac` are written at each key and read by
  tests only. They can go once the code may change.

## To try on a real Windows computer

Wine ran these tests with recorded windows and a recorded notification area. Nothing of
this list was tried.

1. **Metrics off while typing.** Show the speed widget, type without a pause and switch the
   metrics off from the menu. Expected: the widget goes at once and does not flash back.
   Switch them on: it comes back at the next typing.
2. **Hidden while typing.** The same with the widget's own menu row. Expected: it stays away.
3. **Pause while typing.** Expected: the widget and the number near the clock both go, and
   both come back after the pause.
4. **Resize while typing**, in pill and in graph mode. Expected: no empty moment, no error in
   the log.
5. **Explorer restarted** with the readout on (Task Manager, « Restart »). Expected: the
   number comes back at the next typing.
6. **Colors.** Fire a hotstring, then accept an AI suggestion. Expected: the color of the
   group, then the one of the AI, on the widget and in the notification area alike.

## Pitfalls

- A run from an empty cache takes about an hour on four cores: these mutants are
  judged one at a time, since the tests run the files in child processes.
- About 30 test files are red under Wine without any mutant and judge nothing; the report
  names them.
- The tool follows a test file, not the fixture that file loads: after a change to
  `tests/fixtures/`, it keeps the old verdicts and still shows a killed mutant as a
  survivor. Take the verdicts that fixture can change out of `.mutation-cache`, or start
  from an empty one.
