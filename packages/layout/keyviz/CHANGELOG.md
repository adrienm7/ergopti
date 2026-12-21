<!-- packages/layout/keyviz/CHANGELOG.md -->

# @ergopti/keyviz

## Unreleased

- Added page marks for the Lab's boards: `keys[id].style` (CSS custom properties, such as a heat colour),
  `keys[id].name` and `keys[id].description` (what the key means on the page), `keys[id].pressed` (a toggle key the
  page selects) and `keys[id].badge` (a short corner mark, such as an n-gram's order); an invalid one is refused.
- Added `onMove` and `focusKey` to `mountKeyviz`: a key dragged onto another asks the page to move (or, with Ctrl or
  Alt, copy) its outputs, with pointer events an SVG key receives; `focusKey` says where the board's tab stop is.
- Home and End move the board's focus to the first and the last key of its row (`rowEdge`), as in a grid.
- Added `keys[id].tooltip`, the text a pointer hovering the key shows (its button's SVG title), and `layerKeys: false`
  for a board whose page owns every key: activating a dead key or a modifier there calls `onKey` without entering it.
- Added `renderSvg(view, { keyRole: 'img' })` for a board that only shows (a heat map of what was typed): its keys
  are images a reader focuses to read, with no toggle; `button` stays the default.
- `update({onMove})` now turns dragging on or off: the board reads `onMove` at each render, not only when mounted.
- Created: reads a `.keylayout` and draws it on fifteen geometries as an accessible SVG and a table.
- Moved to `packages/layout/keyviz` with the universal module layout: the DOM-free code in `src/common/`, the
  browser board and exports in `src/web/`.
- Added the classic look (`look: 'classic'`, `LOOKS`, `CLASSIC_TYPE_SCALE`): Ergopti's first site drawing, its finger
  rainbow, key relief, light type, black function keys and Win / Option words, a different Shift output stacked over the base;
  function keys carry `keyviz-function`, and the SVG and PNG exports keep the classic shadows. Its keys are flat, with
  the first site's 0.064-key corners, line box, Backspace, AltGr and Option sizes and symbol weights; its lighter faces
  are darkened just enough to hold white type at 7:1, and every key's rim is a lighter tone of its face by one rule.
- Dead keys are hatched: a dead output hatches the part of the key its legend sits on (the upper half for Shift,
  the lower for the base, the whole face when both are dead or in a view of one layer), classed
  `keyviz-dead-hatched` and `keyviz-dead-whole|upper|lower`; the classic look keeps the live half in its face.
