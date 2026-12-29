<!-- packages/layout/keyviz/README.md -->

# @ergopti/keyviz

Draw any macOS .keylayout keyboard layout on any common keyboard (ISO, ANSI, ErgoDox, Corne…), as an accessible, interactive SVG. No dependency.

![The Ergopti layout drawn on an ISO keyboard: each key shows its characters alone, with Shift, with AltGr and with both.](https://raw.githubusercontent.com/adrienm7/ergopti/main/packages/layout/keyviz/docs/ergopti-on-iso.png)

Give it the `.keylayout` file of any layout (macOS uses them, and Ukelele and
[Kalamine](https://github.com/OneDeadKey/kalamine) write them). It draws each character where it is typed,
dead keys included, and the reader can press Shift, open a dead key or change the keyboard. Every key can be
reached from a keyboard and read by a screen reader. It is not the desktop app also named Keyviz, which shows
the keys you press.

```sh
npm install @ergopti/keyviz
```

Without a page, in Node or on a server:

<!-- example -->

```js
import { buildViewModel, getGeometry, parseKeylayout, renderSvg } from '@ergopti/keyviz';

// A tiny layout of two keys; read a real .keylayout file the same way.
const model = parseKeylayout(
	`<?xml version="1.1" encoding="UTF-8"?>
<keyboard group="126" id="-5" name="Tiny" maxout="1">
	<layouts><layout first="0" last="207" mapSet="set" modifiers="mods" /></layouts>
	<modifierMap id="mods" defaultIndex="0">
		<keyMapSelect mapIndex="0"><modifier keys="" /></keyMapSelect>
		<keyMapSelect mapIndex="1"><modifier keys="anyShift" /></keyMapSelect>
	</modifierMap>
	<keyMapSet id="set">
		<keyMap index="0"><key code="0" output="a" /><key code="1" output="s" /></keyMap>
		<keyMap index="1"><key code="0" output="A" /><key code="1" output="S" /></keyMap>
	</keyMapSet>
</keyboard>`,
	{ convention: 'ansi' }
);
for (const [code, layers] of Object.entries(model.keys))
	console.log(`${code}: ${layers.base?.text}, with Shift ${layers.shift?.text}`);

// Any board of the package: iso, ansi, ergodox, moonlander, planck…
const board = renderSvg(buildViewModel(model, getGeometry('ergodox'), { deadKey: null }));
console.log(board.startsWith('<svg') ? 'The board is drawn.' : 'No drawing.');
```

It prints:

```text
KeyA: a, with Shift A
KeyS: s, with Shift S
The board is drawn.
```

In a page, `mountKeyviz` gives the interactive board of the picture ([Public API](#public-api)). An SVG takes
its colors from the stylesheet, `@ergopti/keyviz/keyviz.css`.

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The options of
`options.keys` are the newest part and will still grow. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), whose site draws all its keyboards with it: try one in the
[playground](https://ergopti.fr/playground).

## Purpose

The keyboard display the site, the Lab and the app WebViews share: its only layout input is a `.keylayout`, and
it imports nothing of the repository. It leaves reading and writing Ergopti's own source format to the layout
modules, and the Unicode character names to the page that mounts it.

- **Input: a `.keylayout`.** Every character comes from the file. That covers each modifier layer its
  modifierMap defines (base, Shift, Option/AltGr, Caps Lock…) and every dead key with all its outputs, even one
  reached from another dead key.
- **Geometries as data:** ISO, ANSI, ABNT, JIS, ISO and ANSI laptops, and 75 % boards. Apple's are the compact
  Magic Keyboard, which a MacBook shares, and the one with keypad. The others are ErgoDox, Moonlander, TypeMatrix
  2030, Planck (4×12), Preonic (5×12), Corne (3×6+3) and Lily58/Sofle (4×6+5). The row-staggered ones and the ErgoDox follow a
  published layout their tests pin; `getGeometry(id, { functionRow: true })` adds the Esc and F row. Kinesis Advantage and the « ergo »
  board of Ergo-L are there too. A geometry holds positions, sizes, shapes (the ISO Enter L), rotations, codes,
  hands and fingers; never a character.
- **A customization step** between the layout and the drawing. Show some layers or one, or what a dead key
  gives. Move a key's outputs to another position. Give keys functional legends or tap-hold pairs. Overlay
  another layer's labels (a navigation layer).
- **Accessible output:** every key is a button with a name that says each of its characters and layers. The
  board is one tab stop, and the arrow keys move inside it. Enter or a click on a dead key shows its outputs. On
  a modifier (Shift, AltGr, Caps Lock, Ctrl, a layer key) it latches it, combinations included (Shift + AltGr).
  Escape goes back. Light and dark themes hold 7:1 contrast, keys are at least 44 CSS pixels wide, and a table
  shows the same data.
- **Two looks** (`LOOKS`). The default, `contrast`, holds every legend at 7:1 on light or dark keys. The other,
  `classic`, draws keys as Ergopti's first site did: translucent finger hues along a rainbow, a saturated edge
  under each key and light white type. The key's first layer is centered at 0.4 of a key, with a different Shift
  output stacked over it. Function keys are black, and Win and Option are spelled out. Its white type reads at
  7:1 too. The faces of the lighter hues (cyan, olive, green, the default teal) are darkened as little as
  reaches it. They keep their hue and their edges.
- **Readable keys:** each layer's character keeps one place on every key. Base is bottom left, Shift top left,
  AltGr bottom right and Shift + AltGr top right. Two layers typing the same character show it once. Empty keys
  are outlined. Dead keys carry wide soft stripes where their dead output sits, in their own color a little
  darker. Rotated keys keep upright legends. Every legend takes a size from one type scale in key units, shrunk
  until it fits. A legend under the board explains the places and the colors.
- **Magnifier:** hovering or focusing a key shows it large, each character with its layer, its code point and
  its Unicode name. The names come from a `characterName` function the page gives: the package carries no
  character table.
- **Optional tools:** a layer selector, a geometry selector and SVG and PNG downloads of the board as drawn.

## Public API

The public entry is `src/web/index.js`, imported as `@ergopti/keyviz`; the stylesheet is
`@ergopti/keyviz/keyviz.css`. Nothing else of the package may be imported from outside it. The entry re-exports
everything of `src/common/index.js`, the DOM-free part: reading, geometries, view model, SVG and table
rendering, the legend and magnifier panels. It adds the browser board (`mountKeyviz`, `nearestKey`, `rowEdge`)
and its exports (`boardSvgText`, `boardPngBlob`, `fileStem`).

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

The layer a board shows is a small state, `{layer, deadKey}`. The `layer` is `all` (every slot), `base`, a
modifier combination (`shift`, `option`, `shift_option`, `caps`, `command`…) or `layer` (an overlay). The
`deadKey` is an open dead key. A page with its own controls owns the state. It passes `layerState` and
`onLayerState`, and redraws the board when the board asks for another state. The board and the controls then
always agree.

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

A page marks keys of its own through `options.keys`, by key id. The key `classes` adds classes, and `style`
holds CSS custom properties, such as a heat color its stylesheet reads. The texts `name` and `description` say
to assistive technology what the key means on that page. A `pressed` state makes the key a toggle button. A
`badge` puts up to three characters in its corner; they are hidden from assistive technology, so the page says
them in words. An `action` says what a key runs, such as
`{ sign: '⇧⤒', words: 'Sel. start', name: 'Select to the start', corner: 'q' }`. It draws the sign over the words,
and the character the key usually types in its corner. The words wrap at a readable size and are never squeezed; a
soft hyphen says where one breaks. The text `held` adds a filled band with what the key does while held.
A `tooltip` is what a hovering pointer shows; a key drawn as a figure has none. An editor passes `onMove({from, to, copy})` to let
the reader drag a key onto another. Its `focusKey` says which key holds the board's tab stop. Setting
`layerKeys: false` makes every key the page's to choose, dead keys and modifiers included. Without `onKey` or
`onMove`, such a board explains the one layer of its `layerState`: it keeps that layer, and none of its keys is a
button to a screen reader:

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

A page that shows a board of its own and mounts nothing imports `@ergopti/keyviz/drawing`. It holds the view model,
the renderers and the moves between keys. It leaves out the shipped geometries, the `.keylayout` reader, the
interactive board and the legend of a key that runs an `action`. It weighs about a third, and draws the same.

The mounted board draws those legends itself. A page that renders strings passes the legend:
`renderSvg(view, { actionLegend: renderActionLegend })`.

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

The model (`parseKeylayout`) maps W3C `KeyboardEvent.code` positions to the cell each layer types. A cell is
`{kind: 'text', text}`, `{kind: 'control', text}` or `{kind: 'dead', state, terminator}`. The map
`deadKeys[state].keys` gives the same cells after that dead key. The function `readKeylayout` returns the lower-level
canonical form (schema 1) shared with Ergopti's other readers.

The page styles the board through the custom properties of `keyviz.css` (`--keyviz-key-bg`, `--keyviz-text`,
`--keyviz-dead`…). Set `data-theme="dark"` or `"light"` on the root or an ancestor, and `data-colors="fingers"`
to color keys by finger. The classic look reads its own properties. The set `--keyviz-classic-hue`,
`-saturation`, `-lightness` and `-opacity` color the edge and border. The pair `-face-saturation` and
`-face-lightness` color the face under the type. A page tints a key by setting its hue and face, as the site
does for its frequency heat map.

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
`tests/common/unit/fixtures/`; `tests/web/unit/` tests the browser board's DOM-free rules. Both run under Node
on every platform, with no browser. Three gates sit outside the package. The first,
`tools/test/test-keyviz-boundary.cjs`, holds its import boundary. The second,
`tools/test/test-keyviz-keylayout-parity.cjs`, checks it reads the shipped layouts as the web composer does. The
third, `tools/test/test-keyboards-use-keyviz.cjs`, checks that every keyboard Ergopti displays is drawn by
keyviz.

## How to add…

- How to add a geometry: write it with the builders of `build.js`, in `src/common/geometries/staggered.js`
  (row-staggered boards), `apple.js` or `ergonomic.js` (split and ortholinear boards). Add it to
  `GEOMETRIES` in `src/common/geometries/index.js`. The test `tests/common/unit/geometry.test.js` checks its
  schema. A row-staggered board also needs its widths, from a source you name, in
  `tests/common/unit/reference_widths.js`: never write a width from memory.
- How to add a functional legend (a key's symbol and name): add it to `LEGENDS` in `src/common/legends.js`.
- How to change a color or a size of the board: change the custom properties of `src/web/keyviz.css`. The
  classic look's type sizes are `CLASSIC_TYPE_SCALE` in `src/common/render.js`. Its colors are the
  `data-look='classic'` rules of `src/web/keyviz.css` (pinned by `tests/web/unit/classic_style.test.js`).

## Credits

The geometries are written from the boards' public dimensions. Two ideas follow Fabien Cazenave's
[Kalamine](https://github.com/OneDeadKey/kalamine) and [x-keyboard](https://github.com/OneDeadKey/x-keyboard)
(MIT), which Ergo-L's site uses: a layout drawn on interchangeable geometries, and the slot placement of the
four levels. No code was copied from them. The test fixture `ergol.keylayout` is Ergo-L by Léo Cazenave (WTFPL
v2, see `tests/common/unit/fixtures`).

## License

MIT, the repository's license (`LICENSE` at the repository root).

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[KeyCastr](https://github.com/keycastr/keycastr)**, compared with KeyCastr v0.11.1 on 2026-12-21 (macOS; open-source, free).
- **[Keyviz](https://github.com/mulaRahul/keyviz)**, compared with Keyviz v2.1.2-beta on 2026-12-21 (Windows, macOS, Linux; open-source, free; paid Keyviz Pro tier (price not stated)).
- **[Carnac](https://github.com/Code52/carnac)**, compared with Carnac 2.3.13 on 2026-12-21 (Windows; open-source, free).
- **[keymap-drawer](https://github.com/caksoylar/keymap-drawer)**, compared with keymap-drawer v0.23.0 (git tag) on 2026-12-21 (web; open-source, free).

<!-- competitors:end -->
