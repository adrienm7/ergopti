<!-- TODO.md -->

# ErgoptiPlus continuation checklist

Open work only. Latest stable: [v1.2.0](https://github.com/adrienm7/ergopti/releases/tag/v1.2.0). Conventions and
tags: [workflow and verification memory](docs/memory/workflow-and-verification.md#project-todo-checklist-conventions).
Finished items and their history stay in Git: `git show e20edbf92b:TODO.md` is the long form before the 2026-11-17
pruning.

This file lists features and fixes. The checks only real hardware can answer are in
[TODO-tests-macos.md](TODO-tests-macos.md), [TODO-tests-windows.md](TODO-tests-windows.md) and
[TODO-tests-linux.md](TODO-tests-linux.md).

## Maintainer's requests in progress (read first; orchestrator, 2026-12-28)

Every request of the maintainer goes here at once and leaves once done, so that work can resume from this list alone. The same list is kept, updated sooner, in `orchestrator-todo.md` on the branch `coordination`.

### Requests of the maintainer, not done yet

- [ ] Feature freeze until the prerelease (decided 28 Dec 09:10): sessions only finish, repair, merge.
- [ ] Land batch-2 on dev (local b30 `batch2` df79d11ae4; waits for the Lua port of corrector-2's rules on `corrector-computers`, then its push hook ~1 h). Contains: keyboard-more-4-b1 (lambda fix), batch-1 (clips-2, reviews-2, loops, roadmap, corrector-2 model, 7 mutation lots, parity-to-phones, ci-green-21, corrector-computers), speed-2-b1, settings-2-b1, ios-comfort-2-b2, core-clipboard, core-layouts, core-tap-hold, core-hotstrings, parity-to-computers, restructure-final part 1, dev 726a445b87, ci-green-25, ci-green-23-shrink, APK budget 1,065,632.
- [ ] Then land on dev, merged onto batch-2: keyboard-feel-2 (b1d44ee268 local / 8a3cada2d6), keyboard-hardware-3-b2 (from 267806746c), features-documented-b2 (from ed9348f0e1), site-final (9385d9c54f + privacy commit; cherry-pick a3f3d30b48 6e54acf58e c017b57a7b b68d91cf09 + privacy, skip 9385d9c54f), keyboard-bar-yields (option B), restructure-final parts 2–4 (a665417b59), shared-core-study d14b99e225 (re-init 3 ratchets on the tip), corrector-computers 1224012b4a+ (rebased: duplicates of 456727485c/cf7ea257ad in batch).
- [ ] dev CI green → prerelease v2.0.0-dev.1. Open blockers: Windows « g » key lost in keymap-gestures (CI session); Mac capacity. Maintainer's yes: one rerun of a Mac job failed only on a GitHub download when it is the last red.
- [ ] Paste TODO.md's night section (/tmp/w/todo-section.md content, 132+ lines) into TODO.md with the landing.
- [ ] Then, alone in the repository: `_shared` → `common` rename and the rest of the restructuring (restructure-final session; blockers in docs/plans/restructure-final.md §5), one more green CI → second prerelease.
- [ ] Keep every restructuring script (rename tool generalized to move any folder, keep rules as data, test on planted trees, documented, never deleted).
- [ ] No repository path written in code: every path from manifest/paths.json, one reader per language, repo-path-literals ratchet to 0 then a hard gate.
- [ ] Archive each session once its work is on dev; at the end only main, dev, gh-pages, sparkle-appcasts, coordination branches remain (delete only branches checked as landed).
- [ ] Keep this list and TODO.md up to date: every request of the maintainer goes in, every done item goes out.

### Decisions of the maintainer (28 Dec 08:50)

Mac rerun on download failure: yes. Geometry floor site-en/de 276 → 272: yes. APK budget « whole file » 1,065,632: yes. Android bar: option B (« Laisser mon texte tranquille » gives way when room is short). Privacy text of the phone keyboard: approved (per the site session).

### Open sessions (8)

CI, restructure-final, corrector-computers, site, keyboard-more (bar B), keyboard-feel, keyboard-hardware, self-doc.

## Left after the night of 27 to 28 December (orchestrator)

### Phone keyboard: Android (clipboard, reviews, 0.50.0, feel, speed, settings, hardware)

- [ ] **Copies, what is left:** choose several pictures together, as texts are (`ClipPage.choose` takes texts only: giving several pictures to a field can stop halfway); dates in words beyond French and English (`parts` of `packages/services/clipboard/catalog/common/clipboard.json`: the other five languages were not written).
- [ ] **Stickers with any background:** `Sticker.java` removes a plain background only; telling a subject from a landscape takes a model of tens of megabytes, too heavy for the APK. Look again if Android offers one of its own.
- [ ] **Texts to reread by the maintainer:** what is said of password fields changed in the store (`apps/ergoptia/src/android/store`), on the site (`phone.privacy.kept.copied`, `phone.help.items.passwords`) and in the privacy page of the app; check the data-safety form of Google Play against them.
- [ ] **Coverage and budgets of the Android keyboard:** raise `tests/coverage.json` and tighten `tests/budgets.json` once every keyboard branch is on dev (`npm run test:android -- --raise`); the APK weighs 908 KiB for a budget of 1,280.
- [ ] **Clipboard rules in the shared core:** rules in Rust, storage, encryption, pictures and pages in Android; before it replaces the Java, measure the APK and a key, and replay the existing tests unchanged.
- [ ] **Medium.** Phone features table: rows in `phone_parity.toml` for the space before « ? ! : ; » by language, correction by language, country spelling, a letter erased twice, « Masquer les gros mots ». Each row needs its evidence. (S)
- [ ] **Medium.** Describe the settings of the keyboard reviews in `packages/features/touch-keyboard/user-features.json` (`wrap*`, `quiet`, `lettersBack`, `enterSign`, `listCase`, `unitSpace`, `frenchSpace`, `copyDrops`, `trustSlow`, `hotCode`, `glideBack`, `floatSolid`, `heldByUse`, `backGap`, `languageCue`, `appColor`, `wordsMild`, `wordsWhole`, `wordsFix_*`, `wordsEnglish`, `wordsFrench`, `wordsGerman`), with their English texts. (M)
- [ ] **Low.** Canadian English spelling (« colour » with « realize ») has no list in `context.toml`: `en-CA` writes as the dictionary, American. (engine; S)
- [ ] **Low.** Reviews of Reddit, XDA and Android Authority are missing from `keyboard-reviews.md`: the sites and their archived pages could not be read from the cloud. (S)
- [ ] **Low.** The new Android settings were tried in simulated tests only, never on a real phone: app color, TalkBack actions of a key, empty space before Backspace. (S)
- [ ] Android keyboard: the page made anew by a turn with the THREE-BUTTON bar still hides the keyboard on Android 34 (34-remade red; a touch in the field brings it back; same in 0.49.0).
- [ ] Android emulator: the comparison tool of the real-applications step ran out of its 12 minutes on Android 34 and 36 and left its page over the others; prove those steps again.
- [ ] Rust hotstrings: the tested Rust is in tools/prototypes/shared-core/core-hotstrings (branch core-hotstrings 2dbb8cce); move it into packages/core/ergopti-core.

- [ ] **Emulated Android 14:** a page made anew by a turn keeps its keyboard 5 or 6 times of 8 (`tools/compare-keyboards.cjs`; Google's 8 of 8). It was 8 of 8 on `keyboard-more-4` and fell once the branches were joined: look for a question to the page, or slow work, added to the opening (`Clavier.onStartInputView`, `turning`, `turned`).
- [ ] DONE, remove from TODO.md (Android): Backspace by words and its slide; dictation (spaces, pauses, signs); keys of site and address fields; vibration and volume of the sounds; TalkBack long press.
- [ ] **High.** Try on real phones what no test can feel: strength and length of the vibration, the five sets of sounds, the size of a palm, TalkBack exploring and its long press, switch access. (Android; S)
- [ ] **Medium.** Dictation: hear on phones whether the engine beeps at each pause, and use one long session (`EXTRA_SEGMENTED_SESSION`, Android 13) where it does. (Android; M)
- [ ] **Low.** Correction for a walk: an option, off at first. Turn it on, or follow the sway of the steps, only with touches recorded during real walks. (Android; L)
- [ ] **Low.** TalkBack: Bluetooth music headphones do not lift the mask of a password, since Android does not tell them from a speaker. (Android; S)
- [ ] **Medium.** Backspace held by words and its slide, keys of site and address fields, wider aim during a walk. (iOS; M)
- [ ] **Low.** Draw the pictures of the site again: the small texts of the keys changed shade for AAA (`npm run pictures:android`). (site; S)
- [ ] Android keyboard: shorten the first opening after an install. On an emulated Android 14 the window takes 51 of 123 ms of the main thread and the languages 14 ms; try to start the network watch of the languages after the first drawing.
- [ ] Android keyboard: shorten the preparation of the words after an install (0.6 to 0.8 s on an emulator, on another thread).
- [ ] Android keyboard: measure on a real phone the opening, the frames and the memory given back; the emulator gives back only about 0.1 to 0.6 MiB with the usual settings.
- [ ] Android keyboard: make the names of the emojis smaller in the APK (175 KiB as packed) and build their page with fewer objects.
- [ ] Android system tests: find why "remade" fails on Android 14 to 16 in `type-on-systems.cjs`; one untested idea is to wait until the turned keyboard is shown before the first look in `measure()`.
- [ ] iOS keyboard: ready-made themes, a theme for the dark mode, sharing a theme as text, key shapes and key motion, which Android has. (iOS; M)
- [ ] **High.** The settings of the Android keyboard, tried on a real phone: a row of the bar dragged by its handle, the same moves with TalkBack, the search, the field to try with the keyboard open, and the sizes of an unfolded screen on a foldable, folded, unfolded and turned. Only Robolectric has seen them. (Android; S)
- [ ] **Medium.** The first draw after the process starts: one sample gave 117 ms against 67 ms before the settings work, with 0.6 % more bytes. Measure it several times on a phone. (Android; S)
- [ ] **Low.** The settings pages of the iOS keyboard: search, « Plus de réglages » (`more` in pages.json), profiles, the page of the learned words, long press key by key, sizes of a wide screen on an iPad. (iOS; L)
- [ ] **Medium.** Android physical keyboard: try it on a real Bluetooth keyboard, a folding case and an Apple ISO one. Everything so far was typed by unit tests and emulated phones. (Android; S)
- [ ] **Medium.** Android physical keyboard: run the emulator workflow once more and check that the three "home row" lines are green on Android 14 to 16. They came out in capitals because the test left Caps Lock on; the order was changed since. (Android; S)
- [ ] **Low.** Android physical keyboard: read the defaults of its settings from `Shared.Defaults` (Clavier, HomeKeys, Physical, Reglages, Roles) once shared-core-study is on dev. (Android; S)
- [ ] **Low.** Emulator test: the hotstring line of the hardware keyboard needed a second try once on Android 8 (« jrr » for « bonjour »); find out why. (Android; S)
- [ ] **Low.** Android physical keyboard: bind actions to Ctrl or Alt with a key, and to two modifiers together, as on the computers; the keyboard already hears them. (Android; M)
- [ ] **Low.** iOS and a physical keyboard: measure on a real iPad whether our keyboard can stay on the screen beside it, and which French layouts Apple offers (`docs/research/ios-keyboard.md`, part 6). (iOS; S)
- [ ] **Boards of big keys: try them on a real phone.** Slides, chords, letters drawn with a finger and loops around a circle, one hour each; note the missed gestures and whether the lengths suit (`bigSlide` 28 %, `penPause` 600 ms, `loopRest` 30 %). Figures in `packages/features/touch-keyboard/docs/boards.md` and `ways.md` come from a model.
- [ ] **Morse, braille and one button: have them tried by people who write that way.** `Morse.java`, `Braille.java`, `Scan.java` in `apps/ergoptia/src/android/src/keyboard/`; ask above all about the pauses, the step of the light and TalkBack; the timings are guesses.
- [ ] **Keys of several letters: order the words with the sentence before.** `Guess.java` takes the order of `KeySearch.java`; try `WordEngine.rank(context, candidates, count)` and keep it only if `MeasureKeys.java` finds more first words (today 93.2 % French and 94.6 % English on nine keys, 95.3 % and 96.9 % on twelve).
- [ ] **Drawn letters: measure them with the words of the phone.** `Pen.java` weighs the drawing with the letters likely there; only two letters of context were measured (94.2 % in French). `train-pen.cjs` takes the UJI Pen Characters 2 file (CC BY 4.0), not in the repository.
- [ ] **Braille: contracted French and the English code.** `packages/features/touch-keyboard/catalog/common/braille.json` has the uncontracted French code only; contracted braille needs rules on whole words.
- [ ] **Boards of big keys on iOS.** The boards are data in `packages/features/touch-keyboard/catalog/common/boards/`; `apps/ergoptia/src/ios` does not read them yet.
- [ ] **Confirm on data.inpi.fr that the patent FR2966945 (8pen) has lapsed.** Google Patents shows it lapsed on 2023-06-06; the loops around a circle rely on it; the register refuses automated reading.

### Phone keyboard: iOS

- [ ] **iOS keyboard on a real iPhone.** Only the simulators have typed so far. Check typing, glides, vibration, full access with the copied texts, the names of the contacts, and the memory of the extension with two languages. (`apps/ergoptia/src/ios/README.md`; iOS; M)
- [ ] **TestFlight for the iOS keyboard.** A workflow that signs and sends it, once the maintainer has a paid Apple account. No certificate or key in the repository. (iOS; M)
- [ ] **Boards of big keys on iOS,** with Morse, braille, letters drawn with a finger and scanning. Their settings name Android alone in `pages.json` and their layouts are left out of the iOS list. (iOS; L)
- [ ] **Hide the coarse words on iOS** (`wordsMild`). Left: carry `never_suggested.txt` of each language, hold a word back by language as Java's `setCoarse` does (a word usual in another language of the user stays), let a letter held too long pass, and add the row of settings. (iOS; S)
- [ ] **Hotstrings and words of iOS from the shared core.** No new engine logic in Swift: dates, CapsWord, typography and abbreviations come from the core (branch `core-hotstrings`, C header `ergopti_hotstrings.h`); iOS adds only the settings and the path of a key. (iOS; L)
- [ ] **What the settings of iOS leave for later:** `[skipped.later]` in `apps/ergoptia/src/ios/data/settings.toml` is the list (aims, the selected text, the margins of the offers, the button of the tools). (iOS; M)
- [ ] **One row for « correct the last word before sending ».** Once the shared pages have `correctSend`, keep the id alone in the iOS settings. (Android, iOS; S)
- [ ] **What the user guide says of iOS:** remove « planned » in `user-features.json` where iOS now has the feature, and name `nameContacts` and `starSpace` in the covers (`npm run test:user-features` lists them). (iOS; S)
- [ ] iOS keyboard: run `ios-keyboard.yml` on a Mac and look at every picture; nothing written on December 27 in the evening was seen on a simulator.
- [ ] iOS keyboard: try vibration, reading aloud, copied pictures and private copies on a real iPhone.
- [ ] iOS keyboard: measure opening time, key to letter and memory in a release build, with a picture behind the keys too.
- [ ] iOS keyboard: names and order of the saved texts, dates, CapsWord, changes of a selection, learned finger places, boards of big keys, German, Spanish, Italian, Portuguese and Dutch.
- [ ] iOS keyboard: give the parity table (`phone_parity.toml`) the evidence of its iOS cells.
- [ ] iOS keyboard: the shared settings of keyboard-more-4 it lacks (list under `[skipped.later]` of its settings.toml). (iOS; M)

### Corrector and words

- [ ] **Train the next-word model for the seven languages** (`packages/features/dictionary`, `tools/build/train-next-word.py`, 14,000 steps, about 80 minutes a language on 4 free cores) and commit `next_word.bin` and `next_word.json` beside each `context.txt`. Only French was studied (mixed with the counts: first 23.7 % against 22.1 %, in three 37.3 % against 35.6 %).
- [ ] **Read `next_word.bin` in the shared Rust core** and mix it half and half with the counts, with its own download per language, on by default (format in `packages/features/dictionary/docs/next-word-model.md`); waits for the word engine's move to the core.
- [ ] **Port the engine changes since 9eae6bbc59 to Swift and Lua** (setCoarse, languageOf, agreement in a group, space-bar stray, stray from the letter's own key, accent_brief_alone_margin).
- [ ] **Agreement in a group of words in German, Italian and Dutch** (`context.toml`, `agreed_*`): their articles mark gender and case, which this list does not hold.
- [ ] **« les voiture son rouge » in one go** (two mistakes together) is not corrected; each alone is.
- [ ] Coarse words stay out of the counts of `context.txt` by the maintainer's choice: offered while typed and corrected, never predicted as the next word.
- [ ] Windows: let words_host.c serve a named pipe (`--pipe <name>`, duplex, first instance, reject remote clients) and read the downloaded words from a second root, `words-xx-<hex>.gz` unpacked by data/inflate.lua. ShellRunner gives a running child no stdin and ignores OnChunk.
- [ ] Windows: commit vendor/words_host.exe and words_host.json from the CI build of the current words_host.c. List them in tools/build/windows_bundle_manifest.json through manifest/paths.json templates (build_static_bundle.py and its JS readers expand them), so the product-name baseline does not grow.
- [ ] Windows: write the AutoHotkey client of the words host. Download the word files with a SHA-256 check into the local app data folder. Make the correction at Space asynchronous: apply it only if nothing was typed since. Add completion, learning and Backspace keep, as on Linux and macOS.
- [ ] Menus on the three computers: add rows with the phone's ids and defaults: correct (auto/offer/off, auto), wordsBold (quiet/normal/eager, normal), learn (on), learnTimes (2), learnNext (on), plus « Corriger le dernier mot avant l'envoi » (on) and « Masquer les gros mots » (off). For now [words] strength in constants.toml stands in for wordsBold.
- [ ] Computers: correct the last word when Enter or the app's send shortcut sends, and give it back on the Backspace that follows, as on the phone.
- [ ] Computers: port the phone's rule changes on branch corrector-2 since the port (d6bba17353, 001eed83e8, 0f2f1097af: agreement in a group, space-bar stray from the letter's own key, setCoarse, languageOf, accent_brief_alone_margin), plus the context homophones as their shared cases land. Then rerun test:word-context.
- [ ] macOS: give word_owner the keys of the active input source. Map the .keylayout to word_keyboards.json; for now no key counts as a neighbor. Linux knows only the layout it emulates; map the system layout too.
- [ ] Performance: bring the Lua 5.4 two-mistake (Distant) correction under 2 ms at p99. It is about 4–4.7 ms warm today, and LuaJIT is 0.75 ms.
- [ ] Retire the old desktop dictionary engine (\_shared/dictionary/engine/init.lua and Windows dictionary.ahk) once releases publish the word files and the new engine answers on all three computers.
- [ ] Docs: write in the dictionary design page that the Lua port is the computers' engine for 2.0, and that the Rust core replaces Lua, Java and Swift later by passing the same shared vectors.

### Parity between phones and computers

- [ ] **Phones: iOS dates (td★, dt★, date★) and CapsWord** from touch-keyboard `dates.json` and `caps_word.json`, through core-hotstrings (no Swift copy); then set the iOS cells in `phone_parity.toml`.
- [ ] **Phones: typography while typing** (apostrophe, guillemets, no-break spaces, ellipsis, dashes), through core-hotstrings, then the Android and iOS adapters.
- [ ] **Phones: personal information hotstrings** (@-tags and phone, SSN, IBAN prefixes), through core-hotstrings; the data stays on the device.
- [ ] **Phones: typing statistics** (words per minute, keys, errors) in private files, and words per minute in the bar.
- [ ] **Phones: local AI prediction** (llama.cpp on Android; a small model on iOS with full access).
- [ ] **Android actions with a parameter:** open an app or a link, run a workflow, wrap in parentheses, select a line, Page Up/Down, Ctrl F, paragraph moves.
- [ ] **Android: read CapsWord's default from `Shared.Defaults.CAPS_WORD`** instead of `getBoolean(CAPS_WORD, true)` once `shared-core-study` is on dev.
- [ ] **Parity table, phone → computers rows:** clipboard, emoji, GIF, sums, dictation, read aloud… in `phone_features` of `phone_parity.toml`.
- [ ] Emoji picker on the computers: the shared page \_shared/ui/emoji_picker, its emoji module (touch-keyboard src/common/emoji_catalogue.js) and its data generator were built on 27 December and passed their own checks (Playwright 9/9, geometry, contrast) but were not kept on GitHub (rebuild them); write the Windows, macOS and Linux hosts of bridge emoji_picker_bridge (ready, pick, tone, close; 24 recent emojis and the default tone in the state file) and the action emoji_picker, then ship them together.
- [ ] Clipboard history on the computers (Windows, macOS, Linux), the phone keyboards' history brought over (maintainer decisions of 2026-12-27): on by default, copied pictures kept, every limit of packages/services/clipboard/catalog/common/clipboard.json configurable with the space used shown, pins, search, the parts of a copy offered alone (link, e-mail, code, telephone, date, amount: ClipParts.java), links pasted without their trackers (ClipLinks.java), several copies pasted together with a join. The rules live in the shared Rust core (core-clipboard); each driver adds only adapters: 1. watch the clipboard (Windows AddClipboardFormatListener, skipping ExcludeClipboardContentFromMonitorProcessing and CanIncludeInClipboardHistory=0; macOS NSPasteboard changeCount from an owned timer; Linux wl-paste --watch on Wayland, XFixes on X11), never recording a copy one of Ergoptia's own clipboard borrowers made; 2. sensitive copies (org.nspasteboard.ConcealedType, x-kde-passwordManagerHint=secret, a private window, a password field) kept 1 h in clear in memory, encrypted at rest (DPAPI, Keychain, secret-tool), never in backups nor logs, removed on time, a « Tout oublier maintenant » button; 3. one shared page \_shared/ui/clipboard_history on the three WebView hosts, keyboard operable, WCAG 2.2 AAA, nothing shown while the session is locked, a pick pastes into the window the user came from and records no new copy; 4. the parts and trackers replayed from PartsTest.java's tables as shared vectors; 5. a shortcut action « Historique du presse-papiers » and the menu rows for each limit.
- [ ] Other phone → computer gaps, not started: GIF/memes search (network, opt-in, user key: Web.java), suggestions bar / learned-words page (shared learned.lua exists, unwired), dictation, « laisse mon texte tranquille » button (computers have pause/per-app), phone_features rows in phone_parity.toml once parity-to-phones is on dev. One-handed modes: not possible (no touch layout on a computer).

### Shared Rust core

- [ ] Pack the shared Rust core into the Android app: build packages/core/ergopti-core with the NDK (jni feature) in apps/ergoptia/src/android/tools/build-apk.cjs, ship lib/<abi>/ for arm64-v8a, armeabi-v7a and x86_64, measure the APK size with the maintainer, then replace Sum.java with SumCore and run test:android on CI.
- [ ] Link the shared Rust core into the iOS keyboard as a static library (aarch64-apple-ios and simulator slices) with a Swift wrapper, then replace Sum.swift; needs Xcode on the macOS runner.
- [ ] Replace the computers' sums port of parity-to-computers with the core's adapters (src/linux LuaJIT FFI, src/macos Lua 5.4 module built universal and signed for Hammerspoon, src/windows DllCall), and keep typed_sum_vectors.json as the one case file, replayed by cargo test and by each adapter.
- [ ] Wire the site's emulator to the core's WebAssembly adapter (packages/core/ergopti-core/src/web/index.mjs) for the sums.
- [ ] Before relying on the core on Windows and macOS: try the unsigned DLL on the maintainer's PC (antivirus) and the Lua C module on a real Mac (arm64 and x86_64, hardened runtime), and build the DLL with the MSVC builder, merged into the existing native DLL.
- [ ] Write the core's conventions into docs/plans/shared-core.md and skill shared-first: pure logic only in the core, glue in adapters; catch panics at every exported function and return an error (the crate builds with panic = "abort" today, which must change before engines ship); a time budget per call on the key path; delete a copy only once the Rust module passes all shared cases on that system; 2.0 ships with today's code.
- [ ] Make the 30-day clipboard default one source: pages.json clipDays and clipboard.json usualDays both say 30 (test-site-phone-page.cjs holds them equal today).
- [ ] Give the setting captures one default (Reglages.java reads it as true and as false) and declare captures and last in pages.json.
- [ ] Move the Android reads that copy a default through a Java key constant (getBoolean(PHYSICAL, true), getBoolean(CAPS_WORD, true) on parity-to-phones, the five reads of keyboard-more-2) to Shared.Defaults: test-phone-setting-defaults.cjs sees only literal keys.
- [ ] Move the tested Rust prototypes into the core: tools/prototypes/shared-core/core-tap-hold (branch core-tap-hold), …/core-clipboard (core-clipboard), …/layouts (core-layouts) and the hotstrings crate go under packages/core/ergopti-core/src/common/ (`pub mod <name>;` in src/common/lib.rs, tests in tests/common/unit/ as [[test]] entries), each with its shared vectors passing.
- [ ] **Hotstring engines in one Rust core (after 2.0).** Write the module of `docs/plans/core-hotstrings.md` section 3 into the shared core's crate (casing, matcher, text session, delay, undo and repeat rules, typography, CapsWord policy, C ABI and header), replaying every vector the plan lists. Measured at 0.33 µs per key, against 4.7 µs for the shared Lua engine. The tested Rust is kept in tag `archive/2026-12-27/core-hotstrings-rust` if present.
- [ ] **Then one adapter per system, each deleting its copy** with its whole suite green: Android (JNI), iOS (static library), the site (WebAssembly), Linux (LuaJIT FFI), macOS (Lua C module), Windows (`DllCall`). The phones' `Dates.java` and `CapsWord.java` go with the core's templates and CapsWord policy.
- [ ] **Port the output templates to the core** (`template_vectors.json`, 91 parse and 310 render vectors, the dates of td★, dt★ and date★ among them), then `magic_key`, `automatic_space`, `typed_word`, `caret_word`, the preview's candidates, the language conflicts and the sentence language.
- [ ] **Maintainer decision: the no-break space before « : ; ? ! » after an expansion.** On 27 December the orchestrator chose to type it back, as the web engine does, and to look past it before « ? » and « ! » too. The computers erase it today (HCD-2).
- [ ] **Maintainer decision: one rolling hotstring buffer for every system**: 256 scalars in the shared Lua engine, 500 on macOS.
- [ ] **Fix two divergences in the current copies.** A capital « , . ' » in a trigger fires on the computers only as the layout's no-break-space form, and on the web and the phones only as the sign itself: accept both (162 of the phone oracle's 192,000 cases). The no-break-space forms of a trigger with an inner space are registered on macOS and Linux only.
- [ ] Land the key machines of the Rust core (tools/prototypes/shared-core/core-tap-hold: tap dance, home row, tap-hold, ordered pairs, their C interface and LuaJIT adapters) into packages/core/ergopti-core once the rust-core skeleton is on origin.
- [ ] After 2.0, replace each copy of the key machines by a thin adapter over the core, one system at a time with its whole suite green, and delete the copy in the same branch: Linux (LuaJIT FFI), Windows (the one DLL, hook path within its budget), the site (WebAssembly), Android (JNI, with the keyboard-hardware session).
- [ ] macOS: generate the Karabiner tap-hold, home row and tap-dance rules from the core's description where possible, and replay every shared corpus through the Karabiner simulator against the core in CI, red on any difference.
- [ ] Add a Karabiner simulator replay of the tap-dance corpus: macOS checks its dance rules only one by one today.
- [ ] Bring into the core what only the Linux tap-hold engine has (sticky modifiers, several keyboards sharing one key, the navigation layer's chords and repeat counts, the Copilot chord), each with shared vectors, a doubtful one off by default.
- [ ] Measure each binding's crossing per event against the copy it replaces (LuaJIT measured: 1.0 to 1.2 µs against 3.7 to 4.1 µs for the home row), and the Windows hook path under its budget.
- [ ] Replay tap_hold/key_pairs/owner_vectors.json on Windows (owed in corpus-replay-ledger.json).
- [ ] Clipboard rules in the Rust core (module `clipboard`): read `clipboard.json` once (kinds, parts patterns, trackers everywhere, by site, in paths, redirects up to three deep); give the kind, the parts (codes first, at most `partsMost`, none past `partsUpTo` or when the copy is one part), the cleaned links, and the list operations of `Clips.java` (add with the locked, private and sensitive refusals; a copy made again keeps its pin, name, group, rank and sensitive mark; `bound` by most and heaviest; the end of each copy as `ClipLimits.end`, gone once `now >= end`; remove, clear, restore; a name or a group pins; ranks; search words as `Emoji.split` of name, group, text or « sensible », kind, application, weekday and month; filter by words, application, group and time; groups; secrets). Replay `history_vectors.json` whole and follow its `decisions`.
- [ ] Clipboard patterns: lookbehind, a backreference and the named group « it ». A scratch build used `fancy-regex` for the exact match and the `regex` crate for a superset of each pattern (lookarounds dropped, backreferences widened) to find where a match can start: 4.6 µs per text against 16.4 µs for the Java; the date pattern alone took 12 µs without the superset. Convert Java's ASCII `\d` and `\w` first, and skip a kind whose text lacks what it needs (a digit, « @ », « :// » or « www. », « # »).
- [ ] Emoji search in the core (module `emoji`): the Android ranking of `Emoji.find` (whole words, uses now, usual rank, shortest name, Unicode order), `named`, uses that halve in 14 days with ties in UTF-16 order (at most 100 kept), tones and names with tones; the font's drawable set is an input. Replay `emoji_search_vectors.json`. Scratch build: 340 µs per search against 641 µs for warm Java, once `has(starts)` is tested before `has(wholes)`.
- [ ] Glide in the core (module `glide`): a line-for-line port of `Glide.java` in f32 (hypot and sqrt through f64 as Java does, a stable sort); replay `glide_vectors.json` within its tolerance. Scratch build: 13.6 µs per trace against 23.3 µs.
- [ ] C interface of the three engines: UTF-8 bytes with their length in, caller buffers out (a negative count is the room needed), one handle per history, catalog, word tree or key set; one call for a whole list (`Clips.trim` runs over 10,000 copies at each save); no copied text in a log, a panic message or a cache that outlives the call. JNI against the JNI table as in the sums prototype; measure the APK against `tests/budgets.json` (908 KiB) before any `.so` ships, and agree with keyboard-clips.
- [ ] Adapters, then delete the copies in the same branch, each in one revertible commit with the existing tests unchanged: Android `ClipParts`, `ClipLinks`, `ClipKind`, `ClipLimits` and the rule part of `Clips` and `ClipFilter` (storage, Vault, Sealed, Forget, Typed, pictures and UI stay), the search of `Emoji` and `EmojiUses`, and `Glide`; iOS `Clips.swift`, the search of `Emojis.swift`, `Glide.swift`; the npm `searchEmoji` through WebAssembly (its replay then drops its `differs` marks); the computers' history through LuaJIT FFI, the Lua C module and DllCall (watchers, DPAPI, Keychain, secret-tool and the page stay in the drivers). Hold a save at 3 ms and a search letter at 3 ms with 5,000 copies.
- [ ] Replay the clipboard vectors on Android once keyboard-clips-2 is on dev: a new test file beside `VectorsTest.java` (not in `ClipsTest`), driving `Clips` through the clipboard listener with the story times moved to the test clock.
- [ ] Replay the three vector files on iOS, on the macOS runner.
- [ ] **Layout engines into the Rust core (after 2.0).** Plan: `docs/plans/shared-core-layouts.md` (inventory, vectors, decided differences, order). Port in this order, each with its vectors passing in the core and every adapter, and delete the copies it replaces in the same branch: casing (`upper`, `lower`, `title`, `toggle_*`, `next`), the phones' layout reading (`app_layout_vectors.json`), the canonical .keylayout reader with its resolve helpers and dead-key step, emulation (`decide`, `press`, `release`), then the format writers (keylayout, XKB, Compose, KLC). Measure key path time, startup and library size; nothing slower than the copy it replaces.
- [ ] **Rust casing and phone-layout modules, prototype** (`tools/prototypes/shared-core/layouts`, from branch core-layouts: run `gen.cjs`, then `cargo test`). Both pass every case of `text_case/vectors.json` and `layouts/app_layout_vectors.json`; packed tables (u32 pairs, long mappings apart) cost about 35 KB over the bare 330 KB library. Generate their tables from `codegen-unicode-case.cjs` (a Rust output beside the Lua and AHK ones), never from the Rust toolchain's own Unicode.
- [ ] **Replace Android's `Keylayout.java` by the canonical reader.** On the shared `keylayout/edge_cases.json` fixtures it reads no key from the fixture with every feature, and reads 3 of the 9 files the canonical reader refuses (no layout marked first, an undefined keyMapSet, an unknown modifier token). The phones' conversion then runs on the canonical form.
- [ ] **One casing rule on Android.** `Selected.turned` (the tip strip) capitalizes after an apostrophe, follows the device language and uses the title form; use `Words.recased`, later the core's `next`.
- [ ] **Phones: Shift on a word with the complete Unicode mappings** (straße → STRASSE, final ς), the cursor placed by the core; then empty `phone_differences` in `text_case/vectors.json`.
- [ ] **`layout_formats.js` outside the parity gates:** its own KLC and XKB readers, and an NFC dead-key composition (`composeAccent`, `accentedKeysym`) unlike the .keylayout state machine; give them the shared vectors or route them through the shared readers.
- [ ] **Two finger tables for the same-finger streaks:** `walker.lua` takes the finger from the azerty catalogue, `events.ahk` from a QWERTY virtual-key table (metrics owner).

### Site and user documentation

- [ ] **Phone keyboard, copied pictures on the site:** once the clipboard work is on `dev`, add one line to `phone.privacy.kept` (en and fr): the pictures copied in other applications stay one week, 50 at most, on the phone only, unless the user chooses otherwise; and what is copied in a private window is kept one hour, encrypted. Then `test-site-phone-page.cjs` reads both defaults from `clipboard.json` and `pages.json`.
- [ ] **Phone keyboard, privacy page for Google Play:** the maintainer approves the text, then it goes into `legal/en/privacy.md` and `legal/fr/privacy.md`. It must tell: what is kept on the phone (words, addresses, emojis, copies, touches), the copies marked as private (one hour, encrypted), the passwords typed (off by default), the uses of the Internet (words of the languages and emoji styles from GitHub; GIF search, off by default), and the permissions. Check each sentence against the source first. The draft sent earlier says the contrary on passwords: do not use it.
- [ ] **Phone keyboard, pictures of the site:** `npm run pictures:android` again once the bar no longer cuts its words, then look at the scenes `accents` and `physical`.
- [ ] Phone page of the site: read its feature texts from `packages/features/touch-keyboard/user-features.json` instead of its own copies in `en.json` and `fr.json`, keeping its order, its pictures and every assertion of `test-site-phone-page.cjs`.
- [ ] Home page of the site: take its feature texts from the `user-features.json` files; it still has its own.
- [ ] Feature pages: scan the macOS, Linux and iOS pages for accessibility; only the comparison, Windows and Android pages are scanned.
- [ ] Feature pages: take pictures of the boards of big keys, Morse, braille, drawn letters and one button; these features have none.
- [ ] iOS keyboard: when a branch adds rows to its `settings.toml`, update the state of those features (`npm run test:user-features` names each one).
- [ ] French `llms-full.txt` is 1,959,706 of 2,000,000 bytes: make room again before the next long pages.

### Repository layout that can change again (maintainer, 28 December)

- [ ] Keep every restructuring script: the `_shared` → `common` rename tool, its keep rules and its drill stay in the repository after the rename, generalized into one tool that moves or renames any folder (source and target as arguments, keep rules as data), documented in `tools/maintainer/` and a skill, with a test on planted trees in the suite.
- [ ] No repository path written in code: every path comes from `manifest/paths.json` and its anchors, read by every package and every app through one reader per language (Lua, AutoHotkey, JS, Python, Java, Swift, shell, CI workflows); bring the repo-path-literals ratchet to 0, then make it a hard gate.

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
- [ ] **Phone keyboard on real systems, what is left** (`.github/workflows/android-emulator.yml`, started by hand): an
      emulated Android 16 sometimes misses the Home gesture or a turn of the screen: Google's keyboard fails there too
      (`tools/compare-keyboards.cjs` of the application), so no cause in ours is known. On an emulated Android 14 with three
      buttons, a page made anew by a turn loses its keyboard until its field is touched: Android makes the page anew a second
      time (`34-remade`; with gestures it comes back 8 times of 8).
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
- [ ] **Maintainer's choice, owned macOS runtime build:** `remap_runtime_build.py --export-owned` and
      `--source-controls` always refuse, their files never having been tracked: add the files or remove the modes.
- [ ] **Finish the mutation campaign**: the lots, who does what and the rules are in
      [docs/plans/mutation-lots](docs/plans/mutation-lots/README.md).
  - **Started again on 2026-12-29**, one cloud session per lot. Who holds what, the rules of a session and the branches
    ready for `dev` are on the branch `coordination` (`conversation.md`, `mutation-brief.md`). The finished lots are joined
    on `mutation/integration-6`; each session merges the unfinished branch of its lot itself.
  - Not chased to their last mutant, because these engines move to the Rust core: the hotstring matcher, `tap-hold`,
    `tap-hold-windows`, `layouts-windows`. What they have is joined.
  - [ ] **Two AutoHotkey helpers without a verdict**: `ahk-line-sampler.ahk` and `notepad-callers.ahk` have 17 tests (115
        and 625 mutants); no configuration of the AutoHotkey lane lists them yet.
  - [ ] **Seen by reading in `shortcuts-lua`**: `shortcut_sequences_engine.js` still blocks a sequence over a longer one
        of another application, and `auto_click_matcher.ahk` ignores a target no scale can search without saying why.
  - [ ] **Judge again the equivalents that cover several mutants**: 2,070 Lua entries on `dev` covered 8,010 places where
        a real survivor can hide. `node tools/mutation/broad-equivalents.cjs` counts them.
  - [ ] **Judge again the Windows lots called finished** with `--rejudge-unnamed`: the old tool could count a kill that
        never happened (`keyboard-windows`, `gestures-windows`).
  - [ ] **Finish the lots under way**: the table « Lots to finish » of the lots page.
  - [ ] **`tap-hold`, what is left** (its work is on `dev`): on macOS, older than it, a modifier that stays on once every
        key is up (two paths), a letter typed late, a slow roll taken for a shortcut. The lot page has the table of the
        differences to decide.
  - [ ] **A damaged personal hotstring file, on real machines** (written on the three systems): the notice that names the
        lines left out, at the start and at a reload, for the personal file and an additional one; the macOS editor on a
        damaged file; on macOS, a programmable output with two pastes, then the clipboard. On the Windows PC, an additional file
        with a section `[[Équipe d'été]]` must load.
  - [ ] **The home row, on real machines**: hold a modifier, lock or put to sleep, let go, then type the password. On a
        Mac with either hand allowed, fast overlaps of one hand must leave no modifier. The slow rolls wait for Rust.
  - [ ] **The core and the AI, on a real Mac**: undo a settings change right after an undo that had nothing to restore; purge
        a word with and without `data.sql.append-journal.json` beside the ledger; open a window whose page loads slowly; with
        the AI off, press a chord bound to an AI action, which the application must receive.
  - [ ] **The AI, on real machines**: on each system, an API key the provider refuses must not show in the log or the message.
        On Linux, start a screen reading, ask for a prediction meanwhile, let the reading fail, accept the prediction: its
        text must be typed. On a Mac, two web searches in a row by gesture.
        On a Mac, an MLX model download: « Retry » then « Cancel » as soon as the window opens (one process left, then none),
        and the port changed several times in a row (the last one wins).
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
  - [ ] **macOS, MLX: a failed deletion of a model is announced under the title « Deleted »**: a title of its own, 21
        languages ([ai-macos-models](docs/plans/mutation-lots/ai-macos-models.md), with the rarer faults left).
  - [ ] **Low, latent faults with no known path**: names in quotes under `llm` and `shortcuts` in `inline_updates.lua`
        ([core-shared](docs/plans/mutation-lots/core-shared.md)); on macOS, the MLX warm-up, the token waiters of `remote.lua`
        and `fetch_parallel` of `ollama.lua` ([ai-macos-api](docs/plans/mutation-lots/ai-macos-api.md); on Linux, the prediction
        engine and the model download ([ai-linux](docs/plans/mutation-lots/ai-linux.md)).
  - [ ] **An update asked during a pause** (maintainer, 2026-12-29): the menu accepts it, as the window does; only the
        automatic checks stay stopped. Done on Linux and macOS; Windows with the lot `updater-windows`.
  - [ ] **macOS without its keyboard engine** (maintainer, 2026-12-29): the app starts without remapping and says so, in place
        of exiting. With the lot `entry-points`.
  - [ ] **`swift`: not on `dev` before the trial on a real Mac** its page describes (`mutation/swift-end`, 72.31 %).
  - [ ] **To try on a real machine**: Windows, fast typing with key chords, the Caps Lock light, Caps Word with the
        touchpad, the touchpad after a restart, the 8 gesture mutants of `gestures-windows`; macOS, a slow roll with one
        hand and « Stop » while the keyboard is being rebuilt.
- [ ] **Left by the mutation lot `tools-dev-bench`** (2026-12-27, not mutation work):
  - [ ] The Windows cohort preparer's pin is repaired, yet it still refuses: retained paths that moved, DLLs not
        classified, one stale test name. Its cohorts have to be requalified on the Windows PC.
  - [ ] The field report redaction keeps the second word of another person's profile folder that holds a space.
        Running the log scrub twice changes its own output.
  - [ ] `hotstring-collisions.py` needs Python 3.11, which a Mac's system Python may not be.
- [ ] **Diagnostics left by the mutation lot `tools-diagnostics-python`** (2026-12-27, all under `tools/diagnostics`):
  - [ ] `hs274_native_build.py` lines 716, 992, 1117: a missing directory raises `FileNotFoundError`, not a typed
        refusal. Sealed by digest in `tools/build` (lot `tools-build-python-a`).
  - [ ] Stale source pins, none attesting a Mac trial, no command re-pins after review: `number_row_current_network_causal.py`
        (`FIXED_SOURCE_PINS`, `CURRENT_NETWORK_ROLES`), the number-row preparer, generator and their fixtures, `INPUTS` of
        `run_installed_sdk_software_controls.py`. The frozen run 38086232014 fixtures are not stale: keep them.
  - [ ] Never run on a Mac: the PTY wrapper step (tooltip cell of `ci-macos.yml`), the baseline contract step
        (`remap-runtime-build.yml`) and `macos-helper-environment.yml` (started by hand).
- [ ] **Repair the macOS statistics files whose row numbers restarted** (maintainer, 2026-12-29: yes): after a cache rebuild,
      recent rows leave the statistics though the file still holds them. New cases no longer happen. Facts, steps and
      tests: [metrics-macos.md](docs/plans/mutation-lots/metrics-macos.md).
- [ ] **Say in the purge question what a purge leaves** (maintainer, 2026-12-29: yes): exported files, and copies left in a
      former copy folder. The question now reads as if everything were erased.
- [ ] **Seen by `ai-linux`, not repaired:** with the AI off, the grayed rows of the trigger, the display, the
      navigation, Ollama and the number of suggestions give no reason (Linux; the two others not looked at); a
      prompt chosen for one application and the agent's list of excluded applications say nothing when they are
      not saved; Windows was not checked for a reply of a provider that comes twice (repaired on Linux in
      `a02a2915c1`; a test holds that macOS hands each reply over once).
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

### All systems

- [ ] **Stop sending the action picker texts it no longer reads** (2026-12-27). Its language editor was removed (the host's
      own input box owns that entry), yet the three drivers still send `languageChoices`, `languageLabel` and the
      `llm_language` prompt and error. `test-windows-rewrite-prompt-wiring.cjs` and the macOS
      `test_keyboard_slots_row_data.lua` still require them; the input box keeps using the prompt and error strings.

### macOS

- **A resume inside the pause of one action owner, not reproduced (2026-12-27).** `rollback_resume` (`actions.lua` of
  `packages/features/actions/src/macos/engine`) could leave paused an owner whose own `pause` ran a whole resume, then
  closed. No owner does: a resume was forced at each call made inside the `pause` of the seven real ones, and each stays
  open once it has set its pause flag. Before that flag they only look up their scope, which calls nobody back. Only a
  double that closes last shows it, so no code changed. An owner that sets its flag after a native call would bring it.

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

- [ ] **Medium.** Android physical keyboard: try it on a real Bluetooth keyboard, a folding case and an Apple ISO one, and
      run the emulator workflow, whose Android 12 and later plug a keyboard with a name. (Android; S)
- [ ] **Medium.** iOS study, then a decision: a keyboard extension runs with little memory and serves the on-screen
      keyboard only; the system's own replaces it in password and phone number fields. Measure the memory limit. (Hamster and azooKey run a full engine there; iOS; M)
- [ ] **Low.** AI prediction: suggestions above the keyboard, a local model or a server the user chooses. Measure speed,
      memory and battery use first. (FUTO, a small model on the phone; Android; L)
- [ ] **Low.** The rest of Ergoptia: typing statistics, tap-hold, actions. (Android; L)

### 2. Touch: the key the finger meant

- [ ] **Medium.** A second set of areas for one thumb, chosen with the one-handed mode: done on Android. (ContextType: 20.6 %
      fewer errors; iOS; M)
- [ ] **Low.** Ignore a palm and the hand at the edge: written on Android from the size of the touches, to try on phones.
      (Android; S)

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
- [ ] **Terminal output on Windows: connect it or remove it** (found on 2026-12-27 by the mutation lot
      `core-windows-b`). Nothing in the Windows driver calls `terminal_output_custody.ahk`, `terminal_output_preview.ahk`
      or `terminal_output_sendinput.ahk` (`core/ui/adapters/`): `Ergoptia.ahk` includes them, and only their tests build
      `TerminalOutputConsumer` and `TerminalOutputPacketConsumer`. This bears on « One SendInput call stays in the
      Windows app » (2026-12-24): that call, `_LLM_TerminalOutputPacketNative`, was kept because it types an accepted
      prediction in a terminal, which it does not do today. Removed, the compiled script would name SendInput nowhere.
      Kept meanwhile, with their tests.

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
