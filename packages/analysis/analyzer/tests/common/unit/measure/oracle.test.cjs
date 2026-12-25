// packages/analysis/analyzer/tests/common/unit/measure/oracle.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Measures Against A Plain Typist
 * DESCRIPTION:
 * Types a random text key by key, one press after the other, on small layouts
 * whose characters each have one way, and counts every event the metric table
 * of the analysis's documentation defines by looking at
 * the presses in turn. The engine reads the same text as character tables and
 * never sees the presses, so both must agree on every stream metric.
 *
 * WHAT IS CHECKED:
 * 1. Every stream metric, share, load and graded part, on a staggered board
 *    (Shift, AltGr, dead keys and a chained dead key), on a board with thumb
 *    letters and the space on a thumb key, and on one whose left thumb types
 *    on two keys.
 * 2. Each key's part of each event, its three heaviest groups, and the
 *    heaviest groups over the whole board.
 * 3. The same shares whether the counts are whole, halved or scaled, and
 *    whether the key groups are asked or not.
 * 4. keyNgrams: the presses, the stream and the key n-gram maps themselves.
 *
 * The board's fingers, rows and positions come from keyboard(), which other
 * tests own; everything counted on them is worked out here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const typist = require('../lib/analysis_measure_typist.cjs');

const check = createChecks('measure: oracle');
const { engine: E, data } = loadAnalysis();
const { assertNear, bump, total } = typist;

const TEXT_LENGTH = 2000;
const SPACE_EVERY = 7;
const LINE_EVERY = 60;
const TOP_GROUPS = 24;
const WORST_GROUPS = 3;
// The character no layout here types.
const LACKED = '¤';

// =========================
// ======= 1/ Layouts ======
// =========================

// QWERTY's letters, in the order of its rows.
const LETTERS = Object.fromEntries(
	Array.from('qwertyuiopasdfghjklzxcvbnm', (letter) => [`Key${letter.toUpperCase()}`, letter])
);
const SIGNS = {
	Digit1: '1',
	Digit2: '2',
	Digit3: '3',
	Digit4: '4',
	Digit5: '5',
	Digit6: '6',
	Digit7: '7',
	Digit8: '8',
	Digit9: '9',
	Digit0: '0',
	Minus: '-',
	Equal: '=',
	Semicolon: ';',
	Comma: ',',
	Period: '.',
	Slash: '/',
	BracketRight: ']'
};
const DEAD_KEY = 'Quote';

/**
 * A layout with one way per character: the letters (their capitals on Shift),
 * the signs, a few AltGr characters, a dead key and the same dead key twice.
 * @param {string} id - Layout id.
 * @param {object} extra - Code → cells, beside or instead of those.
 * @returns {{input: object, ways: Map<string, {codes: string[], shift: number,
 *   altgr: number, dead: boolean}>}} The layout, and how each character is
 *   typed, written from the same cells.
 */
function oneWayLayout(id, extra) {
	const rows = {};
	for (const [code, letter] of Object.entries(LETTERS))
		rows[code] = [letter, letter.toUpperCase(), null, null];
	for (const [code, sign] of Object.entries(SIGNS)) rows[code] = [sign, null, null, null];
	rows.KeyE[2] = '€';
	rows.KeyJ[2] = 'ĵ';
	rows.KeyR[3] = '®';
	// The board's first key: a dead key, and a character on Shift.
	rows.Backquote = [{ dead: 'grave' }, '~', null, null];
	rows[DEAD_KEY] = [{ dead: 'acute' }, null, null, null];
	Object.assign(rows, extra);
	const dead = {
		acute: { a: 'á', o: 'ó', A: 'Á', '~': 'õ', 'dead:acute': { dead: 'double' } },
		double: { u: 'ű', o: 'ő', O: 'Ő' },
		grave: { a: 'à', '~': 'ã' }
	};
	const ways = new Map();
	for (const [code, cells] of Object.entries(rows))
		cells.forEach((cell, level) => {
			if (typeof cell !== 'string') return;
			ways.set(cell, {
				codes: [code],
				shift: level % 2,
				altgr: level >= 2 ? 1 : 0,
				dead: false
			});
		});
	const presses = { acute: [DEAD_KEY], double: [DEAD_KEY, DEAD_KEY], grave: ['Backquote'] };
	for (const [state, codes] of Object.entries(presses))
		for (const [typed, output] of Object.entries(dead[state])) {
			if (typeof output !== 'string') continue;
			const last = ways.get(typed);
			const all = [...codes, ...last.codes];
			ways.set(output, { codes: all, shift: last.shift, altgr: 0, dead: true });
		}
	return { input: { id, name: id, rows, dead }, ways };
}

