<!-- docs/plans/core-tap-hold.md -->

# Key decisions in the shared core: inventory and plan

Maintainer decision of 27 December 2026, 20:44 and 21:00 Paris: every engine
is written once, in the Rust core (`docs/plans/shared-core.md` on branch
`shared-core-study`), and each system keeps only its adapter. This plan covers
the key decision engines: tap-hold, home row modifiers, tap dance, one-shot
modifiers and layers, the tap minimum, pair keys (key combinations) and rolls.
Inventory measured on 27 December 2026 from `origin/dev` 7d751e4b, and from
`origin/keyboard-hardware-2` aa469e7c for the Android port.

## 1. Every copy today

Lines are non-generated source lines (`wc -l`), tests excluded.

| Behavior                                        | Linux (LuaJIT)                                                              | macOS                                                                                                 | Windows (AutoHotkey)                                                                        | Web (JS)                  | Android (Java, `keyboard-hardware-2`)                          |
| ----------------------------------------------- | --------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------- | ------------------------- | -------------------------------------------------------------- |
| Tap-hold decision, rolls, lone tap, tap minimum | `linux/engine/engine.lua` 1,799, `key_table.lua` 386, `release_partners` 46 | Karabiner rules from `keyboard/engine/runtime/generator.lua` 4,336 (`to_if_alone`, `to_if_held_down`) | `keyboard/engine/keys/*.ahk` 8,483 (hotkeys and `KeyWait`), `tap_hold/engine/roll*.ahk` 830 | `src/web/*.js` 1,931      | `TapHold`, `Bound`, `Taps`, `Output`, `Event`, `Binding` ≈ 960 |
| One-shot Shift and sticky modifiers             | inside `engine.lua`; `common/engine/one_shot_timeout.lua` 68                | `macos/engine/one_shot_shift.lua` 125 and rules                                                       | `OneShotShift` (native `InputHook`), in the key files                                       | `src/web/one_shot.js` 236 | `OneShot.java` 163                                             |
| Home row modifiers, layer one-shots             | `common/engine/home_row.lua` 494 (the machine), `linux/home_row_keys` 41    | Karabiner rules `home_row_rules.lua` 397, `home_row_waiting.lua` 199, `home_row_events.lua` 153       | `tap_hold/engine/home_row.ahk` 446 (port of the Lua machine), `home_row_input.ahk` 470      | absent                    | `HomeRow.java` 385 (port of the Lua machine)                   |
| Tap dance                                       | `common/engine/tap_dance.lua` 373 (the machine), `linux/dance_keys.lua` 404 | Karabiner rules `tap_dance_rules.lua` 282, `tap_dance_builder.lua` 199                                | `tap_hold/engine/tap_dance.ahk` 797 (port of the Lua machine)                               | absent                    | `TapDance.java` 225, `Dances.java` 251                         |
| Pair keys (key combinations)                    | `common/engine/key_combinations.lua` 270, `combination_*` of `engine.lua`   | rules from `generator.lua`                                                                            | `keyboard/engine/keys/combinations.ahk` 2,191, `combination_keys.ahk` 180                   | absent                    | absent                                                         |

The Lua machines in `src/common/engine/` are the reference; the AutoHotkey and
Java home row and tap dance are line-by-line ports of them. The web tap-hold
engine is the port of the Linux engine, and the Java tap-hold is the port of
the web engine (it replays the web engine's answers to 4,000 random sequences,
`android/tools/tap-hold-cases.mjs`).

## 2. Shared vectors and who replays them

Corpora live in `apps/ergoptia/src/_shared/tests/corpus/` (mounted from
`packages/features/tap-hold/tests/common/unit/`).

| Corpus                                  | Cases |      Linux      |                     macOS                      | Windows |    Web    |  Android  |
| --------------------------------------- | ----: | :-------------: | :--------------------------------------------: | :-----: | :-------: | :-------: |
| `tap_hold/decision_vectors.json`        |    45 |       yes       | yes, Karabiner simulator, 4 listed divergences |   yes   |    yes    |    yes    |
| `tap_hold/thumb_backspace_vectors.json` |     — |       yes       |                 generator test                 |   yes   |    yes    |    no     |
| `home_row/vectors.json`                 |    60 |       yes       | yes, Karabiner simulator, 3 listed divergences |   yes   | no engine |    yes    |
| `tap_dance/vectors.json`                |    40 |       yes       |         no (generator unit tests only)         |   yes   | no engine |    yes    |
| `tap_hold/key_combination_*.json`       |     — | shared contract |                shared contract                 |   yes   | no engine | no engine |
| `tap_hold/vectors.json` (configuration) |     — |       yes       |                      yes                       |   yes   |     —     |     —     |

