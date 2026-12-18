// packages/keyviz/src/index.js

/**
 * The public entry of @ergopti/keyviz: read a .keylayout, pick a geometry,
 * build a view model (the customization step) and render it as SVG and as a
 * table, or mount an interactive keyboard. The stylesheet is its own entry:
 * `@ergopti/keyviz/keyviz.css`.
 */

export {
	CANONICAL_SCHEMA,
	KeylayoutError,
	MODIFIER_COMBINATIONS,
	buildLayoutModel,
	parseKeylayout,
	readKeylayout,
	selectIndex
} from './keylayout.js';
export { CONVENTIONS, LAYOUT_CODES } from './keycodes.js';
export {
	FINGERS,
	FUNCTION_CODES,
	HANDS,
	geometryBounds,
	geometryProblems,
	lPath,
	validateGeometry
} from './geometry.js';
export { GEOMETRIES, getGeometry } from './geometries/index.js';
export { LEGENDS, LEGEND_IDS, legend } from './legends.js';
export { deadKeyText, visibleText } from './text.js';
export { DEFAULT_LABELS, SLOTS, buildViewModel, format, mergeLabels } from './view_model.js';
export { DRAWING, TYPE_SCALE, fitLegend, renderSvg, renderTable, textEms } from './render.js';
export {
	INITIAL_LAYER_STATE,
	MODIFIERS,
	MODIFIER_LEGENDS,
	layerModifiers,
	layerStateAvailable,
	layerStateChoices,
	layerStateId,
	layerStateOptions,
	nextLayerState,
	parseLayerStateId
} from './layers.js';
export { codePoints, deadPanelText, renderKeyLegend, renderMagnifier } from './panels.js';
export { boardPngBlob, boardSvgText, fileStem } from './exporter.js';
export { mountKeyviz, nearestKey } from './mount.js';
