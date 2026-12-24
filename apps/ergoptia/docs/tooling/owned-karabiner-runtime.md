<!-- apps/ergoptia/docs/tooling/owned-karabiner-runtime.md -->

# Accepting the owned Karabiner runtime on a real Mac

The macOS driver runs its own Karabiner runtime
([ADR 011](../adr/011-owned-karabiner-runtime.md)), the only one since the shared
mode was removed. The acceptance pass below (WP9, `owned_runtime_wp9` in
[TODO-tests-macos.md](../../../../TODO-tests-macos.md)) must succeed on a real
Mac before that removal ships: no other remapping path is left to fall back on.
A new runtime artifact
is published by `.github/workflows/publish-remap-runtime.yml`, whose header
gives the steps, then pinned in `apps/ergoptia/src/macos/vendor/remap-runtime/manifest.json`.

## Which app to test

Only the app the CI signs can install the runtime: the install takes the helper
only when it carries the launcher's own certificate leaf, and the manifest pins
that leaf in `capture.requirement`. A developer app signed ad hoc answers
`refused|launcher_unsigned` (`install_launcher=refused:adhoc` in the field
report). Every other refusal names its own guard in the install answer, the
log, the progress window and the field check's `install_cause`.

There is no Developer ID (maintainer decision, 2026-11-04), so one administrator
prompt and separate Login Items rows are expected.

## The acceptance run

A push to `dev` publishes no prerelease by itself. When the fix to check is newer
than the newest dev prerelease, request one first (a commit carrying
`Dev-Prerelease: yes`, see
[maintainer decisions](../../../../docs/memory/maintainer-decisions.md)) and wait
for its release run. Then, in the clone:

```sh
git switch dev && git pull && bash tools/dev/collect-macos-field-report.sh --installed --push
```

Without `--installed` the collector tests the branch's developer app and leaves
out the steps `field_run.json` marks `signed_app`. With it, it installs the
newest signed dev prerelease (`tools/dev/install-macos-dev-prerelease.sh`) and
runs the whole field run in that app:

1. `field_owned_install` installs the runtime with no click of the
   application's. Type the administrator password when macOS asks; the terminal
   says so.
2. If System Settings opens Login Items & Extensions, switch on the Karabiner
   driver. `owned_install_reload` then reloads, so the owner admits the runtime.
3. The other checks follow, `field_owned_runtime`, `field_owned_start` and
   `field_owned_pause` included, then the logs, the analysis and the push of the
   `field/mac-…` branch.

## What only a person can check

The report's `not_automated.txt` names what the run refuses to fake: Karabiner
captures the keyboards below the event system, so synthetic keys never reach it,
and waking a Mac needs a power schedule the collector never writes.

- **Typing.** Tap-holds, chords and the navigation layer on the internal
  keyboard with fn/globe, and autorepeat.
- **Return to native input.** After a sleep and wake, a reload and a crash, the
  keyboard types again; an uninstall leaves none of the application's jobs.
- **The user's Karabiner-Elements.** A running one closes through its own quit
  with the notice, and comes back on pause, on quit and, after a crash, from the
  marker. A resume reloads the driver.
- **Two VirtualHIDDevice daemons.** With Karabiner-Elements installed, its
  `org.pqrs.service.daemon.Karabiner-VirtualHIDDevice-Daemon` job keeps running
  beside ours, and both run the same pqrs program. The pass must show whether
  that is harmless; the field report lists both jobs.
- **Migration from the shared mode.** `~/.config/karabiner/karabiner.json` loses
  exactly the rules an earlier build merged, and the personal rules stay
  byte-identical. A `tap_hold.toml` that still holds `runtime = "shared"` loads,
  and the log names the ignored key once.
- **An older VirtualHIDDevice.** The update row, its administrator prompt and the
  activation.
- **Metrics.** The heatmap counts physical keys from the stream (ADR 011,
  decisions 6 and 7).
