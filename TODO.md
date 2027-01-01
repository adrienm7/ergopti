<!-- TODO.md -->

# What is left for V2

Open work only, checked on the joined branches (`batch-5`) on 30 December 2026. A finished item leaves this file with its
proof in the commit message; its history stays in Git (`git log --follow -p -- TODO.md`; the long form before this
pass is `git show 97e6c51dca:TODO.md`). Conventions and tags:
[workflow and verification memory](docs/memory/workflow-and-verification.md#project-todo-checklist-conventions).

Where the rest is written:

- **Checks only real hardware can answer:** [TODO-tests-macos.md](TODO-tests-macos.md),
  [TODO-tests-windows.md](TODO-tests-windows.md), [TODO-tests-linux.md](TODO-tests-linux.md), and the phones and
  trials of [TODO-local.md](TODO-local.md), read by a session on the maintainer's own computer. That page also says
  who owns which files.
- **The detail of each request, the queue and the decisions of the maintainer:**
  [orchestrator_todo.md](docs/plans/orchestrator_todo.md). The exchanges with the mutation session are in `conversation.md`
  on the branch `coordination`.

Goal (maintainer, 29 December): CI green, every folder move done, every feature branch on `dev`, mutation and coverage
at 100 %, and every item below done, so that only « After 2.0 » remains.

## Start here

Written on 1 January 2027, 01:00 (Paris); the weekly quota comes back on Tuesday 5 January, 15:00. A branch may have moved since:
`git ls-remote origin` says where it is.

Every session was told to push all its work with a file RESUME of ten lines on its branch, then to stop. Nothing else is needed to go on.

- **`dev` does not publish yet.** Run 53051287821 (b4c43c9baea, ended on 1 January) has the reds below; the next run starts by itself and will show those not repaired.
  The maintainer allowed one new try of « Generators and parity » alone; it serves nothing while another red blocks. « iOS », « Lua coverage », « Windows lines » and
  « Stress » do not block. After a green Release: take the signed APK, check its certificate and the seven `*-android-words-*.gz`, send it to the maintainer as
  `ergoptia.apk` with the list to try.
  - Generators and parity: a wall limit of 60 s on a slow machine; repaired on `dev` since, with `unstable-tests-causes` (session archived; what is left: docs/plans/unstable-tests-resume.md).
  - Linux fedora and alpine: « (backup-file) derives the same key where openssl knows no PBKDF2 » (`derive-failed`; `perl` absent on alpine).
  - Windows core: `changelog_restore_lifecycle` (« This local variable has not been assigned a value », `_CLW_RestoreBackup`, changelog/init.ahk:1022), and once the
    native picker of `action-picker-reset-owner` threw a String.
  - Site, both installs: on /compare/apps a note leaves the screen in Chromium (right: -59.5), and WebKit shows « no name under the head ».
  - Screen readers, one new problem each: `hotstring_palette` and `emulation_picker` (listbox not its name), `action_picker` (main: no name, no role word),
    `clipboard_history` (contentinfo not announced); one line of `field_report` leaves baseline.json.
  - Cuts of GitHub, not faults: « Shared ui » (artifact not sent) and « Rename drill (macOS) » (fetch cut).
- **Order to land** (one push of `dev` at a time): `round_mutation` → A, the computers, then
  B, the phones (both on `batch-5`; Mac and emulators once on the sum) → C: `coverage-phones` (joins B first), `common_search`, `feature_guides`,
  `android-typing-rest` (joins B first), `phone-language-files` (languages), `unstable-tests-causes` then `windows_coverage_join` → `computer_widgets`,
  `words-languages-rest` (needs the Lua host executable), `feature-packages` (after a complete CI), `untracked_mounts`, the names → the other phone branches
  (settings, screen time, accessibility, widgets, logs, layout lab, personal layouts, edit block, handwriting, notifications) → `mutation/swift-fin` once a
  Mac says yes → `mutation/integration-25` → 2.0 (not before the mutation is at 100 %).
- **Not started, asked by the maintainer**: quick answers on phones; personal layouts on the computers under the same name; one offer for one screenshot; short
  titled paragraphs, justified on a wide screen, no technical trace; one column for every list of names (the last three: `phone_settings`).

- **To go on in a new session**: read this section, then the RESUME page of each branch. Every session was asked on 1 January to push its work through the hook
  and to put a `git bundle` of all its commits in its own conversation (a card to download), in case the quota ends before its push.
- **Archived, all their work on GitHub**: `shared-cases-rest`, `phone_feedback`, `local_ci` (one red left: test_links_and_files_of_the_old_installer),
  `phone_widgets_ios` (not compiled on a Mac since five repairs; joins `phone_widgets_android` next), `phone_widgets_android` (its picture test never ran on an
  emulator), `coverage-phones`, `mutation/swift-rights` (repairs of the Mac reds, never run on a Mac).
- **`phone_accessibility` is on the branch `leftovers-rest`**; `phone_logs` is on GitHub, `phone_metrics` is half written.
- **`batch-5` waits for one yes of the maintainer**, asked in its own session: the light APK is 3,810 bytes (0.4 %) over its budget; the limit would be 852,406 bytes.
- **Archived on 1 January too, all on GitHub**: `android-typing-rest` 3e22b41ab7; `android-actions-rest` 947aacab7b (two tablet repairs; the double offer of a
  screenshot not started); `phone_edit_block` 0a85715bb7, which holds `phone_modes` (left: any key opens any layer, « Changer cette touche » by long press, the
  layer choice on the iOS page, one discreet tip, site pictures; the probe « Sous le champ de texte » decides the study); `common_search` 2f3d7c8769 and
  `search_phones` afdaf4b307 (ten points left in the message of cdf3936a41); `phone_notifications` 952482778a; `leftovers-rest` 9d64effd99 (accessibility and
  web fonts); `phone-language-files` e3c18717d6, whose next step exists only as `code-pass.patch` in its conversation (not built, applies on f405671652). No
  phone branch above was built by Xcode since.
- **`words-languages-rest`** 6af59ae24a, session archived. Its Windows commit 2d3934379d, with the executable of run 53055728973, is only in `words.bundle` of its
  conversation, beside RESUME-words.md; the hook asks for the record of check-scans and for the kind texts and the regex of word_files.ahk in the shared
  tree (adapter-only-folders). Then the phones.
- **`mutation/swift-fin`** 479ddf329e, both parts joined, session archived (docs/plans/mutation-lots/swift-resume.md): read its run on a Mac.
- **Handwriting** (`phone_handwriting`): the longer training reached 51.6 % of unseen words, no better than the model of the branch (52.0 %).
- **Work kept ONLY in the conversation of a session, never delete these five**: each has a git bundle and a RESUME file to download.
  - « phones: settings… »: `phone_settings.bundle`, branch `phone_settings_reading` 96d396e04c, the maintainer's remarks of the tablet (Android page tests pass, iOS
    not compiled; left: docs/plans/phone_settings_resume.md inside). `phone_settings` 3bac1227aa is on GitHub.
  - « phones: detailed logs… »: `phone_metrics.bundle`, dd7d1680ba (the iOS screens do not compile yet; `LogsEdgesTest` red once, cause unknown). `phone_logs`
    288e11df27, repaired, is on GitHub.
  - « words: next word and grammar… »: `words.bundle`, 2d3934379d, the Windows part.
  - The languages of the phones: `code-pass.patch`.
  - The feature guides: `guides_2.bundle`, `feature_guides` 3d66b4f8a1 and `untracked_mounts` 5f604ada02 (named `untracked_mounts_4`); GitHub holds older commits. Android and
    rename-drill are not finished, for lack of room on that machine; the session waits for a yes to delete its own 12 GB of test leftovers.
