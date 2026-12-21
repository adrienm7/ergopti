<!-- packages/features/hotstrings/docs/research/text-expansion.md -->

# Text expansion and hotstrings: competitor research

## 1. Scope and method

This note compares the text-expansion (hotstring) features of eleven tools that
overlap with the Ergoptia hotstring engine: Espanso, AutoHotkey v2 hotstrings,
TextExpander, aText, Typinator, Beeftext, PhraseExpress, Alfred snippets,
Raycast snippets, macOS built-in text replacements and Breevy. It focuses on
behaviour that a hotstring engine must get right and that tests should pin
down: when a trigger fires, word-boundary rules, case propagation, end
characters, recognizer reset, backspace undo and the injection method.

Method: official documentation, changelogs and help centres were read first;
GitHub issues (mainly `espanso/espanso`, the only large public tracker in this
set), vendor community forums and the AutoHotkey forum were then searched for
user-reported edge cases. All sources were accessed on 2026-12-21. Sources are
numbered `[Sn]`; the full URL list with access dates is in section 6. Every
table cell and every claim refers to at least one source. "Unknown" means the
behaviour could not be verified from a public source during this research,
not that the feature is absent. Claims made by a vendor about a competitor are
flagged as such. Text is paraphrased; no long passages are quoted.

Some vendor pages (Typinator help centre, PhraseExpress autotext docs, the
Breevy site) refused automated access (HTTP 403/404/503); facts for those tools
come from search-engine extracts of the same official pages and are marked
when that is the case.

## 2. Feature matrices

Legend: Yes / No / Partial / Unknown. Column keys:
ESP = Espanso, AHK = AutoHotkey v2 hotstrings, TE = TextExpander,
aT = aText, TYP = Typinator, BT = Beeftext, PE = PhraseExpress,
ALF = Alfred snippets, RAY = Raycast snippets, MAC = macOS text
replacements, BRV = Breevy.

### 2.1 Triggering and matching

| Feature                                   | ESP                                                      | AHK                               | TE                                 | aT                   | TYP                            | BT           | PE                                                | ALF                 | RAY                                        | MAC     | BRV     | Sources                               |
| ----------------------------------------- | -------------------------------------------------------- | --------------------------------- | ---------------------------------- | -------------------- | ------------------------------ | ------------ | ------------------------------------------------- | ------------------- | ------------------------------------------ | ------- | ------- | ------------------------------------- |
| Immediate trigger (no end char)           | Yes                                                      | Yes (`*`)                         | Yes                                | Yes                  | Yes                            | Yes          | Yes                                               | Yes                 | Yes                                        | Unknown | Unknown | S1 S4 S10 S12 S13 S16 S18 S21 S23 S25 |
| Trigger on end char / delimiter           | Partial (`word: true` needs a separator, separator kept) | Yes (default)                     | Yes                                | Yes                  | Yes                            | Unknown      | Yes                                               | Unknown             | Yes                                        | Unknown | Unknown | S1 S4 S10 S12 S13 S18 S23             |
| Keep vs drop the end char                 | Unknown                                                  | Yes (`O`)                         | Yes                                | Unknown              | Unknown                        | Unknown      | Yes                                               | Unknown             | Yes                                        | Unknown | Unknown | S4 S10 S18 S23                        |
| Configurable end-char / separator set     | Yes (`word_separators`)                                  | Yes (`EndChars`, global only)     | Yes (30+ keys)                     | Unknown              | Unknown                        | Unknown      | Yes (custom set)                                  | Unknown             | Unknown                                    | No      | Unknown | S2 S4 S5 S10 S18                      |
| Left-boundary rule (word start only)      | Yes (`left_word`)                                        | Yes (default, off with `?`)       | Partial ("Expand when" group rule) | Yes ("placed after") | Yes (word break)               | Yes (Strict) | Yes ("start of word")                             | Unknown             | Yes                                        | Unknown | Unknown | S1 S4 S11 S12 S13 S16 S18 S23         |
| Fire inside a word                        | Yes (default for plain triggers)                         | Yes (`?`)                         | Partial                            | Yes                  | Yes ("Expand on Match")        | Yes (Loose)  | Yes ("middle of word")                            | Unknown             | Partial (Mac only; Windows toggle removed) | Unknown | Unknown | S1 S4 S12 S13 S16 S18 S23 S24         |
| Case-sensitive matching option            | Unknown                                                  | Yes (`C`)                         | Yes                                | Unknown              | Yes                            | Unknown      | Yes                                               | Yes (case as typed) | Unknown                                    | Unknown | Unknown | S4 S10 S13 S18 S21                    |
| Case propagation (Capitalised / ALL CAPS) | Yes (`propagate_case`, `uppercase_style`)                | Yes (default; off with `C1`)      | Yes ("Adapt to case")              | Unknown              | Yes ("Case affects expansion") | Unknown      | Partial (SmartCase; all caps needs expert option) | No                  | Unknown                                    | Unknown | Unknown | S1 S4 S9 S10 S13 S18 S21              |
| Recognizer reset on mouse click           | Unknown                                                  | Yes (default, `NoMouse` disables) | Yes                                | Unknown              | Unknown                        | Unknown      | Unknown                                           | Unknown             | Unknown                                    | Unknown | Unknown | S4 S6 S11                             |
| Reset on arrow/navigation keys            | Unknown                                                  | Yes                               | Yes                                | Unknown              | Unknown                        | Unknown      | Unknown                                           | Unknown             | Unknown                                    | Unknown | Unknown | S4 S11                                |
| Reset after each trigger (option)         | Unknown                                                  | Yes (`Z`)                         | Unknown                            | Unknown              | Unknown                        | Unknown      | Unknown                                           | Unknown             | Unknown                                    | Unknown | Unknown | S4                                    |
| Backspace edits the match buffer          | Yes (`backspace_limit` 5)                                | Yes                               | Unknown                            | Unknown              | Unknown                        | Unknown      | Unknown                                           | Unknown             | Unknown                                    | Unknown | Unknown | S2 S4                                 |
| Backspace right after expansion undoes it | Yes (`undo_backspace`, not on all platforms)             | No (not built in)                 | Unknown                            | Unknown              | Unknown                        | Unknown      | Unknown                                           | Unknown             | Unknown                                    | Unknown | Unknown | S2 S4 S35                             |
| Regex triggers                            | Yes                                                      | No (needs a script)               | Unknown                            | Unknown              | Yes (Mac)                      | No           | Unknown                                           | No                  | No                                         | No      | Unknown | S7 S4 S29 S21 S25                     |
| Multiple triggers per snippet             | Yes (`triggers:`)                                        | Partial (stacked definitions)     | Unknown                            | Unknown              | Unknown                        | Unknown      | Unknown                                           | Unknown             | Unknown                                    | Unknown | Unknown | S1 S4                                 |
| Trigger length limit                      | 30-char regex buffer (configurable since 2.3.0)          | 40 chars                          | Unknown                            | Unknown              | Unknown                        | Unknown      | 32 chars                                          | Unknown             | No spaces/quotes in keyword                | Unknown | Unknown | S2 S4 S7 S18 S24                      |

