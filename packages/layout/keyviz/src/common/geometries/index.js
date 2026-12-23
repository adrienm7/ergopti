// packages/layout/keyviz/src/common/geometries/index.js

/**
 * ==============================================================================
 * MODULE: Geometry Catalogue
 * DESCRIPTION:
 * Every geometry the package ships, by id, in the order a picker lists them.
 *
 * FEATURES & RATIONALE:
 * 1. One catalogue: a page picks a geometry by id and never imports a
 *    geometry file, so a new geometry needs only a line here.
 * ==============================================================================
 */

import {
	ABNT,
	ANSI,
	ANSI_75,
	ANSI_LAPTOP,
	COMPACT_FUNCTION_ROW,
	DESKTOP_FUNCTION_ROW,
	ISO,
	ISO_75,
	ISO_LAPTOP,
	JIS,
	LAPTOP_FUNCTION_ROW
} from './staggered.js';
import {
	APPLE_FUNCTION_ROW,
	APPLE_ANSI,
	APPLE_ANSI_KEYPAD,
	APPLE_ISO,
	APPLE_ISO_KEYPAD
} from './apple.js';
import {
	CORNE,
	ERGO,
	ERGODOX,
	KINESIS_ADVANTAGE,
	LILY58,
	MOONLANDER,
	PLANCK,
	PREONIC,
	TYPEMATRIX_2030
} from './ergonomic.js';

/** Every shipped geometry, by id. */
export const GEOMETRIES = Object.freeze(
	Object.fromEntries(
		[
			ISO,
			ANSI,
			ABNT,
			JIS,
			ISO_LAPTOP,
			ANSI_LAPTOP,
			ISO_75,
			ANSI_75,
			APPLE_ISO,
			APPLE_ANSI,
			APPLE_ISO_KEYPAD,
			APPLE_ANSI_KEYPAD,
			ERGODOX,
			MOONLANDER,
			TYPEMATRIX_2030,
			PLANCK,
			PREONIC,
			CORNE,
			LILY58,
			KINESIS_ADVANTAGE,
			ERGO
		].map((geometry) => [geometry.id, geometry])
	)
);

/** The Esc and F row of the geometries that have one, by geometry id. */
const FUNCTION_ROWS = Object.freeze({
	iso: DESKTOP_FUNCTION_ROW,
	ansi: DESKTOP_FUNCTION_ROW,
	abnt: DESKTOP_FUNCTION_ROW,
	jis: DESKTOP_FUNCTION_ROW,
	iso_laptop: LAPTOP_FUNCTION_ROW,
	ansi_laptop: LAPTOP_FUNCTION_ROW,
	iso_75: COMPACT_FUNCTION_ROW,
	ansi_75: COMPACT_FUNCTION_ROW,
	apple_iso: APPLE_FUNCTION_ROW,
	apple_ansi: APPLE_FUNCTION_ROW,
	apple_iso_keypad: APPLE_FUNCTION_ROW,
	apple_ansi_keypad: APPLE_FUNCTION_ROW
});

/**
 * A shipped geometry.
 * @param {string} id - A GEOMETRIES id.
 * @param {{functionRow?: boolean}} [options] - functionRow: with its Esc and F row
 *   above the number row.
 * @returns {object} The geometry.
 * @throws {Error} On an unknown id, or a function row this board has none of.
 */
export function getGeometry(id, { functionRow = false } = {}) {
	if (!Object.prototype.hasOwnProperty.call(GEOMETRIES, id))
		throw new Error(`keyviz: unknown geometry « ${id} »`);
	const geometry = GEOMETRIES[id];
	if (!functionRow) return geometry;
	if (!Object.prototype.hasOwnProperty.call(FUNCTION_ROWS, id))
		throw new Error(`keyviz: the geometry ${id} has no function row`);
	return Object.freeze({
		...geometry,
		keys: Object.freeze([...FUNCTION_ROWS[id], ...geometry.keys])
	});
}
