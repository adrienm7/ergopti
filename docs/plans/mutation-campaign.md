<!-- docs/plans/mutation-campaign.md -->

# Mutation campaign: 100 % on every module

Asked by the maintainer on 2026-12-24 (`TODO.md`, « Mutation testing per module
at 100 % »). Twenty-nine cloud sessions work side by side, one lot each. A lot
not finished on 2026-12-25 at 07:00 (Paris) resumes from its branch.

How the tool works: [mutation testing](../../apps/ergoptia/docs/testing/mutation-testing.md).

## Lots

One branch per lot, `mutation/<lot>`. Paths starting with `_shared`, `linux`,
`macos` or `windows` are below `apps/ergoptia/src/`. A file that is a mount of a
package belongs to the lot owning the package source: skip the mount.

| Lot               | Language | Scope                                                                                                                                                                                                                                                                                                                     |
| ----------------- | -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| analyzer-scores   | JS       | `packages/analysis/analyzer/src/common`: `analysis_engine.js`, `analyser_scores.js`, `shortcut_typing/`                                                                                                                                                                                                                   |
| analyzer-formats  | JS       | `packages/analysis/analyzer/src`: `common/layout_formats.js`, `common/pdf_text.js`, `web/corpus_files.js`, `web/board/`, `web/analysis_panel.js`, `web/fingering_editor.js`, `web/info_popover.js`, `web/score_settings.js`, `web/undo_offer.js`, `web/shortcut_typing/`                                                  |
| analyzer-comparer | JS       | `packages/analysis/analyzer/src/web`: `comparer_page.js`, `comparer/`                                                                                                                                                                                                                                                     |
| editor            | JS       | `packages/layout/editor`                                                                                                                                                                                                                                                                                                  |
| keyviz            | JS       | `packages/layout/{keyviz,layouts,format}`                                                                                                                                                                                                                                                                                 |
| generator         | JS       | `packages/layout/generator` (JavaScript)                                                                                                                                                                                                                                                                                  |
| optimizer         | JS       | `packages/analysis/{optimizer,corpus}`, `packages/features/emulator`                                                                                                                                                                                                                                                      |
| ergotype-engine   | JS       | `packages/features/ergotype-engine`, `_shared/ui/{ergotype,healthcheck,changelog,onboarding}`                                                                                                                                                                                                                             |
| ui-pages          | JS       | `_shared/ui`: `model_browser`, `prompt_editor`, `download_window`, `user_workflows`, `layout_manager`, `layout_editor_window`, `config_cleanup`, `error_dialog`, `personal_info_editor`, `paths_editor`, and the loose scripts that name neither metrics, hotstrings nor shortcuts; `packages/services/i18n` (JavaScript) |
| ai-common-policy  | Lua      | `packages/services/ai/src/common/engine`: `policy`, `prediction`, `request_plan`, `settings`, `agent`, and its loose files                                                                                                                                                                                                |
| ai-common-servers | Lua      | `packages/services/ai/src/common/engine`: `local_servers`, `api`, `ollama`, `bootstrap`, `runtimes`                                                                                                                                                                                                                       |
| ai-linux          | Lua      | `packages/services/ai/src/linux`, and what `linux/ai` holds beyond it                                                                                                                                                                                                                                                     |
| ai-macos-api      | Lua      | `packages/services/ai/src/macos`: `engine/api`, `adapters`                                                                                                                                                                                                                                                                |
| ai-macos-engine   | Lua      | `packages/services/ai/src/macos/engine`, all but `api`                                                                                                                                                                                                                                                                    |
| ai-macos-menu     | Lua      | `macos/ai/ui`, all but `menu/models`                                                                                                                                                                                                                                                                                      |
| ai-macos-models   | Lua      | `macos/ai/ui/menu/models`                                                                                                                                                                                                                                                                                                 |
| ai-windows-engine | AHK      | `packages/services/ai/src/windows`                                                                                                                                                                                                                                                                                        |
| ai-windows-ui     | AHK      | `windows/ai/ui`                                                                                                                                                                                                                                                                                                           |
| core-text-a       | Lua      | `_shared/core/text`, paths below it starting with a to m                                                                                                                                                                                                                                                                  |
| core-text-b       | Lua      | `_shared/core/text`, the other paths                                                                                                                                                                                                                                                                                      |
| core-shared       | Lua      | `_shared/core/{crypto,fs,i18n,lifecycle,logger,network,timing,ui}`                                                                                                                                                                                                                                                        |
| core-linux        | Lua      | `linux/core`, all but `process`                                                                                                                                                                                                                                                                                           |
| core-macos        | Lua      | `macos/core`, all but `process`                                                                                                                                                                                                                                                                                           |
| tool-ahk          | AHK      | the AutoHotkey lane of `tools/mutation` first (branch `mutation/tool-ahk`), then `windows/core`, all but `process` and the clipboard (branch `mutation/core-windows`)                                                                                                                                                     |
| layouts           | Lua      | `{_shared,linux,macos}/layouts`                                                                                                                                                                                                                                                                                           |
| layouts-windows   | AHK      | `windows/{layouts,menu,diagnostics}`                                                                                                                                                                                                                                                                                      |
| menu              | Lua      | `{_shared,linux,macos}/{menu,tray}`                                                                                                                                                                                                                                                                                       |
| diagnostics       | Lua      | `{_shared,linux,macos}/diagnostics`, `_shared/platform`                                                                                                                                                                                                                                                                   |
| settings          | Lua      | `{_shared,linux,macos}/{settings,onboarding,dictionary}`, `{_shared,linux,macos}/apps` except the Encryptor, `packages/services/i18n` (Lua)                                                                                                                                                                               |

