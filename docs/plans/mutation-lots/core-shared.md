# Mutation lot core-shared: handover

Branch `mutation/core-shared`. Scope: `_shared/core/{crypto,fs,i18n,lifecycle,logger,network,timing,ui}`
(Lua; the process and clipboard parts belong to other lots). Lanes `linux` and
`macos`, configuration `tools/mutation/modules/core-shared.mutation.json`.

Exact command, from the repository root:

    node tools/mutation/run.cjs tools/mutation/modules/core-shared.mutation.json --workers=3 --report=report.json

## State

Every folder was measured and its survivors treated. No file in scope is left
unmeasured.

- Confirmed by a full re-run with the committed equivalences, no stale entry:
  `crypto`, `i18n`, `timing`, `network`.
- `logger`: re-run twice; the last leftovers were recorded after it (see the
  second pitfall).
- `fs`, `lifecycle`: treated after their only run and **not re-run**. The
  mutants their new tests target were applied by hand against those tests; the
  equivalences were judged by reading the code.
- `ui`: re-run over all 3966 mutants (3808 killed, 151 equivalent, 5 timeout,
  no unlisted survivor): the only 2 left alive were one mis-escaped entry, fixed
  afterwards and not run again.

`core-shared.survivors.tsv` lists every recorded equivalence
(`equivalent-recorded`, proof in the configuration), the mutants of a run older
than the tests that killed them (`killed-by-later-test`) and any `survived`
(open) one.

## Not on this branch

The merge of `origin/dev` is not pushed: the pre-push mount gate judges two of
dev's own published commits again over `<remote head>..HEAD` and refuses the
push. It was not bypassed or changed; the integrator has the report.

## Decisions taken

