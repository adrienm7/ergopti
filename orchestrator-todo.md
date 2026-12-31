# Orchestrator TODO (maintainer's requests, kept up to date; done items are removed)

Updated: 31 December 2026, 18:45 Paris, by the orchestrator session. Read `RESUME-ORCHESTRATOR.md` first. The history of
what is done stays in the commits of this file.

Rule of the maintainer (31 December, 18:33): everything they ask for is written here at once and in `TODO.md` of `dev` at the
next push, committed and pushed; an item is removed as soon as it is done.

## Start here (written on 1 January, 00:30; the weekly quota is nearly spent, reset on Tuesday 5 January, 15:00)

Every session was told to push all its work with a file RESUME of ten lines on its branch, then to stop. Nothing else is needed to go on.

- **`dev`** is b4c43c9baea; its run 53051287821 can publish v2.0.0-dev.1. One red so far that blocks: « Generators and parity » (job 164276396659, a slow
  machine). The maintainer ALLOWED one new try of that job ALONE (POST actions/jobs/164276396659/rerun, never all the failed ones), once the run has ended, if it is the last red that blocks. The reds « iOS », « Lua coverage »,
  « Windows lines », « Stress » do not block. After a green Release: take the signed APK, check its certificate and the seven `*-android-words-*.gz`, send it
  to the maintainer as `ergoptia.apk` with the list to try.
- **Order to land** (one push of `dev` at a time): Android in beta + TODO.md (local `dev_landing`, with the next push) → `round_mutation` → A, the computers, then
  B, the phones (both on `batch-5`; Mac and emulators once on the sum) → C: `coverage-phones` (joins B first), `common_search`, `feature_guides`,
  `android-typing-rest` (joins B first), `phone-language-files` (languages), `unstable-tests-causes` then `windows_coverage_join` → `computer_widgets`,
  `words-languages-rest` (needs the Lua host executable), `feature-packages` (after a complete CI), `untracked_mounts`, the names → the other phone branches
  (settings, screen time, accessibility, widgets, logs, layout lab, personal layouts, edit block, handwriting, notifications) → `mutation/swift-fin` once a
  Mac says yes → `mutation/integration-25` → 2.0 (not before the mutation is at 100 %).
- **Not started, asked by the maintainer**: quick answers on phones; personal layouts on the computers under the same name; one offer for one screenshot; short
  titled paragraphs, justified on a wide screen, no technical trace; one column for every list of names (the last three: `phone_settings`).

- **To go on in a new session**: read this section, then each branch's RESUME file. Every session was asked on 1 January, 00:40, to push its work through the hook
  and to put a `git bundle` of all its commits in its own conversation (a card to download), in case the quota ends before its push. Archived with all their work on
  GitHub: `shared-cases-rest` 48c8d26d30, `phone_feedback` a859060f7d, `local_ci` 4cdfaff12d (one red left: test_links_and_files_of_the_old_installer).
- **`phone_accessibility` is on the branch `leftovers-rest`** (ce14c3d1f6); the fonts from the web (`phone-fonts-web`) are only in the bundle of its session.
- **`phone-language-files`, languages** (local ee451bdac5, push refused at 00:49, being repaired; landing C; 125810372a is the commit of B): 242 texts in 21 languages; left: the pass that makes the phones show them, Android first.
- **`phone_widgets_ios` 1a163e3349** (session archived; never compiled on a Mac since five repairs; joins `phone_widgets_android` 88549dc076 next).
- **Long runs started alone, results to read on GitHub**: the main session's loop starts these one after the other (two at most, none while `dev` runs), as soon as a branch
  has a newer head than the one written. `ios` and `android` are ios-keyboard.yml and android-emulator.yml; `ci-*` is ci.yml. If the main session has stopped, start them by hand.

```
batch-5 ios,android eccbeba9ee
common_search ci-changed -
feature_guides ci-changed -
feature-packages ci-complete 2542ad2b89
unstable-tests-causes ci-windows c15fa2e3fe
computers-joined ci-changed 337fde8edb
words-languages-rest ci-changed 80a84793ef
mutation/swift-fin ci-macos 6b7221081b
computer_widgets ci-changed -
phone_widgets_android android d4b029533f
phone_widgets_ios ios 143ab2aa94
phone_settings android,ios -
phone_keyboards ios,android 9d497990a5
phone_layout_lab android,ios -
personal_layouts android,ios -
phone_edit_block android,ios -
leftovers-rest android,ios -
phone_logs android,ios a75cd541ff
phone_metrics android,ios -
phone_screen_time android,ios 39f94f6b53
phone_notifications android,ios 55179b9df5
phone_handwriting android,ios -
android-actions-rest android 3d846360b1
ios-boards-rest ios,android -
coverage-phones ios d271843784
android-typing-rest android,ios -
search_phones android,ios -
```

### What each session left (branches without a RESUME file)

- **Linux bundle guard** (the red « Generators and parity »): commit 9688734b48 of `unstable-tests-causes` (local on b4c43c9bae, comes with its push); then
  `record:check-scans`. Same shape elsewhere: wall limits under 120 s judged as failures in tools/build and tools/test; its session has the list.
- **`words-languages-rest`, Windows**: the Lua host with « .bin » is built by run 53055728973 (branch `build/windows-lua-hosts`, 93ded89f07); its artifact
  `windows-lua-export-…` holds the exe and its identity. Expected sha256 of the changed `lua_host.c`: e7d04e0b85a25ae716684d5f44571204cb9c8a5e88d088903d136c31d98f4e9c.
- **`coverage-phones`**: read the Mac run 53031421576 (iphone green); repair the hosted screen tests, never run on a Mac, then measure (1,721 of 5,154 lines unrun):
  menus of RowView, move and delete in lists, pickers, context menus, held press of EmojiPage. After landing B: join it, carry its behaviours into Store.files,
  ClipFiles, EmojiShelf, with `offeredUntil`/`close` and the step offer-capture; then KeyboardView, sounds, vibration, speech; reasons in
  coverage-reasons.json for what only a phone reaches. In check-scans.json join both sides, never take one whole.

## Goal set by the maintainer

Finish V2: CI fully green, the restructuring done, every feature branch on `dev`, mutation 100 % and coverage 100 % (with the
mutation orchestrator on the other account), every item of `TODO.md` done, so that only the list of V3 stays.

## Order on `dev`

**Changed at 23:00 (the maintainer wants the mutation work on `dev` before the quota ends):** present push (4f23e7feb8) → `round_mutation` (23, 24, `todo_today` 80f8a280a9)
→ LANDING A (joiner: `local_ci`, `computers-joined`, `phone_widgets_android`, `chrome_password_focus`) → LANDING B, the phones, on `batch-5` too (`android-actions-rest` 3d846360b1,
`phone_keyboards` 9d497990a5, `phone_feedback` 1f1da4bfcb, `phone_modes` b0e7d3f5f6, `phone-language-files` 125810372a, `coverage-phones` d271843784; emulators and Mac once
on the sum) → LANDING C (`common_search`, `feature_guides`) → the rest as below. `integration-25` (about twenty branches, `RESUME-MUTATION.md`): this side starts it if the mutation quota is over.

- [ ] `feature-packages` with `no-repo-paths` 46004d112a (and shared-cases part 5), after one complete CI.
- [ ] `untracked_mounts` and the eight shape groups; then the application's names (`product-names` cbd212c380, session to
      reopen); then `american-english` (to reopen).
