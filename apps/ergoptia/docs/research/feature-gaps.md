<!-- apps/ergoptia/docs/research/feature-gaps.md -->

# Features Ergoptia lacks, by user value

This list compares Ergoptia with the tools of the three research files ([text-expansion.md](../../../../packages/features/hotstrings/docs/research/text-expansion.md),
[remapping-tap-hold.md](remapping-tap-hold.md),
[typing-trainers.md](../../../ergotype/docs/research/typing-trainers.md)). Each external fact gives its URL,
accessed 2026-12-21. "Ergoptia has" statements were checked against the
repository on 2026-12-21 (the file named); a claim that a feature is missing
means a search of the drivers found no implementation, not that the
maintainer rejected it. Read
[docs/memory/maintainer-decisions.md](../../../../docs/memory/maintainer-decisions.md) and
[docs/memory/rejected_proposals.md](../../../../docs/memory/rejected_proposals.md) before
picking one up.

Scales:

- **Value**: High (most users of the feature would notice), Medium, Low.
- **Effort**: S (a day or less per OS), M (a few days, shared logic and three
  drivers), L (new engine behaviour, a corpus format change or native work).
- **OS feasibility**: what each driver can do. Windows is the AutoHotkey
  hook, macOS the Karabiner rules plus Hammerspoon, Linux the evdev engine.

## 1. Tap-hold and layers

What Ergoptia has: tap-holds on the edge and thumb keys of
`packages/features/tap-hold/catalog/common/defaults.toml` (`[tap_hold.catalog]`),
home row modifiers on letters with the opposite-hand and prior-idle rules and
one-shot modifiers on a layer (`packages/features/tap-hold/catalog/common/home_row.toml`), a per-key
threshold, a release-order decision for typing keys (`[tap_hold.rollover]`), an opt-in lone-modifier tap window
(`lone_modifier_tap_max_ms`), one-shot Shift, caps word, chords
(`tests/corpus/tap_hold/key_combination_chords.json`) and the repeat and magic
keys.

