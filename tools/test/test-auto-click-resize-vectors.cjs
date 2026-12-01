// tools/test/test-auto-click-resize-vectors.cjs

/**
 * ==============================================================================
 * MODULE: Auto-Click Rational Resize Vectors
 * DESCRIPTION:
 * The anti-sleep auto-clicker matches a library button at the scales of
 * _shared/shortcuts/data/auto_click_defaults.json. Besides the powers of two (a
 * pixel copy doubles, a 2x2 box average halves) it tries 1.25 and 1.5, for a
 * button captured at 125 % or 150 % display scaling. This gate replays the
 * `resize_vectors` of _shared/tests/corpus/keep_awake/auto_click_match_vectors.json
 * through the reference arithmetic below, the one every driver must reproduce
 * (Windows AutoHotkey and C# here, Lua and Swift on macOS and Linux), and
 * pins the Windows sources to it.
 *
 * THE RULE (one for every supported factor p/q):
 * - The output is floor(width * p / q) by floor(height * p / q).
 * - Output pixel (x, y) is the rounded mean of the q x q cells (x*q + i, y*q + j)
 *   of the source enlarged p times by pixel copy, i.e. of the source pixels
 *   floor((x*q + i) / p) and floor((y*q + j) / p): the integer sum, plus
 *   floor(q*q / 2), divided by q*q with a floor. Integers only, so every driver
 *   gets the same bytes. q = 1 is the pixel copy (2 gives the doubling), p = 1
 *   the box average (1/2 gives the halving, rounded as it is).
 * - Supported: the powers of two, 1.25 = 5/4 and 1.5 = 3/2; any other factor is
 *   refused (the drivers keep their refusal of 3, 0.3 and so on).
 *
 * FEATURES & RATIONALE:
 * 1. The reference reproduces halve and double bit for bit, so the powers of
 *    two keep the bytes the three existing suites already pin.
 * 2. The Windows sources are checked for the same table of fractions; a driver
 *    that rounds, crops or ranks another way fails its own suite on the vectors.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..', '..');
const SP = path.join(ROOT, 'static', 'ergopti_plus');
const CORPUS = path.join(SP, '_shared/tests/corpus/keep_awake/auto_click_match_vectors.json');

// Factor -> [p, q] of the fractional scales; the powers of two are p/1 and 1/q.
const FRACTIONAL = new Map([
	[1.25, [5, 4]],
	[1.5, [3, 2]]
]);

/**
 * Resizes a grayscale image by a supported factor.
 * @param {{width: number, height: number, pixels: number[]}} image Source.
 * @param {number} factor A power of two, 1.25 or 1.5.
 * @returns {{width: number, height: number, pixels: number[]}} The result.
 */
function resize(image, factor) {
	let p;
	let q;
	if (FRACTIONAL.has(factor)) {
		[p, q] = FRACTIONAL.get(factor);
	} else if (Number.isInteger(Math.log2(factor))) {
		[p, q] = factor >= 1 ? [factor, 1] : [1, 1 / factor];
	} else {
		throw new Error(`unsupported scale ${factor}`);
	}
	const width = Math.floor((image.width * p) / q);
	const height = Math.floor((image.height * p) / q);
	if (width < 1 || height < 1) throw new Error('an image this small cannot be resized');
	const area = q * q;
	const pixels = [];
	for (let y = 0; y < height; y++) {
		for (let x = 0; x < width; x++) {
			let sum = 0;
			for (let j = 0; j < q; j++) {
				const sy = Math.floor((y * q + j) / p);
				for (let i = 0; i < q; i++) {
					sum += image.pixels[sy * image.width + Math.floor((x * q + i) / p)];
				}
			}
			pixels.push(Math.floor((sum + Math.floor(area / 2)) / area));
		}
	}
	return { width, height, pixels };
}

function fromRows(rows) {
	return { width: rows[0].length, height: rows.length, pixels: rows.flat() };
}

