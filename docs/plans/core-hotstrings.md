<!-- docs/plans/core-hotstrings.md -->

# Hotstrings, typography and CapsWord in one Rust core

Part of the shared-core plan (`docs/plans/shared-core.md` on branch
`shared-core-study`): each engine written once, in a Rust core, with only
adapters in each system's folder. Studied and prototyped on 27 December 2026,
20:30 to 22:00 Paris, from `origin/dev` 7d751e4b. The orchestrator then put
Rust after 2.0 (21:40 Paris): the module described in section 3 is not in the
tree, since no crate folder exists yet for the gates to accept. This page
holds what a later session needs to write it again quickly: the copies, the
differences found and the rules decided, the design, and its measures.

## 1. The copies

Non-blank lines of each engine copy, the platform work in other files left out.

| Engine                | Copy                                                                                                                             |  Lines | Language     | Systems      |
| --------------------- | -------------------------------------------------------------------------------------------------------------------------------- | -----: | ------------ | ------------ |
| Matcher               | `packages/features/hotstrings/src/common/matcher/`                                                                               |  3,530 | Lua          | macOS, Linux |
| Matcher               | `packages/features/hotstrings/src/macos/engine/{matcher,expander}/`                                                              | 13,343 | Lua          | macOS        |
| Matcher               | `packages/features/hotstrings/src/linux/engine/matcher/`                                                                         |    895 | Lua          | Linux        |
| Matcher               | `packages/features/hotstrings/src/windows/engine/{matcher,expander}/`                                                            | 14,845 | AutoHotkey   | Windows      |
| Matcher               | `packages/features/hotstrings/web/src/web/matcher.ts`                                                                            |    452 | TypeScript   | site, oracle |
| Matcher               | `apps/ergoptia/src/android/src/keyboard/Hotstrings.java`                                                                         |    272 | Java         | Android      |
| Matcher               | `apps/ergoptia/src/ios/src/core/Hotstrings.swift`                                                                                |    181 | Swift        | iOS          |
| Output templates      | `packages/features/hotstrings/src/common/template/` and the Windows port                                                         |  3,969 | Lua, AHK     | computers    |
| Typography            | `packages/features/hotstrings/src/common/dynamic/typography/`                                                                    |    966 | Lua          | macOS, Linux |
| Typography            | `packages/features/hotstrings/src/windows/engine/dynamic/typography/`                                                            |    930 | AutoHotkey   | Windows      |
| Typography            | `packages/features/hotstrings/web/src/web/typography*.ts`                                                                        |    756 | TypeScript   | site         |
| CapsWord              | `packages/features/keyboard/src/common/engine/caps_word_auto_off.lua`, the Linux copy                                            |    809 | Lua          | macOS, Linux |
| CapsWord              | `packages/features/keyboard/src/windows/shortcuts/capsword_auto_off.ahk`                                                         |    738 | AutoHotkey   | Windows      |
| CapsWord              | `packages/features/keyboard-web/src/web/caps_word*.js`                                                                           |    594 | JavaScript   | site         |
| CapsWord, dates       | `CapsWord.java` and `Dates.java` (branch `parity-to-phones`)                                                                     |    106 | Java         | Android      |
| Magic key, repeat key | `src/common/magic_key_rules.lua`, `src/linux/engine/repeat_key.lua`, `magic_key_space.ahk`, `keyboard-web/src/web/repeat_key.js` |      — | Lua, AHK, JS | all          |

The shared Lua engine (`src/common/matcher/init.lua`) is the most complete
copy: cascades, final results, actions that wait for a longer hotstring, word
starts at an unknown buffer start. The web engine follows it without those,
and the phones follow the web engine without the longer hotstring that takes
a shorter one's text back. The phones replay `cases.tsv`, the web engine's
answers on every shipped trigger (`make-assets.mjs`), not the shared vectors.

## 2. What the copies did differently, and the rule to keep

Each difference is a bug in at least one copy. The core keeps the most useful
behavior; the prototype of section 3 held each one with a vector.

1. **« , . ' » in a trigger typed in capitals.** The computers accept only the
   Ergopti layout's Shift forms (a no-break space then « : ; ? »), the web
   engine and the phones only the sign itself. Keep both. On the phone oracle
   (4,596 shipped hotstrings, 192,000 cases) this was the only difference
   between the web engine and the Lua rules: 162 cases, none after.
2. **A trigger with an inner space.** macOS and Linux also register its
   no-break and narrow no-break space forms (decision HSE-003); Windows, the
   web and the phones do not. Keep the forms.
3. **Capitals over placeholders.** The web engine leaves `{...}` as written
   when it puts an output in capitals; the Lua copies write `{DATE}`. Keep
   them as written for an entry that holds placeholders.
4. **Cascades, final results, actions, an unknown word start, an action that
   waits for a longer hotstring.** Only the computers have them. The phones
   gain them with the core.
5. **The no-break space before « : ; ? ! ».** The computers erase it with the
   trigger and type only the sign back (HCD-2: « looked past and replaced »);
   the web engine types it back. Decided by the orchestrator on 27 December
   2026 by the most useful behavior, to be reviewed by the maintainer: type it
   back, since it is the French space, and look past it before « ? » and « ! »
   too. Not applied to the current copies; the core applies it, and
   `end_character_vectors.json` then states the screen (`cd :` for `ab :`).
