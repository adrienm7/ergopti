// packages/layout/keyviz/src/web/index.js

/**
 * The public entry of @ergopti/keyviz: everything of src/common/ (read a
 * .keylayout, pick a geometry, build a view model and render it as SVG and as
 * a table), plus what needs a browser: mount an interactive keyboard and
 * export the board as drawn. The stylesheet is its own entry:
 * `@ergopti/keyviz/keyviz.css`.
 */

export * from '../common/index.js';
export { boardPngBlob, boardSvgText, fileStem } from './exporter.js';
export { mountKeyviz, nearestKey, rowEdge } from './mount.js';
