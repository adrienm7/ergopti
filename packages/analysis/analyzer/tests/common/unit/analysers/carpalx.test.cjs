// packages/analysis/analyzer/tests/common/unit/analysers/carpalx.test.cjs

/**
 * ==============================================================================
 * MODULE: carpalx's Typing Effort
 * DESCRIPTION:
 * A brute-force effort written from the scorer documentation and carpalx's own
 * flag definitions reads a text's letter triads line by line; the scorer,
 * which only sees the text's n-grams, must give its numbers.
 *
 * WHAT IS CHECKED:
 * 1. Every hand, row and finger flag over all triads of 26 keys.
 * 2. Triads joined across deleted characters, up to twelve of them.
 * 3. The dropped triads, the keys carpalx can read and the custom fingering.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('analysers: carpalx');

// Distinct penalties per hand, so a key on the wrong hand shows.
const HAND_PENALTY = { left: 3, right: 7 };
// Shipped as 1, which would hide a division for a product.
const K1 = 2;
const { engine, scores, data } = loadAnalysis({
	change: (d) => {
		d.analysers.carpalx.model.hand_penalty = { ...HAND_PENALTY };
		d.analysers.carpalx.model.k.k1 = K1;
	}
});
const MODEL = data.analysers.carpalx.model;

// ===============================
// ======= 1/ The keyboard =======
// ===============================

const ALPHABET = 'abcdefghijklmnopqrstuvwxyz';
// Six or seven keys on each of carpalx's four rows.
const CODES = [
	...['Digit1', 'Digit2', 'Digit4', 'Digit7', 'Digit9', 'Minus'],
	...['KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT', 'KeyI', 'KeyP'],
	...['KeyA', 'KeyS', 'KeyF', 'KeyG', 'KeyK', 'KeyL', 'Semicolon'],
	...['KeyZ', 'KeyX', 'KeyV', 'KeyB', 'KeyM', 'Slash']
];
const CODE_OF = Object.fromEntries(Array.from(ALPHABET, (letter, i) => [letter, CODES[i]]));
const layoutOf = (codeOf, id = 'carpalx_test') => ({
	id,
	rows: Object.fromEntries(
		Object.entries(codeOf).map(([letter, code]) => [code, [letter, null, null, null]])
	)
});
const LAYOUT = layoutOf(CODE_OF);

/** Where carpalx has a key: its row (0 to 3), finger and base effort. */
function keyAt(code, fingerOf = {}) {
	const row = MODEL.rows_to_code.findIndex((codes) => codes.includes(code));
	const col = row < 0 ? -1 : MODEL.rows_to_code[row].indexOf(code);
	const extension = MODEL.extension[code];
	if (row < 0 && !extension) return null;
	const key =
		row < 0
			? { row: extension.row, finger: extension.finger, base: extension.base }
			: { row, finger: MODEL.finger[row][col], base: MODEL.base_effort[row][col] };
	if (code in fingerOf) key.finger = fingerOf[code];
	// Fingers 0 to 4 are the left hand's.
	key.hand = key.finger <= 4 ? 0 : 1;
	key.penalty =
		MODEL.weights.hand * HAND_PENALTY[key.hand === 0 ? 'left' : 'right'] +
		MODEL.weights.row * MODEL.row_penalty[key.row] +
		MODEL.weights.finger * MODEL.finger_penalty[key.finger];
	return key;
}

// ================================
// ======= 2/ The oracle ==========
// ================================

/** carpalx's hand flag: 2 one hand, 1 the outer two on one hand, 0 else. */
const handFlag = (a, b, c) => (a.hand !== c.hand ? 0 : b.hand === c.hand ? 2 : 1);

/**
 * carpalx's row flag, rows counted downwards: 0 one row; 1 and 2 down and up
 * with a repeated row; 4 and 6 strictly down and up; else 3 when no jump is
 * over one row, else 7 or 5 as the largest jump goes down or up.
 */
