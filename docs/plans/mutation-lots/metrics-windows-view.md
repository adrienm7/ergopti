# Mutation lot metrics-windows-view: finished

Branch `mutation/metrics-windows-view-fin`, started from `b573fc70b5` of
[metrics-windows-rest.md](metrics-windows-rest.md), which keeps the decisions, the pitfalls
and what to try on a real Windows computer. Scope: `engine/view` of
`packages/services/metrics/src/windows` and thirteen files of its `engine/journal`, listed
below. Lane `windows`, configuration `metrics-windows-rest.mutation.json`.

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows-rest.mutation.json --file=<file> --check-equivalents --rejudge-unnamed --workers=4 --report=<json outside the checkout>
```

## State

- **30 December: the final run of the eighteen files is done**, over the list of the repaired
  mutation tool, with every test and with every equivalent judged again: 6,120 mutants,
  5,832 killed (22 of them by a loop that never ends), 281 equivalent, 7 that do not
  load, none alive. No broad entry is left.
- The first pass found twelve survivors, though none was known. Seven are killed by new tests:
  a finished change of day forgets the words and the counts of the last day
  (`test_day_change_walk.ahk`); a late range or push of a page that was opened again leaves the
  new page's own alone, and the news of the journal reach each page once
  (`test_page_successors.ahk`). Five are equivalents, which second readers tried to refute
  against the source of AutoHotkey 2.0.26.
- One entry of `event_id.ahk` was stale, a test kills its mutant: it is gone.
- No bug of the shipped code was found.
- No kill rests on `test_klr_rebuild_publication.ahk`, which is red now and then by itself.

## Measured again on 1 January, after `ca405c183b`

Those repairs changed six more files of the Windows metrics. Each was measured whole from an
empty cache with the repaired tool (`111fc556f4`), every kill named and confirmed alone: 5,091
mutants, none alive, no stale entry.

| File under `{metrics}/src/windows/engine` | Mutants | Killed | Time limit | Equivalent | Invalid |
| ----------------------------------------- | ------: | -----: | ---------: | ---------: | ------: |
| `journal/event_id.ahk`                    |     233 |    214 |          8 |         11 |       0 |
| `journal/sql_append.ahk`                  |     325 |    291 |          1 |         32 |       1 |
| `constants.ahk`                           |      10 |     10 |          0 |          0 |       0 |
| `apps/editor.ahk`                         |     550 |    529 |          0 |         21 |       0 |
| `view/webview.ahk`                        |   2,937 |  2,815 |          1 |        121 |       0 |
| `reader/rebuild.ahk`                      |   1,036 |  1,013 |          3 |         19 |       1 |

- The first pass left five survivors in `webview.ahk`. One was a hole of the test: its global
  `Settings` stood for the variable `settings` the driver no longer set (names ignore case).
- Three were known equivalents whose `occurrence` the repairs had moved. The fifth is a new one, the look at the
  page in `KLWV_OnFullBuildTerminal`: no second reader has read its reason.
- Three kills of `sql_append.ahk` rest on « empty shutdown repairs SQL compensation ». Tried by hand, a
  second test of the same file is red for each, and both pass on the unchanged code.

## Pitfalls

- A test that interrupts the driver at a look into a watched table names no single look: the
  mutant that removes the look would then fail the test without changing what the user sees.
- Several files measured by one run (`--file=` takes a glob) keep every core busy. One file
  after the other, each ends on a single long batch.

## Scores

« Endless » counts the mutants whose loop never ends; they are killed.

| File                                                         | Score    | Killed | Endless | Equivalent | Invalid |
| ------------------------------------------------------------ | -------- | ------ | ------- | ---------- | ------- |
| `{metrics}/src/windows/engine/journal/buffer_snapshot.ahk`   | 100.00 % | 49     | 0       | 1          | 0       |
| `{metrics}/src/windows/engine/journal/event_id.ahk`          | 100.00 % | 212    | 9       | 11         | 0       |
| `{metrics}/src/windows/engine/journal/hotstring_log.ahk`     | 100.00 % | 83     | 0       | 1          | 0       |
| `{metrics}/src/windows/engine/journal/hotstring_units.ahk`   | 100.00 % | 150    | 1       | 8          | 0       |
| `{metrics}/src/windows/engine/journal/io.ahk`                | 100.00 % | 74     | 0       | 5          | 1       |
| `{metrics}/src/windows/engine/journal/journal.ahk`           | 100.00 % | 601    | 7       | 35         | 2       |
| `{metrics}/src/windows/engine/journal/llm_journal.ahk`       | 100.00 % | 181    | 0       | 14         | 0       |
| `{metrics}/src/windows/engine/journal/next_driver.ahk`       | 100.00 % | 16     | 0       | 0          | 0       |
| `{metrics}/src/windows/engine/journal/owner.ahk`             | 100.00 % | 93     | 0       | 6          | 0       |
| `{metrics}/src/windows/engine/journal/rollover.ahk`          | 100.00 % | 369    | 0       | 19         | 2       |
| `{metrics}/src/windows/engine/journal/row_format.ahk`        | 100.00 % | 86     | 0       | 3          | 0       |
| `{metrics}/src/windows/engine/journal/sql.ahk`               | 100.00 % | 448    | 0       | 14         | 0       |
| `{metrics}/src/windows/engine/journal/sql_append.ahk`        | 100.00 % | 199    | 0       | 27         | 1       |
| `{metrics}/src/windows/engine/view/hotstring_usage.ahk`      | 100.00 % | 112    | 1       | 1          | 0       |
| `{metrics}/src/windows/engine/view/ui.ahk`                   | 100.00 % | 282    | 4       | 15         | 0       |
| `{metrics}/src/windows/engine/view/webview.ahk`              | 100.00 % | 2807   | 0       | 120        | 1       |
| `{metrics}/src/windows/engine/view/webview_range_mount.ahk`  | 100.00 % | 41     | 0       | 1          | 0       |
| `{metrics}/src/windows/engine/view/webview_range_script.ahk` | 100.00 % | 7      | 0       | 0          | 0       |