### 2.2 Output and content

| Feature                                     | ESP                                                                                                                         | AHK                            | TE                               | aT                          | TYP     | BT                                    | PE                             | ALF                       | RAY                                  | MAC              | BRV     | Sources                |
| ------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------- | ------------------------------ | -------------------------------- | --------------------------- | ------- | ------------------------------------- | ------------------------------ | ------------------------- | ------------------------------------ | ---------------- | ------- | ---------------------- | --------------------- |
| Injection: typed keystrokes                 | Yes (`inject`)                                                                                                              | Yes (SendInput default)        | Unknown                          | Yes                         | Unknown | No                                    | Yes                            | Unknown                   | Unknown                              | n/a (native)     | Unknown | S2 S4 S15 S17 S20      |
| Injection: clipboard paste                  | Yes (`clipboard`)                                                                                                           | Partial (script)               | Yes (restore clipboard option)   | Yes (auto for long text)    | Unknown | Yes                                   | Yes                            | Unknown                   | Partial ("Response Time" clipboard)  | n/a              | Unknown | S2 S10 S15 S16 S20 S24 |
| Auto choice by length                       | Yes (`clipboard_threshold` 100)                                                                                             | No                             | Unknown                          | Yes                         | Unknown | No                                    | Unknown                        | Unknown                   | Unknown                              | n/a              | Unknown | S2 S15                 |
| Method configurable per snippet             | Yes (`force_mode`)                                                                                                          | Yes (`SI`/`SP`/`SE`, `T`, `R`) | Unknown                          | Unknown                     | Unknown | No                                    | Yes (output target per phrase) | Unknown                   | Unknown                              | n/a              | Unknown | S1 S4 S20              |
| Clipboard restored after paste              | Yes (`preserve_clipboard`)                                                                                                  | n/a                            | Yes (option)                     | Yes (option)                | Unknown | Yes (option to disable)               | Unknown                        | Unknown                   | Unknown                              | n/a              | Unknown | S2 S10 S15 S16         |
| Cursor placement                            | Yes (`$                                                                                                                     | $`, one per match)             | Partial (`{Left n}` in text)     | Yes (Position Cursor macro) | Unknown | Yes                                   | Unknown                        | Unknown                   | Yes (cursor placeholder)             | Yes (`{cursor}`) | No      | Unknown                | S1 S4 S26 S27 S21 S24 |
| Date / time variables                       | Yes                                                                                                                         | Partial (`X` function)         | Yes                              | Yes                         | Yes     | Unknown                               | Unknown                        | Yes                       | Yes                                  | No               | Unknown | S8 S4 S27 S28 S21 S24  |
| Clipboard variable                          | Unknown (not on variables page)                                                                                             | Partial (script)               | Unknown                          | Unknown                     | Yes     | Yes (`#{clipboard}`)                  | Yes (clipboard history)        | Yes                       | Yes                                  | No               | Unknown | S8 S16 S20 S21 S24 S27 |
| Shell / script execution                    | Yes (`shell`, `script`)                                                                                                     | Yes (`X`)                      | Yes (AppleScript, shell, JS)     | Yes                         | Unknown | Partial (PowerShell, per third party) | Unknown                        | Unknown                   | No                                   | No               | Unknown | S8 S4 S10 S28 S17      |
| Forms / fill-ins                            | Yes (`form`)                                                                                                                | Partial (script GUI)           | Yes                              | Yes                         | Yes     | Unknown                               | Unknown                        | Unknown                   | Partial (`{argument}` unverified)    | No               | Unknown | S8 S26 S28 S27 S18 S24 |
| Nested snippets                             | Yes (`type: match`)                                                                                                         | Partial (function calls)       | Unknown                          | Unknown                     | Unknown | Unknown                               | Unknown                        | Unknown                   | Unknown                              | No               | Unknown | S1 S4                  |
| Multi-line                                  | Yes                                                                                                                         | Yes (continuation sections)    | Yes                              | Yes                         | Yes     | Yes                                   | Yes                            | Yes                       | Yes                                  | Unknown          | Unknown | S1 S4 S27 S28          |
| Rich text / HTML / images                   | Yes (`markdown`, `html`, `image_path`)                                                                                      | No                             | Yes (Formatted Text)             | Yes                         | Yes     | No                                    | Yes                            | Yes                       | Unknown                              | No               | Unknown | S1 S10 S26 S28 S27 S21 |
| Expansion output re-triggers other snippets | No                                                                                                                          | No (send level 0)              | Unknown                          | Unknown                     | Unknown | Unknown                               | Unknown                        | Unknown                   | Unknown                              | Unknown          | Unknown | S1 S4                  |
| Timing knobs                                | Yes (`inject_delay`, `key_delay`, `pre_paste_delay` 300 ms, `restore_clipboard_delay` 300 ms, `evdev_modifier_delay` 10 ms) | Yes (`Kn`)                     | Partial (Paste Timeout, Windows) | Yes (restore delay)         | Unknown | Unknown                               | Unknown                        | Partial (slow key events) | Yes (Injection Delay, Response Time) | n/a              | Unknown | S2 S4 S10 S15 S21 S24  |