| Gap                                                                                       | Who has it                                                                                                                        | Value                                              | Effort                         | Windows  | macOS                                                                                                                                                                        | Linux    |
| ----------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------- | ------------------------------ | -------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------- |
| Quick tap: tap then hold repeats the tap (Space or Backspace auto-repeat)                 | QMK `QUICK_TAP_TERM`, ZMK `quick-tap-ms`, Kanata (https://docs.qmk.fm/tap_hold; https://zmk.dev/docs/keymaps/behaviors/hold-tap)  | Medium: users hold Space or Enter to repeat        | M                              | Feasible | Partial: `to_if_alone` sends down and up together, so no OS repeat (https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to-if-alone/) | Feasible |
| Speculative hold for mod-click (Shift+click without waiting)                              | QMK Speculative Hold, ZMK `hold-while-undecided` (https://docs.qmk.fm/tap_hold)                                                   | Medium with home-row mods                          | S                              | Feasible | Feasible                                                                                                                                                                     | Feasible |
| Tap dance (one key, several taps, several actions)                                        | QMK, ZMK `tap-dance` (https://zmk.dev/docs/keymaps/behaviors/tap-dance)                                                           | Low                                                | M                              | Feasible | Feasible                                                                                                                                                                     | Feasible |
| Leader key (a key then a sequence runs an action)                                         | QMK Leader, ZMK leader module, Kanata sequences (https://docs.qmk.fm/features/leader_key; https://github.com/urob/zmk-leader-key) | Low: hotstrings with the magic key cover most uses | M                              | Feasible | Feasible                                                                                                                                                                     | Feasible |
| One-shot toggle (double tap locks the one-shot)                                           | QMK `ONESHOT_TAP_TOGGLE` (https://docs.qmk.fm/one_shot_keys)                                                                      | Low                                                | S                              | Feasible | Feasible                                                                                                                                                                     | Feasible |
| Typing-feel presets (one slider for term, idle and hand rules)                            | KeyPath over Kanata (https://malpern.github.io/KeyPath/guides/home-row-mods/)                                                     | Medium for onboarding                              | S once the options above exist | All      | All                                                                                                                                                                          | All      |
| Live tap-hold timeline in the docs or the menu (press and release bars, what was decided) | Kanata online simulator, ZMK and QMK timeline diagrams (see section 5 of [remapping-tap-hold.md](remapping-tap-hold.md))          | Medium: explains misfires                          | M (web)                        | n/a      | n/a                                                                                                                                                                          | n/a      |

## 2. Hotstrings and text expansion

What Ergoptia has: a shared catalogue with per-entry word-start, case and
end-character rules, case conformance, Backspace undo of an expansion
(`hotstrings.backspace_restore_*`), output templates (`{clipboard}`, dates,
keys), personal-information tags, per-app disabling (`disabled_apps` in
`_shared/_generated/config_template.toml`), the magic and repeat keys and a
dictionary completion layer.

| Gap                                                                                      | Who has it                                                                                                                                                                                                             | Value                                                                                                 | Effort                                           | Windows                                                                                                                                     | macOS                                                               | Linux                                                                                |
| ---------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- | ------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| Fill-in forms (an expansion that asks for fields)                                        | Espanso forms, TextExpander fill-ins, Typinator, PhraseExpress (https://espanso.org/docs/matches/basics/; see [text-expansion.md](../../../../packages/features/hotstrings/docs/research/text-expansion.md) section 2) | Medium                                                                                                | L: a dialog per OS                               | Feasible (WebView2 dialogs exist)                                                                                                           | Feasible (webview)                                                  | Feasible with the existing UI layer                                                  |
| Snippet search window (type part of a name, pick a snippet)                              | Espanso search bar, Alfred, Raycast, TextExpander                                                                                                                                                                      | Medium                                                                                                | M                                                | Feasible                                                                                                                                    | Feasible                                                            | Feasible                                                                             |
| Regex triggers                                                                           | Espanso `regex` (https://espanso.org/docs/matches/regex-triggers/)                                                                                                                                                     | Low: the catalogue rules cover the French cases                                                       | M                                                | Feasible                                                                                                                                    | Feasible                                                            | Feasible                                                                             |
| Import of Espanso YAML, TextExpander or macOS text replacements into personal hotstrings | Typinator and aText import others' formats (see [text-expansion.md](../../../../packages/features/hotstrings/docs/research/text-expansion.md) section 2)                                                               | Medium for switchers                                                                                  | S (a converter; the personal file format exists) | All                                                                                                                                         | All                                                                 | All                                                                                  |
| Paste backend per snippet for long outputs (type short, paste long)                      | Espanso `backend: Auto` with `clipboard_threshold` 100 (https://espanso.org/docs/configuration/options/)                                                                                                               | Low: Ergoptia types, which avoids stale-clipboard bugs                                                | M                                                | Feasible                                                                                                                                    | Feasible                                                            | Wayland limits clipboard access                                                      |
| Hotstrings off in password fields on every OS                                            | Alfred and Raycast skip secure fields (https://www.alfredapp.com/help/features/snippets/; https://manual.raycast.com/snippets.md)                                                                                      | High for trust                                                                                        | S per OS                                         | To check: `platform/focus/secure_field_detector.ahk` exists, a search found it used by templates, AI and the dictionary, not by the matcher | Done: the expander passes secure fields through (`is_secure_field`) | To check: AT-SPI focus (`platform/focus/atspi_focus.lua`) can report a password role |
| Usage statistics per snippet (saved keystrokes)                                          | TextExpander, Typinator, PhraseExpress                                                                                                                                                                                 | Low: keystats already count hotstring units on Windows (`metrics/engine/journal/hotstring_units.ahk`) | S per Lua driver                                 | Partial                                                                                                                                     | To check                                                            | To check                                                                             |

## 3. Typing trainer (Ergotype) and Ergopti Lab

The detail and the sources are in section 6 of
[typing-trainers.md](../../../ergotype/docs/research/typing-trainers.md); `apps/ergotype/docs/competitor-review.md`
(2026-12-20) already reviews 52 trainers. The High rows:

| Gap                                                                                                 | Who has it                                                                                                                                  | Value  | Effort |
| --------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ------ |
| Speed targets per keystroke, so a dead key plus a vowel counts as two strokes                       | Requested of Keybr (https://github.com/aradzie/keybr.com/issues/242)                                                                        | High   | M      |
| Drills that count the strokes hotstrings and the magic and repeat keys save                         | No competitor                                                                                                                               | High   | M      |
| Reverse layout emulation (trust the character, for users whose keyboard or Ergoptia already remaps) | Keybr (see section 3 of [typing-trainers.md](../../../ergotype/docs/research/typing-trainers.md))                                           | High   | S      |
| Speed, accuracy and consistency defined as Monkeytype does, with the definitions shown              | Monkeytype source (see section 3 of [typing-trainers.md](../../../ergotype/docs/research/typing-trainers.md))                               | High   | S      |
| Accept `o` then `e` for `œ`, and an accidental no-break space for a space                           | Requested of Monkeytype (https://github.com/monkeytypegame/monkeytype/issues/7921; https://github.com/monkeytypegame/monkeytype/issues/622) | Medium | S      |
| A try-it widget and live comparison figures on the product site                                     | Monkeytype and Keybr are their own demo; Kanata has an online simulator                                                                     | High   | M      |

## 4. Suggested order

1. The password-field check on Windows and Linux (S, trust).
2. The Windows checks listed as open in [edge-cases.md](edge-cases.md)
   (Ctrl+Space through a typing thumb key, emoji in a trigger), each as a
   corpus vector once its Windows result is known.
3. Snippet import and search (S, M).
