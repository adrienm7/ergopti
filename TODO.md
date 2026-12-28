<!-- TODO.md -->

# ErgoptiPlus continuation checklist

Open work only. Latest stable: [v1.2.0](https://github.com/adrienm7/ergopti/releases/tag/v1.2.0). Conventions and
tags: [workflow and verification memory](docs/memory/workflow-and-verification.md#project-todo-checklist-conventions).
Finished items and their history stay in Git: `git show e20edbf92b:TODO.md` is the long form before the 2026-11-17
pruning.

This file lists features and fixes. The checks only real hardware can answer are in
[TODO-tests-macos.md](TODO-tests-macos.md), [TODO-tests-windows.md](TODO-tests-windows.md) and
[TODO-tests-linux.md](TODO-tests-linux.md).

## On the maintainer's computer: read TODO-local.md

A session that runs on the maintainer's own computer reads [TODO-local.md](TODO-local.md) and does everything it lists:
delete the finished branches, try the app on the real machine and the phone, bring back the mutation lots. That page also
says who owns what, so that it and the cloud session never touch the same thing. The cloud session alone pushes `dev`.

## Roadmap: 2.0 then 3.0 (maintainer, 2026-12-27)

- **2.0: every feature decided, native code kept.** Each system keeps its own language for its shell: AutoHotkey v2
  on Windows, Hammerspoon Lua on macOS, LuaJIT on Linux, Java on Android, Swift on iOS. The engines that are ready by
  then may already run in the shared Rust core (`packages/core/ergopti-core`); 2.0 never waits for that migration.
- **Starting now, for 2.0 and after: one Rust core for the engines** (maintainer, 2026-12-27 20:44; plan and figures:
  `docs/plans/shared-core.md` on the branch `shared-core-study`). Order: the « = » sums, the word
  engine, then hotstrings with typography and CapsWord, tap-hold with home row, tap dance and one-shot keys, the
  clipboard model with emoji search and swipe typing, the layout formats and key mapping. Rules: pure logic in the core,
  system glue (hooks, menus, windows, permissions, sending keys, storage and encryption) in adapters; panics caught at
  the boundary; a time budget per call on the key path; a copy is deleted only once the Rust module passes every
  shared case file on that system. macOS tap-hold stays executed by Karabiner, its rules generated from the core and
  replayed against it in CI. Before relying on the core on Windows and macOS: a trial on the maintainer's PC (antivirus
  on the unsigned DLL) and on a real Mac (signing of the Lua C module, arm64 and x86_64).
- **Rule since 2026-12-27: nothing duplicated.** Data, defaults, texts and rule tables have one source and are
  generated into each system; system folders hold adapters only; no new engine logic is written in a system language
  (skill `shared-first`, gates on `shared-core-study`). Every feature exists on every system, or the shared parity
  table (`phone_parity.toml`, both directions) says why it cannot.
- **Shape of the code, 2.0 and 3.0 (maintainer, 2026-12-27 21:30).** 2.0 is clean: everything in packages, one folder per
  system in each. `src/common` holds what is shared: data, defaults and texts (catalogs), the shared case files, and the
  engine, in Rust as each engine moves (Lua and JavaScript there only until then). `src/windows` (AutoHotkey),
  `src/macos` (Hammerspoon Lua and Karabiner rules), `src/linux` (LuaJIT), `src/android` (Java), `src/ios` (Swift) and
  `src/web` hold the adapters alone. In 3.0 the adapters move to Rust too. The system folders stay, as Rust modules per
  system: a keyboard hook, a way to send keys and a tray are different calls on each system in any language. Android
  and iOS keep a small Java and Swift entry, since Android starts a keyboard from a Java service and iOS from a Swift
  extension; everything behind them is Rust.
- **3.0: try to move everything to Rust** (maintainer, 2026-12-27 21:25), decided on benefits and risks. The aim: one
  language instead of four or five (AutoHotkey, Lua, Java, Swift, JavaScript), no versions of AutoHotkey, Hammerspoon
  or Karabiner to follow and update, behavior that is more predictable, and a bug fixed once for every system.
  Once the engines live in the core, each shell is thin; then measure and decide, system by system:
  - **Windows:** replace AutoHotkey by a Rust program (low-level hook, sending keys, tray). Gains: one language, memory
    safety, no interpreter, a hook path easier to bound, tests on Linux without Wine, maybe fewer antivirus alarms (to
    measure). Cost: AutoHotkey gives hotstrings, Send, hotkeys, windows and the tray for free; the Windows suite holds
    more than 3,400 cases to keep green. Kanata shows a remapper in Rust works on the three computers.
  - **Linux:** the LuaJIT daemon to Rust (evdev and uinput are its natural ground).
  - **macOS:** Hammerspoon to Rust (event tap, menus through the shared web pages), and, if a real Mac measures it as fast
    and safe, Karabiner too (a virtual keyboard of our own, as Karabiner does with DriverKit); until then Karabiner stays
    for its speed.
  - **Settings windows:** the same web pages on every system (`_shared/ui` already serves part of them), not three
    native rewrites.
  - **Android:** Java stays: Kotlin runs at the same speed (same bytecode), and with the logic in the core the Java
    layer is thin; Kotlin would only matter for Jetpack Compose screens. **iOS:** Swift stays (Apple's own language).
  - First step, after 2.0: a measured study of Windows and Linux shells in Rust with one small prototype each.
- **Size of the work, estimated on 2026-12-27:** about 165,000 lines are written two to five times today in nine
  engines (`tools/audit/shared-core-inventory.cjs`); in Rust the logic should take 30,000 to 50,000 lines. With six
  sessions in parallel, one to two weeks for the large engines (word engine and layouts the longest); roughly the cost
  of 500 to 1,500 dollars of API use, tens of millions of tokens, mostly cached context. A rough guess, to correct with
  the real figures.
- **Not lost by the migration:** the shared case files (the most valuable part: every port must pass them), the rules
  already decided (translated, not redesigned) and every system shell. Engine tests in Lua, AutoHotkey, Java and Swift
  become shared cases or Rust tests.
- **Mutation testing and the move to Rust:** the lots on code that stays (updater, menus, settings, AI, metrics,
  diagnostics, gestures, shell glue, tools, web pages) keep their value and go on. The lots on engines that move to the
  core (hotstrings matcher, tap-hold, word engine, layout conversion) land what is finished but stop chasing their last
  survivors: their tests become shared case files the Rust module must pass, and the core itself is measured once with
  `cargo-mutants`, one implementation instead of four.

## Resume here: state of 2026-12-26

Everything asked for 2.0.0 except mutation testing (another fleet) and Weblate (after 2.0). In this order:

- [ ] **Publish the first 2.0.0 prerelease.** A complete CI run of `dev`, once green, publishes `v2.0.0-dev.1`. The reds
      are repaired on `ci-green-3`; a job that ran and failed is never run again.
- [ ] **Languages of the phone keyboard downloaded when chosen** (`keyboard-word-downloads`, after this batch), then the
      words of the metrics in the completion of the computers (`keyboard-metrics-words`, when the metrics lots allow it).
- [ ] **In progress on their own branches (2026-12-27):** `ios-keyboard` (types on the simulator), `packages-wave-2`,
      `site-phone-2`, `ci-green-3`.
- [ ] **Phone keyboard on real systems, what is left** (`.github/workflows/android-emulator.yml`, started by hand): a public
      privacy policy for the store page. An emulated Android 16 sometimes misses the Home gesture or a turn of the
      screen: Google's keyboard fails there too (`tools/compare-keyboards.cjs` of the application), so no cause in ours is
      known. On an emulated Android 14 with three buttons, a page made anew by a turn loses its keyboard until its field
      is touched: Android makes the page anew a second time (`34-remade`; with gestures it comes back 8 times of 8).
- [ ] **Phone keyboard after 0.50.0, what is left** (`apps/ergoptia/src/android`): a letter touched in place of Enter or ★
      is not repaired as one touched in place of Backspace or the comma is (which neighbor was meant is not measured); an
      application's own « Send » button does not tell the keyboard, so only the Enter key corrects the last word; try on a
      real phone the new bar, the repaired strays and the time of a drag of the floating keyboard: only emulators and
      tests saw them.
- [ ] **Corrector, next:** grammar the two neighbors do not show (« j’ai manger », « vous aver »), measured on text kept
      aside; the floors of `context_quality.json` only rise.
- [ ] **GIF and memes, what is left:** try Klipy and GIPHY with real keys on a phone; decide whether the application brings
      keys of its own; try a sticker in WhatsApp and Signal; receive a picture shared by the gallery in « Mes images ».
- [ ] **Clipboard manager of the phone, what is left:** try on a real phone the icons of the applications, sharing, giving
      a kept screenshot or a copied picture to an application and the swipes; move its texts to the catalog; time a
      history of 5,000 copies there (3 ms for a letter of a search on a computer); check there the Android Keystore, the
      alarm that forgets the sensitive copies (Android may delay it by some minutes) and what password fields tell of their
      text; try there a sensitive picture in applications that may refuse to read one through a pipe.
- [ ] **Finish the mutation campaign**: the lots, who does what and the rules are in
      [docs/plans/mutation-lots](docs/plans/mutation-lots/README.md).
  - **Stopped on 2026-12-27.** 11 finished lots and parts of two others are on `dev`; everything else is on the `mutation/*`
    branches. Each branch has the details in its own `TODO.md` and lot page: keep its entries when it lands. The latest
    notes and commit numbers are in `RESUME-MUTATION.md`, branch `coordination`.
  - [ ] **1. Bring the finished lots to `dev`**, a few at a time, the whole Windows suite included
        (`node tools/test/run-ahk-wine-suite.cjs --all --budget=3600`). Shipped changes already read:
        `actions-macos-shortcuts` `4995a4386a` (the joined branch holds `0f1372a558`; 17 more false equivalents have their test
        since, to measure again), `tools-diagnostics-rest` `eb39c25de4` (the joined branch holds `716b89788d`), `tools-diagnostics-python`
        `e337813cde`, `keyboard-macos-engine` `99d9ca1e2b` then `keyboard-macos-runtime` `7faae9b63a`,
        `shortcuts-windows` `0ab6cbba`, `keyboard-linux-after` `e588455f55` (the joined branch holds `c9e2485841`), `gestures-windows` `6c285e3422`. They are
        joined, in this order, on `mutation/integration-5` if that branch exists; if not, join them again. To read, then bring: `shortcuts-lua`, `gestures-linux`,
        `tools-dev-bench`, then the unfinished lots, whose tests and corrections are worth having.
  - [ ] **2. Bring the repaired measuring tool first** (`mutation/tools-maintainer-mutation-tests`, `dc04c85e66`): it
        confirms the Windows kills, reads a truncated V8 report and refuses an equivalent that covers several mutants. 47
        configurations must be narrowed before their final run passes. For a branch that waits:
        `git checkout dc04c85e66 -- tools/mutation ':!tools/mutation/modules'`.
  - [ ] **3. Judge again the equivalents that cover several mutants**: 2,070 Lua entries on `dev` cover 8,010 places
        where a real survivor can hide (`ai-macos-models`, `platform-lua`, `ai-macos-api`, `hotstrings-macos`,
        `diagnostics`, `hotstrings-linux`); 109 in `core-windows`, 111 in `hotstrings-windows`.
  - [ ] **4. Judge again the Windows lots called finished** with `--rejudge-unnamed`: the old tool could count a kill
        that never happened. `keyboard-windows`, `tap-hold-windows` (11 files), `shortcuts-windows`, `gestures-windows`
        (measure stopped at 1,923 of 6,812).
  - [ ] **5. Finish the lots under way**:
    - [ ] Windows: `core-windows`, `core-windows-b` (tests written, about 23,600 mutants never judged officially),
          `hotstrings-windows` (541 open, and 45 files on `hotstrings-windows-b-end`), `menu-windows`,
          `metrics-windows` (about 9,000 never judged), `actions-workflows-windows` (22 files), `ai-windows-engine`,
          `ai-windows-ui` (not started), `settings-windows`, `diagnostics-windows`, `layouts-windows`, `updater-windows`.
    - [ ] macOS: `keyboard-macos-engine` (half of `init.lua`), `shortcuts-macos` (15 files to confirm), `metrics-macos`
          (29 of 67 files), `hotstrings-macos`, `updater-lua`, `settings`, `entry-points` (its macOS and Windows files).
    - [ ] Linux: `ai-linux`, `metrics-linux`, `hotstrings-linux`, `tap-hold`.
    - [ ] Web and tools: `web-layout-editor` (1,112 open; `editor_page.js` from line 3,640; lines 3,800 to 4,899 are on
          `web-layout-editor-3800-tests`), `web-metrics` (366 open),
          `web-hotstring-editor` (61 open), `core-shared`, `tools-build-python-a` (`remap_runtime_build.py`),
          `tools-maintainer-mutation`.
  - [ ] **6. `tap-hold`** (`mutation/tap-hold-end`, `cb2e1c3b16`): bring it after `keyboard-linux-after`. The correction of
        the slow rolls is `8b9662ec67` with `07a5326b53`, never one alone. Still open on macOS, older than this work: a
        modifier that stays on once every key is up (two paths), a letter typed late, a slow roll taken for a shortcut.
        The lot page has the table of the differences to decide.
  - [ ] **`hotstrings-macos`, read before `dev`** (`bbfb6ca6da`, damaged line alone in a personal file): Linux tolerates it
        in `personal_hotstrings.toml` only, macOS in every file of the user; a truncated personal file is loaded without
        its unreadable lines in place of the last valid version, and no test holds that choice.
  - [ ] **7. `swift`: not on `dev` before the trial on a real Mac** its page describes (`mutation/swift-end`, 72.31 %).
  - [ ] **To try on a real machine**: Windows, fast typing with key chords, the Caps Lock light, Caps Word with the
        touchpad, the touchpad after a restart, the 8 gesture mutants of `gestures-windows`; macOS, a slow roll with one
        hand and « Stop » while the keyboard is being rebuilt.
- [ ] **Diagnostics left by the mutation lot `tools-diagnostics-python`** (2026-12-27, all under `tools/diagnostics`):
  - [ ] `hs274_native_build.py` lines 716, 992, 1117: a missing directory raises `FileNotFoundError`, not a typed
        refusal. Sealed by digest in `tools/build` (lot `tools-build-python-a`).
  - [ ] Stale source pins, none attesting a Mac trial, no command re-pins after review: `number_row_current_network_causal.py`
        (`FIXED_SOURCE_PINS`, `CURRENT_NETWORK_ROLES`), the number-row preparer, generator and their fixtures, `INPUTS` of
        `run_installed_sdk_software_controls.py`. The frozen run 38086232014 fixtures are not stale: keep them.
  - [ ] Never run on a Mac: the PTY wrapper step (tooltip cell of `ci-macos.yml`), the baseline contract step
        (`remap-runtime-build.yml`) and `macos-helper-environment.yml` (started by hand).
- [ ] **Repair the macOS statistics files whose row numbers restarted** (maintainer decides): after a cache rebuild,
      recent rows leave the statistics though the file still holds them. New cases no longer happen. Facts, steps and
      tests: [metrics-macos.md](docs/plans/mutation-lots/metrics-macos.md).
- [ ] **Say in the purge question what a purge leaves** (maintainer decides): exported files, and copies left in a
      former copy folder. The question now reads as if everything were erased.
- [ ] **After the mutation campaign, sort `tools/build` and `tools/diagnostics` into folders** (branch
      `reorg/tools-build-diagnostics`: paths replayed, builds on a real Mac and Windows not run), then split `tools/test`
      by area.
- [ ] **Rename `_shared` to `common`** (`restructure-features`, about half a day, while nothing else lands on `dev`).
- [ ] **American English in the names of the code** (`quality-bar-2`): docs and Linux are done; macOS, Windows, shared
      code, packages, tests and tools remain.
- [ ] **Remove `MenuRenderer_AppendFrameData`**, its private helpers, its tests and the `DeclaredFrames` path: no menu
      declares a frame since 2026-12-20. On its own branch, after the mutation branch `menu-windows` has landed.
- [ ] **Find why the Windows reload held a key for 3 to 4 s** in the stress job « prepared off » (2026-12-26, one hosted
      machine out of 13 runs; the key came out late). On its next red, read whether the stall names `GameKeys.Send`. It
      does not block a release.
- [ ] **A key struck while the driver starts can leave it without hotkeys** (maintainer decides). AutoHotkey 2.0.26 arms
      the 750 hotkeys written under `#HotIf` before the first statement; a key then makes it read a null pointer
      (0xc0000005 at 0x14005F01E). Traced under Wine, about one reload in 400 at a key every 15 ms on a loaded host; not
      measured on a real Windows. Cures: register these hotkeys from the script (sure, but it changes every tap-hold
      file); report it to AutoHotkey and pin the repaired version; or have the previous driver start a dead successor
      again (prepared reload only). Until then the test of the prepared reload can fail. Details: `windows-ahk.md`,
      `project-ahk-key-before-the-first-statement`.

Only the maintainer can do these: add the Android signing secrets, read the Dependabot alerts, submit the layout to
xkeyboard-config, publish on npm and PyPI, try the app on a real Mac, decide
whether the computer learns words by default, and say when 2.0.0 goes to `main`.

## Blocks every release: updates from the published versions (2026-12-23)

- [ ] **[macOS] What the update keeps beyond the app itself: permissions and login item, from the published v1.2.0, on the
      maintainer's Mac.** The rest is proven on real Intel Macs since 2026-12-23, from v1.1.5, v1.2.0 and v1.2.1-dev.7:
      one app left and running, signature, preferences, older copy in the Trash (`macos-update-proof.yml`, before every
      release).
- [ ] **[macOS] The first start on a work Mac whose user is no administrator is tried on a real Mac:** the app copies
      itself to `~/Applications` and opens that copy. It started it the way that left nothing running after an update,
      and now uses the same repaired handover (`CopyHandover.swift`), but no run covers this path.

## Priority: finish the source reorganization (maintainer, 2026-12-22)

- [ ] **Move the app's features into packages, as soon as possible, without waiting for v1.3.** The roots are done
      (`src/` and `static/` are gone, 17 packages hold their code by OS), but most files still live in
      `apps/ergoptia/src/{windows,macos,linux,_shared}`: the macOS and Linux halves of hotstrings, shortcuts, gestures,
      tap-hold, clipboard, dictionary, keyboard and the metrics windows. Target and order: the structure plan and its
      `steps.md`. One module per batch, first those no branch in flight touches, then each other one as soon as its
      branches have landed. Details and the finished moves: « Restructure batches after v1.2.0 » below.

## Requests of 2026-12-24 (comparison pages)

- [ ] **Propose Ergopti to xkeyboard-config**, so that Linux includes it, as it does Bépo and Ergo-L. The MIT license
      allows it.

## Handover 2026-12-08 (Windows session, read first; checked 2026-12-09 09:40 Paris)

State: v1.1.3 is the latest release (published 2026-12-09 02:07 Paris). Branch `a11y/tool-limits-plain-language` holds
3 local commits (the site palette at 7:1 among them): rebase on `dev` and push.

Landed on `dev` from the 2026-12-08 requests (finished items leave this file; history in Git): the macOS capture →
Karabiner chain (b387d80db6), the dictionary switches' TOML save (1ce7538f19, Windows 4f5bf1be32), the macOS
auto-click (c0f623a9a6, c21da3b203), the retired hotstring section migration (ee09b506ce), the slow ignored-window
probe and pathwatcher (7834cab6a6, e6c81e61c5), the Windows bundle workspace leak (82b927faa7, b8653f8b73, 4c611d370c),
Right Ctrl, Left Alt and Win held as themselves (17c495468e, a10c94f9fd) and the firmware Ctrl+V macro under a roll
(9b1f313471, d3cee21065). The macro still typed « V » under every Shift in v1.1.3: the emulation now registers its
Ctrl+Shift and Alt+Shift chords exact, so the hook keeps the macro's Ctrl at key-down (`macro-ctrl-shift-v`). Left
open: a left Ctrl (or Caps Lock) whose hold is a synthetic Ctrl presses it only when its thread runs, so a macro's V
struck within that delay still finds no Ctrl. Their real-machine checks are in TODO-tests-windows.md (« From the 2026-12-08 handover ») and
in the Mac item below.
From the 2026-12-09 requests: Escape during a macOS screenshot is a silent cancel (08b1163d20) and an empty
auto-click app list clicks in every app on the three OS (25f1cb9bb6); field checks `screenshot_escape_silent` and
`keep_awake_empty_apps` in TODO-tests-macos.md.
The 69 CodeQL alerts #107 to #175 are fixed in code on `dev`, none dismissed (maintainer decision of 2026-12-09):
shared escapers (`tools/lib/text/text-escape.cjs`), one HTML strip scanner (`tools/lib/text/html-strip.cjs`), bash scripts run
from a file (`spawnBashScript`), the site test server redirecting to its own directories only, bounded mock LLM
requests, a per-run container API key, the relay hop accepting only an offered SOCKS method, and the archived refusal
probe made linear. They close on the first `main` analysis that holds the fixes.
CodeQL alerts #178 to #181 are fixed on `dev` (2026-12-16: the Python test TLS servers refuse TLS 1.0 and 1.1, regexes
take literals through `escapeRegExp`, the dev banner check strips through `html-strip.cjs`); #177 (relay hop SOCKS
method, RFC 1928) is dismissed as a false positive with its reason. CodeQL Go (default setup) analyses the
`native_http` root package and resolves `golang.org/x/sys/unix`: no pin is needed.
The 2026-12-16 release broke three times on lanes only `main` runs: every other ref now runs a « Mutation rehearsal »
lot (`tools/ci/drills/mutation-rehearsal.cjs`) and the macOS release launch observer's unit tests on every build.

