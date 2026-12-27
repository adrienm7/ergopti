<!-- packages/features/tap-hold/README.md -->

# @ergopti/tap-hold

Tap-hold keys for the browser: one key that does one thing when tapped and another when held, decided from plain key events.

![Caps Lock tapped types Enter; Caps Lock held with C gives Ctrl + C.](https://raw.githubusercontent.com/adrienm7/ergopti/main/packages/features/tap-hold/docs/tap-or-hold.svg)

Custom keyboards have had this for years: Caps Lock that is Enter when tapped
and Ctrl when held, or a Space that opens a layer. This package takes the
decision in JavaScript, with no dependency and no DOM: you give it key presses
and their times, it returns what applications would receive. Use it to build a
demo, a typing trainer, a remapping preview or a test of your own settings. It
only sees the page's own events: it cannot remap the keyboard of the system.

```sh
npm install @ergopti/tap-hold
```

<!-- example -->

```js
import {
	TAP_HOLD_DATA,
	createKeyNames,
	createStrokeReader,
	createTapHoldEngine,
	spellStroke
} from '@ergopti/tap-hold';

// Caps Lock: Enter when tapped, Ctrl when held.
const engine = createTapHoldEngine({
	defaults: TAP_HOLD_DATA,
	bindings: { caps_lock: { tap: 'enter', hold: 'ctrl', threshold_ms: 200 } }
});
const names = createKeyNames(TAP_HOLD_DATA);
const strokes = createStrokeReader(TAP_HOLD_DATA);

/**
 * @param {'down' | 'up'} type
 * @param {string} code A KeyboardEvent.code.
 * @param {number} at Milliseconds.
 */
function send(type, code, at) {
	const events = [...engine.tick(at), ...engine.process({ type, key: names.keyOfCode(code), at })];
	for (const stroke of strokes.read(events)) console.log(`${at} ms: ${spellStroke(stroke)}`);
}

send('down', 'CapsLock', 0);
send('up', 'CapsLock', 80); // released alone and quickly: a tap

send('down', 'CapsLock', 1000);
send('down', 'KeyC', 1050); // another key while it is down: a hold
send('up', 'KeyC', 1100);
send('up', 'CapsLock', 1150);
```

It prints:

```text
80 ms: enter
1050 ms: ctrl+KeyC
```

In a page, pass `event.code` and `event.timeStamp` from the `keydown` and `keyup`
events, and call `engine.tick(performance.now())` from a timer.

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says
how. The engine comes from [Ergopti](https://github.com/adrienm7/ergopti), whose
desktop app does the same on Windows, macOS and Linux:
[ergopti.fr](https://ergopti.fr). Try it in your browser in the
[playground](https://ergopti.fr/playground).

## Purpose

The site lets a visitor try Ergoptia's tap-hold keys live. This package is the
browser port of the Linux engine (`packages/features/tap-hold/src/linux/engine/engine.lua`),
which follows the Windows hotkeys. It is pure: it takes physical key events and
their time, and returns the key events, actions and layer changes applications
would receive. It draws nothing, reads no DOM and never reads the clock. What a
key types in a layout, what a catalog action does and what the navigation
layer maps belong to the caller (the layout, actions and layer modules).

The same folder holds the desktop app's own side, which the npm package leaves
out: the rules macOS and Linux share in `src/common/`, each driver's code in
`src/<os>/`, the shipped settings in `catalog/common/` and the cases every driver
replays in `tests/common/unit/`. The app still loads them from its `tap_hold/`
folders, generated copies of this package: edit them here, never there.

## Public API

The public entry is `src/web/index.js`.

- `createTapHoldEngine(options)` returns an engine. Options:
  - `defaults` (required): `TAP_HOLD_DATA`.
  - `bindings` (required): catalog id to `{ tap?, hold?, hold_layer?, threshold_ms, enabled? }`,
    the shape of the shared decision corpus. `tap` is a key (`enter`, `tab`, `backspace`,
    `escape`, `delete`, `space`, `caps_lock`), `one_shot_shift`, `none` or a catalog
    action id; absent, the key types itself. `hold` joins hold-picker modifiers with `+`.
  - `loneTapMaxMs` (`tap_holds.lone_modifier_tap_max_ms`), `oneShotTimeoutMs`
    (`tap_holds.sticky_timeout_ms`, 0 = no limit): absent, the shared defaults.
  - `keyText(key)`, `planText(text)`, `oneShotResult(char)`: required by a one-shot
    Shift binding. `planText` returns `[{ key, mods: ['shift'|'altgr'] }]` or `null`.
  - optional `layerMaps(layer, key)`, `tapBlocked(action)`, `capsLocked()`, `titleCase(text)`.
- `engine.process({ type: 'down'|'up'|'repeat', key, at })` and `engine.tick(at)` return
  an array of events: `{ type: 'down'|'up'|'repeat', key, handoff? }` (keys that reach
  applications, the holds' modifiers among them), `{ type: 'action', action, binding }`,
  `{ type: 'text', text }` (text the layout cannot type), `{ type: 'layer', layer, active }`,
  `{ type: 'layer_key', layer, key, edge }`, `{ type: 'one_shot_shift', until }` and
  `{ type: 'mask' }` (where the drivers tap F24 so a lone Alt opens no menu).
  Call `tick(at)` before each event and from a timer; `at` never goes back.
- `engine.activity()` (a click or the wheel), `engine.releaseAll()`, `engine.snapshot(at)`,
  `engine.handles(key)`.
- `createKeyNames(TAP_HOLD_DATA)`: `keyOfCode(KeyboardEvent.code)`, `codeOfKey(key)`,
  `modifierRole(key)`. A catalog key is named by its catalog id, any other key by its code.
- `createStrokeReader(TAP_HOLD_DATA).read(events)` gives `{ key, mods }` strokes;
  `spellStroke` writes them as the corpus does (`ctrl+shift+KeyA`).
- `recommendedBindings()` (the shipped Ergopti preset), `createOneShotResult(data, magicChar)`,
  `TAP_HOLD_DATA`, `tapMaxMs`, `titleCase`.

A key whose hold is a modifier still types its tap when it is released alone
before `loneTapMaxMs` (500 ms by default), even past its `threshold_ms`: nobody
holds Ctrl alone on purpose. Pass `loneTapMaxMs: 0` for the strict threshold.

`recommendedBindings()` includes a one-shot Shift, so an engine that uses it needs
`keyText`, `planText` and `oneShotResult`.

## Data

None hand-edited. `_generated/web/tap_hold_data.js` is generated by
`node tools/build/gen-tap-hold-web-data.cjs` from `packages/features/tap-hold/catalog/common/defaults.toml`
(catalog, rollover keys, hold picker, preset), `_shared/core/timing/data/constants.toml`
(tap minimum, global delay, one-shot timeout), the value schema and the features manifest
(lone-tap window bounds and default), `one_shot_shift.json`, and `physical_keys.json` with
the Linux engine's `KEY_CODES` (each key's KeyboardEvent.code). Never edit it by hand.

## Tests

```sh
npm test --workspace @ergopti/tap-hold
```

`tests/web/unit/` holds every test; they need Node only. `decision_corpus.test.js`
replays every vector of `packages/features/tap-hold/tests/common/unit/tap_hold/decision_vectors.json` (count
pinned by the Lua contract) and `thumb_backspace_vectors.json`, the corpora the Linux
suite replays. `engine.test.js` checks the generated data is fresh and the browser-only
behavior.

## What the browser cannot run

- True OS modifiers: a hold's Ctrl or Shift exists only inside the page; it never
  reaches another application or the OS shortcuts (Alt+Tab, Win, the launcher).
  `alt_tab_monitor`, `copy`, `paste` and every other action are returned as events;
  the page can only show what they would do.
- The browser reserves some keys: Ctrl+W, Ctrl+T, Alt+F4, the Win key and Alt menus may
  never reach the page, so a chord on them cannot be shown.
- Key repeat belongs to the OS: the page sees the OS's repeat rate, not the drivers'.
- A timer in a background tab is throttled, so a hold decided by its threshold waits
  for the next event there.
- macOS: Karabiner decides a dual-role key at the next key's press and has no rule on
  the order of the releases. The simulation shows the Windows and Linux semantics and
  should say so; the corpus lists the macOS differences under `divergences`.
- Several keyboards sharing one key, the hook's custody journal, sticky modifier
  actions, the navigation layer's chords and repeat counts, and the Copilot chord
  (no single key code) are not ported.

## How to add…

- How to add a tap-hold key: add it to `[tap_hold.catalog]` with a `linux` column and to
  the Linux engine's `KEY_CODES`, then rerun the generator.
- How to change a rule: change the Windows and Linux engines first, add a vector to
  `decision_vectors.json` that both Lua and this package replay, then port it:
  what a binding compiles to in `src/web/bindings.js`, the tap-or-hold decision in
  `src/web/events.js`, what a tap types in `src/web/taps.js` and the one-shot Shift in
  `src/web/one_shot.js`. Then port it to the Java of the phones, `src/android/engine/`,
  whose test replays the same vectors and thousands of random sequences this package
  answered (`tap-hold-cases.mjs` of the Android app): it fails until both agree.