- **Archived too, all on GitHub**: `feature-packages` 5ba9977d36 (docs/plans/feature-packages-resume.md; start ci.yml with the scope complete; keep RulesTest.java of `dev`);
  `ios-boards-rest` f723196154 (themes, RESUME-THEMES.md); `phone_handwriting` 191f0d6cda (docs/plans/handwriting-what-is-left.md); no Mac compiled the last two.
  `phone_screen_time` f3350541a5; `common_features` follows from the same session (K1 not started).
- **`round_mutation`** lands first: 77fddd43a7 was in its hook at 05:45 on 1 January.
- **Runs to read**: emulators red on `phone_widgets_android` and `phone_modes`, green on `android-actions-rest`; iOS red on `phone_modes`, `phone_keyboards` and
  `android-actions-rest`. Others start through the day on the phone branches: read the last run of each.
- **Vulnerable dependencies**: GitHub announces 13 on the default branch (1 critical, 3 high). Read the Dependabot page; check what `dev` already repairs.
- **A red « ClipTimes.java: no test runs 0 lines and 1 branches »** on an older branch, from 1 to 3 January, is the calendar: take the commit of `dev` « name the days of
  copies at fixed dates ».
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
  menus of RowView, move and delete in lists, pickers, context menus, held press of EmojiPage. After landing B: join it, carry its behaviors into Store.files,
  ClipFiles, EmojiShelf, with `offeredUntil`/`close` and the step offer-capture; then KeyboardView, sounds, vibration, speech; reasons in
  coverage-reasons.json for what only a phone reaches. In check-scans.json join both sides, never take one whole.

### Rules of the maintainer a new session keeps

- Answer them in French, in simple words; times in Paris time; each decision as a multiple choice, the advised answer first. Privacy texts need no approval.
- Never push `main`. `dev` takes one push at a time, never by force, never around a hook, and no test, limit or budget is weakened to pass; only the size budget of
  the APK follows the measured size + 10 %. Commits carry the maintainer's identity and no trailer.
- A started run of `dev` is canceled only when a red already keeps it from publishing and the repair is ready. No failed job is tried again without their yes, but one
  retry of a Mac job whose last red is a failed download from GitHub.
- One child session for each goal, on its own branch, at most 30 containers; each is archived once `git ls-remote` shows its work. Every new request is written in this
  file at once, and leaves it once done.
- The four network files of the launcher, its rename and the reading seals wait for the maintainer. Their files (logs, screenshots) never enter this repository.

## In progress, already assigned

Do not start these again. Each leaves the list once it is on `dev`.

- [ ] **Prerelease `v2.0.0-dev.1`:** published by the first complete green run of `dev`. Until then sessions only
      finish, repair and merge (decided on 28 December): no new feature lands. It also proves the update of the
      published macOS applications, which Release makes when it publishes. (orchestrator)
- [ ] **The restructuring, second part** (the rename of `_shared` to `common`, the kept scripts and the shared-core study
      landed first). What is left and why each move waited: section 6b of
      [restructure-final.md](docs/plans/restructure-final.md).
  - [ ] load the modules from their packages, put the packages in the bundles, then delete the mount copies one module at
        a time, each proven on a real Windows and macOS build;
  - [ ] the application's own `catalog/`, `module.json` and `package.json`;
  - [ ] the drivers' tests beside their modules (7,547 files left in the application's folders);
  - [ ] no repository path written in code: every path from `manifest/paths.json`, one reader per language (Swift,
        Java, Go and the workflows have none), the `repo-path-literals` count from 9,443 to 0, then a hard gate.
- [ ] **`ahk-reload-prepared` was red once more** after the hotkeys were created from the script, cause unknown:
      its next red names the thread that waits (`project-ahk-reload-goes-silent-under-wine`). The other tests that
      failed now and then are repaired (`unstable-tests-causes`).
- [ ] **Mutation and coverage:** see « Mutation and coverage » below.
- [ ] **Clean up GitHub at the end:** archive each session whose work is on `dev`; only `main`, `dev`, `gh-pages`,
      `sparkle-appcasts` and `coordination` stay. (orchestrator, then [TODO-branches.md](TODO-branches.md))

## Asked by the maintainer on 31 December 2026

All for 2.0 unless said otherwise. Each has a branch and a full brief in `phone-feature-briefs.md` on the branch
`coordination`, enough to start again from nothing. « Phones » means Android and iOS, with the same ids, texts and rules
from the shared catalog.

- [ ] **Keyboard modes on phones** (`phone_modes`): Standard, one hand, thumbs, floating, behind one « Mode » button with
      a picture of each; kept for each posture. A true floating window is impossible on an iPhone: a small keyboard left,
      center or right instead, and the row says why.
- [ ] **Easy resizing on phones** (`phone_modes`): handles drawn on the keyboard, and buttons + and − beside them.
- [ ] **Digits on the first row of letters** (`phone_modes`): an option, not the default; the digit small above the
      letter, a slide up writes it. The signs above the two other rows are an option of their own.
- [ ] **Several keyboards, each with its languages** (`phone_keyboards`): AZERTY for French and German, QWERTY for
      English, as the user decides; a slide or a button changes; corrections, words and dictation follow.
- [ ] **Sounds and vibrations by event on phones** (`phone_feedback`): key, correction, accepted word, magic key,
      hotstring, change of keyboard and more. Strength, rhythm (two short, one long, or drawn by the user) and sound
      style (typewriter and many others) all adjustable, with many ready-made ones.
- [ ] **Many themes on phones** (`phone_themes`, on `ios-boards-rest`): at least one hundred, sorted by category, on a real
      small keyboard each; drawn by our own code or free of rights, never copied from a competitor.
- [ ] **Home-screen widgets, as many and as pretty as possible** (`phone_widgets_android`, which owns the shared model,
      and `phone_widgets_ios`, lock screen included): speed of the day, metrics, goals, layout, shortcuts.
- [ ] **Notifications and live typing speed on phones** (`phone_notifications`): the number in Android's status bar while
      typing; useful notifications, all off at installation.
- [ ] **Desktop widgets on Windows, macOS and Linux** (`computer_widgets`): the same ones as the phones.
- [ ] **The most features in common on the five systems, both ways** (`common_features`): every gap checked in the code,
      then built in lots; key sounds on computers are the first example.
- [ ] **At least every feature and setting of every competitor** (`common_features`): a table line by line, SwiftKey's
      « Typing » and « Layout & keys » pages first. Refused: advertising, a required account, texts sent to a server.
- [ ] **Settings of the phone applications that anyone finds** (`phone_settings`): few sections with obvious
      names, the common settings first, a search that knows the competitors' words, the keyboard shown by the button at the
      bottom right and never two at once, and the number of touches counted for real questions.
- [ ] **Settings of the phones in a `config.toml` written as on the computers** (`phone_settings`): only what the user
      changed is in it, so an untouched setting follows a new default after an update; « Valeur d'origine » for a
      setting, a page or everything, as on the computers.
- [ ] **Every setting apart by situation on phones** (`phone_settings`, with `phone_modes`): narrow screen, wide screen
      (unfolded or tablet), upright or on its side, physical keyboard; changed by itself; the width where « wide » begins
      is a setting; good defaults for each. SwiftKey's page « Clavier physique » is the least of it.
- [ ] **Search of GIFs on iOS, as on Android**: off until the user turns it on, with the user's own free key for Klipy
      or GIPHY. The privacy page then says that the keyboard never uses the Internet, except to search GIFs, that this
      is off by default and what it needs; its text and the code land together.
