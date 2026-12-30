<!-- TODO.md -->

# What is left for V2

Open work only, checked against `dev` `97e6c51dca` on 29 December 2026. A finished item leaves this file with its
proof in the commit message; its history stays in Git (`git log --follow -p -- TODO.md`; the long form before this
pass is `git show 97e6c51dca:TODO.md`). Conventions and tags:
[workflow and verification memory](docs/memory/workflow-and-verification.md#project-todo-checklist-conventions).

Where the rest is written:

- **Checks only real hardware can answer:** [TODO-tests-macos.md](TODO-tests-macos.md),
  [TODO-tests-windows.md](TODO-tests-windows.md), [TODO-tests-linux.md](TODO-tests-linux.md), and the phones and
  trials of [TODO-local.md](TODO-local.md), read by a session on the maintainer's own computer. That page also says
  who owns which files.
- **Live state of the sessions:** `orchestrator-todo.md` and `conversation.md` on the branch `coordination`.

Goal (maintainer, 29 December): CI green, every folder move done, every feature branch on `dev`, mutation and coverage
at 100 %, and every item below done, so that only « After 2.0 » remains.

## In progress, already assigned

Do not start these again. Each leaves the list once it is on `dev`.

- [ ] **Prerelease `v2.0.0-dev.1`:** published by the first complete green run of `dev`. Until then sessions only
      finish, repair and merge (decided on 28 December): no new feature lands. It also proves the update of the
      published macOS applications, which Release makes when it publishes. (orchestrator)
- [ ] **The next push to `dev` (`batch-4`):** `ci-green-33` (order of a Linux statistics test),
      `keyboard-swap-bar-ends` (the ends of the phone bar swapped), `grammar-default` (grammar on by default in French
      and English), `mutation/integration-6`. (orchestrator)
- [ ] **The restructuring, second part** (the rename of `_shared` to `common`, the kept scripts and the shared-core study
      landed first). What is left and why each move waited: section 6b of
      [restructure-final.md](docs/plans/restructure-final.md).
  - [ ] load the modules from their packages, put the packages in the bundles, then delete the mount copies one module at
        a time, each proven on a real Windows and macOS build;
  - [ ] the application's own `catalog/`, `module.json` and `package.json`;
  - [ ] the drivers' tests beside their modules (about 8,900 files);
  - [ ] no repository path written in code: every path from `manifest/paths.json`, one reader per language (Swift,
        Java, Go and the workflows have none), the `repo-path-literals` count from 9,494 to 0, then a hard gate.
- [ ] **Five tests that fail now and then** (branch `unstable-tests-causes`): `ahk-reload-prepared`, `test_swap_exit`,
      `test_sendinstant_clipboard_owner`, `test_swap_handles`, `test_install_phases`. Find the cause; never loosen
      them.
- [ ] **Mutation and coverage:** see « Mutation and coverage » below.
- [ ] **Clean up GitHub at the end:** archive each session whose work is on `dev`; only `main`, `dev`, `gh-pages`,
      `sparkle-appcasts` and `coordination` stay. (orchestrator, then [TODO-branches.md](TODO-branches.md))

## Remaining code work

Eleven themes, one session each, in the order advised. Two themes share no folder. « Rename » is `_shared` → `common`:
a theme marked « after the rename » would conflict with it. Size: S under half a day, M a day, L several days of one
session.

| Theme                                         | Size | Folders owned                                                                                                | When                               |
| --------------------------------------------- | ---- | ------------------------------------------------------------------------------------------------------------ | ---------------------------------- |
| 1. CI, dependencies, test tools               | M    | `.github`, `tools/ci`, `tools/dev`, `tools/data`, the lockfiles                                              | now                                |
| 2. Android keyboard                           | L    | `apps/ergoptia/src/android`, `packages/features/touch-keyboard`, `packages/services/clipboard`               | now, after `batch-4`               |
| 3. Site and user documentation                | M    | `apps/site`, `docs/ERGOPTI_PLUS.md`                                                                          | now, after `batch-4`               |
| 4. Word engine, grammar, next word            | L    | `packages/features/dictionary`: `catalog`, `src/common`, `src/android`, `src/ios`, `tests`, `docs`           | now, after `batch-4`               |
| 5. iOS keyboard                               | L    | `apps/ergoptia/src/ios`                                                                                      | now; its shared rows after theme 2 |
| 6. Small repairs on the computers             | M    | `src/{windows,macos,linux}` outside the dictionary and metrics; `packages/features` of what is named         | after the rename                   |
| 7. Words on the computers                     | L    | `packages/features/dictionary/src/{windows,macos,linux}`, the dictionary folders and word menus of the three | after the rename, 4 and 6          |
| 8. Shared tables replayed on every system     | M    | `tools/test/corpus-replay-ledger.json` and the tests it names, `packages/layout/format`, `packages/analysis` | after the rename                   |
| 9. Clipboard history and emojis on computers  | L    | two new shared pages, `src/{windows,macos,linux}/clipboard`                                                  | after the rename and a decision    |
| 10. Names: application name, American English | L    | the whole tree                                                                                               | alone, after 1 to 9                |
| 11. Structure left after the rename           | L    | `tools/build`, `tools/diagnostics`, `tools/test`, `manifest`, `packages/*/*/module.json`                     | alone, last                        |

## CI acceptance

Theme 1. Nothing here waits for the rename; land it first, since every other theme gains from it.

- [ ] **Dependencies:** Vite 8.4.5 asked by the Dependabot pull request 121 (`dev` has 8.4.4).
- [ ] **Drop MTPLX's transformers override once its publisher accepts 5.25.** MTPLX 3.1.0 asks for less than 5.23,
      which has GHSA-p9cj-vqc4-6qf6; `mtplx_python/pyproject.toml` forces 5.25.0. Pillow's open flaw has no fixed
      release: `tools/data/accepted-advisories.json` says why nothing reaches it, and the daily check reports the
      release that fixes it.
- [ ] **Android on emulators** (`android-emulator.yml`, one run on the tip of `dev`):
  - [ ] confirm the « home row » lines of the hardware keyboard on Android 14 to 16, repaired since the last run;
  - [ ] confirm the comparison step, which ran out of its 12 minutes on Android 34 and 36 and left its page over the
        others;
  - [ ] find why the hotstring line of the hardware keyboard once needed a second try on Android 8 (« jrr » for
        « bonjour »).
- [ ] **Android test runner:** remove `out/coverage-*.exec` at the start of a run: a record cut by a full disk breaks
      the later reports.
- [ ] **The AutoHotkey gate leaves files behind:** `test_terminal_route_metadata.ahk` writes
      `.ergopti_native_retirement_child_*.ahk` in the test folder and does not remove them.
- [ ] **Local gates catch what CI catches:** done but for the Lua suites through WSL, which read the checkout over the
      slow Windows file bridge (Linux tap-hold: 25 modules in 13 min; macOS: 16 in 11 min). Find a fast path that
      keeps no copy of the repository in WSL.
- [ ] **Narrowed runs of `dev`:** read the first ones: the summary table and the Release preflight of a skipped lane.
- [ ] **[CI] macOS release cells:** the lane of item 31 (owned Karabiner runtime) runs once its runtime build is
      green.
- [ ] **macOS 26 on Apple silicon required again** once GitHub serves it in 10 complete runs in a row. It runs beside
      every run and holds none back meanwhile (`macos-apple-verdict.cjs`, `OPTIONAL_HOST`).
- [ ] **Windows reload that held a key for 3 to 4 s** (one hosted machine out of 13 runs, 2026-12-26). On its next
      red, read whether the stall names `GameKeys.Send`. It does not block a release.
- [ ] **Left by the mutation lot `tools-diagnostics-python`:**
  - [ ] `hs274_native_build.py`: a missing directory raises `FileNotFoundError` in three places, not a typed refusal
        (sealed by digest in `tools/build`);
  - [ ] stale source pins with no command to pin again after review: `number_row_current_network_causal.py`
        (`FIXED_SOURCE_PINS`, `CURRENT_NETWORK_ROLES`), the number-row preparer, generator and fixtures, `INPUTS` of
        `run_installed_sdk_software_controls.py`. Keep the frozen fixtures of run 38086232014.
- [ ] **Left by the mutation lot `tools-dev-bench`** (once `mutation/integration-6` is on `dev`):
  - [ ] the redaction of a field report keeps the second word of another person's profile folder that holds a space,
        and running it twice changes its own output;
  - [ ] `hotstring-collisions.py` needs Python 3.11, which the system Python of a Mac may not be.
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
in the shared settings: its rows go in a last commit, on whichever side of the rename that falls.

- [ ] **A page made anew by a turn of the screen hides the keyboard** on Android 14 to 16 until its field is touched
      (`34-remade` of `type-on-systems.cjs`; three buttons above all, 5 or 6 times of 8 with gestures against 8 of 8
      for Google's). It was 8 of 8 on `keyboard-more-4`: look for a question to the page, or slow work, added to the
      opening (`Clavier.onStartInputView`, `turning`, `turned`). Untested idea: wait until the turned keyboard is
      shown before the first look in `measure()`. The repairs of `829c8b058d`, `b54be18b2b` and `f8d810f883` were not
      enough.
- [ ] **One default for each setting:** `Reglages` reads `captures` as on in one place and off in another, and `last`
      has two defaults; declare both in `pages.json`. Then, once `shared-core-study` is on `dev`, move every read that
      copies a default through a Java constant to `Shared.Defaults` (Clavier, HomeKeys, Physical, Reglages, Roles,
      `CAPS_WORD`): `test-phone-setting-defaults.cjs` sees only literal keys.
- [ ] **One source for the 30 days of the clipboard:** `clipDays` of `pages.json` and `usualDays` of `clipboard.json`
      both say 30.
- [ ] **One casing rule:** `Selected.turned` capitalizes after an apostrophe, follows the language of the device and
      uses the title form; use `Words.recased`. Then Shift on a word with the complete Unicode mappings (straße →
      STRASSE, final ς), and empty `phone_differences` in `text_case/vectors.json`.
- [ ] **Replace `Keylayout.java` by the canonical reader.** On `keylayout/edge_cases.json` it reads no key of the
      fixture that has every feature, and reads 3 of the 9 files the canonical reader refuses.
- [ ] **A letter touched in place of Enter or ★** is not repaired as one touched in place of Backspace or the comma
      is; measure first which neighbor was meant.
- [ ] **An application's own « Send » button** does not tell the keyboard, so only the Enter key corrects the last
      word.
- [ ] **Words offered with the right capital:** none after « : », « ; », « … » and an abbreviation; check it with
      cases (`Capitals`, shared with iOS).
- [ ] **Space bar as a cursor:** up and down, faster when the finger is faster, a selection with Shift. It only goes
      left and right.
- [ ] **Slide from ?123 to a sign,** then the letters come back.
- [ ] **A long press on a word unknown to all learns it;** it can only be forgotten today.
- [ ] **Several pictures chosen together** in the history of copies: `ClipPage.choose` takes texts only.
- [ ] **Dates in words beyond French and English** (`parts` of `clipboard.json`, five languages).
- [ ] **Dictation in one long session** (`EXTRA_SEGMENTED_SESSION`, Android 13) where the engine beeps at each pause.
- [ ] **Physical keyboard:** actions on Ctrl or Alt with a key, and on two modifiers together, as on the computers.
- [ ] **Actions with a parameter:** open an application or a link, run a workflow, wrap in parentheses, select a line,
      Page Up and Down, Ctrl F, moves by paragraph.
- [ ] **Drawn words:** « c’est » in one move; a letter or a word drawn for Backspace.
- [ ] **Keys of several letters:** order the words with the sentence before (`Guess.java`, `WordEngine.rank`), kept
      only if `MeasureKeys.java` finds more first words than today (93.2 % French and 94.6 % English on nine keys).
- [ ] **Drawn letters:** measure `Pen.java` with the words of the phone; only two letters of context were (94.2 % in
      French). `train-pen.cjs` takes the UJI Pen Characters 2 file (CC BY 4.0), not in the repository.
- [ ] **Braille:** contracted French and the English code; `braille.json` has the uncontracted French code only.
- [ ] **Speed and weight:** the first opening after an install (window 51 of 123 ms, languages 14 ms: start their
      network watch after the first drawing), the preparation of the words (0.6 to 0.8 s on another thread), the names
      of the emojis (175 KiB packed) and the objects of their page.
- [ ] **Room in the npm package `touch-keyboard`:** it is at its size budget, with two catalog files kept out.
- [ ] **Last, once every keyboard branch is on `dev`:** raise `tests/coverage.json` and tighten `tests/budgets.json`
      (`npm run test:android -- --raise`).
- [ ] **Parity table** (`phone_parity.toml`): `phone_features` is empty. Rows with their evidence for clipboard,
      emojis, GIF, sums, dictation, reading aloud, the space before « ? ! : ; » by language, correction by language,
      country spelling, a letter erased twice, « Masquer les gros mots ».
- [ ] **Reviews of Reddit, XDA and Android Authority** are missing from `keyboard-reviews.md`: these sites could not
      be read from the cloud.

### iOS

Theme 5. The list of the settings not written yet is `[skipped.later]` in `apps/ergoptia/src/ios/data/settings.toml`;
it only shrinks. Sizes, casing with Shift, sums, wrapping a selection, drawn words, Backspace slides, saved addresses,
learned words and picture copies are done.

- [ ] **Text faults:** a capital after « etc. » (`KeyboardModel.startsSentence` takes every « . » for an end); the two
      spaces of a period given back by Backspace (`Typist`); a letter erased twice trusted as typed; the space lent
      after a picked word, by the language of the sentence.
- [ ] **Correction by language,** each on or off (`wordsFix_`), and the spelling of the country (`wordsEnglish`,
      `wordsFrench`, `wordsGerman`).
- [ ] **Coarse words** (`wordsMild`): carry `never_suggested.txt`, hold a word back by language as Java's `setCoarse`
      does, then the row.
- [ ] **Fields:** keys of a site and an address (`fieldKeys`), the letters back after a sign (`lettersBack`), what
      Enter does (`enterSign`), hotstrings in the fields without help (`hotCode`).
- [ ] **Backspace held:** its speed, by words after a while (`backSpeed`, `backWords`), a gap before it (`backGap`).
      `backSlide` is still listed as missing though the slide exists as `slideBack`: keep one id.
- [ ] **Touch:** learned finger places and the second set for one thumb (`aims`), wider aim while walking (`walk`).
- [ ] **Bar and selection:** the button of the tools (`barMore`), acting on the selected text (`selected`),
      « Laisser mon texte tranquille » (`quiet`), the margins of the offers (`tipGap`), two words at once
      (`wordsWhole`).
- [ ] **Options off at first:** lists as the line before, no-break spaces for units and French signs, selection
      dropped after a copy, words spelled slowly left alone, held signs by use, the color of a language.
- [ ] **Look:** key shapes and motion, ready-made themes, a theme for the dark mode, a theme shared as text.
- [ ] **VoiceOver:** what a long press on a key offers is among its actions (`long-press-signs`).
- [ ] **Settings pages:** search, « Plus de réglages », profiles, long press key by key, sizes of a wide screen on an
      iPad.
- [ ] **Boards of big keys,** Morse, braille, drawn letters and scanning: the data in `catalog/common/boards/` is not
      read, and `pages.json` names Android alone.
- [ ] **German, Spanish, Italian, Portuguese and Dutch.**
- [ ] **The completion in gray after the cursor,** accepted by a key.
- [ ] **Evidence:** the iOS cells of `phone_parity.toml`, the states and covers of `user-features.json`
      (`npm run test:user-features` names each), and `ios-parity.md`, partly out of date.
- [ ] **[CI] One run of `ios-keyboard.yml`,** then look at every picture: the last one, 52186479339, failed. Opening,
      key to letter and memory in a release build, with a picture behind the keys too.

Dates, CapsWord and typography while typing on iOS wait for the decision « Rules iOS lacks » below.

## Site and user documentation

Theme 3.

- [ ] **Phone page and home page:** take their feature texts from the `user-features.json` files instead of their own
      copies in `en.json` and `fr.json`, keeping the order, the pictures and every assertion of
      `test-site-phone-page.cjs`.
- [ ] **Scan the macOS, Linux and iOS feature pages for accessibility:** only the comparison, Windows and Android
      pages are in `test-site-accessibility-ratchet.cjs`.
- [ ] **Pictures** of the boards of big keys, Morse, braille, drawn letters and one button, which have none; look at
      `accents` and `physical` again after `keyboard-swap-bar-ends`.
- [ ] **French `llms-full.txt` is 1,994,326 of 2,000,000 bytes:** make room before the next page.
- [ ] **`docs/ERGOPTI_PLUS.md` points to sections of this file that are gone** (« §0 », « the remaining blockers »):
      point to what replaced them.

## Words

### Engine, grammar and next word

Theme 4. The rules are data by language in `packages/features/dictionary/catalog`; figures in
[word-context.md](packages/features/dictionary/docs/word-context.md). The floors of `context_quality.json` only rise.

- [ ] **Two rules still missing in the ports:** `setCoarse` in Lua, `languageOf` in Lua and Swift. Then run
      `test:word-context` again.
- [ ] **Grammar, after `grammar-default`:** the subjunctive, « nous » and « vous », the gender of a participle, slips
      of the person in the mistake generator, and what the two neighbors do not show (« j’ai manger », « vous aver »),
      measured on text kept aside.
- [ ] **Grammar in every other language** from the same rule data, and agreement in a group in German, Italian and
      Dutch (`agreed_*`), whose articles mark gender and case.
- [ ] **« les voiture son rouge » in one go:** each mistake alone is corrected.
- [ ] **The word at the cursor offers its other forms:** plural, endings.
- [ ] **Canadian English** (« colour » with « realize ») has no list in `context.toml`; `en-CA` writes as the American
      dictionary.
- [ ] **Train the next-word model for the seven languages** (`tools/build/train-next-word.py`, about 80 minutes a
      language on 4 free cores) and commit `next_word.bin` and `next_word.json` beside each `context.txt`. Only French
      was studied: first 23.7 % against 22.1 %, in three 37.3 % against 35.6 %. Its reader waits for the shared core.
- [ ] **Two mistakes in one word under 2 ms at p99 in Lua 5.4:** about 4 to 4.7 ms warm today, 0.75 ms in LuaJIT.
- [ ] **Say in `dictionary-autocorrect.md`** that the Lua port is the engine of the computers for 2.0, and that the
      Rust core replaces Lua, Java and Swift later by passing the same shared cases.

By choice of the maintainer, coarse words stay out of the counts of `context.txt`: offered while typed and corrected,
never predicted.

### The three computers

Theme 7. macOS and Linux use the new engine; Windows still uses `dictionary.ahk`.

- [ ] **Windows:** `words_host.c` serves a named pipe (duplex, first instance, no remote client) and reads the
      downloaded words from a second root; commit `vendor/words_host.exe` and `words_host.json` from the CI build and
      list them in the bundle manifest through `manifest/paths.json`; write the AutoHotkey client: checked downloads,
      correction at Space applied only if nothing was typed since, completion, learning, Backspace keeps. ShellRunner
      gives a running child no stdin and ignores OnChunk.
- [ ] **Menus of the three:** the rows of the phone with their ids and defaults: correct (auto, offer, off),
      `wordsBold`, `learn`, `learnTimes` (2), `learnNext`, « Corriger le dernier mot avant l’envoi »,
      « Masquer les gros mots » (off), and the switch of the grammar.
- [ ] **Enter, Tab or the shortcut that sends corrects the last word,** and the Backspace that follows gives it back.
      A letter erased twice at the same place is trusted as typed; a site, a file or the start of an address keeps its
      letters (check).
- [ ] **Neighbor keys:** macOS gives none (`keyboard` returns nothing in `word_downloads.lua`): map the active input
      source to `word_keyboards.json`. Linux knows only the layout it emulates: map the system layout too.
- [ ] **Learned words:** the page of the phone (see, search, add, remove, export); the shared `learned.lua` is not
      wired to one.
- [ ] **Words of the statistics in the completion** (`keyboard-metrics-words`), when the statistics lots of the
      mutation campaign are on `dev`.
- [ ] **Retire the old engine** (`_shared/dictionary/engine/init.lua`, Windows `dictionary.ahk`) once releases publish
      the word files and the new engine answers on the three.

## Small repairs on the computers

Theme 6. Paths are those of before the rename.

### All systems

- [ ] **Stop sending the action picker texts it no longer reads** (`languageChoices`, `languageLabel`, `llm_language`
      prompt and error). `test-windows-rewrite-prompt-wiring.cjs` and `test_keyboard_slots_row_data.lua` still require
      them; the input box keeps the prompt and error strings.
- [ ] **A sequence and a target:** `shortcut_sequences_engine.js` blocks a sequence over a longer one of another
      application; `auto_click_matcher.ahk` ignores a target no scale can search without saying why.

### Windows

- [ ] **`enabled = 1` under `[home_row]` turns the home row on under Windows only.** macOS and Linux want a boolean
      and report the number. `HomeRowSections` hands Windows the booleans as 1 and 0. Add the case to
      `home_row/settings.json`.
- [ ] **The shared network client refuses every request while the boot suspends the keys.** The updater now waits;
      check the other users of the network at boot.
- [ ] **Remove `MenuRenderer_AppendFrameData`,** its private helpers, its tests and the `DeclaredFrames` path: no menu
      declares a frame. The mutation lot is done, so nothing holds it back; `menu-windows-engine.survivors.tsv` goes with it.
- [ ] **A menu row whose identifier cannot be found** (two rows of one caption): `RegisterMenuItem` says it falls back to
      AutoHotkey's own delivery, but its wrapper then refuses every click. Remove `RegisterMenuItemInsert` too: nothing calls it.
- [ ] **Two more tests go red under load:** « scalar dispatch: one-shot disabled-magic-astral »
      (`test_suppressive_capture_settlement.ahk`, seen by two lots) and « Native clipboard open: null-to-own ».
- [ ] **`test_dispatcher_delivery_behaviour.ahk` is unstable under load:** « the retry runs only the exact click it was armed
      for » went red once in a full run and passes alone. Find its race.
- [ ] **Memory of the statistics worker:** it maps the whole reader image (734 MB of working set on a 1.13 GB image).
      A low memory priority lets Windows take its pages before the driver's; simpler than a bounded page cache. To
      measure on a PC short of memory.
- [ ] **A held Ctrl that is synthetic** (left Ctrl or Caps Lock as a tap-hold) is pressed only when its thread runs:
      the V of a firmware macro struck within that delay finds no Ctrl and types « v ».
- [ ] **Tests that read source instead of behavior,** for 2.0.0 only those that guard lost settings, stuck keys and
      wrong typed text; `tools/test/source-read-baseline.json` only shrinks. Guards that would send keys, paste or
      move the cursor when broken need a seam first.

### macOS

- [ ] **GitHub issue 122:** « The pill's image is too narrow… » is logged as an error at `canvas_badge.lua:206` on
      macOS 27.3 with v1.2.1-dev.7. The code has not changed since.
- [ ] **Reinstall the right thing:** every identity refusal offers the remap runtime again. Offer it for `runtime`
      only, and the application for the bundle proofs. The helper's `vhid-print-status-<n>` note ships with the next
      runtime build.

### Linux

- [ ] **A cloned process that starts again is taken for another copy:** the repair `2ef1a05351` of `fix-ci-reds-b24`
      is not on `dev`; bring it with its test.
- [ ] **An error window while the daemon stops:** Windows opened its own then and was repaired; Linux was never
      measured.

## Parity audit

Theme 8. The [register](apps/ergoptia/docs/platform-parity-audit.md#review-status-at-pause--november-5-2026) and the
reports under [docs/audits/platform-parity/](docs/audits/platform-parity/) record what is done.

- [ ] **Four shared tables to replay** (`to_replay` of `tools/test/corpus-replay-ledger.json`): `wpm_vectors.json` and
      `owner_vectors.json` on Windows, `ollama_pull_error_vectors.json` and `live_wpm_produced_text_vectors.json` on
      macOS. Then the eleven of `to_decide`, as decided below.
- [ ] **Karabiner rules replayed whole:** `test_tap_dance_rules.lua` reads the shared cases; the replay of a complete
      rule file in the simulator is owed.
- [ ] **`layout_formats.js` outside the parity gates:** its own KLC and XKB readers, and a dead-key composition unlike
      the `.keylayout` one (`composeAccent`, `accentedKeysym`). Give them the shared cases or route them through the
      shared readers.
- [ ] **Two finger tables for the same-finger streaks:** `walker.lua` takes the finger from the azerty catalog,
      `events.ahk` from a QWERTY table (`KLW_VK_FINGER`).
- [ ] **Hotstring cases as unit cases:** they keep their `*_vectors.json` names until the drivers read them as
      `tests/common/unit/*.cases.json` instead of through the mount.
- [ ] **Empty `tools/test/module-template-ledger.json`,** and require a `module.json` in every child of
      `packages/<group>/`.

## Clipboard history and emojis on the computers

Theme 9. When, and with which code, is the decision « History of copies on the computers » below; the content was
decided on 2026-12-27.

- [ ] **Emoji picker:** the shared page, its module (`emoji_catalogue.js`) and its data generator were built on 27
      December but not kept: build them again, then the three hosts of `emoji_picker_bridge` (ready, pick, tone,
      close; 24 recent emojis and the tone in the state file) and the action `emoji_picker`.
- [ ] **History of copies:** on by default, pictures kept, every limit of `clipboard.json` adjustable with the space
      used shown, pins, search, the parts of a copy offered alone, links without trackers, several copies pasted
      together.
  - [ ] Watch: `AddClipboardFormatListener` on Windows, `changeCount` from an owned timer on macOS, `wl-paste --watch`
        or XFixes on Linux. Never record a copy one of Ergoptia's own borrowers made, nor one marked as excluded.
  - [ ] Sensitive copies: one hour, in clear in memory only, encrypted at rest (DPAPI, Keychain, `secret-tool`), never
        in a backup or a log, and a button « Tout oublier maintenant ».
  - [ ] One shared page on the three hosts, by keyboard, AAA, nothing shown while the session is locked; a pick pastes
        into the window the user came from and records no copy.
  - [ ] The action « Historique du presse-papiers », and the menu rows of each limit.
- [ ] **Other gaps from phone to computers:** « Laisser mon texte tranquille », GIF search (network, only if asked),
      dictation. One-handed modes are not possible: a computer has no touch layout.

## Names

Theme 10, alone on the tree: it touches every folder.

- [ ] **Every « Ergopti » that means the application takes its name.** `node tools/audit/product-name-occurrences.cjs`
      classifies them by the rules of `tools/audit/product-name-occurrences.rules.json`. The tool counts 33,862 of
      class `app` on `dev` where the record says 26,983, and leaves 2,298 unclassified: repair the rules first, their
      paths have moved. Then texts the user sees, identifiers, file names, log tags and variables by area. Done at 0,
      or when each rule left states its `defer` reason.
- [ ] **American English in names and comments:** the surfaces of `npm run lint:american-english` are clean; `--all`
      still finds about 9,200 British forms elsewhere (macOS, Windows, shared code, packages, tests, tools).

## Restructure batches

Theme 11, last and alone. Every child of `packages/<group>/` has its `module.json`; target and order:
[structure plan](docs/design/structure-plan.md), sections 9.8 to 9.12.

- [ ] **Move what is left of the features into packages** (macOS and Linux halves of hotstrings, shortcuts, gestures,
      tap-hold, clipboard, dictionary, keyboard, the statistics windows) and the tests of the drivers. Each move
      brings its gates and its locales beside the code that shows them, under a gate that refuses the same text in two
      folders.
- [ ] **Sort `tools/build` (245 entries) and `tools/diagnostics` (445) into folders,** then `tools/test` (1,523) by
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
a new finding fails CI. What only a person can check is in the TODO-tests files. The one automatic gap is the scan
named under « Site and user documentation ».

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
  - [ ] **The end of a keyboard hook restart on Linux**: in `ergopti_hotstrings.lua`, what follows the start (publication,
        resynchronization) is not protected: if it raised, a hook that runs would count as failed, and the last attempt would
        stop the daemon. No input that raises is known.
  - [ ] **The hotstrings, on a real Linux**: with `config.toml` read-only and an old per-category delay to move, the daemon
        starts and announces no move; a comment of the personal file survives a save from the editor.
  - [ ] **The start of the drivers, on real machines**: the trials listed in
        [entry-points](docs/plans/mutation-lots/entry-points.md) (a pause in the second after a Windows start; a Mac start with
        the tap-hold defaults renamed).
  - [ ] **Judge three Windows keyboard files again** once the lot `ai-windows-engine` is joined, which changes them:
        `combinations.ahk`, `constants.ahk` and `nav_layer_helpers.ahk`.
  - [ ] **Writes nobody reads in `screenshots.ahk`** (Windows): `cleanup_done`, `cancel_reason`, `termination_failed`, and
        `epoch` of a direct capture. Remove them.
  - [ ] **Windows, on a real PC:** make the uninstall question fail, then click « Uninstall » again: it comes back;
        make the take-over question fail during a boot: the next boot asks again; run
        `test_bundle_workspace_sweep.ahk` with each of the four linked-folder changes of `bundle.ahk` its page lists: it
        turns red (Wine never reports a link).
  - [ ] **Windows `platform`, on a real PC:** a text in an old code page (`native_text.ahk`, `lpDefaultChar`), what
        `GetFileInformationByHandleEx` and `GetMenuStringW` answer (their listed equivalents were judged under Wine), and
        the page background on a Windows older than 19041.
  - [ ] **The words to download, seen in `settings`:** on Linux, a download whose end cannot be followed stops the
        other languages until the next start, without a word; on the three systems, a words folder emptied but not
        removable keeps its old name in `paths.toml` until a later start.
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
  - [ ] **Seen by the lot of the tools:** no gate runs the `*_test.py` files of `tools/`: decide which one does.
        `format.cjs --staged` hides the formatter error. The key-combination probe runs in no workflow, and `CONTROL` of
        `test_windows_key_combination_source_roster.py` matches no file.
  - [ ] **Two texts the TOML record scanner (macOS, Linux) and the decoder still read apart**
        ([page](docs/plans/mutation-lots/settings.md)): after `[["a"]]` a record of `[a.b]` is called rewritable though the
        decoder holds it inside the array; after `x = a[` the later keys go under the wrong section. Check Windows too.
        Once repaired, judge `migrate.lua` again: two of its tests use these texts.
  - [ ] **A kill of the AutoHotkey batch can be false:** the run without the mutant leaves a remembered value the mutant then
        finds (`wall_clock.ahk`, `CachedSecondKey := SecondKey`). Repair `ahk-batch.cjs`, judge those kills again.
  - [ ] **`logger.ahk`:** a repeat streak opened between the clock reading and the closing of the due streaks closes at once.
  - [ ] **On a real Windows:** a request with `SetAllowWhileSuspended` during a pause, to its end.
  - [ ] **Metrics, macOS and the shared `purge_schema.sql`:** a purge row whose `utc` is a text but no time is compared as it is,
        and a letter could erase everything (read in the code). Ignore such a row, as Windows does since c0792f900c.
  - [ ] **Metrics, Windows:** the callers of `KLWV_IsCurrent` must survive a window closed after their look; an open quote left in
        `data.sql` by a cut write must be repaired or isolated when `state.json` is lost.
  - [ ] **Metrics, on a real Windows:** the 15 checks of the [page](docs/plans/mutation-lots/metrics-windows-rest.md).
  - [ ] **Broad equivalents to judge again:** an entry without `occurrence` accepts every mutant that looks
        alike and can hide a survivor behind 100 %. Take them out, run the files they name, write back one
        mutant per entry ([method](docs/plans/mutation-lots/README.md); `tools/mutation/broad-equivalents.cjs`
        lists them, branch `mutation/tools-equivalents-check`). Configuration, entries/mutants named:
        ai-windows-engine 276/904, ai-windows-ui 112/572, diagnostics 105/379,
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
- [ ] **The other Windows tests that read source.**
- [ ] **A web translation platform** (Weblate, for instance), on an account the maintainer opens; its pull requests
      pass the same locale gates.
- [ ] **Compiled-module cache on macOS,** to drop if a Mac measures less than 100 ms on its « Boot stage requires »
      lines. It also needs an authenticated cache, since Lua does not verify bytecode and any program of the user can
      write the folder.
- [ ] **Stickers with any background** need a model of tens of megabytes; look again if Android offers one.

## Maintainer decisions pending

Each names the default kept meanwhile; an answer moves into the item or into
[maintainer decisions](docs/memory/maintainer-decisions.md). Numbers are stable.

- [ ] **109. One-shot modifiers of the home row:** they take the left hand of the navigation layer by default. Kept
      meanwhile.
- [ ] **110. A Tap-Holds delay with a fraction of a millisecond** (`time_activation_seconds = 0.3005`): rounded to 301
      ms on the three systems, the file left as written. The other option is to refuse it on the three.
- [ ] **111. A key struck while the driver starts can leave it without hotkeys.** AutoHotkey 2.0.26 arms the 750
      hotkeys written under `#HotIf` before the first statement; a key then makes it read a null pointer. About one
      reload in 400 under Wine, not measured on a real Windows
      ([facts](apps/ergoptia/docs/memory/windows-ahk.md#project-ahk-key-before-the-first-statement)). Cures: register
      these hotkeys from the script (sure, but it changes every tap-hold file); report it to AutoHotkey and pin the
      repaired version; or let the previous driver start a dead successor again (prepared reload only). Meanwhile:
      nothing, and the measure on the PC is in TODO-local.md.
- [ ] **112. Terminal output on Windows: connect it or remove it.** Nothing in the driver calls
      `terminal_output_custody.ahk`, `terminal_output_preview.ahk` or `terminal_output_sendinput.ahk`; only their
      tests do. The one SendInput call kept on 2026-12-24 was kept because it types an accepted prediction in a
      terminal, which it does not do. Kept meanwhile, with their tests. `TerminalOutputPacketConsumer`
      also keeps itself alive: it stores `_EmitPackets.Bind(this)` in itself.
- [ ] **113. An apostrophe after a pause and a Backspace stays straight,** on the three systems: type `l`, pause, `a`,
      Backspace, then `'`. The text from before the pause is forgotten. Kept meanwhile.
- [ ] **114. Owned macOS runtime build:** `remap_runtime_build.py --export-owned` and `--source-controls` always
      refuse, their files never having been tracked. Add the files or remove the modes.
- [ ] **115. Do the computers learn words by default?** The rows of the menus wait for it; the phone does.
- [ ] **116. History of copies on the computers:** before 2.0 with rules written again for each system, or after with
      the Rust core.
- [ ] **117. Rules iOS lacks** (dates, CapsWord, typography while typing, personal information): from the Rust core
      after 2.0, or in Swift before.
- [ ] **118. Phone extras:** typing statistics, prediction by a model on the phone, tap-hold and the rest of Ergoptia:
      before or after 2.0.
- [ ] **119. The eleven tables of `to_decide`** in `corpus-replay-ledger.json`: replay each on the system named, or
      write why not.
- [ ] **120. Choices made by an agent and never confirmed:** the workflow entries of 2026-11-25 marked « to review »
      in [maintainer decisions](docs/memory/maintainer-decisions.md), and the three left in section 15 of the
      [analyzer study](packages/analysis/analyzer/docs/layout-analysers/report.md) (left pinky for the ISO key and Z,
      the reference characters, the ease of the left-hand keys). Kept as built.
- [ ] **121. Phone keyboard on Google Play:** publish or not, with or without access to the photos, and our signing
      key given to Google or not ([Publish on Google Play](docs/howto/publish-on-google-play.md)).
- [ ] **122. Keys of the GIF services:** does the application bring its own, or does each user bring one?
- [ ] **123. TestFlight for the iOS keyboard:** a workflow that signs and sends it needs a paid Apple account. No
      certificate or key in the repository.

## Maintainer's own tasks

- [ ] Say when 2.0.0 goes to `main`.
- [ ] Add the Android signing secrets; read the Dependabot and code scanning alerts.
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
