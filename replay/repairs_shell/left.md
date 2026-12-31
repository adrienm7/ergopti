# repairs_shell: what is left

Branch `mutation/repairs_shell` at 3c549be12cb0291fea5a11a91b102e22a12b2ed7, pushed through its hook. It holds `outside_lots_shell` and `outside_lots_shell_macos`.

## To repair (files of other lots)

- `RemapLeaseGuardian.swift`, `ensureLegacyRemapGuardianRegistered` (macOS 11 and 12): `secureGuardianDirectory` sets the shared `~/Library/LaunchAgents` to 0700.
- `settings-windows`: 41 survivors in `encryptor_core.ahk`, 5 old ones in `bundled_apps_native.ahk` (lines 47, 48, 59 twice, 101), measured with the tests of `{apps.package}/tests/windows/unit` alone.
- `make_shortcut.sh`: nothing ships that calls it; its removal needs the Swift tests on a Mac.

## Open, not repairable here

- `install.sh:41` and `:971` (twice): need a file at the root of the disk.
- `bundled_apps_native.ahk:75`, third `0 -> 1` (template handle): survives under Wine, which ignores it.
- `windows-proxy-override-e2e` has no entry in `check-scans.json`: its DLL does not compile on this host; both parents had none either.
- `ergopti-core` (no cargo) and `linux-updater-archive-native` did not run here: CI.
- `test_install_entrypoint.sh` was not run: it runs the installer with the real PATH.

## Machines

- Windows: end the driver while the Encryptor decrypts a large file; no hidden `.name.*.tmp` may stay. Run `test_encryptor_stopped.ahk`.
- macOS: App Cloner, web mode, name `L'équipe`: the clone is made and its camera request names it.
- Linux: log out while the Encryptor decrypts a large file; no hidden file beside it, no `/tmp/tmp.*` with the password.
- Linux: switch the start at login on and off with `~/.config/autostart` at 0755: the rights stay.