- [ ] **Phone applications complete by default**: every language, layout and emoji name inside, no Internet needed from the
      first start, the same on Android and iOS; the light application, which downloads them, is built by a parameter.
- [ ] **Screen time on phones, as RescueTime does** (`phone_screen_time`): the application is also a tracker, with the time
      by application, the switches from one to another, categories and goals, as on the computers and on the same shared
      module; the most complete parity between Android and iOS, each impossible figure with its proof. The makers' layers
      that kill applications in the background must not make a hole: the system's own records are read again, and a page
      « Fonctionnement en arrière-plan » opens the battery settings.
- [ ] **Import a layout on phones** (`phone_layout_lab`): one button « Importer une disposition » for every format the Lab
      reads, and more; a `.kbe` is encrypted, so the page says how to export it from KbdEdit. Nothing is coded twice.
- [ ] **The Lab's layout editor inside the phone applications** (`phone_layout_lab`): create or change a layout, try it and
      use it at once in the keyboard, without the Internet.
- [ ] **A block of text shortcuts on phones** (`phone_edit_block`): one button gives, in place of the letters and like a
      numpad, the arrows, the moves and the selection by word, copy, cut, paste, select all, undo and more; its keys can
      be changed. iOS lets a keyboard move the cursor but not select: what is impossible there is not shown.
- [ ] **The computers' editor of personal hotstrings inside the phone applications** (`phone_hotstring_editor`): the same
      page, not a copy, to see, search and add them; « Ajouter une hotstring » as a button of the keyboard's bar, filled
      from the selection or the last word; and a chip « + hotstring » among the suggestions of a word just typed.
- [ ] **Layers under the thumb on phones** (`phone_edit_block`): while the space bar is held, each key gives its value on
      the navigation layer of the computers, and a slide still moves the cursor; one finger holds, another touches. Any key
      can hold any layer. Fast typing must never open one by mistake.
      The layer is Ergopti's whole one at first, and the user changes it with the layer editor and file of the computers.
- [ ] **The highest accessibility, and the font of the keys** (`phone_accessibility`): AAA checked by machine on every screen
      and theme of the phones, a spoken name on every button, targets large enough, themes for color-blind people, and the
      keys written in our font, Atkinson Hyperlegible, a font for dyslexia, any font of the system or a file of the user.
- [ ] **A bin on the clipboard page of the phones** that empties it in one touch, pinned copies kept, with « Annuler ».
- [ ] **Handwriting on phones** (`phone_handwriting`): a writing area in place of the letters, for a pen or a finger, whose
      ink becomes text on the device itself, in the 21 languages. The engine that reads it is studied first.
- [ ] **What the keyboard opens on**: the letters at first, or dictation, handwriting or another panel, by application and
      when a pen is used; a setting, and a long press on the button of a panel.
- [ ] **The settings decided on 31 December**: names of applications on at first, contacts proposed once by the setup, copied
      texts kept without limit of time, no reassuring sentence in the settings: the privacy page says it.
- [ ] **Detailed logs on phones, and a keyboard that learns from its user** (`phone_logs`): a switch « Logs détaillés » records
      times and exact touches, never a password, and one button shares the file. What would help everyone enters the
      keyboard once approved; what is personal feeds an engine, on the device alone, for each user.
- [ ] **The keyboard only under the text field's own pane** on a wide screen, so that the menu beside stays in sight; the user
      chooses when.
- [ ] **A capture offered in the bar stays there** when the keyboard is closed and opened again, until it is used, refused or old.
- [ ] **The same menus, pages and keyboard on Android and iOS**: what a system cannot do stays in its place, grayed, with
      « — non disponible sur iOS »; one list draws both, and a gate compares them.
- [ ] **A catalog of navigation layers**, on computers and phones: Ergopti's at first, those of other projects such as
      Miryoku where their license allows, and the user's own. A layer is a file apart from the layout, with an entry of its own.
      A layout file may also carry its own layer. The choice is kept by layout: its own, none, one of the catalog, the
      user's own, or an import.
- [ ] **The page of personal hotstrings drawn again**: icons in place of the big buttons, the search on one line, a calm
      list in place of the table, one scale of spaces. While an abbreviation is typed nothing expands, on every system, and
      a button ★ stands at the right of its field.
- [ ] **Usability before protection by default, everywhere**: the keyboard already reads all that is typed, so a useful
      local feature is on at first, without a warning or a question; the privacy page alone says the facts. Password
      fields stay apart, and nothing leaves the device without the user's choice. List the settings that are off out of
      caution only, for the maintainer to decide.
- [ ] **Backspace held goes to whole words sooner** (`phone_settings`): on by default today, but it starts so late that
      the maintainer never saw it; its delay becomes a setting.
- [ ] **One search that understands synonyms and paraphrases** (`common_search`, to start): a package of its own, used by
      the settings of the phones, then by those of the computers and by the site, and usable by other projects. Word
      vectors prepared at build time are kept only if they find more on real questions; no AI model in the application.
- [ ] **The phone applications in the 21 languages** (`phone_translations`, on `phone-language-files`): French only
      today; the last pass comes once the features above are written.
- [ ] **Personal hotstrings from a computer to a phone and back, and the « final result » mark on phones**
      (`android-typing-rest`).
- [ ] **The demonstration extension ships in no application** and becomes the example of a page « Create an extension »,
      in French and English (`leftovers-rest`).
- [ ] **Our own copy of the German and Dutch noun lists** outside the Git tree, with their authors and license, refreshed
      by one command before a release (`words-languages-rest`).
- [ ] **V3: the application becomes a launcher too**, as Raycast or Alfred: files, applications, bookmarks, calendar and
      settings found from one bar on the three computers. It builds on the common search package and the Rust engine;
      it goes to `TODO_v3.md` as soon as that file is on `dev`.
- [ ] **After 2.0:** Japanese, whose letters are converted rather than corrected, written once in the common Rust engine;
      the menu of a user's own extension on Windows.
- [ ] **The result of a sum on the computers, shown and written by Tab** (`typed_sums`, on `computers-joined`): three
      choices, show it (at first), write it, or off; powers, functions, constants and products without their sign;
      « Prix : 19,99 × 3 = » gives nothing today because of its x.
- [ ] **Quick answers after « = »** (`computers-joined`, after the sums): units, currencies with the day of their rate, the
      time in another city, dates and more, each with its switch, its example, its feature and its guide.
- [ ] **Themes for every window of the applications** (`ui_themes`): easy to change, import, make and share.
- [ ] **Metrics of phones and tablets as complete as the computers'** (`phone_metrics`): where the fingers land, the most
      frequent mistakes, the most typed words, in the same format.
- [ ] **Every feature listed by the machine and documented** (`feature_guides`): a window, an entry of a menu or a setting
      without a feature stops the build; a guide for each; tables against the competitors filled from the same list.
- [ ] **Widgets of one's own, apart from « Metrics »** (`computer_widgets`, `phone_widgets_android`, `phone_widgets_ios`):
      figures, text, image, clock and buttons put together by the user, on the computers and the phones.
- [ ] **Seen by the maintainer on a tablet, for both phone systems**: never the drawing of the keyboard and the real one
      together, and « Changer une touche » opens the drawing by itself; one offer, not two, after one screenshot
      (`android-actions-rest`).
- [ ] **A customized layout is a layout of its own** (`phone_keyboards`): the first changed key creates « Ergopti
      (personnalisée) » in the list, the original stays intact; rename, duplicate, edit, share, delete with Undo, reset.
      The computers then take the same name, the origin of a copy and the reset of one key.
