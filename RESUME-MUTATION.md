# Resuming the mutation campaign

Written 27 December, 07:12 (Paris) from what is on GitHub; dev is `97bbb845ee`. A successor reads: `docs/plans/mutation-lots/README.md` on dev, this file,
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
- `shortcuts-lua`: every file has tests, no official score yet; its about 100 proposed equivalents in `keyboard_shortcuts.lua` and `tap_keys.lua` are to be read closely before they are accepted.
- `rename-drill-lists` (`fd0d7bcb06`, fleet): take it with the next push to dev, unless `ci-green-3` has already landed its own fix.
- `check-scans` is red on dev's own head `ff096b65e4` (two lots saw it): redo its records in the first push to dev.
- Web lots measure with `web-lots.measure.cjs` (`mutation/measure-web`) and dev's `node-*.cjs`; they do not need the repair. When the repair lands, adapt that script: `readNodeCoverage` and `scriptOwner` changed signature.
- `privacy_settings_probe.lua` (lot `settings`): `sleep` without a path, fixed by `actions-macos-engine`. `apple_shortcuts_query.js`, shipped but loaded by nothing except two condemned probes: deleted with them by `tools-diagnostics-python`.
- Red on dev under Wine too, seen by four lots: `test_duration_transaction.ahk`, « real one-leaf publication preserves Boolean and future physical namespaces ». It is in the list of `ci-green-3`: check that its correction covers this case, not only hosted Windows.
- `shortcuts-lua` pushed `072d0b5b`: tests for every file, 5 bugs fixed, official measure running. `web-layout-editor` pushed `44661e8631`: about 600 tests, 9 bugs fixed, measure starting; it adds a source, `layout_editor/editor_view.js`. `gestures-windows`: 35 commits, push restarted at 01:31.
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
- `actions-macos-shortcuts` pushed `1891710583`: 91.41 %, 793 mutants still without test or proved reason: sent back to finish.
- Add `fd0d7bcb06` (`mutation/rename-drill-lists`, one test file) to the first batch: the « Rename drill » workflow is red on dev without it.
- **« Purger » is complete on GitHub on both systems**: `metrics-macos-end` `b7b84cb351`, `metrics-windows-end` `324122e6c5`, hooks green, the trials for a real Mac and Windows listed in the pages of the lots. Based on `ff096b65e4`; the new dev is merged with the next tests. macOS measure: 10 files of 67 judged. Windows measure waits for `ahk-runner.cjs`.
- `swift` (`mutation/swift-end`, never to dev): tests of the second pass pushed, one more bug fixed (`ManagedOllamaConnection.line`, a read that cuts CR/LF); complete measure started at about 03:45, about five hours.
- Asked at 04:04 to push what they hold: `entry-points`, `web-hotstring-editor`, `keyboard-linux`, `gestures-linux`.
- **Node lane**: third commit `b2d562b1ef` read. Good for scripts evaluated under a bare path; it loses modules imported with a query (`?instance=`, `?fresh=`, used by the loaders of `tools/test/svelte-site/support/`): correction asked. The « tools » lots may measure with `b88de0b3f7` + `72b1049e93` + `b2d562b1ef`; not on dev before the correction. `ahk-runner.cjs` `included()` is repaired locally there, SHA to come.
- `shortcuts-macos`: 28 files at 100 % with reduced test lists, head `eda922ae` being pushed at 04:29; then dev merged and a complete measure.
- Trap: `git push origin HEAD:…` sends commits made while the hook runs. Push a written SHA, from a worktree kept for pushes.
- `shortcuts-macos`: dev merged (`43a6c11b`), complete measure running (hours), its 557 equivalents being read by four fresh agents.
- **First batch**: `tools-build-python-b` + `web-imports-palette`, every gate green on `a8492b5ee3` at 04:45; put on `3d92237fb0` and checked again, then pushed to dev. The orchestrator waits for it.
- **`gestures-macos` finished**: `301c4f67b6`, 100 % (6,267 mutants), page removed, hook passed. To bring to dev in the second batch. Its container now does `updater-lua` (`mutation/updater-lua-end`).
- **Finished, to bring to dev in the second batch** (all 100 %): `gestures-macos` `301c4f67b6`, `tools-build-node` `aa89fb714e` (4,962 mutants), `keyboard-macos-adapters` `07dc8f0e27` (9,645 mutants, 19 bugs; dev not merged in it, only the two generated site files conflict; bring it before the two other macOS keyboard lots).
- Second batch: worktree `/home/runner/wt2` of the coordinator, branch `batch-2`; the shipped code of the three lots has been read and accepted (04:54).
- The container of the coordinator restarted at 04:19 and 05:02: both times only the running check was lost. Several lots saw the same; checks already passed on the same commit are taken again.
- `shortcuts-lua`: `8b6e9ef613` on GitHub, six more commits in the hook since about 05:11; its container restarted three times.
- Trap: a `git worktree` has a `.git` file with an absolute Linux path that Wine cannot read (`test_entry_boot` red). Verify and push from a real clone.
- Tool defects given to `tools-maintainer-mutation`: Node modules imported with a query; `included()` of `ahk-runner.cjs`; text of an AHK continuation section woven as code (`radio_actions.ahk:41`); constant tables without coverage under LuaJIT.
- **Priority for dev: `hotstrings-windows` `92485773c1`** (whole branch, hook green). It fixes the loss of all personal Windows hotstrings (a text over about 3,000 characters, or one damaged line). The fix does not apply alone. Squash on `3d92237fb0`: three conflicts, all generated or recorded (`data_keys.json`, `site_content.json`, `check-scans.json`): dev's side, `npm run gen`, `npm run record:check-scans` with `js-0219`. It also rewrites the Windows engine: four fresh readers are reviewing the shipped code before it goes to dev (started 05:25). Its measure (43,479 mutants) is running.
- Purge, macOS bug fixed (still local, next push of `metrics-macos-end`): a `data.sql` that could not be read was taken for an empty file, so a purge asked by another device was recorded as done while this Mac kept the text. One of its two commits is in `apps/ergoptia/src/macos/core/fs/adapters/ledger_rewrite_files.lua`. Measures: macOS 28 of 67 files; Windows more than 9,000 mutants never judged.
- **macOS and Linux still lose every personal hotstring for one damaged line** (`"a" = "bad \q"`, shared Lua reader refuses the whole file): given to the container of `hotstrings-macos`, on top of `92485773c1`.
- **`keyboard-linux` finished: `2b1fae29df`, 100 %** (7,928 mutants, 7,644 killed, 281 equivalents, 3 invalid, `--check-equivalents`, exit 0), whole hook green. To dev after `actions-workflows-lua`; then its container adapts the workflow editor contract. Shipped files outside its page to read: `editor_host.lua`, `user_workflows/script.js`, the macOS menu `user_workflows.lua`, `tap_hold/engine/engine.lua`. Workflow editor fix never tried on a real Mac. Its container now runs slices 2 and 3 of `init.lua` and `tap-hold`.
- **Lua measures about 40 times faster**: `nearest-killers.cjs` at the root of the branch `coordination`, loaded with `node -r <absolute path>/nearest-killers.cjs tools/mutation/run.cjs …`. Real fix in `lua-lane.cjs` given to `tools-maintainer-mutation`.
- `tools-dev-bench`: `8025af4b97` (Node 100 % of 3,514; Python 98 to 100 %, survivors explained but not recorded; Lua benches not measured): its container finishes it, then takes `menu-windows`. **Privacy point to settle: `npm run sync:ahk` can copy the private AHK file whole into the public tree.**
- **Second batch assembled in `wt2`** (branch `batch-2`, local): gestures-macos, tools-build-node, keyboard-macos-adapters, hotstrings-windows (`9f034aac83`), web-dialogs (`3023d22361`); its check-scans record is being written, then verify from the main clone. Third: actions-workflows-lua, keyboard-linux, actions-macos-engine (100 %, `07dedb00f2` not on GitHub yet).
- `shortcuts-macos`: 48 of 128 and 81 of 148 equivalents fell; two groups left, then the complete measure.
- `actions-macos-shortcuts`: `dd1924f09e` being pushed (five more bugs), official measure running, 583 equivalents.
- `shortcuts-windows`: `71ddcd31` on GitHub (survivors of the picker and the matcher handled); final measure of the 22 files running, then its equivalents.
- `test_ollama_managed_origin.ahk` is unstable under load (two cases red in the whole suite, green alone).
- **`actions-macos-engine` finished: `07dedb00f2`, 100 %** (9,166 mutants, 275 equivalents read twice, 13 bugs). Shipped code read and accepted; third batch. Its container corrects three leftovers on `mutation/actions-macos-engine-after`, then `ai-linux`.
- Suspicions given out: Windows key pairs (`combinations.ahk:1768`, `:1494`), Windows workflow editor binding, macOS AI pairs with the AI off, `owner.lua` nested start.
- **`tools-diagnostics-python`: `48ee5bf46f`, 99.98 % of 35,181 mutants**, four bugs; merging dev and removing its page, final SHA to come; then `diagnostics-windows`.
- `tools-maintainer-mutation`: `d87d26a9` on GitHub, not finished. **Repaired Windows tool: `git show 9111a20c:tools/mutation/ahk-runner.cjs`** (uncommitted in each lot). `?instance=` repaired: `09722c96`. Still to come: rest of `included()`, Lua order, AHK continuation sections.
- `web-layout-editor`: `97a52577d8` on GitHub; `editor_page.js` 1,645 of 5,638 judged, about 10 a minute; it keeps lines 1-4899, `web-metrics` takes 4900-6500 on `mutation/web-layout-editor-l4900` once its own lot is closed.
- `tap-hold-windows`: `668bb654` on GitHub, hook green; final measure 8 of 12 files at 100 %, four slow ones left; three bugs. Windows refuses a dotted key (`keys.KeyF` under `[home_row]`) that macOS and Linux apply: given to `hotstrings-windows`.
- `core-windows`: measuring with the repaired tool, nothing pushed yet.
- **First batch on dev: `97bbb845ee`** (06:01). Second batch: seven lots, branch `batch-2v` of the main clone, being verified since 06:02.
- **`web-packages` ready: `b0db5d865e`** (every file 100 % of what can be observed, 110 equivalents read again), page and TSV stay; third batch. `web-hotstring-editor` `2e7244f2ff` in its final measure. `settings` started: `mutation/settings-end`.
- For Adrien: his decision of 24 December (« One SendInput call stays in the Windows app », for an accepted prediction typed in a terminal) keeps code nothing calls today; entry in TODO.md of `mutation/core-windows-b-end`.
- `core-windows.mutation.json` is shared: `core-windows-b` writes crypto, events, i18n, timing, logger, network, ui; `core-windows` the rest; both at the end. Stricter `DllCall` double: `tests/fixtures/core/stand_ins/references.ahk` (`05cbfa2b`).
- **Damaged line on Linux and macOS corrected** (`0c72287a7a`, local, on `92485773c1`): one damaged line made Linux start with no hotstring at all, the shipped ones included (0 of 8,178), and macOS lose the personal group. Goes to `mutation/hotstrings-macos-end`, on top of `92485773c1`; then a message to the user and the personal copies of shipped categories.
- `hotstrings-windows`: remarks of the review handled, `b5eb50a776d` in its last push checks (**one broken extension, or two for the same section, made Linux start with no hotstring**), then dotted keys on Windows (`a3f12d5ce65`, `474db4109a7`, `0ea2e016ac0`); SHA to come, third batch; then its measure.
- **06:10: the orchestrator pushes first** (43 commits, ready about 06:50). The second batch waits for its SHA, is rebuilt on it (`git rebase --onto`, generated files again, record again), verified, then pushed. The checks running now on `batch-2v` only look for reds.
- `shortcuts-lua`: `3d6be060` on GitHub, 13 files to measure again. The Linux extension menu (`shortcuts.lua:77`) went to `keyboard-linux`, branch `mutation/keyboard-linux-after`.
- For Adrien: on Windows, pausing the app while a key pair waits loses the first key's letter; wanted and tested on dev (`_KCCE_NativePauseBody`). Keep, or send the letter before the pause?
- `updater-lua`: `31e0c34fcc` on GitHub (Flatpak, unstable test, AppImage), hook green; third batch; its measure goes on.
- `gestures-windows`: `5715c703b0` on GitHub, green, NOT closed: config.ahk 91.2 %, 188 equivalents to read again, final measure with the repaired tool. Then `ai-windows-ui`.
- 06:28, nothing new on GitHub for three hours or more: shortcuts-macos, actions-workflows-windows; all asked to push, in slices if needed.
- **Node lane alert (06:31)**: a mutant that starts npm could empty `node_modules/@*/`, then false kills. Correction `7b62b022` (not pushed yet). `tools-build-node`, `tools-diagnostics-rest`, `tools-dev-bench`, `web-packages`, `settings` asked whether their kills hold.
- `web-metrics`: nine bugs, dev merged (`b4ac138e6c`), push in checks, then final measure.
- `actions-workflows-windows`: `286dcdae86` on GitHub, `b1b7d035c7` local next; 95 survivors in notes/programs being refuted, 5 not testable here.
- Node lane alert: `web-packages`, `web-hotstring-editor`, `settings` not touched. `tools-build-node`: the coordinator judges a sample of its kills again once `7b62b022` is on GitHub.
- `keyboard-macos-runtime`: `caef18b858` on GitHub, `c10738186d` (delay rounded, AI switch) in its checks; final measure left. **Its commit on the AI switch never goes to dev without the seven lines of `init.lua` it adds once `keyboard-macos-engine` is on dev** (`relayed_actions.follow_ai_switch`, `key_binding.whole_ms`).
- `ai-linux`: first measure running (`mutation/ai-linux-end`). Priority there: mask the secrets a provider may repeat in its error before it is logged, on the three systems (`access_tokens.lua`, `token_exchange.ahk`); third batch.
- `tools-dev-bench`: Node verdicts hold (300 of 3,514 judged again on a fresh install, 0 survived). `sync:ahk` correction on GitHub, read and accepted: `72a1c3c897`; third batch with the rest of the lot.
- `core-windows-b`: push running, equivalents 182 → 80 after a second reading, helpers in hand.
- **Windows lane, to verify (`tools-maintainer-mutation`)**: `judgeStage` of `ahk-lane.cjs` may count one unstable red as a kill. Kills without a named killer are to be judged again once it is settled, in every Windows lot.
- `ai-windows-engine`, first: `parser.ahk:872` proposes a prediction that looks empty (no-break spaces); then the unstable `test_ollama_managed_origin.ahk`.
- `hotstrings-windows`, local, pushed after `b5eb50a776d`: **« Clean up config.toml » offered to delete the choices of every extension** (`fc0048acb8e`), refused reads name file and line only (`e232044b3ba`). SHA to come.
- Batch 2 on `97bbb845ee`: js, hs, linux green; Windows 10,563 passed, 4 UIA worker reds green alone, 1,150 files left by the time budget: after the rebase run `node tools/test/run-ahk-wine-suite.cjs --all --budget=3600`.
- **`entry-points`: everything on GitHub, `14fd4b27bd`**, checks green, not finished: encryptor_core 96.0 % (26 equivalents to write), Linux tap-hold 96.6 to 100 %, macOS, AHK and demo to measure. Bugs: a file name with a line break could overwrite another file (Linux Encryptor), macOS refusal message, number row without a layout (Windows).
- **Purge**: macOS `01c50b2870` on GitHub (unreadable history), `e70cb24896` pushing (four purge corrections, all read), Windows `78b0624949` on GitHub then `703e6227be`; 174 metrics Windows files run by hand, 0 failure. macOS measure (28 of 67 files judged) then Windows (about 9,000 mutants never judged) start behind the pushes.
- For the third batch from `entry-points`: file name with a line break, `3cfd1b0396` then `73dc4a6b3a`, `18db6f9ffb` (Linux only; macOS and Windows read, not concerned).
- **`actions-workflows-lua`: FINISHED, 100 %, 87 equivalents judged again, `887e3c001c` on GitHub, every shipped change read and accepted**, third batch (after `keyboard-linux`; adapt `editor_host.lua`).
- `keyboard-linux-after`: broken extension manifest hiding every extension's shortcuts in the Linux menu, corrected, SHA to come (third batch).
- `tap-hold`: `409ccc4084` on GitHub, 18 commits in the hook; bugs `d17cd0a556`, `a5a404a107` (Linux), `8b9662ec67` (macOS, slow one-hand roll loses a letter, to try on a real Mac). Tell its container when `keyboard-linux` is on dev (leak of about 170 KB per reload in `manager.lua`).
- `shortcuts-macos`: `2c750f438b` on GitHub, `7c7b874e` pushing; 218 of 557 equivalents were false; complete measure running; still to answer: AI switch in `script_control.lua`.
- `gestures-linux`: `03a84669d9` on GitHub, dev merged (`03ef5797bf`), final measure running; 209 equivalents, second reading asked; third bug (gestures switch without a TOML writer left clicks blocked).
- `tools-build-python-a`: `d2006faf9f` on GitHub, hook green; equivalents being tried again, signing lines left. A push killed for lack of memory passes with `taskset -c 0,1 git push`.
- `keyboard-macos-engine`: `aba2373e52` on GitHub; 32 of 89 older equivalents were false: 17 tests, 15 through four missing guards of `init.lua` around a quit (`cdecd846e6`, local, pushed next; no production path found today). Last judgment started again at about 07:00 on that code, 2 h to 2 h 30.
- `tools-diagnostics-rest`: `07369547ee` on GitHub; Node part 100 % proven again on a fresh install (5,225 mutants: 5,091 killed, 4 timeouts, 130 equivalents). Left: two Lua files, final SHA.
- **Batch 2 verified on `97bbb845ee`, all green: `a76dccfa5a`**, being saved on `mutation/integration-2`; then the whole Windows suite. It waits for the orchestrator, then rebase, verify, push.
- `hotstrings-macos`: damaged line alone in `a1f9e48deb`, pushing on `mutation/hotstrings-macos-end`.
- **`keyboard-windows`: FINISHED, 100 % on 46 files, `209769ed2d` on `mutation/keyboard-windows-tests`** (take this SHA, not the head: the same branch now carries `ai-windows-engine`). Based on `ff096b65e4`, dev not merged. Being read; `combinations.ahk` first (rewritten chord wait). To try on a real Windows: fast typing with key chords, Caps Lock light, Caps Word touchpad.

