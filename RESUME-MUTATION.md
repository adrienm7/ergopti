# Resuming the mutation campaign

## State on 31 December, 23:20 (Paris): read this first

Everything finished is on GitHub. A successor reads this section, the end of `conversation.md`, `mutation-brief.md`, then `TODO.md` of `round_mutation` (or `dev` once it has landed). The older text below is history.

**Quota:** the week renews on 5 January 2027, 04:00. Until then the maintainer wants the loop « long measure, then the tests its survivors need, then measure again », with frequent pushes, and no large new work.

**Landing order, by the main orchestrator (contact: `conversation.md`; it alone pushes `dev`):** `batch-5`, then `round_mutation`. On GitHub at `ed5a4ef799` it does NOT yet hold integration-23 (`aa45bee06d`), integration-24 (`f0e6d942e3`) nor `mutation/todo_today` (`80f8a280a9`): the main orchestrator has joined them on its machine and pushes them. Check with `git merge-base --is-ancestor`; if they never arrive, merge the three on `dev` yourself (23 gave 58 conflicts).

**Next join, `mutation/integration-25`:** start it from `dev` once `round_mutation` is there, merge each branch below one by one, solve conflicts once, run the whole Windows suite under Wine, push through the hook, announce it in `conversation.md`. What to watch for each one is in the notes below (lines that begin with « 25 », and older ones with « 24 » that did not enter 24).

- `coverage_windows_end` is joined by the main orchestrator (`windows_coverage_join`), not by 25.
- Finished: `maintainer_decisions`, `settings-windows-fin`, `proof_windows_hotstrings_b`, `repairs_shell`, `repairs_entry_points`, `repairs_todo_leftovers`, `menu_windows_frame_b`, `proof_windows_metrics_ingest`.
- Usable now, still being measured (the two settings replays have no commit of their own: their verdicts are in `replay/settings_windows_replay_a` and `_b` here), `ai-windows-engine-fin`, `repairs_ai_menu`, `repairs_diagnostics`, `repairs_lua_web_b`, `repairs_windows_network`, `metrics-linux-fin`, `tools-maintainer-mutation-fin`.
- Windows lots measured again with the repaired tool, pushing for the first time tonight: `proof_windows_hotstrings`, `_hotstrings_b`, `_gestures`, `_keyboard`, `_core`, `_menu`, `_menu_ui`, `_metrics_reader`. Each lot page gives what is open and its resume command; a last commit may hold the verdict store: leave that commit out of the join.

**Child sessions:** tag `ergopti-mutation`, environment `ergopti`. Archive one only when its branch is pushed and reported.

**Waiting for the maintainer (not urgent):** put back the simplification of `remap_runtime_build.py`, which needs the digests of reviewed sources renewed? Without a yes, never renew them.

**After integration-25:** kill the 4 survivors of the Linux clipboard (`field_report.lua` 25, 35, 36; 99.87 % of 2,986), measure again the clipboard sources of `core-macos`, `menu-windows`, `menu-windows-tray-clipboard`; switch on the gate of moved equivalents (`waiting_patches/`); measure what changed since each lot; Swift waits for a real Mac, 148 Go mutants need one.

### Notes of the orchestrator, as they are

