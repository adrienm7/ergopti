// tools/test/test-auto-click-resize-vectors.cjs

/**
 * ==============================================================================
 * MODULE: Auto-Click Rational Resize Vectors
 * DESCRIPTION:
 * The anti-sleep auto-clicker matches a library button at the scales of
 * _shared/shortcuts/data/auto_click_defaults.json. A library image that records
 * the display scale it was captured at is resized by the exact ratio display /
 * capture of two known display scales (`display_scales`: 1, 1.25, 1.5, 1.75, 2,
 * 2.5, 3), so 125 % to 150 % is 6/5 and 150 % to 125 % is 5/6; an image of
 * unknown capture scale is tried at the fixed factors (powers of two, 1.25, 1.5).
 * This gate replays the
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
 * - Supported: the powers of two, 1.25 = 5/4, 1.5 = 3/2 and every ratio of two
 *   known display scales as a reduced fraction (percent / percent); any other
 *   factor is refused (the drivers keep their refusal of 1.1, 0.55 and so on).
 * - The ratio of a capture scale to a display scale is the reduced fraction
 *   displayPercent / capturePercent, refused when a scale is not a registered
 *   whole percent (`ratio_vectors` of the corpus).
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

// Factor -> [p, q] of the legacy fractional scales; the powers of two are p/1 and 1/q.
const FRACTIONAL = new Map([
	[1.25, [5, 4]],
	[1.5, [3, 2]]
]);

const DEFAULTS = path.join(SP, '_shared/shortcuts/data/auto_click_defaults.json');

/**
 * The reduced fraction of a display scale to another, or null when either is not
 * a registered whole percent.
 * @param {number} capture Display scale of the capture.
 * @param {number} display Display scale of the screen.
 * @param {number[]} known The registry.
 * @returns {[number, number]|null} [p, q] or null.
 */
function ratio(capture, display, known) {
	const percent = (scale) => {
		const n = Math.round(scale * 100);
		return typeof scale === 'number' && scale > 0 && Math.abs(scale * 100 - n) <= 1e-6 ? n : null;
	};
	const c = percent(capture);
	const d = percent(display);
	const registry = known.map(percent);
	if (c === null || d === null || !registry.includes(c) || !registry.includes(d)) return null;
	const gcd = (a, b) => (b === 0 ? a : gcd(b, a % b));
	const g = gcd(d, c);
	return [d / g, c / g];
}

/** Every [p, q] with p != q that the registry allows, for the factor lookup. */
function registryFractions(known) {
	const out = [];
	for (const c of known) {
		for (const d of known) {
			const r = ratio(c, d, known);
			if (r && r[0] !== r[1]) out.push(r);
		}
	}
	return out;
}

/**
 * Resizes a grayscale image by a supported factor.
 * @param {{width: number, height: number, pixels: number[]}} image Source.
 * @param {number} factor A power of two, 1.25, 1.5 or a ratio of two known display scales.
 * @param {number[]} [known] The known display scales (auto_click_defaults.json display_scales).
 * @returns {{width: number, height: number, pixels: number[]}} The result.
 */
