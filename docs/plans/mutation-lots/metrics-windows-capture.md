# Mutation lot metrics-windows-capture

Branch `mutation/metrics-windows-capture-fin`, started from `b573fc70b5` of
`mutation/metrics-windows-rest-fin`. Lane `windows` under Wine, configuration
`tools/mutation/modules/metrics-windows.mutation.json`. Scope, in
`packages/services/metrics/src/windows/engine`: `capture/` without its password files,
`keystats.ahk`, `context_owner.ahk`, `ergonomics.ahk` and `shortcuts.ahk`. The other files
are on [metrics-windows-rest.md](metrics-windows-rest.md). Rules: [README.md](README.md).

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows.mutation.json --file='packages/services/metrics/src/windows/engine/{keystats,context_owner,ergonomics,shortcuts,capture/{hook,mouse,av_state,clipboard,sensors,device,collection}}.ahk' --check-equivalents --rejudge-unnamed --prove-kept --workers=4 --report=<json outside the checkout>
```

## Finished on 30 December

100.00 % of 4,995 mutants, all eleven files in one run with every equivalent judged, then
`ergonomics.ahk` once more after its last two entries.

| File                     | Killed | Equivalent | Timeout | Invalid |
| ------------------------ | -----: | ---------: | ------: | ------: |
| `capture/av_state.ahk`   |    316 |         11 |         |         |
| `capture/clipboard.ahk`  |    292 |          8 |         |         |
| `capture/collection.ahk` |      5 |            |         |         |
| `capture/device.ahk`     |    171 |          1 |         |         |
| `capture/hook.ahk`       |  1,296 |         43 |       1 |       2 |
| `capture/mouse.ahk`      |    675 |          9 |         |         |
| `capture/sensors.ahk`    |    189 |          5 |         |         |
| `context_owner.ahk`      |    476 |         18 |         |       1 |
| `ergonomics.ahk`         |    264 |         12 |         |         |
| `keystats.ahk`           |  1,122 |         49 |         |         |
| `shortcuts.ahk`          |     25 |          4 |         |         |
| **Total**                |  4,831 |        160 |       1 |       3 |

- `--prove-kept`: 2,758 kept batch kills to prove, 2,754 proved, 4 fell. The same run judged
  the four again, and all were killed.
- Two more kills were false although a replay had confirmed them: two values of the map of
  little-finger keys, which nothing reads. Two unstable tests of other files had "killed"
  them. They are equivalents now. No other kill of the lot rests on either test alone.
- No broad entry is left. A second reader read each new equivalent with the task of refuting
  it. Four were refuted: tests cover them now. Five older entries of `keystats.ahk` were
  wrong too: tests kill them, and the entries are gone.
- No bug was found in the shipped code of these files.

## Tests added

`test_capture_barriers.ahk`, `test_context_steps.ahk`, `test_journal_steps.ahk` and
`test_collection_default.ahk`. They change something in the middle of a step (a pause, a
stop, another window, a filter) and look at what is counted and written. None of them waits.

## Limits

- One case of `capture_barriers_body.ahk`, a window open for an hour across midnight, needs a
  computer that has been on for more than an hour. It checks nothing otherwise.
- 34 test files have a test that is red inside the measuring tool without any mutant, and that
  judged nothing there. Most of these tests are in `tools/test/ahk-wine-ledger.json`, impossible
  under Wine. In eight files the tests are red inside the tool only, and green in the ordinary
  suite. Five stay red: `test_hotpath_latency_statistics.ahk`,
  `test_system_committed_retirement.ahk`, `test_system_delivery_owner.ahk`,
  `test_buffer_snapshot_publication_owner.ahk` and `test_context_nonempty_prepare_owner.ahk`.
- The three others failed once with a mutant and passed at its replay:
  `test_capture_hook.ahk`, `test_journal_owner.ahk` and `test_sql_write_compensation.ahk`.
  The fixtures of the first two were each run 40 times without a mutant, four at once: always
  green.
- `test_klr_rebuild_publication.ahk`, of the reader lot, is red now and then without a mutant.

## To try on a real machine

The answers of Windows are doubles in the tests of the sensors, so nobody has seen these on
real hardware: on a laptop, the battery, processor and memory figures of the metrics are the
real ones, and the battery is absent on a desktop computer without one.