### 2.3 Scope, safety, platform and business

| Feature                                | ESP                                                    | AHK                            | TE                                     | aT                                                   | TYP                                            | BT                                   | PE                             | ALF                                 | RAY                                                | MAC                                  | BRV                            | Sources                                     |
| -------------------------------------- | ------------------------------------------------------ | ------------------------------ | -------------------------------------- | ---------------------------------------------------- | ---------------------------------------------- | ------------------------------------ | ------------------------------ | ----------------------------------- | -------------------------------------------------- | ------------------------------------ | ------------------------------ | ------------------------------------------- |
| Include/exclude apps                   | Yes (`filter_exec`/`filter_title`/`filter_class`)      | Yes (`#HotIf`)                 | Yes (all / except / only)              | Unknown                                              | Unknown                                        | Unknown                              | Unknown                        | Yes (excluded apps)                 | Yes (Disabled Applications)                        | Partial (per-app Substitutions menu) | Unknown                        | S3 S4 S10 S14 S21 S24 S22                   |
| Password field / secure input handling | Partial (blocked by macOS Secure Input; icon shows it) | Unknown                        | Unknown                                | Partial (blocked by Secure Input; menu insert works) | Unknown                                        | Unknown                              | Unknown                        | Yes (no expansion in secure fields) | Yes (1Password, Keychain excluded by default)      | Unknown                              | Unknown                        | S30 S15 S21 S24                             |
| Global on/off toggle key               | Yes (`toggle_key`, double press)                       | Yes (Suspend)                  | Yes (hotkey)                           | Unknown                                              | Unknown                                        | Unknown                              | Unknown                        | Unknown                             | Yes (master toggle)                                | Partial (per app)                    | Unknown                        | S2 S4 S11 S24 S22                           |
| Search UI                              | Yes (`search_shortcut` ALT+Space)                      | No                             | Yes                                    | Yes (Search snippets hotkey)                         | Yes                                            | Unknown                              | Yes (SmartComplete, menu)      | Yes                                 | Yes                                                | No                                   | Unknown                        | S2 S10 S15 S27 S18 S21 S24                  |
| Usage statistics                       | Unknown                                                | No                             | Partial (marketing shows hours saved)  | Unknown                                              | Unknown                                        | Unknown                              | Unknown                        | Unknown                             | Unknown                                            | No                                   | Unknown                        | S32                                         |
| Sync                                   | Unknown                                                | No                             | Yes (cloud account)                    | Yes (Dropbox, iCloud, OneDrive, GDrive)              | Yes (iCloud, Dropbox, OneDrive, WebDAV)        | Unknown                              | Unknown                        | Yes (preferences sync)              | Partial (Teams shared; Cloud Sync separate)        | Yes (iCloud, reported unreliable)    | Yes (Dropbox, per third party) | S2 S32 S28 S27 S21 S24 S22 S40 S37          |
| Sharing / import                       | Yes (Hub packages)                                     | No                             | Yes (teams)                            | Yes                                                  | Yes (import aText, TE)                         | Unknown                              | Unknown                        | Yes (export collection)             | Yes (import TE, aText, Espanso, PE, Alfred, macOS) | Partial (plist)                      | Unknown                        | S31 S28 S27 S21 S24                         |
| IME / dead-key compatibility           | Partial (several open bugs)                            | Partial (Java dead-key caveat) | Unknown                                | Unknown                                              | Unknown                                        | Unknown                              | Unknown                        | Unknown                             | Unknown                                            | Partial (CJK uses user dictionary)   | Unknown                        | S4 S33 S22                                  |
| Windows                                | Yes                                                    | Yes                            | Yes                                    | Yes                                                  | Yes (1.0, Nov 2026)                            | Yes                                  | Yes                            | No                                  | Yes (2.0 GA Aug 2026)                              | No                                   | Yes                            | S31 S32 S28 S29 S16 S20 S34 S37             |
| macOS                                  | Yes                                                    | No                             | Yes                                    | Yes                                                  | Yes                                            | No                                   | Yes (subset)                   | Yes                                 | Yes                                                | Yes                                  | No                             | S31 S32 S28 S27 S20 S21 S24 S22             |
| Linux X11                              | Yes                                                    | No                             | No                                     | No                                                   | No                                             | No                                   | No                             | No                                  | No                                                 | No                                   | No                             | S31 S19 S32                                 |
| Linux Wayland                          | Partial (experimental; no app filters)                 | No                             | No                                     | No                                                   | No                                             | No                                   | No                             | No                                  | No                                                 | No                                   | No                             | S19 S3                                      |
| Licence / price                        | Free, GPL-3                                            | Free, open source              | Free tier; Pro 5 USD/user/month annual | ~5 USD/yr or ~30 USD lifetime (third party)          | Basic one-time (Mac), Advanced/Business yearly | Free, open source (maintenance mode) | Free personal; paid commercial | Powerpack 40 GBP                    | Snippets in free plan                              | Bundled                              | 34.95 USD (third party)        | S31 S32 S38 S36 S27 S16 S17 S20 S39 S25 S37 |