- [ ] **A list of names to read is one column, never several**, on phones and tablets (`phone_keyboards` for the layouts,
      `phone_settings` for the rest); grids only for themes, emojis and sounds.
- [ ] **Long texts of the settings in short titled paragraphs** (`phone_settings`), « Vie privée et version » first;
      justified with hyphenation on a wide screen, left on a phone held upright, and a setting turns it off. No technical
      trace on a page: a closed row of keys and values with « Copier ».
- [ ] **Two themes from the wallpaper** (`ios-boards-rest`): « Couleurs du fond d'écran », explained and shown in its real
      colors, and « Image du fond d'écran », the picture itself behind the keys, chosen with the photo picker where the
      system does not let a keyboard read it.
- [ ] **One screenshot gives one offer in the bar** (`android-actions-rest`): Samsung saves the capture and copies it, and the
      keyboard offers both; recognize the same picture by its moment, its size and a small fingerprint.
- [ ] **Quick answers on phones** too (`phone_quick_answers`, to start): sums, units, currencies and time, in Java and in
      Swift, from the shared cases of the computers.

## Remaining code work

Eleven themes, one session each, in the order advised. Two themes share no folder. The rename
`_shared` → `common` is on `dev`. Size: S under half a day, M a day, L several days of one session.

| Theme                                         | Size | Folders owned                                                                                                | When                               |
| --------------------------------------------- | ---- | ------------------------------------------------------------------------------------------------------------ | ---------------------------------- |
| 1. CI, dependencies, test tools               | M    | `.github`, `tools/ci`, `tools/dev`, `tools/data`, the lockfiles                                              | now                                |
| 2. Android keyboard                           | L    | `apps/ergoptia/src/android`, `packages/features/touch-keyboard`, `packages/services/clipboard`               | now                                |
| 3. Site and user documentation                | M    | `apps/site`, `docs/ERGOPTI_PLUS.md`                                                                          | now                                |
| 4. Word engine, grammar, next word            | L    | `packages/features/dictionary`: `catalog`, `src/common`, `src/android`, `src/ios`, `tests`, `docs`           | now                                |
| 5. iOS keyboard                               | L    | `apps/ergoptia/src/ios`                                                                                      | now; its shared rows after theme 2 |
| 6. Small repairs on the computers             | M    | `src/{windows,macos,linux}` outside the dictionary and metrics; `packages/features` of what is named         | now                                |
| 7. Words on the computers                     | L    | `packages/features/dictionary/src/{windows,macos,linux}`, the dictionary folders and word menus of the three | after 4 and 6                      |
| 8. Shared tables replayed on every system     | M    | `tools/test/corpus-replay-ledger.json` and the tests it names, `packages/layout/format`, `packages/analysis` | now                                |
| 9. Bar of suggestions on the computers        | M    | a new shared surface, `src/{windows,macos,linux}/{ai,dictionary}`                                            | after theme 7                      |
| 10. Names: application name, American English | L    | the whole tree                                                                                               | alone, after 1 to 9                |
| 11. Structure left after the rename           | L    | `tools/build`, `tools/diagnostics`, `tools/test`, `manifest`, `packages/*/*/module.json`                     | alone, last                        |

## CI acceptance

Theme 1. Land it first, since every other theme gains from it.

- [ ] **Drop MTPLX's transformers override once its publisher accepts 5.25.** MTPLX 3.2.1 asks for less than 5.23,
      whose versions have GHSA-p9cj-vqc4-6qf6, and for huggingface-hub below 2; `mtplx_python/pyproject.toml` forces
      5.25.0. Pillow's open flaw has no fixed release: `tools/data/accepted-advisories.json` says why nothing reaches it, and the daily check reports the
      release that fixes it.
- [ ] **Local gates catch what CI catches:** done but for the Lua suites through WSL, which read the checkout over the
      slow Windows file bridge (Linux tap-hold: 25 modules in 13 min; macOS: 16 in 11 min). Find a fast path that
      keeps no copy of the repository in WSL.
- [ ] **Narrowed runs of `dev`:** read the first ones: the summary table and the Release preflight of a skipped lane.
      None is narrowed while a `Dev-Prerelease` request is pending.
- [ ] **[CI] macOS release cells:** the lane of item 31 (owned Karabiner runtime) runs once its runtime build is
      green.
- [ ] **macOS 26 on Apple silicon required again** once GitHub serves it in 10 complete runs in a row. It runs beside
      every run and holds none back meanwhile (`macos-apple-verdict.cjs`, `OPTIONAL_HOST`).
- [ ] **Windows reload that held a key for 3 to 4 s** (one hosted machine out of 13 runs, 2026-12-26). On its next
      red, read whether the stall names `GameKeys.Send`. It does not block a release.
- [ ] **Supply chain, once 2.0.0 is on `main`:** `ergoptia-sbom.cdx.json` is among the files of the release, and the
      first Scorecard run fills the badge.

## Android and iOS keyboard