6. **The rolling buffer.** 256 scalars in the shared Lua engine, 500 on macOS.
   One value for all systems, to be chosen by the maintainer.
7. **The phones' dates and CapsWord.** `Dates.java` (td★, dt★, date★ from a
   new `touch-keyboard/catalog/common/dates.json`) and `CapsWord.java` are new
   copies of what the computers do with output templates and the CapsWord
   policy: the core's template renderer and policy replace them.

## 3. The Rust module, as built and measured

Planned place: the crate of the shared-core plan, under `src/hotstrings/`,
with no crate dependency, tests included (CI builds without a network). It was
written and run in a container; its source is not in the repository.

- `casing.rs`: one scalar at a time, never changing how many scalars a text
  has (« ß », « İ » stay): lower, fold (lower, then final sigma, long s and
  the Greek symbol forms), the capital forms of a trigger (rule 1), Title and
  capital outputs (rule 3), conform, the word-scalar rule
  (`is_hotstring_word_char`).
- `matcher.rs`: the shared Lua engine's rules on a buffer the engine owns:
  `load`, `on_key(key, {is_terminator, terminator_consumed, time_ms,
max_arrows})` returning an expansion (erase in scalars and UTF-16 units,
  replacement, end character typed back, trigger as typed, flags, gap), then
  `apply`, `backspace`, `reset(boundary, line_start)`, `restore`,
  `forget_final_output`, `reset_after_pause`, the Backspace undo
  (`arm_undo`, `undo_on_backspace`). The triggers live in a trie of reversed,
  folded triggers: one table of edges keyed by node and scalar, with a hasher
  that folds the high half into the low bits (without it the node never
  reaches the bucket index and a key costs twice as much), and the entries of
  every node in one array, by priority then registration.
- The longer hotstring that takes a shorter one's text back needs the longer
  entries that hold a fired trigger. Searching every entry the first time
  made a key cost 2.3 µs; an index of where each folded scalar stands, built
  at the first expansion, searched at the trigger's rarest scalar, brought it
  to 0.39 µs.
- `text.rs`: for the phones and the site, `edit(before, key)`: the edit in
  UTF-16 units of the text before the caret. While the field reads what the
  last edit left, the engine goes on from its own state; otherwise it starts
  again from the field.
- `rules.rs`: the expansion delay with the complex-key widening and its carry
  (constants from `_shared/core/timing/data/constants.toml`, passed by the
  caller), the pause that starts a word, the repeat key.
- `typography.rs`: the web engine's rules on scalars, reading typography.json.
- `caps_word.rs`: the auto-off policy over the terminator catalogue
  (Terminators.spec.js), passed as data.
- `ffi.rs` and a C header: a catalogue in lines « trigger TAB output TAB
  flags TAB priority [TAB languages] » (flags 1 word start, 2 immediate, 4
  verbatim output, 8 exact case, the phones' bits, then 16 final, 32 action,
  64 keep the trigger, 128 opaque, 256 private, 512 personal, 1024
  placeholders); results written into the caller's buffer, the negated size
  returned when it does not fit; no call panics on input. A test pinned the
  header's constants and record layouts to the Rust ones.

All of these vector files passed through it: `vectors.json` (82 and 9),
`end_character`, `collision_priority` (83), `final_result` (its 216-case
matrix too), `cascade` (17), `time_gate` (20), `expired_winner`, `idle_reset`,
`repeat_key` (19), `backspace_restore` (15), `typography_vectors.json` (91,
the neutral and correct texts, the 21 languages' examples), every group of
`caps_word/auto_off_vectors.json` (145 events among them), and the phone
oracle's 192,000 cases.

Time per key, a French text of 129,957 keys over the 4,596 phone hotstrings,
6,134 expansions on every path:

| Path                                 | Load (ms) | Per key (µs) |
| ------------------------------------ | --------: | -----------: |
| Shared Lua engine on LuaJIT (Linux)  |        50 |          4.7 |
| Shared Lua engine on Lua 5.4 (macOS) |       129 |         12.0 |
| Web engine on Node (192,000 cases)   |         — |          5.6 |
| Rust core                            |       5–6 |         0.33 |
| Rust core through LuaJIT FFI         |      7–14 |         0.55 |

Memory: 3.2 MB once the 6,191 compiled entries are loaded, 0.8 MB more after
the first expansions, against a 9.8 MB Lua heap; iOS asks for little (an
extension is commonly stopped near 60 MB in all). The static libraries for
`aarch64-apple-ios` and `aarch64-apple-ios-sim` build on Linux with
`cargo rustc --crate-type staticlib`; only the final link needs Xcode.

## 4. After 2.0

1. The crate's place and its gates (module template, paths manifest, the
   repository-path ratchet), owned by the shared-core plan.
2. The module of section 3, with the vectors above, then the output templates
   (`template_vectors.json`, 91 parse and 310 render vectors: the dates of
   td★, dt★ and date★ among them), `magic_key`, `automatic_space`,
   `typed_word`, `caret_word`, the preview's candidates, the language
   conflicts and the sentence language.
3. One adapter at a time, each deleting its copy with its system's suite
   green: Android (JNI), iOS (static library), the site (WebAssembly), Linux
   (LuaJIT FFI), macOS (Lua C module), Windows (`DllCall`).
