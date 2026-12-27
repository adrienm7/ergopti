# Mutation lot core-windows-b: handover

Branch `mutation/core-windows-b-end`. Scope: `{ergoptia.windows}/core/` in the folders
`crypto`, `events`, `i18n`, `timing`, `logger`, `network` and `ui`. The other core
folders belong to `mutation/core-windows`. Lane `windows`, configuration
`tools/mutation/modules/core-windows.mutation.json`, shared with that branch.

## Work of 27 December

Branch `mutation/core-windows-b-end`, from `dev` at 0e16aa80. The 44 files of `network` and `ui`
that nobody had judged:

| Files                                               | State at 05:00 (Paris)                                                                  |
| --------------------------------------------------- | --------------------------------------------------------------------------------------- |
| `ui/adapters` (13 files, 3,727 mutants)             | tests written; judged by their writer, none alive but 109 equivalents, being read again |
| `network` (7 files)                                 | under way, `http_client.ahk` first                                                      |
| `ui/ui/tooltip` (9 files)                           | under way, `helpers.ahk` first                                                          |
| `ui/engine`, `ui/ui/spotlight`, `ui/ui/editors.ahk` | under way, `engine/webview/utils.ahk` first                                             |
| the 17 open mutants and 43 equivalents of `logger`  | being read again                                                                        |

No official score yet: these runs use private configurations, which keep only the near tests. No bug
found so far.

To resume: read the tests this branch adds, run the command below on one folder, write what is
missing. The tool has two faults until `tools-maintainer-mutation` repairs them: a run whose log
names a fatal start, or tests failing without a mutant, gives false survivors; and its batch stage
can miss a kill by a test that starts a child script. Its kills are right.

Four test folders are full (40 entries): `core/network/adapters`, `core/ui/tooltip`,
`core/ui/webview`, `core/ui/windows`. New files go in their subfolders.

## State

- 14 of 58 files measured: `crypto`, `events`, `i18n`, `timing` and `logger`,
  5,183 mutants. No survivor in the last run, but no final score either.
- `network` and `ui` were never judged: 44 files, 18,712 mutants. One of the files,
  `ui/ui/tooltip/init.ahk`, has no mutant.
- 17 mutants are open: 16 have a test written after the last run, 1 met no verdict.
  `core-windows-b.survivors.tsv` lists them, with the placeholders of the
  configuration in the `file` column.
- The equivalents added last (43 in `logger.ahk`, commit 0e5de398) were reasoned
  from the code. The runs were bounded, so these mutants did not meet every test.

## Command

One folder, bounded, while tests are being written:

    node tools/mutation/run.cjs tools/mutation/modules/core-windows.mutation.json \
      --file='<windows driver>/core/<folder>/**' --quick --workers=4 \
      --mutant-budget=10 --report=<folder>.json

The final run of a folder drops `--mutant-budget` and adds `--check-equivalents`.

## How these figures were obtained

Two runs are crossed, on the same sources:

- at 45243a8c, 20 s a mutant, judged by `tests/unit/core/**` only: 0 survivor,
  117 not judged;
- at 173efcd2, 10 s a mutant, judged by the whole unit suite: 0 survivor, 286 not
  judged, most of them killed in the first run.

A kill counts whichever run gave it. The tests of 0e5de398 came after both.

## Next steps

1. Run the logger folder again: it says whether the 16 new tests kill their mutants.
2. Judge `network`, then `ui/engine`, `ui/adapters` and `ui/ui`.
3. Run each folder without budget and with `--check-equivalents`.

## Decisions taken

- Shipped code removed: `CaretGeomMemory.Order` only (8f2e8b9e). The one owner of that
  class hands the learned source to the UIA worker, which orders the sources itself.
- No guard of data, privacy or typing was removed.
- No product bug was found in these five folders.
- An equivalent that stands beside a look-alike names its place with `occurrence`.

## Pitfalls

- A file nearly every test loads (`logger.ahk`, `crypto.ahk`) is slow to judge: a
  survivor of the near tests meets thousands of others. To write tests, use a private
  copy of the configuration whose `tests` hold only the folder's own tests. Its kills
  are real; its survivors still need the whole suite.