## 3. How tricky behaviour is implemented

### 3.1 Espanso

- **Trigger model.** A match is a `trigger` plus `replace`. Plain triggers have
  no boundary requirement; they fire as soon as the last character is typed,
  even inside a word. The leading `:` is only a convention. The output of an
  expansion never triggers another match. [S1]
- **Word triggers.** `word: true` fires only if the trigger is surrounded by
  word separators. `left_word: true` only requires a separator before the
  trigger; `right_word: true` only after. [S1] The default `word_separators`
  are space, comma, period, `?`, `!`, CR, LF, tab, both quote types, form feed,
  all bracket types, `<`, `>`, `:`, `;` and the no-break space U+00A0. [S2]
  Note for French typography: the narrow no-break space U+202F is not in the
  default list. [S2]
- **Case.** `propagate_case: true` maps `alh`/`Alh`/`ALH` to
  `although`/`Although`/`ALTHOUGH`. For multi-word output only the first word
  is capitalised unless `uppercase_style: capitalize_words` is set. [S1]
- **Backspace.** `backspace_limit` (default 5) is the number of Backspace
  presses tracked to correct a typo inside a trigger. `undo_backspace`
  (default true) reverts an expansion when Backspace is the very next key; the
  docs say it is unavailable on some platforms or configurations and that
  disabling `keyboard_layout` may conflict with it. [S2] [S35]
- **Backends.** `backend: auto | clipboard | inject` (default `auto`). In
  `auto`, replacements longer than `clipboard_threshold` (100 chars) go
  through the clipboard. Per-match `force_mode: clipboard | keys` overrides
  this, recommended mainly for debugging and for Ctrl-key triggers where it
  avoids over-backspacing. [S1] [S2]
- **Timing defaults.** `inject_delay` and `key_delay` default to 0-1 ms
  depending on platform/app; `paste_shortcut` usually `CTRL+V`;
  `paste_shortcut_event_delay` 10 ms; `pre_paste_delay` 300 ms;
  `restore_clipboard_delay` 300 ms; `evdev_modifier_delay` 10 ms (raise it if
  letters get random case on Wayland); `post_form_delay` and
  `post_search_delay` 200 ms. [S2]
- **Toggle and search.** `toggle_key` (default OFF) disables/enables Espanso
  on a double press of CTRL, ALT, SHIFT, META or a left/right variant.
  `search_shortcut` defaults to ALT+Space; `search_trigger` (off by default)
  opens search by typing a keyword. [S2]
- **App-specific configs.** Files with `filter_title`, `filter_exec`,
  `filter_class` or `filter_os`; values are regexes. Only one app config is
  active at a time on top of `default.yml`; ties are resolved alphabetically
  by file name. `#detect#` shows the current window's values and `#acfg#` the
  active config. App configs are not supported on Wayland (KDE may work with
  `kdotool`). [S3] [S19]
- **Regex triggers.** Rust `regex` crate, named groups `(?P<name>...)` become
  variables. Match length is capped at 30 characters before v2.3.0 and is
  configurable with `max_regex_buffer_size` from 2.3.0. [S7] [S2]
- **Variables and forms.** `date`, `shell`, `script`, `echo`, `form`,
  `global`; nested matches with `type: match`; `depends_on` orders global
  variables; shell/script receive variables as `ESPANSO_<NAME>` environment
  variables. [S8] [S1]
- **Cursor.** `$|$` sets the caret after expansion; only one per match;
  auto-indenting editors may misplace it in multi-line output. [S1]
- **Linux.** Reads `/dev/input/eventX` and writes `/dev/uinput` on Wayland,
  needs `cap_dac_override` set by `setcap`; non-US layouts must be declared in
  `keyboard_layout` (rules/model/layout/variant/options); new keyboards need
  `espanso restart`. Wayland is labelled experimental. [S19] [S2]
- **macOS Secure Input.** When an app holds Secure Input (often a password
  manager), Espanso cannot expand; the menu-bar icon changes, and an
  experimental auto-fix exists for older macOS releases. [S30]

### 3.2 AutoHotkey v2 hotstrings

- **Default trigger.** An abbreviation fires when followed by an ending
  character. Default `EndChars`: `-()[]{}:;'"/\,.?!` plus Enter, Space and Tab.
  The set is global; `#Hotstring EndChars` or `Hotstring("EndChars", ...)`
  changes it for all hotstrings at once. [S4] [S5]
- **Options.** `*` immediate (no end char); `?` fire inside a word (after an
  alphanumeric); `B0` no auto-backspace; `C` case-sensitive; `C1` do not
  conform case; `Kn` key delay; `O` omit the ending character; `Pn` priority;
  `R` raw; `T` text mode (default for continuation sections; mutually
  exclusive with `R`); `S` exempt from Suspend; `SI`/`SP`/`SE` send mode; `X`
  execute an expression; `Z` reset the recognizer after each firing. `C` and
  `?` cannot be changed on an existing dynamic hotstring. [S4] [S5]
- **Case conformity (default).** If the abbreviation is typed in all caps,
  the replacement is sent in all caps (`BTW` gives `BY THE WAY`); if only the
  first letter is capitalised, the replacement's first letter is capitalised
  (`Btw` gives `By the way`); any other mix sends the replacement as written.
  `C1` turns this off. [S4]
- **Reset rules.** Left/right mouse clicks reset the recognizer by default
  (`#Hotstring NoMouse` or `Hotstring("MouseReset", 0)` disables);
  arrows, PgUp, PgDn, Home and End reset it; an active-window change resets
  it but is only detected on the next typed character, so an excursion that
  returns before typing is missed; `Hotstring("Reset")` resets explicitly.
  [S4] [S5]
