# Mutation lot core-shared: handover

Closed on `mutation/core-shared-fin`. Scope: `common/core/{crypto,fs,i18n,lifecycle,logger,network,timing,ui}`
(Lua; the process and clipboard parts belong to other lots). Lanes `linux` and
`macos`, configuration `tools/mutation/modules/core-shared.mutation.json`.

    node tools/mutation/run.cjs tools/mutation/modules/core-shared.mutation.json --workers=4 --check-equivalents --report=report.json

## State

- Last complete run, listed equivalents judged too, 2026-12-29: 13,920 mutants, 13,498
  killed, 26 timeouts, 395 equivalent, 1 invalid, 0 alive.
- Every equivalent names one mutant and has its own reason. Those split from a broad
  entry or added on this branch were read by a second reader told to refute them. There is no survivor list.
- The broad entries of `core-macos`, `core-linux` and `core-text-b` were split on the
  same branch. Their last complete runs, on the same day: `core-linux` 100 % of
  28,000 mutants, `core-text-b` 100 % of 9,029; `core-macos` has its own page.

## Last pass (30 December)

Until 29 December the tool did not list the statements that share a line in Lua. Only those
new mutants were judged here ([statement-hole.md](statement-hole.md)); every other verdict of
this page is kept. « Killed before » includes the few that ran out of time. No configuration below holds a broad equivalent.

| Configuration   | New | Killed before | Killed by a new test | Equivalent |
| --------------- | --- | ------------- | -------------------- | ---------- |
| `core-shared`   | 28  | 28            | 0                    | 0          |
| `core-text-a`   | 2   | 2             | 0                    | 0          |
| `core-text-b`   | 1   | 1             | 0                    | 0          |
| `core-linux`    | 145 | 138           | 7                    | 0          |
| `linux-process` | 34  | 33            | 1                    | 0          |

The new tests hold: the last owner a shutdown waits for is named at once; a pipe another actor
is closing keeps its request owned; a fault of a file curl reads is logged; the page of a
session window passes its messages, close and reset on; a closed paste report claims no later paste.

## The TOML readers (30 December, `mutation/core-text-lua-fin`)

`core/text/engine/toml_codec/` was judged whole again, on both systems, equivalents included:

    node tools/mutation/run.cjs tools/mutation/modules/core-text-b.mutation.json --file="**/toml_codec/*.lua" --check-equivalents --report=report.json

- 100 % of 7,946 mutants: 7,820 killed, 65 timeouts, 61 equivalent, 0 alive. Judged whole in one run,
  every kill confirmed by the tool. An earlier run with `nearest-killers.cjs` confirmed none of its
  kills, and is not counted: that helper went past the tool's second run.
