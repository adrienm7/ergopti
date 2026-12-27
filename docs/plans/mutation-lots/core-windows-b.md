# Mutation lot core-windows-b: handover

Branch `mutation/core-windows-b-end`. Scope: `{ergoptia.windows}/core/` in the folders
`crypto`, `events`, `i18n`, `timing`, `logger`, `network` and `ui`. The other core
folders belong to `mutation/core-windows`. Lane `windows`, configuration
`tools/mutation/modules/core-windows.mutation.json`, shared with that branch.

## Work of 27 December

Branch `mutation/core-windows-b-end`, from `dev` at 0e16aa80. Stopped because the quota ran out,
before the official run. **There is no official score.**

- **Tests.** The 44 files of `network` and `ui` have their tests, and the 17 open mutants of
  `logger` a test each, or two entries. In the private runs of the writers, limited to the near
  tests, no mutant was left alive but the listed equivalents; 28 of `ui/ui/tooltip` were left to
  the official run.
- **Equivalents.** Those of `network`, `ui` and `logger` were read a second time by someone who had
  not proposed them, who tried to tell each mutant apart; those of `crypto`, `events`, `i18n` and
  `timing` were not. `core-windows.mutation.json` holds 732 entries for these seven folders; each
  names one mutant.
- **Bugs repaired.** `logger.ahk`: an undo emptied the log when the position of the file could not
  be read, and the refusal of a path in use was not recorded. `webview/utils.ahk`: a window closed
  while its page was being created, then asked for again, did not open. The terminal output, which
  nothing calls (see `TODO.md`), let a value thrown that is no error escape.
- **Seen, not repaired.** Three tests of the TOML engine are red, here and on 0e16aa80:
  `test_config_file_steps`, `test_toml_canonical_steps`, `test_toml_editing_steps`.

### To resume

1.  Take the tool as repaired at 56288bac93 or later (`tools/mutation/*.cjs`, not `modules/`): before
    it one red run was enough for a kill, tests could be left out, and survivors could be false.
2.  One run for the seven folders measures the coverage once (about half an hour), then judges about
    23,600 mutants. It resumes from `.mutation-cache/`:

        node tools/mutation/run.cjs tools/mutation/modules/core-windows.mutation.json \
          --file='apps/ergoptia/src/windows/core/{crypto,events,i18n,timing,logger,network,ui}/**/*.ahk' \
          --check-equivalents --workers=4 --report=core-windows-b.json

3.  Judge what is alive. Expect the mutants of the 32 entries below: each entry named several
    mutants, which can hide a survivor, so they left the list. For each place, write a test, or an
    entry with its `occurrence`.
4.  Remove this page, its TSV (written before these tests) and its line in the README.

Four test folders are full (40 entries): `core/network/adapters`, `core/ui/tooltip`,
`core/ui/webview`, `core/ui/windows`. New files go in their subfolders.

