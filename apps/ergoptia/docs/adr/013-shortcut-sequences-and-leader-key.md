<!-- docs/adr/013-shortcut-sequences-and-leader-key.md -->

# 013 — Double-tap shortcuts, chord sequences and a leader key

| Field        | Value                         |
| ------------ | ----------------------------- |
| **Date**     | 2026-12-21                    |
| **Status**   | Proposed                      |
| **Deciders** | Maintainer, shortcuts drivers |

---

## Context

A personal shortcut used to be one chord bound to one catalogue action (the
keyboard slots of `docs/design/one-shortcut-model.md`). The maintainer asked
for three more kinds of trigger, on Windows, macOS and Linux:

- a **double tap**: a chord or a lone modifier pressed twice quickly (Ctrl+C
  Ctrl+C, Shift Shift). The first press keeps its own effect unless the user
  asks to swallow it.
- a **chord sequence** in the VS Code sense: a first chord, then a key or
  another chord (Ctrl+K S, Ctrl+K Ctrl+C), up to a few steps.
- a **leader key** in the QMK, Vim and Spacemacs sense: one dedicated key or
  chord, then plain letters grouped by meaning (leader W … for windows,
  leader T … for text), with which-key hints.

A fourth kind came with the hotstring search (2026-12-22): two modifiers pressed
together and **let go** quickly with nothing in between, left Ctrl and left Shift.

They all need timed state (a window, a step timeout, a pending prefix), and
the same input must decide the same way on all three drivers, which hook keys
very differently: AutoHotkey hotkeys, Hammerspoon `hs.hotkey` and event taps,
and the Linux daemon's own evdev stream.

### Prior art studied

| Design                       | What it does                                                                                                                                                            | What we keep                                                                                                       |
| ---------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| QMK Leader Key               | One leader keycode, then a short sequence of plain keys, ended by a timeout (per sequence or per key with `LEADER_PER_KEY_TIMING`); the sequence is matched at the end. | A configurable leader, a timeout **per step**, plain keys after it.                                                |
| Vim `<leader>`               | A mapped prefix key; `timeoutlen` decides whether a shorter mapping wins over a longer one waiting.                                                                     | Refusing ambiguity instead: a binding that is the prefix of another is a conflict, so no step ever waits to guess. |
| Spacemacs / Doom (which-key) | SPC as leader, mnemonic groups (SPC w windows, SPC b buffers), a popup listing the continuations after a short delay.                                                   | Named groups and a which-key list of the possible continuations, shown after a delay.                              |
| VS Code chords               | Ctrl+K then a key or chord; the status bar says it waits; an unknown second key is reported as "not a command".                                                         | A visible waiting state, Escape cancels, an unknown continuation is reported or passed through (a setting).        |
| Kanata / keyd sequences      | Sequences declared in the remapper, with a timeout, and a leader that is itself a tap-hold tap.                                                                         | A leader may be a lone modifier tap, the tap of a tap-hold key.                                                    |
| Hammerspoon RecursiveBinder  | Nested modal tables of hs.hotkey with a which-key style display.                                                                                                        | A trie of steps, and a modal capture that exists only while a sequence waits.                                      |

## Decision

1. **One trigger grammar, typed once.** A trigger id is its kind, then its
   steps, joined by `-` (`double-primary_c`, `double-shift`, `tap3-shift` up to
   the shared maximum, `seq-primary_k-s`,
   `seq-primary_k-primary_c`, `seq-leader-w-v`,
   `release-left_ctrl-left_shift`). A step is a neutral slot of
   the one-shortcut model, a lone modifier role, a key, or (first step of a
   sequence only) the `leader` token. A bare key never starts a trigger: it
   would fire while typing. `_shared/shortcuts/data/shortcut_sequences.json`
   holds the vocabulary; a codegen projects it to Lua, AutoHotkey and the
   pages.
2. **One pure engine, tick-driven.** `_shared/shortcuts/engine/sequences/`
   decides every press of a hooked step: let through, swallow, replay a
   swallowed first press, fire, wait, cancel. Times come in; nothing reads a
   clock. macOS and Linux run it; Windows ports it in AutoHotkey; the editor
   page runs the JavaScript twin. The shared corpus
   `_shared/tests/corpus/shortcuts/sequence_vectors.json` is replayed by all
   three.
3. **One multi-tap counter.** `_shared/keyboard/engine/multi_tap.lua` (with its
   twins) counts taps in a window for the repeated-tap shortcuts and for the tap
   dance of the tap-hold engine. The most taps a key counts, `max_tap_count` in
   `_shared/tap_hold/data/shared_file.toml` `[tap_dance]`, is the one maximum:
   the codegen projects it, and a trigger past it is refused when the file is
   read.
4. **The tap-hold owns its key.** A key whose tap-hold carries a tap action or
   any tap-dance slot is never a step: its taps run what the Tap-Hold module
   says and end a run in progress, so nothing types or acts twice. The binding
   is kept, and the editor warns about it, naming the keys still free to trigger
   it. With the shipped tap-holds, Left Shift taps Copy and Cut, so a double
   Shift is a double **Right** Shift.
