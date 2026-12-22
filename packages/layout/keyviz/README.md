<!-- packages/layout/keyviz/README.md -->

# @ergopti/keyviz

Draw any macOS `.keylayout` on any keyboard geometry, as an accessible SVG and a table. No dependency, no build
step: plain ES modules that run in a browser and in Node.

## Purpose

The keyboard display the site, the Lab and the app WebViews share: its only layout input is a `.keylayout`, and
it imports nothing of the repository. It leaves reading and writing Ergopti's own source format to the layout
modules, and the Unicode character names to the page that mounts it.

- **Input: a `.keylayout`.** Every character comes from the file: each modifier layer its modifierMap defines (base,
  Shift, Option/AltGr, Caps Lock…) and every dead key with all its outputs, a dead key reached from another included.
- **Geometries as data:** ISO, ANSI, ABNT, JIS, ISO and ANSI laptops, ErgoDox, Moonlander, TypeMatrix 2030, Planck
  (4×12), Preonic (5×12), Corne (3×6+3), Lily58/Sofle (4×6+5), Kinesis Advantage and the « ergo » board of Ergo-L.
  A geometry holds positions, sizes, shapes (the ISO Enter L), rotations, codes, hands and fingers; never a character.
- **A customization step** between the layout and the drawing: show some layers or one, show what a dead key gives,
  move a key's outputs to another position, give keys functional legends or tap-hold pairs, overlay another layer's
  labels (a navigation layer).
- **Accessible output:** every key is a button with a name that says each of its characters and layers, one tab stop
  for the board with arrow-key movement, Enter or a click on a dead key shows its outputs, on a modifier (Shift, AltGr,
  Caps Lock, Ctrl, a layer key) latches it, with combinations (Shift + AltGr); Escape goes back. Light and dark themes
  at 7:1 contrast, keys at least 44 CSS pixels wide, and a table view of the same data.
- **Two looks** (`LOOKS`): `contrast`, the default, holds every legend at 7:1 on light or dark keys; `classic` draws
  keys as Ergopti's first site did — translucent finger hues along a rainbow, a saturated edge under each key, light
  white type, the key's first layer centred at 0.4 of a key with a different Shift output stacked over it, black
  function keys, Win and Option spelled out. Its white type reads at 7:1 too: the faces of the lighter hues (cyan,
  olive, green, the default teal) are darkened as little as reaches it, in their hue, their edges kept.
- **Readable keys:** each layer's character keeps one place on every key (base bottom left, Shift top left, AltGr
  bottom right, Shift + AltGr top right), two layers typing the same character show it once, empty keys are outlined,
  dead keys are hatched where their dead output sits, rotated keys keep upright legends, and every legend takes a size
  from one type scale in key units, shrunk until it fits. A legend under the board explains the places and the colours.
- **Magnifier:** hovering or focusing a key shows it large, each character with its layer, its code point and its
  Unicode name (from a `characterName` function the page gives: the package carries no character table).
- **Optional tools:** a layer selector, a geometry selector and SVG and PNG downloads of the board as drawn.

## Public API

The public entry is `src/web/index.js`, imported as `@ergopti/keyviz`; the stylesheet is `@ergopti/keyviz/keyviz.css`.
Nothing else of the package may be imported from outside it. `src/web/index.js` re-exports everything of
`src/common/index.js`, the DOM-free part (reading, geometries, view model, SVG and table rendering, the legend and
magnifier panels), and adds the browser board (`mountKeyviz`, `nearestKey`, `rowEdge`) and its exports (`boardSvgText`,
`boardPngBlob`, `fileStem`).

```js
import { parseKeylayout, getGeometry, mountKeyviz } from '@ergopti/keyviz';
import '@ergopti/keyviz/keyviz.css';

const text = await (await fetch('/layouts/my_layout.keylayout')).text();
// `iso` when the file numbers the key left of 1 as code 10, `ansi` (Apple's kVK names) otherwise.
const model = parseKeylayout(text, { convention: 'ansi' });

const keyboard = mountKeyviz(document.querySelector('#keyboard'), {
	model,
	geometry: getGeometry('iso'),
	options: { name: 'My layout' }
});

// Later: another layer alone, another board, or what the circumflex gives.
keyboard.update({ options: { single: 'option' } });
keyboard.update({ geometry: getGeometry('ergodox') });
keyboard.destroy();
```

The layer a board shows is a small state, `{layer, deadKey}`: `layer` is `all` (every slot), `base`, a modifier
combination (`shift`, `option`, `shift_option`, `caps`, `command`…) or `layer` (an overlay), and `deadKey` an open dead
key. A page with its own controls owns it: it passes `layerState` and `onLayerState`, and redraws the board when the
board asks for another state, so the board and the controls always agree.

```js
const keyboard = mountKeyviz(element, {
	model,
	geometry: getGeometry('iso'),
	layerState: { layer: 'all', deadKey: null },
	onLayerState: (next) => keyboard.update({ layerState: next, options: myOptionsFor(next) }),
	controls: { layers: true, geometries: ['iso', 'ergodox', 'typematrix_2030'] },
	exports: true,
	look: 'classic', // or 'contrast', the default
	colorLegend: 'fingers',
	characterName: (char) => myUnicodeNames.nameOf(char.codePointAt(0))
});
```

A page marks keys of its own through `options.keys`, by key id: `classes`, CSS custom properties in `style` (a heat
colour its stylesheet reads), an accessible `name` and `description` that say what the key means on that page, a
`pressed` state that makes the key a toggle button, and a `badge` of up to three characters in its corner (hidden from
assistive technology: the page says it in words), and a `tooltip` a hovering pointer shows. An editor passes
`onMove({from, to, copy})` to let the reader drag a key onto another, `focusKey` to say which key holds the board's tab
stop, and `layerKeys: false` when every key is the page's to choose, dead keys and modifiers included:

