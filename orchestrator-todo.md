# Orchestrator TODO (maintainer's requests, kept up to date; done items are removed)

Updated: 29 December 2026, 20:29 Paris, by the orchestrator session. Read `RESUME-ORCHESTRATOR.md` first.

## Goal set by the maintainer (29 Dec, 18:45)
Finish V2: CI fully green, the folder restructuring done (`_shared` → `common`, every last move), every feature branch on dev, mutation 100 % and coverage 100 % (with the mutation orchestrator on the other account), every item of TODO.md done, so that only the V3 list remains (engine and adapters moved to Rust, not now).

## Requests of the maintainer, not done yet, in order
- [ ] **Prerelease v2.0.0-dev.1:** published by the first fully green run of dev, meant to be the one of `batch-4` (dev run 52559641468 had two real reds, both tests, repaired in it). Then send the APK (SendUserFile, `ergoptia.apk`, display attach).
- [ ] **`batch-4`, one push, once the dev run 52559641468 is over:** `ci-green-33` (made again: the first one was never pushed; test_keystats_unsaved_changes walked dependent actions with `pairs`), `keyboard-swap-bar-ends` `e3064a009e` (bar: hide « ˅ » far left, « Ergopti ▾ » far right), `grammar-default` `51341a2475` (grammar on by default FR/EN, « u »→« you », « i »→« I »; left: a switch in the computers' menus, real-device checks, subjunctive, nous/vous, participle gender, person slips in the mistake generator), and `mutation/integration-6` `08bab54300` (17 branches; maintainer, 29 Dec 18:40: mutation work to `dev` as soon as possible).
- [ ] **`mutation/integration-9`** (holds integration-7 and -8): joined to `batch-4` if its SHA comes in time, else the next push.
- [ ] **Then at once, alone on dev, nothing passes before it (maintainer, 29 Dec 18:45: as fast as possible):** the restructuring, branch `restructure-land`: restructure-final parts 2–5 (`12ffdb6c`), the `_shared` → `common` rename and every last move, `shared-core-study` `d14b99e225` (re-init 3 ratchets on the tip). One green CI, then a second prerelease. Tell the mutation orchestrator in `conversation.md` when it lands.
- [ ] **Then the next mutation sets and the feature branches below**, a few per push, following the moves with the move files.
- [ ] **Finished branches, green, waiting for dev** (all on base `97e6c51dca`): `todo-v2` `2a9663c7c8` (joined to `batch-4`), `android-copies-2` `1b14935f1c`, `ios-typing` `7b21aae48e` (its UIKit files wait for one run of ios-keyboard.yml with `ios-settings` and `ios-boards`), `windows-repairs` `b980b41f36` (its three mutation commits are copies: drop the duplicates; merged form of `_IsPaused()` is `DriverIsPaused() && !this.AllowWhileSuspended`), `android-speed-systems` `f3ae2b2b14` (emulator run 52596662967 started at 20:29).
- [ ] **Questions for the maintainer, not answered yet:** the 15 of `todo-v2` (items 109 to 123 of TODO.md), stickers with any background (android-copies-2), gray completion after the cursor (ios-typing), APK weight 1,095,475 for 1,065,632 (android-speed-systems).
- [ ] **TODO.md lines to remove when these branches land:** in each session's last message.
- [ ] **Child sessions open (20 containers at most 30, maintainer's word; brief: `child-brief.md`), branch = goal:** `restructure-land`, `todo-v2`, `unstable-tests-causes`, `android-copies-2`, `android-speed-systems`, `android-keys-actions`, `android-boards-2`, `phone-statistics`, `ios-typing`, `ios-settings`, `ios-boards` (one run of ios-keyboard.yml for the three), `computers-emoji`, `computers-clipboard`, `computers-phone-gaps`, `windows-words`, `windows-repairs`, `site-v2-rest`, `layouts-parity`, `ci-platform`.
- [ ] **Sessions to open once `batch-4` is on dev:** grammar for the other languages with the correction rules and their menus on the computers. **Once the restructuring is on dev:** no path in code; American English names; module template.
- [ ] **GitHub issues (maintainer, 29 Dec 18:56: repair them all):** #122 (macOS start-up, menu pill): session → `issue-122`. Pull request #121 (vite 8.4.5): session `site-v2-rest`; semver is on dev already.
- [ ] **No repository path written in code:** every path from manifest/paths.json; missing readers: Swift, Java/Kotlin, Go, workflows; ratchet repo-path-literals 9,494 → 0, then a hard gate.
- [ ] **Grammar correction for every other language** from the same per-language rule data.
- [ ] **Every item left in TODO.md** (and paste `todo-night-section.md` of this branch into TODO.md if it is not there yet).
- [ ] **Emulator run** (android-emulator.yml) on the dev tip: the home-row repair on Android 14–16 is not yet confirmed there.
- [ ] **touch-keyboard npm package** is at its size budget (two catalog files kept out of it); make room before adding data.
- [ ] **Flakes, causes to find, never loosened:** ahk-reload-prepared (« 4 of 6 reloads before the deadline » under load), test_swap_exit, test_sendinstant_clipboard_owner, test_swap_handles, test_install_phases.
- [ ] **Windows shared network client** refuses every request while the boot suspends the keys; the updater now waits, check the other boot-time network users.
- [ ] **Android run-tests:** remove `out/coverage-*.exec` at the start of a run (a record cut by a full disk breaks later reports). AHK gate leaves untracked `apps/ergoptia/src/windows/tests/.ergopti_native_retirement_child_*.ahk`.
- [ ] Archive each session once its work is on dev; at the end only main, dev, gh-pages, sparkle-appcasts, coordination branches remain (delete only branches checked as landed; never touch the `mutation` ones without the mutation orchestrator).
- [ ] Keep this list and TODO.md up to date.

## Decisions of the maintainer
- 28 Dec: Mac rerun on a GitHub download failure (when it is the last red): yes. Geometry floor 276 → 272. APK budget « whole file » 1,065,632. Android bar option B. Phone privacy text approved. « u → you, i → I », after the prerelease.
- 29 Dec: Windows update proofs: two blocking proofs (A from published versions after start-up; B from the current build during a slow start). Bounded retry of the Windows file swap before the prerelease. Prerelease waits for all repairs. Proof A may restart a published version at most 3 times, only for its own logged « Invalid memory read/write » crash. One rerun of the opensuse job (see above). Bar ends swapped (not Shift).