## Branches

| Branch | Last push | Commits not on dev | Head | Last subject |
| --- | --- | ---: | --- | --- |
| `mutation/actions-macos-engine-tests` | 27/12 05:07 | 83 | `07dedb00f2` | docs(mutation): close the actions-macos-engine lot |
| `mutation/actions-macos-shortcuts-tests` | 27/12 04:57 | 110 | `dd1924f09e` | test(actions): name the equivalent mutants' files with the module token |
| `mutation/actions-workflows-lua-tests` | 27/12 06:27 | 90 | `887e3c001c` | refactor(actions): drop the redundant unspecified address case |
| `mutation/actions-workflows-windows-tests` | 27/12 05:35 | 91 | `cfabbfbd14` | test(actions): cover the pointer and monitor queries the system refuses |
| `mutation/ai-linux-end` | 27/12 03:53 | 0 | `3d92237fb0` | fix(updater): let go of a download file that is already deleted |
| `mutation/core-shared-end` | 26/12 22:23 | 0 | `ff096b65e4` | test(tools): record what the site tests read |
| `mutation/core-windows-b-end` | 27/12 06:25 | 48 | `2c587666d6` | chore(site): refresh the count of Windows tests |
| `mutation/entry-points-tests` | 27/12 06:53 | 34 | `ebdea875db` | docs(tools): update the Encryptor scores of the entry points lot |
| `mutation/gestures-linux-tests` | 27/12 06:31 | 61 | `03a84669d9` | test(gestures): record the size of the linux test suite |
| `mutation/gestures-macos-tests` | 27/12 03:50 | 28 | `301c4f67b6` | docs(mutation): close the macOS gestures lot |
| `mutation/gestures-windows-tests` | 27/12 06:15 | 66 | `2fb4f2e241` | Merge remote-tracking branch 'origin/dev' into mutation/gestures-windows-tests |
| `mutation/gestures-windows-wip` | 27/12 06:15 | 66 | `2fb4f2e241` | Merge remote-tracking branch 'origin/dev' into mutation/gestures-windows-tests |
| `mutation/hotstrings-linux-end` | 27/12 02:18 | 0 | `0e16aa8071` | test(keyboard): end a worker of the suites whatever goes wrong |
| `mutation/hotstrings-macos-end` | 26/12 22:23 | 0 | `ff096b65e4` | test(tools): record what the site tests read |
| `mutation/hotstrings-windows-end` | 27/12 05:22 | 261 | `6d86690a05` | docs(hotstrings): list what to try on a real Windows |
| `mutation/keyboard-linux-tests` | 27/12 03:28 | 40 | `2b1fae29df` | docs(tools): close the Linux keyboard mutation lot |
| `mutation/keyboard-macos-adapters-tests` | 27/12 04:28 | 103 | `07dc8f0e27` | test(keyboard): keep the 120 equivalents a second reading confirmed |
| `mutation/keyboard-macos-engine-tests` | 27/12 06:28 | 89 | `aba2373e52` | docs(mutation): record the official shards of the keyboard engine |
| `mutation/keyboard-macos-runtime-tests` | 27/12 06:17 | 80 | `c10738186d` | refactor(keyboard): name the AI switch's listener as its log does |
| `mutation/keyboard-windows-tests` | 27/12 06:44 | 68 | `209769ed2d` | test(keyboard): drop an equivalent the catalogue test kills |
| `mutation/metrics-linux-end` | 27/12 03:52 | 62 | `06ac1cc0b9` | test(metrics): assert the open record names its applications |
| `mutation/metrics-macos-end` | 27/12 05:25 | 171 | `01c50b2870` | chore(site): count the macOS purge and capture tests |
| `mutation/metrics-windows-end` | 27/12 05:59 | 276 | `703e6227be` | test(mutation): record the equivalents of the Windows metrics journal |
| `mutation/settings-end` | 27/12 04:51 | 0 | `97bbb845ee` | chore(test): record what the checks read after two mutation lots |
| `mutation/shortcuts-lua-tests` | 27/12 06:41 | 75 | `ecb1e2df2a` | docs(shortcuts): record the re-measured scores of the lot |
| `mutation/shortcuts-macos-tests` | 27/12 05:25 | 78 | `2c750f438b` | test(shortcuts): split the reentrant port cases of the macOS pause |
| `mutation/shortcuts-windows-tests` | 27/12 05:14 | 78 | `71ddcd316c` | test(shortcuts): extend the Windows shortcut tests (batch b2) |
| `mutation/swift-end` | 27/12 05:01 | 172 | `8bd7aa57c2` | test(launcher): pin the stop wait wherever it falls among the supervisor waits |
| `mutation/tap-hold-end` | 27/12 05:35 | 1 | `409ccc4084` | test(tap-hold): pin what a macOS tap-hold save and read hand on |
| `mutation/tap-hold-windows-tests` | 27/12 03:38 | 68 | `668bb65491` | test(tap-hold): drop two entries a test now tells apart |
| `mutation/tools-build-node-tests` | 27/12 04:31 | 29 | `aa89fb714e` | docs(repo): close the tools-build-node mutation lot |
| `mutation/tools-build-python-a-tests` | 27/12 03:45 | 64 | `d2006faf9f` | test(tools): record what the URL source check reads |
| `mutation/tools-build-python-b-tests` | 27/12 02:03 | 49 | `ba55f27837` | test(tools): record what the repository URL check reads at the end of the lot |
| `mutation/tools-dev-bench-tests` | 27/12 05:42 | 38 | `72a1c3c897` | fix(tools): refuse the AHK sync without a certain personal section |
| `mutation/tools-diagnostics-python-tests` | 27/12 05:47 | 44 | `48ee5bf46f` | docs(mutation): record the measured score of the diagnostics Python lot |
| `mutation/tools-diagnostics-rest-tests` | 27/12 05:47 | 49 | `07369547ee` | docs(mutation): note where the diagnostics lot stands, with its test counts |
| `mutation/tools-maintainer-mutation-tests` | 27/12 06:00 | 100 | `09722c964d` | fix(mutation): keep and serve a script imported under a query |
| `mutation/updater-lua-end` | 27/12 06:44 | 24 | `af44ae64af` | test(updater): cover installer signals, ports and the backup core |
| `mutation/web-dialogs-tests` | 27/12 04:18 | 57 | `7104461480` | fix(ui): keep the info class on the update check status line |
| `mutation/web-hotstring-editor-tests` | 27/12 05:26 | 70 | `2e7244f2ff` | test(editor): register the final line break check |
| `mutation/web-imports-palette-tests` | 27/12 02:28 | 73 | `968f8ba146` | test(tools): record what the palette search test reads |
| `mutation/web-layout-editor-tests` | 27/12 05:57 | 92 | `97a52577d8` | test(ui): hold the layout file buttons and what a drop keeps |
| `mutation/web-metrics-tests` | 27/12 06:17 | 138 | `c812b1dc1e` | test(metrics): record what the new dashboard checks read |
| `mutation/web-packages-tests` | 27/12 06:02 | 53 | `b0db5d865e` | docs(repo): record the score of the web packages mutation lot |
