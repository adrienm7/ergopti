// tools/lib/colors/colour-vision.cjs

/**
 * ==============================================================================
 * MODULE: Colour Vision Distance
 * DESCRIPTION:
 * Measures how far apart two colours stay for a reader with typical vision and
 * for each of the three dichromacies, so a generator can refuse two neighbours
 * that only some readers tell apart.
 *
 * FEATURES & RATIONALE:
 * 1. Machado, Oliveira and Fernandes (2009), full severity, on linear sRGB.
 * 2. The distance is the euclidean one of OKLab, times 100: 8 is a difference a
 *    glance sees between two filled areas side by side.
 * ==============================================================================
 */

'use strict';

const { channels } = require('./oklch.cjs');

const SIMULATIONS = {
	typical: null,
	protan: [
		[0.152286, 1.052583, -0.204868],
		[0.114503, 0.786281, 0.099216],
		[-0.003882, -0.048116, 1.051998]
	],
	deutan: [
		[0.367322, 0.860646, -0.227968],
		[0.280085, 0.672501, 0.047413],
		[-0.01182, 0.04294, 0.968881]
	],
	tritan: [
		[1.255528, -0.076749, -0.178779],
		[-0.078411, 0.930809, 0.147602],
		[0.004733, 0.691367, 0.3039]
	]
};

/** Linear sRGB of a #rrggbb colour. */
function linear(hex) {
	return channels(hex).map((channel) => {
		const c = channel / 255;
		return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
	});
}

/** OKLab of a linear sRGB colour. */
function oklab([r, g, b]) {
	const root = (value) => Math.cbrt(Math.max(0, value));
	const l = root(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
	const m = root(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
	const s = root(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
	return [
		0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
		1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
		0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s
	];
}

/**
 * The smallest distance between two colours over every kind of vision.
 * @param {string} a A #rrggbb colour.
 * @param {string} b Another one.
 * @returns {{vision: string, distance: number}}
 */
function smallestDistance(a, b) {
	const seen = (hex, matrix) => {
		const rgb = linear(hex);
		return oklab(
			matrix ? matrix.map((row) => row.reduce((sum, k, i) => sum + k * rgb[i], 0)) : rgb
		);
	};
	return Object.entries(SIMULATIONS)
		.map(([vision, matrix]) => {
			const [p, q] = [seen(a, matrix), seen(b, matrix)];
			return { vision, distance: 100 * Math.hypot(...p.map((value, i) => value - q[i])) };
		})
		.reduce((least, each) => (each.distance < least.distance ? each : least));
}

module.exports = { smallestDistance };