- [ ] `mutation/integration-23` aa45bee06d by round_mutation; `mutation/swift-fin` with part 3 once a Mac says yes.
- [ ] The phone branches on the joint tip, phone-language-files, computers' features, then the 2.0.

## Asked this evening, 31 December

- [ ] **« Réponses rapides »** (same session, after the sums): units, currencies (rates of the European Central Bank shipped
      with each version, their day shown, daily refresh off at first and on computers only), the time in another city, dates,
      small ones (percentages, bill shared, VAT, bases, Roman numerals), and what Raycast, Spotlight, Gboard and Google offer.
      NOT FRAGILE: any order of the words, synonyms, capitals and accents free, one mistake accepted when only one reading is
      left; nothing in ordinary text. A page in the settings, a switch, an example, a feature and a guide for each.
- [ ] **A lying Android phone**: the reopened keyboard is sometimes 63 px short, last row under the gesture bar
      (phone_feedback repairs it; every phone branch takes the commit).
- [ ] **Widgets are not metrics**: their own place in the menus and settings (computer_widgets, phone widgets).

- [ ] **`feature_guides`** is on GitHub (137 features, 137 guides, comparison of ten phone keyboards). It lands AFTER the phone branches of the coming
      landings, else its gate refuses each of them; its session then writes the features and guides of all they bring. Its CI (WebKit, axe) to start
      once `dev`'s run has its machines.

- **Small vision models for handwriting: answered** (31 December, 19:26): PP-OCRv6 small 40 % of cursive words, TrOCR 48 %, SmolVLM 60 %
  in 2.3 s with 513 MB, inventing words. None fits a keyboard; our own reader (0.35 MB) goes on. Apple's own reader: to try on a real iPhone.
- [ ] **Incognito windows of Chrome** (`computer_widgets`, before the 2.0): the title carries no mark (seen in a real Chromium, 24 languages), the name for
      screen readers does. Texts corrected at once. Windows statistics, and the clipboard history of Linux: read that name, proven on GitHub's Windows
      machines (Chrome, Edge). Mac: to try.
- [ ] **Chrome on Linux: DONE, being pushed** (`chrome_password_focus` 0b7ca09ffc first, then `computer_widgets`): fields, large pages, address bar and
      passwords known without any option. The password fault cannot be shown on `dev` with Chromium 159.
- [ ] **Start on its SHA**: the live checks `private-windows-chrome` and `private-windows-edge` (complete run, Windows lane).
- [ ] **One shared list of private window titles** (Windows lacks six languages): `computer_widgets`, in the same push as its sentence.
- [ ] **Phone ports of the quick answers** (Java, Swift): a session of their own once the shared cases of `computers-joined` exist.

## Requests and work under way

- [ ] **One screenshot, two offers** (maintainer, 31 December, 23:22, Samsung tablet): « Insérer la capture » and « Insérer l'image » are the same picture; one offer only
      (`android-actions-rest`). **Technical trace on the page « Vie privée et version »** (« Autour des touches… »): out of the page, closed row of keys and values
      with « Copier » (`phone_settings`, `phone_logs`).
- [ ] **Long texts of the settings** (maintainer, 31 December, 23:21; both phones; `phone_settings`): « Vie privée et version » cut in short titled paragraphs; no block of more
      than four lines anywhere; justified with hyphenation on a wide screen, left on a phone held upright, with a setting to turn it off (WCAG AAA 1.4.8).
- [ ] **Personal layouts on the computers**: same name « Ergopti (personnalisée) » as on phones, « vient d'Ergopti », reset of one key, rename and delete with Undo in the
      menus (a session later; the editor already works on a copy, « My Ergopti »).
- [ ] **Theme « Image du fond d'écran »** (maintainer, 31 December, 23:25; phones and tablets; session of the themes): the wallpaper's picture behind the keys, continuous with
      the screen; read by itself where Android allows it without the access to all files, else chosen once with the photo picker; iOS: photo picker.
- [ ] **RULE of the maintainer, 31 December, 23:19: a list of names is ONE column**, never several, on phones and tablets: name in full, language under it, drawing at a
      fixed place (window « Dispositions »: session of `phone_keyboards`; all other lists of the settings: `phone_settings`). Grids only for themes, emojis, sounds.
- [ ] **Dev run 53051287821, one red that holds the release** (00:12): « Generators and parity », the Linux bundle cut after 60 s on a stalled GitHub machine (2.5 s
      here): no fault of the product. Repair asked of `unstable-tests-causes` (one commit, for the next push of `dev`). One new try of that job alone, once
      the run ends, is ALLOWED by the maintainer (00:22): only if it is the last red that blocks.
- [ ] **iOS: a real crash of the keyboard at opening** (1 of 41, in every iOS branch since 27 December): needsInputModeSwitchKey asked before the window exists; repaired
      by e543790ab3 of `phone_keyboards` (local, pushed next) → landing B.
- [ ] **Windows Lua host for the next-word models**: pushed on `build/windows-lua-hosts` as a patch (tools/build/lua_host.patch, never merged) → give the run to the
      session of `words-languages-rest`, which commits the executable.
- [ ] **`android-typing-rest` c325431fbb** pushed (hotstrings page, add from the keyboard, import and export with computers): landing C; send B's SHA to its session for
      its join, then emulators and one Mac; send it the SHA of `phone_layout_lab` (page frame) for the editor inside the applications.
- [ ] **Android goes from alpha to beta** (maintainer, 1 January, 00:20): manifest/platforms.json and what is generated from it, with the next push of `dev`.
- [ ] **« Windows lines run by a test »** (does not block the release): `unstable-tests-causes` c15fa2e3fe pushed; its next push brings the tests of the clipboard
      history, words and GIFs and two product repairs (forgotten copies that came back; a leaked picture) → computers' landing. Then `windows_coverage_join`
      (dev + `mutation/coverage_windows_end`) → landing C.
- [ ] **Launcher tests on a real Mac** (`mutation/swift-fin`, run 53025582974): about fourteen red, 15 minutes exceeded; its session repairs, then one Mac lane.
- [ ] **A customised layout is a layout of its own** (maintainer, 31 December, 23:20; both phones; session of `phone_keyboards`): the first changed key creates
      « Ergopti (personnalisée) » in the list, selected and named everywhere, the original intact; rename, duplicate, edit, share, delete with Undo, reset;
      changes made before become one; computers: check that the layout editor does not lie in the same way.
- [ ] **Seen by the maintainer on a tablet, 31 December, 23:15 to 23:17** (test APK of `phone_widgets_android`), for the landing of the phones, Android and iOS:
      1. the drawing of the keyboard and the real keyboard show together, one above the other, and fill the screen: never both, never cut (session of `android-actions-rest`);
      2. « Changer une touche » speaks of a drawing that is not on the page: the row opens it itself (same session);
      3. the theme « Fond d'écran » is not understood: « Couleurs du fond d'écran », one line of help, a tile with the real colors (session of the themes);
      4. the 160 themes (Christmas, space…) must be in the first complete APK: `ios-boards-rest` joins landing B.
- [ ] **Next word, a real fault found at 23:05**: the trained model was refused on every real language (hash of the lowercase words instead of the written ones), so
      macOS and Linux ranked by counts alone. Repair ready on `words-languages-rest`, after 80a84793ef. For Windows: when its C line is pushed, start the workflow
      « Windows Lua hosts » (dispatch, else a push of that SHA to `build/windows-lua-hosts`) and give the run to the session.
