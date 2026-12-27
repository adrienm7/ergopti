# Mutation lot updater-lua: handover

Do not take it for finished: the goal (every mutant killed, removed with useless
code, or justified) is not met.

## Scope, lane, configuration

- Scope: `packages/services/updater/src/{common,linux,macos}` and what
  `apps/ergoptia/src/{_shared,linux,macos}/updater` hold that is not a generated
  mount of the package. About 25,000 mutants.
- Lanes `linux`, `macos` and `node` of
  `tools/mutation/modules/updater-lua.mutation.json`.

## Command

```sh
node tools/mutation/run.cjs tools/mutation/modules/updater-lua.mutation.json \
  --workers=2 --file='**/linux/engine/manager.lua' --report=<report.json>
```

`--shard=1/16` gives a first estimate. A new test only re-judges survivors; a
changed source re-judges its whole file.

## State on 27 December, morning (Paris)

Branch in use: `mutation/updater-lua-end`. The configuration now runs the package tests of both
lanes (it only named the drivers' folders). Every file of the two driver lanes has tests aimed at
its survivors; the authors' own runs leave only mutants they judged unobservable, except
`{ergoptia.macos}/updater/ui/changelog/init.lua` (1,216 mutants, being written). The `node` lane
(`common/data/*.js`) is not started.

Fixed, each with a test seen red first:

- Linux Flatpak: a restart retried after a refused dispatch obeyed the marker of the first and left
  no daemon; each dispatch now names its own report and abandon marker.
- Linux AppImage: cancel, channel change or cache clear while the swap was queued deleted the
  staged file.
- Linux: « Update now » while paused left a download window that blocked every later one.
- A macOS test whose stand-in application lived three seconds failed on a loaded machine.

- Linux install: a refused disposal of the verified archive left the installation « installing »
  for good. It is now asked again after 250 ms, 1 s and 4 s, then ends with the named failure
  « archive cleanup conflict », and the next start removes the archive from the marked folder.

About that last one:

- The native library does answer a retryable conflict there: `archive_publication.c`, when a
  foreign entry sits in the private folder under `$TMPDIR`, or the archive name no longer holds the
  same file. Only another program of the same user can cause it.
- Before the fix the install operation never settled: the updater stayed in the installing state
  and refused any further install until the daemon restarted. The installation itself was done.
- Now the install succeeds with « update installed but temporary cleanup was incomplete ».
- A refusal the library does not call retryable, on the first attempt, still keeps the operation
  open (pinned by `test_artifact_feed.lua`): not changed here.
- macOS has no such wait (read only): its installer is a detached script with no disposal to
  acknowledge. Windows is the fleet lot's.

For the maintainer, left as they are:

- the update-check window gets no pause predicate, so it updates a paused script while the menu row
  refuses;
- `macos/engine/auto_check.lua` `read_response()` would raise on a nil HTTP answer; the transport
  never passes one;
- `ui/download_window/init.lua`: `format_size` has no caller; a reused window keeps the previous
  model name, hidden in the mode that shows it;
- `linux/engine/archive_transfer.lua`: an answer after its deadline is reported as a cancellation;
- `common/engine/config_backup/core.lua`: a folder entry with no name raises a raw error.

Left: review the equivalents claimed for the macOS files, `archive_output.lua` and the Linux
`updater/ui` (the others are reviewed), list them all in the configuration, run it with
`--check-equivalents`, run the quality ratchet on the whole tree, remove this page and its list.

The tool is committed on `dev`; `nearest-killers.cjs` on the `coordination` branch makes a Lua run
much faster (`node -r <absolute path>/nearest-killers.cjs tools/mutation/run.cjs ...`).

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