function toRows(image) {
	const rows = [];
	for (let y = 0; y < image.height; y++) {
		rows.push(image.pixels.slice(y * image.width, (y + 1) * image.width));
	}
	return rows;
}

module.exports = { resize, fromRows, toRows };

if (require.main === module) {
	const errors = [];
	const check = (condition, message) => {
		if (!condition) errors.push(message);
	};
	const corpus = JSON.parse(fs.readFileSync(CORPUS, 'utf8'));

	check(
		Array.isArray(corpus.resize_vectors) && corpus.resize_vectors.length >= 6,
		'the corpus must hold at least six resize_vectors'
	);
	const factors = new Set();
	for (const vector of corpus.resize_vectors || []) {
		factors.add(vector.factor);
		const got = toRows(resize(fromRows(vector.rows), vector.factor));
		check(
			JSON.stringify(got) === JSON.stringify(vector.expect),
			`${vector.id}: the reference gives ${JSON.stringify(got)}`
		);
	}
	for (const needed of [1.25, 1.5, 0.5, 2]) {
		check(factors.has(needed), `the resize vectors must cover the factor ${needed}`);
	}

	// The powers of two keep the bytes of the existing halve (2x2 box, rounded) and double.
	const probe = fromRows([
		[0, 255, 3, 4, 9],
		[7, 8, 250, 1, 2],
		[10, 20, 30, 40, 50],
		[255, 255, 0, 1, 2]
	]);
	const halved = resize(probe, 0.5);
	check(halved.width === 2 && halved.height === 2, 'half of 5x4 is 2x2');
	check(
		halved.pixels[0] === Math.floor((0 + 255 + 7 + 8 + 2) / 4) &&
			halved.pixels[1] === Math.floor((3 + 4 + 250 + 1 + 2) / 4),
		'the half is the rounded 2x2 box average'
	);
	const doubled = resize(probe, 2);
	check(
		doubled.width === 10 && doubled.height === 8 && doubled.pixels[0] === 0 && doubled.pixels[1] === 0
			&& doubled.pixels[2] === 255 && doubled.pixels[10] === 0,
		'the double copies each pixel into a 2x2 block'
	);

	// The fractional match vectors carry their own scales and expect a scale the matcher tries.
	check(
		Array.isArray(corpus.fractional_vectors) && corpus.fractional_vectors.length >= 2,
		'the corpus must hold the fractional_vectors'
	);
	for (const vector of corpus.fractional_vectors || []) {
		const scales = vector.options && vector.options.scales;
		check(Array.isArray(scales) && scales.includes(vector.expect.scale), `${vector.id}: expect.scale must be tried`);
		const template = corpus.templates[vector.template];
		const pasted = vector.scene.pastes[0];
		const size = resize(fromRows(template.map((row) => [...row].map((c) => corpus.palette[c]))), pasted.scale);
		check(
			vector.expect.width === size.width && vector.expect.height === size.height,
			`${vector.id}: the expected size is the resized template's`
		);
		check(
			vector.expect.x === pasted.x && vector.expect.y === pasted.y,
			`${vector.id}: the match sits at the paste`
		);
	}

	// The Windows sources hold the same fractions.
	const read = (rel) => fs.readFileSync(path.join(SP, rel), 'utf8');
	check(
		/Map\(1\.25,\s*\[5,\s*4\],\s*1\.5,\s*\[3,\s*2\]\)/.test(read('windows/modules/shortcuts/auto_click_matcher.ahk')),
		'the AutoHotkey matcher must hold the fractions 5/4 and 3/2'
	);
	const cs = read('windows/native/ergopti_screen_vision_matcher.cs');
	check(
		/1\.25/.test(cs) && /\{\s*5,\s*4\s*\}/.test(cs) && /1\.5/.test(cs) && /\{\s*3,\s*2\s*\}/.test(cs),
		'the C# matcher must hold the fractions 5/4 and 3/2'
	);

	if (errors.length) {
		console.error(errors.map((e) => `not ok - ${e}`).join('\n'));
		process.exit(1);
	}
	console.log('ok - auto-click rational resize vectors');
}