- [ ] **Prerelease v2.0.0-dev.1:** published by the first fully green run of dev, meant to be the one of `batch-4` (dev run 52559641468 had two real reds, both tests, repaired in it). Then send the APK (SendUserFile, `ergoptia.apk`, display attach).
- [ ] **Free Apple account through the Ergodis association (bépo)** (maintainer, 29 Dec 22:15: note it): ask its board; needs its official status, a D-U-N-S number, a site and an e-mail address on its domain, a person entitled to bind it; nothing paid in the application; the App Store would name the association. Argument: Ergopti offers bépo, and few iOS keyboards do.
- [ ] **A first iOS tester, soon** (maintainer, 29 Dec 22:15): branch `ios-sideload`, an .ipa signed by a free Apple account (SideStore, AltStore, Sideloadly) and a guide in French; I start its workflow, then send the file.
- [ ] **Add by hand to the notes of the 2.0** (release bodies come from commit messages): "Statistiques de frappe sur le téléphone : le clavier compte les touches, les erreurs et la vitesse de chaque jour, sur l'appareil seulement et jamais le texte. Ce comptage est activé à l'origine ; il se coupe, et les nombres s'effacent, dans « Statistiques de frappe » des réglages." / "Typing statistics on the phone: the keyboard counts the keys, the mistakes and the speed of each day, on the device only and never the text. This is on from the start; turn it off, or erase the numbers, in "Typing statistics" in the settings."
- [ ] **Runtime .12, before the 2.0**, once `issue-122` is on dev (route read by its session, nothing started): (1) `remap-runtime-build.yml` with `runtime_artifact=false` (2 min) and the Launcher XCTest of dev's CI green; (2) the same workflow with `runtime_artifact=true` on dev (about 1 h 10; a dev push touching `tools/build/remap_runtime*`, `owned_runtime*`, `tools/diagnostics/hs274*` or that workflow cancels it: hold pushes); (3) `publish-remap-runtime.yml` with that `run_id`; (4) the pin commit by session issue-122 (`remap_runtime_publish.py apply runtime-pin.json`, model `de198b56f6`), on dev; (5) the six-step trial on a real Mac with a dev build (`TODO-tests-macos.md`, `remap_runtime_12_restart_and_repair`), before the 2.0: the application only installs the pinned runtime, so no trial can come earlier; a defect found there takes a .13.
- [ ] **GitHub issues (maintainer, 29 Dec 18:56: repair them all):** #122 (macOS start-up, menu pill): session → `issue-122`. Pull request #121 (vite 8.4.5): session `site-v2-rest`; semver is on dev already.
- [ ] Archive each session once its work is on dev; at the end only main, dev, gh-pages, sparkle-appcasts, coordination branches remain (delete only branches checked as landed; never touch the `mutation` ones without the mutation orchestrator).
- [ ] **Size of Ergoptia.exe, the maintainer's choice**: 27,584,000 bytes with the computers' features (dev 26,202,624; budget 26,676,000). Real cost: emoji names in 21 languages 540 KB, emoji list 204, interface texts 301, word engine 228 + 150, AutoHotkey code 386, SQLite 138; other files shrank. Waste being removed: about 130 KB; one Lua program for two -200 KB (windows-words). Later, on a real Windows: another packing (CAB or xz), up to 4 MB less.
- [ ] **Module roots (no-repo-paths, 30 Dec 12:30), decided:** before 2.0 (a) tests load modules from the packages, (b) shared data read through one function; after 2.0: shipping packages in the bundles and deleting the mounted copies (the installed 1.x Linux updater refuses an archive without `linux/updater/engine/version.lua`), so `hotstrings`, `ai`, `updater`, `i18n`, `lab.ui` stay fixed until then. New tests hold the paths the installed updaters demand on the three systems.
- [ ] **2.0 release notes (FR and EN):** a fault of 1.2.0 on Windows is repaired: the typing history could be lost when the
  dashboard read it while the application encrypted it (`FSMove`; repair 6714cc41c5 and its follow-up on
  `unstable-tests-causes`). The purge that had the same fault is new in 2.0 and was never released.
- [ ] **Tracked copies (2,140 files)**: branch `untracked_mounts` after no-repo-paths: packers, Nix and CI make the mounts; `git ls-files` readers checked; one commit untracks them; then the Lua loader in the app. Archives byte for byte identical.
- [ ] **No hyphen in names**: ONE rename (about 6,660 paths) by the tool of product-names, after no-repo-paths, the untracked copies and the application names; exceptions listed first.
- [ ] **Reusable check runner**: branch `optitest`, session turborepo-trial; design accepted; name `optitest` given by the maintainer, 30 December 18:52 (free on npm); nothing published on npm without their yes.
- [ ] **The check runner also serves the maintainer's other projects** (asked 30 December about 18:31): a first other repository of theirs (private: name and details stay out of this public repository) gets it on a branch of its own; its merge waits for their yes.
- [ ] **Study: what leaves the Ergopti repository** (asked by the maintainer, 30 December about 18:33): Ergopti holds what concerns keyboard ergonomics; a module that is general goes to a repository of its own. First case: the check runner. Then read every folder of `packages/` and `tools/`: general or keyboard, who else would use it, what it costs (versions, two CI, two pushes for one change), advice for each. To be written in `TODO.md` too.
  Said by the maintainer about 18:34: typing statistics, hotstrings and the like are keyboard matters and STAY here, even though another project of theirs already uses them; only general modules leave.