```js
const keyboard = mountKeyviz(element, {
	model,
	geometry,
	focusKey: 'KeyE',
	options: {
		keys: { KeyE: { pressed: true, style: { '--heat': '40%' }, name: 'e, 12 %', badge: '1' } }
	},
	onKey: ({ key }) => select(key.id),
	onMove: ({ from, to, copy }) => (copy ? copyKey(from, to) : swapKeys(from, to))
});
```

Without `onLayerState`, the board keeps the state itself (`nextLayerState` and `layerStateOptions` are exported for a
page that wants the same rules).

Without the DOM (server-side rendering, static pages, tests), build the view model and render strings:

```js
import { buildViewModel, renderSvg, renderTable } from '@ergopti/keyviz';

const view = buildViewModel(model, getGeometry('ansi'), {
	slots: ['base', 'shift', 'option', 'shift_option'],
	deadKey: null,
	remap: { KeyB: 'KeyN' }, // the B position shows what the N key types
	keys: { CapsLock: { tap: 'enter', hold: 'control' } },
	labels: { layers: { shift: 'Maj' } } // your words; English by default
});
const svg = renderSvg(view); // renderSvg(view, { look: 'classic' }) for the classic look
const shown = renderSvg(view, { keyRole: 'img' }); // a board that only shows: its keys are images, not buttons
const table = renderTable(view);
```

The model (`parseKeylayout`) maps W3C `KeyboardEvent.code` positions to the cell each layer types:
`{kind: 'text', text}`, `{kind: 'control', text}` or `{kind: 'dead', state, terminator}`; `deadKeys[state].keys` gives
the same map after that dead key. `readKeylayout` returns the lower-level canonical form (schema 1) shared with
Ergopti's other readers.

The page styles the board through the custom properties of `keyviz.css` (`--keyviz-key-bg`, `--keyviz-text`,
`--keyviz-dead`…), `data-theme="dark"` or `"light"` on the root or an ancestor, and `data-colors="fingers"` to colour
keys by finger. The classic look reads its own properties (`--keyviz-classic-hue`, `-saturation`, `-lightness` and
`-opacity` for the edge and border, `-face-saturation` and `-face-lightness` for the face under the type), so a page
tints a key by setting its hue and face, as the site does for its frequency heat map.

## Data

None. The geometries are code, one builder call per board, in `src/common/geometries/`; a geometry holds positions,
sizes, shapes, codes, hands and fingers, never a character. The user-facing words are the page's: it passes them as
`labels` (English by default).

## Tests

Run the module's tests from the repository root:

```sh
npm test --workspace @ergopti/keyviz
```

`tests/common/unit/` tests the DOM-free code of `src/common/` with the `.keylayout` fixtures of
`tests/common/unit/fixtures/`; `tests/web/unit/` tests the browser board's DOM-free rules. Both run under Node on every
platform, with no browser. Outside the package, `tools/test/test-keyviz-boundary.cjs` holds its import
boundary, `tools/test/test-keyviz-keylayout-parity.cjs` checks it reads the shipped layouts as the web composer
does, and `tools/test/test-keyboards-use-keyviz.cjs` checks that every keyboard Ergopti displays is drawn by keyviz.

## How to add…

- How to add a geometry: write it in `src/common/geometries/staggered.js` (row-staggered boards) or
  `src/common/geometries/ergonomic.js` (split and ortholinear boards) with the builders of `build.js`, add it to
  `GEOMETRIES` in `src/common/geometries/index.js`, and let `tests/common/unit/geometry.test.js` check its schema.
- How to add a functional legend (a key's symbol and name): add it to `LEGENDS` in `src/common/legends.js`.
- How to change a colour or a size of the board: change the custom properties of `src/web/keyviz.css`; the classic
  look's type sizes are `CLASSIC_TYPE_SCALE` in `src/common/render.js`, its colours the `data-look='classic'` rules of
  `src/web/keyviz.css` (pinned by `tests/web/unit/classic_style.test.js`).

## Credits

The geometries are written from the boards' public dimensions. The idea of a layout drawn on interchangeable geometries,
and the slot placement of the four levels, follow Fabien Cazenave's [Kalamine](https://github.com/OneDeadKey/kalamine)
and [x-keyboard](https://github.com/OneDeadKey/x-keyboard) (MIT), which Ergo-L's site uses; no code was copied from
them. The test fixture `ergol.keylayout` is Ergo-L by Léo Cazenave (WTFPL v2, see `tests/common/unit/fixtures`).

## Licence

MIT, the repository's licence (`LICENSE` at the repository root).

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/codegen-competitors-readme.cjs`.

- **[KeyCastr](https://github.com/keycastr/keycastr)**, compared with KeyCastr v0.11.1 on 2026-12-21 (macOS; open-source, free).
- **[Keyviz](https://github.com/mulaRahul/keyviz)**, compared with Keyviz v2.1.2-beta on 2026-12-21 (Windows, macOS, Linux; open-source, free; paid Keyviz Pro tier (price not stated)).
- **[Carnac](https://github.com/Code52/carnac)**, compared with Carnac 2.3.13 on 2026-12-21 (Windows; open-source, free).
- **[keymap-drawer](https://github.com/caksoylar/keymap-drawer)**, compared with keymap-drawer v0.23.0 (git tag) on 2026-12-21 (web; open-source, free).

<!-- competitors:end -->
