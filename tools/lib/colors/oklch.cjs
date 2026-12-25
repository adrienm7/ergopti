// tools/lib/colors/oklch.cjs

/**
 * ==============================================================================
 * MODULE: OKLCH Colour Math
 * DESCRIPTION:
 * Converts OKLCH colours to sRGB hex and measures WCAG contrast, so the theme
 * generators can derive every shade from one or two base hues at build time:
 * the oldest WebViews the app supports (WebView2 87, macOS 11, WebKitGTK
 * 2.32) know neither oklch() nor color-mix(), so the shipped CSS holds the
 * computed hex values, never values typed by hand.
 *
 * FEATURES & RATIONALE:
 * 1. Björn Ottosson's OKLab matrices, the ones CSS Color 4 specifies.
 * 2. Gamut mapping by chroma reduction: a colour outside sRGB keeps its
 *    lightness and hue and loses chroma until it fits (bisection), the
 *    CSS Color 4 approach minus its ΔE shortcut. Lightness is what sets
 *    contrast, so it is never traded away.
 * 3. Contrast is WCAG 2's relative-luminance ratio of the 8-bit colour that
 *    ships, so a check measures exactly what the reader sees.
 * ==============================================================================
 */

'use strict';

/** Bisection steps of the gamut mapping: chroma within 2^-24 of the boundary. */
const GAMUT_STEPS = 24;

/** Linear sRGB of an OKLab colour. */
function oklabToLinear(L, a, b) {
	const l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3;
	const m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3;
	const s = (L - 0.0894841775 * a - 1.291485548 * b) ** 3;
	return [
		4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
		-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
		-0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s
	];
}

/** Linear sRGB of an OKLCH colour (hue in degrees). */
function oklchToLinear(L, C, h) {
	const rad = (h * Math.PI) / 180;
	return oklabToLinear(L, C * Math.cos(rad), C * Math.sin(rad));
}

const inGamut = (rgb) => rgb.every((v) => v >= -1e-6 && v <= 1 + 1e-6);

/** sRGB transfer function of one linear channel, as an 8-bit value. */
function encode(v) {
	const c = Math.min(1, Math.max(0, v));
	const e = c <= 0.0031308 ? 12.92 * c : 1.055 * c ** (1 / 2.4) - 0.055;
	return Math.round(e * 255);
}

/**
 * The sRGB hex of an OKLCH colour, its chroma reduced into the gamut.
 * @param {number} L Lightness, 0..1.
 * @param {number} C Chroma, 0 or more.
 * @param {number} h Hue in degrees.
 * @returns {string} Lower-case #rrggbb.
 */
function oklchToHex(L, C, h) {
	if (!(L >= 0 && L <= 1) || !(C >= 0) || !Number.isFinite(h))
		throw new Error(`oklch(${L} ${C} ${h}) is not a colour`);
	let rgb = oklchToLinear(L, C, h);
	if (!inGamut(rgb)) {
		let low = 0;
		let high = C;
		for (let k = 0; k < GAMUT_STEPS; k++) {
			const mid = (low + high) / 2;
			if (inGamut(oklchToLinear(L, mid, h))) low = mid;
			else high = mid;
		}
		rgb = oklchToLinear(L, low, h);
	}
	return `#${rgb.map((v) => encode(v).toString(16).padStart(2, '0')).join('')}`;
}

/**
 * The three 8-bit channels of a #rrggbb colour.
 * @param {string} hex
 * @returns {number[]}
 */
function channels(hex) {
	return [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16));
}

/**
 * The colour seen where a translucent colour covers an opaque one.
 * @param {string} over The #rrggbb on top.
 * @param {string} under The opaque #rrggbb below.
 * @param {number} alpha The top colour's opacity, 0..1.
 * @returns {string} Lower-case #rrggbb.
 */
function veiled(over, under, alpha) {
	const below = channels(under);
	const seen = channels(over).map((c, i) => Math.round(c * alpha + below[i] * (1 - alpha)));
	return `#${seen.map((c) => c.toString(16).padStart(2, '0')).join('')}`;
}

/** WCAG 2 relative luminance of a #rrggbb colour. */
function luminance(hex) {
	const linear = (c) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
	const [r, g, b] = channels(hex).map((c) => linear(c / 255));
	return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/** WCAG 2 contrast ratio of two #rrggbb colours. */
function contrast(a, b) {
	const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
	return (hi + 0.05) / (lo + 0.05);
}

module.exports = { oklchToHex, contrast, channels, veiled };