- [ ] One night after the big landings: `record:check-scans -- --all` (at least 18 entries no longer match what their check reads).
- [ ] **No computer corrects words until a release publishes the word files**: windows-words checks that the release pipeline does it and that an update from 1.x leaves no gap.
- [ ] First prerelease: look for the seven `*-android-words-*.gz` files in it.
- [ ] **Asked by the maintainer at 23:07 on 30 December**: zero repository paths written in code (`no-repo-paths` finishes the 249 left, then a hard gate at 0); no product folder named `shared` (iOS `src/shared` and three Windows folders of `keyboard`, `shortcuts`, `tap-hold`: given to `product-names`).
- [ ] **Underscores**: tool ready on `product-names` adde437b1e (`bash tools/maintainer/underscores/underscores.sh [paths|checks|scripts]`, about 10 min, 5,290 paths, guard `test:hyphens`). Real pass after feature-packages, no-repo-paths, untracked_mounts and the application's names, when few branches are open; then `npm install`, `record:check_scans`, verify-change, complete CI, and the names in the coordination files.
- [ ] **Launcher mutation, 31 Dec 11:20**: part 1 `swift-fin` 24e720071a, part 2 `swift-rights` fab80687e4 (97.62 %), part 3 `swift-network` 849a68d3de (95.63 %, holds both but fab80687e4). Mac CI of the three: 52946359518. Left: `ManagedHTTPWorker` 272-277 needs a source change under the reviewed reference (the maintainer renews it, QUESTION to ask once with the four network files); a Mac run of `ManagedNetworkAppleAnswersTests`.
- [ ] **iOS screens**: 3,433 of 5,154 lines run (66.6 %); `coverage-phones`' session goes on in `ios_screen_coverage`.
- [ ] **New features asked on 31 December, 11:35 to 11:40, both phones**: keyboard modes in one place and resizing by handles (`phone_modes`, session_01Xt8dDwjxr9DxFccbGVdfmT); home-screen widgets, as many and as pretty as possible (`phone_widgets_android`, session_01Xt8dDtnkhGRySCtaixgUq5, owns the shared model; `phone_widgets_ios`, session_01Xt8dDy8A8AVnqPAfdJUpbY); several keyboards, each with its languages (`phone_keyboards`, session_01Xt8dDvgjMzsLEe5Kxdh3rD); sounds and vibrations fully configurable by event (`phone_feedback`). Base: android-actions-rest + ios-boards-rest; send them the phones' joint SHA. Japanese: after the 2.0, written once in the common Rust engine.
- [ ] **Asked on 31 December, 11:50**: notifications and live typing speed on phones (`phone_notifications`); desktop widgets on the three computers (`computer_widgets`); the gaps between the five systems, both ways, then built in lots (`common_features`); the phone applications in the 21 languages IN the 2.0 (`phone_translations`, session of phone-language-files). After the 2.0: Japanese in the Rust core (to write in TODO_v3.md once it is on dev), the menu of a user's extension on Windows.
- [ ] **Asked on 31 December, 11:55 to 12:00**: at least one hundred themes sorted by category (session of ios-boards-rest); digits on the first row, an option (`phone_modes`); every feature and setting of the competitors (`common_features`); settings of the phones that anyone finds (`phone_settings`, starts when optitest's session is archived). Full briefs: `phone-feature-briefs.md`. The list is also in TODO.md on `dev` (commit with `[skip ci]`), so the next landing must hold that commit.
- [ ] **optitest, next steps** (session archived, all on `turborepo-trial` 13c319c7b1; its last report is what a new session needs): measure the second push (never measured; why Linux kept no green for one line of `idle_wait.lua`), step 3 before step 2 (the JavaScript checks weigh most: list by glob instead of reading everything), Ergopti's own `optitest.config.cjs`, comparison on about 200 commits of `dev`, the keep of the last record when a run is red.
- [ ] **Phones, asked 12:10 to 12:15** (`phone_settings`): settings anyone finds, kept in a config.toml written as on the computers (only what was changed), reset by setting, page and all; Backspace held goes to whole words sooner. Drawings of the widgets: https://claude.ai/artifact/Ck7BNgitKv5hXiCTkGSce7
- [ ] **Asked 12:20 to 12:25: one search that understands synonyms and paraphrases**, as a reusable package (`common_search`): layers words, synonyms, vectors prepared at build time; judged on questions written before tuning, a third kept aside; JavaScript for the site and the computers' pages, Java and Swift for the phones, shared cases. `phone_settings` gives the page, the synonyms and the questions.
- [ ] **OPEN AGAIN `coverage-windows`** (session_01Xt8dDxvTAZr83PsHtoz3dq, archived at 12:30 only to free a container; everything on GitHub at ffa796f6e1) once today's candidate is on `dev`: measure, correct the floor, send its tip.
- [ ] **Features in common, the queue** (docs/plans/common_features.md, branch `common_features`, 16f0d36403): under way: lots 1, 3, 7, 8 by its session, 2 by coverage-phones, 4 (`layout_switch`) by computers. WAITING FOR A CONTAINER: 5 typography while typing P4 + C3 (6 to 8 h); 10 file of problems and news on phones (6 h); 13 workflows on iOS, in the 2.0 (6 h); 14 pictures C8 and own pictures on iOS (6 h); then 6, 9 (key sounds on computers, after phone_feedback), 11, 12, 15. After 2.0: P20 AI on phones, C17, C5. DECIDED by the maintainer (31 December, about 11:50): search of GIFs on iOS TOO, in the 2.0, with lot 14: same as Android (Web.java, Gifs.java; shared cases of requests and answers), off by default, the user's own key for Klipy or GIPHY (kept in the keychain, never in config.toml nor in a backup), only when the page of GIFs is open, full access explained. His sentence for the privacy page: the keyboard never uses the Internet, except if you search GIFs; it does not work by default and a key must be added. Exact truth to keep: Imgflip needs no key; each site gets the words searched, the IP address, the language (and the country for Klipy). To change with the code, not before: legal/{fr,en}/privacy.md (« Il n'utilise pas Internet »), user-features.json (FR and EN), the iOS row of the parity table. If iOS ever downloads words, that sentence changes too. The two lines wait in /tmp/asked3.py of the main container for TODO.md on dev. leftovers-rest = ab0c7089ab for the computers' join.
- [ ] **Themes, first sheet** (`phone_themes`): 159 themes, 17 categories, about 0.22 MB, prototype https://claude.ai/artifact/XJZ2cnd5iauzy1KxnJboPt shown to the maintainer at 11:52 with three questions (drawn style for all: yes; theme by season or feast: off unless chosen; religious feasts beside the others: yes). Palettes' licences to check at the source before anything lands.
- [ ] **DECIDED about 11:55: the COMPLETE phone applications are the default** (reverses « as small as possible »; 100 MB would be accepted, about 12 MiB on Android and 22 MB on iOS before today's additions): all languages, layouts and emoji names inside, no download, no weekly check; the light one by a parameter. Given to phone-language-files' session, after its join, before the translations. The text of the iOS privacy page about GIFs is APPROVED (as sent to that session); it lands only with the search of GIFs on iOS. All eight styles of emojis are inside (confirmed by the maintainer, about 99 MB on Android before any lightening). The privacy wording of the complete and light applications still has to be read by the maintainer. `lot 10` (news, check of a new version) must not add an automatic network use.
- [ ] **Competitors, the queue** (docs/plans/competitor_features.md, branch `common_features`, 74e92c5bf5): WAITING FOR A CONTAINER, on the phones' joint SHA, in parallel: A Space, slides, accents (M1, M6, M16, M15; 6 h), B emojis (M24; 4 h), D signs and spaces (M2, P4, C3; 6 h, replaces lot 5), E words of the user (M7, M8, M9, M11; 6 h), F sizes (M4, M19; 6 h, after phone_modes); then G drawn words, I page to select, N look. Computers K1, K2, K10 after C2 to C11. DECIDED: search of files and applications (a launcher, as Raycast) goes to V3, not 2.0: TODO_v3.md must get it when integration-19 lands.
- [ ] **Search engines** (12:00): the development site is already closed to them (648 pages crawled, all noindex); the stable site has no canonical address until 2.0. Repaired for 2.0: a former address names its new page as canonical instead of noindex (commit of the main orchestrator on today's candidate). AT 2.0, with the maintainer in Search Console: send sitemap.xml, « Valider la correction », watch the former addresses.
- [ ] **Before any APK goes to the maintainer**: his is very probably 0.50.0, code 82, 5e55cce8f4 (his words: « je crois »), without erasing by words. The next APK needs a higher code and name in android/data/release.json, and the SAME signing key, or Android refuses to install over it (then he must export his settings first): compare the certificate of the new APK with his before sending. Sounds: he likes the 25 and wants many more (aim 60, given to phone_feedback).
- [ ] **`phone_notifications` lands only with its texts**: the privacy page and the FAQ « Quelles permissions demande-t-il ? » in the same landing, once the maintainer approved them. The check was green without them.
- [ ] **OwnedAutomationQueryWorker.swift**: the maintainer agreed on 31 December to regroup the doubled session check; swift part 1 does it on `mutation/swift-fin`.
- [ ] **Screen time on phones** (asked on 31 December, 14:45 Paris): Ergoptia as an application like RescueTime on Android and iOS: time by application, switches, categories, goals, as on the computers, the most complete parity. Branch `phone_screen_time`, common_features session: study first, then the code. TODO.md of `dev` to say it at the next push.
- [ ] **Layouts on the phones** (asked on 31 December, 14:50 Paris): one button « Importer une disposition » with every format the Lab reads, and the Lab's editor inside the application, on Android and iOS, nothing coded twice. Branch `phone_layout_lab`, phone_keyboards session. TODO.md of `dev` to say it at the next push.
- [ ] **Battery on Android** (same day): the screen time and the reminders must survive the makers' layers; page « Fonctionnement en arrière-plan » (phone_screen_time).
- [ ] **Block of text shortcuts on phones** (asked on 31 December, about 15:00 Paris): one button opens arrows, moves and selection by word, copy, cut, paste, select all, like a numpad. Branch `phone_edit_block`, phone_modes session. TODO.md of `dev` to say it.
- [ ] **Personal hotstrings on phones** (asked on 31 December, about 15:00 Paris): the computers' own editor page inside the applications, « Ajouter une hotstring » in the keyboard's bar, and a « + hotstring » chip among the suggestions. Branch `phone_hotstring_editor`, android-typing-rest session, on the web view frame of `phone_layout_lab`. TODO.md of `dev` to say it.
- [ ] **Layers under the thumb on phones** (asked on 31 December, about 15:00 Paris): held space bar + another finger = the key's value on the navigation layer, the slide still moves the cursor; any key, any layer. Branch `phone_edit_block`, phone_modes session. TODO.md of `dev` to say it.
- [ ] **Accessibility and fonts of the keys** (asked on 31 December, about 15:00 Paris): AAA audited by machine on every phone screen and theme, colour-blind palettes, all fonts of the system plus Atkinson, OpenDyslexic, Luciole…, on the five systems. Branch `phone_accessibility`, leftovers-rest session. TODO.md of `dev` to say it.
- [ ] **Handwriting on phones** (asked on 31 December, about 15:00 Paris, picture of Samsung's keyboard): write with a pen or a finger, turned into text on the device, Android and iOS. Branch `phone_handwriting`, words-languages session, study first. TODO.md of `dev` to say it.
- [ ] **DONE on `android-actions-rest` 328264dbc1 (left: handwriting, text shortcuts, stylus; the greyed row on iOS): what the keyboard opens on** (31 December, about 15:10 Paris): « À l'ouverture, afficher »: letters (at first), dictation, handwriting, another panel, by application and with a pen; long press on a panel's button; and the bin of the clipboard page. android-actions-rest session, after the joint tip.
- [ ] **Detailed logs of the phones, then a keyboard that learns from them** (asked on 31 December, about 15:15 Paris): branch `phone_logs`, session of its own. The maintainer then switches « Logs détaillés » on and sends the file; it stays out of the public repository, and nothing taken from it enters the dictionary before they approve the list line by line. TODO.md of `dev` to say it. `product-names` (cbd212c380) is archived until its turn: session_01Xt8dDw2r5Ucz7tiTmGdNSn.
- [ ] **DONE on `android-actions-rest` cb1e23a9fe (20:44), to land after its runs: the capture offered in the bar must survive a closed keyboard; the bin of the clipboard page** (fault seen by the maintainer on 31 December, 15:20 Paris, 0.50.0): android-actions-rest session, after the joint tip.
- [ ] **Keyboard only under the pane of the text field** on a wide screen (same message): mode « Sous le champ de texte », phone_modes session, limits of Android studied first.
- [ ] **Navigation layer and text block of the phones, the maintainer's remarks of 31 December, 15:25 Paris**: Ergopti's whole layer, no key empty; wholly customisable in the computers' `layers.toml` with the computers' layer editor page; the block redrawn (one family of icons, clipboard column far left, pad centred), three directions to choose from BEFORE its look is coded.
- [ ] **Two manifests** (computers, phones), and one definition for what both have; the pages of `common/ui` are shown on the phones rather than written again.
- [ ] **Catalogue of navigation layers** (31 December, about 15:27 Paris), computers and phones: Ergopti's at first, Miryoku's and others, the user's; a layer is a file of its own, apart from the layout, with its own entry. phone_keyboards session, after the web view frame and the import. TODO.md of `dev` to say it.
- [ ] **Layer chosen by layout** (asked 31 December, about 15:30 Paris; phone_keyboards session): a layout file may carry its own navigation layer; the choice is kept by layout: the layout's own, none, Ergopti, Miryoku and the catalog, own layers, import.
- [ ] **Page of personal hotstrings redesigned** (asked 31 December, about 15:35 Paris; android-typing-rest session): icons rather than big buttons, search on one line, a calm list instead of the table, one scale of spaces (choices of one question close, equal space above and below « Variable » and « Action »), two directions to show the maintainer.
- [ ] **Abbreviation field** (same session): nothing expands while an abbreviation is typed, on the phones and the three computers; a ★ button to the right of the field.
- [ ] **Style of the text block** (phone_modes session): every style in the settings; the default is B until the maintainer chooses among A, B and the fourth drawing.
- [ ] **Themes for every interface** (`ui_themes`, asked 31 December, 17:03 Paris; computer_widgets session, schema with the phone themes session): one theme file for windows, widgets, keyboard and phone pages, a gallery, import, share, create, contrast repaired at import. For the 2.0; add it to TODO.md at the next push of dev.
- [ ] **Metrics of the phones and tablets as complete as on the computers** (`phone_metrics`, asked 31 December, 17:19 Paris; phone_logs session, after its push): same store format and same page as `packages/services/metrics`, heatmaps by key and by real point of touch, most frequent mistakes, most typed words, devices read together. For the 2.0; add it to TODO.md at the next push of dev.
- [ ] **Every feature listed and explained, automatically** (`feature_guides`, asked 31 December, 17:27 Paris; session of no-repo-paths): a gate that refuses a setting, action, widget or window no feature owns; one guide per feature and system beside `user-features.json`, menu names resolved at build; one page per feature on the site; the same guide inside the apps. For the 2.0. Once the shape of the guide is fixed, send it to every feature session; add it to TODO.md at the next push of dev.

## Older items: check that each is done, then remove it

- [ ] Delete the remote branch `publish_word_inputs` (its release exists; deleting is refused to this session, 403).
- [ ] **Create the ~740 Windows hotkeys from the script** (maintainer, 29 Dec 22:27: "Oui, on crée les raccourcis autrement"; replaces the earlier choice to measure first): session windows-repairs prepares a replayable rewrite now, applied right after the restructuring, landing with the tests below.
- [ ] **Tests of a key struck while the driver starts** (maintainer, 29 Dec 22:26: a must, so that the Rust engine is checked for the same fault): branch `windows-start-keys`, session windows-repairs. A black-box test whose driver command is a parameter, a fast test of the cause, the case written in the V3 contract, the same question on Linux and macOS. Red on today's driver: lands with the cure.
- [ ] **Two installers for each phone system** (maintainer, 29 Dec 22:50; the CI builds and publishes both; AI models never inside, even in the offline one, always a separate download): a build option gives a light APK/.ipa (languages downloaded) and an offline one (all data inside); same identifier and signature, one installs over the other. Session of `phone-language-files`; the first .ipa of `ios-sideload` is the offline one.
- [ ] **Grammar correction for every other language** from the same per-language rule data.
- [ ] **touch-keyboard npm package** is at its size budget (two catalog files kept out of it); make room before adding data.
- [ ] **Windows shared network client** refuses every request while the boot suspends the keys; the updater now waits, check the other boot-time network users.
- [ ] **Android run-tests:** remove `out/coverage-*.exec` at the start of a run (a record cut by a full disk breaks later reports). AHK gate leaves untracked `apps/ergoptia/src/windows/tests/.ergopti_native_retirement_child_*.ahk`.
- [ ] **To ask the maintainer in the morning (multiple choice):** (1) the advised emoji shortcut (Ctrl + period) opens the new picker once tried on real machines (advised), or the system's panel as today; (2) no « Emojis » row in the menu (advised), or one beside the search of the hotstrings. (3) the Pillow alert, which has no repaired version and whose flaw our code does not reach: leave it open as a reminder (advised), or close it as unused code.
- [ ] **To ask in the morning, computers:** import a list of learned words (advised: not now); « Leave my text alone » ends at a restart (advised, done so).
- [ ] **Words of the statistics in the completion:** waits for the `mutation/metrics-*` lots on dev, then port the last commits of `keyboard-metrics-words` (6822bf97ee) to words/user_words.lua, with a request to the Windows host. One session then.
- [ ] **Question for the maintainer:** renew his signed review records of `fixtures/number-row-current-test` (the rename changed the blob of NumberRowSourceProbeTests.swift, 7b09f332 to 157fee6c)? One Python test is left out of the runner until then.
- [ ] **Questions for the maintainer, names (advice first):** (1) the names gate counts « Ergoptia » but not « Ergopti »: count again in the renaming commits / count both names first / do not rename; (2) internal variables of tests and builds ERGOPTI_ to ERGOPTIA_: yes / no; (3) macOS launcher: later on a Mac / keep; (4) titles of releases: keep « Ergopti 1.2.3 » / « Ergoptia 1.2.3 »; (5) compiled Windows programs: new name at the next build / keep; (6) screenshots of the user: keep « ergopti_… » / « ergoptia_… ».
- [ ] **WebKit « internal error »** on the former addresses of the site, twice of two on computers-joined, never on dev: with unstable-tests.
- [ ] **QCM for the maintainer, next time present**: preview of the layout editor when a key is set for one system and the preview shows « Tous les OS »: A (advised) the common character with a small « différent sur Windows » mark; B the visitor's system; C a message asking to choose. Settled by me: a setting macOS cannot save is told by the shared message.
- [ ] **Backups on every system** (what the keyboard learned must come back on a new device): iOS by ios-settings-rest, Android by android-actions-rest (`phone_backups`), computers by leftovers-rest (`computer_backups`, one page first). One shared switch for the phones, on at first; private copies and downloadable things stay out. New privacy sentences (iOS, and the Android text already approved): the maintainer approves them by multiple choice.
- [ ] **Two notes of the site rewritten**: French text to be read by the maintainer before going online.
- [ ] **Next-word models**: six done, French until about 05:30; no engine reads them yet. `words-languages-rest` measures the 200 candidates, then shared cases and the Lua reader; then one session for Java, one for Swift.
- [ ] **Watch**: a reload asked while typing may be lost on Windows (seen once under Wine), given to `unstable-tests`; VoiceOver never worked on one Intel Mac.
- [ ] **Question for the morning**: the demonstration extension pack ships in the Windows application only (two comments say « all three »). Advice: ship it in none, keep it in the repository as an example.
- [ ] **To ask in the morning too:** internal names « Ergopti » left in the code: rename them once no branch is open (advised) or leave them.

## Questions for the maintainer, when ready (multiple choice)

- [ ] Korean on the phones (its letters join into blocks): in the 2.0 or after, with Japanese, already decided for after the 2.0? (advice: after the 2.0, first of the two.)
- [ ] Copied texts: no time limit on the phones (decided 31 December), 30 days on the computers today: the same everywhere? (advice: no limit on computers too).
- [ ] Label `module: app` of GitHub becomes `module: ergoptia` when `feature-packages` lands (advice: yes, only the name changes).
- [ ] The four network files of the launcher (review approval), with the source change of `ManagedHTTPWorker` 272-277.
- [ ] The rename of the launcher; the reading seals of `remap_runtime_build.py`, `core_sdk/*`, `number_row_native_causal.py`.
- [ ] `hotstrings-web` on npm at the 2.0. The reply on issue #122 (draft ready, nothing posted).

## To try on real machines

- [ ] **Several keyboards** (`phone_keyboards` 899c94ec68, both phones): hold Space, go up one row, lift; with the cursor off, slide on Space both ways; TalkBack or VoiceOver
      says the change; one keyboard by application; the first words after a change are of the new language; iPad and phone on its side.
- [ ] **« À l'ouverture du clavier »** (Android, 328264dbc1): « Les emojis », then the letters if the same field is touched again at once; « La dictée » listens and the
      first letter stops it; passwords, numbers and addresses always open on the letters; long press on a button of the bar « Toujours commencer ici »; one choice by application.
- [ ] **Chrome, Edge and one Electron program on Linux** (GNOME, KDE Wayland, with Orca): hotstrings and statistics work in a page and in the address bar.
- [ ] **Private windows** on a real Mac and a real Windows PC: type in one (Chrome, Edge, Brave, Opera, Vivaldi), the statistics must not grow.
- [ ] **Capture and bin, on a phone** (`cb1e23a9fe`): a screenshot stays offered after closing, waiting two minutes, changing application; typing makes it a
      small picture at the end of the bar, erasing brings it back whole; the cross sends it away until a newer one; « Proposer la dernière copie pendant »; the bin,
      « Annuler », long press « Tout effacer, épinglés compris ». iPhone: the same with a copied text; a screenshot must be copied first.
- [ ] **To try on real computers, emoji picker** (`computers-emoji` `8f4c8ced8d`, finished 23:12, session archived, to be joined in `batch-5`): opening speed; flag, family and skin tone typed in the window one came from; recent ones and tone kept; no empty box; Escape and a click outside close it.

- [ ] **Still to ask:** the four Swift network files, once swift-network ends. **To try:** Windows start on a real PC (Wine: 65 bad starts of 100 before, 0 of 520 after); a real foldable iPhone.
- [ ] **To ask the maintainer:** workflows and drawn words with an elision on iOS, before or after 2.0 (advice: after); the four Swift network files. **To tell him to try on a phone:** Android 16 on its side, 20 times to the Home screen; Ctrl+K then S, double tap, Ctrl+Alt released on a physical keyboard; draw « c'est », late Backspace; a workflow started by a gesture and stopped, refused in a password field.
- [ ] **To try on real computers:** `l`, pause, `a`, Backspace, `'` gives `l’`; the same with a click or an arrow before `'` gives `l'`.
- [ ] **Android, to try on a phone with the R8 app**: everything once round; wrong last word then Send in WhatsApp, Messages, Signal, and a touch elsewhere gives the typed word back; dictation with pauses; long press on an unknown offered word; first opening after install. Settled: R8 full mode, 600 ms give-back, contacts not learned, 10 s of silence ends a dictation.
- [ ] **To try**: Linux, CapsWord on then a layout capture that ends turns Caps Lock off; stop during a focus change. Mac: a failed MLX deletion shows its new title; change the MLX port several times.
- [ ] To try: a gesture « Paragraphe précédent » in Notes; « Effacer jusqu’au début de la ligne » then Annuler; VoiceOver on, type bjr.
- [ ] **To try on real machines, site and Windows**: Firefox on an Android tablet (finger, then keyboard), an iPad, an iOS phone; Windows start while typing (65 of 100 bad starts before, 0 of 720 after, Wine only), a key struck twice very fast inside a tap.
- [ ] To try on real phones: first start downloads the language and English; adding or changing a language during a download; network cut then back; a nearly full phone; offline app in airplane mode; prerelease over prerelease; weekly look for new words with the app closed (iOS).
- [ ] To try on real machines: lua_host.exe with an antivirus (replaces words_host and lua_export), correction and learning on Windows, export of the layout editor, export then import of a file of words, « never propose this word ».
- [ ] **seen-faults-rest finished** at 81395d8fda (round after batch-5; session archived). To try: Mac, config.toml read-only, tick a menu row then change a Tap-Hold: one message each time and the tick goes back; Windows, tap_hold.toml read-only: the message shows; Linux, unplug and replug the keyboard: typing works again. In docs/plans/mutation-lots/settings.md, « Product work left »: last two points done.
- [ ] **To try on real machines, added**: Linux, start the driver from a terminal and keep Enter held two seconds, no Enter may repeat after the release; Mac, hold Enter or Shift while Karabiner starts; iOS, open the keyboard ten times, the first just after a restart; Android, Google backup then restore, and a cable transfer to a new phone.
- [ ] **macOS pause across a reload**: 574d7c6ad7 (after the check 4ac182cb7e), round after `batch-5`. **To try on a real Mac**: pause, Reload, still paused; resume, it wakes.
- [ ] **iOS runs on b417d92fdc**: Intel 52867665446, Apple 52867668260. **To try on both phones**: Morse with a slow second press; a dash and a dot while the phone is busy; two fingers at once in braille; double Shift.
- [ ] **One phone tip**: `android-actions-rest` b0c5180c3d joins `ios-settings-rest`, `android-typing-rest`, 49f88a641c, then `coverage-phones` once it has the new `batch-5`. **To try on a real phone**: export the learned words, import them on a computer, and back; the same file twice says only « Mots déjà présents ».
- [ ] To try after the landing, on each system**: the app starts, each window of the tray menu opens, one notice shows, one update check.
- [ ] **`windows-words`** 2b2516cc3f finished, session archived; `computers-joined` takes it. **To try on each computer**: Windows correction, completion and learning; network off, correction on, the menu says the words could not be downloaded; network on, they come within 10 minutes.
- [ ] **To try on real phones, added at night**: quick slides on Backspace and on Space, the finger lifted without stopping; the first opening after a restart with a background picture; hide the keyboard and touch the field again twenty times (iOS). Hide-and-touch-again twenty times without a Bluetooth keyboard, then twenty times with one attached (iOS may fold the keyboard away then).
- [ ] **To try on real machines, backups of the computers**: save and restore between two systems; power cut during a restore; the question about code on each system; password backup on macOS 12; keychain after a restart; a year of statistics; daily copy to USB, network share, synced folder; screen reader; words of the statistics in the completion; Karabiner tap dances; fractional tap-hold delay on Windows.
- [ ] **To try on a real Windows, once `feature-packages` is on `dev`**: a field report from a source run with a custom `ConfigDirPath`; `run-windows-group7-trace.ps1` starts (it looked for its native sources in a former folder).


## Decisions of the maintainer
- 29 Dec, 22:58: **the 2.0 waits for the mutation at 100 %** (he refused my advice to release before). Work is no longer linear: prove several branches at once with their own CI runs, repair at once; and the CI must run only the tests the change concerns (session « CI: each branch tests only what it changes », `ci-branch-scope`). Pushes to `dev` stay one at a time.
- 29 Dec, 22:00, multiple choice: iOS dates, CapsWord, typography, personal data after 2.0 (Rust). Phone local AI and tap-hold after 2.0; phone statistics in 2.0, ON at first, 365 days, privacy text approved. Computers learn words at first. Runtime .12 published before 2.0. iOS long press writes the capital. Stickers: plain background only for now, a stronger way later (ours, else ML Kit as an option off at first). Windows key at start: measure on a real PC first. Unwired terminal prediction code: delete. Old computer correctors: retired as soon as words_host.exe ships, no wait for trials; while words download, nothing is corrected and the menu says so. GIF keys: each person's own. Google Play: after 2.0, without photo access, key held by Google. TestFlight: will not pay; free ways: the fee waiver of Apple through an association the maintainer belongs to (to ask its board), else SideStore (not tried with a keyboard).
- 29 Dec, 22:05, Android weight, his words in short: the limit does not matter and may go; the lighter the better. The APK should be the engine alone; language files, dictionaries, AI models are downloaded when needed and updated over time from the application.
- To confirm only if a session needs it, advised choice taken meanwhile (current behavior): fractional Tap-Hold delay rounded up, one-shot modifiers on the left hand of the navigation layer, straight apostrophe after a pause, two dead options of the macOS runtime tool removed, shared case tables read one by one, choices of the 25 November workflows kept, no gray completion, braille letter by letter, simple phone workflows, no physical shortcut at first.
- 28 Dec: Mac rerun on a GitHub download failure (when it is the last red): yes. Geometry floor 276 → 272. APK budget « whole file » 1,065,632. Android bar option B. Phone privacy text approved. « u → you, i → I », after the prerelease.
- 29 Dec: Windows update proofs: two blocking proofs (A from published versions after start-up; B from the current build during a slow start). Bounded retry of the Windows file swap before the prerelease. Prerelease waits for all repairs. Proof A may restart a published version at most 3 times, only for its own logged « Invalid memory read/write » crash. One rerun of the opensuse job (see above). Bar ends swapped (not Shift).
- **Settled at night by the orchestrator, to tell the maintainer**: the application's common code may call the system only in its own `core/` (9.13), every package keeps the full rule; dictation stops after 30 s of silence by default.
- **Decided on 31 December, 11:25**: the session of `no-repo-paths` may delete its three temporary folders (its worktrees stay); personal hotstrings from a computer to a phone, and the final mark on phones: IN the 2.0 (session of `android-typing-rest`, both phones). Demonstration extension pack: ships in no application, becomes the example of the documentation (leftovers-rest, second branch if needed). Our own copy of the two noun files on GitHub, outside the Git tree, refreshed by hand (words-languages-rest).
- **Texts approved by the maintainer on 31 December, 14:35 (Paris)**: notifications Android and iOS, FAQ on permissions, typing statistics, phrase typed five times (its option not decided), complete and light application, GIF, voices. Given word for word to `phone_notifications`, `phone_widgets_android`, phone-language-files; each lands with its code.
- **Decisions of 31 December, 14:40 (Paris)**: the APK budget follows the measured size, 10 % slack kept, two lines (complete, light) with phone-language-files; Orca: measure and choose the best announcement, then a stricter rule (unstable-tests); phrase typed five times: ON at first, new privacy wording to approve; themes: drawn keys, season theme by choice, one category for feasts.
- **Rule of the maintainer (31 December, 14:46 Paris), every system**: the keyboard already reads all that is typed, so usability, speed and shortcuts come before « protected by default ». A useful local feature is ON at first, without a warning, an extra step or a question; the privacy page alone says the facts. Unchanged: password fields, what the systems impose, nothing leaves the device without the user's choice, the texts already approved.
- **Cautious defaults of the phones, decided on 31 December, 15:10 Paris**: names of applications on at first; contacts proposed once by the setup; reassuring sentences and the advice on password managers leave the settings; copied texts kept without limit of time (ceiling of 1000). phone_settings session. The privacy page follows its 30 days, wording shown to the maintainer first.
- **RULE of the maintainer, 31 December: Android and iOS show the same menus, pages, order and keyboard; what a system cannot do is greyed with « — non disponible sur iOS », never absent.** Shared mechanism and gate by phone_settings; told to all phone sessions; to tell again at each join (widgets, coverage-phones, phone-language-files, words-languages).
- **Settled at 16:50**: Miryoku and Seniply by import only (maintainer); the replacement field keeps firing hotstrings (decision of 25 November); screen time removes absences after 5 minutes on the five systems; the repair of macOS private titles comes first; Linux windows tell Orca their status messages.
- **Answers of 31 December, 17:00**: hotstrings page A with the side form and several displays; text block D bis; emoji fonts inside the application; handwriting in the 2.0 even imperfect, own package if no open project fits; copy of two word lists published as `word-inputs-2026-12`; four privacy texts approved (copies, Android backups, logs, phrases).
- **Question withdrawn (04:18):** `batch-5` moved everything the three new gates counted (123, 83 and 14 entries to 0) into the shared catalog (`tuning.json`, `texts.json`); no baseline raised, all three shrink. Left for me: read the commit that repairs the gate's reader (four faults), and the first compile of the UIKit files on a Mac.
- **product-names part 1** d7940437d9: rules repaired (0 unclassified), command `rename-app-names.cjs` by step, 12,228 places to rename; part 2 after `no-repo-paths`.
- **Answers of the maintainer, 30 Dec 09:28 to 09:35:** Mac sessions may repair the launcher's faults (4 + 2); android-emulator.yml may run on android-speed-systems; signed approval of `NumberRowSourceProbeTests.swift` renewed for the changed path (`157fee6c27`); the four unlinked PDFs stay online with a link in Learn; home title « Type like magic. » / « Écrire comme par magie. »; new size of Ergoptia.exe accepted once the waste is out; language files published automatically from the first time, with the 2.0; ERGOPTI_ internal names become ERGOPTIA_ before the 2.0. The mutation 100 % leaves the engines that move to Rust out (told to the mutation orchestrator).
- **Answers of the maintainer, 30 Dec about 11:00 (multiple choice), each sent to its session:** automatic correction ON at installation on the computers (computers); iOS page public now, Shift/AltGr row kept, tablet uses Firefox (site); .ipa attached from the 2.0 (phone-language-files); the four internal works NOW: rename drill on every root + movable roots (no-repo-paths), one shape by module (feature-packages), Turborepo measured then decided (`turborepo-trial`); foldable iPhones before the 2.0 (ios-boards-rest); Enter waits 80 ms at most; names: go, pictures renamed too, launcher later on a Mac (product-names, real run after the folder moves); emoji picker takes the SYSTEM's combination by default, deletable (Win+period, Ctrl+Cmd+Space, Super+period), and copies of other Apple devices are kept (computers-clipboard); import of learned words before the 2.0 (format and computers: windows-words; phones: android-actions-rest); German and Dutch noun lists before the 2.0 (words-languages-rest); apostrophe after a pause repaired now (layouts-parity, decision 113); Pillow alert stays open.
- **Release secrets seen by the maintainer (30 Dec 11:11):** ANDROID_KEYSTORE_BASE64, ANDROID_KEYSTORE_PASS, UPDATE_SIGNING_KEY and PAT_ERGOPTI exist. Their content is proven by v2.0.0-dev.1. For TODO.md: remove « Add the Android signing secrets ».
- The old word corrector of the computers goes with windows-words da1133b9ab (orchestrator's decision, told to the maintainer 12:00): the word files are published in the same release. No choice written = the languages of the system.
- **QCM Turborepo** (trial finished, cd55f10ba2, docs/tooling/turborepo-trial.md): A do not adopt (advised: seconds gained, and it can say « passed » for a failing test, reproduced); B measure again later; C only for package tests beside ours. If no: TODO.md 393–394 out, restructure-by-product.md and maintainer-decisions.md updated.
- **QCM site**: (1) « Apprendre » would publish two PDFs written by others (the guide of Ec0vid, the 2020 article of Paul Guerin): published only once their right is confirmed; advice: link to the author's page until then. (2) Two notes quote forum and Discord messages: advice, keep the idea without the name nor the exact words, unless the person agreed. Before the site goes to production either way.
- **Decision of the maintainer, 30 December, evening**: « Oui, je t'autorise. Et tu n'as pas besoin de mon autorisation pour ce genre de truc. » The lost stop is repaired in ManagedPTYWorker.swift, ManagedOllamaAPIWorker.swift and InstalledPhysicalSourceBridge.swift; from now on, repairing a proven fault of the launcher needs no question. Still his: the « independently reviewed » approval of the four network files, and the launcher's rename.
- **Answers of the maintainer, 30 December about 18:29 (multiple choice):** PDFs of Ec0vid and Paul Guerin: a link to their own page, files out; quoted forum and Discord messages: our own words, no names; layout editor on « Tous les OS »: common character with a mark « différent sur Windows »; Turborepo not adopted; our selection tool becomes a reusable package, prepared now, on dev after the folder moves, never delaying 2.0.
- **Another project of the maintainer uses `@ergopti/hotstrings-web`** as a copy pinned to one commit: no folder move breaks it. Stay stable: that npm name, its exports, the format name `ergopti-hotstrings/2`. At the stable 2.0: publish this package on npm (needs the maintainer's yes and npm account), so that a pinned version replaces the copy.
- **Rule of the maintainer, 30 December about 18:35:** every question is a multiple choice AND comes with a notification to their phone (they do not reread the conversation otherwise).
- **Answers of the maintainer, 30 December about 18:36 (multiple choice):** iOS privacy text approved (except the sentence on backups, now to rewrite); the thanks to Zigmund stay; BACKUPS REVERSED: « oui, oui, oui, le plus possible », on every system.
- **Settled by the orchestrator, 30 December 18:43, backups of the computers** (leftovers-rest, on its own branch): the encrypted transfer file of the statistics becomes the one backup (settings, layouts, hotstrings, learned words, statistics); « Sauvegarder… / Restaurer… » in the menu; password plus recovery code; automatic copy off until a folder is chosen; parts A to E in 2.0, reading by the phones after. To try on real machines: save on one, restore on another, each system and across systems; Migration Assistant on a Mac.
- **Answers of the maintainer, 30 December 19:02 (multiple choice), no hyphen:** site addresses keep theirs; files, folders, check ids AND npm scripts all change. Settled by the orchestrator: archives, open branches, npm package names and names imposed by tools stay (exceptions listed by product-names, 4551b21b4e). Three commits by its tool, after the product names.
- **Privacy text of the computers' clipboard history approved by the maintainer** (multiple choice, 30 December 19:03), as written on computers-clipboard d228e26cea. That branch is finished (round after batch-5; archive its session once it lands).
- **Decisions of 30 December, evening (multiple choice)**: privacy text of the Android backups approved (personal hotstrings in every backup); privacy text of the iOS backups approved; on Intel Macs a lost iOS keyboard is opened again, 3 tries at most, each loss shown on the page of the run, Apple silicon keeps one try.
- **Rule of the maintainer, 31 December, 17:17 Paris**: privacy texts need no approval any more: the main orchestrator checks that each is true and accepts it. Questions go to the maintainer as a multiple choice with the advised answer first, not on a page.
- **Answers of 31 December, 17:13**: a space after ★ on everywhere at first; visible outline of the keys on the plain default theme too; screen time of Android kept until erased; six required colors for every theme (`ui_themes` study accepted).
