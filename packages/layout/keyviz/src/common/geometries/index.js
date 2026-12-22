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

import { ABNT, ANSI, ANSI_LAPTOP, ISO, ISO_LAPTOP, JIS } from './staggered.js';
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

/**
 * A shipped geometry.
 * @param {string} id - A GEOMETRIES id.
 * @returns {object} The geometry.
 * @throws {Error} On an unknown id.
 */
export function getGeometry(id) {
	if (!Object.prototype.hasOwnProperty.call(GEOMETRIES, id))
		throw new Error(`keyviz: unknown geometry « ${id} »`);
	return GEOMETRIES[id];
}
