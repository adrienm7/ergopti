<!-- packages/features/keyboard-web/README.md -->

# @ergopti/keyboard-web

CapsWord, a navigation layer and a repeat key for the browser, decided from plain key events.

- **CapsWord** types one word in capitals, then ends by itself: no Caps Lock to forget.
- A **navigation layer** turns letters into arrows, Home, End or Delete while a key is held.
- The **repeat key** doubles the letter before it, so a double letter needs no double press.

You give the events and their times, it returns what applications would receive. It has no DOM, no timer and no
dependency, so it runs in a demo, a typing trainer or a test. It sees the page's own events only: it cannot remap the
keyboard of the system.

```sh
npm install @ergopti/keyboard-web
```

<!-- example -->

```js
import {
	CAPS_WORD_DEFAULTS,
	compilePolicy,
	createCapsWord,
	createNavLayer,
	defaultDelimiterChars,
	repeatKey
} from '@ergopti/keyboard-web';

// CapsWord: capitals until the word ends.
const compiled = compilePolicy(CAPS_WORD_DEFAULTS);
if (!compiled.ok) throw new Error(compiled.reason);
const capsWord = createCapsWord(compiled.policy);
capsWord.activate(0);
let typed = '';
for (const [index, char] of [...'nasa is'].entries())
	typed += capsWord.typeText(char, index * 100).text;
console.log(typed);

// The navigation layer: 3 then K moves the caret three times.
const nav = createNavLayer({ os: 'windows', layer: 'nav' });
nav.enter();
nav.press('Digit3');
console.log(nav.press('KeyK')?.chords.length, 'arrow presses');

// The repeat key: « po » then the key gives « poo ».
const repeat = repeatKey('po★', '★', { delimiterChars: defaultDelimiterChars('★') });
console.log(repeat.fires && repeat.replacement);
```

It prints:

```text
NASA is
3 arrow presses
o
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

## Purpose

The site's emulator (`@ergopti/emulator`) lets a visitor try Ergoptia in the
page. This package gives it the keyboard rules the drivers run, as pure ES
modules fed events with their timestamps: no DOM, no timer, no clock.

- **CapsWord**: the browser port of the shared auto-off policy
  (`packages/features/keyboard/src/common/engine/caps_word_auto_off.lua` and its AutoHotkey twin)
  and the session the Linux manager runs around it.
- **Navigation layer**: the recommended layer file resolved per OS by the
  reference loader `tools/lib/layouts/keymap-layers.cjs`, and the drivers' repeat count.
- **Repeat and magic key**: the mid-word repeat (`po★` gives `poo`) and the
  magic key's default character per layout family.

It leaves the hotstrings to `packages/features/hotstrings`, whose composer calls
`repeatKey()` when nothing matched. The tap-hold decision (which key holds a
layer) belongs to `@ergopti/tap-hold`, and typing through a layout to the layout
packages. It carries no user-facing text: labels are locale keys.

## Public API

The public entry is `src/web/index.js`; nothing else may be imported from
outside the package.

### CapsWord (`src/web/caps_word.js`, `src/web/caps_word_session.js`)

| Export                                                                                                     | What it does                                                                                                                                                                            |
| ---------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `CAPS_WORD_DEFAULTS`                                                                                       | The `[shortcuts.caps_word]` manifest defaults (frozen).                                                                                                                                 |
| `POINTER_KINDS`, `KEY_KINDS`                                                                               | The declared kinds of pointer event and of key that a setting ends CapsWord on.                                                                                                         |
| `compilePolicy(values, pointerKinds?)`                                                                     | `{ ok: true, policy }` or `{ ok: false, reason }` with the Lua reasons.                                                                                                                 |
| `endsOnText`, `endsOnKey`, `endsOnKeystroke`, `endsOnChord`, `endsOnPointer`, `idleDelayMs`, `idleExpired` | The policy's rules; an unknown key or kind throws.                                                                                                                                      |
| `terminatorRows()`, `withTerminator(list, key, checked)`                                                   | The menu rows and a checkbox change in catalogue order.                                                                                                                                 |
| `createCapsWord(policy)`                                                                                   | One session: `activate(now)`, `deactivate()`, `toggle(now)`, `setPolicy(p)`, `typeText(text, now)`, `pressKey(name, now, mods?)`, `pointer(kind)`, `tick(now)`, `deadline()`, `active`. |
| `capsWordKeyName(event.key)`, `pointerKindOfEvent(event)`                                                  | The browser events in the policy's names.                                                                                                                                               |
| `capsWordText(text)`                                                                                       | Capitals, code point by code point, for a page without a CapsLock level.                                                                                                                |
| `CAPS_WORD_END`                                                                                            | The stable reasons a session ends with.                                                                                                                                                 |

### Navigation layer (`src/web/nav_layer.js`)

| Export                          | What it does                                                                                                                                               |
| ------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `NAV_PLATFORMS`, `layerIds(os)` | The OSes and the layer ids of the recommended file.                                                                                                        |
| `navBinding(os, layer, code)`   | The loader's resolution with its `canonical` form (`keystroke:ctrl+Home`, `call:maximize_window`, `repeat_count:3`, `none`), or `null` for an unbound key. |
| `navAction(id)`                 | The action's editor `group`, `label_key` and `repeatable`.                                                                                                 |
| `createNavLayer({ os, layer })` | `enter()`, `leave()`, `press(code)`, `held`, `count`.                                                                                                      |
| `NAV_EMULATION`                 | What a press says to show: `text`, `announce`, `count` or `none`.                                                                                          |

`press()` returns `{ code, canonical, kind, action, labelKey, group, handler,
emulation, chords }`, `chords` being what the driver sends with the repeat
count applied. A synthetic `KeyboardEvent` moves no caret, so for `text` the
page applies the chords (or the `action` id) to its own text model.

### Repeat and magic key (`src/web/repeat_key.js`)

| Export                                                                  | What it does                                                                                                         |
| ----------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `repeatKey(buffer, magicKey, { delimiterChars, startIsWordBoundary? })` | `{ fires: false }` or `{ fires: true, replacement, backspaceCount: 1 }`. `buffer` includes the magic key just typed. |
| `defaultDelimiterChars(magicKey)`                                       | The end characters enabled out of the box, the magic key in the consumed slot.                                       |
| `layoutMagicKey(baseTextOf)`                                            | The layout family's default (`ù`, `;`) or the manifest default.                                                      |
| `isHotstringWordChar(char)`                                             | The drivers' word-character rule.                                                                                    |
| `DEFAULT_MAGIC_KEY`, `MAGIC_KEY_MARKER`, `REPEAT_KEY_ENABLED`           | Manifest defaults and the marker hotstring data writes.                                                              |

### Example

```js
import {
	CAPS_WORD_DEFAULTS,
	compilePolicy,
	createCapsWord,
	createNavLayer,
	defaultDelimiterChars,
	repeatKey
} from '@ergopti/keyboard-web';