## Resume here: earlier list

Any agent can continue from this file alone. Follow [AGENTS.md](AGENTS.md) and the skills it routes; report to the
maintainer in French with Paris times, ask questions as multiple choice with the recommended option first, and record
every maintainer request here.

- **Push.** `dev` only, linear: `git fetch origin dev && git rebase origin/dev`, then
  `git push origin HEAD:refs/heads/dev`. Never force-push, never a merge commit (rebase branches, do not merge `dev`
  into them), never `main`, a tag, a release or a `Dev-Prerelease: yes` trailer. Do not touch
  `remap-runtime-v16.3.0-ergopti.6` or the ci-seed tags. `vendor/remap-runtime/manifest.json` moves only with a
  published runtime build (the maintainer authorized the 16.3.0-ergopti.8 pin of the Ergoptia rename on 2026-12-14).
- **Branches** (maintainer, 2026-12-06): land every finished branch on `dev` at once (rebase, push), then
  delete its worktree and branch; GitHub keeps only `main`, `dev`, `gh-pages`, `sparkle-appcasts` and `mutation`
  (never touch `mutation`). Helper tools go in the repository; nothing large on C: (WSL Debian lives in
  `D:\WSL\Debian`; never copy the repository into WSL `/root`).
- **Identity.** Every commit is authored and committed as the maintainer (skill `commit-and-push`), with no AI
  trailer (`tools/lint/check-commit-identity.cjs` checks it in the `commit-msg` hook and over each pushed range in
  CI); in a fresh container set the repository's local `user.name` and `user.email` first.
