<!-- tools/diagnostics/README.md -->

# Diagnostics

Probes that show how a real system behaves, and the proofs CI records from them.
Nothing here ships. A new probe goes into the folder of its subject, its test in
the `tests/` folder beside it.

- `apple_shortcuts_installed_target/`: facts about an installed Apple Shortcuts target.
- `apple_shortcuts_probe/`: how macOS lists and runs Apple Shortcuts.
- `fixtures/`: recorded inputs the tests of the probes read.
- `hs274/`: counting physical keys exactly on macOS while Karabiner remaps them.
- `macos/`: every other macOS probe, by subject.
- `native_global_switcher/`: the macOS application switcher.
- `native_hs_program_providers/`: how Hammerspoon finds the installed programs.
- `native_notification_constructors/`: how Hammerspoon builds a notification.
- `program_actions/`: the permission macOS asks before one program drives another.
- `updates/`: proofs that an update installs and starts, on every computer.
- `windows/`: Windows probes.