5. **Ambiguity is a conflict, found at binding time.** A repeated trigger, a
   sequence that is the prefix of another, a run of taps on the first step of a
   sequence and a first step an assigned keyboard slot already takes are
   refused, with the other binding named. A chord the OS reserves is reported
   and kept. Scopes that cannot meet (only in A, only in B) never conflict.
   Several counts on one key are not a conflict: the longest runs at its press,
   and a shorter one waits until the window ends, another key comes, or the key
   is held, as a tap dance does.
6. **Hook only what can start a trigger.** Windows and macOS register OS
   hotkeys for the first steps only, and capture every key only while a
   sequence waits. Linux, which sees every key, asks the engine `is_hooked`
   first: one table lookup on an ordinary key.
7. **Settings.** The switch, the double-tap window, the step timeout, the
   leader, the unknown-continuation policy (`pass` or `report`), the hint
   switch and its delay are manifest rows of `shortcut_sequences`, their
   defaults in the shared timing registry. Bindings live in
   `[shortcuts.sequences]`: a value is an action id, or an inline table
   `{ action, swallow, scope, apps }` for a swallowed first press or a
   per-application scope. Group names live in `[shortcuts.sequence_groups]`,
   keyed by the prefix (`"seq-leader-w" = "Windows"`). `release-left_ctrl-left_shift`
   opens the hotstring search out of the box (maintainer decision of 2026-12-22), a
   manifest row of `[shortcuts.sequences]`; `"none"` switches a trigger off.
   A shipped trigger is read after the user's own, so a conflict refuses the
   shipped one.
8. **One editor, one session.** The window
   `_shared/ui/shortcut_sequences_editor/` records a trigger or composes it from
   lists, so nothing in it needs a key gesture. The session behind it
   (`engine/sequences/editor.lua`, ported to AutoHotkey) validates, writes
   `[shortcuts.sequences]` and reloads the hooks;
   `sequence_editor_vectors.json` pins both.

9. **A release only watches.** `release_chord.lua` (ported to AutoHotkey) reads
   the edges of the physical modifier keys and swallows none, so Ctrl+Shift+T and
   Ctrl+Shift+click are what they were. The gesture counts when it held the two
   keys only, each once and no longer than a lone modifier tap, with no other key,
   button or wheel. Its keys are the left Ctrl and both Shifts: Alt and the Windows
   key open a menu when they go up alone, and the right Ctrl's tap-hold can act at
   its key-down. While a pair is bound, a key pressed under its partner runs no tap
   of its own on any driver (`release_partners` on Linux, `release_partner.lua` in
   the Karabiner rules, `ShortcutSequencesUnderPartner` on Windows).
10. **The system may switch its keyboard layout with the same keys.** Windows does
    it when Ctrl+Shift goes up with no key in between: a masked key pressed under
    the two keeps it from doing so while the shortcut is bound. XKB's `grp:` options
    do it at the second key's press, which only a delay on every Ctrl+Shift could
    prevent: the editor and the menu say that both happen.

## Consequences

### Positive

- One behaviour on three OSes, pinned by one corpus; the tap dance and the
  double-tap shortcuts share one notion of "twice quickly".
- No added latency on ordinary keys: they never reach the engine on Windows
  and macOS, and cost one lookup on Linux.
- No guessing between a shorter and a longer sequence: a step never waits to
  find out which one the user meant.

### Negative / Trade-offs

- A swallowed first press is replayed after the window, so with swallowing on,
  the chord's own effect comes late by the double-tap window.
- With two counts bound to one key, the shorter runs late by the same window.
- A shortcut on a key the tap-hold owns does nothing until one of the two is
  changed; the editor says so, the keyboard does not.
- Detecting conflicts with application shortcuts is limited to the chords the
  OS reserves and to Ergopti's own slots: applications do not publish theirs.

### Neutral

- A leader that is a lone modifier tap (Right Alt tapped alone) relies on each
  driver's lone-tap detection, the one the tap-hold engine already owns.

## Alternatives considered

| Alternative                                                    | Why rejected                                                                                                        |
| -------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| Vim's `timeoutlen`: let a short binding wait for a longer one  | Every press of the shorter binding would be late by the timeout, and the result depends on typing speed.            |
| Bind the release as a key combination of the tap-hold engine   | A combination takes its second key at the press and gives back synthetic modifiers: every Ctrl+Shift would change.  |
| Generate sequences into Karabiner on macOS                     | Karabiner's variables can model a sequence, but the which-key list, scopes and the editor would still need the app. |
| Three hand-written engines                                     | Three copies of timed state drift; the corpus would have nothing single to pin.                                     |
| Hook every key on Windows and macOS to see the in-between keys | Adds work to every keystroke; a hotkey on the first step and `A_PriorKey` or the event tap's next key suffice.      |
