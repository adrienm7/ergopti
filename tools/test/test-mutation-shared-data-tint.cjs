// tools/test/test-mutation-shared-data-tint.cjs

/**
 * ==============================================================================
 * MODULE: Tooltip Tint Behaviors
 * DESCRIPTION:
 * The background an accent color gives the tooltip: its hue only, at the
 * shared lightness and saturation, gray and unreadable accents on the plain
 * background, and the color formats the drivers exchange.
 *
 * FEATURES & RATIONALE:
 * 1. Expected colors are worked out from the CSS HSL definition and written by
 *    hand, never recomputed by the module under test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const { shared } = require('../lib/paths.cjs');
const { loadCjsModule } = require('../lib/host/load-cjs-module.cjs');

const tint = loadCjsModule(shared('core', 'ui', 'data', 'tooltip', 'tint.js'));
const { extractHue, hslToRgb, mixTint, parseHex, toHex, toHexNoHash, mixTintHex } = tint;

/** Channel-by-channel equality, within floating-point noise. */
function sameColor(actual, expected, message) {
	for (const [index, key] of ['r', 'g', 'b'].entries()) {
		assert.ok(
			Math.abs(actual[key] - expected[index]) < 1e-9,
			`${message}: ${key}=${actual[key]}, expected ${expected[index]}`
		);
	}
}

const PLAIN = '#242424';
const plainRgb = [36 / 255, 36 / 255, 36 / 255];

// ===============================
// ===== 1) Hue and HSL ==========
// ===============================

for (const [rgb, degrees] of [
	[[1, 0, 0], 0],
	[[1, 1, 0], 60],
	[[0, 1, 0], 120],
	[[0, 1, 1], 180],
	[[0, 0, 1], 240],
	[[1, 0, 1], 300],
	[[1, 0, 0.5], 330],
	[[0.75, 0.25, 0.25], 0],
	[[0.5, 1, 0.25], 100],
	[[0.25, 0.5, 1], 220]
]) {
	assert.ok(Math.abs(extractHue(...rgb) - degrees / 360) < 1e-9, `hue of ${rgb}`);
}
// A chroma under 0.05 is gray; 0.05 itself carries its hue.
assert.equal(extractHue(0, 0.049, 0), 0);
assert.ok(Math.abs(extractHue(0, 0.05, 0) - 1 / 3) < 1e-9);
assert.equal(extractHue(0.5, 0.5, 0.5), 0);

for (const [degrees, expected] of [
	[0, [1, 0, 0]],
	[30, [1, 0.5, 0]],
	[90, [0.5, 1, 0]],
	[150, [0, 1, 0.5]],
	[210, [0, 0.5, 1]],
	[270, [0.5, 0, 1]],
	[330, [1, 0, 0.5]]
]) {
	sameColor(hslToRgb(degrees / 360, 1, 0.5), expected, `${degrees} degrees`);
}
sameColor(hslToRgb(0, 0.5, 0.25), [0.375, 0.125, 0.125], 'dark');
sameColor(hslToRgb(0, 0.5, 0.75), [0.875, 0.625, 0.625], 'light');
sameColor(hslToRgb(0, 2, 0.5), [1, 0, 0], 'clamped');
sameColor(hslToRgb(1 / 3, 2, 0.5), [0, 1, 0], 'clamped green');
sameColor(hslToRgb(2 / 3, 2, 0.5), [0, 0, 1], 'clamped blue');

// ===============================
// ===== 2) Mixing ===============
// ===============================

// Lightness 0.13 and saturation 0.85 give a strong channel of 0.2405 and a
// weak one of 0.0195.
const strong = 0.2405;
const weak = 0.0195;
sameColor(mixTint({ r: 1, g: 0, b: 0 }), [strong, weak, weak], 'red');
sameColor(mixTint({ r: 1 }), [strong, weak, weak], 'missing green and blue are none');
sameColor(mixTint({ g: 1 }), [weak, strong, weak], 'missing red and blue are none');
sameColor(mixTint({ b: 1 }), [weak, weak, strong], 'missing red and green are none');
sameColor(mixTint({ r: 0, g: 0.4, b: 0 }), [weak, strong, weak], 'only the hue counts');
sameColor(mixTint({ r: 0, g: 1, b: 0 }, 0.5, 1), [0, 1, 0], 'overrides');
sameColor(mixTint({ r: 2, g: 1, b: 0 }, 0.5, 1), [1, 1, 0], 'components above 1');
sameColor(mixTint({ r: 0, g: 2, b: 1 }, 0.5, 1), [0, 1, 1], 'green above 1');
sameColor(mixTint({ r: 0, g: 1, b: 2 }, 0.5, 1), [0, 1, 1], 'blue above 1');
for (const below of [
	{ r: -1, g: 0.03, b: 0 },
	{ r: 0.03, g: -1, b: 0 },
	{ r: 0.03, g: 0, b: -1 }
]) {
	sameColor(mixTint(below), plainRgb, `negative channel of ${JSON.stringify(below)} is none`);
}
for (const none of [null, undefined, 7, Object.assign(() => {}, { r: 1 })]) {
	sameColor(mixTint(none), plainRgb, `no accent: ${String(none)}`);
}
sameColor(mixTint({ r: 0.5, g: 0.5, b: 0.5 }), plainRgb, 'gray');
sameColor(mixTint({ r: 0, g: 0.05, b: 0 }), [weak, strong, weak], 'faintest hue');
const copy = mixTint(null);
copy.r = 1;
sameColor(tint.DEFAULT_BG, plainRgb, 'a caller cannot change the shared default');

