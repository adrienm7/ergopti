# Mutation lot: outside_lots_shell_macos

The shell scripts macOS users run that no other lot held: the installers of the AI servers, App Cloner and
Encryptor. Branch `mutation/outside_lots_shell_macos`, configuration
`tools/mutation/modules/outside_lots_shell_macos.mutation.json`. Rules: [README.md](README.md).

## State (30 December)

99.47 % in the shell lane: 1,876 of 2,005 mutants killed, 112 proved equivalent one by one, 7 that do not load, and 10 the Lua
tests kill. Nothing is left without a proof. The first run, with the checks that existed and the first new ones, left 376.

| Script                         | Mutants | Killed | Equivalent | Killed by Lua only | Do not load |
| ------------------------------ | ------: | -----: | ---------: | -----------------: | ----------: |
| `ensure-mlx-deps.sh`           |     467 |    429 |         29 |                  9 |           0 |
| `network-retry.sh`             |     369 |    354 |         11 |                  0 |           4 |
| `ensure-mtplx-deps.sh`         |     185 |    165 |         20 |                  0 |           0 |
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

A second reader tried to refute every equivalent and refuted 27 of the first 146; tests kill those now, save `stage=` of the
Encryptor, whose reason says what it leaves out.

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

## Seen, not fixed

- **The shell lane checks every mutant with `bash -n`**, which refuses the zsh patterns of `clone_app.sh`: all its
  mutants would be « invalid » and none judged. Measured here with a loader outside the checkout that asks
  `zsh -n` where the first line names zsh. `tools/mutation/shell-lane.cjs` needs the same choice.
- **Linux, Encryptor:** `encryptor_core.lua` writes its clear stage beside the output as well, and a driver that is
  killed during a conversion leaves it.
- **macOS, web clone:** the name is put as it is into a `PlistBuddy` command. A name with an apostrophe may be
  refused by the quoting of that tool, and the clone with it. Only a Mac can tell.

## Scripts nothing calls

`make_shortcut.sh` (96 mutants) is left out of the configuration. `ShortcutBuilder.applescript` stopped calling it
in `f08f7509b6`; outside the tests, no file of the repository names it. `extract_icon.py` and `builder.py`, beside
it, are in the same case: a comment of the AppleScript says `clone_app.sh` runs the first, and it does not. They
are candidates for removal with their tests, the Swift one included
(`NativeAppClonerBundleOwnershipTests.swift`).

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

As a normal user, one measurement at a time. `zsh` must be installed for `clone_app.sh`, whose check says so and
stops where there is none, as on the Ubuntu runners.

```sh
node -r <zsh loader> tools/mutation/run.cjs tools/mutation/modules/outside_lots_shell_macos.mutation.json \
  --check-equivalents --workers=4 --report=<file outside the checkout>
```
