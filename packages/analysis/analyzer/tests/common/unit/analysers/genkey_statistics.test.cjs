// packages/analysis/analyzer/tests/common/unit/analysers/genkey_statistics.test.cjs

/**
 * ==============================================================================
 * MODULE: genkey's Statistics And Score
 * DESCRIPTION:
 * genkey's finger speed, lateral stretches, same-finger share and index balance
 * of every pair of keys of its grid, against a grid
 * and a fingering written out here, on each of its boards.
 *
 * WHAT IS CHECKED:
 * 1. The five kinds of statistics on the ISO, ANSI, angle and user fingerings.
 * 2. The score: 3 · finger speed + LSB + 0.3 · index imbalance.
 * 3. What its layout reader takes from a key: the first character of the base
 *    layer, in lower case, never folded.
 * 4. Characters without a key leave the letters it divides by.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { closeWithin, randomNumbers } = require('../lib/analysis_scores_oracles.cjs');

const check = createChecks('analysers: genkey_statistics');
const { engine, scores } = loadAnalysis();

const close = closeWithin(1e-12);

// ===============================
// ======= 1/ The grids ==========
// ===============================

const cell = (base) => [base, null, null, null];

// « t » and « g » sit on the outer keys, so that every column types; their own
// places hold a dead key and nothing.
const ROWS = {
	KeyT: [{ dead: 'grave' }, null, null, null],
	KeyG: ['', null, null, null]
};
const PLACES = {
	KeyQ: 'q',
	KeyW: 'w',
	KeyE: 'e',
	KeyR: 'r',
	KeyY: 'y',
	KeyU: 'u',
	KeyI: 'i',
	KeyO: 'o',
	KeyP: 'p',
	BracketLeft: '-',
	BracketRight: 't',
	KeyA: 'a',
	KeyS: 's',
	KeyD: 'd',
	KeyF: 'f',
	KeyH: 'h',
	KeyJ: 'j',
	KeyK: 'k',
	KeyL: 'l',
	Semicolon: ';',
	Quote: "'",
	Backslash: 'g',
	KeyZ: 'z',
	KeyX: 'x',
	KeyC: 'c',
	KeyV: 'v',
	KeyB: 'b',
	KeyN: 'n',
	KeyM: 'm',
	Comma: ',',
	Period: '.',
	Slash: '/'
};
for (const [code, char] of Object.entries(PLACES)) ROWS[code] = cell(char);
const layoutOn = (fingering) => ({ id: 'genkey_grid', fingering, rows: ROWS });

// The characters by row and column of genkey's grid; « · » types nothing.
const ISO_GRID = ['qwer·yuiop-t', "asdf·hjkl;'g", 'zxcvbnm,./'];
const ANSI_GRID = ['qwer·yuiop-tg', "asdf·hjkl;'", 'zxcvbnm,./'];
const FINGER_IDS = ['lp', 'lr', 'lm', 'li', 'ri', 'rm', 'rr', 'rp'];
const SPEED = { lp: 1.5, lr: 3.6, lm: 4.8, li: 5.5, ri: 5.5, rm: 4.8, rr: 3.6, rp: 1.5 };
// One finger per column, the right pinky from the tenth on.
const STANDARD = 'lp lr lm li li ri ri rm rr rp rp rp rp'.split(' ');
// The angle mod moves the left bottom row one finger inward.
const ANGLE_BOTTOM = 'lr lm li li li ri ri rm rr rp'.split(' ');
// The pairs of fingers genkey reads lateral stretches on.
const STRETCHED = ['lm-li', 'ri-rm', 'lp-lr', 'rr-rp'];

/** character → {x, y, finger} of a grid. */
function keysOf(grid, bottom = STANDARD, own = {}) {
	const keys = {};
	grid.forEach((line, y) =>
		Array.from(line).forEach((char, x) => {
			if (char === '·') return;
			const finger = own[char] || (y === 2 ? bottom : STANDARD)[x];
			if (finger !== 'thumb') keys[char] = { x, y, finger };
		})
	);
	return keys;
}

/** genkey's statistics of counted letters, bigrams and skipgrams. */
function statisticsOf(keys, { chars, bigrams, skipgrams }) {
	const typed = Object.keys(chars).filter((char) => keys[char]);
	const count = (keep) => typed.filter(keep).reduce((sum, char) => sum + chars[char], 0);
	const letters = count(() => true);
	const share = (n) => (100 * n) / letters;
	const load = Object.fromEntries(FINGER_IDS.map((finger) => [finger, 0]));
	let sfb = 0;
	let lsb = 0;
	const each = (table, visit) => {
		for (const [pair, n] of Object.entries(table)) {
			const a = keys[pair[0]];
			const b = keys[pair[1]];
			if (a && b) visit(a, b, n);
		}
	};
	const distance = (a, b) => 1.4 * (a.x - b.x) ** 2 + (a.y - b.y) ** 2 + 0.02;
	each(bigrams, (a, b, n) => {
		if (a.finger === b.finger) {
			load[a.finger] += n * distance(a, b);
			if (a !== b) sfb += n;
			return;
		}
		const pair = [a.finger, b.finger]
			.sort((p, q) => FINGER_IDS.indexOf(p) - FINGER_IDS.indexOf(q))
			.join('-');
		if (STRETCHED.includes(pair) && Math.abs(a.x - b.x) >= 2) lsb += n;
	});
	each(skipgrams, (a, b, n) => {
		if (a.finger === b.finger) load[a.finger] += 0.5 * n * distance(a, b);
	});
	const parts = {
		finger_speed: 0,
		lsb_pct: share(lsb),
		sfb_pct: share(sfb),
		index_left_pct: share(count((char) => keys[char].finger === 'li')),
		index_right_pct: share(count((char) => keys[char].finger === 'ri'))
	};
	for (const finger of FINGER_IDS) {
		const speed = (800 * load[finger]) / SPEED[finger] / letters;
		parts[`finger_speed_${finger}`] = speed;
		parts.finger_speed += speed;
	}
	const imbalance = Math.abs(parts.index_right_pct - parts.index_left_pct);
	return { parts, value: 3 * parts.finger_speed + parts.lsb_pct + 0.3 * imbalance };
}

