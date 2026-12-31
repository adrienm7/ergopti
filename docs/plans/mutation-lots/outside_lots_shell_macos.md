# Mutation lot: outside_lots_shell_macos

The shell scripts macOS users run that no other lot held: the installers of the AI servers, App Cloner and
Encryptor. Branch `mutation/outside_lots_shell_macos`, configuration
`tools/mutation/modules/outside_lots_shell_macos.mutation.json`. Rules: [README.md](README.md).

## State (31 December)

99.49 % in the shell lane: 1,966 of 2,101 mutants killed, 118 proved equivalent one by one, 7 that do not load, and 10 the
Lua tests kill. Nothing is left without a proof. The first run, with the checks that existed and the first new ones,
left 376.

| Script                         | Mutants | Killed | Equivalent | Killed by Lua only | Do not load |
| ------------------------------ | ------: | -----: | ---------: | -----------------: | ----------: |
| `ensure-mlx-deps.sh`           |     467 |    432 |         26 |                  9 |           0 |
| `network-retry.sh`             |     369 |    359 |          6 |                  0 |           4 |
| `ensure-mtplx-deps.sh`         |     185 |    167 |         18 |                  0 |           0 |
| `native_python_bootstrap.sh`   |     177 |    174 |          2 |                  1 |           0 |
| `ensure-managed-pyobjc.sh`     |      93 |     89 |          2 |                  0 |           2 |
| `ensure-ollama-native-deps.sh` |      35 |     34 |          1 |                  0 |           0 |
| `managed-python-release.sh`    |      21 |     21 |          0 |                  0 |           0 |
| `ensure-ollama-deps.sh`        |      14 |     13 |          1 |                  0 |           0 |
| `uv-release.sh`                |       5 |      5 |          0 |                  0 |           0 |
| `clone_app.sh`                 |     313 |    287 |         26 |                  0 |           0 |
| `encryptor_convert.sh`         |     159 |    154 |          5 |                  0 |           0 |
| `reserve_bundle.sh`            |      72 |     67 |          4 |                  0 |           1 |
| App Cloner `make_icon.sh`      |      52 |     45 |          7 |                  0 |           0 |
| Encryptor `make_icon.sh`       |      43 |     39 |          4 |                  0 |           0 |
| `make_shortcut.sh`             |      96 |     80 |         16 |                  0 |           0 |

A second reader tried to refute every equivalent and refuted 27 of the first 146. A second set of tests of the same
scripts, written by the session of `outside_lots_shell`, refuted 6 more, and 2 of the same kind followed. Tests kill
them all now, save `stage=` of the Encryptor, whose reason says what it leaves out.

## One set of tests, made of two

Two sessions had tested these scripts. This set was the measured one and stays. The other one, run alone over every
mutant this set did not kill, killed the ten that belong to Lua and six this lot had called equivalent: a marker
flushed on its own, a tool that answers and still fails, no attempt at all, a variable left behind. Those cases were
taken over and its files removed, save `shipped_shell/apps_shortcut.test.cjs`, alone to run `make_shortcut.sh` whole.

## How the two sets of tests stand together

The shell lane runs `.cjs`, `.py` and `.sh` checks. Two sets prove something it cannot count:

- `{ai.package}/tests/macos/unit/engine/mlx/test_bootstrap_script.lua` and
  `…/ollama/test_native_python_bootstrap_interrupt.lua` run the real scripts from Lua. They own the repair that
  spares a foreign folder, the Intel uv and Python never started, and the handlers given back after an
  interruption.
- `tools/test/macos_mlx_bootstrap_workspace_test.py` runs functions it cuts out of the script. The lane's probe
  stops the script on its first line, which these functions do not notice.

Their scenarios are not written a second time. The ten mutants only they kill are nine of `ensure-mlx-deps.sh` (lines 234, 235, 536 to 538, 598 to 600 and 625) and one of `native_python_bootstrap.sh` (the link in place of its work folder).

## Checks of the lot