Left alone tonight, other sessions change them: hotstrings, tap-hold, keyboard,
metrics, updater, the Encryptor, gestures, shortcuts, actions, and the process
and clipboard parts of core. Covered by no lot: Python, Go, Swift, Svelte, `tools/`.

## Rules of a lot

1. **Order.** Measure first (`--report`), then take the files that matter most to
   a user and have the most survivors. Finish a file at 100 % before the next.
2. **A test states behaviour.** Read the source and say in the test what the code
   promises; the mutant dies because the promise breaks. Never assert the source
   text, never copy the implementation into the test, never assert only that a
   call did not throw (skill `false-green-tests`). One table of cases that kills
   twenty mutants is better than twenty tests.
3. **Shared Lua** is tested once, in a contract of `_shared/tests/lua/` that both
   drivers' runners load, as the neighbouring contracts do.
4. **A mutant nothing can observe** is either dead code, removed in its own commit
   after proof, or an entry of `equivalents` with its reason. Never list a mutant
   because it is hard to kill. Never change the tool's operators to raise a score.
5. **A real bug found on the way** is fixed with skill `ship-fix`, in its own commit.
6. **New files only.** Tests go in NEW files beside the existing ones; no file is
   moved or renamed, and no existing test, limit or ratchet is weakened. What a
   new file needs in a shared or generated file (`tests/test_manifest.lua`,
   `run_all.ahk`, `suite.json`, `check-scans.json`, `_generated/`) goes in commits
   that hold nothing else, so the integrator can redo them. `TODO.md`, this
   plan, `package.json`, `stryker.config.mjs` and `tools/mutation/*.cjs` belong to
   the coordinator (`tools/mutation/ahk-lane.cjs` to the lot tool-ahk); report what
   they need. A lot's configuration is `tools/mutation/modules/<lot>.mutation.json`,
   or `<lot>.stryker.mjs` with its harness for JavaScript.
7. **AutoHotkey** costs most of a minute per mutant under Wine. Write the tests
   from the code and check that they pass
   (`node tools/test/run-ahk-wine-suite.cjs --files=<list>`); check by hand that
   each would fail on the mutants it is meant for, and mutate only samples.
   Say in the report which files were never mutated.