function rowFlag(r1, r2, r3) {
	if (r1 === r2 && r2 === r3) return 0;
	if (r1 <= r2 && r2 <= r3) return r1 < r2 && r2 < r3 ? 4 : 1;
	if (r1 >= r2 && r2 >= r3) return r1 > r2 && r2 > r3 ? 6 : 2;
	const jumps = [r2 - r1, r3 - r1, r3 - r2];
	const largest = Math.max(...jumps.map(Math.abs));
	if (largest === 1) return 3;
	// A tie between a jump down and one up counts as down.
	return jumps.includes(largest) ? 7 : 5;
}

/**
 * carpalx's finger flag: 0 three fingers in order, 2 and 3 out of order (the
 * third between the two or beyond), 4 the outer two on one finger, 1 and 6 a
 * pair on one finger (same key or not), 5 and 7 all on one finger (a repeated
 * key or three keys).
 */
function fingerFlag(fingers, letters) {
	const [f1, f2, f3] = fingers;
	const [c1, c2, c3] = letters;
	if (f1 === f2 && f2 === f3) return new Set(letters).size === 3 ? 7 : 5;
	if (f1 === f2) return c1 === c2 ? 1 : 6;
	if (f2 === f3) return c2 === c3 ? 1 : 6;
	if (f1 === f3) return 4;
	const between = (x, low, high) => x > Math.min(low, high) && x < Math.max(low, high);
	if (between(f2, f1, f3)) return 0;
	return between(f3, f1, f2) ? 2 : 3;
}

const { kb, kp, ks, k1, k2, k3 } = MODEL.k;
assert.deepStrictEqual([kb, kp, ks, k1, k2, k3], [0.3555, 0.6423, 0.4268, K1, 0.367, 0.235]);

/** The three parts of one triad's effort. */
function effort(keys, letters) {
	const [a, b, c] = keys;
	const stroke = (x, y, z) => k1 * x * (1 + k2 * y * (1 + k3 * z));
	const pr = rowFlag(a.row, b.row, c.row);
	const pf = fingerFlag(
		keys.map((k) => k.finger),
		letters
	);
	return {
		base: kb * stroke(a.base, b.base, c.base),
		penalty: kp * stroke(a.penalty, b.penalty, c.penalty),
		path: ks * (handFlag(a, b, c) + 0.3 * pr + 0.3 * pf)
	};
}

// The most characters deleted between two letters of a triad.
const REACH = 12;

/** The triads of a text: a to z, any case, within a line. */
function triadsOf(text) {
	const triads = new Map();
	for (const line of text.split('\n')) {
		const letters = Array.from(line)
			.map((char, at) => ({ char, at }))
			.filter((l) => /^[a-zA-Z]$/.test(l.char));
		for (let i = 0; i + 2 < letters.length; i++) {
			const [a, b, c] = letters.slice(i, i + 3);
			if (b.at - a.at - 1 > REACH || c.at - b.at - 1 > REACH) continue;
			const triad = (a.char + b.char + c.char).toLowerCase();
			if (new Set(triad).size === 1) continue;
			triads.set(triad, (triads.get(triad) || 0) + 1);
		}
	}
	return triads;
}

/** carpalx's result for triad counts on a letter → key map. */
function expectedFor(triads, keyOfLetter) {
	const sums = { base: 0, penalty: 0, path: 0 };
	let kept = 0;
	let dropped = 0;
	for (const [triad, n] of triads) {
		if (n < 10) continue;
		const keys = Array.from(triad, keyOfLetter);
		if (keys.includes(null)) {
			dropped += n;
			continue;
		}
		kept += n;
		for (const [part, value] of Object.entries(effort(keys, Array.from(triad))))
			sums[part] += n * value;
	}
	const per = (v) => (kept > 0 ? v / kept : 0);
	return {
		value: per(sums.base + sums.penalty + sums.path),
		parts: {
			base: per(sums.base),
			penalty: per(sums.penalty),
			path: per(sums.path),
			dropped_triads_pct: kept + dropped > 0 ? (100 * dropped) / (kept + dropped) : 0
		}
	};
}

const onCodes = (codeOf, fingerOf) => (letter) =>
	codeOf[letter] ? keyAt(codeOf[letter], fingerOf) : null;