- Give that private configuration its own cache. Sharing the main one let a bounded
  survivor replace a kill.
- A background command stops after two hours: detach a long run (`setsid nohup`).
- Do not measure while a push runs its gates.
- After stopping a run, end the Wine processes it leaves, then delete its folder under
  `~/.cache/ergopti-wine/sessions`, or the next run fails.
- The Windows gate of a push stops at 900 s, names the files it left out and still says
  `pass`: read the line `The time budget left`, and run those files by hand.
- Search the tests as well as the shipped code before removing a function, with no cut
  in the output: 8f2e8b9e broke a test that way, repaired in 2b4b12bd.
- `push-verdict.cjs` fails with `ENOBUFS` when the patches of a range pass 256 MB, as on
  the first push of a long branch. Not repaired.
- `tools/data/check-scans.json` conflicts at each merge: keep our record, add what the
  other side added, then run `npm run test:check-scans`, which names what is missing.
  Paths there use the manifest's placeholders.
- `test_build_submenu.ahk` (AI menu) went red once under load and passed alone; it was
  handed to another lot.

## Work left outside this branch

- `dev` at 80fe7b48 (about 5,000 renames) is not merged. Merge it with
  `git -c merge.directoryRenames=true -c merge.renameLimit=0 merge origin/dev`.
- Two faster tool files at f534da20 (`ahk-batch.cjs`, `ahk-compose.cjs`) are not here.

## Verdict cache

The `.mutation-cache` of this session is not pushed and goes with its machine: the next
run measures the coverage of the module again, which took about an hour.

## Scores

Dead: killed or timed out. New test: aimed at by a test the tool has not run yet.

| File                                                           | Mutants | Dead | Equivalent | Invalid | New test | Not judged |
| -------------------------------------------------------------- | ------- | ---- | ---------- | ------- | -------- | ---------- |
| `{ergoptia.windows}/core/crypto/crypto.ahk`                    | 989     | 964  | 25         | 0       | 0        | 0          |
| `{ergoptia.windows}/core/events/boot_clock.ahk`                | 328     | 315  | 13         | 0       | 0        | 0          |
| `{ergoptia.windows}/core/events/timer_scheduler.ahk`           | 602     | 571  | 29         | 2       | 0        | 0          |
| `{ergoptia.windows}/core/i18n/engine/i18n.ahk`                 | 203     | 193  | 10         | 0       | 0        | 0          |
| `{ergoptia.windows}/core/i18n/engine/locale.ahk`               | 415     | 390  | 25         | 0       | 0        | 0          |
| `{ergoptia.windows}/core/i18n/engine/product_names.ahk`        | 17      | 14   | 3          | 0       | 0        | 0          |
| `{ergoptia.windows}/core/logger/engine/boot_profiler.ahk`      | 318     | 298  | 20         | 0       | 0        | 0          |
| `{ergoptia.windows}/core/logger/engine/file_read_activity.ahk` | 79      | 72   | 5          | 1       | 1        | 0          |
| `{ergoptia.windows}/core/logger/engine/logger.ahk`             | 1843    | 1706 | 121        | 0       | 15       | 1          |
| `{ergoptia.windows}/core/logger/engine/perf_budget.ahk`        | 28      | 28   | 0          | 0       | 0        | 0          |
| `{ergoptia.windows}/core/logger/engine/tick_count.ahk`         | 93      | 93   | 0          | 0       | 0        | 0          |
| `{ergoptia.windows}/core/logger/engine/wall_clock.ahk`         | 162     | 141  | 21         | 0       | 0        | 0          |
| `{ergoptia.windows}/core/timing/engine/config.ahk`             | 40      | 39   | 1          | 0       | 0        | 0          |
| `{ergoptia.windows}/core/timing/engine/reload_timing.ahk`      | 66      | 66   | 0          | 0       | 0        | 0          |

### Never judged