const capsWord = createCapsWord(compilePolicy(CAPS_WORD_DEFAULTS).policy);
capsWord.activate(event.timeStamp);
capsWord.typeText('a', event.timeStamp); // { text: 'A', ended: false, reason: null }
setTimeout(() => capsWord.tick(performance.now()), capsWord.deadline() - performance.now());

const nav = createNavLayer({ os: 'windows', layer: 'nav' });
nav.enter();
nav.press('Digit3');
nav.press('KeyK').chords; // three ArrowLeft chords

repeatKey('po★', '★', { delimiterChars: defaultDelimiterChars('★') });
// { fires: true, replacement: 'o', backspaceCount: 1 }
```

## Data

None hand-edited. `_generated/web/` holds the projections the browser reads
instead of the TOML, Lua and classic scripts the drivers read:

- `keyboard_data.js` (`tools/build/site/gen-keyboard-web-rules.cjs`): the
  delimiter catalogue (`Terminators.spec.js`), the CapsWord defaults and pointer
  kinds (`manifest.toml`), the delay declaration (`value_schema.json`), the
  lists of keys (`caps_word_auto_off.lua`) and the magic key families
  (`magic_key.json`).
- `text_rules.js` (same generator): the analyzer's `isWordChar` and
  `layoutMagicChar` (`shortcut_typing.js`), their source text verbatim.
- `nav_layers.js` (`tools/build/site/gen-keyboard-web-layers.cjs`):
  `layers.recommended.toml` resolved per OS by `keymap-layers.cjs`, with each
  action's group and label key.

## Tests

```sh
npm test --workspace @ergopti/keyboard-web
node tools/test/test-keyboard-web-corpora.cjs
node tools/test/test-keyboard-web-generated.cjs
```

`tests/web/unit/` checks the sessions (CapsWord, layer repeat count, repeat
rule) from the package alone, under Node on any OS. The two `tools/test/`
gates replay the shared corpora (`caps_word/auto_off_vectors.json`,
`hotstrings/repeat_key_vectors.json`, `hotstrings/magic_key_vectors.json`, the
recommended-file vectors of `keymap_layers/vectors.json`) and hold every
generated file to its generator and sources.

## What the browser cannot run

| Feature                                                                                                                                                        | Why                                                                                | What a faithful simulation shows                                                                                                               |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| Layer actions of the `window`, `media` and `system` groups (maximize, snap, window to monitor, volume, mute, brightness, Spotlight) and every `call:<handler>` | OS shortcuts and native handlers; a page cannot move windows or change the volume. | A toast labelled with the action's `labelKey` (`sg_actions.<id>` or `layer_actions.<id>`), and `canonical` as the chord the driver would send. |
| Raw keystrokes outside text editing (F2, F12, macOS F-keys, window cycling on Tab)                                                                             | They belong to the focused application or the OS.                                  | A toast naming the chord from `canonical`.                                                                                                     |
| Line moves and duplicates (`move_line_up`, `duplicate_line_down`)                                                                                              | Editor shortcuts; a plain text field has none.                                     | The page may apply the action id to its text model, else announce it.                                                                          |
| The wheel and mouse-button layer keys                                                                                                                          | The browser cannot take the mouse for the hold as the Linux hook does.             | Not bound in the emulator.                                                                                                                     |
| CapsWord's CapsLock lock                                                                                                                                       | The drivers lock the system CapsLock; a page cannot.                               | `active` tells the page to type the layout's CapsLock level, or `capsWordText()`.                                                              |

## How to add…

- **A delimiter, a CapsWord default or a magic key family**: change the shared
  source (`Terminators.spec.js`, `manifest.toml`, `magic_key.json`), then run
  `node tools/build/site/gen-keyboard-web-rules.cjs`.
- **A layer binding or action**: edit `layers.recommended.toml` or
  `layer_actions.toml`, then run `node tools/build/site/gen-keyboard-web-layers.cjs`.
- **A browser key or pointer event**: extend `BROWSER_KEY_NAMES` or the pointer
  maps in `src/web/caps_word.js`. The module refuses to load when its maps miss a
  declared kind or a listed key.