function resize(image, factor, known = []) {
	let p;
	let q;
	if (FRACTIONAL.has(factor)) {
		[p, q] = FRACTIONAL.get(factor);
	} else if (Number.isInteger(Math.log2(factor))) {
		[p, q] = factor >= 1 ? [factor, 1] : [1, 1 / factor];
	} else {
		const found = registryFractions(known).find(([a, b]) => Math.abs(factor * b - a) < 1e-9);
		if (!found) throw new Error(`unsupported scale ${factor}`);
		[p, q] = found;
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

module.exports = { resize, ratio, fromRows, toRows };

if (require.main === module) {
	const errors = [];
	const check = (condition, message) => {
		if (!condition) errors.push(message);
	};
	const corpus = JSON.parse(fs.readFileSync(CORPUS, 'utf8'));
	const defaults = JSON.parse(fs.readFileSync(DEFAULTS, 'utf8'));
	const known = corpus.options.display_scales;
	check(
		JSON.stringify(known) === JSON.stringify(defaults.display_scales),
		'the corpus registry of display scales must be the shipped one'
	);
	for (const factor of defaults.scales) {
		let allowed = true;
		try {
			resize(
				fromRows([
					[1, 2],
					[3, 4]
				]),
				factor,
				known
			);
		} catch (error) {
			allowed = false;
		}
		check(allowed, `the fallback factor ${factor} must be an allowed resize`);
	}

	check(
		Array.isArray(corpus.resize_vectors) && corpus.resize_vectors.length >= 17,
		'the corpus must hold at least seventeen resize_vectors'
	);
	const factors = new Set();
	for (const vector of corpus.resize_vectors || []) {
		factors.add(vector.factor);
		const got = toRows(resize(fromRows(vector.rows), vector.factor, known));
		check(
			JSON.stringify(got) === JSON.stringify(vector.expect),
			`${vector.id}: the reference gives ${JSON.stringify(got)}`
		);
	}
	for (const needed of [1.25, 1.5, 0.5, 2, 1.2, 1.6, 1.75, 2.5, 3]) {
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
		doubled.width === 10 &&
			doubled.height === 8 &&
			doubled.pixels[0] === 0 &&
			doubled.pixels[1] === 0 &&
			doubled.pixels[2] === 255 &&
			doubled.pixels[10] === 0,
		'the double copies each pixel into a 2x2 block'
	);

	// The fractional match vectors carry their own scales and expect a scale the matcher tries.
	check(
		Array.isArray(corpus.fractional_vectors) && corpus.fractional_vectors.length >= 10,
		'the corpus must hold the fractional_vectors'
	);
	for (const vector of corpus.fractional_vectors || []) {
		const options = vector.options || {};
		const pasted = vector.scene.pastes[0];
		if (vector.expect === null) continue;
		// The scale a vector expects is the exact ratio of its capture and display scales when both are
		// registered, else one of the fallback scales it lists.
		const exact = ratio(options.capture_scale, options.display_scale, known);
		if (exact) {
			check(
				vector.expect.scale === exact[0] / exact[1],
				`${vector.id}: expect.scale must be the exact ratio`
			);
		} else {
			check(
				Array.isArray(options.scales) && options.scales.includes(vector.expect.scale),
				`${vector.id}: expect.scale must be tried`
			);
		}
		const template = corpus.templates[vector.template];
		const size = resize(
			fromRows(template.map((row) => [...row].map((c) => corpus.palette[c]))),
			pasted.scale,
			known
		);
		check(
			vector.expect.width === size.width && vector.expect.height === size.height,
			`${vector.id}: the expected size is the resized template's`
		);
		check(
			vector.expect.x === pasted.x && vector.expect.y === pasted.y,
			`${vector.id}: the match sits at the paste`
		);
	}

	// Every ordered pair of the registry has one reduced ratio; anything else is refused.
	check(
		Array.isArray(corpus.ratio_vectors) &&
			corpus.ratio_vectors.length >= known.length * known.length + 5,
		'the corpus must hold every pair of the registry and the refusals'
	);
	const pairs = new Set();
	for (const vector of corpus.ratio_vectors || []) {
		const got = ratio(vector.capture_scale, vector.display_scale, known);
		check(
			JSON.stringify(got) === JSON.stringify(vector.expect),
			`${vector.id}: the reference ratio is ${JSON.stringify(got)}`
		);
		if (vector.expect) pairs.add(`${vector.capture_scale}:${vector.display_scale}`);
	}
	check(
		pairs.size === known.length * known.length,
		'every pair of known display scales must have a ratio vector'
	);
	for (const [capture, display, expected] of [
		[1.25, 1.5, [6, 5]],
		[1.5, 1.25, [5, 6]],
		[1.25, 2, [8, 5]],
		[1, 1.75, [7, 4]],
		[1.75, 3, [12, 7]]
	]) {
		check(
			JSON.stringify(ratio(capture, display, known)) === JSON.stringify(expected),
			`the ratio of ${capture} to ${display} must be ${expected.join('/')}`
		);
	}

	// The Windows sources hold the same fractions.
	const read = (rel) => fs.readFileSync(path.join(SP, rel), 'utf8');
	check(
		/Map\(1\.25,\s*\[5,\s*4\],\s*1\.5,\s*\[3,\s*2\]\)/.test(
			read('windows/shortcuts/engine/auto_click_matcher.ahk')
		),
		'the AutoHotkey matcher must hold the fractions 5/4 and 3/2'
	);
	const cs = read('windows/shortcuts/native/ergopti_screen_vision_matcher.cs');
	check(
		/1\.25/.test(cs) &&
			/\{\s*5,\s*4\s*\}/.test(cs) &&
			/1\.5/.test(cs) &&
			/\{\s*3,\s*2\s*\}/.test(cs),
		'the C# matcher must hold the fractions 5/4 and 3/2'
	);

	// Every driver ports the ratio rule and carries the capture scale of an image through its worker.
	check(
		/function M\.ratio\(/.test(read('_shared/shortcuts/engine/keep_awake/auto_click_matcher.lua')),
		'the shared matcher must define ratio'
	);
	check(
		/func ratio\(capture:/.test(
			read('macos/launcher/Sources/ErgoptiPlus/ScreenVisionMatcher.swift')
		),
		'the Swift matcher must define ratio'
	);
	check(
		/capture_scale/.test(read('macos/launcher/Sources/ErgoptiPlus/ScreenVisionWorker.swift')),
		'the macOS worker must read capture_scale'
	);
	check(
		/AutoClickRatio\(/.test(read('windows/shortcuts/engine/auto_click_matcher.ahk')),
		'the AutoHotkey matcher must define AutoClickRatio'
	);
	check(/static bool Ratio\(/.test(cs), 'the C# matcher must define Ratio');
	check(
		/capture_scale/.test(read('windows/vendor/ergopti_screen_vision_worker.ps1')) &&
			/display_scale/.test(read('windows/vendor/ergopti_screen_vision_worker.ps1')),
		'the Windows worker must pass capture_scale and answer display_scale'
	);
	check(
		/GetDpiForMonitor/.test(read('windows/shortcuts/native/ergopti_screen_vision_capture.cs')),
		'Windows must read the monitor DPI'
	);
	check(
		/display_scale/.test(read('linux/platform/system/vision/screen_vision.lua')),
		'the Linux service must tag its captures with the display scale'
	);
	// The library window edits an image entry whole, so a threshold edit keeps its capture_scale.
	check(
		/const next = Object\.assign\(\{\}, image\);/.test(
			read('_shared/ui/keep_awake_library/script.js')
		),
		'the library window must copy the whole image entry when it edits one field'
	);

	if (errors.length) {
		console.error(errors.map((e) => `not ok - ${e}`).join('\n'));
		process.exit(1);
	}
	console.log('ok - auto-click rational resize vectors');
}