| File                                                                | Mutants |
| ------------------------------------------------------------------- | ------- |
| `{ergoptia.windows}/core/network/adapters/failure_host.ahk`         | 500     |
| `{ergoptia.windows}/core/network/adapters/http_client.ahk`          | 2460    |
| `{ergoptia.windows}/core/network/adapters/info.ahk`                 | 348     |
| `{ergoptia.windows}/core/network/adapters/proxy_override.ahk`       | 294     |
| `{ergoptia.windows}/core/network/adapters/wifi_probe.ahk`           | 101     |
| `{ergoptia.windows}/core/network/engine/external_url_policy.ahk`    | 22      |
| `{ergoptia.windows}/core/network/proxy_override.ahk`                | 183     |
| `{ergoptia.windows}/core/ui/adapters/choice_question.ahk`           | 52      |
| `{ergoptia.windows}/core/ui/adapters/font_family.ahk`               | 70      |
| `{ergoptia.windows}/core/ui/adapters/graphics_renderer.ahk`         | 448     |
| `{ergoptia.windows}/core/ui/adapters/native_folder_picker.ahk`      | 128     |
| `{ergoptia.windows}/core/ui/adapters/native_number.ahk`             | 13      |
| `{ergoptia.windows}/core/ui/adapters/native_text.ahk`               | 65      |
| `{ergoptia.windows}/core/ui/adapters/notice_banner.ahk`             | 96      |
| `{ergoptia.windows}/core/ui/adapters/page_background.ahk`           | 92      |
| `{ergoptia.windows}/core/ui/adapters/terminal_output_custody.ahk`   | 1948    |
| `{ergoptia.windows}/core/ui/adapters/terminal_output_preview.ahk`   | 266     |
| `{ergoptia.windows}/core/ui/adapters/terminal_output_sendinput.ahk` | 157     |
| `{ergoptia.windows}/core/ui/adapters/tooltip_renderer.ahk`          | 140     |
| `{ergoptia.windows}/core/ui/adapters/webview_profiles.ahk`          | 252     |
| `{ergoptia.windows}/core/ui/engine/caret_geometry.ahk`              | 226     |
| `{ergoptia.windows}/core/ui/engine/font_scale.ahk`                  | 37      |
| `{ergoptia.windows}/core/ui/engine/native_dialogs.ahk`              | 33      |
| `{ergoptia.windows}/core/ui/engine/native_folder_picker.ahk`        | 301     |
| `{ergoptia.windows}/core/ui/engine/style.ahk`                       | 433     |
| `{ergoptia.windows}/core/ui/engine/webview/availability.ahk`        | 71      |
| `{ergoptia.windows}/core/ui/engine/webview/browser_warmup.ahk`      | 241     |
| `{ergoptia.windows}/core/ui/engine/webview/reading_preferences.ahk` | 150     |
| `{ergoptia.windows}/core/ui/engine/webview/script.ahk`              | 42      |
| `{ergoptia.windows}/core/ui/engine/webview/utils.ahk`               | 869     |
| `{ergoptia.windows}/core/ui/engine/window_utils.ahk`                | 91      |
| `{ergoptia.windows}/core/ui/ui/editors.ahk`                         | 656     |
| `{ergoptia.windows}/core/ui/ui/spotlight/init.ahk`                  | 177     |
| `{ergoptia.windows}/core/ui/ui/spotlight/ownership.ahk`             | 789     |
| `{ergoptia.windows}/core/ui/ui/tooltip/border_gdi_ownership.ahk`    | 284     |
| `{ergoptia.windows}/core/ui/ui/tooltip/caret_follow.ahk`            | 114     |
| `{ergoptia.windows}/core/ui/ui/tooltip/core.ahk`                    | 736     |
| `{ergoptia.windows}/core/ui/ui/tooltip/helpers.ahk`                 | 2816    |
| `{ergoptia.windows}/core/ui/ui/tooltip/init.ahk`                    | 0       |
| `{ergoptia.windows}/core/ui/ui/tooltip/llm.ahk`                     | 2191    |
| `{ergoptia.windows}/core/ui/ui/tooltip/measure_gdi_ownership.ahk`   | 219     |
| `{ergoptia.windows}/core/ui/ui/tooltip/position_receipt.ahk`        | 201     |
| `{ergoptia.windows}/core/ui/ui/tooltip/position_refinement.ahk`     | 361     |
| `{ergoptia.windows}/core/ui/ui/tooltip/tooltip_llm.ahk`             | 39      |
