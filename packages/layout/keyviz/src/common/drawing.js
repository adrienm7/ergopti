// packages/layout/keyviz/src/common/drawing.js

/**
 * The drawing alone, for a page that shows a board of its own and mounts
 * nothing: build the view of a model on a geometry given as data, render it,
 * and move inside it. It holds no shipped geometry, no .keylayout reader, no
 * interactive board and no legend for a key that runs an action, so it weighs
 * about a third of the whole package. The entry `@ergopti/keyviz` exports the
 * same functions, and draws the same.
 */

export { FUNCTION_CODES, geometryBounds, validateGeometry } from './geometry.js';
export { LAYOUT_CODES } from './keycodes.js';
export { DEFAULT_LABELS, buildViewModel } from './view_model.js';
export { renderSvg, renderTable } from './render.js';
export { nearestKey, rowEdge } from './navigation.js';