- **Gates** before each commit: `node tools/lint/format.cjs --check` (Ruff 0.15.8 on `PATH`),
  `node tools/lint/lint-conventions.js --fail-on-violations` and the tests of the change; never bypass the hook.
  Before each push: `node tools/test/verify-change.cjs --range=origin/dev..HEAD` (the `pre-push` hook runs it and
  refuses a red; `VERIFY_CHANGE_MAINTAINER_SKIP=1` is the maintainer's escape only).
- **Done** means local gates pass and CI on the three OS (ci.yml, `os_lanes=all`) shows no new red. Each push cancels
  the previous dev run: space the pushes so a full run completes, then read its reds by name.
- **Landing someone else's branch:**
  `git rebase origin/dev --exec 'git commit --amend --no-edit --reset-author --no-verify -q'`, then
  `node tools/dev/coordinator/renumber-suite-ordinals.cjs`, `node tools/test/test-js-feature-inventory.cjs`,
  `node tools/lint/check-commit-identity.cjs --range origin/dev..HEAD`, format and lint, push.
- **Site deploy.** Once a dev run completes with its 5 site jobs green:
  `gh workflow run deploy-site.yml --repo adrienm7/ergopti --ref dev -f run_id=<id>`.
- **New design questions:** pick the safest option that follows AGENTS.md, note « decided by the agent on <date>,
  to review by the maintainer » under « Maintainer decisions pending », and keep going.
- **Delete what you finish** in the same commit, naming it and its proof in the commit message; real-machine checks
  live only in the TODO-tests files. Never commit a non-anonymized field report, never cancel a CI run you did not
  start, never use `git stash`, `reset` or `clean` as shortcuts.

## Requests of 2026-12-21 (cloud session, Windows 11 field tests; resume here)

The eleven branches of these requests are on `dev` (custom layout emulation, Copilot key, personal shortcuts submenu,
gestures labels, hotstrings restore, metrics label, runtime names hidden, aggregated field report, macOS shortcut hints,
Windows menu style, menu stall and log export), and so are Ergotype and keyviz everywhere; the date families are
recommended on (d48eb7711a). Their Windows and macOS checks are « After pulling dev on 2026-12-21 » in
TODO-tests-windows.md and `tray_shortcut_hint` in TODO-tests-macos.md. Left:

- **Release:** « fix tous les rouges de la CI et publie une release sur main »: fix every red of the `dev` CI, then
  fast-forward `main` to `dev` (`ci-release.yml` publishes only when every lane is green). `main` is still at
  v1.2.0 (e3a25fe23f, 2026-12-16).
- **Follow-ups found on 2026-12-21:**
  - The slow `Menu.deferred_build` of the AI and layout submenus has no known cause yet; the PC's
    `Deferred submenu '<list>' probe:` lines (`deferred_submenu_probe` in TODO-tests-windows.md) name the slowest
    parts.
- **Runtime names still visible to users (left by `fix-hide-runtime-names`):**
  - The start-up shortcut Windows retargets after the exe's rename (`legacy_exe_rename.ahk`) still gets the former
    description, « Ergopti login startup »; a new one has the application's name.
  - The site's Compare and Platforms pages keep naming AutoHotkey and Hammerspoon (maintainer decision, 2026-12-21).

## Full accessibility (maintainer request, 2026-11-16, very important)

The goal is a totally accessible project: the site (ergopti.fr), Ergopti Studio (editor, Comparer, Optimiser,
benchmarks) on the site and inside the app, and Ergopti+ itself (menus, windows, dialogs, tooltips, onboarding) on
Windows, macOS and Linux. Target WCAG 2.2 level AAA everywhere (maintainer, 2026-11-23: the latest WCAG, AAA on the
site, Ergopti+ and every app window); every new page or window is held to it from now on.

Every automated part is a gate at zero since the [twenty-seventh
pass](docs/audits/accessibility/README.md#twenty-seventh-pass-every-baseline-at-zero-2026-12-16-paris-time): axe-core
(A to AAA), HTML_CodeSniffer's AAA, the 44 px targets, reading, zoom, reflow, plain language, cognitive checks and the
keyboard walks hold empty baselines on the site, the Studio and the app windows; NVDA, Orca and VoiceOver walk them in
`.github/workflows/accessibility.yml` against `tools/test/screen-reader/baseline.json`. A new finding fails CI. What
only a person can check is in the TODO-tests files (`accessibility_voiceover`, `tray_reading_font`, `screen_readers`,
the Orca rows of TODO-tests-linux.md).

## Keyboard display from a .keylayout (maintainer request, 2026-12-17)

The site's keyboard drawings read a hand-kept JSON that copies the layout badly (dead keys typed by hand, levels
missing, no diaeresis on AltGr). Start again: the only input that fills a keyboard is a `.keylayout`.

Done: `@ergopti/keyviz` (`packages/layout/keyviz`, an npm workspace, not published) reads any `.keylayout`, draws it on
fifteen geometries as an accessible SVG with a table view, and every keyboard of the site, the Lab and the app windows
is drawn with it (`test-keyboards-use-keyviz.cjs`); the hand-kept `static/layouts/visualisation` JSON, its display patch
and its codegen are retired, and the plus variant reads its hotstring layers and tap-hold keys from their data. Left:

- [ ] **Hotstrings vectors as unit cases.** They keep their `*_vectors.json` names until the drivers read them as
      `tests/common/unit/*.cases.json` instead of through the mount.

## Ergopti Studio

Design: [layout-editor.md](packages/layout/editor/docs/layout-editor.md), [layout-analysis.md](packages/analysis/analyzer/docs/layout-analysis.md),
[analyser-scores.md](packages/analysis/analyzer/docs/analyser-scores.md), [layout-optimizer.md](packages/analysis/optimizer/docs/layout-optimizer.md); the
analyzer study is [packages/analysis/analyzer/docs/layout-analysers/report.md](packages/analysis/analyzer/docs/layout-analysers/report.md) (its section 15
waits for the maintainer's review).

## Parity audit

The [coverage and remaining-work register](apps/ergoptia/docs/platform-parity-audit.md#review-status-at-pause--november-5-2026)
and the campaign reports under [docs/audits/platform-parity/](docs/audits/platform-parity/) record what is done.
Native receiving stays unqualified everywhere; the real-machine scenarios are in the TODO-tests files.

## Carried over from the 1.0.9 requests

- **Windows boot, what is left (2026-12-24, hosted Windows).** Every hotstring family, the metrics and three personal
  files on, a source run is ready 1.4 s after its start and a compiled reload answers its first key in 0.7 to 1.3 s
  (`bench-ahk-startup --profile`, `bench-ahk-reload --compiled`). Reading the script is the largest step, 0.45 to 0.6 s
  compiled and 1.3 to 1.9 s from the sources on the maintainer's PC: it follows the volume of code, and the exe keeps
  the whole AI runtime by decision (2026-12-14, about 90 ms). Before the first key, no other step is above 100 ms: the
  layout's hotkeys 80 to 95 ms, checking the bundled programs 30 to 50 ms, the schema registry 26 to 37 ms, the menu
  manifest decoded for the category gates 25 ms, the locale 18 to 24 ms, asked by the gestures while they load. The
  hotstrings (100 ms, 260 ms with the personal files) register once the layout answers. What hides all of it is
  `script.prepared_reload` (« What is left of the keys around a reload »): 0.17 to 0.25 s. To time on the maintainer's
  PC: these stages, with his files.

## Remaining code work

### macOS

- [ ] **Drop MTPLX's transformers override once its publisher accepts 5.25** (2026-12-23). MTPLX 3.1.0 still asks for
      transformers below 5.23, which has GHSA-p9cj-vqc4-6qf6; `mtplx_python/pyproject.toml` forces 5.25.0. Pillow's open
      flaw has no fixed release: `tools/data/accepted-advisories.json` says why nothing reaches it, and the daily check
      reports the release that fixes it.

- **Compiled-module cache, to decide after a Mac measurement (maintainer, 2026-12-22: wait).** A boot compiles about 780
  Lua modules from source each time. A cache compiled on the user's own Mac by its own engine would skip that.
  Harness figures, Lua 5.4.6 on Linux, on a start-up of about 785 ms: 105 to 140 ms less when each source is compared
  byte for byte (23 MB of cache), about 185 ms with its size, date and inode only (9 MB). (1) Measure first: on a Mac,
  add up the « Boot stage requires » lines of the driver log; they time each module's load, its own code included, so
  they are the most a cache could save. Under 100 ms, drop the idea. (2) The blocker is security, not staleness: Lua
  does not verify bytecode, the user's cache folder is writable by any of their programs, and the driver would run it
  with its Accessibility rights. Comparing the sources does not detect altered bytecode. It needs an authenticated
  cache, for example signed with a key kept in the Keychain; whether that is feasible and keeps the gain is not known.
  Linux's package (docs/memory/maintainer-decisions.md, 2026-11-11) is a different case: it belongs to the installed
  tree.
- **Owned runtime reinstall over a complete install (field log 2026-12-16, 1.2.0).** Fixed: the install's stale step
  now retires the VirtualHIDDevice job, its plist and its ledger too (the first-install helper refused a loaded job
  after publishing, so every reinstall ended `install_cleanup_pending`); the shell relays the helper's trail after a
  half-finished result, so the log names the step; the identity refusal names the failed proof (`runtime`,
  `app_signature`, `embedded_signature`, `module_signature`, `process_signature`, `launcher_image`...); the managed
  Ollama pull no longer writes `__pycache__` into the app bundle (`-I` ignored PYTHONDONTWRITEBYTECODE); the install
  dialogs and the progress window show a localized sentence per reason. Left: (1) once a field log names the failed proof, offer the runtime
  reinstall only for `runtime` and name an app reinstall for the bundle proofs (today every identity refusal offers
  the runtime reinstall); (2) the helper's `vhid-print-status-<n>` note ships with the next runtime build. The
  application name placeholder is done (`{@app}`, filled by `_shared/core/i18n/engine/product_names.lua`).
- **Ergoptia rename, macOS (maintainer decision, 2026-12-14; every identifier moved with the maintainer's
  authorization).** Done in code: `fr.ergopti.*` bundle, signing and launchd identifiers, `Ergoptia.app`, the owned
  runtime under `/Library/Application Support/Ergoptia` with its per-user `karabiner` home in the Ergopti support
  folder (runtime 16.3.0-ergopti.8), the first-start rename of a Sparkle-updated `ErgoptiPlus.app`, the copy of the
  former preferences, the one-time re-grant notice, the retirement of the former runtime in the first install's
  administrator shell, the `ErgoptiPlus.app.*` asset aliases feeding Sparkle, and the Homebrew `cask_renames.json`.
  Left (the upgrade's check is `rename_ergoptia_upgrade` in TODO-tests-macos.md): retire the aliases, switch the
  appcast to `Ergoptia.app.tar.xz` and drop `macos_former` once two stable releases after 1.2.0 have shipped and
  2027-02-12 has passed; 2.0.0 keeps them (confirmed on 2026-12-24).

### Windows

- [ ] **`enabled = 1` under `[home_row]` of `tap_hold.toml` turns the home row on under Windows only** (seen 2026-12-27).
      macOS and Linux want a boolean, report the number and keep the default. `HomeRowSections` hands Windows the
      booleans as 1 and 0, so `_HomeRowReadValues` cannot tell them from a number. Add the case to `home_row/settings.json`.
- [ ] **Touchpad restart, to try on a real Windows with a precision touchpad:** « Auto-configure » from the Gestures
      menu, accept the UAC prompt, and check that the touchpad comes back and the log says « Touchpad restart
      completed ». The elevated script (`_GestureRestartBuildPsScript`, lines 1262-1307 of
      `packages/features/gestures/src/windows/engine/config.ahk`) is tested only against stand-in PnP cmdlets
      (`test_restart_worker_script.ahk`), and its elevation (`GestureRestartRunElevated`) against a stand-in `Run`.
- **What is left of the keys around a reload (2026-12-23, hosted Windows).** The first key of a prepared reload is
  served within 0.2 to 0.3 s, 0.63 s at worst (143 compiled reloads, one press that gave two characters). The first
  ordinary reload takes 1.2 to 2.9 s, against 3.6 to 9.3 s while the suspend watchdog still paused a driver that was
  ending. A press still gives two characters when the main thread is held longer than the 300 ms Windows allows: 4 of
  203 compiled reloads. Since the Wi-Fi read of the metrics has its own thread, no stall names it (3 machines, 153
  reloads, 2 presses doubled). The stalls left name nothing and use no processor: a blocking call or a pause of the
  hosted machine, which only a real PC can tell apart. The same key pressed again within 15 ms while the thread is busy
  can be dropped once: AutoHotkey runs one thread per hotkey. A press at the very instant of a Quit is lost: only a
  reload waits for it. At a typing pace a reload loses 1 press in 2800
  (2026-12-24, half of them with keys that took 100 ms; 224 in 1450 before): the same key again while its first press was
  still served, the case above. A driver run from its sources (never the executable) once reloaded again by
  itself 2 s after a start, its AI-off menu snapshot judged stale: seen once in 76 benches of 3 reloads under load, not
  since; the log now names what differs. An ordinary exit of more than 2 s makes
  AutoHotkey ask « Could not close the previous instance », which takes the focus: 13 of 1550 before the exit waited for
  the disk 4 times instead of 15, 8 of them on one machine, the window 8 times; 1 of 1600 since (2.3 s), the window never.
  A compiled driver of dev died once before its first reload (0xC000041D, 2026-12-24), without a
  warning in its log, the only lines the bench then showed: cause unknown, not seen again in 200 compiled reloads from 136
  fresh executables (9f7258c8a18). The compiled job of bench.yml keeps and reads the dump of the next one. Linux may open its error window while its daemon stops, as Windows did: not
  measured. Before `script.prepared_reload` can be on by default: the maintainer's own PC, with his log.
- **Keyboard hook stalls on a PC out of memory (maintainer's field report, 2026-12-17, dev 04cdc7ca9).** The errors log
  of the day holds 203 « Keyboard hook stall » lines (9 errors, up to 8.8 s), 175 naming no segment, mostly « it waited
  rather than computed: paging » with 92-98 % of memory in use. Fixed: the one named culprit, « UIA.SelectionPoll
  (655.5 ms) » at 18:59:48, was the selection poll creating the UIA worker process 30 s after it missed its ready
  deadline; the spawn now waits for free memory and paused input (`UIASW_StartWhenQuiet`, timed as `UIA.WorkerSpawn`)
  and failed starts back off up to 10 min. The « keystats dashboard » child of 1.1 GB was the idle sidecar warm-up (42
  starts from 18:00 to 21:00, no window open): it no longer starts at 85 % of memory, and its worker no longer rewrites
  the 1.1 GB reader image each time (copy of the store: 1234 → 734 MB peak working set, 160 → 95 s). The stall line now
  names the network, sensor and ingest timers, says when the slowest segment covers less than half of the hold, and
  counts the window events dispatched over the gap. Left: (a) stalls came 15 s apart (71 of 179 gaps, 7 expected by
  chance), the Wi-Fi poll's cadence: that poll has its own
  thread since 2026-12-23 (`stall_memory_pressure` in TODO-tests-windows.md tells whether they stop); (b) the warm-up worker still maps the whole reader image (734 MB of
  working set, 1.7 GB of commit on a 1.13 GB image): the historical half of the projection could read the read-only
  image through its bounded page cache (199 MB when no new ledger byte exists) whenever the refresh touched today only.
  Simpler and without its risk: give the worker a low memory priority, so Windows takes its pages before the driver's.
  Either needs a PC short of memory to be measured.
  The exported diagnostics report of that day still opened with the former product name: the heading now comes from
  the products manifest on the three OS.
- **Ergopti+ ★ key (maintainer, 2026-12-09).** Fixed: the emulated Ergopti+ typed Ergopti's j on its ★ key since
  the ★ remap was removed on 2026-11-22; its base level now comes from `ergopti_plus.keylayout` too (★ on KeyC, j on
  the ¨ key, ¨ on AltGr+Shift).
- **Tests.** Maintainer request (2026-12-16, « fais la conversion des tests Windows »): convert the Windows tests that
  read driver source into behavior tests, highest value first, each converted test seen failing once against a
  deliberately broken production line; 3,672 source reads when the request was made. For 2.0.0, only the tests that
  guard lost settings, stuck keys and wrong typed text (decided on 2026-12-24).
  Source assertions left to convert to behavior (3,526 `_Driver*` source reads in 973 files; 66 meta
  files still name `A_IsSuspended`, 55 of them outside comments; `tools/test/source-read-baseline.json` may only
  shrink). Counted over `windows/tests/**/*.ahk` as calls to
  `_DriverFuncBody`, `_DriverFuncBodyOrEmpty`, `_DriverSourceConcat`, `_DriverSourceNoComments`, `_DriverDirConcat`,
  `_DriverDirsConcat` and `_DriverFileSource`, and as `tests/meta` files containing `A_IsSuspended`. Guards that
  would send keys, paste or move the cursor when broken (text sender, inline auto-type, tap-hold, dead keys,
  `SimulateActivity`, the keep-awake start, the bridge start) need a seam first. Guarded a second time downstream,
  so a behavior test of their own guard could not fail: the ROI half-life tick, the click handlers, the updater
  background tick, the ShellRunner pollers, the ingest tick and the click-hold key watcher (its paused branch does
  what the running one does). Owners outside the headless runner (`Ergopti_OnSuspendEnter`/`Resume`, the layout
  poll, the model browser bridge, the WPM display module that only a `WPMWidget` double stands for) stay source reads
  until they get a harness.
  - [ ] After 2.0.0: convert the other source-reading tests.

### macOS

- [ ] **Item 31, owned Karabiner runtime** ([ADR 011](apps/ergoptia/docs/adr/011-owned-karabiner-runtime.md),
      [acceptance pass](apps/ergoptia/docs/tooling/owned-karabiner-runtime.md)). After the maintainer's WP9 pass (`owned_runtime_wp9` in
      TODO-tests-macos.md), delete the shared mode and set the three macOS `follow_up` rows of
      `_shared/core/network/data/owned_runtimes.json` to done. [BLOCKED] on that pass.

### All drivers

### Linux

- [ ] **[FIELD] A layout install keeps the layout manager open (maintainer decision, 2026-11-25).** Arch, KDE Plasma
      Wayland: installing Ergopti from the layout manager restarted the daemon and closed the window, and logged a
      spurious « WebKit process for 'layout_manager' terminated » ERROR. Linux now reloads the layout's hotstring
      extension, the emulation and the tray in place (`layouts/ui/layout_manager/change.lua`); macOS reloads only when
      the extension packs on disk changed; Windows applies the changed packs live. Left: on the tester's machine, install then uninstall Ergopti from the
      layout manager: the window stays open with the result line, the tray follows, Ergopti's hotstrings still expand
      and the log has no « Restarting the daemon » line.

- [ ] **[AFTER 2.0] Legacy Linux updater probes, kept in 2.0.0 (2026-12-24).** `tools/build/add-linux-legacy-update-probes.sh` adds
      `_shared/data/locales/en.json` and an empty `_shared/lua/` to the release tarball so pre-move updaters (v1.0.9
      … v1.0.10-dev.175) admit it. Remove that step, its call, `test-linux-legacy-update-probes.cjs` and the frozen
      helpers of `tools/test/fixtures/linux-pre-move-ownership` once the first release whose updater finds a staged
      shared root by `build_stamp.txt` has been out for one full release cycle. That release is v1.0.10 (2026-11-26) and
      seven stable ones followed. Kept in 2.0.0 all the same (decided on 2026-12-24): without them v1.0.9 and older can
      no longer update themselves, and the `common` folder of 2.0.0 needs a probe of the same kind for v1.0.10 to
      v1.2.0. Remove both together once a release after 2.0.0 has been out for one full release cycle.

## Ergopti's own fields: emulation and hotstrings everywhere, recording fields raw (maintainer decision, 2026-11-25)

The decision is in [maintainer decisions](docs/memory/maintainer-decisions.md) (« Ergopti's own fields type like any
other »). The hotstring editor page reports only its trigger field's focus (`_shared/ui/hotstring_editor/script.js`):
Linux holds the capture gate, macOS the keymap's per-field claim (`set_recording_field`, the editor's
`publish_focus`), Windows `platform/input/recording_field.ahk` (read by the layout rows, the dead keys, the number
row and the hotstring watcher, next to the game mode gate). The Linux magic key prompt is asynchronous
(`text_prompt.ask_async`), and so is every other tray text prompt since 2026-12-09 (`text_prompt.run` and
`await` for the multi-dialog ones). The application dashboard's category edit and the AI agent's command dialog follow
since 2026-12-24: no text prompt blocks the daemon any more, so the emulation and the hotstrings type in all of them. The macOS check of a
Karabiner-driven layout in the trigger field is `recording_field_karabiner` in TODO-tests-macos.md.

## Android and iOS keyboard (after 2.0; maintainer, 2026-12-25)

An app for the on-screen keyboard and for a Bluetooth physical keyboard. What matters: type with any layout, above all
those of our catalog (about 800), and the hotstrings. Everything else comes later. Each aid has its own switch and
strength, is on by default, and also serves the computer when it can. Nothing is read, stored or learned in a password
field, and nothing typed leaves the device. The platform limits are to verify on real devices.

The ideas come from the open source keyboards, the closed ones and the research, all surveyed that day:
[phone keyboards](apps/ergoptia/docs/research/touch-keyboards.md) gives sources, licenses and usable data. GPL, AGPL and
source-available projects give ideas only, never code or data. Each line ends with (who does it; where it belongs;
effort S, M or L).

### 1. The base

- [ ] **High.** Android physical keyboard: the same choice of layout. Decide between layouts supplied to the system
      settings and keys translated by the input method, which also serves imported layouts. (Android; L)
- [ ] **Medium.** iOS study, then a decision: a keyboard extension runs with little memory and serves the on-screen
      keyboard only; the system's own replaces it in password and phone number fields. Measure the memory limit. Find what
      a physical keyboard can get (layout in the keyboard's firmware). (Hamster and azooKey run a full engine there; iOS; M)
- [ ] **Low.** AI prediction: suggestions above the keyboard, a local model or a server the user chooses. Measure speed,
      memory and battery use first. (FUTO, a small model on the phone; Android; L)
- [ ] **Low.** The rest of Ergoptia: typing statistics, tap-hold, actions. (Android; L)

### 2. Touch: the key the finger meant

- [ ] **Medium.** A second set of areas for one thumb, chosen with the one-handed mode: done on Android. (ContextType: 20.6 %
      fewer errors; iOS; M)
- [ ] **Low.** Ignore a palm or a second touch at the edge, and correct for the movements of a walk. (WalkType; Android; L)

### 3. Prediction

The engine of sections 3 to 5 is written in Java and measured
([figures](packages/features/dictionary/docs/word-context.md)). A line stays open until the Android app uses it and a
phone has tried it. The engine has: the next word, completion in context, several languages, strengths, a learned word and
its removal, and every correction below except accents between two real words, the word before, and what is shown.

- [ ] **Low.** The completion written in gray after the cursor, accepted by a key. (iOS; all; M)

### 6. Gestures and editing

- [ ] **Medium.** Swipe typing, what is left ([measures](packages/features/touch-keyboard/docs/swipe-typing.md)): try it on a
      phone and time it there, then iOS. (CleverKeys, FUTO; Android, iOS; M)
- [ ] **Low.** Shift changes the case of the word at the cursor: done on Android. (SwiftKey, LeanType; the others; S)
- [ ] **Low.** The result of a sum when « = » is typed: done on Android. (LeanType; the others; S)

### 7. Comfort and accessibility

- [ ] **High.** Height, margins, gaps and text size, set apart for portrait and landscape: done on Android. (HeliBoard,
      Unexpected Keyboard; iOS; S)

### 8. What users of the other keyboards say

From about 4,000 reviews and comments: counts, sources, rules and options in
[keyboard reviews](apps/ergoptia/docs/research/keyboard-reviews.md). Everything useful is to be done, in this order. Read in the code
of 2026-12-27; each line of faults starts by a test that fails.

Faults others are blamed for, and we deserve too:

- [ ] **High.** A site, a file or the start of an address keeps its letters: done on Android (`Token`). (iOS; check the computers; S)
- [ ] **High.** The space after a picked word is only lent, and before « ? ! : ; » the language of the sentence decides: done on
      Android (`Apart`, `Predictor.apartIn`). (iOS; S)
- [ ] **High.** No capital after « etc. » nor where it was refused, one after « « »: done on Android (`Capitals`). Left: the words
      offered follow Shift, and have no capital after « : », « ; », « … » and an abbreviation. (engine; Android, iOS; S)
- [ ] **Medium.** The page of signs gives the letters back in a new field, after Space and an apostrophe: done on Android. (iOS; S)
- [ ] **Medium.** Backspace gives back the two spaces of a period: done on Android. (iOS; S)
- [ ] **Medium.** Dictation goes on after a pause; « virgule » as a sign. (Android; M)
- [ ] **Medium.** The last word of a line is judged before a new line, and learned; Enter that sends changes nothing: done on Android. (iOS; S)
- [ ] **Low.** Options off at first, done on Android (`Extras`): lists as the line before, no-break spaces for units and French signs, selection dropped after a copy, words spelled slowly left alone. (iOS; S)
- [ ] **Medium.** Correction by the languages the user writes, whatever the layout, and each on or off: done on Android (`wordsFix_`). (iOS; M)
- [ ] **Low.** The spelling of the country (« colour », « Strasse », « Oui! » in Quebec): done on Android (`Region`). (iOS; S)

New, by use:

- [ ] **High.** A sign typed over a selection goes on both sides: done on Android. Cases in `wrap_vectors.json`. (HeliBoard; iOS; S)
- [ ] **High.** Backspace held erases words after a while; a slide on it selects words, back gives them back. (Gboard, SwiftKey; S)
- [ ] **Medium.** Slide from ?123 to a sign, then the letters. (Gboard, iOS; Android; S)
- [ ] **Medium.** Enter shows what it does, and a long press gives a new line where it sends: done on Android. (iOS; S)
- [ ] **Medium.** « / » and « .com » in the field of a site, « @ » in the one of an address. (iOS, Samsung; Android; S)
- [ ] **Medium.** Force of the vibration, a tick for each step of the cursor, volume of the sounds. (Gboard, SwiftKey; Android; S)
- [ ] **Medium.** Learned words: see, search, add, remove, export; a long press on a word unknown to all learns it. (SwiftKey,
      HeliBoard; Android, then the computers; M)
- [ ] **Medium.** Search in the settings; simple and advanced; profiles (simple, complete, large keys, developer). (Android, iOS; M)
- [ ] **Medium.** « Leave my text alone », a button in the bar: done on Android. (AnySoftKeyboard; iOS, then the computers; S)
- [ ] **Low.** The same letter erased twice at the same place is trusted as typed: done on Android. (iOS, computers; M)
- [ ] **Medium.** b, n or v hit instead of Space, and the reverse, is a missed space. (all phones; engine; M)
- [ ] **Medium.** TalkBack: what a long press on a key offers is among its actions: done on Android. (iOS; M)
- [ ] **Low.** Cursor: up and down from Space, faster when the finger is faster, a selection with Shift. (iOS, FUTO; Android; M)
- [ ] **Low.** Pictures in the history of copies. (HeliBoard, FUTO; Android; M)
- [ ] **Low.** Drawn words: a refused one comes last the second time, and two that make one are offered as one (off): done on
      Android. Left: « c’est » in one move; a letter or a
      word for Backspace. (iOS, Swype; Android; M)
- [ ] **Low.** The word at the cursor offers its other forms: plural, endings. (Swype; engine; M)
- [ ] **Low.** « Masquer les gros mots », off: coarse words are words like any other until then. Done on Android. (iOS, computers; S)
- [ ] **Low.** The signs of a long press by use, the color of a language, that of the application and an empty space
      before Backspace: done on Android, off. (HeliBoard, Samsung, Chrooma; iOS; M)

## CI acceptance

Each closes on a named green hosted or native run, recorded here. Closed on 2026-12-09: the first `main` pushes after
1.0.9 (v1.0.10 to v1.1.2 released; the dev site deploys, gh-pages `dev/editeur.html`), the all-green three-OS
checkpoint (`dev` run 48154770855 on dd5cec9f19: 112 jobs, Linux updater E2E and AppImage launch included), the
Windows CI reds of 2026-12-01 (« Unit tests (core) », « Driver startup », « Native cohorts and contracts », same run)
and the AHK report-sharing tests (`report.ahk`, `configuration.ahk`, `issue_link.ahk`, in the same run's Windows units).

- [ ] **Local gates catch what CI catches (maintainer, 2026-12-16: « c'est pas normal qu'à chaque fois on se rende
      compte des problèmes que quand on lance la CI »).** Done: the pre-push hook runs verify-change over the pushed
      range and its own reds block; the driver suites, their JS checks and the format run on what the change touches;
      a Windows PC boots the driver to ready (`full AHK startup smoke`), a Mac builds and tests the launcher
      (`swift-launcher`), a Linux host boots the driver to ready under Wine in three user states (`ahk-parse`); each
      check names the tools it cannot run without (`requires`). The last two date from 2026-12-24. Left:
      the Lua suites through WSL read the checkout over the slow Windows file bridge (Linux tap-hold: 25 modules in
      13 min, macOS: 16 in 11 min on this PC); find a fast path that keeps no repository copy in WSL.
- [ ] **Every app-meaning « Ergopti » takes the application's name** (maintainer, 2026-12-17: check every
      occurrence of the layout's name in the code base; about 90 % of them should name the application).
      `node tools/audit/product-name-occurrences.cjs` classifies each occurrence with the data rules of
      `tools/audit/product-name-occurrences.rules.json` (layout, Lab, domain, reverse DNS, repository, history, app);
      `--list app` lists what is left to rename and `docs/audits/product-name-occurrences.json` holds the counts.
      Order: user-visible texts first, then identifiers, file names, log tags and env vars by area, then the app root
      folder (M6 below). Done when the app class is 0 or each remaining rule states its `defer` reason.
- [ ] **Restructure batches after v1.2.0** (maintainer, 2026-12-15, target replaced on 2026-12-17; restructure plan
      section 9). Done: M1 (`site` into the site folder, a1e9c51538), the remote-contract mirrors (6000f5be26), the
      site public map (ecb17734d9), M2 (`site_media`, `site_documents`, `site_demo` in b53168ecb2, then `site_img`,
      `site.cname`, `site.favicon`) and M3 (`layouts.registry` into the shared folder with its 600 KB mirror at the
      frozen path, and `corpus` with no mirror) on 2026-12-15 and 2026-12-16, then batch 1 of section 9.8, `keyviz` into
      `packages/layout/keyviz` with the module template (63fd8216fa), on 2026-12-19, then on the same day `benchmarks`
      (old analyzer screenshots and a PDF, no code) into `packages/analysis/analyzer/docs/layout-analysers/benchmarks`, its path id retired
      (0b4b0933), and `analysis` (`analyzer` and `optimizer` in `packages/analysis/`, read by the app, the release and
      the site through the module mounts of plan section 9.12, 428c932a), and the `site` app into `apps/site`
      (0ae6cb8e) the same day: its code and public assets in `src/web/`, the built site unchanged; `site_static` stays
      the served `static/` root until its last product folder leaves. `layouts` went into `packages/layout/layouts`
      (8099bc7e3e): the registry in `catalog/common/<id>/` with each Ergopti source in its `sources/`, the KLA exports in
      `catalog/platforms/web/`, `0_old` in `packages/layout/layouts/docs/history/`; both former registry paths stay mirrored (a9c4c08977
      froze the `src/shared/layouts/registry` path the v1.2.1-dev prereleases read), then `format` (aef418e7f8: the
      loader and the format specification; the browser model joins it once packages reach the app bundles) and
      `generator` (412a12fc60: the Windows KLC generator and the keyboard layout DLL writer, then 9df76c7961: the macOS
      keylayout generator; the Linux XKB generator stayed with the installer in `static/ergopti/linux` until the app
      batch, then moved to `src/linux/xkb_generation`), then the first services package, `i18n` (`packages/services/i18n`, its driver code mounted byte-identical
      at the old paths, bb8f69ba), then `ai` (`packages/services/ai`, its menus and windows left in the app as views,
      cb48bbb3), and `updater` (`packages/services/updater`, its windows left in the app, 96a47cdd). The old M4 to M7
      are replaced by the
      apps-and-packages tree: `apps/{<app>,lab,site,video}` (`<app>` is the app's slug) and `packages/{layout,analysis,features,services}/*`,
      each module with its hand-edited files at the root and its code in `src/{common,<platform>}/`, published as
      `@ergopti/<name>`. Left, after the dev prerelease, one module per green batch, each first proven movable by the
      rename drill: `metrics` (an external consumer needs it), `corpus` (done 2026-12-19: `packages/analysis/corpus`
      in bb5e0174, its data under `catalog/` in 24186db6, its former URLs kept in 40232687), `layout/format` +
      `layout/layouts` + `layout/generator` (`static/ergopti` with the 1.3 MB mirror of `ergopti.linux`, the folder
      the pasted install.sh clones, and `static/layouts`), `features`,
      `services`, then the apps: `site`, `lab`, the app itself (its current root). Each
      move also adds: the root npm workspaces `apps/*` and `packages/**`, the gates that refuse an app reaching into
      package internals or a package depending on an app, and the per-folder locales (a string lives beside the
      code that shows it) under a new no-duplicate-string-across-folders gate. Last, done without waiting for D8
      (maintainer decision of 2026-12-20): `src/` left with the registry mirrors and `static/` with
      `static/ergopti/linux` (plan section 9.8 part 3, 2026-12-21). Also done: `video` into
      `apps/video/` (82ba0c93, 2026-12-19), still an independent project with its own lockfile; `metrics` into
      `packages/services/metrics/` behind module mounts (07a1e783, 2026-12-20), then each driver's metrics and the shared
      test tables of `ai`, `updater` and `metrics` (2026-12-22). Left, in order: `gestures` (prepared in
      `tools/maintainer/package-moves/`), `actions` and `workflows`, `shortcuts`, the driver halves of `tap-hold`,
      the drivers' own tests, then part 2 of the app in a quiet window (plan 9.8 and 9.12).
- [ ] **Rename `_shared` to `common`, before v2.0** (plan 9.8; the maintainer moved it before the release on 2026-12-23).
      One atomic change of the name everywhere, the packages included: a checkout-only rename would leave every resolver
      accepting two names for ever. It lands last, when no other branch is open. The Linux updaters already installed
      probe `_shared/build_stamp.txt` in what they download: the 2.0.0 packages keep that one file at its old place, and
      an update from each published version is proven on the real packages. It then ends the one exception to the
      `src/common` of the module template.
- [ ] **Runtime module roots through the module mount** (maintainer, 2026-12-19; restructure plan section 9.8). The
      `hotstrings`, `ai`, `updater`, `i18n` and `lab.ui` anchors are clear of tool literals but stay out of `movable`:
      the drivers reach them as `_shared/<name>` through Lua module names, AHK includes and page URL hops. Once the
      module-mount mechanism resolves module roots in the drivers, add each id to `movable` in the commit where its
      Windows and macOS drill gates pass.
- [ ] **Discoverability** (maintainer, 2026-12-17; part of the restructure). Goal: a newcomer finds anything in under a
      minute. The maintainer validated all nine items on 2026-12-17. First, cheap and before the big moves: items 1,
      2, 3 and 7.
  - [x] 1. (first, done 2026-12-18: generated by `npm run gen:where` from the `where` list of `manifest/paths.json` and
       each `module.json`, linked from the root README, checked by `test-where-map.cjs`) `docs/WHERE.md`, a task-to-path map generated from `manifest/paths.json` and linked from the root
       README; a test checks that every path it names exists. Examples: add a French hotstring →
       `packages/features/hotstrings/catalog/languages/french/`, a keyboard geometry →
       `packages/layout/keyviz/src/common/geometries/`, a system action → `packages/features/actions/catalog/`, a Windows-only
       string → `<module>/src/windows/locales/`.
  - [ ] 2. (first) The same shape in every module (final shape, maintainer, 2026-12-17): code in
       `src/{common,windows,macos,linux,web}/`, then `tests/`, `package.json`, `README.md`; a feature's hand-edited data
       in a nested `catalog/` package published apart (`@ergopti/hotstrings-catalog`, `@ergopti/shortcuts-catalog`,
       `@ergopti/workflows-catalog`, `actions/catalog/`), with a gate that keeps the engine reading the catalog and
       never the reverse; `corpus` and `layouts` stay full data modules; other data in one named folder
       (keyviz's geometries are code, so they sit in `src/common/geometries/`: the structure gate allows no other
       module-root folder).
  - [x] 3. (first, done 2026-12-18: `docs/templates/module-readme.md`, required sections checked by
       `test-module-readmes.cjs` for every folder with a `module.json`) One README template for every module (purpose, public API, where its data lives, how to test,
       « how to add… » recipes), with a gate that checks the sections.
  - [ ] 5. Tests colocated in each module's `tests/`.
  - [ ] 6. (schema `manifest/module.schema.json`, registry `tools/lib/modules/modules.cjs` and gate done 2026-12-18; each
       module gets its file when it moves; `keyviz` has its own since 63fd8216fa) A `module.json` per module (description, public entry, test command, platforms) feeding `docs/WHERE.md`,
       the README index and the publish CI.
  - [x] 7. (first, done 2026-12-18 as a generated block at the top of `docs/glossary.md`, since `GLOSSARY.md` beside it is
       the same file on Windows and macOS: names from `manifest/products.json`, terms from `manifest/glossary.json`)
       `docs/GLOSSARY.md`: the product names (from the manifest), tap-hold, magic key, repeat key,
       hotstring, workflow, roll, SFB, …
  - [ ] 8. **After 2.0.0, agreed by the maintainer on 2026-12-24:** a web translation platform (Weblate, for instance) so
       translators never touch code; `npm run i18n:missing` lists their work until then. It needs an account the maintainer
       opens, and its pull requests must pass the same locale gates.
- [ ] **Universal module template** (maintainer, 2026-12-18; restructure plan section 9.9). Every package and app uses
      `catalog/{common,languages/<lang>,platforms/<os>}/` and `defaults.toml`, `schema/`, `locales/`,
      `src/{common,windows,macos,linux,web}/` (pure `common`, per-OS `locales/` allowed), `tests/`, `module.json`,
      `package.json`, `CHANGELOG.md`, `README.md`, only the folders it needs; the shared folder is always `common`,
      never `core`. Tests: `tests/{common,windows,macos,linux,web}/{unit,integration,e2e}/`, no `cases/` folder; shared
      cross-implementation tables are `tests/common/unit/*.cases.json`, read by each platform's unit tests.
      `apps/<app>/catalog/` takes the menus (today's `menu.toml`) and the defaults. Gates to add: unknown folder at a
      module root refused; `src/common` purity (generalize the macOS OS-API purity ledger); OS parity declared in
      `module.json` with a written reason per gap; the `*.cases.json` tables replayed by every platform; entry points
      `src/common/index` and `src/<os>/index`; generated files only in `_generated/`. Add the `npm run new:module`
      scaffold. Done 2026-12-18: the structure gate (`test-module-structure.cjs`: unknown module-root folders, src/ and
      tests/ shapes, no `core`, unknown root and packages/ folders, shrinking `legacy` list in `manifest/paths.json`),
      `npm run new:module` and the root npm workspaces. Done 2026-12-22: the content gate (`test-module-template.cjs`: pure `src/common/`,
      parity in `module.json` matching the folders, an index file per code folder, generated files in `_generated/` only),
      whose ledger `tools/test/module-template-ledger.json` lists what is left to fix, with a reason each, and only shrinks.
      Done 2026-12-24: the cases-replay gate (`test-corpus-replayed.cjs`): each of the 405 shared tables is read by a
      check and replayed on every OS, or `corpus-replay-ledger.json` says why not. Left: emptying both ledgers (in the
      second, 3 tables to replay and 12 to decide), and requiring a `module.json` in every `packages/<group>/` child.
- [ ] **After 2.0: mutation testing per module at 100 %** (postponed by the maintainer on 2026-12-24; 2026-12-18; restructure plan section 9.9). A mutation
      config at each module root lists its code to mutate; the required score is 100 %. Extend beyond JavaScript
      (Stryker) with an in-house mutator for Lua (macOS, Linux) and AutoHotkey (Windows) that reruns that OS's unit
      tests, starting with `hotstrings`, `tapholds`, `updater` and `actions`.
      Postponed after 2.0, the tool's speed included (maintainer, 2026-12-24). Results so far: 19 shared JavaScript
      files at 100 % (5,686 mutants, last run on `main` on 2026-12-16), and a sixth of the hotstring matcher's Lua, 288 of
      344 mutants caught (83.7 %, 2026-12-24). `hotstrings-web` asks for 100 %, but no CI job runs it. The Lua tool is on
      the branch `mutation-tool`, not landed; AutoHotkey has none.
      Mutants in the code that decides, by folder name, so the scope still has to be written file by file with a reason
      for each file left out. Lua and JavaScript were counted, AutoHotkey is estimated from its operators:

      | Module                            | Lua     | AutoHotkey | JavaScript |
      | --------------------------------- | ------- | ---------- | ---------- |
      | hotstrings                        | 39,200  | 20,500     | 0          |
      | tap-hold                          | 8,900   | 3,300      | 0          |
      | updater                           | 14,400  | 6,800      | 500        |
      | shortcuts, with most actions      | 28,200  | 7,500      | 0          |
      | ai                                | 58,600  | 20,600     | 0          |
      | core                              | 42,700  | 12,200     | 1,000      |
      | metrics                           | 36,000  | 16,600     | 0          |
      | keyboard                          | 21,100  | 7,200      | 0          |
      | layouts                           | 20,300  | 6,800      | 0          |
      | settings                          | 14,900  | 11,600     | 400        |
      | gestures                          | 14,600  | 2,600      | 0          |
      | menu                              | 7,100   | 7,300      | 0          |
      | diagnostics                       | 11,100  | 2,600      | 0          |
      | analyzer, editor, keyviz          | 0       | 0          | 36,300     |
      | generator, optimizer, ergotype    | 0       | 0          | 8,100      |
      | all, the small modules included   | 326,000 | 128,000    | 47,000     |

      Cost: 16 % of the matcher's mutants were caught by no test. At that rate about 80,000 have to be read one by one.
      A Lua mutant took 7 s on a quiet 4-core machine and 24 s on a busy one, so all of them take about 160 hours.
      Plan: - make the tool much faster first: load the tests once and fork per mutant, run only the test cases that reach
      the line, choose the mutants of one compiled AutoHotkey program at run time, keep each result until the code or its
      tests change; - then CI shards, and in every module a count of uncaught mutants that can only go down; - then
      hotstrings, tap-hold, updater and the actions; - then the others by risk, the JavaScript modules at any time.
      Open question: is 100 % required of every module, or of the first four with the falling count on the others?

- [ ] **Engineering platform** (maintainer, 2026-12-18; restructure plan section 9.10). All eleven items validated.
      Item 1 is the top priority. Done and gated since 2026-12-21: 5, 6, 7 and 11.
  - [ ] 1. (first, URGENT) A monorepo task runner with a dependency graph and a cache (Turborepo or Nx), so local runs
       and CI run only the affected modules (maintainer: « 2 h of CI each time is untenable »). Plan: section 9.11.
    - [x] Step 1 (2026-12-18): `tools/ci/scope/change-impact.cjs` runs only the native lanes a dev push or a pull request
          affects, shared with verify-change; reasons in the run summary.
    - [ ] Check the first narrowed dev runs: the summary table and a skipped lane's Release preflight.
    - [ ] See the update of the published macOS applications in a complete run. Release makes that proof when it
          publishes, so the first published prerelease shows it. The rest of the complete run is proven (51979527714).
    - [x] Pre-push verdict reuse (2026-12-18): a passing verdict is reused for the same patches rebased onto commits
          that leave their files alone, and a remote that moved during the run gets the rebased commits
          (`tools/test/push-verdict.cjs`).
    - [x] Step 2a (2026-12-18): a narrowed lane whose change is only feature sources and tests runs only the Unit
          rows holding those features' tests, each with the listed files (`tools/ci/scope/unit-scope.cjs`; AHK `--files`,
          Lua `ERGOPTI_TEST_FILES`); Linux records scoped-out rows that `linux-ok` admits against the persisted plan.
          Integration, E2E, Build and Install still run whole.
    - [ ] Step 2a, JS gate: run only the touched features' checks in Common's Unit lots. Not done: Common's Unit
          stage (about 10 min) is off the critical path once the site chain is skipped, and
          `validate-js-feature-results.cjs` would need the same plan-bound admission per lot.
    - [x] Step 2b (2026-12-18): Common's site chain runs only when a changed file reaches a site page or a shared UI
          window, counted from the last green site judge; the Common verdict admits the skip against the persisted
          plan, and the site deployment publishes the site the named green run tested (`site-deploy-admission.cjs`).
    - [ ] Step 3: Turborepo with a GitHub Actions cache once `keyviz`, `metrics` and `corpus` are packages.
  - [x] 2. (first, done 2026-12-24: `.changeset/`, `npm run changeset` and `npm run version:packages`, gate
       `test-package-changesets.cjs`) Per-package versions and changelogs with Changesets, published to npm and PyPI from
       CI; the Conventional Commit scope is the module name, enforced.
  - [x] 2b. (first, with 2; done 2026-12-18: `manifest/commit-scopes.json` + `tools/lib/modules/commit-scopes.cjs`, checked by the
        commit identity gate in commit-msg and CI and by verify-change over a pushed range; projected into
        `.commitlintrc.json`, `.vscode/settings.json` and `.zed/snippets/git-commit.json`. Until the areas are modules,
        transition scopes are derived from the folders the paths manifest names and vanish as they move; delete the
        transition block when none is left) A closed list of Conventional Commit scopes: exactly the repository's modules, every
        one and not one more, derived from the `module.json` files (no hand-kept list), plus a minimal explicit list
        of root scopes (`ci`, `repo`, `docs`, `deps`, `release`). The commit-msg hook and CI refuse any other scope. Several
        scopes are allowed, comma-separated (`feat(ci,docs,hotstrings): …`), each from the list, at most 3 and in
        alphabetical order (gate); atomic commits stay the rule. Generate from the same source a commitlint
        configuration and the VS Code and Zed conventional-commit scope lists, so editors offer a dropdown.
  - [ ] 9. Supply chain: built and gated (`test-supply-chain.cjs`: npm provenance, the release's SBOM, Dependabot
       grouped per lockfile, the Scorecard badge). Check once 2.0.0 is on main: `ergoptia-sbom.cdx.json` is among the
       release's files and the first Scorecard run fills the badge.
- [ ] **Rename drill on every root and every OS** (maintainer, 2026-12-15). `tools/ci/drills/rename-drill.cjs` runs in
      the Common integration lot and moves only the movable roots no file spells any more (`--list` shows which).
      Done on 2026-12-16: every Markdown file and the two bundle manifests are literal holders; `site_media`,
      `site_img` and `corpus` joined `benchmarks`, `site_documents` and `site_demo` (a served root moves inside the
      folder that serves it, and the corpus URLs come from the public map); `.github/workflows/rename-drill.yml`
      moves on Linux in every complete run and on `dev` pushes that touch `manifest/`, `tools/maintainer/` or the drill, then
      runs the Windows gates (PowerShell native builds, AutoHotkey load gate and meta group) and the macOS gates
      (Lua meta group, launcher `swift build`) in the moved tree. Left: `ergopti` (68 literals: the release
      actions, `pyproject.toml`, the XKB Python tests that climb out of the root, `install.sh`), `layouts` (~185:
      `layout_library.json`, the codegens and tests), `site` (~444, 305 of them in
      `site-semantic-html-allowlist.json`) and the app root (~5,070); `--list` gives the current counts. Runtime
      lookups relative to a base folder (the macOS `base_dir .. "../../img/logo/"`) are invisible to the counter.
- [ ] **[CI] macOS release cells.** Item 31's lane runs once its runtime build is green.

- [ ] **(2026-12-24, maintainer) Make macOS 26 on Apple silicon required again once GitHub serves it reliably.** It
      runs beside every run and holds none back: a real failure is red, « no machine » reads « not proven » with the last
      day it was proven (`macos-apple-verdict.cjs`, `OPTIONAL_HOST`). Criterion: served in 10 complete runs in a row.

## Maintainer decisions pending

Each names the default kept meanwhile; an answer moves into the item or into
[maintainer decisions](docs/memory/maintainer-decisions.md). Coverage and mutation gates are no longer tracked here
(the maintainer handles them separately, 2026-12-01).

- [ ] **108. Per-keyboard bindings** (decided on 2026-12-23, for 2.0.0; branch `v2-per-device`). Any key of a chosen
      keyboard runs any action, on Linux and macOS; Windows cannot (`docs/memory/maintainer-decisions.md`). Done: the
      file's shape, every key and the chords on Linux and macOS, the ones known only by their HID usage included, their
      editor (Tap-Holds menu) and, on macOS, the shared actions Karabiner has no keys for. Left, checks on real machines:
      play/pause and a screenshot from a pad on a Mac (they go through F17, `relayed_actions.lua`); a key with no name,
      by its number, on a Mac and by pressing it on Linux; the media keys of a USB keyboard on Linux; two keyboards on
      Linux; two on a Mac, one of them the built-in one, with the typing delay measured while every tap-hold key is set
      apart (71 rules more per keyboard); and `keyboard_device_windows_probe.ps1 -Physical` on a PC with two keyboards.
- [ ] **109. Home row modifiers** (asked on 2026-12-24, for 2.0.0; branch `v2-per-device`). Letters of the home row that
      are modifiers while held, for the keys of the other hand, and one-shot modifiers on a layer (« Callum mods »).
      Done: the settings (`tap_hold.toml` `[home_row]`), the shared decision machine with its corpus
      (`_shared/tests/corpus/home_row/`), the three drivers and the window (Tap-Holds menu, `_shared/ui/home_row`). Left,
      by hand on a real PC, Mac and Linux machine: write a page of text fast, with no wrong shortcut; Ctrl+C, Ctrl+V and a
      two-modifier shortcut with each hand; hold a letter and click; tap then hold a letter, which repeats; the one-shots
      on the navigation layer; the test field of the window; lock the screen while a letter is held; two keyboards at
      once. To confirm by the maintainer: the one-shots take the left hand of the navigation layer by default.
- [ ] **110. A Tap-Holds delay with a fraction of a millisecond** (`time_activation_seconds = 0.3005` in `tap_hold.toml`,
      2026-12-27). To confirm by the maintainer: macOS now rounds the global delay to the nearest whole millisecond (301 ms),
      like a key's own delay and like Linux and Windows, and leaves the file as written; it used to refuse it and run the
      default delay. The other option is to refuse such a delay on the three systems.

## Maintainer's own tasks

- [ ] Create the PyPI projects of the packages and link them to GitHub trusted publishing (2026-12-17; restructure plan
      section 9.5). The npm organization `ergopti` exists since 2026-12-23.
- [ ] With 2.0.0: publish the first wave together, `keyviz`, `tap-hold`, `hotstrings-web`, `layouts` and `analyzer`
      (decided on 2026-12-23, in place of `keyviz` alone), with the steps of
      [Publish a package](docs/howto/publish-a-package.md#the-first-version-of-a-package). They are prepared; their
      `private` flags go in one last commit, just before the maintainer publishes each first version.
- [ ] **Phone keyboard on Google Play:** decide whether to publish there. The App Bundle is built and proven; the steps, the
      forms and two choices are in [Publish on Google Play](docs/howto/publish-on-google-play.md): a version without the
      access to the photos, which Google may refuse, and our signing key given to Google before the first release.
- [ ] **Terms of GIPHY:** read them before publication, since their page refused to open from the cloud. Is « Powered By
      GIPHY » in letters enough, or is the official mark needed? May each user bring a key?
- [ ] **Phone keyboard on Android 15 or 16:** try it with the gestures and with the three buttons, upright and on its side:
      the last row stays above the bar of Android, and Back returns to the menu of the settings.

## Coordination: the cloud agent and the Windows agent (set up on 2026-12-01)

Two agents work on `dev` at once: the cloud agent (Linux container: Node, Lua 5.4, LuaJIT, no AutoHotkey, Swift or
PowerShell) and the Windows agent (a real Windows machine). The 2026-12-01 log and the Windows agent's review list
were closed on 2026-12-09 (history in Git: `git log -p -- TODO.md`).

**Rules for both agents** (who pushes `dev` and who owns which files: [TODO-local.md](TODO-local.md), since 2026-12-27)

- `dev` is linear: `git fetch origin dev && git rebase origin/dev`, never a merge commit, never a force push, never
  `main`, never a tag, never a release. The cloud agent alone publishes releases and moves `main`.
- Hosted CI does not cancel the run in progress when you push to `dev` (`cancel-in-progress` is false there), but only
  the newest waiting run survives. So push when a batch is whole, not after every commit, and read the finished run
  before you push again. « Done » means the CI run of your pushed tip is green on the three OS, not your local gates.
- Stage exact paths. Never `git add -A`: a `node_modules` link once went to `dev` that way. Commit as the maintainer,
  with no AI trailer (`tools/lint/check-commit-identity.cjs --range origin/dev..HEAD`).
- The suite ordinals collide when both agents add a test: after each rebase run
  `node tools/dev/coordinator/renumber-suite-ordinals.cjs`, keep both sides' entries in the `suite.json` files, then
  `node tools/test/test-js-feature-inventory.cjs`.
- Format before every push, with Ruff 0.15.8 (the repository pins it; a newer Ruff reformats differently):
  `python -m venv /tmp/rv && /tmp/rv/bin/pip install ruff==0.15.8`, then `PATH=/tmp/rv/bin:$PATH node tools/lint/format.cjs --write`
  and `--check`. A line of Markdown that wraps an inline code span breaks Prettier's idempotence: keep spans on one line.
- Hosted CI gates that broke this week, so check them locally: `find-false-greens` (a scan loop must assert it matched),
  `audit-translations` (no unused key), `test-config-key-literals` (read the generated constant), the shared literal
  inventory (a hand-typed constant that is a file name, a limit or an enum word belongs in `identifiers.json` or
  `constants.toml`), `test-duplicate-constant-names`, `test-no-pinned-source-reads`, the AHK gates `test-ahk-loop-capture`
  (no loop variable read in a closure: use `.Bind`) and `test-ahk-local-same-as-global`, no dynamic `%Name%` read of a
  global inside a function, and `npm run gen` (a generated file must match its source).