Every behavior already has a corpus with a machine-level replay on the three
computers. The holes are features a system lacks (home row, tap dance and pair
keys in the browser, pair keys on Android) and the macOS tap dance, which is
only checked rule by rule. The core removes the first kind: one machine means
every system that links it has every feature, the browser through WebAssembly.

## 3. Where the copies differ, and the rule the core takes

The core takes the most useful behavior; each is already pinned by a vector.

| Case (vector id)                                                                | Windows, Linux, Android, web                                                  | macOS (Karabiner)                                | Core                                                        |
| ------------------------------------------------------------------------------- | ----------------------------------------------------------------------------- | ------------------------------------------------ | ----------------------------------------------------------- |
| `hold_key_release_of_an_earlier_key_cancels_the_tap`                            | `a` only: a key pressed before and released during the press was used with it | `a enter`: only a key-down cancels a pending tap | `a` only (Windows `A_PriorKey` and activity tracker)        |
| `own_side_right_shift_holds_right_shift`                                        | right Shift                                                                   | left Shift always                                | own side (shortcuts that tell the sides apart keep working) |
| `roll_key_letter_released_first_is_a_hold`, `…_tapped_twice_under_it_is_a_hold` | decided from the order of the releases                                        | next key-down types the tap                      | order of the releases (Karabiner cannot see it)             |
| `a_third_key_under_a_waiting_letter_let_go_first_is_a_shortcut` (home row)      | any number of keys wait under a letter                                        | one key waits                                    | any number                                                  |
| `two_one_shots_held_together_…_are_both_armed` (home row, two cases)            | both armed                                                                    | only the last one                                | both armed                                                  |

Differences found while inventorying that no vector names yet, and the rule
the core takes (each gets a vector when its module lands):

- The browser and Android engines leave out several keyboards sharing one key,
  the sticky modifier actions, the navigation layer's chords and repeat counts
  and the Copilot chord. The core has them all; a doubtful one is off by
  default (rule « features before caution »).
- The tap minimum (`tap_min_duration_ms`) applies to hold keys and not to roll
  keys on every system (`hold_key_bounce_below_tap_minimum_types_nothing`,
  `roll_key_short_tap_has_no_minimum`): a typist's 20 ms press is a space. The
  core keeps both.

## 4. The shape of the core module

A pure machine per engine: events with their timestamp in, decisions out, and
the next deadline at which the host must call `tick`. No clock, no timer, no
OS inside; the host owns the timer and the key injection. The same shape as
the Lua machines today (`home_row.lua`, `tap_dance.lua`), so the adapters keep
their callers. One C ABI entry per operation, the state in an opaque handle
owned by the host, every error returned, never a panic across the boundary.

Order of work (each step lands with its corpus green through every binding it
reaches, and deletes the copy it replaces in the same branch):

1. Tap dance machine (40 vectors; smallest, already pure in three languages).
2. Home row machine (60 vectors).
3. Tap-hold decision with rolls, one-shot Shift, lone tap and tap minimum
   (45 decision vectors plus the thumb Backspace corpus).
4. Pair keys.
5. Adapters: Linux (LuaJIT FFI), web (WebAssembly), Windows (`DllCall`),
   Android (JNI, with the keyboard-hardware session that owns that code).

## 5. Timing budgets the core must meet

- Decision time per event, measured from each host language with the call
  crossing included, must not exceed the copy it replaces. The prototype's
  crossing costs 0.3 to 0.5 µs (LuaJIT), 0.7 µs (WebAssembly), 0.5 µs (JNI),
  2 to 3.4 µs (`DllCall`).
- Windows: the hook path waits on the main thread (`#HotIf` criteria, hotkey
  bodies), and a callback that overruns `LowLevelHooksTimeout` removes the
  hook silently (`windows-ahk.md`, `project-keyboard-hook-silent-removal-guard`).
  A core call is a few µs against that budget of hundreds of ms; the adapter
  takes the DLL's addresses once at start, never per key.

## 6. Decisions for the maintainer

1. **macOS.** Tap-hold, home row and tap dance run inside Karabiner today, as
   generated rules, not in Hammerspoon: no Rust code can run there. Two ways:
   (a) keep Karabiner as the executor, the generator as macOS's adapter, and
   replay every corpus through the Karabiner simulators against the core's
   answers (the five divergences above stay, listed); (b) decide in
   Hammerspoon's event tap with the core and drop the Karabiner rules for these
   keys, which removes the divergences but puts the decision on Hammerspoon's
   main thread, where a busy moment delays a key. Recommended: (a) now, and
   measure (b) on a field run before choosing it.
2. **Android.** The Java port is on `keyboard-hardware-2`, owned by the
   keyboard-hardware session; the JNI adapter replaces it once that branch has
   landed, agreed with that session.
