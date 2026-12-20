<!-- packages/layout/keyviz/CHANGELOG.md -->

# @ergopti/keyviz

## Unreleased

- Created: reads a `.keylayout` and draws it on fifteen geometries as an accessible SVG and a table.
- Moved to `packages/layout/keyviz` with the universal module layout: the DOM-free code in `src/common/`, the
  browser board and exports in `src/web/`.
- Added the classic look (`look: 'classic'`, `LOOKS`, `CLASSIC_TYPE_SCALE`): Ergopti's first site drawing, its finger
  rainbow, key relief, light type, black function keys and Win / Option words, a different Shift output stacked over the base;
  function keys carry `keyviz-function`, and the SVG and PNG exports keep the classic shadows. Its keys are flat, with
  the first site's 0.064-key corners, line box, Backspace, AltGr and Option sizes and symbol weights; its lighter faces
  are darkened just enough to hold white type at 7:1, and every key's rim is a lighter tone of its face by one rule.
- Added `deadMark` (`DEAD_MARKS`): a dead key marked by its corner, a banner with the words « dead key », or a dashed
  inner rim with the words in its tooltip; and, to choose one, a gallery of twelve more (`engraved`, `glow`, `split`,
  `lower`, `dotted`, `dogear`, `double`, `hatched`, `dots`, `chevron`, `frosted`, `pulse`), the SVG carrying
  `keyviz-mark-<mark>`.