const SPACE_BAR = { Space: [' ', null, null, null] };
const CASES = [
	{
		keyboard: 'iso',
		...oneWayLayout('bar', SPACE_BAR),
		// The space and AltGr are in no pair, but a thumb SFB with the space.
		out: ['Space', 'AltRight']
	},
	{
		// Thumb letters, and the space on a thumb key beside one of them.
		keyboard: 'jis',
		...oneWayLayout('thumbs', {
			NonConvert: ['þ', 'Þ', null, null],
			Convert: ['ø', 'Ø', null, null],
			KanaMode: [' ', null, null, null]
		}),
		out: ['KanaMode', 'Space', 'AltRight']
	},
	{
		// The ErgoDox's left thumb types on both its 2-unit keys.
		keyboard: 'ergodox',
		...oneWayLayout('two_keys', {
			Space: ['þ', 'Þ', null, null],
			NonConvert: [' ', null, null, null],
			Convert: ['ø', null, null, null]
		}),
		out: ['NonConvert', 'AltRight']
	}
];

// ======================
// ======= 2/ Text ======
// ======================

/**
 * A random text of a layout's characters, with spaces, line breaks and a
 * character the layout lacks.
 */
function randomText(ways, seed) {
	const random = typist.createRandom(seed);
	const chars = Array.from(ways.keys()).filter((c) => c !== ' ');
	let text = '';
	for (let i = 0; i < TEXT_LENGTH; i++) {
		if (random(LINE_EVERY) === 0) text += '\n';
		else if (random(LINE_EVERY) === 0) text += LACKED;
		else if (random(SPACE_EVERY) === 0) text += ' ';
		else text += chars[random(chars.length)];
	}
	return text;
}

// ==============================
// ======= 3/ Comparisons =======
// ==============================

const BAD_PAIRS = ['sfb', 'sfs', 'lsb', 'scissors', 'half_scissors', 'pinky_ring', 'row_jump'];
const BAD_TRIPLES = ['redirect', 'redirect_bad'];
const OF_TRIPLES = new Set(['sfs', 'redirect', 'redirect_bad', 'alternation']);

/** Two key lists in board order. */
function compareKeys(a, b) {
	const at = a.findIndex((k, i) => k !== b[i]);
	return at < 0 ? 0 : a[at] - b[at];
}

/** The groups of an event as {codes, n}, heaviest first, then by keys. */
function rankedGroups(events, name, board) {
	return Object.entries(events.groups[name] || {})
		.map(([keys, n]) => ({ keys: keys.split(',').map(Number), n }))
		.sort((p, q) => q.n - p.n || compareKeys(p.keys, q.keys))
		.map(({ keys, n }) => ({ codes: keys.map((k) => board.codes[k]), n }));
}

/** Checks each key's part of each event. */
function assertKeyParts({ typed, events, board, whole }, result) {
	const all = total(typed.presses);
	const share = (name, k) =>
		(100 * ((events.perKey[name] || {})[k] || 0)) / whole(name.replace(/:.*/, ''));
	board.codes.forEach((code, k) => {
		const key = result.keys[code];
		assertNear(key.presses, (100 * (typed.presses[k] || 0)) / all, `${code} presses`);
		for (const name of BAD_PAIRS) assertNear(key.cost[name], share(name, k) / 2, `${code} ${name}`);
		for (const name of BAD_TRIPLES)
			assertNear(key.cost[name], share(name, k) / 3, `${code} ${name}`);
		for (const name of ['roll_in', 'roll_out'])
			assertNear(key.gain[name], share(name, k) / 2, `${code} ${name}`);
		assertNear(key.gain.alternation, share('alternation', k) / 3, `${code} alternation`);
		for (const [metric, grades] of Object.entries(key.grades))
			for (const [cell, value] of Object.entries(grades))
				assertNear(value, share(`${metric}:${cell}`, k) / 2, `${code} ${metric} ${cell}`);
	});
}

