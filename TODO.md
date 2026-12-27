<!-- TODO.md -->

# ErgoptiPlus continuation checklist

Open work only. Latest stable: [v1.2.0](https://github.com/adrienm7/ergopti/releases/tag/v1.2.0). Conventions and
tags: [workflow and verification memory](docs/memory/workflow-and-verification.md#project-todo-checklist-conventions).
Finished items and their history stay in Git: `git show e20edbf92b:TODO.md` is the long form before the 2026-11-17
pruning.

This file lists features and fixes. The checks only real hardware can answer are in
[TODO-tests-macos.md](TODO-tests-macos.md), [TODO-tests-windows.md](TODO-tests-windows.md) and
[TODO-tests-linux.md](TODO-tests-linux.md).

## Resume here: state of 2026-12-26

Everything asked for 2.0.0 except mutation testing (another fleet) and Weblate (after 2.0). In this order:

- [ ] **Publish the first 2.0.0 prerelease.** The complete CI run of `94b0bf23eb` publishes `v2.0.0-dev.1` when green.
      A red is fixed on `dev`; a job that ran and failed is never run again.
- [ ] **Land the assembled batch** (about 70 commits: features moved into packages, engine renamed, tools by area, phone
      keyboard) on `dev` once the prerelease is out and its pre-push checks pass.
- [ ] **Land the phone keyboard 0.34.0** (branch `android-016`, on `dev` up to 0.32.0): suggestions sent away by a long press, the
      selected text changed or made a hotstring, several copies pasted together, one application apart, training.
- [ ] **Phone keyboard, approved by the maintainer on 2026-12-26:** the « Keyboard » lines below, one at a time, in order.
- [ ] Keyboard: one-handed and floating keyboard, above all for the unfolded screen.
- [ ] Keyboard: learn where this user touches each key and shift the areas, the drawing unchanged.
- [ ] Keyboard: an optional row with Ctrl, Alt, Esc and Tab.
- [ ] **GIF and memes, what is left:** try Klipy and GIPHY with real keys on a phone; decide whether the application brings
      keys of its own; pictures of the user as memes, found by the words they give them.
- [ ] **Share more between the phone and the computers** (maintainer, 2026-12-26): only what is Android's own stays in
      `apps/ergoptia/src/android`. To move into packages: the emoji list and its search, the clipboard rules, the shapes and
      columns of the keyboard, the palettes, and the settings, described once as data and drawn by each system.
- [ ] **Prepare the iOS keyboard** (maintainer, 2026-12-26): the word engine and the hotstrings are plain Java without
      Android; try to translate them (J2ObjC) before writing them again in Swift, and replay the same recorded cases. Build
      and test on the simulator in CI. Testing on an iPhone needs TestFlight, so an Apple developer account.
- [ ] **Autofilled codes:** show the code of a message that Android offers to keyboards (inline suggestions, Android 11).
- [ ] **Clipboard manager of the phone, what is left:** try on a real phone the icons of the applications, sharing, giving
      a kept screenshot to an application and the swipes; move its texts to the catalog; measure a history of several
      thousand copies.
- [ ] **In progress on their own branches (2026-12-26, evening):** `deps-security`, `android-performance`, `android-tests`,
      `android-audit-fixes`, `android-shared` (data shared with the computers), `android-comfort` (one-handed, floating, touch
      areas, Ctrl row), `keyboard-languages`, `ios-keyboard`, `site-phone-keyboard`, `ci-unstable`. Each is brought up to date on
      the `dev` that the mutation fleet announces in `conversation.md`, then landed one by one.
- [ ] **Bring back the lint and CI commits of the phone keyboard** (`0f92e5c158`, `a6fc43daf1`).
- [ ] **More languages in the word engine:** German, Spanish, Italian, Portuguese and Dutch are ready on
      `keyboard-intelligence` (`18726ce08f..3982b00fc8`). To land them: a `glued` line per language in `context.toml`,
      measured with words stuck two by two; the copy of `languages/<name>/words.txt` in `make-assets.mjs`; capitals kept by a
      correction (« Straße »); the scan records of the dictionaries, by name.
- [ ] **One learning core for the phone and the computers:** written in Lua on the same branch, and generated for AutoHotkey
      and Java. No application calls it yet. On Windows, saving 9,000 entries takes up to 127 ms: only while nobody types.
- [ ] **Finish the mutation campaign**: the lots, who does what and the rules are in
      [docs/plans/mutation-lots](docs/plans/mutation-lots/README.md).
  - [ ] **hotstrings-windows** (branch `mutation/hotstrings-windows-end`): seven files at 97.67 % before their last tests, 45 at 96.5 % at least
        (541 mutants not settled), 47 on `mutation/hotstrings-windows-b-end`. Being judged since 27 December; the equivalents that name
        several mutants are split. Then the final run. Start at « Resumed » of [its page](docs/plans/mutation-lots/hotstrings-windows.md).
  - [ ] **hotstrings-windows-b** (47 matcher and template files of `hotstrings-windows`): configuration
        `tools/mutation/modules/hotstrings-windows-b.mutation.json`. `typed_word` and `uia_selection_worker` at 100 %; the 45 other
        files are to measure. 45 of its 181 equivalents name several mutants: replace each by one checked entry with `occurrence`.
- [ ] **After the mutation campaign, sort `tools/build` and `tools/diagnostics` into folders** (branch
      `reorg/tools-build-diagnostics`: paths replayed, builds on a real Mac and Windows not run), then split `tools/test`
      by area.
- [ ] **Delete the branches ticked in [TODO-branches.md](TODO-branches.md)**: one command does it. The workflow
      `finished-branches.yml` then removes each branch whose work is on `dev`, a day after its last push.
- [ ] **Rename `_shared` to `common`** (`restructure-features`, about half a day, while nothing else lands on `dev`).
- [ ] **American English in the names of the code** (`quality-bar-2`): docs and Linux are done; macOS, Windows, shared
      code, packages, tests and tools remain.
- [ ] **Regression test for the retry on the prior release's log** in `run-compiled-save-upgrade.ps1`.
- [ ] **`MenuRenderer_AppendFrameData` has no caller:** use it or remove it.
- [ ] **Find why the Windows reload loses a key** in the stress job « prepared off ». It does not block a release.

Only the maintainer can do these: add the Android signing secrets, read the Dependabot alerts, submit the layout to
xkeyboard-config, publish on npm and PyPI, try the app on a real Mac, delete the branch `perf-windows-before`, decide
whether the computer learns words by default, and say when 2.0.0 goes to `main`.

## Blocks every release: updates from the published versions (2026-12-23)

- [ ] **[macOS] What the update keeps beyond the app itself: permissions and login item, from the published v1.2.0, on the
      maintainer's Mac.** The rest is proven on real Intel Macs since 2026-12-23, from v1.1.5, v1.2.0 and v1.2.1-dev.7:
      one app left and running, signature, preferences, older copy in the Trash (`macos-update-proof.yml`, before every
      release).
- [ ] **[macOS] The first start on a work Mac whose user is no administrator is tried on a real Mac:** the app copies
      itself to `~/Applications` and opens that copy. It started it the way that left nothing running after an update,
      and now uses the same repaired handover (`CopyHandover.swift`), but no run covers this path.
- [ ] **CI has installed and launched the built macOS app** since the move to `apps/ergoptia/src/`. Linux did (20 of 20,
      run 51370923366) and Windows too (run 51348244415); the macOS job was skipped in every `dev` run from 2026-12-22 to
      2026-12-24, a macOS end-to-end or build job being red before it.

## Priority: finish the source reorganization (maintainer, 2026-12-22)

- [ ] **Move the app's features into packages, as soon as possible, without waiting for v1.3.** The roots are done
      (`src/` and `static/` are gone, 17 packages hold their code by OS), but most files still live in
      `apps/ergoptia/src/{windows,macos,linux,_shared}`: the macOS and Linux halves of hotstrings, shortcuts, gestures,
      tap-hold, clipboard, dictionary, keyboard and the metrics windows. Target and order: the structure plan and its
      `steps.md`. One module per batch, first those no branch in flight touches, then each other one as soon as its
      branches have landed. Details and the finished moves: « Restructure batches after v1.2.0 » below.

## Requests of 2026-12-24 (comparison pages)

- [ ] **What the « Ergopti or Bépo » page must say:** Bépo's strength is to be a French standard (NF Z71-300, April 2019)
      and to come with Windows 11. Neither Ergopti nor Optimot has either, and they probably never will: the process is
      long. The improved AZERTY is in the same standard. Sources: `packages/layout/layouts/competitors.json`.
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
- **macOS "What's new" window on a slow start:** `updater/ui/changelog` still sends its queued texts after
  `webview_ready_safety_flush_ms` even if the page has not loaded, which loses them. The download window had the same
  fault; use its `javascript.lua` `when_loaded`.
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
- [ ] **Every top-level module importable by other projects (maintainer wish, 2026-12-17).** Each part becomes an
      `@ergopti/<part>` scoped package of the npm workspace (`npm install @ergopti/keyviz` installs only that
      part), with its own `package.json` (`exports`, `files`, version), README, LICENSE and tests, and no import of
      repository internals. Python parts offer the same split as pip extras (`pip install ergopti[keyviz]`).
      Prepared, still `private`: the first wave (keyviz, tap-hold, hotstrings-web, layouts, analyzer), then keyboard-web,
      emulator, optimizer and layout-optimot, then metrics, updater, ergotype-engine, format and generator (2026-12-24).
      Then corpus (the frequency tables whose license is open), i18n, ai and editor. The Linux converter is the pip package `ergopti`
      (`pip install "ergopti[xkb]"`; the name is free on PyPI); the other Python parts are repository scripts. Next:
      `hotstrings` and `hotstrings-catalog` once their folders have moved and the provenance of the derived sections is
      settled, and the modules that leave the app tree.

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

- [ ] **A list of lists over several lines in `personal_hotstrings.toml` is taken for a section by the Windows editor**
      (seen 2026-12-27). `k = [`, then `[[1]]` alone on a line, then `]`: `ReadPersonalToml` scans lines and shows a section
      « 1 »; a save is then refused with an inexact message. Nothing is lost.
- [ ] **`enabled = 1` under `[home_row]` of `tap_hold.toml` turns the home row on under Windows only** (seen 2026-12-27).
      macOS and Linux want a boolean, report the number and keep the default. `HomeRowSections` hands Windows the
      booleans as 1 and 0, so `_HomeRowReadValues` cannot tell them from a number. Add the case to `home_row/settings.json`.
- [ ] **A stopped digit-producer test leaves `apps/ergoptia/src/windows/tests/.digit_producer_*.tmp`** (seen 2026-12-23,
      three gate runs under Wine). `_DDP_Run` (`test_number_row_native_hkl.ahk`) writes its child beside the tests and
      moves it away only once the child ended, so a runner stopped or retried before that leaves it. The tree then reads
      dirty, and the pre-push hook runs every gate again. The runner should remove it once its processes have ended.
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

- [ ] **Ship the Encryptor with its current code.** Its compiled `main.scpt` is older than `main.applescript`: the change
      of 2026-12-07 (7038d09b44) never reached the packaged application. Compile it on a Mac (`osacompile`), in the
      build itself, so that a source edited elsewhere can never ship uncompiled again.
- [ ] **Item 31, owned Karabiner runtime** ([ADR 011](apps/ergoptia/docs/adr/011-owned-karabiner-runtime.md),
      [acceptance pass](apps/ergoptia/docs/tooling/owned-karabiner-runtime.md)). After the maintainer's WP9 pass (`owned_runtime_wp9` in
      TODO-tests-macos.md), delete the shared mode and set the three macOS `follow_up` rows of
      `_shared/core/network/data/owned_runtimes.json` to done. [BLOCKED] on that pass.

### All drivers

- [ ] **An apostrophe after a pause and a Backspace stays straight** (seen 2026-12-27, the three systems). Type `l`, pause,
      type `a`, Backspace, then `'`: the screen shows `l'`, not `l’`. `Typography_Typed` and `Engine:typed` forget the text kept
      from before the pause. Maybe a wanted caution: the maintainer decides.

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

- [ ] **High.** Android on-screen keyboard: choose any layout of the catalog or import one, and see it drawn from the
      same data as everywhere else. The grid must take layouts of every shape, their layers and their dead keys. Our own
      code; HeliBoard is GPL v3, which would bind our version. (nobody has such a catalog; Android; L)
- [ ] **High.** Android physical keyboard: the same choice of layout. Decide between layouts supplied to the system
      settings and keys translated by the input method, which also serves imported layouts. (Android; L)
- [ ] **High.** Hotstrings, in both keyboards: the shipped lists and the user's own, the magic key, the autocorrection,
      undo with Backspace; the engine replays the shared case tables of the three desktop drivers. (Android; L)
- [ ] **Medium.** iOS study, then a decision: a keyboard extension runs with little memory and serves the on-screen
      keyboard only; the system's own replaces it in password and phone number fields. Measure the memory limit. Find what
      a physical keyboard can get (layout in the keyboard's firmware). (Hamster and azooKey run a full engine there; iOS; M)
- [ ] **Low.** AI prediction: suggestions above the keyboard, a local model or a server the user chooses. Measure speed,
      memory and battery use first. (FUTO, a small model on the phone; Android; L)
- [ ] **Low.** The rest of Ergoptia: typing statistics, tap-hold, actions. (Android; L)

### 2. Touch: the key the finger meant

- [ ] **High.** The area around the likely next letters grows without the drawing moving, and the center of each key
      always types that key; strength setting. (Gboard, iOS; Android, iOS; M, in progress)
- [ ] **High.** Learn where this user touches each key and shift the areas to match, from about 200 touches; seen and
      reset in the settings. (Gboard, published studies; Android, iOS; M)
- [ ] **Medium.** Give the correction the position of each touch, so that a touch between two keys costs less than one in
      the middle of a key. (AOSP, Gboard; Android, iOS; M)
- [ ] **Medium.** A second set of areas for one thumb, chosen with the one-handed mode. (ContextType: 20.6 % fewer errors;
      Android, iOS; M)
- [ ] **Low.** Ignore a palm or a second touch at the edge, and correct for the movements of a walk. (WalkType; Android; L)

### 3. Prediction

The engine of sections 3 to 5 is written in Java and measured
([figures](packages/features/dictionary/docs/word-context.md)). A line stays open until the Android app uses it and a
phone has tried it. The engine has: the next word, completion in context, several languages, strengths, a learned word and
its removal, and every correction below except accents between two real words, the word before, and what is shown.

- [ ] **High.** The next word from the words before it, in French and English, with a switch and a strength. (Gboard,
      SwiftKey, HeliBoard; all; L)
- [ ] **High.** Complete the word being typed from its context, not from its frequency alone. (Gboard; all; M)
- [ ] **High.** Measure on text kept aside: first and third choice, keys saved, wrong corrections, against today's
      completion; the figures become a gate that only improves. (CleverKeys measures five keyboards; all; M)
- [ ] **High.** Several languages at once, each word judged in all of them. (SwiftKey, HeliBoard; all; M; the computer
      already does it for corrections)
- [ ] **Medium.** A quiet bar: only words that save enough keys, the typed word always there, three choices that do not
      move. Picking suggestions slows most people down. (measured on 37,000 people; Android, iOS; S)
- [ ] **Medium.** Other languages as files to download from our releases or to import, each with its source and license.
      The app has no Internet permission, so the browser downloads. (HeliBoard, Unexpected Keyboard; all; M)
- [ ] **Medium.** Names of contacts and of installed apps as known words, each asked for, off by default. (HeliBoard;
      Android; S)
- [ ] **Low.** The completion written in gray after the cursor, accepted by a key. (iOS; all; M)
- [ ] **Low.** Suggest an emoji for the word typed, and search one after a colon. (HeliBoard, FlorisBoard, FUTO; Android;
      S)

### 4. Correction

- [ ] **High.** Correct a mistyped word with the neighbors of the current layout and shape, not those of QWERTY: letter
      beside, missing, doubled or swapped. (AOSP for its own grid; all; M)
- [ ] **High.** One Backspace undoes a correction, and the word undone is not corrected again. (Gboard, SwiftKey, FUTO;
      all; S; the computer already undoes)
- [ ] **High.** Restore accents in context (« a » or « à », « ou » or « où »), only when the words around decide it. (French needs
      it most; all; M)
- [ ] **Medium.** A missing space: « bonjourtoi » gives « bonjour toi »; a letter beside the space bar counts as a space.
      (AOSP, VelociTap; all; M)
- [ ] **Medium.** Four strengths of automatic correction, from off to strong, and « suggest only ». (AOSP, AnySoftKeyboard;
      all; S)
- [ ] **Medium.** Underline a corrected word for a moment; a touch gives back what was typed. (iOS 17; Android, iOS; M)
- [ ] **Medium.** Touch a word already written to see its corrections. (AOSP, Hacker's Keyboard; Android; M)
- [ ] **Low.** Correct the word before once the next one is known, soon and only when sure. (Gboard: word errors from
      5.78 % to 5.07 %; all; L)
- [ ] **Low.** Android's spell checker, so that other apps underline mistakes with our dictionaries. (HeliBoard; Android; M)

### 5. Learning and privacy

- [ ] **High.** Learn words and pairs of words on the device only, with a switch and a list to read, search and delete.
      (HeliBoard, LeanType; all; M)
- [ ] **High.** A word is learned after being typed several times, the number being a setting, so that a slip is never
      learned. (LeanType; all; S)
- [ ] **High.** Never learn in a password field, a private browser tab, or a field that asks not to; never a long number.
      A private mode in one touch. (HeliBoard, SwiftKey, FlorisBoard; all; S)
- [ ] **Medium.** A long press on a suggestion forgets it or blocks it for good. (Gboard, SwiftKey, HeliBoard; Android,
      iOS; S)
- [ ] **Medium.** Learned words fade when they are no longer used. (AOSP; all; S)
- [ ] **Medium.** Save and restore the settings, the learned words and the hotstrings in one file, and carry them to the
      computer. (HeliBoard, FUTO; all; M)

### 6. Gestures and editing

- [ ] **High.** Slide on the space bar to move the cursor, and from Backspace to select words to delete; sensitivity
      setting. (Gboard, SwiftKey, HeliBoard; Android, iOS; S)
- [ ] **Medium.** Swipe a key to a corner for more characters, taken from the AltGr and Shift layers of the layout.
      (Unexpected Keyboard; Android, iOS; M)
- [ ] **Medium.** Swipe typing on any layout, measured with the public traces of FUTO (MIT license). (CleverKeys, FUTO;
      Android, then iOS; L)
- [ ] **Medium.** An optional row with Ctrl, Alt, Esc, Tab and the arrows. (Hacker's Keyboard; Android; S)
- [ ] **Medium.** An action of ours on each swipe direction. (AnySoftKeyboard, CleverKeys; Android; M)
- [ ] **Low.** Shift changes the case of the word at the cursor. (SwiftKey, LeanType; all; S)
- [ ] **Low.** Clipboard history with pinned items, erased after a delay, that skips passwords and one-time codes. (Gboard,
      HeliBoard, LeanType; Android; M)
- [ ] **Low.** The result of a sum when « = » is typed. (LeanType; all; S)

### 7. Comfort and accessibility

- [ ] **High.** Every key read by TalkBack and VoiceOver, with its layer and dead keys. (HeliBoard, AOSP; Android, iOS; M)
- [ ] **High.** Height, margins, gaps and text size, set apart for portrait and landscape. (HeliBoard, Unexpected Keyboard;
      Android, iOS; S)
- [ ] **Medium.** One-handed, split and floating modes. (Samsung, SwiftKey, HeliBoard; Android; M)
- [ ] **Medium.** Vibration, sound, long press and repeat delays, each with a strength. (all of them; Android; S)
- [ ] **Medium.** A layout and a set of aids remembered per app. (AnySoftKeyboard, LeanType; Android; M)
- [ ] **Low.** A mode that turns off effects and prediction when the battery is low. (AnySoftKeyboard; Android; S)

### 8. Physical keyboard on the phone

- [ ] **High.** Suggestions and correction with a Bluetooth keyboard too, chosen without leaving the keys. (LeanType;
      Android; M)
- [ ] **Medium.** The on-screen keyboard hides when a physical one is used, and its bar can stay. (HeliBoard, FUTO;
      Android; S)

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
    - [ ] Check the first complete run (2026-12-24, `ci-complete.yml`): its screen readers, rename drill, layout
          installer and macOS updates in one run, how long it takes, and that `rerun-unstarted.yml` follows it.
    - [x] Pre-push verdict reuse (2026-12-18): a passing verdict is reused for the same patches rebased onto commits
          that leave their files alone, and a remote that moved during the run gets the rebased commits
          (`tools/test/push-verdict.cjs`).
    - [ ] Check the first real reuse: a push refused by a moved dev, then re-pushed, runs no gate.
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

## Maintainer's own tasks

- [ ] Create the PyPI projects of the packages and link them to GitHub trusted publishing (2026-12-17; restructure plan
      section 9.5). The npm organization `ergopti` exists since 2026-12-23.
- [ ] With 2.0.0: publish the first wave together, `keyviz`, `tap-hold`, `hotstrings-web`, `layouts` and `analyzer`
      (decided on 2026-12-23, in place of `keyviz` alone), with the steps of
      [Publish a package](docs/howto/publish-a-package.md#the-first-version-of-a-package). They are prepared; their
      `private` flags go in one last commit, just before the maintainer publishes each first version.

## Coordination: the cloud agent and the Windows agent (set up on 2026-12-01)

Two agents work on `dev` at once: the cloud agent (Linux container: Node, Lua 5.4, LuaJIT, no AutoHotkey, Swift or
PowerShell) and the Windows agent (a real Windows machine). The 2026-12-01 log and the Windows agent's review list
were closed on 2026-12-09 (history in Git: `git log -p -- TODO.md`).

**Rules for both agents**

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
