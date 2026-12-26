# Mutation lot updater-lua: handover

Branch `mutation/updater-lua`, based on `dev`. Do not take it for finished: the
goal (every mutant killed, removed with useless code, or justified) is not met.

## Scope, lane, configuration

- Scope: `packages/services/updater/src/{common,linux,macos}` and what
  `apps/ergoptia/src/{_shared,linux,macos}/updater` hold that is not a generated
  mount of the package. About 25,000 mutants.
- Lanes `linux`, `macos` and `node` of
  `tools/mutation/modules/updater-lua.mutation.json`.
- The tool is not committed here: restore `tools/mutation/*.cjs` and `*.lua`
  from `origin/mutation/tool-ahk` (b8ef502285), uncommitted.

## Command

```sh
node tools/mutation/run.cjs tools/mutation/modules/updater-lua.mutation.json \
  --workers=2 --file='**/linux/engine/manager.lua' --report=<report.json>
```

`--shard=1/16` gives a first estimate. A new test only re-judges survivors; a
changed source re-judges its whole file.

## State

28 files measured, 9591 mutants, 708 survivors open.
`updater-lua.survivors.tsv` lists every survivor of each file's last run
(`survived` and `uncovered` are open, `equivalent-recorded` has its reason in
the configuration).

Two files had tests added after their last full run, so their figures are lower
bounds: `manager.lua` (the AppImage stage release tests) and `restarter.lua`
(`test_restarter_rollback.lua`, refused watcher and relay, stuck rollback).