/**
 * Checks each key's heaviest pairs. Which of two equally heavy ones is named is
 * not defined: the counts must be the heaviest, and each named pair must have
 * its own. (A redirect's groups are checked over the whole board only.)
 */
function assertWorstPairs({ events, board, whole }, result, names) {
	for (const name of BAD_PAIRS) {
		const ranked = names.includes(name) ? rankedGroups(events, name, board) : [];
		const shareOf = (n) => (100 * n) / whole(name);
		for (const code of board.codes) {
			const own = ranked.filter(({ codes }) => codes.includes(code));
			const worst = result.keys[code].worst[name];
			assert.equal(worst.length, Math.min(own.length, WORST_GROUPS), `${code} worst ${name}`);
			worst.forEach(([[other], value], i) => {
				assertNear(value, shareOf(own[i].n), `${code} worst ${name} ${i}`);
				const named = own.find(({ codes }) => codes.includes(other) && other !== code);
				assert.ok(named, `${code} worst ${name}: no pair with ${other}`);
				assertNear(value, shareOf(named.n), `${code} worst ${name}: ${other}`);
			});
		}
	}
}

/** Checks the heaviest groups over the whole board. */
function assertTopGroups({ events, board, whole }, topGroups) {
	const names = [...BAD_PAIRS, ...BAD_TRIPLES];
	assert.deepEqual(Object.keys(topGroups).sort(), names.sort());
	for (const name of names) {
		const heaviest = rankedGroups(events, name, board).slice(0, TOP_GROUPS);
		assert.deepEqual(
			topGroups[name].map(({ keys, count }) => ({ codes: keys, n: count })),
			heaviest,
			`top ${name}`
		);
		topGroups[name].forEach(({ share }, i) =>
			assertNear(share, (100 * heaviest[i].n) / whole(name), `top ${name} ${i}`)
		);
	}
}

/** Every count of n-gram tables times a factor. */
function scaled(ngrams, factor) {
	const times = (table) =>
		Object.fromEntries(Object.entries(table).map(([gram, n]) => [gram, n * factor]));
	return {
		chars: times(ngrams.chars),
		bigrams: times(ngrams.bigrams),
		trigrams: times(ngrams.trigrams)
	};
}

/** Checks a whole result against the typist's, the counts times a factor. */
function assertMeasures(typing, result, factor) {
	const { typed, events, expected } = typing;
	for (const [id, value] of Object.entries(expected.metrics))
		assertNear(result.metrics[id], value, id);
	for (const [part, value] of Object.entries(expected.shares))
		assertNear(result[part], value, part);
	// The stream's length is a count: every pair, and the first key.
	const keystrokes = (events.links.keystrokes - 1) * factor + 1;
	const parts = { ...expected.parts, hand_run: { ...expected.parts.hand_run, keystrokes } };
	assertNear(result.parts, parts, 'parts');
	const untyped = typed.unsupported[LACKED] * factor;
	const { coverage } = result;
	assertNear(coverage.typed, typed.chars * factor, 'typed');
	assertNear(coverage.presses, total(typed.presses) * factor, 'presses');
	assertNear(coverage.bigrams, events.counts.bigrams * factor, 'bigrams');
	assertNear(coverage.trigrams, events.counts.trigrams * factor, 'trigrams');
	assertNear(coverage.unsupported, untyped, 'unsupported');
	assertNear(coverage.unsupportedChars, { [LACKED]: untyped }, 'unsupported characters');
	assertKeyParts(typing, result);
}

