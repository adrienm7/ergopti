<!-- apps/ergotype/docs/research/typing-trainers.md -->

# Typing trainers and product sites: competitor research

Access date for every source: 2026-12-21. Times, where any matter, are Paris
time (Europe/Paris).

## 1. Scope and method

Scope:

- Typing trainers: Monkeytype, Keybr, Typing.com, TypingClub, ngram-type,
  Typelit, Keymash, and the French alternative-layout trainers around Bépo,
  Ergo-L, Optimot and Ergopti. That means Duck Typist on ergol.org, the
  trainers on the bépo wiki list, and Tap'Touche.
- Layout sites and analysers, for comparison: ergol.org, bepo.fr,
  colemak.com, Colemak Mod-DH, workmanlayout.org, the cyanophage layout
  playground, Oxeylyzer, Genkey and keyboard-layout-editor.
- Product sites with good onboarding: Espanso, Kanata, ZMK, Karabiner-Elements
  and Monkeytype.

Method:

- Official pages were read with a web fetcher. Primary source code was read
  where behaviour matters:
  - Monkeytype: `packages/util/src/numbers.ts`,
    `packages/event-log/src/stats.ts`, `frontend/src/ts/config/metadata.tsx`
    and `packages/schemas/src/layouts.ts`.
  - Keybr: `packages/keybr-lesson/lib/*.ts`,
    `packages/keybr-result/lib/keystats.ts`,
    `packages/keybr-textinput-events/lib/emulation.ts` and
    `packages/keybr-keyboard/lib/{settings,layout}.ts`.
- GitHub issues were found through the GitHub REST search API. Issue titles,
  states and opening dates are as reported on the access date.
- Forums and Hacker News were found with web search.
- "Unknown" means the claim could not be checked from a primary or
  reasonably reliable source in this pass. It does not mean "No".
- Some pages could not be read. monkeytype.com and its about page served only
  a "CSS failed to load" fallback to the fetcher, keymash.io returned an empty
  page, and typing.com/pricing returned 404. Monkeytype facts therefore come
  from its repository, not its live UI.
- This file complements the in-repository review of 52 trainers
  (`apps/ergotype/docs/competitor-review.md`, dated 20 December 2026). It goes
  deeper on algorithms, input edge cases and product-site patterns, and does
  not repeat that file's per-tool inventory. Its gap list (section 6) avoids
  restating that file's P0/P1 backlog except where new evidence changes the
  priority.

All references are footnotes. Each footnote gives the URL and the access
date.

## 2. Feature matrix of trainers

Values: Yes, No, Partial or Unknown. A short reason follows the table where a
cell needs one.

| Feature                                        | Monkeytype                      | Keybr                                   | Typing.com                         | TypingClub                       | ngram-type                     | Typelit                           | Keymash               | Duck Typist (Ergo-L)      | Tap'Touche                       |
| ---------------------------------------------- | ------------------------------- | --------------------------------------- | ---------------------------------- | -------------------------------- | ------------------------------ | --------------------------------- | --------------------- | ------------------------- | -------------------------------- |
| Adaptive lessons                               | No [^a1]                        | Yes [^kb-guided]                        | Partial [^tc-home]                 | Partial [^tclub]                 | Partial [^ngram]               | No [^typelit]                     | No [^keymash]         | Partial [^ducktypist]     | Unknown [^taptouche]             |
| Layout emulation (QWERTY in, other layout out) | Yes [^mt-meta]                  | Yes [^kb-emul]                          | Unknown                            | Partial [^tclub]                 | No [^ngram]                    | Unknown                           | Unknown               | Yes [^ducktypist]         | Unknown                          |
| Custom layouts                                 | Partial [^mt-layouts]           | Partial [^kb-custom]                    | No (Unknown)                       | No (Unknown)                     | No                             | No                                | Unknown               | Partial [^ducktypist]     | No [^bepo-learn]                 |
| French: language, accents, dead keys           | Partial [^mt-lang]              | Partial [^kb-layout]                    | Unknown [^tc-home]                 | Yes, French plan [^tclub]        | Partial [^ngram-fr]            | Partial [^typelit]                | Unknown               | Yes [^ducktypist]         | Yes, AZERTY [^bepo-learn]        |
| Bigram/ngram drills                            | No (custom text only)           | No (phonetic pseudo-words) [^kb-readme] | Unknown                            | Unknown                          | Yes [^ngram]                   | No                                | No                    | No                        | Unknown                          |
| Per-key or per-finger stats                    | Partial [^mt-stats]             | Yes [^kb-readme]                        | Unknown                            | Unknown                          | No                             | No                                | Unknown               | No                        | Unknown                          |
| Heatmap                                        | Yes, per-word burst [^mt-gloss] | Unknown                                 | Unknown                            | Unknown                          | No                             | No                                | Unknown               | No (finger colours only)  | Unknown                          |
| History graphs                                 | Yes [^mt-gloss]                 | Yes [^kb-readme]                        | Yes (teacher reporting) [^tc-home] | Partial (playback) [^tclub]      | No [^ngram]                    | Partial (ranks)                   | Unknown               | No [^ducktypist]          | Unknown                          |
| Accounts and sync                              | Yes [^mt-readme]                | Yes [^kb-premium]                       | Yes [^tc-home]                     | Optional [^tclub]                | No (browser storage)           | Yes [^typelit]                    | Yes (Unknown detail)  | No (browser storage)      | Yes [^taptouche]                 |
| Offline                                        | Unknown                         | Unknown                                 | No (web)                           | No (web)                         | Unknown                        | No                                | No                    | No                        | No (web app) [^taptouche]        |
| Open source                                    | Yes, GPL-3.0 [^mt-readme]       | Yes, AGPL-3.0 [^kb-readme]              | No                                 | No                               | Yes (licence Unknown) [^ngram] | No                                | Unknown               | Unknown                   | No                               |
| Leaderboards and anti-cheat                    | Yes [^mt-release]               | Partial [^kb-cheat]                     | No (Unknown)                       | No (Unknown)                     | No                             | Partial (ranks)                   | Yes, races [^keymash] | No                        | No                               |
| Accessibility claims                           | Unknown                         | Unknown                                 | Partial (VPAT) [^tc-a11y]          | Yes, claimed [^tclub]            | No                             | Partial [^typelit]                | Unknown               | Partial (geometry "none") | Unknown                          |
| Pricing                                        | Free, optional ads [^mt-readme] | Free plus premium [^kb-premium]         | Free plus PLUS [^tc-plus]          | Free plus paid editions [^tclub] | Free                           | Free plus subscription [^typelit] | Unknown               | Free                      | Paid, limited trial [^taptouche] |

