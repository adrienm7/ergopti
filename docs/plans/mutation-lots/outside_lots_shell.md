# Mutation lot outside_lots_shell: the shipped shell scripts no lot held

Branch `mutation/outside_lots_shell`, from `origin/dev` at d7adde559a. Lane `shell`, configuration
`tools/mutation/modules/outside_lots_shell.mutation.json`.

## Scope

| Script                                                                 | Mutants |
| ---------------------------------------------------------------------- | ------: |
| `install.sh` (Linux)                                                   |    1427 |
| `uninstall.sh` (Linux)                                                 |     716 |
| `xkb_installation/install.sh`, `detect_installation_method.sh`         |     867 |
| `release_stage.sh` (macOS updater)                                     |     286 |
| The nine scripts of the macOS AI installers                            |    1360 |
| `clone_app.sh`, and the five other scripts of App Cloner and Encryptor |     729 |

Left out: `identifiers.sh` and `launch_timings.sh` are generated data, `common_folder.sh` holds two constants, and
`linux-install` keeps the scripts it already had. Equal copies are judged once.

## How the tests work

`tools/test/shipped_shell/` holds one group of files for each script, and `npm run test:shipped_shell` runs them. Each
case copies the real script into a temporary folder, moves the system paths it names into that folder, and plays the
programs it calls. The digests and signatures are checked by the real code, on played archives. No case can reach the
machine, and none runs an installer against it.

`ERGOPTI_PLANTED_FAIL_FAST=1` ends a planted test at its first failure, for a mutation run only.