| File                                                       | Mutants |    Score | Open | Measure                       |
| ---------------------------------------------------------- | ------: | -------: | ---: | ----------------------------- |
| `{updater.package}/src/common/engine/boot_ready_token.lua` |     142 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/channels.lua`         |     500 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/check_notice.lua`     |      77 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/check_result.lua`     |     193 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/check_session.lua`    |     358 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/install_budget.lua`   |      94 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/last_check.lua`       |      38 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/list_cache.lua`       |      55 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/minimum_system.lua`   |      96 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/rate_limit.lua`       |      37 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/release_assets.lua`   |     211 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/release_install.lua`  |     754 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/release_parser.lua`   |     236 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/release_sources.lua`  |     323 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/repository_url.lua`   |      89 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/schedule.lua`         |     347 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/transfer_budget.lua`  |     176 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/version_core.lua`     |     186 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/common/engine/version_label.lua`    |      63 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/linux/engine/appimage_update.lua`   |     503 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/linux/engine/asset_signature.lua`   |     307 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/linux/engine/config_backup.lua`     |     260 |  98.08 % |    5 | last tool run                 |
| `{updater.package}/src/linux/engine/manager.lua`           |    3092 |  84.48 % |  480 | tests added after, not re-run |
| `{updater.package}/src/linux/engine/ownership_receipt.lua` |     448 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/linux/engine/restarter.lua`         |     580 |  80.34 % |  114 | tests added after, not re-run |
| `{updater.package}/src/linux/engine/signature_gate.lua`    |     120 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/linux/engine/version.lua`           |      65 | 100.00 % |    0 | last tool run                 |
| `{updater.package}/src/macos/engine/config_backup.lua`     |     241 |  54.77 % |  109 | last tool run                 |

## Files never measured

- `{ergoptia.linux}/updater/ui/changelog/bridge.lua`
- `{ergoptia.linux}/updater/ui/download_window/bridge.lua`
- `{ergoptia.linux}/updater/ui/download_window/install_progress.lua`
- `{ergoptia.linux}/updater/ui/menu_about.lua`
- `{ergoptia.linux}/updater/ui/update_check.lua`
- `{ergoptia.macos}/updater/ui/changelog/init.lua`
- `{ergoptia.macos}/updater/ui/download_window/init.lua`
- `{ergoptia.macos}/updater/ui/download_window/javascript.lua`
- `{ergoptia.macos}/updater/ui/download_window/pending_queue.lua`
- `{ergoptia.macos}/updater/ui/menu_about.lua`
- `{ergoptia.macos}/updater/ui/update_check.lua`
- `{updater.package}/src/common/data/schedule.js`
- `{updater.package}/src/common/data/version.js`
- `{updater.package}/src/common/engine/config_backup/binding.lua`
- `{updater.package}/src/common/engine/config_backup/core.lua`
- `{updater.package}/src/linux/engine/archive_output.lua`
- `{updater.package}/src/linux/engine/archive_tar_feeder.lua`
- `{updater.package}/src/linux/engine/archive_transfer.lua`
- `{updater.package}/src/linux/engine/boot_ready.lua`
- `{updater.package}/src/linux/engine/host_system.lua`
- `{updater.package}/src/linux/engine/install_origin.lua`
- `{updater.package}/src/linux/engine/installer.lua`
- `{updater.package}/src/linux/engine/public_names.lua`
- `{updater.package}/src/macos/adapters/host_system.lua`
- `{updater.package}/src/macos/adapters/update_launcher.lua`
- `{updater.package}/src/macos/engine/auto_check.lua`
- `{updater.package}/src/macos/engine/boot_ready.lua`
- `{updater.package}/src/macos/engine/channel.lua`
- `{updater.package}/src/macos/engine/feed_handoff.lua`
- `{updater.package}/src/macos/engine/init.lua`
- `{updater.package}/src/macos/engine/release_installer.lua`
- `{updater.package}/src/macos/engine/relocation_leftover.lua`

## Decisions taken

- No guard leaves code that downloads, verifies, installs or hands over an
  update because no test reaches it. A removal names the invariant that makes
  the line impossible.
- Removed on that ground: `_download_part`, `_download_dest` and
  `remove_partial_download` in `manager.lua` (only ever assigned nil) and
  `file_size` (no caller). Partial files are owned elsewhere and tested by
  `(appimage-update-cancel)` and `(native-cancel)`.
- The guards restored in d7be1a5ae4 survive as recorded equivalents, each with
  its invariant in the configuration.
- A shipped fix has its own `fix` commit with a test seen red first:
  02401a217d (macOS and Linux: the Versions install log lost the raised
  installer error), 8558a45457 (Linux: broken updater defaults were logged
  "unavailable: nil"), 47a4e7e5af (Linux: an install directly under `/`
  offered a self-update).

## Traps

- Run git, node, npm and luajit as the unprivileged test user: root breaks git
  ownership and some tests.
- Package sources are mounted into the drivers: after editing one, run
  `node tools/build/build-module-mounts.cjs`, never edit the mount.
- Adding a test or removing source changes generated files (`npm run gen`: the
  two site data files, sometimes the platform parity table); commit them
  together or the pre-commit hook refuses.
- Linux updater tests are registered in
  `apps/ergoptia/src/linux/tests/manifests/updater.lua`.
- The American English gate reads added lines ("canceled", "honors").
- Do not measure while a gate or a push runs, and two gates of one container
  must not share `XDG_RUNTIME_DIR` (linux-e2e then reports a second instance).
- A full run of `manager.lua` takes one to two hours; a background command
  stops at two, and the verdict cache lets a rerun carry on. The cache is not
  pushed.
- Red only under load, green alone: the two `ahk-reload-prepared` JS checks and
  the Windows test `test_download_reentrancy_guard`.

## Product work left

- `installer.lua`: a refused archive retirement answers `callback(false, nil)`,
  with no words for the user. The real archive factory cannot reach it; a test
  pins the current answer.
- Windows (owned elsewhere, report only): `test_download_reentrancy_guard` does
  not reset the install-request or recovery state its helper reads before
  "duplicate", and `test_offline_update_check` counts warnings that another
  test's deferred menu build logs into its sink (seen once).
- Survivors of `macos/engine/config_backup.lua` need macOS lane tests of the
  same failures the Linux tests now play.