Notes on the cells:

- **Monkeytype, adaptive lessons.** No lesson engine was found in the source
  that was read. Monkeytype is test-centric: time, words, quote, zen, custom
  and funbox modes. A "practise missed or slow words" follow-up exists in the
  live app but was not verified in this pass, so it is not counted.
- **Monkeytype, custom layouts.** About 240 layouts, including `ergol`,
  `ergopti`, `optimot` and `bepo`, are added by pull request to a schema list.
  There is no in-app layout editor; only the `customLayoutfluid` rotation
  picks from that list.[^mt-layouts]
- **Monkeytype, French.** Word lists `french`, `french_1k`, `french_2k`,
  `french_10k`, `french_600k` and `french_bitoduc` exist.[^mt-lang] Accents
  depend on OS dead keys, which works with caveats (section 5). `œ` has an
  open issue.[^mt-7921]
- **Keybr, French layouts.** Keybr ships FR AZERTY, FR-CA, FR-CH, Bépo,
  Ergo-L, Optimot Ergo, Erglace and Ergopti.[^kb-layout] Ergopti was added in
  PR #381.[^kb-381] Some letters and accents in its French lessons have open
  issues (section 5).
- **Keybr, per-key stats.** Speed and confidence are kept per key, with a
  learning-rate projection.[^kb-lr]
- **Typing.com.** Lessons are described as gamified and adaptive with
  student-led progression, and teacher reporting is included.[^tc-home] The
  page names four interface languages (US English, UK English, Spanish and
  Portuguese). The languages of the lessons themselves are not stated.
- **TypingClub.** It offers QWERTY, Dvorak, one-hand and left- or right-hand
  plans, French and about 20 other languages, voice-over that reads words
  aloud, and typing playback.[^tclub]
- **ngram-type.** The learner can pass only after reaching chosen WPM and
  accuracy thresholds. Bigram, trigram, tetragram and word sources come as
  top-50 to top-200 lists, and settings stay in browser storage.[^ngram] A
  French fork exists.[^ngram-fr]
- **Duck Typist.** It is the Ergo-L site's trainer, inspired by keyzen and
  keybr. The learner earns a duck for 98 % accuracy and 20 WPM; four ducks
  unlock two more letters. It covers many English and French layouts and
  emulates ISO, ANSI, 60 % and 1DFH geometries.[^ducktypist]

## 3. How tricky behaviour is implemented

### 3.1 Keybr: adaptive unlock and confidence

Confidence formula (`target.ts`):[^kb-target]

- Confidence for a key = target time per character ÷ the key's measured time
  to type.
- A value of 1 or more means the key is at or above target speed.
- The target speed setting defaults to 175 characters per minute (35 WPM).
  The allowed range is 75 to 750.[^kb-settings]

Smoothing (`keystats.ts`):[^kb-keystats]

- Each key's time to type is passed through a smoothing filter built with
  parameter 0.1 (`makeFilter(0.1)`). The code name and parameter suggest an
  exponential moving average; that reading is an inference.
- Two values are kept per key: the current filtered time and the best one.
  They give `confidence` and `bestConfidence`.

Unlock loop (`guided.ts`):[^kb-guided] letters are visited in frequency order
(or in keyboard order, if the user chooses).

1. Letters are always included until 6 are unlocked.
2. An "alphabet size" setting (0 to 1) forces more letters in early.
3. Any letter whose best confidence ever reached 1 stays included.
4. A new letter is added only when every included letter has confidence of 1
   or more. By default that means best confidence. With "recover keys" on, it
   means current confidence, so a key that has decayed blocks progress again.
5. The included key with the lowest confidence below 1 becomes the **focused
   key**, and the generator over-weights it.

Text generation:

- By default ("natural words"), Keybr uses real dictionary words of more than
  two letters that contain only unlocked letters. Otherwise it uses a phonetic
  pseudo-word model.[^kb-guided][^kb-readme]
- Capitals, punctuation and word repetition are probability settings.
- Learning rate (`learningrate.ts`): a polynomial regression over a key's
  last 30 samples estimates how many lessons remain to reach the
  target.[^kb-lr]

User feedback on this design:

- Some users find unlocking slow; one user reports 30 minutes for one
  key.[^kb-groups]
- One learner could not pass the confidence threshold on French letters and
  moved to Monkeytype.[^lemmy]
- One HN commenter disliked the uniform per-character speed
  target.[^hn-44353576]
- An open issue asks that letters needing two strokes, such as dead key plus
  vowel, count as two characters. The uniform target penalises them.[^kb-242]
  The same applies to `ê`, `à` and similar on Bépo, Ergo-L and Ergopti.

### 3.2 Keybr: layout emulation

There are three modes (`settings.ts`, `emulation.ts`):[^kb-emul][^kb-esettings]

- **None.**
- **Forward** (the default). It trusts the physical key position
  (`event.code`) and recomputes the character from the chosen layout. That is
  "type on a QWERTY OS, see Ergopti".
- **Reverse.** It trusts the character from the OS and recomputes the
  physical key. This serves keyboards whose firmware already remaps, such as
  QMK, Kanata or a hardware layout switch, so the on-screen keyboard
  highlights the right key.

