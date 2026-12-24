<!-- packages/features/emulator/README.md -->

# @ergopti/emulator

Type in a web page as if a keyboard remapper ran: a layout with its dead keys, layers, CapsWord, tap-hold keys and text
expansion, composed into plain edits of a text field.

A visitor can try a layout or a setting without installing anything. You choose the parts: only a layout is needed, and
each feature is a package of its own that you add ([`@ergopti/tap-hold`](https://www.npmjs.com/package/@ergopti/tap-hold),
[`@ergopti/keyboard-web`](https://www.npmjs.com/package/@ergopti/keyboard-web),
[`@ergopti/hotstrings-web`](https://www.npmjs.com/package/@ergopti/hotstrings-web)).

```sh
npm install @ergopti/emulator @ergopti/layouts
```

<!-- example -->

```js
import { readFile } from 'node:fs/promises';
import { applyOps, createEmulator } from '@ergopti/emulator';
import { CAPS_WORD_DEFAULTS, compilePolicy, createCapsWord } from '@ergopti/keyboard-web';
import { catalogueEntry, compileLayout, createTypist } from '@ergopti/layouts';

const { file, keycode_convention } = catalogueEntry('ergopti');
const url = new URL(import.meta.resolve(`@ergopti/layouts/registry/${file}`));
const capsWord = compilePolicy(CAPS_WORD_DEFAULTS);
if (!capsWord.ok) throw new Error(capsWord.reason);
const emulator = createEmulator({
	typist: createTypist(compileLayout(await readFile(url, 'utf8'), keycode_convention)),
	capsWord: createCapsWord(capsWord.policy)
});

// The keys a QWERTY keyboard marks A, S and D, then Space, first with CapsWord on.
let state = { value: '', start: 0, end: 0 };
let at = 0;
emulator.toggleCapsWord(at);
for (const code of ['KeyA', 'KeyS', 'KeyD', 'Space', 'KeyA', 'KeyS', 'KeyD']) {
	({ state } = applyOps(state, emulator.keydown({ code, at: (at += 100) })));
	emulator.keyup({ code, at: (at += 50) });
}
console.log(state.value);
```

It prints:

```text
AIE aie
```

In a page, `fromKeyboardEvent(event)` turns a browser event into the emulator's; the full wiring is
[below](#public-api).

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

## Purpose

The site lets visitors try Ergoptia without installing it. This package routes
each physical key event through the web adapters in the drivers' own order and
returns the edits a text field must apply. It decides nothing itself: every
rule belongs to an adapter, and each adapter replays the drivers' shared
corpora, so the emulation types what a driver types.

| Step                            | Adapter (package)                                     | Twin of                                     |
| ------------------------------- | ----------------------------------------------------- | ------------------------------------------- |
| tap or hold                     | `@ergopti/tap-hold`                                   | the Linux engine (follows Windows)          |
| navigation layer                | `@ergopti/keyboard-web` `createNavLayer`              | the layer loader on every driver            |
| layout, dead keys, Ergopti+     | `@ergopti/layouts`                                    | `keylayout_emulation.lua` and its AHK twin  |
| CapsWord                        | `@ergopti/keyboard-web` `createCapsWord`              | `caps_word_auto_off.lua`, the Linux manager |
| repeat (magic) key              | `@ergopti/keyboard-web` `repeatKey`                   | Linux `repeat_key.lua`                      |
| hotstrings, families, Backspace | `@ergopti/hotstrings/web` + `@ergopti/hotstrings-web` | the shared hotstring engine                 |
| typography                      | `@ergopti/hotstrings-web` `TypographyEngine`          | the shared typography rules                 |
| metrics                         | `@ergopti/metrics` `src/web/recorder.js`              | the metrics canon and the analyser          |

## Public API

The public entry is `src/web/index.js`.

```js
import { catalogueEntry, compileLayout, createTypist } from '@ergopti/layouts';
import { applyOps, createEmulator, fromKeyboardEvent } from '@ergopti/emulator';

const entry = catalogueEntry('ergopti_plus');
const typist = createTypist(compileLayout(keylayoutText, entry.keycode_convention));
const emulator = createEmulator({
	typist /*, tapHold, nav, capsWord, repeat, hotstrings, typography, recorder */
});

let state = { value: '', start: 0, end: 0 };
field.addEventListener('keydown', (event) => {
	event.preventDefault(); // the emulation types, never the browser's own layout
	const result = applyOps(state, emulator.keydown(fromKeyboardEvent(event)));
	state = result.state; // write state.value and the selection back to the field
	show(result.rest); // shortcuts, system actions, layer and CapsWord changes
});
field.addEventListener('keyup', (event) =>
	emulator.keyup({ code: event.code, at: event.timeStamp })
);
setInterval(() => apply(emulator.tick(performance.now())), 20); // tap-hold thresholds, CapsWord idle
```

- `createEmulator(parts)`: `typist` is required; every other part is optional,
  so a page loads only what it demos:
  - `tapHold: { engine, names }`: `createTapHoldEngine(...)` and `createKeyNames(TAP_HOLD_DATA)`.
  - `nav`: `createNavLayer({ os, layer })`, entered by a tap-hold `hold_layer`.
  - `capsWord`: `createCapsWord(compilePolicy(CAPS_WORD_DEFAULTS).policy)`; a tap action
    `caps_word` or `toggleCapsWord(at)` switches it.
  - `repeat: { magicKey, delimiterChars, resolve: repeatKey }`.
  - `hotstrings: { matcher, undo?, expand? }`: a `HotstringMatcher` over
    `loadCatalogue(...)`, an `ExpansionUndo`, `expandOutput`.
  - `typography: { engine, undo }`: a `TypographyEngine` over the hotstrings
    package's `catalog/common/typography.json`, and an `ExpansionUndo` of its own.
  - `recorder`: `createRecorder(...)`; it receives every typed, erased, expanded and
    repeated character.
- The emulator: `keydown(event)`, `keyup(event)`, `tick(at)`, `pointer(kind, at)`
  (a click: the typed buffer and a pending dead key are forgotten, CapsWord may end),
  `toggleCapsWord(at)`, `reset()`, `buffer`, `layer`. Times never go back; a bad part throws. Each
  call returns operations (`OPS`):
  - `insert {text}` and `delete {count}`: the text to change;
  - `pass {code}`: a key the browser handles, such as Backspace, Enter or an arrow;
  - `key {key, mods}`: a navigation keystroke;
  - `shortcut {mods, char}`, `action {action, labelKey?}`, `layer {layer, active}`
    and `caps_word {active, reason}`: what the page performs or shows.
- `fromKeyboardEvent(event)`: the emulator's event of a browser `KeyboardEvent`
  (AltGraph read as the layout's AltGr).
- `applyOps(state, ops)`: applies the operations to `{value, start, end}` as a
  textarea would (a synthetic keystroke moves no caret) and returns the
  operations it cannot apply, to show.
- `textPlanner(model, keyOf)`: how a layout types a text, for the tap-hold
  one-shot Shift and for scripted demos.
- `BROWSER_LIMITS`: the features below, by id, with the simulation each takes.

### The demo page

`src/web/demo/` is the smallest working assembly of every adapter, without a
framework. Run it from the repository root with `npm run demo:emulator`. Vite,
already a repository tool, resolves the workspace packages and compiles
`@ergopti/hotstrings-web`'s TypeScript. `vite.config.js` holds the aliases the
site needs too. The demo's words come from `catalog/languages/english/demo.json`, its
look from the custom properties at the top of `demo.css`, which a page maps to
its own design tokens.

## What the browser cannot run

| Id (`BROWSER_LIMITS`)               | Why                                                                 | Faithful simulation                                                       |
| ----------------------------------- | ------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| `os_shortcuts`                      | Ctrl, Alt, Win chords belong to the browser and the OS              | show the chord (`Ctrl + c`, the layout's character) and its usual meaning |
| `system_layout_install`             | a page cannot install or select a system layout                     | say the layout is emulated on top of the visitor's own                    |
| `reserved_browser_keys`             | the browser keeps Ctrl+W, Ctrl+T, Alt+F4, Win, the Alt menu         | note it near the demo; offer an on-screen latch for AltGr                 |
| `tap_actions_copy_paste_alt_tab`    | copy, paste and window switching act outside the page               | a toast naming the action                                                 |
| `os_key_repeat`                     | key repeat timing is the OS's                                       | none needed: the browser's repeat events are passed on                    |
| `macos_karabiner_semantics`         | macOS decides a tap-hold at the next press                          | the demo shows Windows and Linux semantics; say so                        |
| `window_media_system_layer_actions` | window moves, volume, brightness, Spotlight                         | a toast with the action's label key and the chord the driver sends        |
| `layer_call_handlers`               | `call:` handlers run native code                                    | a toast with the handler's label                                          |
| `caps_lock_lock`                    | the real CapsLock state is the OS's                                 | type the layout's CapsLock level while CapsWord is on                     |
| `dynamic_hotstrings`                | dates, personal information                                         | example values from per-locale data                                       |
| `selection_clipboard_llm`           | selection, clipboard and AI placeholders                            | example values from per-locale data                                       |
| `final_result_and_cascade_limit`    | `@ergopti/hotstrings-web` has no `final_result` nor cascade limit   | a note; 54 shipped entries may cascade further than on a driver           |
| `app_use_and_persistence`           | app-use capture, per-application stats, the keystats store, history | metrics of the visit only, reset on reload                                |

## Data

`catalog/languages/<language>/demo.json`: the demo's sample texts and labels,
one file per language (English now). Every sample must be typable on the demo's
layouts. The adapters hold their own data.

## Tests

Run the module's tests from the repository root:

```sh
npm test --workspace @ergopti/emulator
```

`tests/web/integration/` types through the emulator with every real adapter.
They are Ergopti+, the shipped tap-hold preset, the recommended layer, CapsWord,
the repeat key, the typography rules and the shipped hotstrings. The hotstrings
come from `@ergopti/hotstrings-web`'s sources, loaded with Node's type stripping. The tests
pin the routing; each adapter's parity
with the drivers is its own package's test.

## How to add…

- How to add a feature to the emulation: give it a web adapter in its own
  module, with its corpus parity test. Then route its events in
  `src/web/emulator.js`, or in `src/web/typing.js` when it changes the text typed.
  Last, add a scenario to `tests/web/integration/`.
- How to add a demo language: add `catalog/languages/<language>/demo.json`
  with the same keys as `english/demo.json`.
- How to record a new browser limit: add it to `src/web/browser_limits.js` and
  to the table above.
