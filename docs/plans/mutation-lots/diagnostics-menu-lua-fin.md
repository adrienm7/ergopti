# Mutation lot: diagnostics-menu-lua-fin

The broad equivalents of the smaller Lua and Go lots: `diagnostics`, `menu`, `linux-install`, `keyviz`, `keyboard-lua`, `keyboard-linux` and `go`. Branch `mutation/diagnostics-menu-lua-fin`. Rules: [README.md](README.md).

An equivalent without `occurrence` covered every mutant that looked alike, so a real
survivor could hide behind it. Each is now split: one entry names one mutant, with its
own reason, read by a second reader told to refute it. What that reader refuted is
killed by a test or has a corrected reason. `broad-equivalents.cjs` lists none of the
seven configurations.

## Measures

Each is the whole configuration with `--check-equivalents`, as a normal user on Linux,
over the list of the repaired tool. The Lua lanes had one `TMPDIR` for each worker.

| Configuration    | Mutants | State on 30 December 2026                                                 |
| ---------------- | ------: | ------------------------------------------------------------------------- |
| `go`             |   3,321 | 100 % of those judged; 246 are in Windows or macOS files and were not run |
| `linux-install`  |   1,984 | 100 %, exit 0                                                             |
| `keyviz`         |   7,202 | 100 %, exit 0                                                             |
| `keyboard-linux` |   7,956 | 100 %, exit 0                                                             |
| `keyboard-lua`   |   1,510 | 100 %, exit 0, for the files only this configuration covers               |
| `menu`           |  22,371 | 100 %, exit 0                                                             |
| `diagnostics`    |  30,936 | 100 %, exit 0                                                             |

`keyboard-lua` also lists files other configurations judge: its Linux files are all in
`keyboard-linux`, its 64 macOS files in `keyboard-macos-engine`, `keyboard-macos-adapters`
and `keyboard-macos-runtime`. Only its shared files were measured here. Limiting its
scope to them would avoid judging the others twice.

## Bug fixed

- `fix(diagnostics): type no selftest key once the typing check has ended`: on macOS a
  key of the check could still be typed after its end. Windows and Linux have no such
  check.

## Seen, not fixed

- A key release queued while `modifier_custody.lua` commits stays pending until the
  next key edge.
- macOS global actions: a reset asked from inside the "rolled back exactly" log line is
  overtaken by the outer request, and the inner one is never settled.
- The Node lane drops, without a word, a check registered with a glob whose script is
  no real path: the 44 test files of `keyviz` were ignored and its score read 24 %.
  They were measured with each file listed as its own check.
- Shared scratch files: the Lua lanes run a mutant on every worker at once, and 22 of
  781 test files that write to the temporary folder fail when run beside themselves
  (`test_toml_cache.lua`, `test_registry_cache.lua`, `test_sink.lua`…). The mutant under
  test is then called killed though no test saw it. A `TMPDIR` for each worker cures 18
  of them. The four others: `test_cache_survives_reboot.lua`,
  `test_jsonl_survives_sqlite_open_failure.lua`, `test_local_server_detection_native.lua`
  and `test_text_crypto.lua`.
- The Go lane hides the real error behind `ENOTEMPTY` when it clears its sandbox, and
  ends with status 1 on every host, since the files of the other systems are "not run".

## To try on a real machine

- Go, 246 mutants: the Windows files (`run_windows`, `sspi_windows`,
  `network_bootstrap_unsupported`) on a Windows PC, `worker_darwin` on a Mac.