Forward emulation also passes Backspace, delete-word and line-break input
events through unchanged.

Custom layouts are TypeScript maps from `KeyA`-style codes to up to four
characters: base, Shift, AltGr and Shift+AltGr. A dead key is written as a
combining mark, or as a string prefixed with `*`. Layouts can also be
imported from CLDR or Microsoft KLC files with a generator.[^kb-custom]

### 3.3 Monkeytype: wpm, raw, accuracy, consistency

Formulas from `packages/util/src/numbers.ts` and
`packages/event-log/src/stats.ts`:[^mt-numbers][^mt-stats]

- **wpm** = (characters of correctly typed words ÷ 5) ÷ minutes. "Correct
  word characters" count only words typed entirely correctly. The partial
  last word counts in timed tests or when the user bails out. The space or
  newline that submits a word adds one character.
- **raw** = (all correct + incorrect + extra characters ÷ 5) ÷ minutes, so
  raw ignores whether words were finally correct.
- **Accuracy** = correct keypress events ÷ (correct + incorrect) × 100. It is
  computed from the event log, so an error fixed with Backspace still counts
  as a miss.
- **Consistency** = `kogasa(stdDev / mean)` of the per-second burst history,
  where `kogasa(c) = 100 × (1 − tanh(c + c³/3 + c⁵/5))`. The function maps the
  coefficient of variation from [0, ∞) to (100, 0]. Two extra measures,
  `wpmConsistency` and `keyConsistency`, apply the same mapping to the
  per-second wpm history and to key spacing.
- **Character stats** = [correct-word characters, incorrect, extra,
  missed].[^mt-stats]
- The result chart shows wpm, raw, burst, errors and the PB line. The account
  history chart shows accuracy, rolling averages and PB steps. The words
  history shows a burst heatmap.[^mt-gloss]
- The source carries explicit Firefox workarounds for Ctrl+Backspace eating a
  word boundary. Correction handling is therefore browser-sensitive.[^mt-stats]

### 3.4 Monkeytype: corrections and error policies

These settings come from the setting descriptions in
`metadata.tsx`.[^mt-meta]

| Setting             | Values                                        | Effect                                                                                                                              |
| ------------------- | --------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| stop on error       | off / letter / word                           | `letter` blocks input on a wrong letter; `word` blocks moving to the next word until it is fixed.                                   |
| delete on error     | off / letter / letter_hard / word / word_hard | Auto-deletes the wrong character and the one before it, or the whole word. The hard variants also jump back a word.                 |
| confidence mode     | off / on / max                                | `on` forbids going back to earlier words; `max` forbids Backspace entirely.                                                         |
| freedom mode        | on/off                                        | Lets the user delete even correct earlier words.                                                                                    |
| strict space        | on/off                                        | A space at the start of a word inserts a real space instead of being ignored.                                                       |
| quick end           | on/off                                        | Words mode: the test ends on the last word even if it is wrong.                                                                     |
| lazy mode           | on/off                                        | Replaces accents and special characters with base letters.                                                                          |
| composition display | off / below / replace                         | Shows the IME or dead-key composition: underlined, below the text, or in place.                                                     |
| layout              | default or a layout                           | Layout emulation. The description itself warns that it can break dead keys and alt layers and advises keeping it off.               |
| opposite shift mode | off / on / keymap                             | Forces the opposite-hand Shift. `keymap` is for firmware or software remapping (QMK and similar), where `on` cannot see the layout. |

The settings are mutually exclusive in code. Turning stop on error on clears
confidence mode and delete on error, for example.[^mt-meta]

### 3.5 Composition, IME and dead keys

The pattern across trainers:

- On Linux and macOS, browsers handle a dead-key sequence as an IME
  composition (`compositionstart`, `update`, `end`). A `keydown` with
  `key: "Dead"` comes first.
- On Windows, the dead key is usually invisible until the next key.
- Trainers that read only `keydown` therefore either miss the accented
  character or count the dead key as a stroke.
- Monkeytype moved to a composition-aware input. It has a "composition
  display" setting, and its layout emulation explicitly gives up on dead keys
  and AltGr layers.[^mt-meta]
- A 2021 request asked to exclude dead keys from accuracy.[^mt-1920]
- Keybr's forward emulation synthesises characters from codes and has its own
  dead-key model per layout.[^kb-custom] Duplicated or missing accents on some
  OS and browser combinations are still open (section 5).

### 3.6 French typography handling

- Monkeytype added a space before `!`, `?`, `:` and `;` for French
  punctuation in 2020.[^mt-622]
- Its "remove fancy typography" option for custom texts did not normalise
  figure space or narrow no-break space (U+202F) at the time of the
  report.[^mt-1848]
- A non-breaking hyphen was not accepted for a hyphen-minus.[^mt-8238]
- An ellipsis typed as one character against three dots was
  reported.[^mt-4792]
- `œ` cannot be produced on standard French keyboards, so French tests
  containing `œuvre` are failed. An open issue asks that `o` then `e`
  match.[^mt-7921] An earlier issue raised `œ` and `æ` in quotes.[^mt-5437]

## 4. Product-site patterns

This is a neutral summary of what each site shows and how it explains
itself.

### Typing trainers

- **Monkeytype.**
  - The product is the landing page: the test is the home page, and the
    README calls the design minimalistic, with optional ads and a focus
    mode.[^mt-readme]
  - Discovery happens through settings, each with an inline description (the
    descriptions quoted in section 3.4 are rendered in the UI from
    `metadata.tsx`).
  - Social proof comes from leaderboards and the 21k-star GitHub
    repository.[^mt-readme]
