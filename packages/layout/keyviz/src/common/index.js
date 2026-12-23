// packages/layout/keyviz/src/common/index.js

/**
 * What every platform of @ergopti/keyviz shares, with no DOM call: read a
 * .keylayout, pick a geometry, build a view model (the customization step)
 * and render it as SVG, as a table and as the legend and magnifier panels.
 * The package's public entry, src/web/index.js, re-exports all of it.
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
export { GEOMETRIES, getGeometry, hasFunctionRow, platformGeometry } from './geometries/index.js';
export { renderActionLegend } from './action_legend.js';
export { LEGENDS, LEGEND_IDS, LOOKS, checkLook, legend } from './legends.js';
export { deadKeyText, visibleText } from './text.js';
export { DEFAULT_LABELS, SLOTS, buildViewModel, format, mergeLabels } from './view_model.js';
export {
	CLASSIC_TYPE_SCALE,
	DRAWING,
	TYPE_SCALE,
	fitLegend,
	renderSvg,
	renderTable,
	textEms
} from './render.js';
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
export { nearestKey, rowEdge } from './navigation.js';