- No guard in safety, privacy, history, capture, update or write code leaves the
  code because no test reaches it (parent's rule).
- Removed as unread or unreachable: unused settlement state of
  `timing/engine/owned_timer_slots.lua`, an unused local in the UTF-8 shim, two
  no-op lines of the logger, one unreachable branch of the log export scrub.
- The log export table is generated: a test compares it with `log_export.toml`
  instead of excluding it from the mutate list.

## Pitfalls

- A full run of `logger` takes tens of hours: almost every test loads it. Add a
  `tests` filter to the targets of a **local copy** of the configuration
  (`**/logger/**`, `**/test_*logger*.lua`, `**/test_log*.lua`, `**/*_log*.lua`):
  a kill under the filter is a kill, only survivors need a wider look. The same
  applies to `lifecycle`, `ui` and `fs`. The committed configuration has none.
- Verdicts can waver while several runs share the machine: one re-run reported
  `logger` mutants as killed by three test files that pass by hand with the
  mutant applied. Re-run alone before removing an entry as stale.
- The kit's `survivors.py` picks the latest digest by cache file order and can
  list mutants of an older source; order the cache files by modification time.
- Mutation offsets count UTF-16 units, not bytes.
- The receipt tests live in `macos/tests/unit/core/lifecycle/engine/receipts/`:
  the parent folder is at its entry limit.

## Product work left

None found. One privacy bug was fixed earlier on this branch (`2a7a8fd1a`).

## Verdict cache

The `.mutation-cache` of this session is not pushed.

## Scores

"Survived then" counts what that run left alive; for the older runs those are
since killed or recorded.

| File (under `{ergoptia.shared}/core/`)            | Mutants | Killed | Equivalent | Survived then | Timeout | Run                                           |
| ------------------------------------------------- | ------- | ------ | ---------- | ------------- | ------- | --------------------------------------------- |
| `crypto/engine/os_random.lua`                     | 48      | 48     | 0          | 0             | 0       | full re-run                                   |
| `crypto/engine/random_source.lua`                 | 14      | 14     | 0          | 0             | 0       | full re-run                                   |
| `crypto/engine/rsa_pkcs1.lua`                     | 646     | 619    | 23         | 0             | 4       | full re-run                                   |
| `crypto/engine/sha256.lua`                        | 247     | 242    | 5          | 0             | 0       | full re-run                                   |
| `fs/engine/app_dirs.lua`                          | 64      | 64     | 0          | 0             | 0       | first run, before the later tests and entries |
| `fs/engine/app_folder_name.lua`                   | 13      | 13     | 0          | 0             | 0       | first run, before the later tests and entries |
| `fs/engine/file_head.lua`                         | 13      | 13     | 0          | 0             | 0       | first run, before the later tests and entries |
| `fs/engine/file_selection.lua`                    | 216     | 208    | 2          | 0             | 6       | first run, before the later tests and entries |
| `fs/engine/module_source_directory.lua`           | 65      | 65     | 0          | 0             | 0       | first run, before the later tests and entries |
| `fs/engine/module_source_identity.lua`            | 118     | 118    | 0          | 0             | 0       | first run, before the later tests and entries |
| `fs/engine/native_path.lua`                       | 59      | 59     | 0          | 0             | 0       | first run, before the later tests and entries |
| `fs/engine/ports.lua`                             | 76      | 75     | 0          | 1             | 0       | first run, before the later tests and entries |
| `fs/engine/shared_json.lua`                       | 50      | 50     | 0          | 0             | 0       | first run, before the later tests and entries |
| `fs/engine/sqlite/event_id_policy.lua`            | 6       | 6      | 0          | 0             | 0       | first run, before the later tests and entries |
| `fs/engine/sqlite/literal.lua`                    | 69      | 67     | 1          | 0             | 1       | first run, before the later tests and entries |
| `fs/engine/storage_owned.lua`                     | 456     | 447    | 3          | 6             | 0       | first run, before the later tests and entries |
| `fs/engine/zip_writer.lua`                        | 233     | 229    | 3          | 1             | 0       | first run, before the later tests and entries |
| `i18n/engine/core.lua`                            | 281     | 279    | 2          | 0             | 0       | full re-run                                   |
| `i18n/engine/label_value.lua`                     | 33      | 31     | 2          | 0             | 0       | full re-run                                   |
| `i18n/engine/product_names.lua`                   | 25      | 22     | 3          | 0             | 0       | full re-run                                   |
| `i18n/engine/scope.lua`                           | 32      | 32     | 0          | 0             | 0       | full re-run                                   |
| `lifecycle/engine/compat/base64.lua`              | 159     | 146    | 0          | 13            | 0       | first run, before the later tests and entries |
| `lifecycle/engine/compat/utf8.lua`                | 429     | 416    | 0          | 8             | 5       | first run, before the later tests and entries |
| `lifecycle/engine`                                | 375     | 352    | 0          | 23            | 0       | first run, before the later tests and entries |
| `lifecycle/engine`                                | 203     | 198    | 0          | 5             | 0       | first run, before the later tests and entries |
| `lifecycle/engine`                                | 367     | 351    | 0          | 16            | 0       | first run, before the later tests and entries |
| `lifecycle/engine`                                | 165     | 112    | 0          | 53            | 0       | first run, before the later tests and entries |
| `lifecycle/engine`                                | 3       | 3      | 0          | 0             | 0       | first run, before the later tests and entries |
| `lifecycle/engine`                                | 128     | 102    | 0          | 26            | 0       | first run, before the later tests and entries |
| `lifecycle/engine`                                | 150     | 150    | 0          | 0             | 0       | first run, before the later tests and entries |
| `lifecycle/engine/dev_source_root.lua`            | 31      | 28     | 0          | 3             | 0       | first run, before the later tests and entries |
| `lifecycle/engine/entry_guard.lua`                | 40      | 39     | 0          | 1             | 0       | first run, before the later tests and entries |
| `lifecycle/engine/facade_capture.lua`             | 27      | 27     | 0          | 0             | 0       | first run, before the later tests and entries |
| `lifecycle/engine/init_guard.lua`                 | 6       | 6      | 0          | 0             | 0       | first run, before the later tests and entries |
| `lifecycle/engine/native_worker_owner.lua`        | 428     | 397    | 0          | 31            | 0       | first run, before the later tests and entries |
| `lifecycle/engine/reload/gate.lua`                | 179     | 174    | 0          | 5             | 0       | first run, before the later tests and entries |
| `lifecycle/engine/shutdown/quit_admission.lua`    | 179     | 174    | 0          | 5             | 0       | first run, before the later tests and entries |
| `lifecycle/engine/shutdown/quit_confirmation.lua` | 59      | 59     | 0          | 0             | 0       | first run, before the later tests and entries |
| `logger/engine/followed_config_dir.lua`           | 17      | 17     | 0          | 0             | 0       | full re-run                                   |
| `logger/engine/init.lua`                          | 515     | 495    | 18         | 2             | 0       | full re-run                                   |
| `logger/engine/level_setting.lua`                 | 77      | 77     | 0          | 0             | 0       | full re-run                                   |
| `logger/engine/log_export.lua`                    | 190     | 183    | 7          | 0             | 0       | full re-run                                   |
| `logger/engine/log_export_data.lua`               | 142     | 142    | 0          | 0             | 0       | full re-run                                   |
| `logger/engine/perf_budget.lua`                   | 85      | 85     | 0          | 0             | 0       | full re-run                                   |
| `logger/engine/shim.lua`                          | 24      | 24     | 0          | 0             | 0       | full re-run                                   |
| `network/engine/download_retry.lua`               | 104     | 104    | 0          | 0             | 0       | full re-run                                   |
| `network/engine/failure.lua`                      | 267     | 267    | 0          | 0             | 0       | full re-run                                   |
| `network/engine/field_check_network.lua`          | 241     | 240    | 1          | 0             | 0       | full re-run                                   |
| `network/engine/http_headers.lua`                 | 75      | 74     | 1          | 0             | 0       | full re-run                                   |
| `network/engine/http_redirect.lua`                | 493     | 471    | 22         | 0             | 0       | full re-run                                   |
| `network/engine/pac_check.lua`                    | 325     | 315    | 8          | 0             | 2       | full re-run                                   |
| `network/engine/proxy_auth_relay_core.lua`        | 282     | 281    | 1          | 0             | 0       | full re-run                                   |
| `network/engine/proxy_override.lua`               | 120     | 119    | 0          | 0             | 0       | full re-run                                   |
| `network/engine/proxy_policy_core.lua`            | 721     | 703    | 18         | 0             | 0       | full re-run                                   |
| `network/engine/route_plan.lua`                   | 184     | 183    | 1          | 0             | 0       | full re-run                                   |
| `timing/engine/owned_timer_slots.lua`             | 280     | 259    | 21         | 0             | 0       | full re-run                                   |
| `timing/engine/timings_core.lua`                  | 70      | 70     | 0          | 0             | 0       | full re-run                                   |
| `timing/host_zone.lua`                            | 4       | 4      | 0          | 0             | 0       | full re-run                                   |
| `ui/engine/color_hex.lua`                         | 56      | 55     | 1          | 0             | 0       | full re-run                                   |
| `ui/engine/cursor_window_policy.lua`              | 536     | 474    | 62         | 0             | 0       | full re-run                                   |
| `ui/engine/editor_session.lua`                    | 77      | 77     | 0          | 0             | 0       | full re-run                                   |
| `ui/engine/error_dialog_core.lua`                 | 146     | 146    | 0          | 0             | 0       | full re-run                                   |
| `ui/engine/native_app_switcher_owner.lua`         | 509     | 488    | 21         | 0             | 0       | full re-run                                   |
| `ui/engine/native_theme_data.lua`                 | 47      | 47     | 0          | 0             | 0       | full re-run                                   |
| `ui/engine/tooltip/caret.lua`                     | 164     | 164    | 0          | 0             | 0       | full re-run                                   |
| `ui/engine/tooltip/constant_keys.lua`             | 37      | 37     | 0          | 0             | 0       | full re-run                                   |
| `ui/engine/tooltip/draw_throttle.lua`             | 10      | 10     | 0          | 0             | 0       | full re-run                                   |
| `ui/engine/tooltip/layout.lua`                    | 62      | 62     | 0          | 0             | 0       | full re-run                                   |
| `ui/engine/tooltip/llm_line.lua`                  | 210     | 206    | 4          | 0             | 0       | full re-run                                   |
| `ui/engine/tooltip/tint.lua`                      | 120     | 115    | 5          | 0             | 0       | full re-run                                   |
| `ui/engine/webview/document_csp.lua`              | 85      | 77     | 3          | 0             | 5       | full re-run                                   |
| `ui/engine/webview/document_lease.lua`            | 469     | 459    | 10         | 0             | 0       | full re-run                                   |
| `ui/engine/webview/i18n_seed.lua`                 | 46      | 46     | 0          | 0             | 0       | full re-run                                   |
| `ui/engine/webview/presentation.lua`              | 952     | 916    | 36         | 0             | 0       | full re-run                                   |
| `ui/engine/webview/reading_font.lua`              | 1       | 1      | 0          | 0             | 0       | full re-run                                   |
| `ui/engine/webview/reading_preferences.lua`       | 192     | 187    | 3          | 2             | 0       | full re-run                                   |
| `ui/engine/webview/reading_spacing.lua`           | 1       | 1      | 0          | 0             | 0       | full re-run                                   |
| `ui/engine/window_titles.lua`                     | 246     | 240    | 6          | 0             | 0       | full re-run                                   |