- **Keybr.**
  - The README opens with "not (just) a typing test", a screenshot and a
    bulleted list of distinctive features (per-key stats, weakest-key focus,
    target speed, letter unlock, lesson prediction), then a progress-graph
    image.
  - Contribution entry points follow: add a keyboard, add a language,
    translate, Discord.[^kb-readme]
  - The site has an in-app guided tour (`PracticeTour.tsx` exists in the
    source; its content was not read).
- **TypingClub and Typing.com.**
  - Both lead with education and scale numbers. TypingClub claims 23M+
    students and 50k+ schools; Typing.com claims 87M+ students and 950k+
    teachers.
  - Both list teacher tools, privacy certifications (Typing.com lists SOC 2
    and 1EdTech) and accessibility.[^tclub][^tc-home][^tc-a11y]
- **Typelit.** Books are the hook: 80+ public-domain titles, ranks, and a
  "State of Typing" report as content marketing.[^typelit]

### Layout sites

- **ergol.org.**
  - Navigation: Présentation, Installation, Alternatives (Bépo, Erglace,
    Lafayette, Hypergol), Claviers (full-size, compact, Arsenik, Selenium),
    an Analyseur page (`/stats/`), FAQ and glossary, and an "Apprendre" page
    with its trainer.
  - Also: testimonials, an "Ailleurs" page of press, blog and conference
    mentions, articles, RSS, Mastodon and Discord.[^ergol]
  - The site states superiority claims over Bépo for French and Dvorak for
    English; no data backs them on the home page itself.[^ergol]
- **bepo.fr.** A wiki: presentation with a supported-character list and an
  online tester, installation per OS, learning (trainer list plus advice),
  base and full layout maps, an AZERTY versus bépo row and hand load chart,
  similar projects, and the Ergodis association.[^bepo-home][^bepo-learn]
- **colemak.com.**
  - A short pitch with headline ratios against QWERTY: about 2.2× less finger
    movement, about 35× more home-row-only words, about 16× less same-hand
    row jumping.
  - Low switching cost: only 2 keys change hands, and undo, cut, copy and
    paste stay in place.
  - Pre-installation status per OS, a "Try out" converter, and links to
    Monkeytype and Typeracer for practice.[^colemak]
- **Colemak Mod-DH.** Rationale ("what's wrong with standard Colemak"),
  diagrams for ISO, ANSI and matrix boards, change lists from Colemak and from
  QWERTY, a centre-column usage table, and analysis, compare and model
  tools.[^colemak-dh]
- **workmanlayout.org.** A long-form essay: the problem, design, pros and
  cons, key-usage visualisations, and tests on public-domain books with
  middle-column, pinky and distance figures.[^workman]
- **cyanophage.**
  - A sortable statistics table across many layouts: SFB, skip bigrams,
    lateral stretch, scissors, effort, finger and row usage, and trigram
    classes.
  - "Compare selected" and per-layout "Edit" links open a playground with the
    layout encoded in the URL.
  - The playground offers 14 corpora, French included.[^cyano][^cyano-pg]
- **Oxeylyzer.** A CLI REPL plus a Tauri GUI. It generates and improves
  layouts with configurable weights (fspeed, DSFB ratio, scissors, rolls,
  redirects), supports pinned keys, and documents how to model French
  accents with a dead key or simulated presses. Licence Apache-2.0.[^oxey]
- **Genkey.** Analyser and generator behind Semimak. Version 1.2 is declared
  final, and its README points to Oxeylyzer and Keymui as
  successors.[^genkey]
- **keyboard-layout-editor.** A web editor for key position and appearance.
  Saved layouts use a serialised format that the separate `kle-serial`
  project reads; 159 issues were open on the access date.[^kle]

### Remapper and firmware products

- **Espanso.**
  - The hero states the problem ("Tired of typing the same sentences"),
    followed by a feature list (search bar, dates and emojis, packages,
    shell scripts, forms, file-based config, GPL-3.0, cross-platform),
    testimonials, a star button and donations.[^espanso]
  - The docs open with a hands-on first expansion (`:espanso`), a diagram of
    a match, the config folder layout per OS, a first custom match, then
    packages.
  - The sidebar runs Installation, Getting started, Matches (with forms,
    regex and variables), Configuration, Packages, Sync, Troubleshooting, CLI
    and Security.[^espanso-docs]
- **Kanata.**
  - The README runs: what it does, a short demo video, an **online
    simulator** to test configs, why it is useful, usage per OS, notable
    features, a similar-projects list (QMK, KMonad, keyd, Karabiner and
    others), and a dedicated KMonad comparison document.[^kanata]
- **ZMK.** The landing page is minimal: hero, three features (Zephyr base,
  MIT licence, wireless first), "Get started", Discord and Mastodon. It has no
  demo or comparison.[^zmk]
- **Karabiner-Elements.**
  - Hero and download button, three feature blocks, and downloads matched to
    macOS versions.
  - Example rule types (diamond cursor, Emacs bindings) link to a community
    gallery of complex modifications. Sponsors are listed.[^karabiner]

### Common patterns

- **Live product as demo.** Monkeytype and Keybr, and in the remapper world
  Kanata's simulator.
- **Headline ratios against QWERTY.** Colemak and Workman.
- **Per-OS install blocks.** Bépo, Colemak, Workman and Karabiner.
- **Alternatives or similar-projects pages.** ergol.org, Kanata and Genkey.
- **Testimonials and press.** Espanso and ergol.org.
- **Contribution and community calls.** Keybr, Kanata and ZMK.

Animated GIFs are rarer than expected. Espanso, ZMK and Karabiner show none on
the pages read, and Kanata links one video.

## 5. Edge cases reported by users