/** The keys of the stream and its pairs and triples, by key indexes. */
function streamGrams(runs) {
	const out = { stream: {}, pairs: {}, triples: {} };
	for (const run of runs)
		run.forEach((k, i) => {
			bump(out.stream, k);
			if (i >= 1) bump(out.pairs, [run[i - 1], k].join(' '));
			if (i >= 2) bump(out.triples, [run[i - 2], run[i - 1], k].join(' '));
		});
	return out;
}

/** Checks keyNgrams' output against the typist's presses, the counts times a factor. */
function assertKeyNgrams({ typed, board }, n, factor) {
	const grams = streamGrams(typed.runs);
	const times = (counts) =>
		Object.fromEntries(Object.entries(counts).map(([keys, count]) => [keys, count * factor]));
	assert.deepEqual(typist.decodeGrams(n.bigrams, 2, n.KEY_BASE), times(grams.pairs));
	assert.deepEqual(typist.decodeGrams(n.trigrams, 3, n.KEY_BASE), times(grams.triples));
	board.codes.forEach((code, k) => {
		assert.equal(n.presses[k], factor * (typed.presses[k] || 0), `${code} presses`);
		assert.equal(n.stream[k], factor * (grams.stream[k] || 0), `${code} stream`);
	});
	assert.equal(n.chars, factor * typed.chars);
	assert.equal(n.unsupported, factor * typed.unsupported[LACKED]);
	assert.equal(n.modifiers, factor * typed.counts.modifiers);
	assert.equal(n.dead, factor * typed.counts.dead);
}

// ===========================
// ======= 4/ The checks =====
// ===========================

const SEED = 20261224;
const HALF = 0.5;

for (const { keyboard, input, ways, out } of CASES) {
	const board = E.layoutKeyboard(input, keyboard);
	const text = randomText(ways, SEED);
	const typed = typist.typeText(text, ways, board);
	const events = typist.countEvents(typed, board, data.model, out);
	const expected = typist.expectedMeasures(typed, events, board, data);
	const whole = (name) => (OF_TRIPLES.has(name) ? events.counts.trigrams : events.counts.bigrams);
	const typing = { typed, events, expected, board, whole };
	const ngrams = E.ngramsFromText(text);
	const halved = scaled(ngrams, HALF);

	check(`${keyboard}: the text holds every event`, () => {
		const seen = [...BAD_PAIRS, ...BAD_TRIPLES, 'repeat', 'roll3_in', 'roll3_out', 'roll_mixed'];
		for (const name of seen) assert.ok(events.counts[name] > 0, `no ${name}`);
	});

	check(`${keyboard}: whole counts`, () => {
		const result = E.measure(input, ngrams, { keyboard });
		assertMeasures(typing, result, 1);
		assertWorstPairs(typing, result, ['sfb']);
		assert.equal('topGroups' in result, false);
	});

	check(`${keyboard}: whole counts with the key groups`, () => {
		const result = E.measure(input, ngrams, { keyboard, keyGroups: true });
		assertMeasures(typing, result, 1);
		assertWorstPairs(typing, result, BAD_PAIRS);
		assertTopGroups(typing, result.topGroups);
	});

	check(`${keyboard}: another run scale`, () => {
		const scale = { length_1: 1.5, length_2: 3, length_4: 7, length_6: 8.5, growth: 2.5 };
		const { metrics } = E.measure(input, ngrams, { keyboard, grades: { hand_run: scale } });
		const graded = { ...data.grades.hand_run, ...scale };
		assertNear(metrics.hand_run, typist.handRun(events.links, graded), 'hand_run');
	});

	// Halves are no whole numbers: the n-grams are walked one by one.
	check(`${keyboard}: halved counts`, () =>
		assertMeasures(typing, E.measure(input, halved, { keyboard }), HALF)
	);

	check(`${keyboard}: keyNgrams`, () => {
		assertKeyNgrams(typing, E.keyNgrams(input, ngrams, { keyboard }), 1);
		const n = E.keyNgrams(input, halved, { keyboard });
		assertKeyNgrams(typing, n, HALF);
		assert.equal(n.board.id, keyboard);
		assert.equal(n.layout.id, input.id);
		assert.deepEqual(n.best.get('a').keys, [board.index.get('KeyA')]);
	});
}