/** Compares a score with the hand count, part by part. */
function checkStatistics(got, expected, what) {
	assert.deepEqual(Object.keys(got.parts).sort(), Object.keys(expected.parts).sort());
	for (const [part, value] of Object.entries(expected.parts))
		close(got.parts[part], value, `${what} ${part}`);
	close(got.value, expected.value, `${what} value`);
}

// =======================================
// ======= 2/ Every pair of keys =========
// =======================================

/**
 * Tables that hold every letter, every ordered pair and every ordered
 * skipgram, each with a count of its own so that no two errors cancel.
 */
function everyPair() {
	const draw = randomNumbers(1);
	const next = () => 1 + (draw() % 100003);
	const tables = { chars: {}, bigrams: {}, skipgrams: {} };
	const letters = Object.values(PLACES);
	for (const a of letters) {
		tables.chars[a] = next();
		for (const b of letters) {
			tables.bigrams[a + b] = next();
			tables.skipgrams[a + b] = next();
		}
	}
	return tables;
}

const ALL = everyPair();
const NGRAMS = {
	chars: ALL.chars,
	bigrams: ALL.bigrams,
	analysers: { genkey: { skipgrams: ALL.skipgrams } }
};
// A user's model: « b » under the thumb, which genkey does not have, and each
// other finger moved somewhere.
const USER = {
	KeyB: 'lt',
	KeyC: 'li',
	KeyI: 'ri',
	KeyO: 'rm',
	KeyP: 'rr',
	Period: 'rp',
	KeyX: 'lp'
};
const USER_BY_CHAR = { b: 'thumb', c: 'li', i: 'ri', o: 'rm', p: 'rr', '.': 'rp', x: 'lp' };
const BOARDS = [
	{ name: 'ISO', layout: layoutOn('standard'), options: {}, keys: keysOf(ISO_GRID) },
	{
		name: 'ANSI',
		layout: layoutOn('standard'),
		options: { keyboard: 'ansi' },
		keys: keysOf(ANSI_GRID)
	},
	{
		name: "the layout's angle mod",
		layout: layoutOn('angle'),
		options: {},
		keys: keysOf(ISO_GRID, ANGLE_BOTTOM)
	},
	{
		name: "the board's angle mod",
		layout: layoutOn('standard'),
		options: { keyboard: 'iso_angle' },
		keys: keysOf(ISO_GRID, ANGLE_BOTTOM)
	},
	{
		name: "a user's fingering",
		layout: layoutOn('standard'),
		options: { fingering: 'custom', profile: { fingers: USER } },
		keys: keysOf(ISO_GRID, STANDARD, USER_BY_CHAR)
	},
	{
		// The Corne lacks the two outer columns: they keep genkey's finger.
		name: "a user's fingering on a board without the outer keys",
		layout: layoutOn('standard'),
		options: { keyboard: 'corne', fingering: 'custom' },
		keys: keysOf(ISO_GRID)
	}
];
for (const { name, layout, options, keys } of BOARDS)
	check(`every pair of keys counts as on the hand-written grid, on ${name}`, () => {
		checkStatistics(scores.score('genkey', layout, NGRAMS, options), statisticsOf(keys, ALL), name);
	});

// ==================================
// ======= 3/ The layout reader ======
// ==================================

check('a key gives its first base character in lower case', () => {
	// « ed » on the middle finger, one row apart: 800 · 1.02 / 4.8 / 2 letters.
	const expected = (800 * 1.02) / 4.8 / 2;
	for (const [upper, lower] of [
		['E', 'D'],
		['ex', 'dx']
	]) {
		const layout = { id: 'reader', rows: { KeyE: cell(upper), KeyD: cell(lower) } };
		const { parts } = scores.score('genkey', layout, engine.ngramsFromText('ed'));
		close(parts.finger_speed_lm, expected, upper);
	}
});

check('a key whose character the corpus folds is never typed', () => {
	// The corpus reads « " » as « ' ». The apostrophe's own key is the left
	// index's; the double quote, later on the grid, must not take its place.
	const rows = { KeyF: cell("'"), Quote: cell('"') };
	const { parts } = scores.score('genkey', { id: 'quotes', rows }, engine.ngramsFromText('\'"'));
	assert.equal(parts.index_left_pct, 100);
});

check('only the characters with a key are letters', () => {
	// « f » twice, « j » once, « q » without a key and « # » dropped.
	const rows = { KeyF: cell('f'), KeyJ: cell('j') };
	const result = scores.score('genkey', { id: 'two', rows }, engine.ngramsFromText('f#j\nqf'));
	close(result.parts.index_left_pct, 200 / 3, 'left');
	close(result.parts.index_right_pct, 100 / 3, 'right');
	close(result.value, 0.3 * (100 / 3), 'value');
});

check('a corpus the layout cannot type scores zero', () => {
	const rows = { KeyF: cell('f') };
	const { parts, value } = scores.score(
		'genkey',
		{ id: 'none', rows },
		engine.ngramsFromText('ab')
	);
	assert.equal(value, 0);
	for (const [part, share] of Object.entries(parts)) assert.equal(share, 0, part);
});