| Area                                          | Report                                                                                                                                                                                                      | Source                                            |
| --------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------- |
| Dead key cancel (Windows)                     | Canadian French cedilla dead key then Backspace: Firefox inserts `¸` and marks an error; Chromium deletes the previous character instead. On Linux the accent shows as pending and cancels. Open, Oct 2026. | Monkeytype #8485 [^mt-8485]                       |
| Dead key plus Ctrl+Backspace                  | Ctrl+Backspace after priming a diacritic misbehaves (Slovak and Czech), while plain Backspace works. Open.                                                                                                  | Monkeytype #7050 [^mt-7050]                       |
| Dead keys on Linux with Bépo                  | Words with `^` not registered; `ê`, `ô` and `î` impossible, Bépo on Linux. Closed, 2020.                                                                                                                    | Monkeytype #531 [^mt-531]                         |
| Dead key timing (Linux)                       | A fast dead key then base letter (Greek tonos) fails on Linux but not on Windows. Closed, 2025.                                                                                                             | Monkeytype #6799 [^mt-6799]                       |
| Dead key duplicates                           | Dead-key accents (for example `^` then `i`) counted as two letters in French tests (Ubuntu, Firefox, Programmer Dvorak). Open.                                                                              | Keybr #51 [^kb-51]                                |
| Dead keys on Android with a physical keyboard | Spanish dead-key accents not registered from a Bluetooth keyboard on Android. Open, Dec 2026.                                                                                                               | Keybr #664 [^kb-664]                              |
| US-International apostrophe                   | `'` waits for the next key, so it is scored as an error. Closed.                                                                                                                                            | Monkeytype #1701 [^mt-1701]                       |
| AltGr                                         | Polish AltGr+`.` (dot above) read as whitespace, skipping the word (Ubuntu, Firefox and Chromium). Closed. Also "cannot write AltGr+ characters" (#504).                                                    | Monkeytype #4434 [^mt-4434], #504 [^mt-504]       |
| AltGr or modifier state                       | German `ä` via AltGr+`q` always registers as `Ä`. Open.                                                                                                                                                     | Keybr #532 [^kb-532]                              |
| IME preedit                                   | Fcitx5 with preedit composition cannot type in Firefox. Open.                                                                                                                                               | Monkeytype #5979 [^mt-5979]                       |
| IME errors                                    | Japanese IME produces "errors" on every keystroke. Open.                                                                                                                                                    | Monkeytype #3597 [^mt-3597]                       |
| Layout emulation mismatch                     | Ergo-L emulation: keys light up on the on-screen keyboard but the cursor does not move. Closed, 2024.                                                                                                       | Keybr #264 [^kb-264]                              |
| Layout emulation mismatch                     | French layouts (Optimot, Ergopti): only the OS layout's keys advance the cursor; emulation reported broken. Open, Feb 2025.                                                                                 | Keybr #386 [^kb-386]                              |
| Layout emulation mismatch                     | German Bone: emulation works on the on-screen keyboard only; both emulation toggles greyed out. Open.                                                                                                       | Keybr #241 [^kb-241]                              |
| Emulation and dead keys                       | Monkeytype's own setting text warns that emulation can break dead keys and alt layers.                                                                                                                      | metadata.tsx [^mt-meta]                           |
| Remapped hardware                             | Opposite-shift `on` does not work under QMK or software remapping; a `keymap` mode exists for that case.                                                                                                    | metadata.tsx [^mt-meta]                           |
| Key repeat                                    | Auto-repeat in zen mode froze the site and corrupted account stats. Closed. Keybr users ask for Backspace hold-to-repeat, since the trainer does not use a real text box.                                   | Monkeytype #1316 [^mt-1316], Keybr #307 [^kb-307] |
| Mobile auto-capitalisation                    | Android keyboards (SwiftKey) capitalise each word after space. Closed.                                                                                                                                      | Monkeytype #4388 [^mt-4388]                       |
| Mobile clipboard and keyboard paste           | Gboard clipboard insertion is not detected as paste, giving absurd results. Closed, 2026.                                                                                                                   | Monkeytype #7374 [^mt-7374]                       |
| Mobile Backspace                              | Backspace does nothing on Chromium-based Android browsers; it works in Firefox. Open.                                                                                                                       | Keybr #399 [^kb-399]                              |
| Mobile IME                                    | Korean not working on iPhone. Open since 2022.                                                                                                                                                              | Monkeytype #3509 [^mt-3509]                       |
| Browser autofill and autocomplete             | Edge "saved personal info" popup appears on every space. Closed, 2024. Autocomplete popups appeared while typing. Closed, 2022.                                                                             | Monkeytype #5472 [^mt-5472], #3479 [^mt-3479]     |
| Browser extension or shield                   | Brave Shields blocking the cookie popup causes issues. Open. Dark-mode extensions can break CSS, which the site's own fallback page mentions.                                                               | Monkeytype #5179 [^mt-5179]                       |
| No-break space                                | NBSP produced by holding RAlt while hitting space (programmable board) is scored as an error. Open.                                                                                                         | Keybr #467 [^kb-467]                              |
| French typographic spaces                     | French needs a space before `! ? : ;` (fixed, 2020). The "remove fancy typography" option did not normalise U+202F or figure space.                                                                         | Monkeytype #622 [^mt-622], #1848 [^mt-1848]       |
| Apostrophe and punctuation variants           | Custom text with `’` and `…`: the ellipsis was detected as three dots. Non-breaking hyphen not accepted for `-`.                                                                                            | Monkeytype #4792 [^mt-4792], #8238 [^mt-8238]     |
| Ligatures                                     | `œ` impossible on French keyboards, and `o` then `e` is not accepted. Open, May 2026. Earlier: `œ` and `æ` in quotes.                                                                                       | Monkeytype #7921 [^mt-7921], #5437 [^mt-5437]     |
| Missing French letters                        | French lessons lack `à` and `ù` (#97), `w` (#134) and `k` (#280). Users ask for better accent coverage (#16), French text on a QWERTY layout (#251) and an option to drop uppercase `É` (#448).             | Keybr [^kb-fr-issues]                             |
| Two-stroke characters                         | Accented letters typed with two keys are held to the same per-character speed target.                                                                                                                       | Keybr #242 [^kb-242]                              |

## 6. Gaps for Ergotype and Ergopti Lab

Value is High, Med or Low; effort is S, M or L. Items already in the in-repo
P0 backlog (typography toggles, ignore accents, sounds, heatmap, Backspace
policy, letter-unlock ladder, and others) are not repeated unless new
evidence above changes their priority.

### Input correctness

These items come from the edge cases in section 5.

- **Stroke-cost-aware speed per character.** Score `ê` or `à` on Ergopti or
  Bépo against its key count (a dead key is 2 strokes; the Ergoptia ★ or
  magic key may be 1) instead of a flat target. This answers Keybr #242.
  Value: High. Effort: M.
- **Dead-key cancel semantics test matrix.** Cover dead key then Backspace,
  then Ctrl+Backspace, then Space, then a non-combining key, on Windows,
  macOS and Linux × Chromium, Firefox and WebKit, in the e2e suite. Every
  Monkeytype and Keybr dead-key bug above is a browser × OS cell. Value: High.
  Effort: M.
- **Reverse emulation mode.** Trust the character and fix the key position,
  as Keybr does. It serves learners whose Kanata, QMK or ZMK firmware or the
  Ergoptia driver already remaps, so the keyboard highlights the right key.
  Value: High. Effort: S.
- **Composition display option.** Underline, below or replace for a pending
  dead key, as in Monkeytype. Value: Med. Effort: S.
- **`o` + `e` → `œ` and `a` + `e` → `æ` equivalence**, opt-in, for layouts
  that cannot type the ligature (Monkeytype #7921). Make it default-on only
  when the selected layout has no ligature. Value: Med. Effort: S.
- **NBSP and U+202F produced by accident.** Treat a no-break space as a
  match when the layout's space key can emit it with a held modifier (Keybr
  #467). Value: Med. Effort: S.
- **Mobile and soft-keyboard guard.** Detect multi-character insertions (paste
  or IME commit) and either accept them as typed text or flag them. Set
  `autocapitalize`, `autocorrect`, `autocomplete` and `spellcheck` off on the
  field (Monkeytype #4388, #7374 and #5472). Value: Med. Effort: S.
- **Key-repeat policy.** Ignore OS auto-repeat for scored characters and allow
  it for Backspace (Monkeytype #1316, Keybr #307). Value: Low. Effort: S.

### Measures and learning

- **Monkeytype-compatible measures.** Show wpm (correct words), raw,
  event-log accuracy (corrected errors still count) and consistency =
  `kogasa(CoV of per-second burst)`. Ergotype numbers then compare one to one
  with what learners already know. Document the definitions next to the
  result. Value: High. Effort: S.
- **"Recover keys" option and focused key.** Keybr's distinction between
  best confidence and current confidence avoids re-locking letters, and the
  single weakest key is over-weighted. Value: Med. Effort: S, once the unlock
  ladder exists.
- **Lessons-remaining projection.** Fit a regression over each key's last 30
  samples, as Keybr does. It is motivating for layout switchers. Value: Med.
  Effort: M.
- **Opposite-Shift and modifier-hand drill.** Monkeytype's opposite-shift
  mode, extended to Ergoptia tap-holds (the home-row-mod hand). Value: Med.
  Effort: M.
- **Hotstring- and magic-key-aware drills.** Count a hotstring's expansion or
  a repeat key (★) as saved strokes and show strokes per character. No
  competitor can do this. The Ergoptia trainer window already reads driver
  text, so the measure is the next step. Value: High. Effort: M.
- **Bigram and trigram pass thresholds** (ngram-type style), using the Lab's
  corpus counts per language, French included. Value: Med. Effort: S.

### Product site and Lab

- **Try-it-now widget on the product site.** An embedded Ergotype or keyviz
  widget that emulates Ergopti on the visitor's current layout, in the spirit
  of Kanata's simulator and Monkeytype's test-as-home-page. Value: High.
  Effort: M.
- **Headline comparison block.** Colemak- and Workman-style figures (SFB,
  finger distance, home-row share) against AZERTY, Bépo, Ergo-L and Optimot,
  computed live by the Lab analyser from a stated corpus. It should be
  reproducible and linked to the analyser page rather than quoted as static
  claims. Value: High. Effort: S.
- **Sortable multi-layout stats table with "compare selected"** and a
  URL-encoded layout in the Lab, as on cyanophage. Value: Med. Effort: M.
- **"Alternatives" and "Elsewhere" pages** (ergol.org pattern). Present
  neighbouring layouts fairly and collect press and talks. Value: Med.
  Effort: S.
- **Hands-on getting started** (Espanso pattern). After install, prompt the
  user to type one hotstring and see it expand, then explain where config
  lives per OS. Value: High. Effort: S.
- **KLE and Oxeylyzer interop.** Import a KLE JSON geometry and export
  Oxeylyzer or Genkey layout files from the Lab. Oxeylyzer's documented French
  accent modelling could be mirrored for cross-checking. Value: Med.
  Effort: M.
- **Leaderboards and anti-cheat.** Low fit: Ergotype is a learning tool, and
  server validation is heavy. Value: Low. Effort: L.
- **Accounts and sync.** Competitors need them for history. Local
  export/import, already in the backlog, covers most of the value without a
  server. Value: Low. Effort: L.

[^a1]: Monkeytype source configuration and modes, no lesson engine found: https://raw.githubusercontent.com/monkeytypegame/monkeytype/master/frontend/src/ts/constants/default-config.ts (accessed 2026-12-21)

[^mt-meta]: Monkeytype setting metadata (descriptions of layout, stop on error, delete on error, confidence, freedom, strict space, quick end, lazy mode, composition display, opposite shift): https://github.com/monkeytypegame/monkeytype/blob/master/frontend/src/ts/config/metadata.tsx (accessed 2026-12-21)

[^mt-layouts]: Monkeytype layout list (includes bepo, ergol, ergopti, optimot): https://github.com/monkeytypegame/monkeytype/blob/master/packages/schemas/src/layouts.ts (accessed 2026-12-21)

[^mt-lang]: Monkeytype language list (French word lists): https://github.com/monkeytypegame/monkeytype/blob/master/packages/schemas/src/languages.ts (accessed 2026-12-21)

[^mt-numbers]: Monkeytype `calculateWpm` and `kogasa`: https://github.com/monkeytypegame/monkeytype/blob/master/packages/util/src/numbers.ts (accessed 2026-12-21)

[^mt-stats]: Monkeytype result statistics (wpm, raw, accuracy, consistency, char stats): https://github.com/monkeytypegame/monkeytype/blob/master/packages/event-log/src/stats.ts (accessed 2026-12-21)

[^mt-gloss]: Monkeytype glossary (result chart, history chart, activity): https://github.com/monkeytypegame/monkeytype/blob/master/GLOSSARY.md (accessed 2026-12-21); burst heatmap component: https://github.com/monkeytypegame/monkeytype/blob/master/frontend/src/ts/components/pages/test/result/ResultWordsHistory.tsx (accessed 2026-12-21)

[^mt-readme]: Monkeytype README (features, GPL-3.0, optional ads, about 21k stars): https://github.com/monkeytypegame/monkeytype (accessed 2026-12-21)

[^mt-release]: Monkeytype releases mentioning anticheat and leaderboard opt-out: https://www.github.com/monkeytypegame/monkeytype/releases?page=7 (accessed 2026-12-21); server-side "Result data doesn't make sense" rejections: https://github.com/monkeytypegame/monkeytype/issues/8224 (accessed 2026-12-21)

[^mt-1920]: https://github.com/monkeytypegame/monkeytype/issues/1920 (accessed 2026-12-21)

[^mt-622]: https://github.com/monkeytypegame/monkeytype/issues/622 (accessed 2026-12-21)

[^mt-1848]: https://github.com/monkeytypegame/monkeytype/issues/1848 (accessed 2026-12-21)

[^mt-8238]: https://github.com/monkeytypegame/monkeytype/issues/8238 (accessed 2026-12-21)

[^mt-4792]: https://github.com/monkeytypegame/monkeytype/issues/4792 (accessed 2026-12-21)

[^mt-7921]: https://github.com/monkeytypegame/monkeytype/issues/7921 (accessed 2026-12-21)

[^mt-5437]: https://github.com/monkeytypegame/monkeytype/issues/5437 (accessed 2026-12-21)

[^mt-8485]: https://github.com/monkeytypegame/monkeytype/issues/8485 (accessed 2026-12-21)

[^mt-7050]: https://github.com/monkeytypegame/monkeytype/issues/7050 (accessed 2026-12-21)

[^mt-531]: https://github.com/monkeytypegame/monkeytype/issues/531 (accessed 2026-12-21)

[^mt-6799]: https://github.com/monkeytypegame/monkeytype/issues/6799 (accessed 2026-12-21)

[^mt-1701]: https://github.com/monkeytypegame/monkeytype/issues/1701 (accessed 2026-12-21)

[^mt-4434]: https://github.com/monkeytypegame/monkeytype/issues/4434 (accessed 2026-12-21)

[^mt-504]: https://github.com/monkeytypegame/monkeytype/issues/504 (accessed 2026-12-21)

[^mt-5979]: https://github.com/monkeytypegame/monkeytype/issues/5979 (accessed 2026-12-21)

[^mt-3597]: https://github.com/monkeytypegame/monkeytype/issues/3597 (accessed 2026-12-21)

[^mt-1316]: https://github.com/monkeytypegame/monkeytype/issues/1316 (accessed 2026-12-21)

[^mt-4388]: https://github.com/monkeytypegame/monkeytype/issues/4388 (accessed 2026-12-21)

[^mt-7374]: https://github.com/monkeytypegame/monkeytype/issues/7374 (accessed 2026-12-21)

[^mt-3509]: https://github.com/monkeytypegame/monkeytype/issues/3509 (accessed 2026-12-21)

[^mt-5472]: https://github.com/monkeytypegame/monkeytype/issues/5472 (accessed 2026-12-21)

[^mt-3479]: https://github.com/monkeytypegame/monkeytype/issues/3479 (accessed 2026-12-21)

[^mt-5179]: https://github.com/monkeytypegame/monkeytype/issues/5179 (accessed 2026-12-21)

[^kb-readme]: Keybr README (features, AGPL-3.0, contribution links): https://github.com/aradzie/keybr.com (accessed 2026-12-21)

[^kb-guided]: Keybr guided lesson (unlock loop, focused key, natural words): https://github.com/aradzie/keybr.com/blob/master/packages/keybr-lesson/lib/guided.ts (accessed 2026-12-21)

[^kb-target]: Keybr confidence: https://github.com/aradzie/keybr.com/blob/master/packages/keybr-lesson/lib/target.ts (accessed 2026-12-21)

[^kb-settings]: Keybr lesson settings (target speed 175, range 75 to 750, recover keys, alphabet size): https://github.com/aradzie/keybr.com/blob/master/packages/keybr-lesson/lib/settings.ts (accessed 2026-12-21)

[^kb-keystats]: Keybr per-key statistics and smoothing filter: https://github.com/aradzie/keybr.com/blob/master/packages/keybr-result/lib/keystats.ts (accessed 2026-12-21)

[^kb-lr]: Keybr learning rate: https://github.com/aradzie/keybr.com/blob/master/packages/keybr-lesson/lib/learningrate.ts (accessed 2026-12-21)

[^kb-emul]: Keybr forward and reverse emulation: https://github.com/aradzie/keybr.com/blob/master/packages/keybr-textinput-events/lib/emulation.ts (accessed 2026-12-21)

[^kb-esettings]: Keybr emulation enum: https://github.com/aradzie/keybr.com/blob/master/packages/keybr-keyboard/lib/settings.ts (accessed 2026-12-21)

[^kb-custom]: Keybr custom keyboard guide: https://github.com/aradzie/keybr.com/blob/master/docs/custom_keyboard.md (accessed 2026-12-21)

[^kb-layout]: Keybr layout list: https://github.com/aradzie/keybr.com/blob/master/packages/keybr-keyboard/lib/layout.ts (accessed 2026-12-21)

[^kb-381]: Keybr PR #381 adding Ergopti: https://app.semanticdiff.com/gh/aradzie/keybr.com/pull/381/overview (accessed 2026-12-21)

[^kb-premium]: Premium accounts exist (issue about premium page layout): https://github.com/aradzie/keybr.com/issues/45 (accessed 2026-12-21); price Unknown.

[^kb-cheat]: Keybr user group thread on WPM limits and anti-cheat ideas: https://groups.google.com/g/keybr/c/5DWLHiYNwvs (accessed 2026-12-21); speed exploit issue: https://github.com/aradzie/keybr.com/issues/526 (accessed 2026-12-21)

[^kb-groups]: https://groups.google.com/g/keybr/c/aE4RNYMQxmQ (accessed 2026-12-21), via search summary

[^kb-242]: https://github.com/aradzie/keybr.com/issues/242 (accessed 2026-12-21)

[^kb-51]: https://github.com/aradzie/keybr.com/issues/51 (accessed 2026-12-21)

[^kb-664]: https://github.com/aradzie/keybr.com/issues/664 (accessed 2026-12-21)

[^kb-532]: https://github.com/aradzie/keybr.com/issues/532 (accessed 2026-12-21)

[^kb-264]: https://github.com/aradzie/keybr.com/issues/264 (accessed 2026-12-21)

[^kb-386]: https://github.com/aradzie/keybr.com/issues/386 (accessed 2026-12-21)

[^kb-241]: https://github.com/aradzie/keybr.com/issues/241 (accessed 2026-12-21)

[^kb-307]: https://github.com/aradzie/keybr.com/issues/307 (accessed 2026-12-21)

[^kb-399]: https://github.com/aradzie/keybr.com/issues/399 (accessed 2026-12-21)

[^kb-467]: https://github.com/aradzie/keybr.com/issues/467 (accessed 2026-12-21)

[^kb-fr-issues]: https://github.com/aradzie/keybr.com/issues/97, https://github.com/aradzie/keybr.com/issues/134, https://github.com/aradzie/keybr.com/issues/280, https://github.com/aradzie/keybr.com/issues/16, https://github.com/aradzie/keybr.com/issues/251, https://github.com/aradzie/keybr.com/issues/448 (all accessed 2026-12-21)

[^lemmy]: Learner anecdote on Keybr confidence and French: https://lemmy.nekusoul.de/post/49816/357234 (accessed 2026-12-21), via search summary

[^hn-44353576]: https://hn.nuxt.dev/item/44353576 (accessed 2026-12-21), via search summary; 2015 Keybr HN thread: https://news.ycombinator.com/item?id=9578423 (accessed 2026-12-21)

[^tc-home]: https://www.typing.com/ (accessed 2026-12-21)

[^tc-plus]: https://www.typing.com/plus and https://support.typing.com/en/articles/9045185 (accessed 2026-12-21)

[^tc-a11y]: https://typing.com/accessibility (accessed 2026-12-21)

[^tclub]: https://www.typingclub.com/ (accessed 2026-12-21)

[^ngram]: https://github.com/ranelpadon/ngram-type (accessed 2026-12-21)

[^ngram-fr]: https://github.com/edmundlam/ngram-type-fr (accessed 2026-12-21), existence only

[^typelit]: https://www.typelit.io/ (accessed 2026-12-21)

[^keymash]: Third-party description of Keymash modes (official site returned an empty page): https://www.seeles.ai/games/puzzle/keymash-io-multiplayer-typing-racing-game (accessed 2026-12-21)

[^ducktypist]: https://ergol.org/dactylo/ (accessed 2026-12-21)

[^taptouche]: Tap'Touche description (Druide, web app, free limited trial, French and English): https://www.francoischarron.com/entrainezvous-a-taper-efficacement-et-gratuitement-avec-taptouche/-/T5nIub7Ods/ and https://www.clubic.com/telecharger-fiche606847-tap-touche.html (accessed 2026-12-21), via search summary

[^bepo-learn]: https://bepo.fr/wiki/Apprentissage (accessed 2026-12-21)

[^bepo-home]: https://bepo.fr/wiki/Accueil (accessed 2026-12-21)

[^ergol]: https://ergol.org/ (accessed 2026-12-21)

[^colemak]: https://colemak.com/ (accessed 2026-12-21)

[^colemak-dh]: https://colemakmods.github.io/mod-dh/ (accessed 2026-12-21)

[^workman]: https://workmanlayout.org/ (accessed 2026-12-21)

[^cyano]: https://cyanophage.github.io/ (accessed 2026-12-21)

[^cyano-pg]: https://cyanophage.github.io/playground.html (accessed 2026-12-21)

[^oxey]: https://github.com/O-X-E-Y/oxeylyzer (accessed 2026-12-21)

[^genkey]: https://github.com/semilin/genkey (accessed 2026-12-21)

[^kle]: https://github.com/ijprest/keyboard-layout-editor (accessed 2026-12-21)

[^espanso]: https://espanso.org/ (accessed 2026-12-21)

[^espanso-docs]: https://espanso.org/docs/get-started/ (accessed 2026-12-21)

[^kanata]: https://github.com/jtroo/kanata (accessed 2026-12-21)

[^zmk]: https://zmk.dev/ (accessed 2026-12-21)

[^karabiner]: https://karabiner-elements.pqrs.org/ (accessed 2026-12-21)