Rules of both: nothing is read, stored or learned in a password field, nothing typed leaves the phone, each aid has
its own switch and strength. Ideas and sources: [phone keyboards](apps/ergoptia/docs/research/touch-keyboards.md) and
[keyboard reviews](apps/ergoptia/docs/research/keyboard-reviews.md). GPL, AGPL and source-available projects give
ideas only, never code or data. What only a phone in the hand can tell is in
[TODO-local.md](TODO-local.md#5-the-phone-any-system-if-the-maintainer-plugs-it-in).

### Android

Theme 2. Faults first; each starts with a test that fails. The theme also owns `phone_parity.toml`,
in the shared settings: its rows go in a last commit.

- [ ] **Linux: keep the clipboard history's space-used line current** without rebuilding the tray menu at each copy.
- [ ] **First opening after an install:** the window that Android itself makes (51 of 123 ms on a phone); the rest now
      waits for the first drawing.
- [ ] **Last, once every keyboard branch is on `dev`:** raise `tests/coverage.json` and tighten `tests/budgets.json`
      (`npm run test:android -- --raise`).
- [ ] **Reviews of Reddit, XDA and Android Authority** are missing from `keyboard-reviews.md`: these sites could not
      be read from the cloud.

### iOS

Theme 5. The list of the settings not written yet is `[skipped.later]` in `apps/ergoptia/src/ios/data/settings.toml`;
it only shrinks.

- [ ] **Workflows:** none runs on iOS yet; `phone.json` of the workflows says what Android does.
- [ ] **Drawn words:** what is elided and its word in one move (« c’est »), and a drawn word taken back whatever the
      time, as on Android: `drawn.json`, and `elided` in `glide_vectors.json`.
- [ ] **German, Spanish, Italian, Portuguese and Dutch.**
- [ ] **Evidence:** the iOS cells of `phone_parity.toml`, the states and covers of `user-features.json`
      (`npm run test:user-features` names each), and `ios-parity.md`, partly out of date.
- [ ] **[CI] A keyboard that did not come on iOS.** Seen in runs 52839646389, 52839650263 and 52869358985. First, iOS
      starts our process late, up to 14.6 s after the touch on a busy Mac, and shows its own keyboard before any code
      of ours runs; on a calm one it takes 0.7 s of the 0.9 s of a first opening, and `OpeningTests` holds what is
      ours. Second, ready and never shown: XCTest was questioning the application, whose main thread stood still for 5
      to 17 s, and iOS stopped waiting. The tests now ask once the keyboard said it is there: close this when a run on
      Intel loses none that way, otherwise read its `*-lost-*.log`. Run 52884016559 lost only those ready after 6.2 and
      8.9 s: iOS seems to wait about 6 s in all, so what we take before the first drawing is what can be shortened.
      Third, hidden by its own key, it did not come back the third time: `testComesBackEachTimeItWasHidden` does it ten
      times. Try it on a real iPhone, twenty times. It came back ten times out of ten on a calm Mac (run 52869361115).
      Run 52904877795 lost it so again: iOS called nothing of ours and said « isMinimized: YES », and the setting that
      folds a keyboard beside that of a computer was on again. Each touch now turns it off and says what it was: read
      « Folding of the keyboard » in the log of the figures. On the iPhone, try with no Bluetooth keyboard, then with one.
      Last, a keyboard made and never shown stays in memory, 0.2 to 0.4 MB each: read who holds it in `holders-*.log`
      of the next run that keeps one.
- [ ] **[CI] The figures of `ios-keyboard.yml`:** key to letter and drawing are not measured yet; opening and memory are,
      in `figures.json` and in the summary. Once two runs on the same kind of Mac agree, hold them in a budget, as
      `tests/budgets.json` does for Android.

- [ ] **Try on a real foldable iPhone,** which no one has done: the keyboard open and closed, upright and on its side,
      folded while a text is typed, with « Tailles à part, écran déplié » on and off. A simulator of it is not on the
      build machine, and the tests take an iPad for its inner screen.

Dates, CapsWord and typography while typing on iOS are in 2.0 (`docs/plans/common_features.md`). After it comes the drawing of the areas
learned from the touches, as Android shows them (`AimsPicture`): iOS has only the button that forgets them.

## Site and user documentation

Theme 3.

- [ ] **Film:** the scene of the menu shows the raw names `{@lab}` and `{@trainer}`.
- [ ] **GitHub social preview:** still in the neon style; it is uploaded by hand
      ([README](tools/social-preview/README.md)).
- [ ] **Redraw the GIFs of the README and the phone pictures** in the site's look.
- [ ] **Speed of the Lab:** requests and weight are within their limits. `/lab/comparer` and `/lab/optimiser` open in
      several short tasks: 0 ms blocked in most runs, 34 ms at worst. `/lab` still blocks about 40 ms on a slow machine:
      its `mount`, the reading of the first layout and the first measures are tasks just over 50 ms.
- [ ] **`docs/ERGOPTI_PLUS.md` points to sections of this file that are gone** (« §0 », « the remaining blockers »):
      point to what replaced them.

## Words

### Engine, grammar and next word

Theme 4. The rules are data by language in `packages/features/dictionary/catalog`; figures in
[word-context.md](packages/features/dictionary/docs/word-context.md). The floors of `context_quality.json` only rise.

- [ ] **Grammar, other languages:** German « die ein » (the noun or an adverb after them decides) and « sie » (« sie
      kommt », « sie kommen »); Dutch « de het » and the adjective after them (needs a list of nouns with their gender).
- [ ] **Train the next-word model of French** (`tools/build/train-next-word.py`, about 80 minutes on 4 free cores),
      as the six other languages are, and commit `next_word.bin` and `next_word.json` beside its `context.txt`, with
      its line in `NOTICE.txt`. Its reader waits for the shared core.
- [ ] **Two mistakes in one word under 2 ms at p99 in Lua 5.4:** 2.25 ms on a Linux server (1.47 in English to 2.62
      in Dutch, `npm run bench:word-two-mistakes`); measure a real Mac. LuaJIT, the engine interpreted as Linux runs
      it, is at 1.91 ms, but 2.39 in Portuguese and 2.61 in Dutch.

By choice of the maintainer, coarse words stay out of the counts of `context.txt`: offered while typed and corrected,
never predicted.

### The three computers

Theme 7. The three ask the new engine once the words of every language written are there; until then nothing is
corrected. The correction is on from the start, in the languages of the computer.

- [ ] **Words of the statistics in the completion:** wait for `mutation/metrics-*`, then port the last commits of
      `keyboard-metrics-words` to `words/user_words.lua` and add its request to the Windows host.

## Small repairs on the computers

Theme 6.

### All systems

- [ ] **Review of the translations by native readers:** the 21 languages of the clipboard history first.

### Windows

- [ ] **A key struck while the driver starts can leave it without hotkeys.** AutoHotkey 2.0.26 arms the 750 hotkeys
      written under `#HotIf` before the first statement; a key then makes it read a null pointer
      ([facts](apps/ergoptia/docs/memory/windows-ahk.md#project-ahk-key-before-the-first-statement)). Decided on
      2026-12-29: the script creates these hotkeys once it is ready, with tests that go red without it. Also proves
      `ahk-reload-prepared`.
- [ ] **Remove `MenuRenderer_AppendFrameData`,** its private helpers, its tests and the `DeclaredFrames` path: no menu
      declares a frame. The mutation lot is done, so nothing holds it back; `menu-windows-engine.survivors.tsv` goes with it.
- [ ] **A menu row whose identifier cannot be found** (two rows of one caption): `RegisterMenuItem` says it falls back to
      AutoHotkey's own delivery, but its wrapper then refuses every click. Remove `RegisterMenuItemInsert` too: nothing calls it.
- [ ] **`test_dispatcher_delivery_behaviour.ahk` is unstable under load:** « the retry runs only the exact click it was armed
      for » went red once in a full run and passes alone. Find its race.
- [ ] **Memory of the statistics worker:** it maps the whole reader image (734 MB of working set on a 1.13 GB image).
      A low memory priority lets Windows take its pages before the driver's; simpler than a bounded page cache. To
      measure on a PC short of memory.
- [ ] **Tests that read source instead of behavior:** the ones for lost settings, stuck keys and wrong text are
      converted, except tap-hold and the guards listed in `tools/test/source-read-baseline.json`; the others are for
      after 2.0.0. The file only shrinks.

### macOS

- [ ] **The note `vhid-print-status-<n>` of the helper** ships with the next build of the owned runtime.

## Parity audit

Theme 8. The [register](apps/ergoptia/docs/platform-parity-audit.md#review-status-at-pause--november-5-2026) and the
reports under [docs/audits/platform-parity/](docs/audits/platform-parity/) record what is done.

- [ ] **Hotstring cases as unit cases:** they keep their `*_vectors.json` names until the drivers read them as
      `tests/common/unit/*.cases.json` instead of through the mount.
- [ ] **Empty `tools/test/module-template-ledger.json`,** and require a `module.json` in every child of
      `packages/<group>/`.

## What the phone has and the computers do not

Theme 9.

- [ ] **The bar of suggestions.** One-handed modes are not possible: a computer has no touch layout.

## Names

Theme 10, alone on the tree: it touches every folder.

- [ ] **Every « Ergopti » that means the application takes its name.** `node tools/audit/product-name-occurrences.cjs`
      classifies them by the rules of `tools/audit/product-name-occurrences.rules.json`. The tool counts 33,116 of
      them and leaves 3,325 unclassified: complete the rules first. Then texts the user sees, identifiers,
      file names, log tags and variables by area. Done at 0, or when each rule left states its `defer` reason.
- [ ] **American English in names and comments:** the surfaces of `npm run lint:american-english` are clean; `--all`
      still finds about 9,200 British forms elsewhere (macOS, Windows, shared code, packages, tests, tools).

## Restructure batches

Theme 11, last and alone. Every child of `packages/<group>/` has its `module.json`; target and order:
[structure plan](docs/design/structure-plan.md), sections 9.8 to 9.12.

- [ ] **Move what is left of the features into packages** (macOS and Linux halves of hotstrings, shortcuts, gestures,
      tap-hold, clipboard, dictionary, keyboard, the statistics windows) and the tests of the drivers. Each move
      brings its gates and its locales beside the code that shows them, under a gate that refuses the same text in two
      folders.
- [ ] **Sort `tools/build` (330 files at its root) and `tools/diagnostics` (440) into folders,** then `tools/test` (1,658) by
      area. The branch `reorg/tools-build-diagnostics` replayed the paths; the builds on a real Mac and Windows were
      not run.
- [ ] **Runtime module roots through the module mount:** `hotstrings`, `ai`, `updater`, `i18n` and `lab.ui` stay out
      of `movable`, since the drivers reach them by module name. Add each id in the commit where its Windows and macOS
      drill gates pass.
- [ ] **Rename drill on every root:** left are `ergopti`, `layouts`, `site` (79 literals) and the application root
      (about 3,500); `rename-drill.cjs --list` gives the counts. The paths read from `manifest/paths.json` close most
      of them.
- [ ] **One shape for every module:** hand-edited data in a nested `catalog/` package published apart, with a gate
      that keeps the engine reading the catalog and never the reverse; tests beside each module; `movable` completed.
- [ ] **Task runner with a cache** (Turborepo), now that `keyviz`, `metrics` and `corpus` are packages; and only the
      checks of the touched features in Common's Unit lots.

## Full accessibility

Target: WCAG 2.2 AAA on the site, the Studio and every window of the application. Every automatic part is a
[gate at zero](docs/audits/accessibility/README.md#twenty-seventh-pass-every-baseline-at-zero-2026-12-16-paris-time);
a new finding fails CI. What only a person can check is in the TODO-tests files.

## Mutation and coverage

Owned by the mutation orchestrator, on another account. **No session of this list touches it.**

- [ ] **Finish the mutation campaign:** the lots, who does what and the rules are in
      [docs/plans/mutation-lots](docs/plans/mutation-lots/README.md), table « Lots to finish ». Started again on
      2026-12-29, one session per lot; the live state is `conversation.md` and `mutation-brief.md` on `coordination`.
      What is ready is joined on the `mutation/integration-` branches.
  - [ ] **Not chased to their last mutant,** since these engines move to Rust: the hotstring matcher, `tap-hold`,
        `tap-hold-windows`, `layouts-windows`, and the word engine (`dictionary/engine/words`, but for `packed.lua`). The 100 % the 2.0 waits for does not count them (decided on 30 December).
  - [ ] **Judge again the equivalents that cover several mutants** (`node tools/mutation/broad-equivalents.cjs` counts
        them), and the Windows lots called finished, with `--rejudge-unnamed`.
  - [ ] **`tap-hold` on macOS, older than this work:** a modifier that stays on once every key is up (two paths), a
        letter typed late, a slow roll taken for a shortcut. Only the grave ones are repaired (decided on 29
        December).
  - [ ] **`swift` is not on `dev` before the trial on a real Mac** its page describes.
  - [ ] **The home row, on real machines**: hold a modifier, lock or put to sleep, let go, then type the password. On a
        Mac with either hand allowed, fast overlaps of one hand must leave no modifier. The slow rolls wait for Rust.
  - [ ] **The core and the AI, on a real Mac**: undo a settings change right after an undo that had nothing to restore; purge
        a word with and without `data.sql.append-journal.json` beside the ledger; open a window whose page loads slowly; with
        the AI off, press a chord bound to an AI action, which the application must receive.
  - [ ] **The AI menu of macOS, a line nothing reaches**: `restore_preference` in `ai/ui/menu/trigger_orchestrator.lua` falls
        back on a function no caller uses. Remove it, with its equivalent in `ai-macos-menu.mutation.json`.
  - [ ] **The AI, on real machines**: on each system, an API key the provider refuses must not show in the log or the message.
        On Linux, start a screen reading, ask for a prediction meanwhile, let the reading fail, accept the prediction: its
        text must be typed. On a Mac, two web searches in a row by gesture.
        On a Mac, an MLX model download: « Retry » then « Cancel » as soon as the window opens (one process left, then none),
        and the port changed several times in a row (the last one wins).
  - [ ] **macOS, MLX: a failed deletion of a model is announced under the title « Deleted »**: a title of its own, 21
        languages ([ai-macos-models](docs/plans/mutation-lots/ai-macos-models.md), with the rarer faults left).
  - [ ] **Low, latent faults with no known path**: names in quotes under `llm` and `shortcuts` in `inline_updates.lua`
        ([core-shared](docs/plans/mutation-lots/core-shared.md)); on macOS, the MLX warm-up, the token waiters of `remote.lua`
        and `fetch_parallel` of `ollama.lua` ([ai-macos-api](docs/plans/mutation-lots/ai-macos-api.md); on Linux, the prediction
        engine and the model download ([ai-linux](docs/plans/mutation-lots/ai-linux.md)).
  - [ ] **macOS without its keyboard engine** (maintainer, 2026-12-29): the app starts without remapping and says so, in place
        of exiting. With the lot `entry-points`.
  - [ ] **Seen by `ai-linux`, not repaired:** with the AI off, the grayed rows of the trigger, the display, the
        navigation, Ollama and the number of suggestions give no reason (Linux; the two others not looked at); a
        prompt chosen for one application and the agent's list of excluded applications say nothing when they are
        not saved; Windows was not checked for a reply of a provider that comes twice (repaired on Linux in
        `a02a2915c1`; a test holds that macOS hands each reply over once).
  - [ ] **A damaged personal hotstring file, on real machines** (written on the three systems): the notice that names the
        lines left out, at the start and at a reload, for the personal file and an additional one; the macOS editor on a
        damaged file; on macOS, a programmable output with two pastes, then the clipboard. On the Windows PC, an additional file
        with a section `[[Équipe d'été]]` must load.
  - [ ] **The keyboard on Linux, on a real machine**: unplug and replug a keyboard, and lose events, with « Touches de jeu »
        on and Caps Lock held as a layout modifier; unplug a keyboard while a home row modifier is held on it; open a dialog
        while a taken key is held; use the mouse of the navigation layer after a refused keymap change; hold a game key (J
        as E) with a tap-hold key that must not act while that other key is down.
  - [ ] **The keyboard hooks, seen by the lot `platform-lua`, not repaired**: on
        Linux, a callback that calls `release_remapped()` on a digit's release ends the capture, `atspi_focus_watch` reads on
        after `stop()`, an engine that removes itself inside `process` makes the hook raise, and Caps Lock locked by CapsWord
        stays locked when its capture is retired; on macOS, a failing logger interrupts `fail_queued_batch`.
  - [ ] **Left by `core-windows-fs-text`** (its measure is finished; its 748 equivalents rest on the tests of `core/text` and
        `core/fs` alone, so one run with every test is left): on Windows, index the hotstrings that follow a NUL in a damaged
        file; drop the kept snapshot of `config.toml` under every spelling of its path; refuse clearly a multi-line TOML text
        that ends with a backslash and spaces. On the Windows PC, `_TOML_ReapStaleTemps("name.toml", 0)` must leave an
        abandoned `\name.toml.4294967295-1.tmp` at the root of the drive.
  - [ ] **The layout editor, seen and not repaired** ([page](docs/plans/mutation-lots/web-layout-editor.md)): decide what the
        preview types for a key set for one system alone under « Every OS »; suggest a modifier the drivers can see instead
        of ScrollLock; name the Win/Cmd key on the website (it says « MetaLeft »); keep « Magic key » chosen after « Create
        the table », and the text typed and not applied over a redraw.
  - [ ] **The layout editor, in a real browser with a screen reader**: the focus stays after Undo, Redo, « Save this
        version », « Restore » and the up and down arrows under the board; a repeat and a magic key are said by their name.
  - [ ] **The menu, on the Windows PC**: the touchpad row on a precision touchpad (a click configures it, a refusal shows its
        dialog); a complete published tray: every row opens, the languages complete after the start, a toggle made during a
        pause shows at once.
  - [ ] **Rewrite `apps/ergoptia/src/windows/menu/ui/README.md`**: it names files that are gone and says the menu is rebuilt
        at every click.
  - [ ] **The hotstrings, on a real Linux**: with `config.toml` read-only and an old per-category delay to move, the daemon
        starts and announces no move; a comment of the personal file survives a save from the editor.
  - [ ] **The start of the drivers, on real machines**: the trials listed in
        [entry-points](docs/plans/mutation-lots/entry-points.md) (a pause in the second after a Windows start; a Mac start with
        the tap-hold defaults renamed).
  - [ ] **Judge three Windows keyboard files again** once the lot `ai-windows-engine` is joined, which changes them:
        `combinations.ahk`, `constants.ahk` and `nav_layer_helpers.ahk`.
  - [ ] **Windows, on a real PC:** make the uninstall question fail, then click « Uninstall » again: it comes back;
        make the take-over question fail during a boot: the next boot asks again; run
        `test_bundle_workspace_sweep.ahk` with each of the four linked-folder changes of `bundle.ahk` its page lists: it
        turns red (Wine never reports a link).
  - [ ] **Windows `platform`, on a real PC:** a text in an old code page (`native_text.ahk`, `lpDefaultChar`), what
        `GetFileInformationByHandleEx` and `GetMenuStringW` answer (their listed equivalents were judged under Wine), and
        the page background on a Windows older than 19041.
  - [ ] **The wrap row of the macOS shortcuts menu, on a real Mac:** « Taper un symbole encadre la sélection » reads as
        before, its tick follows a click and the notification names it.
  - [ ] **Two diagnostic tools, on a real Windows PC:** `notepad-callers.ps1 -Interactive` on the real Notepad, and
        `ahk-line-sampler.ahk` in front of a running test suite.
  - [ ] **The settings put back with an older version, on a real Windows** ([page](docs/plans/mutation-lots/updater-windows-b.md)):
        install another version from the Versions window, change a setting, restore: the former settings return and the
        replaced ones are in a `pre-restore` backup. Again with `config.toml` held open by another program: the restore says it
        failed and names the folder of the replaced settings.
  - [ ] **The shared Windows interface, on a real Windows** ([page](docs/plans/mutation-lots/core-windows-ui.md)): the text
        conversion Wine accepts and Windows refuses (`native_text`), the page background before Windows build 19041, and
        `test_notice_banner_window.ahk` and `test_choice_question.ahk` on a screen at 125 %.
  - [ ] **The Windows menu, on a real Windows** ([page](docs/plans/mutation-lots/menu-windows-engine.md)): grayed rows, their
        reasons and the ticks in both themes; submenus that fill while the menu is open.
  - [ ] **The Go helpers, on a real Windows and a real Mac**: run `tools/mutation/modules/go.mutation.json` there; 246
        mutants of files built for those systems only (`run_windows`, `sspi_windows`, `network_bootstrap_unsupported`,
        `gssapi_stub`, `run_other`, `worker_darwin`) could not be judged on Linux.
  - [ ] **The statistics, on a real Mac**: the 17 steps of [metrics-macos](docs/plans/mutation-lots/metrics-macos.md), « To
        try on a real Mac » (steps 12 to 17 try the repair of a history file and the purge question).
  - [ ] **The statistics of macOS, seen and not repaired**: the assertions of `test_stop.lua` « defers notification… » sit in
        a protected callback and cannot fail; the game subcategories are not translated.
  - [ ] **The statistics reader, on a real Windows**: an empty volume mounted as the `by_device` folder (empty store, no error);
        a network folder lost while its ledgers are listed (refused, the last good dashboard stays); two dashboards opened at
        once over a store larger than 32 MiB without a saved image (the second waits, then shows it).
  - [ ] **`test_klr_ledger_listing_failure.ahk`**: open the handle before the rights are taken away, so that the fixture can put
        them back under Wine, then drop its three entries of `ahk-wine-ledger.json`.
  - [ ] **`test_clipboard_clear_receipt_owner.ahk` is sometimes red** in the full Wine suite and green alone: find why.
  - [ ] **Structure tools:** read the tree names from the manifest (`restructure-final.md` 5.1b, point 2); point 1 is done
        for the 2026-11 migration.
  - [ ] **Broad equivalents to judge again:** an entry without `occurrence` accepts every mutant that looks
        alike and can hide a survivor behind 100 %. Take them out, run the files they name, write back one
        mutant per entry ([method](docs/plans/mutation-lots/README.md); `tools/mutation/broad-equivalents.cjs`
        lists them, branch `mutation/tools-equivalents-check`). Configuration, entries/mutants named:
        ai-windows-engine 276/904, core-windows 167/707, ai-windows-ui 112/572, diagnostics 105/379,
        hotstrings-linux 84/315, hotstrings-linux-daemon 32/294, settings-windows 48/251, settings 60/218,
        hotstrings-common 65/177, hotstrings-linux-ui 48/166, layouts 53/160, menu-windows 14/147, menu
        49/130, metrics-windows 49/127, metrics-common 45/125, tools-codegen 49/113, python-drivers 9/85,
        python-ai 19/80, tools-ci 36/79, linux-install 17/72, layouts-windows 22/58, tap-hold 13/36,
        keyboard-lua 15/34, tools-lint 16/32, tools-build-python-b 15/30, tools-lib-a-l 13/28, keyboard-linux
        9/22, diagnostics-windows 5/17, keyviz 7/16, tools-lib-m-z 4/8, go 2/4, tools-lib-m-z-menu 1/2. A `<`
        turned into `<=` in a `table.sort` comparator is not equivalent because two keys never match: the sort
        compares an element with itself.
- [ ] **Decided on 29 December, done with the campaign:** an update asked during a pause is accepted everywhere;
      a lock or a sleep releases a home row modifier; macOS starts without remapping
      when the keyboard engine does not load.
- [ ] **Coverage at 100 %,** with the same orchestrator.

## After 2.0

Not now. Decision and shape:
[maintainer decisions](docs/memory/maintainer-decisions.md#20-keeps-native-code-30-moves-the-engines-to-one-rust-core-2026-12-27).
Plan: `docs/plans/shared-core.md` (branch `shared-core-study`), [hotstrings](docs/plans/core-hotstrings.md),
[tap-hold](docs/plans/core-tap-hold.md), [layouts](docs/plans/shared-core-layouts.md).

- [ ] **Engines in one Rust core,** in this order. The tested prototypes go under
      `packages/core/ergopti-core/src/common/`; each passes every shared case on a system before the copy there is
      deleted.
  - [ ] **Sums:** replace `Sum.java`, `Sum.swift` and the three ports of the computers; the emulator of the site
        through WebAssembly.
  - [ ] **Word engine,** then the reader of `next_word.bin`, mixed half and half with the counts, with its own
        download per language.
  - [ ] **Hotstrings** with typography, CapsWord, dates and personal information (branch `core-hotstrings`,
        `2dbb8cce`; 0.33 µs a key against 4.7 µs in Lua), then on both phones.
  - [ ] **Tap-hold** with home row, tap dance and one-shot keys (branch `core-tap-hold`). Karabiner keeps executing it
        on macOS, its rules generated from the core.
  - [ ] **Clipboard, emoji search and glide** (branch `core-clipboard`): replay `history_vectors.json`,
        `emoji_search_vectors.json` and `glide_vectors.json`. Clipboard patterns need lookbehind, a backreference and
        a named group: `fancy-regex` for the match and `regex` for a superset that finds where it can start took 4.6
        µs a text against 16.4 µs in Java. Convert Java's ASCII `\d` and `\w` first. No copied text in a log, a panic
        message or a cache.
  - [ ] **Layout formats and key mapping** (branch `core-layouts`, `tools/prototypes/shared-core/layouts`): casing,
        the phones' reading, the canonical `.keylayout` reader, emulation, then the writers. Casing tables come from
        `codegen-unicode-case.cjs`, never from the Rust toolchain.
- [ ] **The core in each application:** the NDK build in the APK (three ABIs, size measured with the maintainer), a
      static library in the iOS keyboard, LuaJIT FFI on Linux, a universal signed Lua module on macOS, DllCall on
      Windows merged into the existing native DLL. Panics are caught at every exported function: the crate builds with
      `panic = "abort"` today. Before relying on it: the unsigned DLL on the maintainer's PC (antivirus), the module
      on a real Mac.
- [ ] **3.0, everything in Rust, decided system by system on measures:** first a study of the Windows and Linux shells
      with one small prototype each. Java and Swift stay as thin entries on the phones.
- [ ] **Legacy Linux updater probes:** `tools/build/add-linux-legacy-update-probes.sh`, its call,
      `test-linux-legacy-update-probes.cjs` and the helpers of `tools/test/fixtures/linux-pre-move-ownership` let
      v1.0.9 and older update themselves. The Linux packages keep the folder name `_shared`, which the updaters of
      v1.0.10 to v1.2.0 require; it becomes `common` there too, and the probes go, once a release after 2.0.0 has been
      out for one full release cycle.
- [ ] **Ergoptia rename, macOS:** retire the `ErgoptiPlus.app.*` aliases, switch the appcast to `Ergoptia.app.tar.xz`
      and drop `macos_former` once two stable releases after 1.2.0 are out and 2027-02-12 has passed; 2.0.0 keeps
      them.
- [ ] **Item 31, owned Karabiner runtime** ([ADR 011](apps/ergoptia/docs/adr/011-owned-karabiner-runtime.md)): after
      the maintainer's pass (`owned_runtime_wp9`), delete the shared mode and set the three macOS `follow_up` rows of
      `owned_runtimes.json` to done.
- [ ] **The open screen of a foldable iPhone, from edge to edge:** build the iOS app with the iOS 27.1 SDK once the build
      machine has it. With the SDK of iOS 26, [Apple](https://developer.apple.com/iphone-duo/prepare/) shows an app in
      the middle of that screen. Then see whether its fold areas (`reservedRegions`) work in a keyboard, and run the UI
      tests on that simulator.
- [ ] **The other Windows tests that read source.**
- [ ] **Unused exports of the Windows navigation DLL:** `ErgoptiNav_PeekTerminalRoute` and the seven
      `ErgoptiNav_*TerminalOutput*` functions have no caller in the driver. Drop them, with `terminal_output_plan.c`, at
      the next rebuild of the DLL; until then its loader still requires them.
- [ ] **A web translation platform** (Weblate, for instance), on an account the maintainer opens; its pull requests
      pass the same locale gates.
- [ ] **Compiled-module cache on macOS,** to drop if a Mac measures less than 100 ms on its « Boot stage requires »
      lines. It also needs an authenticated cache, since Lua does not verify bytecode and any program of the user can
      write the folder.
- [ ] **Stickers with any background** cost too much on Android today, and nothing in size on iOS 17:
      [study](packages/features/touch-keyboard/docs/stickers.md). Look again if Android offers the cut itself.

## Maintainer decisions pending

Each names the default kept meanwhile; an answer moves into the item or into
[maintainer decisions](docs/memory/maintainer-decisions.md). Numbers are stable.

- [ ] **109. One-shot modifiers of the home row:** they take the left hand of the navigation layer by default. Kept
      meanwhile.
- [ ] **110. A Tap-Holds delay with a fraction of a millisecond** (`time_activation_seconds = 0.3005`): rounded to 301
      ms on the three systems, the file left as written. The other option is to refuse it on the three.
- [ ] **114. Owned macOS runtime build:** `remap_runtime_build.py --export-owned` and `--source-controls` always
      refuse, their files never having been tracked. Add the files or remove the modes.
- [ ] **118. Phone extras:** typing statistics, prediction by a model on the phone, tap-hold and the rest of Ergoptia:
      before or after 2.0.
- [ ] **120. Choices made by an agent and never confirmed:** the workflow entries of 2026-11-25 marked « to review »
      in [maintainer decisions](docs/memory/maintainer-decisions.md), and the three left in section 15 of the
      [analyzer study](packages/analysis/analyzer/docs/layout-analysers/report.md) (left pinky for the ISO key and Z,
      the reference characters, the ease of the left-hand keys). Kept as built.
- [ ] **121. Phone keyboard on Google Play:** publish or not, with or without access to the photos, and our signing
      key given to Google or not ([Publish on Google Play](docs/howto/publish-on-google-play.md)).
- [ ] **122. Keys of the GIF services:** does the application bring its own, or does each user bring one?
- [ ] **123. The iOS keyboard on real devices, free ways first,** with no certificate or key in the repository. TestFlight
      waits for one of them, or for a paid account.
      (a) The `.ipa` anyone signs with a free account (`ios-keyboard.yml`, `what: ipa`): try it on a device with SideStore,
      then Sideloadly, after [the guide](apps/ergoptia/docs/research/ios-try.fr.md).
      (b) Apple's [fee waiver](https://developer.apple.com/support/fee-waiver/) for nonprofit organizations, through the
      Ergodis association (bépo): the maintainer raises it with its board. It takes an officially recognized
      association, a D-U-N-S number, a public site and an e-mail address on the association's domain, a person entitled
      to bind it, and no paid application or in-app purchase. The App Store would show the association as the seller.

## Maintainer's own tasks

- [ ] Say when 2.0.0 goes to `main`.
- [ ] Read the code scanning alerts.
- [ ] Create the PyPI projects of the packages and link them to GitHub trusted publishing. The npm organization
      `ergopti` exists.
- [ ] With 2.0.0, publish the first wave together: `keyviz`, `tap-hold`, `hotstrings-web`, `layouts` and `analyzer`,
      with the steps of [Publish a package](docs/howto/publish-a-package.md#the-first-version-of-a-package). Their
      `private` flags go in one last commit, just before.
- [ ] Propose Ergopti to xkeyboard-config, so that Linux includes it as it does Bépo and Ergo-L. The MIT license
      allows it.
- [ ] Read the terms of GIPHY before publication: is « Powered By GIPHY » in letters enough, or is the official mark
      needed? May each user bring a key? The page refuses to open from the cloud.
- [ ] Reread what is said of password fields in the store texts (`apps/ergoptia/store/google-play`), on the site and
      in the privacy page of the application, then check the data-safety form of Google Play against them.
- [ ] Confirm on data.inpi.fr that the patent FR2966945 (8pen) has lapsed: Google Patents says 2023-06-06, and the
      loops around a circle rely on it.
- [ ] Find people who write in Morse, in braille or with one button to try them (`Morse.java`, `Braille.java`,
      `Scan.java`): the pauses, the step of the light and TalkBack above all; the timings are guesses.