- **Backspace.** User Backspace presses are taken into account by the
  recognizer, i.e. they remove the last buffered character. There is no
  built-in "undo expansion on Backspace". [S4]
- **Send mode and timing.** Default SendInput (falls back to SendEvent when
  SendInput is unavailable). With `SI`, `Kn` is ignored; with `SE` the
  default is `Sleep 0` between keys, `K-1` removes it. Under SendInput the
  replacement is limited to about 5000 characters. [S4]
- **Limits.** Abbreviation up to 40 characters; hotstrings ignore input
  generated by AutoHotkey itself by default (auto-replace uses send level 0);
  hotstrings are not monitored while an invisible InputHook blocks input; the
  first defined of several matching hotstrings wins; in some Java apps
  hotstrings may interfere with dead-key diacritics. [S4]
- **Changelog items relevant to tests.** 2.0.14 fixed `:B0*O:XY::Z`, which
  produced `XZ` instead of `XYZ`; 2.0.32 made hotstrings reject invalid options
  instead of ignoring them and fixed `S` swallowing the next option
  character; 2.0.9 fixed stacking of `X` hotstrings. [S6]
- **Community race workaround.** A forum library ("buffered hotstrings")
  explains that keys typed during the Backspace-then-send window can land in
  the middle of the output; it uses `#Hotstring XB0O` and
  `#MaxThreadsPerHotkey` above 1 to take control of erasing and sending.
  This is community code, not official behaviour. [S41]

### 3.3 TextExpander