| Check                                                                                            | What it runs                                                         |
| ------------------------------------------------------------------------------------------------ | -------------------------------------------------------------------- |
| `test_app_cloner_clone_script.cjs`, `test_app_cloner_clone_icon.cjs`                             | `clone_app.sh` from its first line to its last, under zsh            |
| `test_app_cloner_bundle_ownership.cjs`                                                           | `reserve_bundle.sh`: what its cleanup may remove, under zsh and bash |
| `test_macos_app_icon_scripts.cjs`                                                                | both `make_icon.sh`                                                  |
| `test_encryptor_conversion_refusals.cjs`                                                         | `encryptor_convert.sh` where a step fails or is stopped              |
| `test_macos_mlx_installer.cjs`, `test_macos_mlx_downloads.cjs`, `test_macos_mtplx_installer.cjs` | both environments: uv and Python brought, replaced, put back         |
| `test_macos_native_python_bootstrap.cjs`, `test_macos_managed_pyobjc_installer.cjs`              | the Ollama and PyObjC installers over the real bootstrap and policy  |
| `test_macos_network_policy_script.cjs`, `test_macos_network_admission_script.cjs`                | downloads and retries; what a child receives                         |
| `test_macos_runtime_pins.cjs`                                                                    | the shipped pins                                                     |
| `shipped_shell/apps_shortcut.test.cjs`                                                           | `make_shortcut.sh`, and `reserve_bundle.sh` through it               |

`lib/macos_script_host.cjs` gives a script a home, a temporary folder and doubles of the native commands. A
double replaces an absolute path only where the script names it, and a path no script names any more is an error.

## Bugs fixed

- **A file fetched by curl was never compared with its digest.** With a relay in the environment or a proxy chosen
  in the settings, `managed_bootstrap_download` left the digest aside: a uv that was not the pinned one was
  started, and PyObjC wheels were installed unchecked. The stand-in of the older check compared the digest itself,
  which hid it. Windows and Linux compare every archive after its download.
- **A refused network ended the Ollama and PyObjC installers on « log_error: command not found ».** The reason is
  said now.
- **An interrupted Python bootstrap ended on « BASHPID: unbound variable »** under the bash 3.2 of macOS, so its
  caller saw a failure and no interruption.
- **An application whose icon cannot be tinted could not be cloned.** A palette or 16 bits per color stopped the
  script one line before the fallback written for it. Windows and Linux do not tint.
- **A stopped Encryptor conversion left its hidden stage beside the output**, clear text while decrypting.

## Repaired afterwards (branch `mutation/repairs_shell`)

- **macOS, web clone:** a name with an apostrophe made the camera reason a broken `PlistBuddy` command, and the whole
  clone was refused. `plutil` takes the text as an argument of its own.
- **Linux, Encryptor:** a stopped conversion left its clear stage beside the output, and the password in its private
  folder. A shell that holds a pipe from the program erases both once the program is gone.
- **Windows, Encryptor:** a driver ended while it wrote left its clear stage. Windows erases an incomplete one itself.
  One mutant of `BundledAppsNative_OpenStage` survives under Wine alone, which ignores an invalid template handle.

## Scripts nothing calls

`make_shortcut.sh`: `ShortcutBuilder.applescript` stopped calling it
in `f08f7509b6`; outside the tests, no file of the repository names it. `extract_icon.py` and `builder.py`, beside
it, are in the same case: a comment of the AppleScript says `clone_app.sh` runs the first, and it does not. They
are candidates for removal.

It stays for now. The Swift test `NativeAppClonerBundleOwnershipTests.swift` and two Python probes use it, and
without zsh it is the only script that shows two bundles made in the same second to be distinct. Its removal takes a
change of its own, with the Swift tests run on a Mac.

## To try on a real machine

Nobody tried these. The checks replace the native commands, and ran here under bash 5 and zsh 5.9, never under the
bash 3.2 of macOS.

1. macOS, behind a relay (`HTTPS_PROXY`, then a proxy in the settings): install Ollama, MLX and the App Cloner
   Python from nothing. Each must finish.
2. macOS, same relay, stop the Ollama installation during its download: it must end as interrupted, and nothing
   named `ergopti-native-runtime-python.*` may stay in the temporary folder.
3. macOS, App Cloner: clone an application whose icon is a palette PNG, then one named `L'app` in web mode.
4. macOS, Encryptor: decrypt a large file and log out meanwhile. No hidden file may stay beside the output.
5. macOS: run the checks above there. Three commands behave otherwise than here: `head -c` with a negative
   count, `wc`, and `mv` onto a link to a folder.

## Resume

As a normal user, one measurement at a time, with `zsh` installed: `install-cloud-host.sh` and the CI bring it.

```sh
ERGOPTI_PLANTED_FAIL_FAST=1 node tools/mutation/run.cjs tools/mutation/modules/outside_lots_shell_macos.mutation.json \
  --check-equivalents --workers=4 --report=<file outside the checkout>
```
