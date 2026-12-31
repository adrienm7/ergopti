# Mutation lot: diagnostics-menu-lua-fin

The broad equivalents of the smaller Lua and Go lots: `diagnostics`, `menu`, `linux-install`, `keyviz`, `keyboard-lua`, `keyboard-linux` and `go`. Branch `mutation/diagnostics-menu-lua-fin`. Rules: [README.md](README.md).

An equivalent without `occurrence` covered every mutant that looked alike, so a real
survivor could hide behind it. Each is now split: one entry names one mutant, with its
own reason, read by a second reader told to refute it. What that reader refuted is
killed by a test or has a corrected reason. `broad-equivalents.cjs` lists none of the
seven configurations.

## Measures

Each is the whole configuration with `--check-equivalents`, as a normal user on Linux,
over the list of the repaired tool. The last run is with the tool that confirms its kills
and `--rejudge-doubtful`: it judged again every kept kill of the 22 tests listed below and
every time limit, and none of those mutants survives. The other kept kills come from one
failure that no second run confirmed.

| Configuration    | Mutants | State on 30 December 2026                                   |
| ---------------- | ------: | ----------------------------------------------------------- |
| `go`             |   3,321 | 100 % of those judged, exit 0; 148 are in macOS files       |
| `linux-install`  |   1,984 | 100 %, exit 0                                               |
| `keyviz`         |   7,202 | 100 %, exit 0                                               |
| `keyboard-linux` |   7,956 | 100 %, exit 0                                               |
| `keyboard-lua`   |   1,510 | 100 %, exit 0, for the files only this configuration covers |
| `menu`           |  22,360 | 100 %, exit 0                                               |
| `diagnostics`    |  30,927 | 100 %, exit 0                                               |

`keyboard-lua` is limited to the shared files since these runs: `keyboard-linux` judges all
11 Linux files, and `keyboard-macos-engine`, `keyboard-macos-adapters` and
`keyboard-macos-runtime` judge all 64 macOS files. After the two last repairs, the changed
files were judged again: `error_dialog.lua` and `global_actions_transaction.lua`, both 100 %.

## Bug fixed

- `fix(diagnostics): type no selftest key once the typing check has ended`: on macOS a
  key of the check could still be typed after its end. Windows and Linux have no such
  check.
- `fix(menu): refuse a factory reset asked while another one closes`: a reset asked from
  the "rolled back exactly" log line was overtaken and never settled. Nothing shipped asks
  one there. Linux and Windows have no such transaction.

## Seen, not fixed

- `modifier_custody.lua`: a key release queued while custody commits would wait for the next
  key edge, but nothing shipped can queue one there. The one writer (`uinput_writer.lua`)
  commits in memory and calls nothing back; only a test that replaces its commit gets there.
  The queue itself serves the forwarding callback and the open sessions, which drain it.
- The Node lane drops, without a word, a check registered with a glob whose script is
  no real path: the 44 test files of `keyviz` were ignored and its score read 24 %.
  They were measured with each file listed as its own check.
- Shared scratch files: the Lua lanes run a mutant on every worker at once, and 22 of
  781 test files that write to the temporary folder fail when run beside themselves
  (`test_toml_cache.lua`, `test_registry_cache.lua`, `test_sink.lua`…). The mutant under
  test was then called killed though no test saw it. Settled since: the tool gives each
  run a `TMPDIR` and confirms its kills, which covers 18 of them, and the four others
  have a scratch place of their own.

## To try on a real machine

- Go, 148 mutants on a Mac: `worker_darwin`, `listener_event_darwin`, `gssapi_stub` and
  `run_other`.
- The Go tests of Windows (`node tools/test/run-go-proxy-relay.cjs`), which passed under Wine
  only. The Windows CI runs them; they stand in for `secur32.dll`, so the real sign-in stays
  the matter of `test-windows-proxy-relay-e2e.cjs`.

## Windows files of Go

The Go lane judges them where Wine is: 98 mutants, 95 killed and three equivalents, none of
which Wine answers falsely. Without Wine they are "not judged on this system", as before.

## Tests that fail beside themselves

**Repaired on 31 December** (branch `mutation/doubtful_kills_macos`): both Lua runners give each process its own temporary
folder (`common/tests/lua/runner/temporary_folder.lua`), so no test shares a file with another process. Twelve copies of
each file below, run at once in one TMPDIR, are green. A 23rd unstable file had another cause, repaired too:
`packages/features/apps/tests/linux/unit/test_encryptor_handles.lua` listed its open files from a child that could look too
early (red 9 times out of 24 on unchanged code).

Four copies of each test file that writes to the temporary folder were run at once, on
30 December 2026. These went red, so a kill they gave before the tool confirmed its kills
is in doubt:

- `apps/ergoptia/src/macos/tests/meta/corpus/test_corpus_hotstrings_config_resolve.lua`
- `apps/ergoptia/src/macos/tests/unit/core/fs/adapters/storage/test_toml_cache.lua`
- `apps/ergoptia/src/macos/tests/unit/core/fs/adapters/storage/test_toml_cache_same_second_edit.lua`
- `apps/ergoptia/src/macos/tests/unit/core/lifecycle/engine/test_posix_backslash_source_paths.lua`
- `apps/ergoptia/src/macos/tests/unit/core/ui/ui_builder/test_asset_inlining_is_loud.lua`
- `apps/ergoptia/src/macos/tests/unit/core/ui/ui_builder/test_webview_pages_carry_their_strings.lua`
- `apps/ergoptia/src/macos/tests/unit/menu/ui/configuration/test_unused_keys_cleanup.lua`
- `apps/ergoptia/src/macos/tests/unit/settings/migration/test_registry_cache.lua`
- `apps/ergoptia/src/macos/tests/unit/settings/test_overrides_log_level.lua`
- `packages/features/hotstrings/tests/macos/unit/engine/catalogue/test_config.lua`
- `packages/features/keyboard/tests/macos/unit/engine/config/test_home_row_window.lua`
- `packages/features/keyboard/tests/macos/unit/engine/enable_transaction/test_keyboards_editor_facade.lua`
- `packages/features/shortcuts/tests/macos/unit/engine/physical/test_tap_keys_refusals.lua`
- `packages/services/metrics/tests/macos/unit/engine/storage/test_cache_survives_reboot.lua`
- `packages/services/metrics/tests/macos/unit/engine/storage/test_jsonl_survives_sqlite_open_failure.lua`
- `apps/ergoptia/src/linux/tests/unit/core/logger/test_sink.lua`
- `apps/ergoptia/src/linux/tests/unit/core/ui/webview/test_asset_inlining_is_loud.lua`
- `apps/ergoptia/src/linux/tests/unit/menu/hotstrings/test_unused_keys_cleanup.lua`
- `packages/features/hotstrings/tests/linux/unit/engine/catalogue/test_linux_loader_delegates_toml_codec.lua`
- `packages/features/hotstrings/tests/linux/unit/engine/dynamic/test_personal_tag_case.lua`
- `packages/services/ai/tests/linux/unit/test_local_server_detection_native.lua`
- `packages/services/metrics/tests/linux/unit/engine/privacy/test_text_crypto.lua`