- **Expansion modes.** Three global modes: immediately when typed (subject to
  each group's "Expand when" rule on the characters before/after), at
  delimiter keeping it, and at delimiter abandoning it. The delimiter list
  has more than 30 keys including most punctuation, Space, Return, Tab and
  Esc. [S10]
- **Case.** Default case sensitivity for new snippets: Case Sensitive, Ignore
  Case, or Adapt Snippet to Case of Abbreviation; changeable per snippet. A
  search extract of TextExpander's help shows `Yt` giving `Yours truly`.
  [S10] [S9]
- **Key log reset.** Left-arrow then right-arrow in the middle of an
  abbreviation clears the key log; a mouse click (even without moving the
  caret) or switching apps with Cmd/Alt-Tab also prevents expansion. [S11]
- **Clipboard.** "Restore clipboard" after clipboard-based expansions and a
  Windows-only "Paste Timeout" before restoring. [S10]
- **App scope.** Groups expand in all apps (default), all except a list, or
  only a list. [S10]
- **Content.** Position Cursor macro (historically `%|`), fill-in fields
  (single line, popup, multi-line, optional sections), Formatted Text, and
  AppleScript/shell/JavaScript script snippets that can be disabled for
  shared content. [S26] [S10]
- **Undo.** No documented Backspace-to-undo; the closest documented features
  are "repeat last snippet" and "edit last expanded". Unknown. [S11]

### 3.4 aText

- Group setting "Expand abbreviation" chooses immediate expansion or "after
  typing abbreviation and delimiter" (Space or Enter). Group setting "If
  abbreviation is placed after" controls the left boundary (for example "Any
  Character" for consecutive expansions). [S15]
- Long text can go through the clipboard ("Automatically use Clipboard for
  long text"); "Automatically restore Clipboard" has a configurable delay, and
  the FAQ notes that too short a delay can paste the old clipboard instead of
  the snippet. [S15]
- Blocked by macOS Secure Input in password fields; inserting from the menu
  bar or a "Search snippets" hotkey still works. [S15]
- Auto-correction capitalises sentences and fixes DOuble CApitals; works in
  VMs and remote desktop clients per the vendor. Abbreviation case options
  could not be verified. [S28]

### 3.5 Typinator

- Per abbreviation: "Expand at Word Break" (does not fire inside a word, e.g.
  `ty` must not fire in `typical`) or "Expand on Match" (fires immediately,
  useful for fragment autocorrect like `reciev`). [S13] (search extract of the
  official help centre; direct access returned 403)
- Case options: "Case must match", "Case does not matter", "Case affects
  expansion" (capitalised abbreviation gives capitalised output). Defaults can
  be preset per set. [S12] [S14] (search extracts)
- Regex abbreviations since Typinator 6 (used for DOuble CAps correction and
  inline calculations); Windows 1.0 shipped on 2026-11-30, and regex support
  on Windows could not be verified. [S29]

### 3.6 Beeftext

- Windows only, free, open source, in maintenance mode since about June 2023
  (bug fixes for Windows breakage only). [S16] [S17]
- Inserts by pasting, so it works wherever copy/paste works; an option
  disables clipboard restoration. "Strict" matching (default) avoids firing
  inside words; "Loose" fires anywhere. `#{clipboard}` inserts the clipboard
  as plain text and is ignored if the clipboard holds non-text. [S16] (search
  extract summarising the user manual and release notes)

### 3.7 PhraseExpress

- Autotext up to 32 characters. Boundary options: start of word (default),
  end of word, middle of word, entire word; expert prefix/postfix rules and an
  option to remove the trailing delimiter. [S18]
- "Execute immediately" vs manual confirmation: without it, a popup offers the
  phrase and the user accepts or dismisses it (the "Prompt" style). Other
  options fire after a typing pause. [S18]
- Case: case-sensitive matching or SmartCase, which adapts the first letter;
  SmartCase requires lowercase content and an expert option for full
  uppercase output. [S18]
- Output by simulated keystrokes or clipboard, with a per-phrase output
  target. [S20]

### 3.8 Alfred, Raycast, macOS, Breevy

- **Alfred.** Auto-expansion is off by default and part of the paid Powerpack;
  collections can add a prefix/suffix to all keywords; keyword capitalisation
  is respected (Alfred recommends unusual case to avoid accidental triggers);
  no expansion in secure fields; advanced options slow key events and
  exclude apps. [S21] [S39]
- **Raycast.** Expansion Mode: Immediately, After Delimiter (keeping), After
  Delimiter (discarding). "Expand within Words" (Mac only) is off by default;
  on Windows the toggle was removed in v0.58 because it caused inconsistent
  expansion. Injection Delay (None to Extra Long) and Response Time (Instant
  to Extended) tune timing; 1Password and Keychain Access are excluded by
  default. [S24] [S23]
- **macOS text replacements.** Defined in System Settings > Keyboard > Text
  Replacements; applied as an automatic substitution only in apps that
  implement it (Edit > Substitutions); Apple says they are not available in all
  apps; for Chinese/Japanese input they live in the user dictionary. [S22]
  Electron apps (e.g. Obsidian) and historically Firefox lacked support. [S33]
  The exact trigger rule (space/punctuation) is not documented by Apple:
  Unknown.
- **Breevy.** Windows-only, last update reported as 2016, Dropbox sync,
  34.95 USD; trigger details could not be verified (official site returned
  503). [S37]

## 4. User-reported edge cases and bugs

Each entry: symptom, tool, and source. Dates are issue creation dates.

### 4.1 Trigger, boundary and buffer state

- Backspace after a `word: true` expansion breaks the next word trigger:
  `a`, space, Backspace, `a`, space gives `ba ` instead of `bb ` (Espanso,
  macOS, 2023). Direct test case for buffer state after undo. [S42]
- A word boundary typed with Shift (e.g. `?`) followed quickly by another key
  makes the replacement off by one: the first trigger letter is kept and the
  character after the boundary is eaten; seen on Windows and Ubuntu (Espanso,
  2026). [S43]
- Successive word triggers typed fast are skipped (`u` to `you` stays `u`
  intermittently) (Espanso, macOS, 2021). [S44]
- First trigger character is sometimes left behind (`docs` gives
  `ddocumentation`), especially with emoji packages typed fast (Espanso,
  2021). [S45]
- Only the last trigger character is erased when typing fast in one Flutter
  chat app (Espanso, 2024). [S46]
- TextExpander 8.4.2 on macOS 26.4 leaves part of the trigger (`.an` plus the
  output) after expansion (2026, no fix posted). [S47]
- Pressing left/right arrow or clicking resets TextExpander's key log; this
  is documented as a feature for preventing an expansion. [S11]

### 4.2 Fast typing and injection races

- Accented replacements on Linux misplace letters when typing fast
  (`rperché ivoglio` instead of `perché rivoglio`) because replacement is
  asynchronous (Espanso, 2023). [S48]
- Output characters reordered in the Alacritty terminal on Linux (Espanso,
  2021). [S49]
- AutoHotkey forum: keys typed between the auto-backspaces and the send can
  land inside the output; some apps drop keys under SendInput. [S41]

### 4.3 Clipboard backend

- The replacement sometimes pastes recent clipboard content instead of the
  snippet, mostly for multi-line text (Espanso, Linux Mint, 2023). [S50]
- aText FAQ: the clipboard's previous content may be inserted if restore
  happens too early; increase the delay. [S15]
- Wayland GNOME Terminal: clipboard backend with Shift+Insert pastes the
  previous selection (Espanso, open). [S51]
- KDE Wayland blocks background clipboard access, so Espanso falls back to
  evdev injection, which loses Shift state on `<`, `>`, `|`, `$` in terminals
  (Espanso, 2026). [S52]
- Clipboard backend fails with Dvorak on macOS (paste shortcut not on the
  physical V key) (Espanso, 2021) and with Colemak-DH / plain Dvorak where
  Cmd+V moves (2022). [S53] [S54]

### 4.4 Keyboard layouts, dead keys, AltGr, modifiers

- Accented output fails in forms with the BÉPO layout but works with AZERTY
  (Espanso, 2022). [S55]
- Search-bar shortcut does not work on AZERTY (Espanso, 2021). [S56]
- Dead keys are not detected in triggers on macOS with US International
  (Espanso, 2025); a separate request asks to emit dead-key sequences when an
  accented letter is missing from the virtual-key table. [S57] [S58]
- Triggers containing non-ASCII letters (`:igår`) do not fire (Espanso,
  2022); `§` as a trigger does not fire on macOS (2024). [S59] [S60]
- On Wayland Espanso ignores layout switching (Ukrainian/English), so `...`
  triggers fail on the second layout (2024); a GNOME input source with a
  variant (us+intl) crash-loops the service (open). [S61] [S62]
- Shift "stuck" after Shift+Mod3 on neo-qwertz (extra level modifiers) on
  Wayland delays every later expansion by seconds (Espanso, 2024). [S63]
- Backspace undo crashes Espanso on Windows with combining characters such as
  `^` or U+0304 (2022). [S64]
- AutoHotkey docs: hotstrings may interfere with dead-key diacritics in some
  Java apps. [S4]

### 4.5 Unicode and emoji

- `inject` backend cannot type an emoji outside the layout's key map
  ("missing vkey mapping"), Polish layout, Linux (Espanso, 2026). [S65]
- Emoji, CapsLock and clipboard problems in URxvt/xterm (Espanso). [S66]

### 4.6 IMEs

- CJK IME: Enter that should commit a candidate is consumed by Espanso's
  search bar and expands an unrelated match (Espanso, 2026, closed). [S67]
- No public report specific to AutoHotkey hotstrings under Japanese/Chinese
  IMEs was found; Microsoft Q&A threads show AHK scripts behaving oddly under
  Google Japanese Input. Unknown for hotstrings specifically. [S68]

### 4.7 Terminals, Electron, browsers, remote sessions, games

- Different behaviour in WezTerm vs Kitty; Ghostty on Wayland where neither
  backend works; VS Code terminal cannot paste (Espanso). [S69] [S70] [S71]
- Obsidian (Electron) and Firefox did not support macOS text replacements.
  [S33]
- Google Docs custom editors intercept simulated keys and autocorrect causes
  doubled letters or offset text (TypeWell support page). [S72]
- RDP, screen sharing and remote control (Teams, Zoom, AnyDesk, TeamViewer)
  issues are grouped in a low-priority Espanso epic. [S73] AutoHotkey forum
  reports Send failing when the RDP window is minimised. [S74]
- In Minecraft Java the trigger was not removed and the cursor hint failed
  (Espanso, 2021). [S75]

### 4.8 Secure input and password fields

- macOS Secure Input gets stuck after a password manager requests it in the
  background, blocking Espanso and aText. [S30] [S15] An Espanso issue asks
  to surface the search bar as a workaround. [S76]
- Raycast excludes 1Password and Keychain by default; Alfred never expands in
  secure fields. [S24] [S21]

## 5. Notes on the best product sites

- **Espanso** [S31]: single page; text explanation of the type-a-keyword
  flow, no GIF on the page as fetched; testimonials; core features (search bar
  ALT+Space, dates, emoji, Hub packages) and advanced features (shell, forms,
  file config); platform list; GPL-3; donation appeal. Docs are the real
  product site: every option has a short YAML example. [S1] [S2]
- **TextExpander** [S32]: free sign-up as main CTA; interactive widget where
  the visitor picks a category and watches a shortcut expand; use cases by
  team (healthcare, support, recruiting, operations); AI section; case study,
  hours-saved figures, G2 badges; compliance (SOC 2, HIPAA); pricing teaser
  (Free, Pro, Business, Enterprise); many "vs" comparison pages against
  competitors, which are vendor-authored and not neutral. [S32]
- **Typinator** [S27]: hero with live-demo button and snippet search mockup;
  three embedded videos; sections on typo correction, sets, sync and privacy;
  team use cases; three plans (one-time Basic Mac, yearly Advanced and
  Business); comparison articles vs TextExpander, Espanso, aText and others.
  [S27]
- **Raycast** [S25]: snippets page is a static screenshot plus Create/Search
  Snippets, shared team snippets and JSON import; the manual carries the
  detail (expansion modes, placeholders, import mapping); snippets are in the
  free plan, Pro is 10 USD/month. [S25] [S24] [S39]

Takeaways for an Ergoptia page: show a short typed-then-expanded demo per
feature (the TextExpander widget and Typinator videos), give one copyable
example per option (Espanso docs), and state platform limits openly (Espanso
labels Wayland experimental).

## 6. Sources

All accessed 2026-12-21.

- [S1] https://espanso.org/docs/matches/basics/ (accessed 2026-12-21)
- [S2] https://espanso.org/docs/configuration/options/ (accessed 2026-12-21)
- [S3] https://espanso.org/docs/configuration/app-specific-configurations/ (accessed 2026-12-21)
- [S4] https://www.autohotkey.com/docs/v2/Hotstrings.htm (accessed 2026-12-21)
- [S5] https://www.autohotkey.com/docs/v2/lib/Hotstring.htm (accessed 2026-12-21)
- [S6] https://www.autohotkey.com/docs/v2/ChangeLog.htm (accessed 2026-12-21)
- [S7] https://espanso.org/docs/matches/regex-triggers/ (accessed 2026-12-21)
- [S8] https://espanso.org/docs/matches/variables/ (accessed 2026-12-21)
- [S9] https://textexpander.com/?p=25383 ("Expanding Case Sensitive Snippets", search extract) (accessed 2026-12-21)
- [S10] https://textexpander.com/learn/using/preferences/expansion-settings (accessed 2026-12-21)
- [S11] https://textexpander.com/learn/using/snippets/expanding-snippets/preventing-expansion (accessed 2026-12-21)
- [S12] https://help.typinator.ergonis.com/hc/en-us/articles/22938474545180 (search extract) (accessed 2026-12-21)
- [S13] https://help.typinator.ergonis.com/hc/en-us/articles/22937741557020-When-to-Use-Expand-at-Word-Break-or-Expand-on-Match (search extract) (accessed 2026-12-21)
- [S14] https://help.typinator.ergonis.com/hc/en-us/articles/23136850315292-Set-specific-settings-in-Typinator (search extract) (accessed 2026-12-21)
- [S15] https://trankynam.com/atext/doc/ (accessed 2026-12-21)
- [S16] https://www.pcworld.com/article/3629630/beeftext-free-windows-text-tool-will-change-the-way-you-type.html and https://github.com/xmichelo/Beeftext/wiki (accessed 2026-12-21)
- [S17] https://github.com/xmichelo/Beeftext/wiki/Beeftext-is-now-in-maintenance-mode (accessed 2026-12-21)
- [S18] https://phraseexpress.com/doc/edit/trigger (accessed 2026-12-21)
- [S19] https://espanso.org/docs/install/linux/ (accessed 2026-12-21)
- [S20] https://phraseexpress.com/faq and https://phraseexpress.com/shop (search extract) (accessed 2026-12-21)
- [S21] https://www.alfredapp.com/help/features/snippets/ (accessed 2026-12-21)
- [S22] https://support.apple.com/guide/mac-help/replace-text-punctuation-documents-mac-mh35735/mac (accessed 2026-12-21)
- [S23] https://www.raycast.com/changelog/windows/0-40 and https://www.raycast.com/changelog/windows/4 (v0.58) (accessed 2026-12-21)
- [S24] https://manual.raycast.com/snippets.md (accessed 2026-12-21)
- [S25] https://www.raycast.com/core-features/snippets (accessed 2026-12-21)
- [S26] https://textexpander.com/learn/using/snippets/more-advanced-functions and https://tidbits.com/2012/08/29/textexpander-4-fills-in-fill-ins/ (accessed 2026-12-21)
- [S27] https://www.ergonis.com/products/typinator/ (accessed 2026-12-21)
- [S28] https://www.trankynam.com/atext/ (accessed 2026-12-21)
- [S29] https://ergonis.com/de/typinator/download/ and https://tidbits.com/?p=14842 (Typinator 6.0) (accessed 2026-12-21)
- [S30] https://espanso.org/docs/troubleshooting/secure-input/ (accessed 2026-12-21)
- [S31] https://espanso.org/ (accessed 2026-12-21)
- [S32] https://textexpander.com/ (accessed 2026-12-21)
- [S33] https://forum.obsidian.md/t/macos-text-replacement-doesnt-work/1269 and https://bugzilla.mozilla.org/show_bug.cgi?id=1149826 (accessed 2026-12-21)
- [S34] https://www.raycast.com/changelog/windows/2-0 (accessed 2026-12-21)
- [S35] https://espanso.org/docs/configuration/options (undo_backspace caveat) (accessed 2026-12-21)
- [S36] https://techyorker.com/products/atext/ and https://www.capterra.com/ (aText listing, third party) (accessed 2026-12-21)
- [S37] https://alternativeto.net/software/breevy/about and https://www.pcworld.com/article/3171768/software-productivity/3-windows-text-expanders-that-take-the-tedium-out-of-typing.html (accessed 2026-12-21)
- [S38] https://textexpander.com/blog/how-textexpander-pricing-saves-your-team-money (vendor) (accessed 2026-12-21)
- [S39] https://www.alfredapp.com/powerpack/ and https://www.raycast.com/pricing (accessed 2026-12-21)
- [S40] https://www.macstadium.com/blog/science-confirmed-text-replacements-do-not-sync and https://tidbits.com/2025/02/10/tipbits-bring-macos-text-replacements-back-to-life/ (accessed 2026-12-21)
- [S41] https://www.autohotkey.com/boards/viewtopic.php?p=549479 (Buffered hotstrings) (accessed 2026-12-21)
- [S42] https://github.com/espanso/espanso/issues/1643 (accessed 2026-12-21)
- [S43] https://github.com/espanso/espanso/issues/2677 (accessed 2026-12-21)
- [S44] https://github.com/espanso/espanso/issues/588 (accessed 2026-12-21)
- [S45] https://github.com/espanso/espanso/issues/914 (accessed 2026-12-21)
- [S46] https://github.com/espanso/espanso/issues/2160 (accessed 2026-12-21)
- [S47] https://community.textexpander.com/t/bug-with-macos-26-4-textexpander-leaves-behind-part-of-trigger-text/567 (accessed 2026-12-21)
- [S48] https://github.com/espanso/espanso/issues/1507 (accessed 2026-12-21)
- [S49] https://github.com/espanso/espanso/issues/787 (accessed 2026-12-21)
- [S50] https://github.com/espanso/espanso/issues/1670 (accessed 2026-12-21)
- [S51] https://github.com/espanso/espanso/issues/2851 (accessed 2026-12-21)
- [S52] https://github.com/espanso/espanso/issues/2845 (accessed 2026-12-21)
- [S53] https://github.com/espanso/espanso/issues/628 (accessed 2026-12-21)
- [S54] https://github.com/espanso/espanso/issues/1028 (accessed 2026-12-21)
- [S55] https://github.com/espanso/espanso/issues/1286 (accessed 2026-12-21)
- [S56] https://github.com/espanso/espanso/issues/823 (accessed 2026-12-21)
- [S57] https://github.com/espanso/espanso/issues/2454 (accessed 2026-12-21)
- [S58] https://github.com/espanso/espanso/issues/2704 (accessed 2026-12-21)
- [S59] https://github.com/espanso/espanso/issues/1347 (accessed 2026-12-21)
- [S60] https://github.com/espanso/espanso/issues/1834 (accessed 2026-12-21)
- [S61] https://github.com/espanso/espanso/issues/2069 (accessed 2026-12-21)
- [S62] https://github.com/espanso/espanso/issues/2858 (accessed 2026-12-21)
- [S63] https://github.com/espanso/espanso/issues/2099 (accessed 2026-12-21)
- [S64] https://github.com/espanso/espanso/issues/1157 (accessed 2026-12-21)
- [S65] https://github.com/espanso/espanso/issues/2724 (accessed 2026-12-21)
- [S66] https://github.com/espanso/espanso/issues/1351 (accessed 2026-12-21)
- [S67] https://github.com/espanso/espanso/issues/2687 (accessed 2026-12-21)
- [S68] https://learn.microsoft.com/en-us/answers/questions/389795/japanese-ime-is-breaking-my-python-script-keybinds (accessed 2026-12-21)
- [S69] https://github.com/espanso/espanso/issues/1491 (accessed 2026-12-21)
- [S70] https://github.com/espanso/espanso/issues/2428 (accessed 2026-12-21)
- [S71] https://github.com/espanso/espanso/issues/1521 (accessed 2026-12-21)
- [S72] https://typewell.reamaze.com/kb/typewell-everywhere/fixing-text-expansion-issues-in-google-docs-when-using-typewell-everywhere (accessed 2026-12-21)
- [S73] https://github.com/espanso/espanso/issues/2211 (accessed 2026-12-21)
- [S74] https://autohotkey.com/boards/viewtopic.php?p=476335 (accessed 2026-12-21)
- [S75] https://github.com/espanso/espanso/issues/1020 (accessed 2026-12-21)
- [S76] https://github.com/espanso/espanso/issues/2743 (accessed 2026-12-21)
