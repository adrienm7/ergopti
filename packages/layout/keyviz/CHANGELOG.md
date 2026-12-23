<!-- packages/layout/keyviz/CHANGELOG.md -->

# @ergopti/keyviz

## Unreleased

- Added `keys[id].figure`, for a key too small to aim at that does nothing on the page: it is an image, not a
  control, and the arrows pass it by. `mountKeyviz` draws the half-height arrows of an Apple board this way unless
  the page listens to its keys.
- `keys[id].tap` and `keys[id].hold` also take a list of legends, for a chord such as Command and Shift held
  together. Its symbols are drawn side by side, and the key latches no layer.
- Added page marks for the Lab's boards. The mark `keys[id].style` holds CSS custom properties, such as a heat
  colour. The texts `keys[id].name` and `keys[id].description` say what the key means on the page. The state
  `keys[id].pressed` is a toggle key the page selects. The text `keys[id].badge` is a short corner mark, such as
  an n-gram's order. An invalid mark is refused.
- Added `onMove` and `focusKey` to `mountKeyviz`. A key dragged onto another asks the page to move its outputs,
  or to copy them with Ctrl or Alt, with pointer events an SVG key receives. The option `focusKey` says where
  the board's tab stop is.
- Home and End move the board's focus to the first and the last key of its row (`rowEdge`), as in a grid.
- Added `keys[id].tooltip`, the text a pointer hovering the key shows (its button's SVG title). Added
  `layerKeys: false` for a board whose page owns every key: activating a dead key or a modifier there calls
  `onKey` without entering it.
- Added `renderSvg(view, { keyRole: 'img' })` for a board that only shows, such as a heat map of what was typed.
  Its keys are images a reader focuses to read, with no toggle; `button` stays the default.
- `update({onMove})` now turns dragging on or off: the board reads `onMove` at each render, not only when mounted.
- Created: reads a `.keylayout` and draws it on fifteen geometries as an accessible SVG and a table.
- Moved to `packages/layout/keyviz` with the universal module layout: the DOM-free code in `src/common/`, the
  browser board and exports in `src/web/`.
- Added the classic look (`look: 'classic'`, `LOOKS`, `CLASSIC_TYPE_SCALE`), Ergopti's first site drawing. It
  has the finger rainbow, key relief, light type, black function keys and the Win and Option words. A different
  Shift output is stacked over the base. Function keys carry `keyviz-function`, and the SVG and PNG exports keep
  the classic shadows. Its keys are flat, with the first site's 0.064-key corners, line box, symbol weights and
  Backspace, AltGr and Option sizes. Its lighter faces are darkened just enough to hold white type at 7:1. Every
  key's rim is a lighter tone of its face, by one rule.
- Dead keys are hatched: a dead output hatches the part of the key its legend sits on. That is the upper half
  for Shift and the lower one for the base. It is the whole face when both are dead, or in a view of one layer.
  The classes are `keyviz-dead-hatched` and `keyviz-dead-whole|upper|lower`. The classic look keeps the live
  half in its face.
- The caption of an open dead key shows under the board. Above it, it pushed the board down: the pointer was then
  on another key, whose magnifier covered the dead key to close.
- Fixed the magnifier covering its key, which then could not be clicked: it is measured at its full width, and
  placed again when the characters' names arrive.
