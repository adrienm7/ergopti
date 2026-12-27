# Resuming the mutation campaign

Written 27 December, 04:39 (Paris) from what is on GitHub; dev is `3d92237fb0`. A successor reads: `docs/plans/mutation-lots/README.md` on dev, this file,
the end of `conversation.md`, then the page of each lot ON ITS BRANCH (it is newer than the one on dev). Work not proven is on `mutation/<lot>-wip`.

## Notes

- The pre-push hook compares a new branch with all of dev, so a first push takes about an hour.
- The Node lane repair (a test that uses `vm` never gets the mutant) is awaited from `tools-maintainer-mutation`; it goes to dev first, then the `web-*` and Node lots measure.
- `tools-build-node` starts after `keyboard-languages` has landed on dev.
- Not started: `web-packages`, `tools-dev-bench` (also: the documentation asks for `sudo`, which empties `gate-user.env`), `tools-diagnostics-rest`, `tools-build-node`, then the lots to finish of the README.
- Bugs under way: modifier tap after a pause (`shortcuts-lua`, `shortcuts-macos`, `shortcuts-windows`); keyboard settings not restored or locked on macOS (`keyboard-macos-engine`).
- Fixed on `web-hotstring-editor-tests`, not on dev: six bugs of the hotstring editor.
- After every lot: sort `tools/build` and `tools/diagnostics` (`TODO.md`, branch `reorg/tools-build-diagnostics`).
- Bug under way: a sequence scoped to one app never fires when a longer one with the same prefix exists for another app. Lua: commit 4cdb8512 of `shortcuts-lua`; page `shortcut_sequences_engine.js`: `web-dialogs`; Windows `engine.ahk`, about lines 475 and 614: `shortcuts-windows`. The three must behave alike.
- **Serious, under way:** the workflow editor refuses save, test, approve and export on Linux and macOS (« bad_type /workflows »: the mark of JSON arrays is lost before `workflows/src/common/engine/model.lua:394`). `keyboard-linux` owns the whole fix (page, `editor_host.lua`, macOS menu, Linux bridge); to check on Windows too, the page is common.
- Reported, to check: Windows pending binding of `editor_host.ahk`: fixed (`4b4ac829`, `actions-workflows-windows`, not pushed; compare with the Linux fix); Linux `tap_hold/engine/engine.lua:71` memory leak (`keyboard-linux`).
- Fixed in `keyboard-linux`: pair engine memory leak, key lost while settings are saved, text messages of the action picker, workflow window closed.
- Commands without an absolute path: Linux `keep_awake.lua:130` (`shortcuts-lua`), Windows `user_actions.ahk:247` `chcp` (fixed by `actions-workflows-windows`, `0fc32306f0`, not pushed at 00:30). `test-absolute-command-paths.cjs` sees neither: it reads neither the text after `cmd /c` nor a script given to `sh -c` in an argument list. To extend with the tools lots.
- **Windows: every pause is refused on dev `ff096b65e4`** (a lost `return true` in `_Updater_CancelAsyncChecks`). `ci-green-3` lands the fix, with corrections of test files that are red on hosted Windows.
- The other session (« mutation fleet ») takes the lots to finish from the end of the README table: `metrics-linux` (`metrics-linux-end`), then `core-shared`, `hotstrings-linux`, `updater-windows`, going up. Never give those here.
- `tap-hold-windows`: about 45 commits in the hook at 00:38 (branch still at dev's start), quick scores 88 to 99.6 %, three Windows bugs fixed.
- Windows `ParseTomlFile` keeps a dotted key whole: `keys.KeyF = "ctrl"` under `[home_row]` is refused, macOS and Linux apply it. Reader: `core/text/engine/toml/helpers.ahk`, to give with `core-windows-b` or `core-windows` (whichever page lists it).
- `web-packages` given to the container of `web-hotstring-editor` at 00:57.
- `shortcuts-lua`: every file has tests, no official score yet; its about 100 proposed equivalents in `keyboard_shortcuts.lua` and `tap_keys.lua` are to be read closely before they are accepted.
- `rename-drill-lists` (`fd0d7bcb06`, fleet): take it with the next push to dev, unless `ci-green-3` has already landed its own fix.
- **`web-dialogs`: first lot nearly ready** (`d448c3b83c`): 8,564 mutants, 215 survivors, 97.5 %, three code fixes read by the coordinator and accepted. Under way before dev: a second, independent look at the survivors, the unreachable language editor of `action_picker`. Its container then takes `tools-dev-bench` (with the sudo fault of `install-cloud-host.sh`).
- `check-scans` is red on dev's own head `ff096b65e4` (two lots saw it): redo its records in the first push to dev.
- Web lots measure with `web-lots.measure.cjs` (`mutation/measure-web`) and dev's `node-*.cjs`; they do not need the repair. When the repair lands, adapt that script: `readNodeCoverage` and `scriptOwner` changed signature.
- **`keyboard-macos-adapters`: finished at 100 %** (10,213 mutants, 9,729 killed, 484 equivalents, 0 survivor, 9 bugs fixed). `e013c03e93` on GitHub, three closing commits in the hook. Before dev: a second reading of the 254 equivalents of `lease_controller.lua`, removal of dead code. Its container then takes `core-windows-b`.
- `privacy_settings_probe.lua` (lot `settings`): `sleep` without a path, fixed by `actions-macos-engine`. `apple_shortcuts_query.js`, shipped but loaded by nothing except two condemned probes: deleted with them by `tools-diagnostics-python`.
- `keyboard-macos-runtime` pushed `d82a0fc7`: about 6,290 killed of 11,488, most of the rest still to measure; three bugs fixed.
- Red on dev under Wine too, seen by four lots: `test_duration_transaction.ahk`, « real one-leaf publication preserves Boolean and future physical namespaces ». It is in the list of `ci-green-3`: check that its correction covers this case, not only hosted Windows.
- `shortcuts-lua` pushed `072d0b5b`: tests for every file, 5 bugs fixed, official measure running. `web-layout-editor` pushed `44661e8631`: about 600 tests, 9 bugs fixed, measure starting; it adds a source, `layout_editor/editor_view.js`. `gestures-windows`: 35 commits, push restarted at 01:31.
- « Purge »: both merges with dev on GitHub (`metrics-windows-end` `45e3a4dea7`, `metrics-macos-end` `f40df43ed4`). Feature commits next on the same branches: 8 for Windows, 20 for macOS. No measure yet; never tried on a real Mac or Windows.
- **Question for the maintainer:** when the backup folder was changed before a purge, the copy left in the old folder keeps the erased history (three systems). Nothing is changed until they decide.
- Purge texts (common, `fr.json`): none says every copy is erased, but `maintenance_confirm_purge` and `maintenance_purge_done` suggest it. Proposed, waiting for the maintainer: add to the confirmation « Les fichiers exportés et les copies laissées dans un ancien dossier ne sont pas effacés. » (21 languages).
- At each integration that removes a lot page and its TSV: `npm run -s test:code-quality-ratchet` on the whole tree (`dead_export` reads the TSV words).
- **Question for the maintainer:** on macOS and Linux, after a two-finger scroll, one finger left on the pad and then three fingers: the three-finger gesture is refused until every finger is lifted. No test or document wants it; Windows recognizes its own swipes. To try on a real trackpad before any change.
- `hotstrings-windows-end` on GitHub (`6b81b38f3e`, merged with `ff096b65e4`, hook passed). It changes the expectations of three TOML tests of dev: read that at integration. Tests of the 390 survivors follow, then the measure; 131 proposed equivalents to read closely.
- At 02:05, new work still only in the containers: `gestures-windows` (35), `keyboard-windows` (about 450 tests), `web-packages`.
- `tools-diagnostics-python` pushed `26c9578185`, not finished (91 to 100 % by group, three `number_row_*` files not measured). It changes workflows (`ci-macos.yml`, `remap-runtime-build.yml`, new `macos-helper-environment.yml`): read them before dev.
- dev is `0e16aa8071` since 02:52 (Windows pause fixed). Next push: `ci-green-3` of the orchestrator, then my first batch.
- **`tools-build-python-b`: finished, read and accepted for dev, `ba55f27837`** (99.99 %, one mutant pins the hash of an upstream file). At integration: ordinal of `ai-and-network/suite.json`, one `package.json` alias, dev's side of `check-scans.json` then record again. Its container takes `tools-diagnostics-rest`.
- **Question for the maintainer:** `packages/analysis/corpus/src/common/conversion_corpus.py`, offered by the site, maps many sequences to old layout shortcuts (« j’étais » → « gx★ », « âne » → « éêne »): which table is intended?
- `keyboard-macos-runtime` pushed `7d67ac92`: 9,651 killed of 11,554 (83.5 %), `config.lua` (1,471 mutants) still to measure, about 400 equivalents to have refuted by others. Trial merge with `285ffd3e7c`: 5,094 keyboard tests green, only conflict `code-quality-baseline.json` (`--shrink`).
- **`web-imports-palette`: finished, read and accepted for dev, `968f8ba146`** (96.9 % raw, every one of its 217 survivors has a reason; 12 bugs fixed). Its page and TSV stay (the web tool has no `--check-equivalents`). At integration: 55 `package.json` aliases, `shared-ui/suite.json`, dev's side of `check-scans.json`. Its container takes `tools-build-node`, leaving `build-word-context.cjs`, `build-dictionaries.cjs`, `hotstring-generators.cjs` until `keyboard-languages` has landed.
- **Node lane repair: NOT yet ready for dev.** `b88de0b3f7` + `72b1049e93` on `tools-maintainer-mutation-tests` still drop a script evaluated with `vm` under an absolute path (`scriptsOf` in `node-coverage.cjs` keeps only `file:` URLs): false survivors, real case `check-appimage-update.cjs:284`. A third commit is asked; then one squashed commit to dev, with the `check-scans` record made again.
- **`actions-workflows-lua`: finished, `8b0e3cc8`**, 100 % of 8,020 mutants with a reduced list of tests; shipped code read and accepted, six bugs fixed. Waits only for a second reading of its 162 equivalents by fresh agents: take the SHA that follows. Goes to dev BEFORE `keyboard-linux`, which adapts `workflow_editor_host_contract.lua`. Its container also takes `hotstrings-macos` (`mutation/hotstrings-macos-end`).
- **Windows lane fault, confirmed:** `included()` in `tools/mutation/ahk-runner.cjs` does not resolve `#Include %A_ScriptDir%/../…` (48 lines in the tests under `packages/`): the sources only a discarded test includes are lost, hence a fatal start or false survivors. `tools-maintainer-mutation` repairs it after the Node `vm` fault. Workaround: include the missing sources in `run_all.ahk` locally, uncommitted.
- `hotstrings-windows-end` pushed `f1f72d6958` (tests of the 390 survivors), measuring. At integration: remove its workaround in `run_all.ahk`; keep both corrections of `test_hotstring_files_steps.ahk` (`ci-green-3` changes it too); `npm run record:check-scans -- js-0219`.
- **First batch of the coordinator** (local branch `batch-1`, on `0e16aa8071`): `tools-build-python-b` then `web-imports-palette`, one squashed commit each, then the check-scans record. Checks running since 02:58. If this session is gone: redo it with the recipe of the README of the lots (only the two `_generated` files of the site and `check-scans.json` conflict).
- `keyboard-macos-adapters`: second reading done, 120 equivalents instead of 484, 19 bugs fixed in all; its push and final SHA are coming (GitHub `21e9562f` is not final). Its container began `core-windows-b`.
- `actions-macos-shortcuts` pushed `1891710583`: 91.41 %, 793 mutants still without test or proved reason: sent back to finish.
- Add `fd0d7bcb06` (`mutation/rename-drill-lists`, one test file) to the first batch: the « Rename drill » workflow is red on dev without it.
- `web-metrics` all on GitHub (`f974df0e43`, hook green, its three bugs fixed); official measure running, `data.js` at 93 % so far.
- Order of the pushes to dev, agreed at 03:18: `ci-green-3` (`a8492b5ee3`), then the Windows build repair with `mutation/ci-reds`, then the first batch of the coordinator.
- `keyboard-windows` all on GitHub (`ff923fb890`): its 46 files measured at 100 % one by one; final measure on the assembled branch done for 21 files (100 %), running for 25. Not the final SHA.
- At 03:28: `web-dialogs` (last push 00:50), `tools-dev-bench`, `tools-build-node`, `hotstrings-macos`, `core-windows-b` and most of `entry-points` are still only in their containers. `keyboard-windows` has four agents trying to refute its 418 equivalents.
- `web-dialogs`: 100 % (about 8,190 mutants, 0 survivor, its 215 candidates all handled), dev merged, page removed; local head `9cb7d5b697` in the hook since about 03:10. `tools-dev-bench` (`9eb71051a1`) is queued behind it.
- `entry-points`: push started again at 03:29 (`f756d2bac0`, 27 commits, about two hours), every red repaired one by one. `test_accented_shortcuts_emit_behaviour.ahk` was red once in the whole Windows suite and green alone twice: unstable under load, to watch on dev.
- **« Purger » is complete on GitHub on both systems**: `metrics-macos-end` `b7b84cb351`, `metrics-windows-end` `324122e6c5`, hooks green, the trials for a real Mac and Windows listed in the pages of the lots. Based on `ff096b65e4`; the new dev is merged with the next tests. macOS measure: 10 files of 67 judged. Windows measure waits for `ahk-runner.cjs`.
- `actions-workflows-windows` pushed `286dcdae86`: 93 to 100 % by file, five bugs fixed; sent back to finish its survivors and equivalents.
- **SERIOUS, Windows only, being fixed by `hotstrings-windows`:** a personal hotstring or description of about 3,000 characters makes PCRE raise and every personal hotstring is lost. Its lot's files are fixed; it now also repairs `core/text/engine/toml/` (`loader.ahk`, `inline_tables.ahk`, `helpers.ahk`): `core-windows` must start after that commit. 22 of 192 equivalents refuted by the second reading.
- `gestures-macos` pushed `9fee7f37a5`: **100 %** on its 19 files (6,267 mutants, 6,003 killed, 264 equivalents reviewed). It merges dev and removes its page; the SHA after that one goes to dev.
- `swift` (`mutation/swift-end`, never to dev): tests of the second pass pushed, one more bug fixed (`ManagedOllamaConnection.line`, a read that cuts CR/LF); complete measure started at about 03:45, about five hours.
- First batch, second try at 04:01 on `a8492b5ee3` (local branch `batch-1b` of the coordinator). First try: Windows, macOS, Linux green; two incomplete records only, now redone. `fd0d7bcb06` is no longer needed: dev repaired the « Rename drill » itself.
- `hotstrings-windows`: engine fix `28ab32d8ab` (local, pushed after the running push): texts up to 200,000 characters load, and a **second bug**, one damaged line (forbidden escape, duplicate key) lost every hotstring; that line alone is now left aside and the file keeps its bytes. It goes on with the same pattern in `ai/engine`, `menu/engine/helpers.ahk`, `toml/config_loader.ahk`, `layout_manager/editor_window.ahk`; `keyboard-windows` checks `layers/loader.ahk`; `hotstrings-macos` checks what macOS and Linux do with a damaged line (the shared decoder refuses the whole file).
- `tools-build-node` pushed `0e5cbd4ef6`, head `465505dcfb` being pushed: every file done, 110 equivalents read by another agent, bugs fixed in two generators and two importers; final measure to run.
- `tools-build-python-a` pushed `6253845f92`, `d2006faf9f` being pushed: 96 to 99.7 % by file, except `remap_runtime_build` (89 %, signing lines not judged); equivalents to refute and to list. For the maintainer: `--export-owned` and `--source-controls` of `remap_runtime_build` always refuse, files they need were never committed.
- `tools-diagnostics-rest`: first push done; second refused by the quality ratchet, being repaired.
- Asked at 04:04 to push what they hold: `entry-points`, `web-hotstring-editor`, `keyboard-linux`, `gestures-linux`.
- `keyboard-linux`: **complete measure at 100 %** (7,928 mutants on 19 files, 7,644 killed, 3 invalid, 281 equivalents). Head `2b1fae29df` (dev merged, page removed) being pushed; closing measure at 3,770 of 7,928. Goes to dev after `actions-workflows-lua`.
- `gestures-linux`: head `c3322ede07` being pushed; 18 files between 89 and 100 %, still `combo_emitter`, `mt_decoder`, `manager`.
- `web-hotstring-editor`: survivors all handled, dev merged, `0e91f2b924` being pushed at 04:05, final measure then (about 95 % before the last tests). `web-packages` (`6136864bd8`): about 97 % on 25 files; `build-apk.cjs` and `make-assets.mjs` must be measured with the Node lane, the web tool does not see their child process.
- **Node lane**: third commit `b2d562b1ef` read. Good for scripts evaluated under a bare path; it loses modules imported with a query (`?instance=`, `?fresh=`, used by the loaders of `tools/test/svelte-site/support/`): correction asked. The « tools » lots may measure with `b88de0b3f7` + `72b1049e93` + `b2d562b1ef`; not on dev before the correction. `ahk-runner.cjs` `included()` is repaired locally there, SHA to come.
- `keyboard-windows` confirmed the long text fault in `layers/loader.ahk` (3,000 characters lost every layer of the file) and fixed it (tested up to 100,000), in its next push.
- `gestures-windows`: `8c1e2b43` green on GitHub, three more commits going to `-wip`. Most files done; left: `config` (91.2 %, 77 survivors in the PowerShell worker), `screenshots.ahk`. Bug fixed `fa5a1e35` (a zone capture to a file).
- 04:19: the container of the coordinator restarted; nothing lost but the running check of the first batch, started again.
- About 04:20 several containers restarted (coordinator, `actions-workflows-lua`, `hotstrings-windows`, perhaps more). Pushes cut and started again. **Only in their container: the fix of the lost personal hotstrings (`28ab32d8ab`, `hotstrings-windows`), 27 commits of `entry-points`** (push refused again at about 04:10).
- `shortcuts-macos`: 28 files at 100 % with reduced test lists, head `eda922ae` being pushed at 04:29; then dev merged and a complete measure.
- `entry-points`: the push of 03:29 failed on one Linux test only, fixed; `18db6f9ffb` (28 commits) being pushed.
- `keyboard-macos-engine`: local head `886384550e`, 11 commits ahead of GitHub (`6a54fc7a5e`), in the hook since 02:56. Official measure slow: small files 791 of 1,621, `init.lua` 68 of 7,991 in 95 minutes; asked for reduced test lists first, then slices of `init.lua` for freed containers.
- `shortcuts-windows`: every file measured (86.8 to 100 % before the last tests), `9431659b3f` on GitHub, `fa066cd7` being pushed; survivors of `action_picker_webview` (107) and `auto_click_matcher` (36) in progress.
- Trap: `git push origin HEAD:…` sends commits made while the hook runs. Push a written SHA, from a worktree kept for pushes.
- `shortcuts-macos`: dev merged (`43a6c11b`), complete measure running (hours), its 557 equivalents being read by four fresh agents.

## Branches

| Branch | Last push | Commits not on dev | Head | Last subject |
| --- | --- | ---: | --- | --- |
| `mutation/actions-macos-engine-tests` | 27/12 03:28 | 78 | `d370f05018` | test(actions): drop a question asked before the last closing |
| `mutation/actions-macos-shortcuts-tests` | 27/12 02:51 | 69 | `1891710583` | docs(actions): record the second round shortcut action scores |
| `mutation/actions-workflows-lua-tests` | 27/12 02:32 | 76 | `8b0e3cc895` | chore(test): record what two checks read for the closed mutation lot |
| `mutation/actions-workflows-windows-tests` | 27/12 03:37 | 66 | `286dcdae86` | docs(actions): record the scores of the Windows actions and workflows lot |
| `mutation/core-shared-end` | 26/12 22:23 | 0 | `ff096b65e4` | test(tools): record what the site tests read |
| `mutation/entry-points-tests` | 26/12 23:02 | 2 | `b5527cfafc` | test(tools): select the Windows entry file without naming the product |
| `mutation/gestures-linux-tests` | 27/12 04:03 | 45 | `879ac2c849` | docs(mutation): record the scores of eighteen gesture files |
| `mutation/gestures-macos-tests` | 27/12 03:50 | 28 | `301c4f67b6` | docs(mutation): close the macOS gestures lot |
| `mutation/gestures-windows-tests` | 27/12 04:04 | 57 | `1b6ab9bc44` | test(gestures): list the settings and boot equivalents and update the lot page |
| `mutation/gestures-windows-wip` | 27/12 04:04 | 57 | `1b6ab9bc44` | test(gestures): list the settings and boot equivalents and update the lot page |
| `mutation/hotstrings-linux-end` | 27/12 02:18 | 0 | `0e16aa8071` | test(keyboard): end a worker of the suites whatever goes wrong |
| `mutation/hotstrings-macos-end` | 26/12 22:23 | 0 | `ff096b65e4` | test(tools): record what the site tests read |
| `mutation/hotstrings-windows-end` | 27/12 02:30 | 239 | `f1f72d6958` | chore(tests): record the new personal tests the preview masking check reads |
| `mutation/keyboard-linux-tests` | 27/12 02:00 | 37 | `58c2c505ae` | test(shortcuts): keep the workflow window tests in their own folder |
| `mutation/keyboard-macos-adapters-tests` | 27/12 02:52 | 102 | `fcda6f72af` | refactor(keyboard): count the retiring leases with the shared helper |
| `mutation/keyboard-macos-engine-tests` | 27/12 02:04 | 75 | `6a54fc7a5e` | refactor(test): prepare the real settings files in one place |
| `mutation/keyboard-macos-runtime-tests` | 27/12 03:59 | 71 | `ed205eba51` | test(keyboard): replace a listed binding and a set timing on a save |
| `mutation/keyboard-windows-tests` | 27/12 03:36 | 50 | `ea175997ec` | test(keyboard): kill five mutants that had been called equivalent |
| `mutation/metrics-linux-end` | 27/12 03:52 | 62 | `06ac1cc0b9` | test(metrics): assert the open record names its applications |
| `mutation/metrics-macos-end` | 27/12 03:23 | 152 | `b7b84cb351` | refactor(tests): give the ledger pass scenario its writer from a function of its own |
| `mutation/metrics-windows-end` | 27/12 01:50 | 273 | `324122e6c5` | docs(metrics): list what to try on a real Windows computer |
| `mutation/shortcuts-lua-tests` | 27/12 03:10 | 61 | `8b6e9ef613` | test(shortcuts): list the equivalent mutants of the shared and Linux shortcuts |
| `mutation/shortcuts-macos-tests` | 27/12 02:28 | 55 | `32a71b1617` | test(shortcuts): cover queued intent and a single scheduled native pause |
| `mutation/shortcuts-windows-tests` | 27/12 03:59 | 74 | `9431659b3f` | docs(tools): bring the Windows shortcuts mutation lot page up to date |
| `mutation/swift-end` | 27/12 04:05 | 171 | `ac558f41eb` | test(launcher): wait for the whole stage and the last bounded wait |
| `mutation/tap-hold-windows-tests` | 27/12 02:45 | 65 | `1c0ed85c05` | docs(mutation): say where the lot tap-hold-windows stands |
| `mutation/tools-build-node-tests` | 27/12 04:02 | 28 | `b590925530` | test(build): run the corpus size limit tests through the shared bash |
| `mutation/tools-build-python-a-tests` | 27/12 03:16 | 62 | `6253845f92` | test(tools): check the remap packaging refusals, messages and retirement |
| `mutation/tools-build-python-b-tests` | 27/12 02:03 | 49 | `ba55f27837` | test(tools): record what the repository URL check reads at the end of the lot |
| `mutation/tools-diagnostics-python-tests` | 27/12 03:57 | 39 | `a9b4c54eb0` | test(diagnostics): cover more refusals of the diagnostic scripts |
| `mutation/tools-diagnostics-rest-tests` | 27/12 04:18 | 42 | `49d975125c` | test(tools): record what the checks read with the split diagnostics tests |
| `mutation/tools-maintainer-mutation-tests` | 27/12 03:55 | 3 | `b2d562b1ef` | fix(mutation): follow a script evaluated under a bare path or a sourceURL |
| `mutation/web-dialogs-tests` | 27/12 00:50 | 37 | `d448c3b83c` | docs(repo): record the final measure of the web dialogs lot |
| `mutation/web-hotstring-editor-tests` | 27/12 00:26 | 49 | `fce87bee7e` | test(editor): register the checks of the sampled gaps |
| `mutation/web-imports-palette-tests` | 27/12 02:28 | 73 | `968f8ba146` | test(tools): record what the palette search test reads |
| `mutation/web-layout-editor-tests` | 27/12 03:50 | 77 | `263c84c569` | docs(tools): record the second round of layout editor scores |
| `mutation/web-metrics-tests` | 27/12 04:11 | 114 | `b1663fe920` | test(metrics): record what the new dashboard checks read |
| `mutation/web-packages-tests` | 27/12 03:18 | 41 | `6136864bd8` | docs(repo): record the state of the web packages mutation lot |