8. **Honest scores.** Report the measured score of each file, what was not run and
   what is left; a partial run is not a score of the module.
9. **No mutation run in GitHub Actions.** Everything runs in the containers.

## Left open

- `shared-literal-inventory`: a Lua table's own name counts among its keys, so 7 keys pass the 8-key floor. Counting fields only adds `AUTO_BLOCKER_TEXT` and `STATE_GETTERS` to `macos+linux.lua_table` and removes `FAIL_CLOSED`, `commands`, `payload` and `snapshot #2`: fix it in the change that shares the two added tables, as that ledger may only shrink.

## Proposed: a shell lane for the Linux installer

The 18 scripts of `linux/install` (2,323 lines) have no lane. Nothing below is implemented.

Operators worth their cost, each mutant first kept only if `bash -n` accepts it:

- negate an `if`, `elif` or `while` condition; swap `=`/`!=`, `-eq`/`-ne`, `-lt`/`-le`, `-gt`/`-ge`, `-z`/`-n`; turn a file test (`-e`, `-f`, `-d`, `-x`) into always true and always false;
- swap `&&` and `||`; drop a trailing `|| true`, `|| return` or `|| exit`;
- change `return N` and `exit N` (0 to 1, any other to 0); swap `break` and `continue`;
- empty a default (`${V:-x}` to `${V:-}`) and drop `-e`, `-u` or `pipefail` from `set`;
- unquote an expansion (`"$v"` to `$v`), only meaningful where a test uses a path with a space;
- delete a one-line command; make a `case` pattern match nothing.

Tests that name each script (naming is not running: coverage must confirm it):

| script                                         | checks of `tools/test/test-linux-*.cjs`, and other suites                                          |
| ---------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| `start_at_login.sh`                            | start-at-login, uninstall-sandbox; Lua and Python suites                                           |
| `launch.sh`                                    | Lua suites, the installed-tree fixtures                                                            |
| `compositor_focus.sh`                          | compositor-focus-install, public-names                                                             |
| `setup_permissions.sh`                         | arch-package, deb-package-owner, install-sandbox, package-setup, portable-commands                 |
| `ownership.sh`                                 | ownership-receipt, install-layout-registry, legacy-update-probes, package-setup, uninstall-sandbox |
| `ownership_schema.sh`                          | legacy-update-probes, uninstall-sandbox (constants only)                                           |
| `messages.sh`                                  | shell-messages, launcher-deps, package-setup                                                       |
| `xkb_helpers.sh`                               | ships-keylayout-converter, ci-evidence; `e2e_install.sh`                                           |
| `startup/desktop_entry.sh`                     | package-layout, public-names, start-at-login, uninstall-sandbox                                    |
| `startup/public_names.sh`                      | public-names, start-at-login                                                                       |
| `canonical_packs.sh`                           | canonical-pack-upgrade                                                                             |
| `layout_registry.sh`                           | install-layout-registry                                                                            |
| `config_home.sh`                               | start-at-login, uninstall-sandbox, public-names                                                    |
| `build_native_luv.sh`, `native_modules_env.sh` | network-runtime                                                                                    |
| `standalone_launcher.sh`                       | network-runtime                                                                                    |
| `native_source_build.sh`                       | source-toolchain                                                                                   |
| `stop_sessions.sh`                             | arch-package, package-setup                                                                        |

Smallest lane: the sandbox of the node lane, one mutant written into the script at a time, the checks listed per target in the module's configuration (no coverage at first), slowest last. As a normal user these checks run in seconds, except install-sandbox (about two minutes) and source-toolchain and uninstall-sandbox (about 15 s). uninstall-sandbox, install-sandbox and package-setup fail as root, so the lane must run as a normal user. Coverage can come later from `bash -x` with `BASH_XTRACEFD`.