web_tools_end joined. Still to write in the OS pages:
- Linux: run-linux-updater-{temp,archive}-native, run-linux-managed-http-native, run-linux-nix-native, run-linux-portable-network-native (.cjs), simplified, never run whole here.
- macOS: macos-layout-bundle-native.cjs.
- README of lots: outside_lots_web_tools 100 % over 13,762.
TO START when a container ends: session_01PC2jcpJbRdX6CRGD5BsCGp (manifest_menu 8/8), send it one message.
Shards 3-7: JqsKfJpXicAJ7H3B, p26VBw3BjaUkNd4Rw, onHXsEEiz1p1GeoUj, pKRnk1gtSmapKLyra, qww21mpbjyW9fPngm (prefix session_01PC2jc...).
QUEUED: wider pass of ssRi8fPay2qweeUTF (archived): the Linux Lua survivors against the whole linux suite, ~7 h, split in two containers (core-shared + core-text / the others) + `<` -> `<=` sorts with four elements (file_system.lua:1557, scope.lua:125, keyboard_shortcuts.lua:214, bindings.lua:1094, migrate.lua:108) + reason of shortcuts keyboard_shortcuts.lua:83.
For the final report: Lua/Go equivalents judged again so far: linux+go 2,679 -> 15 fell.
From repairs_powershell, to repair next (one container, with others): proxy exceptions of Windows' own settings ([::1], a:80, 10.0.0.0/8) refuse the route (Get-ErgoptiStaticRoutes, _SystemProxy_NativeBypassIsUsable) like NO_PROXY did; former name still sent: ErgoptiPlus-Changelog/1.0, -Layouts/1.0, -Diagnostics; unused CURRENT of the staging worker.
- 24: 8d6dce72d6 (revert) put back dev's remap_runtime_build.py, core_sdk/*, number_row_native_causal.py and their tests/configs of 70c95f7def. To land them again the pins of reviewed sources must be renewed (repin_reviewed_sources.py --write): only with the maintainer's yes. The duplicate guard of number_row_native_causal.py stays.
- test_ollama_acquisition_corners.ps1: fixed 60 ms wait, red under load.
- settings-windows 7d1a554525 to join in 24.
- 24: mutation/maintainer_decisions 19070d94d9 (3 decisions; check test-mutation-layout-editor-systems expectation 'n'; real-machine: layout editor preview under Every OS; stale pins of number_row companion + 7 digests of source-input-review: with the same maintainer yes). field point requalify_cohorts removed.
- 24: ai-windows-engine-fin a4df130ad2 (finished 100 %, README; real machine list: SSPI/PAC, Outlook, Backspace out of plane, managed Ollama install/uninstall linked folder, curl accents, pause during local search). blind-sources.cjs lacks in check-scans (record).
- Proof sessions (Windows lots without --prove-kept): rPNyJ2UqaLssgUF7U hotstrings, qtDnHX5Xj6aQiWESi gestures+shortcuts, tAVsuhbtovJmNuCh3 keyboard+process (CREATED, NOT STARTED: limit; send one message after next archive). Left to launch: core-windows-{fs-text,lifecycle,net-logger,ui}, diagnostics-windows-{diag,platform}, menu-windows-{tray-clipboard,ui,engine}, metrics-windows-{display,reader,ingest}.
- Tell them when integration-23 is on origin.
- tAV started (msg sent). Core proof launched too. repairs_updater final 610b6281f4 for 24 (page repairs-updater.md in README; TODO: _Updater_ReportSwapAttempts refused deletion, test_clipboard_native_open_owner unstable; TODO_v3 --rejudge-doubtful windows lane; real machine Windows 4 points; five configs widen).
- 24: lua_equivalents_macos_c 814e1948cd (final). proof_windows_menu launched. Diagnostics proof left (repairs_diagnostics holds them).
- 24: lua_equivalents_linux_menu 32c9b297ae (final, archived; 1 slot free)
- manifest_menu parts 3-8 done (4 survivors with owner qbkau); parts 1-2 owner's. proof_windows_hotstrings_b launched (template + expander). macos_d (poWy) pushes its last branch without 23.
- 24: lua_equivalents_macos_d a057fccd00 (final, archived; repairs the 60 ms ps1 wait). metrics ingest+display launched on proof_windows_metrics_ingest.
- 31 Dec 16:50 maintainer: ~10 % weekly quota left until 5 Jan 04:00: containers COMPUTE, only small tests/repairs. Sessions told (brief's last section). TODO of dev must always stay up to date: branch mutation/todo_today 56f9f22d90 (block « State on 31 December »); put the same block in 24's TODO and update at each step.
- As reports of STOP sessions arrive: verify SHA, archive, no new code containers. diagnostics-windows proof still to launch (compute).
- 24: repairs_diagnostics 01878d46f1 (then its proof run of all diagnostics-windows). TODO: macOS/Linux refuse rebuild of a partition for one damaged typing row (tests pin); Windows text delay stops the read. Real Windows: "skip" while an input probe opens; forced crash report.
- integration-23 aa45bee06d + todo_today 56f9f22d90 on GitHub, announced.
- 24: coverage_windows_end e94e620d57 (99.92 %, 128 left; floor 128; field: Windows metrics prefetch with linked data folder, new metrics identity at first start). Not fixed: key-combination-cohorts-run « a run past its time is killed » flaky under load (check removed by maintainer_decisions?); emoji_catalogue.js never judged. Archived.
- 24: repairs_ai_menu 54fc5be9ec (goes on measuring its 5 files; left.md in coordination replay/repairs_ai_menu with real-machine trials)
- 24: tools-maintainer-mutation-fin 1ed97fccd9 (goes on: tools-codegen/tools-lib 34 sources, nine new files)
- 24: repairs_shell 3c549be12c (final, archived; left.md on coordination with 3 machine lists; TODO: RemapLeaseGuardian.swift 0700 on ~/Library/LaunchAgents macOS 11/12)
- 24: lua_equivalents_whole_suite 743614df2a (final, archived; 2,670 Linux entries, 5 fell in all; migrate.lua:108 already in macos_d)
- 24: repairs_entry_points b75eacaf5e (final, archived; TODO: 10 mutants of Ergoptia.ahk not judged + 7 dead entries of hotstrings-linux-daemon.mutation.json; conflict expected on lot page with doubtful_kills_macos; removes TODO item « Linux without its tap-hold engine »; real-machine lists on page)
- 24: repairs_lua_web_b d9057bbd93 (goes on measuring; at the join take ITS runner.ahk + measure again, 2 tests of test_workflow_failed_start.ahk pin the old fault; left.md on coordination)
- 24: equivalents_moved_places 7c7b533a16 (final, archived; TODO: 19 moved Windows numbers, 7 to read, 19 naming nothing/twice, then switch the gate on: waiting_patches/equivalents_moved_places_gate.patch; left.md)
- 24: ai-windows-engine-fin 4757d4cf4a (goes on measuring lines since a4df130ad2; TODO: « .Get(Name,0) is Integer » then [Name] in layout_rows_policy, program_providers, quit_admission, http_client, source_emulation, source_store; Stop with custom Ollama port left on purpose)
- 24: lua_equivalents_linux_platform 8f40f9a4ab (final, archived; 1,338 judged, 24 fell)
- 24: repairs_todo_leftovers ca405c183b (final, archived; ticks on its page docs/plans/mutation-lots/repairs_todo_leftovers.md; DUPLICATE with repairs_entry_points fd69aa5a58: « Linux without its tap-hold engine » done twice, choose one at the join; TODO: KLWV_Close/Hide without Critical, json_extract without json_valid in reader/db.ahk; test_encryptor_gaps + clipboard_clear_receipt never red again)
- 24 (/home/runner/i24, on 23, WITHOUT dev): joined repairs_updater, lua_equivalents_{macos_c,macos_d,linux_menu,linux_platform,whole_suite}, equivalents_moved_places. Being recorded + pushed (push24.sh/.log), 31 Dec 19:35.
- For 25, conflicts heavy, do ONCE after dev holds 21+22(+23): maintainer_decisions, coverage_windows_end, settings-windows-fin, repairs_diagnostics, repairs_ai_menu (6 in ai-macos-menu config), repairs_shell, repairs_entry_points, repairs_todo_leftovers, repairs_lua_web_b, ai-windows-engine-fin, tools-maintainer-mutation-fin, repairs_windows_network, proof_windows_*, menu_windows_frame_b. Helpers m24.sh, theirs.py.
- startup_smoke_boot: after push24 of da8f4e9ff3, measure its mutants (entry-points.mutation.json --file); 25 = heavy joins after dev holds 23. todo_today c02e7af546.
- 25: proof_windows_metrics_ingest 3846d35ad8 (100 % of 781; then measures display.ahk + tray_menu_style on leftovers)
- 25: menu_windows_frame_b 14d2c06aed (final, archived, 100 %: manifest_menu 6067 + 10 engine files 3138 + tray adapter 423; known survivors 0 now -> TODO; Real Windows: start then AI/Shortcuts/Layout menus, click each of two rows with one caption; TODO_v3: MenuCapability_Register + 5 test-only functions)
- main (21:01): 23+24+todo_today c02e7af546 joined in round_mutation; lands after batch-5 (~21:50). startup_smoke_boot on 24: 155/164, 8 survivors are the ports, killed by repairs_entry_points tests (in 25); my changed lines all killed.
- TODO next version: manifest_menu survivors done; measure again core-macos, linux-process, menu-windows, menu-windows-tray-clipboard for the clipboard (tests not selected since they moved; repaired by round_mutation). lua-lane read-last-output fault repaired by unstable-tests-causes: figure of effect on Lua scores to come.
- 25: repairs_windows_network 78692f42d5 (goes on measuring points 4-5). Real Windows: proxy with exceptions [::1];a:80;10.0.0.0/8;<x>. TODO: prepare-linux-managed-http-snapshot.py unnamed bound; maintainer (minor): run_native.py former name kept on purpose, « -Layouts/1.0 » « -Changelog/1.0 » version that never existed.

- 25: proof_windows_hotstrings_b e1d7c7d8fa (final, archived, 100 % of 11,813; at the join keep integration-23's side for what it took from ac7f0fab97 and f483fc36a8; real Windows: the 18 tests listed on its page)
- 25: settings_windows_replay_b finished (archived, no branch): 6,547 mutants, 0 survivors; 8 listed equivalents fell, their entries are to remove by the owner of settings-windows-fin: engine/io.ahk 901 (2), engine/migration/unused_keys.ahk 150 (2) and 152 (4); see replay/settings_windows_replay_b
- 25: settings-windows-fin febe26ec4c (final: 28,246 mutants, 0 survivors; the 8 fallen entries of replay B are off the list). At the join with coverage_windows_end: finish.ahk has 7 survivors, their tests are ready on the lot page; webview.ahk to judge; migrate.ahk 1530 equivalent wants a second reader; run record:check-scans.
- 25: proof_windows_metrics_ingest is now ed75eecd86 (holds repairs_todo_leftovers ca405c183b; display.ahk 775, menu_style.ahk 261, ingest.ahk 571: all 100 %); it goes on with event_id, sql_append, constants, editor, rebuild, webview
- 25: proof_windows_gestures: join a11889da28, NOT its last commit 4437873b92 (verdict store alone); still measuring
- 25: proof_windows_core: join 4d8a72ca8c, NOT its last commit 88611df071 (verdict store alone); still measuring
- 25: proof_windows_menu (clipboard, rest of the tray and engine): join b2ab5ad513, NOT its last commit e33395beb9 (verdict store alone); still measuring
- 25: proof_windows_hotstrings (first half): join 36cd0d17de, NOT its last commit e5dfde831e (verdict store alone); still measuring
- 25: proof_windows_keyboard (keyboard + process; holds the repair of the bounce bug on layer keys): join 5572fcd826, NOT its last commit 764bbf0d61 (verdict store alone); still measuring
- 25: proof_windows_menu_ui: join fc4c1ff770, NOT its last commit 2716e16783 (verdict store alone); still measuring
- 25: proof_windows_metrics_ingest final dd005f9c99 (archived; recording, display, view, rebuild, editor: all 100 %, 0 survivor). TODO: unstable test_no_coauthor_in_commits.ahk « missing repository is a failure »; webview.ahk equivalent of KLWV_OnFullBuildTerminal read a second time by the orchestrator: it holds
- 25: repairs_ai_menu final 75c8aba157 (archived, 5 Windows files 8,027 mutants 0 survivor, macOS api_panel.lua 100 %; its left.md is out of date but for the real-machine trials). TODO: unstable test_hotstring_tooltip_hold.ahk « typing under a preview arms nothing while waiting »: judge again the kills it alone names
- 25: tools-maintainer-mutation-fin final e81c599c70 (archived; lanes 100 %; tools-lib: 31 survivors to read one by one + 3 mutants of repo-paths.cjs 62, 79, 156 without verdict, ~114 min each). Its touch-keyboard figures (66.70 %) are NOT open work as they stand: that code is at 100 % in integration-24 by the lots codegen-touch-boards and codegen-touch-pen; drop those lines of its survivors.tsv at the join, measure those two lots again. Also measure its nine new files after the join
- 25: proof_windows_menu FINAL (archived): join up to 306050ffba WITHOUT e33395beb9 and the tip 6843067c7f (verdict archives; such an archive in the tree turns four JS checks red, so leave them out of every proof branch). 5,152 mutants, 0 survivor: password.ahk, the Windows clipboard (2,462), six tray files. So the clipboard is done on the three systems but for the 4 Linux survivors. Tool oddity: menu_font.ahk 193, 268, 272 « not judged » beside others, killed when alone
- 25: proof_windows_hotstrings FINAL 18b8a7598e (archived; 21,898 mutants, 0 survivor; two Windows notice bugs fixed: 9d69583216, ee369c1225). Leave out e5dfde831e and dfce1c82ab together (store added then removed). check-scans conflicts. TODO: uninstall_removal.test.cjs is red under umask 022. Real Windows: « Do not disturb » on, damage one line of personal_hotstrings.toml, reload, turn it off, reload: the notice must come
- 25: proof_windows_metrics_reader: 7c8025a174 (still measuring rebuild.ahk and db.ahk; rebuild.ahk is already at 100 % on proof_windows_metrics_ingest; verdicts in replay/proof_windows_metrics_reader)

## Older text, 27 December


Written 27 December, 13:10 (Paris) from what is on GitHub; dev is `5c80b01759`. A successor reads: `docs/plans/mutation-lots/README.md` on dev, this file,
the end of `conversation.md`, then the page of each lot ON ITS BRANCH (it is newer than the one on dev). Work not proven is on `mutation/<lot>-wip`.

## Notes

- The pre-push hook compares a new branch with all of dev, so a first push takes about an hour.
- The Node lane repair (a test that uses `vm` never gets the mutant) is awaited from `tools-maintainer-mutation`; it goes to dev first, then the `web-*` and Node lots measure.
- Not started: `web-packages`, `tools-dev-bench` (also: the documentation asks for `sudo`, which empties `gate-user.env`), `tools-diagnostics-rest`, `tools-build-node`, then the lots to finish of the README.
- Bugs under way: modifier tap after a pause (`shortcuts-lua`, `shortcuts-macos`, `shortcuts-windows`); keyboard settings not restored or locked on macOS (`keyboard-macos-engine`).
- Fixed on `web-hotstring-editor-tests`, not on dev: six bugs of the hotstring editor.
- After every lot: sort `tools/build` and `tools/diagnostics` (`TODO.md`, branch `reorg/tools-build-diagnostics`).
- **Serious, under way:** the workflow editor refuses save, test, approve and export on Linux and macOS (« bad_type /workflows »: the mark of JSON arrays is lost before `workflows/src/common/engine/model.lua:394`). `keyboard-linux` owns the whole fix (page, `editor_host.lua`, macOS menu, Linux bridge); to check on Windows too, the page is common.
- Reported, to check: Windows pending binding of `editor_host.ahk`: fixed (`4b4ac829`, `actions-workflows-windows`, not pushed; compare with the Linux fix); Linux `tap_hold/engine/engine.lua:71` memory leak (`keyboard-linux`).
- Fixed in `keyboard-linux`: pair engine memory leak, key lost while settings are saved, text messages of the action picker, workflow window closed.
- Commands without an absolute path: Linux `keep_awake.lua:130` (`shortcuts-lua`), Windows `user_actions.ahk:247` `chcp` (fixed by `actions-workflows-windows`, `0fc32306f0`, not pushed at 00:30). `test-absolute-command-paths.cjs` sees neither: it reads neither the text after `cmd /c` nor a script given to `sh -c` in an argument list. To extend with the tools lots.
- **Windows: every pause is refused on dev `ff096b65e4`** (a lost `return true` in `_Updater_CancelAsyncChecks`). `ci-green-3` lands the fix, with corrections of test files that are red on hosted Windows.
- The other session (« mutation fleet ») takes the lots to finish from the end of the README table: `metrics-linux` (`metrics-linux-end`), then `core-shared`, `hotstrings-linux`, `updater-windows`, going up. Never give those here.
- Windows `ParseTomlFile` keeps a dotted key whole: `keys.KeyF = "ctrl"` under `[home_row]` is refused, macOS and Linux apply it. Reader: `core/text/engine/toml/helpers.ahk`, to give with `core-windows-b` or `core-windows` (whichever page lists it).
- `rename-drill-lists` (`fd0d7bcb06`, fleet): take it with the next push to dev, unless `ci-green-3` has already landed its own fix.
- `check-scans` is red on dev's own head `ff096b65e4` (two lots saw it): redo its records in the first push to dev.
- Web lots measure with `web-lots.measure.cjs` (`mutation/measure-web`) and dev's `node-*.cjs`; they do not need the repair. When the repair lands, adapt that script: `readNodeCoverage` and `scriptOwner` changed signature.
- `privacy_settings_probe.lua` (lot `settings`): `sleep` without a path, fixed by `actions-macos-engine`. `apple_shortcuts_query.js`, shipped but loaded by nothing except two condemned probes: deleted with them by `tools-diagnostics-python`.
- Red on dev under Wine too, seen by four lots: `test_duration_transaction.ahk`, « real one-leaf publication preserves Boolean and future physical namespaces ». It is in the list of `ci-green-3`: check that its correction covers this case, not only hosted Windows.
- « Purge »: both merges with dev on GitHub (`metrics-windows-end` `45e3a4dea7`, `metrics-macos-end` `f40df43ed4`). Feature commits next on the same branches: 8 for Windows, 20 for macOS. No measure yet; never tried on a real Mac or Windows.
- **Question for the maintainer:** when the backup folder was changed before a purge, the copy left in the old folder keeps the erased history (three systems). Nothing is changed until they decide.
- Purge texts (common, `fr.json`): none says every copy is erased, but `maintenance_confirm_purge` and `maintenance_purge_done` suggest it. Proposed, waiting for the maintainer: add to the confirmation « Les fichiers exportés et les copies laissées dans un ancien dossier ne sont pas effacés. » (21 languages).
- At each integration that removes a lot page and its TSV: `npm run -s test:code-quality-ratchet` on the whole tree (`dead_export` reads the TSV words).
- **Question for the maintainer:** on macOS and Linux, after a two-finger scroll, one finger left on the pad and then three fingers: the three-finger gesture is refused until every finger is lifted. No test or document wants it; Windows recognizes its own swipes. To try on a real trackpad before any change.
- `hotstrings-windows-end` on GitHub (`6b81b38f3e`, merged with `ff096b65e4`, hook passed). It changes the expectations of three TOML tests of dev: read that at integration. Tests of the 390 survivors follow, then the measure; 131 proposed equivalents to read closely.
- At 02:05, new work still only in the containers: `gestures-windows` (35), `keyboard-windows` (about 450 tests), `web-packages`.
- dev is `0e16aa8071` since 02:52 (Windows pause fixed). Next push: `ci-green-3` of the orchestrator, then my first batch.
- **`tools-build-python-b`: finished, read and accepted for dev, `ba55f27837`** (99.99 %, one mutant pins the hash of an upstream file). At integration: ordinal of `ai-and-network/suite.json`, one `package.json` alias, dev's side of `check-scans.json` then record again. Its container takes `tools-diagnostics-rest`.
- **Question for the maintainer:** `packages/analysis/corpus/src/common/conversion_corpus.py`, offered by the site, maps many sequences to old layout shortcuts (« j’étais » → « gx★ », « âne » → « éêne »): which table is intended?
- **`web-imports-palette`: finished, read and accepted for dev, `968f8ba146`** (96.9 % raw, every one of its 217 survivors has a reason; 12 bugs fixed). Its page and TSV stay (the web tool has no `--check-equivalents`). At integration: 55 `package.json` aliases, `shared-ui/suite.json`, dev's side of `check-scans.json`. Its container takes `tools-build-node`, leaving `build-word-context.cjs`, `build-dictionaries.cjs`, `hotstring-generators.cjs` until `keyboard-languages` has landed.
- **Node lane repair: NOT yet ready for dev.** `b88de0b3f7` + `72b1049e93` on `tools-maintainer-mutation-tests` still drop a script evaluated with `vm` under an absolute path (`scriptsOf` in `node-coverage.cjs` keeps only `file:` URLs): false survivors, real case `check-appimage-update.cjs:284`. A third commit is asked; then one squashed commit to dev, with the `check-scans` record made again.
- **`actions-workflows-lua`: finished, `8b0e3cc8`**, 100 % of 8,020 mutants with a reduced list of tests; shipped code read and accepted, six bugs fixed. Waits only for a second reading of its 162 equivalents by fresh agents: take the SHA that follows. Goes to dev BEFORE `keyboard-linux`, which adapts `workflow_editor_host_contract.lua`. Its container also takes `hotstrings-macos` (`mutation/hotstrings-macos-end`).
- **Windows lane fault, confirmed:** `included()` in `tools/mutation/ahk-runner.cjs` does not resolve `#Include %A_ScriptDir%/../…` (48 lines in the tests under `packages/`): the sources only a discarded test includes are lost, hence a fatal start or false survivors. `tools-maintainer-mutation` repairs it after the Node `vm` fault. Workaround: include the missing sources in `run_all.ahk` locally, uncommitted.
- `hotstrings-windows-end` pushed `f1f72d6958` (tests of the 390 survivors), measuring. At integration: remove its workaround in `run_all.ahk`; keep both corrections of `test_hotstring_files_steps.ahk` (`ci-green-3` changes it too); `npm run record:check-scans -- js-0219`.
- **First batch of the coordinator** (local branch `batch-1`, on `0e16aa8071`): `tools-build-python-b` then `web-imports-palette`, one squashed commit each, then the check-scans record. Checks running since 02:58. If this session is gone: redo it with the recipe of the README of the lots (only the two `_generated` files of the site and `check-scans.json` conflict).
- Add `fd0d7bcb06` (`mutation/rename-drill-lists`, one test file) to the first batch: the « Rename drill » workflow is red on dev without it.
- **« Purger » is complete on GitHub on both systems**: `metrics-macos-end` `b7b84cb351`, `metrics-windows-end` `324122e6c5`, hooks green, the trials for a real Mac and Windows listed in the pages of the lots. Based on `ff096b65e4`; the new dev is merged with the next tests. macOS measure: 10 files of 67 judged. Windows measure waits for `ahk-runner.cjs`.
- `swift` (`mutation/swift-end`, never to dev): tests of the second pass pushed, one more bug fixed (`ManagedOllamaConnection.line`, a read that cuts CR/LF); complete measure started at about 03:45, about five hours.
- Asked at 04:04 to push what they hold: `entry-points`, `web-hotstring-editor`, `keyboard-linux`, `gestures-linux`.
- **Node lane**: third commit `b2d562b1ef` read. Good for scripts evaluated under a bare path; it loses modules imported with a query (`?instance=`, `?fresh=`, used by the loaders of `tools/test/svelte-site/support/`): correction asked. The « tools » lots may measure with `b88de0b3f7` + `72b1049e93` + `b2d562b1ef`; not on dev before the correction. `ahk-runner.cjs` `included()` is repaired locally there, SHA to come.
- Trap: `git push origin HEAD:…` sends commits made while the hook runs. Push a written SHA, from a worktree kept for pushes.
- **First batch**: `tools-build-python-b` + `web-imports-palette`, every gate green on `a8492b5ee3` at 04:45; put on `3d92237fb0` and checked again, then pushed to dev. The orchestrator waits for it.
- **`gestures-macos` finished**: `301c4f67b6`, 100 % (6,267 mutants), page removed, hook passed. To bring to dev in the second batch. Its container now does `updater-lua` (`mutation/updater-lua-end`).
- **Finished, to bring to dev in the second batch** (all 100 %): `gestures-macos` `301c4f67b6`, `tools-build-node` `aa89fb714e` (4,962 mutants), `keyboard-macos-adapters` `07dc8f0e27` (9,645 mutants, 19 bugs; dev not merged in it, only the two generated site files conflict; bring it before the two other macOS keyboard lots).
- Second batch: worktree `/home/runner/wt2` of the coordinator, branch `batch-2`; the shipped code of the three lots has been read and accepted (04:54).
- The container of the coordinator restarted at 04:19 and 05:02: both times only the running check was lost. Several lots saw the same; checks already passed on the same commit are taken again.
- Trap: a `git worktree` has a `.git` file with an absolute Linux path that Wine cannot read (`test_entry_boot` red). Verify and push from a real clone.
- Tool defects given to `tools-maintainer-mutation`: Node modules imported with a query; `included()` of `ahk-runner.cjs`; text of an AHK continuation section woven as code (`radio_actions.ahk:41`); constant tables without coverage under LuaJIT.
- **Priority for dev: `hotstrings-windows` `92485773c1`** (whole branch, hook green). It fixes the loss of all personal Windows hotstrings (a text over about 3,000 characters, or one damaged line). The fix does not apply alone. Squash on `3d92237fb0`: three conflicts, all generated or recorded (`data_keys.json`, `site_content.json`, `check-scans.json`): dev's side, `npm run gen`, `npm run record:check-scans` with `js-0219`. It also rewrites the Windows engine: four fresh readers are reviewing the shipped code before it goes to dev (started 05:25). Its measure (43,479 mutants) is running.
- Purge, macOS bug fixed (still local, next push of `metrics-macos-end`): a `data.sql` that could not be read was taken for an empty file, so a purge asked by another device was recorded as done while this Mac kept the text. One of its two commits is in `apps/ergoptia/src/macos/core/fs/adapters/ledger_rewrite_files.lua`. Measures: macOS 28 of 67 files; Windows more than 9,000 mutants never judged.
- **macOS and Linux still lose every personal hotstring for one damaged line** (`"a" = "bad \q"`, shared Lua reader refuses the whole file): given to the container of `hotstrings-macos`, on top of `92485773c1`.
- **`keyboard-linux` finished: `2b1fae29df`, 100 %** (7,928 mutants, 7,644 killed, 281 equivalents, 3 invalid, `--check-equivalents`, exit 0), whole hook green. To dev after `actions-workflows-lua`; then its container adapts the workflow editor contract. Shipped files outside its page to read: `editor_host.lua`, `user_workflows/script.js`, the macOS menu `user_workflows.lua`, `tap_hold/engine/engine.lua`. Workflow editor fix never tried on a real Mac. Its container now runs slices 2 and 3 of `init.lua` and `tap-hold`.
- **Lua measures about 40 times faster**: `nearest-killers.cjs` at the root of the branch `coordination`, loaded with `node -r <absolute path>/nearest-killers.cjs tools/mutation/run.cjs …`. Real fix in `lua-lane.cjs` given to `tools-maintainer-mutation`.
- `tools-dev-bench`: `8025af4b97` (Node 100 % of 3,514; Python 98 to 100 %, survivors explained but not recorded; Lua benches not measured): its container finishes it, then takes `menu-windows`. **Privacy point to settle: `npm run sync:ahk` can copy the private AHK file whole into the public tree.**
- **Second batch assembled in `wt2`** (branch `batch-2`, local): gestures-macos, tools-build-node, keyboard-macos-adapters, hotstrings-windows (`9f034aac83`), web-dialogs (`3023d22361`); its check-scans record is being written, then verify from the main clone. Third: actions-workflows-lua, keyboard-linux, actions-macos-engine (100 %, `07dedb00f2` not on GitHub yet).
- `shortcuts-windows`: `71ddcd31` on GitHub (survivors of the picker and the matcher handled); final measure of the 22 files running, then its equivalents.
- `test_ollama_managed_origin.ahk` is unstable under load (two cases red in the whole suite, green alone).
- **`actions-macos-engine` finished: `07dedb00f2`, 100 %** (9,166 mutants, 275 equivalents read twice, 13 bugs). Shipped code read and accepted; third batch. Its container corrects three leftovers on `mutation/actions-macos-engine-after`, then `ai-linux`.
- Suspicions given out: Windows key pairs (`combinations.ahk:1768`, `:1494`), Windows workflow editor binding, macOS AI pairs with the AI off, `owner.lua` nested start.
- **`tools-diagnostics-python`: `48ee5bf46f`, 99.98 % of 35,181 mutants**, four bugs; merging dev and removing its page, final SHA to come; then `diagnostics-windows`.
- `tools-maintainer-mutation`: `d87d26a9` on GitHub, not finished. **Repaired Windows tool: `git show 9111a20c:tools/mutation/ahk-runner.cjs`** (uncommitted in each lot). `?instance=` repaired: `09722c96`. Still to come: rest of `included()`, Lua order, AHK continuation sections.
- `tap-hold-windows`: `668bb654` on GitHub, hook green; final measure 8 of 12 files at 100 %, four slow ones left; three bugs. Windows refuses a dotted key (`keys.KeyF` under `[home_row]`) that macOS and Linux apply: given to `hotstrings-windows`.
- **First batch on dev: `97bbb845ee`** (06:01). Second batch: seven lots, branch `batch-2v` of the main clone, being verified since 06:02.
- **`web-packages` ready: `b0db5d865e`** (every file 100 % of what can be observed, 110 equivalents read again), page and TSV stay; third batch. `web-hotstring-editor` `2e7244f2ff` in its final measure. `settings` started: `mutation/settings-end`.
- For Adrien: his decision of 24 December (« One SendInput call stays in the Windows app », for an accepted prediction typed in a terminal) keeps code nothing calls today; entry in TODO.md of `mutation/core-windows-b-end`.
- `core-windows.mutation.json` is shared: `core-windows-b` writes crypto, events, i18n, timing, logger, network, ui; `core-windows` the rest; both at the end. Stricter `DllCall` double: `tests/fixtures/core/stand_ins/references.ahk` (`05cbfa2b`).
- **Damaged line on Linux and macOS corrected** (`0c72287a7a`, local, on `92485773c1`): one damaged line made Linux start with no hotstring at all, the shipped ones included (0 of 8,178), and macOS lose the personal group. Goes to `mutation/hotstrings-macos-end`, on top of `92485773c1`; then a message to the user and the personal copies of shipped categories.
- **06:10: the orchestrator pushes first** (43 commits, ready about 06:50). The second batch waits for its SHA, is rebuilt on it (`git rebase --onto`, generated files again, record again), verified, then pushed. The checks running now on `batch-2v` only look for reds.
- For Adrien: on Windows, pausing the app while a key pair waits loses the first key's letter; wanted and tested on dev (`_KCCE_NativePauseBody`). Keep, or send the letter before the pause?
- `updater-lua`: `31e0c34fcc` on GitHub (Flatpak, unstable test, AppImage), hook green; third batch; its measure goes on.
- `gestures-windows`: `5715c703b0` on GitHub, green, NOT closed: config.ahk 91.2 %, 188 equivalents to read again, final measure with the repaired tool. Then `ai-windows-ui`.
- 06:28, nothing new on GitHub for three hours or more: shortcuts-macos, actions-workflows-windows; all asked to push, in slices if needed.
- **Node lane alert (06:31)**: a mutant that starts npm could empty `node_modules/@*/`, then false kills. Correction `7b62b022` (not pushed yet). `tools-build-node`, `tools-diagnostics-rest`, `tools-dev-bench`, `web-packages`, `settings` asked whether their kills hold.
- `actions-workflows-windows`: `286dcdae86` on GitHub, `b1b7d035c7` local next; 95 survivors in notes/programs being refuted, 5 not testable here.
- Node lane alert: `web-packages`, `web-hotstring-editor`, `settings` not touched. `tools-build-node`: the coordinator judges a sample of its kills again once `7b62b022` is on GitHub.
- `tools-dev-bench`: Node verdicts hold (300 of 3,514 judged again on a fresh install, 0 survived). `sync:ahk` correction on GitHub, read and accepted: `72a1c3c897`; third batch with the rest of the lot.
- `core-windows-b`: push running, equivalents 182 → 80 after a second reading, helpers in hand.
- **Windows lane, to verify (`tools-maintainer-mutation`)**: `judgeStage` of `ahk-lane.cjs` may count one unstable red as a kill. Kills without a named killer are to be judged again once it is settled, in every Windows lot.
- `ai-windows-engine`, first: `parser.ahk:872` proposes a prediction that looks empty (no-break spaces); then the unstable `test_ollama_managed_origin.ahk`.
- Batch 2 on `97bbb845ee`: js, hs, linux green; Windows 10,563 passed, 4 UIA worker reds green alone, 1,150 files left by the time budget: after the rebase run `node tools/test/run-ahk-wine-suite.cjs --all --budget=3600`.
- **`entry-points`: everything on GitHub, `14fd4b27bd`**, checks green, not finished: encryptor_core 96.0 % (26 equivalents to write), Linux tap-hold 96.6 to 100 %, macOS, AHK and demo to measure. Bugs: a file name with a line break could overwrite another file (Linux Encryptor), macOS refusal message, number row without a layout (Windows).
- **Purge**: macOS `01c50b2870` on GitHub (unreadable history), `e70cb24896` pushing (four purge corrections, all read), Windows `78b0624949` on GitHub then `703e6227be`; 174 metrics Windows files run by hand, 0 failure. macOS measure (28 of 67 files judged) then Windows (about 9,000 mutants never judged) start behind the pushes.
- For the third batch from `entry-points`: file name with a line break, `3cfd1b0396` then `73dc4a6b3a`, `18db6f9ffb` (Linux only; macOS and Windows read, not concerned).
- **`actions-workflows-lua`: FINISHED, 100 %, 87 equivalents judged again, `887e3c001c` on GitHub, every shipped change read and accepted**, third batch (after `keyboard-linux`; adapt `editor_host.lua`).
- `keyboard-linux-after`: broken extension manifest hiding every extension's shortcuts in the Linux menu, corrected, SHA to come (third batch).
- `tap-hold`: `409ccc4084` on GitHub, 18 commits in the hook; bugs `d17cd0a556`, `a5a404a107` (Linux), `8b9662ec67` (macOS, slow one-hand roll loses a letter, to try on a real Mac). Tell its container when `keyboard-linux` is on dev (leak of about 170 KB per reload in `manager.lua`).
- `tools-build-python-a`: `d2006faf9f` on GitHub, hook green; equivalents being tried again, signing lines left. A push killed for lack of memory passes with `taskset -c 0,1 git push`.
- `hotstrings-macos`: damaged line alone in `a1f9e48deb`, pushing on `mutation/hotstrings-macos-end`.
- **`keyboard-windows`: FINISHED, 100 % on 46 files, `209769ed2d` on `mutation/keyboard-windows-tests`** (take this SHA, not the head: the same branch now carries `ai-windows-engine`). Based on `ff096b65e4`, dev not merged. Every shipped change read and accepted, third batch. To try on a real Windows: fast typing with key chords, Caps Lock light, Caps Word touchpad.
- `keyboard-macos-runtime`: 100 % of 11,278, `c10738186d` on GitHub, then `51ffa52ed6`. To dev after `keyboard-macos-engine`, with its seven lines of `init.lua`. Its container now does `settings-windows` on the same branch, from `51ffa52ed6`.
- `web-metrics`: `7258f80ce6` on GitHub, final measure until about 08:50. `shortcuts-lua`: `ecb1e2df2a`, 64 mutants left in 4 files, and the AI switch in `script_chords.lua`. `shortcuts-macos`: AI switch corrected (`4d2c02c976`).
- `gestures-linux`: 200 equivalents, all read again (15 more were false); fourth bug (`set_action_parameter`); last measure running.
- `keyboard-macos-engine`: `1de1acf221` on GitHub, the guards and a real lease bug (a "Stop" of the menu could be undone by a late answer) pushing; judgment running; `init.lua` has 7,598 lines, limit 7,600.
- `ai-linux`: nothing of its own on GitHub yet; key masking done (`63ffbb4ca3`), push refused by two structure rules, being repaired; 5,553 mutants never judged being measured.
- `updater-lua`: new Linux bug, an update asked while paused blocks every later download window, corrected (`594120b4da`, next push). `settings`: `2fbb8ca263` pushing. `web-hotstring-editor`: `2e02e7a629` pushing (preview of a power of no number). `shortcuts-windows`: `db33cc17` in the hook.
- Product question for Adrien: on Linux the menu refuses an update while paused, the update window accepts it.
- **Tool**: `6eb8649e` (`tools-maintainer-mutation`) holds the Node and Lua repairs; `9111a20c` the Windows one. To verify still: `judgeStage`.
- `tools-build-node`: a sample of 400 kills to judge again with `6eb8649e`, asked of `tools-diagnostics-rest`. `settings-windows` is being written on `mutation/keyboard-macos-runtime-tests`.
- `tools-diagnostics-rest`: main part finished, `716b89788d` on GitHub, to read for the next batch. Left: `hs274-helper-environment.lua`, `apple_shortcuts_*`, the ahk files; then its container takes `layouts-windows` (the last lot without a container).
- `ai-windows-engine`: from `79943b3e3a` on `mutation/keyboard-windows-tests`, pushing: the reason of a refused Ollama start was lost (`e106ac9ca2`), a layer switched off while its first key was still held (Windows and macOS `generator.lua`).
- **`actions-macos-shortcuts`: 100 %, `0f1372a558` on GitHub, every shipped change read and accepted**, fourth batch; seven macOS bugs. Its 581 equivalents: second reading asked. Its container then helps on `editor_page.js`, lines 3800 to 4899.
- `web-layout-editor`: `editor_page.js` judged up to line 2699 (62.5 %, 820 survivors being handled); its container keeps lines 1 to 3799, `web-metrics` takes 4900 to the end later.
- **Batches 2 and 3 joined on dev `16b5a1b8e5`** (local branch `batch-4`; batch 2 alone is safe on `mutation/integration-2`, `a76dccfa5a`; the whole Windows suite ran on it: 31,952 passed, one red to look at, `test_accented_shortcuts_emit_behaviour.ahk`). Check record running, then the whole verification, then the push. If this container is lost: replay from the lot SHAs listed below.
  Batch 3 = `keyboard-windows` `209769ed2d`, `actions-workflows-lua` `887e3c001c`, `web-packages` `b0db5d865e`, Linux Encryptor files of `ebdea875db`, `72a1c3c897`, `953d73acbe` `fdcf6567a5` `05df650cbd` `c74738fd26`, `6d86690a05e..0596598548`.
- **Next batch, all read and accepted**: `actions-macos-shortcuts` `0f1372a558`, `tools-diagnostics-rest` `716b89788d`, `tools-diagnostics-python` `2f8da2b4c9` (its new PTY step of `ci-macos.yml` never ran on a Mac).
- `core-windows`: `4b8dc379d0` on `mutation/core-windows-end`; nine big files, `lifecycle`, `boot` and four TOML files left. `shortcuts-macos`: `7c7b874ea6` on GitHub, AI switch `4d2c02c976` pushing, complete measure running. `layouts-windows` started on `mutation/layouts-windows-tests`. `diagnostics-windows` on `mutation/diagnostics-windows-end`.
- `metrics`: Windows `703e6227be`, macOS `01c50b2870` on GitHub, `4e95a6520a` pushing; a cache left empty by an interrupted start hid history (corrected `7c1baaf16d`). Question for Adrien: repair the histories already renumbered (nothing is lost in the ledger; recommended, a lot of its own).
- `keyboard-macos-engine`: `99d9ca1e2b`, read and accepted for the next batch (final judgment still running). `keyboard-macos-runtime` goes right after it, with its two net lines of `init.lua` (asked).
- `tap-hold` `a5e9b4906b`: **do not take**, its slow roll correction types some letters twice; the repair is on its way.
- `metrics-macos` `4e95a6520a` on GitHub (Purge and cache corrected), measure at 38 files of 67. `tools-build-node`: 426 kills judged again, none false: closed. `shortcuts-lua` `9ca99a67`: 100 %, last checks running.
- **Next batch adds**: `shortcuts-windows` `0ab6cbba` (100 %, read), `tools-diagnostics-python` is now `e337813cde`, `keyboard-linux-after` `c9e2485841`, `keyboard-macos-runtime` `3c0132bc3f` after the engine (its push is to be confirmed). The container of `shortcuts-windows` now shares `hotstrings-windows` on `mutation/hotstrings-windows-b-end`.
- **Broad equivalents** (found by `ai-linux`): an entry without `occurrence` covers every mutant of the same line and change, so a real survivor can hide. On dev, Lua only: 2,070 such entries, 8,010 places (ai-macos-models, platform-lua, ai-macos-api, hotstrings-macos, diagnostics, hotstrings-linux). The tool must refuse them (`tools-maintainer-mutation`), then these closed lots are judged again: a work to share out.
- **Batch 5 assembled on batch 4** (local branch `batch-5`, not verified): the six lots listed as « next batch », engine included, runtime not yet. After it: `tools-maintainer-mutation` `56288bac93` (kills confirmed twice and named, `--rejudge-unnamed`), `updater-lua`, `shortcuts-lua`.
- Order of the pushes to dev: my batch 4 (verification running since 08:35), then the orchestrator's `ci-green-3-third` `c3a9ab0894`, then my batch 5.
- **SHAs of 09:10**: `gestures-windows` `6c285e3422` (all killed or equivalent but 7 race guards and one hook handle, to try on a real Windows), `gestures-linux` 100 %, SHA to come, `entry-points` `d8c0ff4b89`, `tools-dev-bench` `012d5ea429`, `core-windows-b` `4cdc552683`, `core-windows` `60b99d19a2`, `keyboard-macos-runtime` `3c0132bc3f` on GitHub, `hotstrings-windows` push of `69d7b6b91b` running.
- **Taking the repaired tool**: `git checkout 56288bac93 -- tools/mutation ':!tools/mutation/modules'` (without the exclusion the configuration of the lot is replaced by an old one).
- **27 December, 09:40: the fleet stops, the quota is almost spent.** Each container writes what is left in `TODO.md` of its branch, pushes, sends its SHA and is archived. Final SHAs so far: `shortcuts-windows` `0ab6cbba`, `hotstrings-windows-b` `ea014514`, `tap-hold-windows` `25eb147b45`, `gestures-windows` `df3011904d`, `keyboard-windows` + `ai-windows-engine` `ab5ecc8135`, `entry-points` `39ca2e7b7c`, `actions-workflows-windows` `8d78731d98`, `web-layout-editor` `75139db90f`, `web-metrics` `861acab7c7`.
- **To the next session: merge the `TODO.md` entries of these branches when their lots go to dev.**
- **FINAL STATE, 27 December, 10:48.** dev = `7f60e5b709` (batch 4) then the two `TODO.md` commits. `TODO.md` on dev, « Finish the mutation campaign », is the list to follow. Finished on dev: 11 lots. Finished on their branch: `gestures-linux` `6d65ebf9d9`, `shortcuts-lua` `a42c2309c1`, `tools-dev-bench` `33b708a990`, `tools-diagnostics-python` `e337813cde`, `tools-diagnostics-rest` `eb39c25de4`, `keyboard-macos-runtime` `7faae9b63a` (its branch goes on with `settings-windows`, `9a716e178f`), `actions-macos-shortcuts` `4995a4386a`.
- Other last SHAs: `keyboard-macos-engine` `f86a13f4f2`, `tap-hold` `cb2e1c3b16`, `keyboard-linux-after` `e588455f55`, `tools-maintainer-mutation` `dc04c85e66`, `tools-build-python-a` `13fecedd91`, `updater-lua` `eb33b4dd09`, `hotstrings-macos` `bbfb6ca6da`, `hotstrings-windows` `fa65c1016c`, `core-windows` `0096a695da`, `core-windows-b` `e7f51fa2d5`, `menu-windows` `6f92f0c7b7`, `diagnostics-windows` `2ec44a0c74`, `layouts-windows` `dd222903dd`, `shortcuts-macos` `3cb8a45d87`, `metrics-windows` `97d1937b72`, `web-hotstring-editor` `0d384671af`, `settings` `aac558f555`, `web-layout-editor` lines 3800-4899 `1db685a1b9`, `swift` `7c7cb7af67` (never to dev before a Mac trial).
- Still in their hook at 10:48: `metrics-macos` (18 commits after `4e95a6520a`) and `ai-linux` (`56347ef798`, after `27ae46fa24`): read the heads of their branches.
- A `git push` checks the folder it is run from: run it with the pushed commit checked out and nothing modified.
- `metrics-macos`: `24aed03de6` on GitHub, session archived. 86.92 % on 56 files of 69 before part of the tests; 13 files never measured in full.
- `ai-linux` stopped, `27ae46fa24` on `mutation/ai-linux-end` (key masking on three systems: take `63ffbb4ca3`, `3d2283cc1c`, `9b44035f9b`, `f8a2ad44de`, `8c226ba560`, `27ae46fa24` together), and `56347ef798` on `mutation/actions-macos-engine-after`. **Bring the key masking to dev among the first.** All languages together, 46 configurations have broad equivalents: 2,951 entries, 11,342 mutants.
- **To look at in `metrics-windows`**: `test_transfer_steps.ahk` (« what leaves one computer comes back whole on another ») failed once in the whole Wine suite (expected « AES refused », got an empty answer), green alone; cause not looked for.

## Branches

| Branch | Last push | Commits not on dev | Head | Last subject |
| --- | --- | ---: | --- | --- |
| `mutation/actions-macos-engine-tests` | 27/12 05:07 | 83 | `07dedb00f2` | docs(mutation): close the actions-macos-engine lot |
| `mutation/actions-macos-shortcuts-tests` | 27/12 09:22 | 121 | `4995a4386a` | docs(actions): keep the mutation leftovers as their own list items |
| `mutation/actions-workflows-lua-tests` | 27/12 06:27 | 90 | `887e3c001c` | refactor(actions): drop the redundant unspecified address case |
| `mutation/actions-workflows-windows-tests` | 27/12 09:20 | 100 | `8d78731d98` | docs(actions): record what is left of the Windows actions and workflows lot |
| `mutation/ai-linux-end` | 27/12 09:56 | 44 | `27ae46fa24` | test(ai): load the secret masking before the translation ownership check |
| `mutation/core-shared-end` | 26/12 22:23 | 0 | `ff096b65e4` | test(tools): record what the site tests read |
| `mutation/core-windows-b-end` | 27/12 09:21 | 68 | `e7f51fa2d5` | docs(mutation): hand over the core-windows-b lot |
| `mutation/core-windows-end` | 27/12 09:32 | 19 | `0096a695da` | chore(site): refresh the count of Windows tests |
| `mutation/diagnostics-windows-end` | 27/12 09:51 | 3 | `2ec44a0c74` | chore(site): regenerate the site data |
| `mutation/entry-points-tests` | 27/12 09:20 | 39 | `39ca2e7b7c` | docs(tools): record where the entry points mutation lot stopped |
| `mutation/gestures-linux-tests` | 27/12 09:07 | 83 | `6d65ebf9d9` | docs(mutation): close the gestures-linux lot |
| `mutation/gestures-macos-tests` | 27/12 03:50 | 28 | `301c4f67b6` | docs(mutation): close the macOS gestures lot |
| `mutation/gestures-windows-tests` | 27/12 09:22 | 78 | `df3011904d` | docs(tests): record what remains of the gestures and AI menu mutation lots |
| `mutation/gestures-windows-wip` | 27/12 09:22 | 78 | `df3011904d` | docs(tests): record what remains of the gestures and AI menu mutation lots |
| `mutation/hotstrings-linux-end` | 27/12 02:18 | 0 | `0e16aa8071` | test(keyboard): end a worker of the suites whatever goes wrong |
| `mutation/hotstrings-macos-end` | 27/12 09:59 | 341 | `bbfb6ca6da` | chore(hotstrings): keep the Linux loader within its length and record what differs |
| `mutation/hotstrings-windows-b-end` | 27/12 09:20 | 1 | `ea01451445` | docs(tools): record what is left of the Windows shortcuts and hotstrings mutation lots |
| `mutation/hotstrings-windows-end` | 27/12 12:34 | 298 | `dec8e1f89d` | test(mutation): name one change in each equivalent of the Windows hotstrings |
| `mutation/keyboard-linux-tests` | 27/12 03:28 | 40 | `2b1fae29df` | docs(tools): close the Linux keyboard mutation lot |
| `mutation/keyboard-macos-adapters-tests` | 27/12 04:28 | 103 | `07dc8f0e27` | test(keyboard): keep the 120 equivalents a second reading confirmed |
| `mutation/keyboard-macos-engine-tests` | 27/12 09:22 | 106 | `f86a13f4f2` | docs(mutation): record where the keyboard engine lot stops |
| `mutation/keyboard-macos-runtime-tests` | 27/12 10:14 | 219 | `9a716e178f` | test(onboarding): name the sources of the wizard from the driver root |
| `mutation/keyboard-windows-tests` | 27/12 09:21 | 76 | `ab5ecc8135` | docs(test): say what the two Windows mutation lots still need |
| `mutation/layouts-windows-tests` | 27/12 09:27 | 8 | `dd222903dd` | docs(docs): keep the mutation lot note as its own entry |
| `mutation/menu-windows-end` | 27/12 09:41 | 14 | `6f92f0c7b7` | chore(site): regenerate the test counts with the menu tests |
| `mutation/metrics-linux-end` | 27/12 03:52 | 62 | `06ac1cc0b9` | test(metrics): assert the open record names its applications |
| `mutation/metrics-macos-end` | 27/12 12:37 | 208 | `b61148a935` | test(metrics): share the refusals of the Karabiner ledger between its tests |
| `mutation/metrics-windows-end` | 27/12 09:26 | 277 | `97d1937b72` | docs(metrics): hand over the Windows metrics lot |
| `mutation/settings-end` | 27/12 09:29 | 22 | `aac558f555` | test(settings): keep the test folders within bounds |
| `mutation/shortcuts-lua-tests` | 27/12 09:20 | 83 | `a42c2309c1` | docs: note what the shortcut mutation lot leaves to other code |
| `mutation/shortcuts-macos-tests` | 27/12 09:21 | 84 | `3cb8a45d87` | docs: record what is left of the macOS shortcuts mutation lot |
| `mutation/shortcuts-windows-tests` | 27/12 12:58 | 88 | `d19cc4f3b7` | docs(tools): record the confirmed Windows shortcuts mutation results |
| `mutation/swift-end` | 27/12 09:26 | 174 | `7c7cb7af67` | docs(mutation): lay out the swift entry of the task list |
| `mutation/tap-hold-end` | 27/12 09:26 | 40 | `cb2e1c3b16` | docs(tools): leave the tap-hold mutation lot ready to resume |
| `mutation/tap-hold-windows-tests` | 27/12 09:21 | 69 | `25eb147b45` | docs(mutation): say where the lot tap-hold-windows stopped |
| `mutation/tools-build-node-tests` | 27/12 04:31 | 29 | `aa89fb714e` | docs(repo): close the tools-build-node mutation lot |
| `mutation/tools-build-python-a-tests` | 27/12 10:21 | 95 | `13fecedd91` | docs(tools): record the runtime builders scores and fixes |
| `mutation/tools-build-python-b-tests` | 27/12 02:03 | 49 | `ba55f27837` | test(tools): record what the repository URL check reads at the end of the lot |
| `mutation/tools-dev-bench-tests` | 27/12 09:21 | 64 | `33b708a990` | docs(repo): record what is left of the bench and menu mutation lots |
| `mutation/tools-diagnostics-python-tests` | 27/12 08:17 | 49 | `e337813cde` | test(diagnostics): bring the outdated tests back to the current code |
| `mutation/tools-diagnostics-rest-tests` | 27/12 10:11 | 71 | `eb39c25de4` | test(tools): record the Windows-only diagnostics fixtures folder |
| `mutation/tools-maintainer-mutation-tests` | 27/12 10:25 | 145 | `dc04c85e66` | test(mutation): start the shared bash in the shell guard tests |
| `mutation/updater-lua-end` | 27/12 10:08 | 66 | `eb33b4dd09` | test(tools): count the archive folder group in the identifiers report |
| `mutation/web-dialogs-tests` | 27/12 04:18 | 57 | `7104461480` | fix(ui): keep the info class on the update check status line |
| `mutation/web-hotstring-editor-tests` | 27/12 12:37 | 76 | `c6d63049b5` | test(editor): settle the last survivors of the hotstring editor lot |
| `mutation/web-imports-palette-tests` | 27/12 02:28 | 73 | `968f8ba146` | test(tools): record what the palette search test reads |
| `mutation/web-layout-editor-3800-tests` | 27/12 10:22 | 106 | `1db685a1b9` | test(tools): record what the layout editor page checks read |
| `mutation/web-layout-editor-tests` | 27/12 11:54 | 118 | `8b9717f27b` | test(ui): hold the labels of a repeat and a magic key |
| `mutation/web-metrics-tests` | 27/12 09:20 | 145 | `861acab7c7` | docs(repo): record what is left of the dashboard and layout editor mutation lots |
| `mutation/web-packages-tests` | 27/12 06:02 | 53 | `b0db5d865e` | docs(repo): record the score of the web packages mutation lot |