function near(result, expected, label) {
	const close = (a, b, what) =>
		assert.ok(
			Math.abs(a - b) <= 1e-9 * Math.max(1, Math.abs(b)),
			`${label} ${what}: ${a} is not ${b}`
		);
	close(result.value, expected.value, 'value');
	assert.deepStrictEqual(Object.keys(result.parts).sort(), Object.keys(expected.parts).sort());
	for (const [part, value] of Object.entries(expected.parts))
		close(result.parts[part], value, part);
}

/** Scores a text on a layout and compares it with the oracle. */
function matchesText(text, layout = LAYOUT, keyOfLetter = onCodes(CODE_OF)) {
	const triads = triadsOf(text);
	near(
		scores.score('carpalx', layout, engine.ngramsFromText(text)),
		expectedFor(triads, keyOfLetter),
		JSON.stringify(text.slice(0, 40))
	);
	return triads;
}

const lines = (line, n) => `${line}\n`.repeat(n);

// ================================
// ======= 3/ Every flag ==========
// ================================

check('every triad of 26 keys has carpalx flags', () => {
	// One trigram table per flag combination: its mean path is that combination's.
	const groups = new Map();
	const keyOfLetter = onCodes(CODE_OF);
	for (const x of ALPHABET)
		for (const y of ALPHABET)
			for (const z of ALPHABET) {
				if (x === y && y === z) continue;
				const [a, b, c] = [x, y, z].map(keyOfLetter);
				const flags = [
					handFlag(a, b, c),
					rowFlag(a.row, b.row, c.row),
					fingerFlag([a.finger, b.finger, c.finger], [x, y, z])
				].join();
				if (!groups.has(flags)) groups.set(flags, {});
				groups.get(flags)[x + y + z] = 10;
			}
	const seen = [0, 1, 2].map((i) => new Set(Array.from(groups.keys(), (k) => k.split(',')[i])));
	assert.deepStrictEqual(
		seen.map((s) => s.size),
		[3, 8, 8],
		'every flag of every kind is reached'
	);
	for (const [flags, trigrams] of groups) {
		const [ph, pr, pf] = flags.split(',').map(Number);
		const { parts } = scores.score('carpalx', LAYOUT, { chars: {}, bigrams: {}, trigrams });
		const path = ks * (ph + 0.3 * pr + 0.3 * pf);
		assert.ok(Math.abs(parts.path - path) < 1e-9, `flags ${flags}: ${parts.path} is not ${path}`);
	}
});

// =============================
// ======= 4/ The texts ========
// =============================

check('letters-only words, any case, give the three parts', () => {
	matchesText(lines('Thequickbrownfoxjumpsoverthelazydog', 10) + lines('ZZZAabba', 12));
});

check('a triad seen ten times counts, nine times not', () => {
	const triads = matchesText(lines('cab', 10) + lines('dog', 9) + lines('cba', 11));
	assert.deepStrictEqual([triads.get('cab'), triads.get('dog'), triads.get('cba')], [10, 9, 11]);
});

check('identical triplets are dropped', () => {
	matchesText(lines('aaaab', 10));
});

check('triads join across spaces and punctuation, within a line only', () => {
	matchesText(lines('the cat, sat by me.', 10) + lines('Zebras quiz..: jumping!', 12));
});

check('only a to z are letters', () => {
	// « ` » and « { » surround a to z; « İ » lowers to two characters.
	matchesText(lines('ab`cd{efİgh1ijékl', 10));
});

check('a line ending inside a run takes its share of the chain', () => {
	// The plain words beside them make the share of each shared triad count.
	const forward = lines('ab.c', 20) + lines('ab.', 20) + lines('pqr', 30);
	assert.equal(triadsOf(forward).get('abc'), 20);
	matchesText(forward);
	const backward = lines('c.ab', 30) + lines('.ab', 10) + lines('pqr', 30);
	assert.equal(triadsOf(backward).get('cab'), 30);
	matchesText(backward);
});