// ===============================
// ===== 3) Formats ==============
// ===============================

sameColor(parseHex('#FF8000'), [1, 128 / 255, 0], 'with a hash');
sameColor(parseHex('0a141e'), [10 / 255, 20 / 255, 30 / 255], 'without, lower case');
for (const bad of [null, 7, '', '#', '#FFF', 'FFFFF', 'FFFFFFF', '##FFFFF']) {
	assert.equal(parseHex(bad), null, String(bad));
}
// Six characters that are not six hexadecimal digits, as the Windows driver.
for (const bad of [
	'zz0000',
	'00zz00',
	'0000zz',
	'1z0000',
	'001z00',
	'00001z',
	'-10000',
	' 10000'
]) {
	assert.equal(parseHex(bad), null, bad);
}

assert.equal(toHexNoHash({ r: 10 / 255, g: 0, b: 1 }), '0A00FF');
assert.equal(toHexNoHash({ r: 0, g: 11 / 255, b: 12 / 255 }), '000B0C');
assert.equal(toHexNoHash({ r: 2, g: 3, b: 4 }), 'FFFFFF');
assert.equal(toHexNoHash({ r: -2, g: -3, b: -4 }), '000000');
assert.equal(toHex({ r: 0.5, g: 0.2, b: 0.1 }), '#80331A', 'rounded to the nearest step');

assert.deepEqual(tint.toHsColor({ r: 0.1, g: 0.2, b: 0.3 }), {
	red: 0.1,
	green: 0.2,
	blue: 0.3,
	alpha: 1
});
assert.deepEqual(tint.toHsColor({ r: 2, g: 3, b: 4 }, 2), {
	red: 1,
	green: 1,
	blue: 1,
	alpha: 1
});
assert.deepEqual(tint.toHsColor({ r: -1, g: -1, b: -1 }, -1), {
	red: 0,
	green: 0,
	blue: 0,
	alpha: 0
});
assert.equal(tint.toHsColor({ r: 0, g: 0, b: 0 }, 0.25).alpha, 0.25);

assert.equal(mixTintHex('#FF0000'), '#3D0505');
assert.equal(mixTintHex('nonsense'), PLAIN);

// ===============================
// ===== 4) Driver vectors =======
// ===============================

const vectors = tint.tintTestVectors();
assert.equal(new Set(vectors.map((vector) => vector.id)).size, vectors.length);
for (const vector of vectors) {
	assert.ok(vector.id && vector.description, `${vector.id}: named and described`);
	// Each expectation is what its own accent gives, within one step a channel.
	const given = parseHex(mixTintHex(vector.accent_hex));
	const expected = parseHex(vector.expected_hex);
	for (const key of ['r', 'g', 'b']) {
		assert.ok(Math.abs(given[key] - expected[key]) * 255 <= 1.001, `${vector.id} ${key}`);
	}
}
// The kinds of accent a driver is checked against.
const byId = Object.fromEntries(vectors.map((vector) => [vector.id, vector]));
for (const [id, expected] of [
	['red_accent', '#3D0505'],
	['green_accent', '#053D05'],
	['achromatic', PLAIN],
	['near_gray', PLAIN],
	['no_accent', PLAIN]
]) {
	assert.equal(byId[id].expected_hex, expected, id);
}
const gray = parseHex(byId.achromatic.accent_hex);
assert.ok(gray && gray.r === gray.g && gray.g === gray.b && gray.r > 0, 'a real gray accent');
assert.equal(byId.near_gray.accent_hex, '#6E6E73', "the palette's gray");
for (const [id, degrees] of [
	['blue_accent', 215],
	['purple_accent', 269],
	['yellow_accent', 48]
]) {
	const color = parseHex(byId[id].expected_hex);
	assert.ok(Math.abs(extractHue(color.r, color.g, color.b) * 360 - degrees) < 6, id);
}

console.log('PASS tooltip tint behaviors');