| File under `core/`                     | Source line                                                                  | Change                                               | Mutants |
| -------------------------------------- | ---------------------------------------------------------------------------- | ---------------------------------------------------- | ------- |
| `crypto/crypto.ahk`                    | `Discarded := 0, ObjectLength := 0, DigestLength := 0`                       | `0` → `1`                                            | 3       |
| `crypto/crypto.ahk`                    | `DllCall("RtlMoveMemory", "Ptr", ivWork.Ptr, "Ptr", ivBuf.Ptr, "UPtr...`     | `DllCall("RtlMoveMemory", "Ptr", ivWor...` → removed | 2       |
| `crypto/crypto.ahk`                    | `if (required <= 0)`                                                         | `0` → `1`                                            | 2       |
| `crypto/crypto.ahk`                    | `objLen := 0, discarded := 0`                                                | `0` → `1`                                            | 2       |
| `crypto/crypto.ahk`                    | `required := 0`                                                              | `0` → `1`                                            | 2       |
| `events/boot_clock.ahk`                | `Creation := Buffer(8, 0), Unused := Buffer(8, 0), Now := Buffer(8, 0)`      | `0` → `1`                                            | 3       |
| `events/timer_scheduler.ahk`           | `Failure := 0, CleanupFailure := 0`                                          | `0` → `1`                                            | 2       |
| `events/timer_scheduler.ahk`           | `Failure := 0, RollbackFailure := 0`                                         | `0` → `1`                                            | 2       |
| `events/timer_scheduler.ahk`           | `Handle := Map("Fn", 0, "Interval", 0, "Fired", false,`                      | `0` → `1`                                            | 4       |
| `events/timer_scheduler.ahk`           | `PreviousCritical := Critical("On")`                                         | `"On"` → `""`                                        | 5       |
| `events/timer_scheduler.ahk`           | `if BoundHandle.Get("Priority", 0) == 0`                                     | `0` → `1`                                            | 2       |
| `events/timer_scheduler.ahk`           | `if IsObject(Failure)`                                                       | `IsObject(Failure)` → `(true)`                       | 3       |
| `i18n/engine/i18n.ahk`                 | `I18nSetLocale(Code, WriterFn := 0, NotifyFn := 0, TimerFn := 0) {`          | `0` → `1`                                            | 3       |
| `i18n/engine/locale.ahk`               | `if !_I18nCacheLoaded`                                                       | `!_I18nCacheLoaded` → `(true)`                       | 4       |
| `i18n/engine/locale.ahk`               | `if (StrLen(RawJson) && Ord(SubStr(RawJson, 1, 1)) = 0xFEFF)`                | `1` → `2`                                            | 2       |
| `i18n/engine/locale.ahk`               | `return FileGetTime(TsvPath, "M") > FileGetTime(JsonPath, "M")`              | `"M"` → `""`                                         | 2       |
| `i18n/engine/locale.ahk`               | `\|\| !IsSet(_I18nCacheEnLoaded) \|\| !IsSet(_I18nCacheFr)`                  | `\|\|` → `&&`                                        | 2       |
| `i18n/engine/locale.ahk`               | `\|\| !IsSet(_I18nFallbacksWarmed) \|\| !IsSet(_I18nCacheEn)`                | `\|\|` → `&&`                                        | 2       |
| `logger/engine/logger.ahk`             | `FirstStamp: "", LastStamp: "", LastBody: ""}`                               | `""` → `"mutated"`                                   | 3       |
| `logger/engine/logger.ahk`             | `FlushFn := 0, TruncateFn := 0, WriteFn := 0, SourceRecords := 0, Ma...`     | `0` → `1`                                            | 5       |
| `logger/engine/logger.ahk`             | `Key := Level . Chr(31) . Tag . Chr(31) . Text`                              | `31` → `32`                                          | 2       |
| `logger/engine/logger.ahk`             | `PreviousCritical := Critical("On")`                                         | `"On"` → `""`                                        | 16      |
| `logger/engine/logger.ahk`             | `PreviousCritical := Critical("On")`                                         | `PreviousCritical := Critical("On")` → removed       | 16      |
| `logger/engine/logger.ahk`             | `_LoggerRepeatForget()`                                                      | `_LoggerRepeatForget()` → removed                    | 2       |
| `logger/engine/logger.ahk`             | `if _LOGGER_TEST_SINK != 0 {`                                                | `0` → `1`                                            | 4       |
| `logger/engine/logger.ahk`             | `if _LOGGER_TEST_SINK != 0 {`                                                | `_LOGGER_TEST_SINK != 0` → `(true)`                  | 4       |
| `logger/engine/logger.ahk`             | `0, 0, 0, 0, 0, MaxBytes)`                                                   | `0` → `1`                                            | 5       |
| `network/adapters/failure_host.ahk`    | `Cause := Report.Get("cause", ""), Key := Report.Get("message_key", ...`     | `""` → `"mutated"`                                   | 3       |
| `network/adapters/failure_host.ahk`    | `if !(Action is Map) \|\| !(Action.Get("id", 0) is String) \|\| !(Action...` | `0` → `1`                                            | 2       |
| `network/adapters/failure_host.ahk`    | `if !(Report is Map) \|\| !(Report.Get("actions", 0) is Array)`              | `0` → `1`                                            | 2       |
| `network/adapters/proxy_override.ahk`  | `\|\| !(Data.Get("storage_key", 0) is String) \|\| !(Data.Get("direct", ...` | `0` → `1`                                            | 2       |
| `logger/engine/file_read_activity.ahk` | `PreviousCritical := Critical("On")`                                         | `"On"` → `""`                                        | 4       |

## State before 27 December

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

## Decisions taken

- Shipped code removed: `CaretGeomMemory.Order` only (8f2e8b9e). The one owner of that
  class hands the learned source to the UIA worker, which orders the sources itself.
- No guard of data, privacy or typing was removed.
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