check('a context with two continuations shares its triads between them', () => {
	const triads = matchesText(lines('rs.c', 20) + lines('rs.d', 30));
	assert.deepStrictEqual([triads.get('rsc'), triads.get('rsd')], [20, 30]);
	matchesText(lines('c.rs', 20) + lines('d.rs', 30));
});

check('the letter a is reached across deleted characters, both ways', () => {
	assert.equal(matchesText(lines('rs.a', 10) + lines('tuv', 10)).get('rsa'), 10);
	assert.equal(matchesText(lines('a.rs', 10) + lines('tuv', 10)).get('ars'), 10);
});

check('a run of twelve deleted characters is crossed, thirteen are not', () => {
	const twelve = '0123456789.,';
	for (const [run, reached] of [
		[twelve, true],
		[`${twelve}!`, false]
	]) {
		const triads = matchesText(lines(`qrs${run}tuv`, 10));
		assert.equal(triads.has('rst'), reached);
		assert.equal(triads.has('stu'), reached);
	}
});

// ================================
// ======= 5/ The keys ============
// ================================

const counted = (words) => engine.ngramsFromText(words.map((w) => lines(w, 10)).join(''));
const scoreOf = (layout, tables, options) => scores.score('carpalx', layout, tables, options);
const triadMap = (words) => triadsOf(words.map((w) => lines(w, 10)).join(''));

check('a letter without a carpalx key is dropped from the mean', () => {
	// « q » on the space bar, « w » on AltGr only, « j » nowhere.
	const layout = layoutOf({ a: 'KeyA', b: 'KeyB', c: 'KeyC', q: 'Space' });
	layout.rows.KeyW = [null, null, 'w', null];
	const keys = onCodes({ a: 'KeyA', b: 'KeyB', c: 'KeyC' });
	// The unreadable letter first, middle and last.
	const words = ['abc', 'qab', 'aqb', 'abq', 'awc', 'ajc'];
	const expected = expectedFor(triadMap(words), keys);
	assert.ok(Math.abs(expected.parts.dropped_triads_pct - 500 / 6) < 1e-9);
	near(scoreOf(layout, counted(words)), expected, 'dropped');
});

check('a layout that types none of the letters scores nothing', () => {
	const result = scoreOf({ id: 'none', rows: {} }, counted(['abc']));
	near(
		result,
		expectedFor(triadMap(['abc']), () => null),
		'none'
	);
	assert.equal(result.value, 0);
	assert.equal(result.parts.dropped_triads_pct, 100);
	const empty = scoreOf(LAYOUT, engine.ngramsFromText(''));
	assert.equal(empty.parts.dropped_triads_pct, 0);
});

check('a capital alone types its letter, a small letter wins over it', () => {
	const layout = {
		id: 'caps',
		rows: {
			KeyA: ['1', 'A', null, null],
			KeyB: ['B', null, null, null],
			KeyP: ['b', null, null, null],
			IntlBackslash: ['c', null, null, null]
		}
	};
	// IntlBackslash is carpalx's extension: KeyZ's effort.
	const keys = onCodes({ a: 'KeyA', b: 'KeyP', c: 'IntlBackslash' });
	near(scoreOf(layout, counted(['abc'])), expectedFor(triadMap(['abc']), keys), 'caps');
});

check('the custom fingering moves grid and extension keys, and their hands', () => {
	const codeOf = { a: 'KeyA', b: 'KeyN', c: 'IntlBackslash' };
	const profile = { fingers: { KeyN: 'li', IntlBackslash: 'lr' } };
	const fingers = { KeyN: 3, IntlBackslash: 1 };
	const words = ['abc', 'cab', 'bca'];
	const triads = triadMap(words);
	const tables = counted(words);
	near(
		scoreOf(layoutOf(codeOf), tables, { profile, fingering: 'custom' }),
		expectedFor(triads, onCodes(codeOf, fingers)),
		'custom'
	);
	near(
		scoreOf(layoutOf(codeOf), tables, { profile }),
		expectedFor(triads, onCodes(codeOf)),
		'official'
	);
});