- The other files of `core-text-b`: a kill given by one of the 22 tests that fail beside themselves
  ([list](https://github.com/adrienm7/ergopti/blob/mutation/diagnostics-menu-lua-fin/docs/plans/mutation-lots/diagnostics-menu-lua-fin.md))
  was in doubt. The 209 mutants these tests reach were judged again: 206 killed, 2 timeouts,
  1 equivalent, 0 alive. The other 987 keep their verdicts.
- `damaged_line.lua` and the numbers of the damaged lines were only tested from the hotstring
  package, outside this configuration: `damaged_lines_contract.lua` now states them here.
- Repaired: a bare value such as `x = a[` ends with its line in every reader, Windows included
  (`broken_line_vectors.json`); the tables of an array of quoted name, `[["a"]]`, are never
  rewritten by their path (`array_owned_vectors.json`).
- One function, `open_value` of `record_scanner.lua`, says what a value leaves open. The
  decoder, the scanner and the hotstring reader all ask it: never write that rule again beside it.
- A second reader compared the readers over 406,489 generated texts: no disagreement is left on a
  text the decoder accepts, except a form feed around a header name. The scanner then names no
  table, so a cleanup refuses the file, as `cleanup_roots_contract.lua` requires.

To try on a real machine: write `x = a[` in a section of `config.toml`, change a setting from the
menu, and see that the line stays and the change is saved (all three systems).

Same family, in files of other lots, not repaired:

- `macos/core/text/engine/toml/record_editor.lua` (`scan_table`) counts the bracket of a bare value.
- `windows/settings/engine/migration/migrate_records.ahk` (`_ConfigMigrateRecordScan`) counts it
  too, and knows an array of tables by its plain name only (`Owner.Bare`).
- `windows/hotstrings/engine/catalogue/personal_toml_preservation.ahk` reads such a value again
  with the lexer, which refuses it, when its row is deleted from the editor.

## Doubtful kills judged again (30 December)

22 test files can fail beside others ([diagnostics-menu-lua-fin.md](diagnostics-menu-lua-fin.md),
« Tests that fail beside themselves »), so an old kill that rests on one could be false. The
mutants those tests reach were judged again without any kept verdict, on `5e29da56ab`; each
kill was confirmed by a second run. No kill fell: no new test, no new equivalent.

| Judged again                                  | Mutants |
| --------------------------------------------- | ------- |
| Killed in the first run                       | 1,295   |
| Killed once every Linux test could judge them | 295     |
| Listed equivalents, alive again               | 37      |
| Kills that fell                               | 0       |
| Total                                         | 1,627   |

- The 295 are no gap: only a macOS test of the list reaches them, so the first run left the
  Linux lane out, and a Linux test outside the list kills each of them.
- Four kills still rest on a test of the list, `test_webview_pages_carry_their_strings.lua`
  (`i18n_seed.lua`, `reading_font.lua`, `reading_spacing.lua`). By hand on an idle machine:
  red five times out of five with each mutant, green five times out of five without.
- The other mutants were not judged again: no test of the list reaches them.

## Decisions taken

- No guard in safety, privacy, history, capture, update or write code leaves the
  code because no test reaches it (parent's rule).
- Removed as unread or unreachable: unused settlement state of
  `timing/engine/owned_timer_slots.lua`, an unused local in the UTF-8 shim, two
  no-op lines of the logger, one unreachable branch of the log export scrub.
- The log export table is generated: a test compares it with `log_export.toml`
  instead of excluding it from the mutate list.

## Pitfalls

- Each folder is judged by its own test folder, plus the few tests of it that live
  elsewhere (paths, timer slots, app switcher). A run takes about an hour; without
  the `tests` filters the logger alone took tens of hours, every test loading it. A mutant
  alive under the filter may be killed by a test outside it: look before writing one.
- In a filter, `{ai}` is the shared source folder; the tests of the AI package are under
  `{ai.package}/tests/`.
- A child process is not seen by the coverage: `test_host_zone.lua` reads the zone in
  one, so it also reads it in the runner's own process.
- Verdicts can waver. Apply the mutant by hand before removing an entry a run calls
  stale.
- Any change of a JSON, TOML or TSV file of the checkout has all the coverage measured
  again: group them.
- Mutation offsets count UTF-16 units, not bytes.
- The receipt tests live in `macos/tests/unit/core/lifecycle/engine/receipts/`:
  the parent folder is at its entry limit.

## Seen, not fixed

- `toml_codec/inline_updates.lua` compares undecoded names for the `llm` and
  `shortcuts` settings. A file with both `[llm."x y"]` and a header whose name holds the
  quotes themselves gives the second one's table for the first. No setting of the driver
  has such a name.
- `toml_codec/reader.lua` accepts a hotstring entry whose brackets close out of order
  and reads a member after them, even inside a comment. `crossing_lines_contract.lua`
  fixes what it does today.
- `resume_after_teardown_boundary` of the macOS termination coordinator writes a
  warning outside any protection: a logger that raises there would stop the resume.

## Scores

| File (under `{ergoptia.shared}/core/`)                      | Mutants | Killed | Equivalent | Timeout | Invalid | Alive |
| ----------------------------------------------------------- | ------- | ------ | ---------- | ------- | ------- | ----- |
| `crypto/engine/os_random.lua`                               | 48      | 48     | 0          | 0       | 0       | 0     |
| `crypto/engine/random_source.lua`                           | 14      | 14     | 0          | 0       | 0       | 0     |
| `crypto/engine/rsa_pkcs1.lua`                               | 646     | 619    | 23         | 4       | 0       | 0     |
| `crypto/engine/sha256.lua`                                  | 247     | 242    | 5          | 0       | 0       | 0     |
| `fs/engine/app_dirs.lua`                                    | 64      | 64     | 0          | 0       | 0       | 0     |
| `fs/engine/app_folder_name.lua`                             | 13      | 13     | 0          | 0       | 0       | 0     |
| `fs/engine/file_head.lua`                                   | 22      | 22     | 0          | 0       | 0       | 0     |
| `fs/engine/file_selection.lua`                              | 216     | 206    | 2          | 8       | 0       | 0     |
| `fs/engine/module_source_directory.lua`                     | 65      | 65     | 0          | 0       | 0       | 0     |
| `fs/engine/module_source_identity.lua`                      | 118     | 118    | 0          | 0       | 0       | 0     |
| `fs/engine/native_path.lua`                                 | 59      | 59     | 0          | 0       | 0       | 0     |
| `fs/engine/ports.lua`                                       | 76      | 75     | 1          | 0       | 0       | 0     |
| `fs/engine/shared_json.lua`                                 | 50      | 50     | 0          | 0       | 0       | 0     |
| `fs/engine/sqlite/event_id_policy.lua`                      | 6       | 6      | 0          | 0       | 0       | 0     |
| `fs/engine/sqlite/literal.lua`                              | 69      | 66     | 1          | 2       | 0       | 0     |
| `fs/engine/storage_owned.lua`                               | 456     | 447    | 9          | 0       | 0       | 0     |
| `fs/engine/whole_file.lua`                                  | 62      | 62     | 0          | 0       | 0       | 0     |
| `fs/engine/zip_writer.lua`                                  | 233     | 229    | 4          | 0       | 0       | 0     |
| `i18n/engine/core.lua`                                      | 262     | 261    | 1          | 0       | 0       | 0     |
| `i18n/engine/label_value.lua`                               | 29      | 29     | 0          | 0       | 0       | 0     |
| `i18n/engine/product_names.lua`                             | 25      | 22     | 3          | 0       | 0       | 0     |
| `i18n/engine/scope.lua`                                     | 32      | 32     | 0          | 0       | 0       | 0     |
| `lifecycle/engine/compat/base64.lua`                        | 159     | 146    | 13         | 0       | 0       | 0     |
| `lifecycle/engine/compat/utf8.lua`                          | 427     | 418    | 5          | 4       | 0       | 0     |
| `lifecycle/engine/core/managed_ollama_cleanup_receipt.lua`  | 375     | 367    | 8          | 0       | 0       | 0     |
| `lifecycle/engine/core/managed_ollama_daemon_lifecycle.lua` | 203     | 201    | 2          | 0       | 0       | 0     |
| `lifecycle/engine/core/managed_ollama_daemon_receipt.lua`   | 367     | 361    | 6          | 0       | 0       | 0     |
| `lifecycle/engine/core/managed_ollama_pull_receipt.lua`     | 165     | 162    | 3          | 0       | 0       | 0     |
| `lifecycle/engine/core/managed_python_locator.lua`          | 3       | 3      | 0          | 0       | 0       | 0     |
| `lifecycle/engine/core/native_pty_receipt.lua`              | 128     | 124    | 4          | 0       | 0       | 0     |
| `lifecycle/engine/core/ollama_runtime_choice.lua`           | 150     | 150    | 0          | 0       | 0       | 0     |
| `lifecycle/engine/dev_source_root.lua`                      | 31      | 31     | 0          | 0       | 0       | 0     |
| `lifecycle/engine/entry_guard.lua`                          | 40      | 39     | 1          | 0       | 0       | 0     |
| `lifecycle/engine/facade_capture.lua`                       | 27      | 27     | 0          | 0       | 0       | 0     |
| `lifecycle/engine/init_guard.lua`                           | 6       | 6      | 0          | 0       | 0       | 0     |
| `lifecycle/engine/native_worker_owner.lua`                  | 428     | 403    | 25         | 0       | 0       | 0     |
| `lifecycle/engine/reload/gate.lua`                          | 179     | 174    | 5          | 0       | 0       | 0     |
| `lifecycle/engine/shutdown/quit_admission.lua`              | 179     | 176    | 3          | 0       | 0       | 0     |
| `lifecycle/engine/shutdown/quit_confirmation.lua`           | 59      | 59     | 0          | 0       | 0       | 0     |
| `logger/engine/followed_config_dir.lua`                     | 17      | 17     | 0          | 0       | 0       | 0     |
| `logger/engine/init.lua`                                    | 515     | 474    | 41         | 0       | 0       | 0     |
| `logger/engine/level_setting.lua`                           | 77      | 77     | 0          | 0       | 0       | 0     |
| `logger/engine/log_export.lua`                              | 190     | 183    | 7          | 0       | 0       | 0     |
| `logger/engine/log_export_data.lua`                         | 142     | 142    | 0          | 0       | 0       | 0     |
| `logger/engine/perf_budget.lua`                             | 85      | 85     | 0          | 0       | 0       | 0     |
| `logger/engine/shim.lua`                                    | 24      | 24     | 0          | 0       | 0       | 0     |
| `network/engine/download_retry.lua`                         | 104     | 104    | 0          | 0       | 0       | 0     |
| `network/engine/failure.lua`                                | 267     | 267    | 0          | 0       | 0       | 0     |
| `network/engine/field_check_network.lua`                    | 241     | 240    | 1          | 0       | 0       | 0     |
| `network/engine/http_headers.lua`                           | 75      | 74     | 1          | 0       | 0       | 0     |
| `network/engine/http_redirect.lua`                          | 493     | 471    | 22         | 0       | 0       | 0     |
| `network/engine/pac_check.lua`                              | 325     | 315    | 8          | 2       | 0       | 0     |
| `network/engine/proxy_auth_relay_core.lua`                  | 282     | 281    | 1          | 0       | 0       | 0     |
| `network/engine/proxy_override.lua`                         | 120     | 119    | 0          | 0       | 1       | 0     |
| `network/engine/proxy_policy_core.lua`                      | 721     | 703    | 18         | 0       | 0       | 0     |
| `network/engine/route_plan.lua`                             | 184     | 183    | 1          | 0       | 0       | 0     |
| `timing/engine/owned_timer_slots.lua`                       | 280     | 262    | 18         | 0       | 0       | 0     |
| `timing/engine/timings_core.lua`                            | 70      | 70     | 0          | 0       | 0       | 0     |
| `timing/host_zone.lua`                                      | 4       | 4      | 0          | 0       | 0       | 0     |
| `ui/engine/color_hex.lua`                                   | 56      | 55     | 1          | 0       | 0       | 0     |
| `ui/engine/cursor_window_policy.lua`                        | 536     | 474    | 62         | 0       | 0       | 0     |
| `ui/engine/editor_session.lua`                              | 77      | 77     | 0          | 0       | 0       | 0     |
| `ui/engine/error_dialog_core.lua`                           | 146     | 146    | 0          | 0       | 0       | 0     |
| `ui/engine/native_app_switcher_owner.lua`                   | 509     | 488    | 21         | 0       | 0       | 0     |
| `ui/engine/native_theme_data.lua`                           | 47      | 47     | 0          | 0       | 0       | 0     |
| `ui/engine/tooltip/caret.lua`                               | 164     | 164    | 0          | 0       | 0       | 0     |
| `ui/engine/tooltip/constant_keys.lua`                       | 37      | 37     | 0          | 0       | 0       | 0     |
| `ui/engine/tooltip/draw_throttle.lua`                       | 10      | 10     | 0          | 0       | 0       | 0     |
| `ui/engine/tooltip/layout.lua`                              | 62      | 62     | 0          | 0       | 0       | 0     |
| `ui/engine/tooltip/llm_line.lua`                            | 210     | 206    | 4          | 0       | 0       | 0     |
| `ui/engine/tooltip/tint.lua`                                | 120     | 115    | 5          | 0       | 0       | 0     |
| `ui/engine/webview/document_csp.lua`                        | 85      | 76     | 3          | 6       | 0       | 0     |
| `ui/engine/webview/document_lease.lua`                      | 469     | 459    | 10         | 0       | 0       | 0     |
| `ui/engine/webview/i18n_seed.lua`                           | 46      | 46     | 0          | 0       | 0       | 0     |
| `ui/engine/webview/presentation.lua`                        | 952     | 916    | 36         | 0       | 0       | 0     |
| `ui/engine/webview/reading_font.lua`                        | 1       | 1      | 0          | 0       | 0       | 0     |
| `ui/engine/webview/reading_preferences.lua`                 | 192     | 187    | 5          | 0       | 0       | 0     |
| `ui/engine/webview/reading_spacing.lua`                     | 1       | 1      | 0          | 0       | 0       | 0     |
| `ui/engine/window_titles.lua`                               | 246     | 240    | 6          | 0       | 0       | 0     |
