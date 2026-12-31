# Mutation lot outside_lots_shell: the shipped shell scripts no lot held

Branch `mutation/outside_lots_shell`, from `origin/dev` at d7adde559a. Lane `shell`, configuration
`tools/mutation/modules/outside_lots_shell.mutation.json`.

## Scope

- `install.sh` and `uninstall.sh` (Linux)
- `xkb_installation/install.sh` and `detect_installation_method.sh` (Linux keyboard layout)
- `release_stage.sh` (macOS updater)

The macOS scripts of the AI installers, App Cloner and Encryptor belong to the lot `outside_lots_shell_macos`. Left out:
`identifiers.sh` and `launch_timings.sh` are generated data, `common_folder.sh` holds two constants, and `linux-install`
keeps the scripts it already had. Equal copies are judged once.

## How the tests work

`tools/test/shipped_shell/` holds one group of files for each script, and `npm run test:shipped_shell` runs them. Each
case copies the real script into a temporary folder, moves the system paths it names into that folder, and plays the
programs it calls. The digests and signatures are checked by the real code, on played archives. No case may reach the
machine:

- A stand-in runs its own body with the real `PATH`. Never start the script under test through one.
- A first-level bash whose input is a socket, as Node gives, reads `/etc/bash.bashrc` of the host. The worlds set
  `SHLVL` against it.
- Git goes to the repository of the case (`afterGit` in `lib/xkb_world.cjs`), never to a remote one.

`ERGOPTI_PLANTED_FAIL_FAST=1` ends a planted test at its first failure, for a mutation run only.

## Bugs fixed, each with a test seen red first

- Uninstall, stopped by a signal: the application came back and the data chosen for erasure was erased.
- Uninstall, with the root as settings folder: always refused.
- Install, without `HOME` on GNOME: stopped half way.
- Install, over an earlier one: gave the user's folders the default rights again.
- Keyboard layout, stopped by a signal: ended with success.
- Keyboard layout: a careless `os-release` hid the distribution; raw errors of the shell without a terminal or without a
  writable log; a message for a layout without symbols that could never appear; a branch without a
  version first called a stop of the script.

## What stays open

- `install.sh`: `SCRIPT_PARENT=/` needs the script at the root of the disk, and the empty folder of the GNOME search
  needs a `/gnome-shell` there. Three mutants.
- Three equivalent mutants are not in the list, which may spell neither the product's name nor a climbing path:
  - `uninstall.sh`, the ` || return 1` after `ergopti_desktop_exec` in `remove_native_startup`: errexit ends the script
    with the same status.
  - `install.sh`, the ` || return 1` after the `read` of the checkout's folder in `_prepare_source_network_runtime`: the
    same.
  - `install.sh`, the row `command)` of the last loop: the turn before left the other launcher in the variable, with the
    same bytes.

## Seen in the files of other lots

- `canonical_packs.sh` gives a settings folder without its marker the default rights again, once.
- `start_at_login.sh` closes the shared autostart folder to the other accounts (`install -d -m 700`).

## Candidates for removal

- `vendor/fetch_vendor.sh`: only documents name it.
- In `install.sh`: `startup_desktop_exec`, and the `luv` rows of `_lua_module_candidates`.
- In the keyboard scripts: `xkbcomp_package`, asked only for a system it does not know, and three colors of the detector.
