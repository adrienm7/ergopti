# Mutation lot updater-lua: finished

**100.00 % over 25,408 of 25,408 mutants**, measured at `420bea7859` with
`--check-equivalents` and an empty verdict cache: 24,494 killed, 24 timeouts, 883
equivalents, 7 invalid, no survivor, no stale entry. The commit that adds this page
changes no source, test or list entry.

## Scope, lanes, configuration

- `packages/services/updater/src/{common,linux,macos}` and what
  `apps/ergoptia/src/{common,linux,macos}/updater` hold that is not a generated
  mount of the package.
- Lanes `linux`, `macos` and `node` of
  `tools/mutation/modules/updater-lua.mutation.json`. Every entry of its list names
  one mutant, with its own reason; a second reader tried to refute the 199 entries
  written last, and 13 of the claims fell to a test instead.

## Command

One file or one group at a time, `node` last and alone:

```sh
node tools/mutation/run.cjs tools/mutation/modules/updater-lua.mutation.json \
  --check-equivalents --workers=6 --file='**/linux/engine/manager.lua' --report=<report.json>
```

On a 4-core host the whole lot takes about 70 minutes: six for `manager.lua`,
eight for `restarter.lua` and eleven for `macos/engine/release_installer.lua`, whose
tests wait for real processes, seven for the node lane.

## Bugs fixed in shipped code

- Linux AppImage: a second install of the same file, asked while the first waited
  its turn, was accepted. The first consumed the file and the second then reported a
  failed update after a successful one.
- Already on `dev` before the last session: the Flatpak restart retried after a
  refusal, the queued AppImage swap kept through a cancellation, a channel change or
  a cache clear (`a8114ea6f8`, held by `test_appimage_queued_swap.lua`), « Update
  now » while paused, and the archive disposal refused for good.

- An update the user asks for during a pause is installed, tried again or canceled from
  every window and from the menu (maintainer, 2026-12-29). Only the automatic checks
  stay stopped, and the other downloads of the Linux window wait for the resume.

## Left to the maintainer

- `macos/engine/auto_check.lua` `read_response()` would raise on a nil HTTP answer;
  the transport never passes one.
- `ui/download_window/init.lua`: a window reused without closing keeps the previous
  model name, hidden in the mode that shows it. A closed one forgets it.
- `linux/engine/archive_transfer.lua`: an answer after its deadline is reported as a
  cancellation.
- `common/engine/config_backup/core.lua`: a folder entry with no name raises a raw
  error.
- `linux/engine/installer.lua`: a refused archive retirement answers
  `callback(false, nil)`, with no words for the user. The real archive factory
  cannot reach it; a test pins the current answer.
- Linux install: a refused disposal of the archive that the native library does not call
  retryable, on the first attempt, keeps the operation open (pinned by
  `test_artifact_feed.lua`).
- Windows, another lot: `test_download_reentrancy_guard` does not reset the
  install-request or recovery state its helper reads before "duplicate", and
  `test_offline_update_check` counts warnings another test's deferred menu build logs
  (seen once).

## Decisions taken

- No guard leaves code that downloads, verifies, installs or hands over an update
  because no test reaches it. A removal names the invariant that makes the line
  impossible.
- Removed on that ground: `_download_part`, `_download_dest` and
  `remove_partial_download` in `manager.lua` (only ever assigned nil) and `file_size`
  (no caller). The guards restored in d7be1a5ae4 are listed equivalents.

## To try on a real machine

Nobody tried these:

- Linux AppImage: cancel, change the channel, then clear the cache while an accepted
  update waits its turn; the update must finish. A second click on install at that
  moment must do nothing.
- Linux: pause, « Update now », resume, then a normal update must still open its
  download window.
- Linux and macOS: install from the menu and from the Versions window during a pause,
  then pause in the middle of a download; both must finish, and the new version says
  whether it is still paused.
- macOS: install a release from the Versions window, and close that window natively
  while it opens or downloads; the update must finish and nothing must show in a
  window opened since.
- The native archive checks (`linux-updater-temp-native`,
  `linux-updater-archive-native`) and the native swap probe of macOS run in CI only.

## Traps

- Run git, node, npm and luajit as the unprivileged test user: root breaks git
  ownership and some tests.
- Package sources are mounted into the drivers: after editing one, run
  `node tools/build/mounts/build-module-mounts.cjs`, never edit the mount.
- Linux updater tests are registered in
  `apps/ergoptia/src/linux/tests/manifests/updater.lua`.
- Measure in a second worktree: the tool reads the checkout while it runs, so a test
  written meanwhile would mix two states.
- Do not measure while a gate or a push runs, and two gates of one container must not
  share `XDG_RUNTIME_DIR` (linux-e2e then reports a second instance).
- The node lane places what a check runs by its file name. A module evaluated without
  a name (`eval`) is invisible to it: 76 false survivors came from there, and
  `test-mutation-targets.cjs` now names its ES modules.

## Last pass (30 December)

The tool lists 115 mutants more, all statements ([statement-hole.md](statement-hole.md)): 114
killed, 1 equivalent, none left. Eleven survived the tests that existed. No shipped code changed
and no entry of the list is broad.

What the new tests say, which nothing said before:

- Linux: a deadline that fires while the archive is being reserved closes the file and the timer.
- Linux: a plain cancel stops the running request, and the cleanup of a refused install.
- Linux: a transfer whose consent went away ends at the answer, not at the next event.
- Linux: tar is looked at again by a second cancel or report, when its end went unheard.
- Linux: a boot token already written leaves with its folder.
- macOS: a changelog page that takes no question is reported in the log, then asked again.
