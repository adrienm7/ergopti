// packages/analysis/analyzer/tests/common/unit/lib/analysis_measure_typist.cjs

/**
 * ==============================================================================
 * MODULE: A Plain Typist For The Layout Measures Tests
 * DESCRIPTION:
 * Types a text key by key on a layout whose characters each have one way, and
 * counts every event of the documented metric table by looking at the presses
 * in turn: the reference the engine's measures are compared with. Also holds
 * the small helpers the measure tests share.
 *
 * FEATURES & RATIONALE:
 * 1. Independent: the engine reads character tables and never sees a press;
 *    the typist sees the presses alone. The two share no code.
 * 2. The board's fingers, rows and positions are given (keyboard()'s, which
 *    other tests own); what is counted on them is worked out here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

// Two summation orders of the same counts agree to this relative gap.
const TOLERANCE = 1e-9;
const THUMB_ORDER = 4;
const PINKY = 0;
const RING = 1;
const MIDDLE = 2;
const INDEX = 3;
// middle > ring > index > pinky, by finger order (the scissors' definition).
const REACH_RANK = { [PINKY]: 0, [INDEX]: 1, [RING]: 2, [MIDDLE]: 3 };
const FINGER_TYPE = ['pinky', 'ring', 'middle', 'index', 'thumb'];
const GAP_NAME = { 1: 'adjacent', 2: 'one_apart', 3: 'index_pinky' };
// A longer run weighs nothing in a geometric series here.
const LONGEST_RUN = 4000;
const LAST_GRADED_RUN = 6;
// A skipgram's travel counts half of a same-finger bigram's.
const SKIPGRAM_SHARE = 0.5;

// =========================
// ======= 1/ Helpers ======
// =========================

/** Asserts that two values are alike, numbers to TOLERANCE. */
function assertNear(actual, expected, where) {
	if (typeof expected === 'number') {
		const gap = Math.abs(actual - expected);
		if (!(gap <= TOLERANCE * Math.max(1, Math.abs(expected))))
			assert.fail(`${where}: ${actual} != ${expected}`);
		return;
	}
	assert.deepEqual(Object.keys(actual).sort(), Object.keys(expected).sort(), `${where}: names`);
	for (const name of Object.keys(expected))
		assertNear(actual[name], expected[name], `${where}.${name}`);
}

/** A linear congruential generator, random(limit): the same draws at every run. */
function createRandom(seed) {
	let state = seed;
	return (limit) => {
		state = (Math.imul(state, 1103515245) + 12345) & 0x7fffffff;
		return Math.floor((state / 0x80000000) * limit);
	};
}

/**
 * A layout input.
 * @param {object} keys - Code → its base character or its four cells.
 * @param {object} [more] - Other fields of the input.
 * @returns {object} The input.
 */
function layoutOf(keys, more = {}) {
	const rows = {};
	for (const [code, cells] of Object.entries(keys))
		rows[code] = Array.isArray(cells) ? cells : [cells, null, null, null];
	return { id: 'made_up', rows, ...more };
}

/**
 * The key n-grams of a Map of codes (keyNgrams), each key n-gram's indexes
 * joined by a space.
 * @param {Map<number, number>} map - Code → count.
 * @param {number} size - How many keys a code holds.
 * @param {number} base - The codes' base (KEY_BASE).
 * @returns {object} Keys → count.
 */
function decodeGrams(map, size, base) {
	const out = {};
	for (const [code, count] of map) {
		const keys = [];
		for (let i = 0, rest = code; i < size; i++, rest = Math.floor(rest / base))
			keys.unshift(rest % base);
		out[keys.join(' ')] = count;
	}
	return out;
}

/** Adds to a counter object. */
const bump = (counts, name, n = 1) => {
	counts[name] = (counts[name] || 0) + n;
};

/** The sum of an object's numbers. */
const total = (counts) => Object.values(counts).reduce((sum, n) => sum + n, 0);

// =======================
// ======= 2/ Typing =====
// =======================

/**
 * Types a text: the runs of keys no line break or untyped character cuts, and
 * every press, the held modifiers included.
 * @param {string} text - The text, its lines apart by \n.
 * @param {Map<string, object>} ways - Character → {codes, shift, altgr, dead}.
 * @param {object} board - From keyboard().
 * @returns {object} runs, presses (key → n), chars, unsupported, counts.
 */
function typeText(text, ways, board) {
	const typed = { runs: [], presses: {}, chars: 0, unsupported: {}, counts: {} };
	const key = (code) => board.index.get(code);
	for (const line of text.split('\n')) {
		let run = [];
		typed.runs.push(run);
		for (const char of Array.from(line)) {
			const way = ways.get(char);
			if (!way) {
				bump(typed.unsupported, char);
				run = [];
				typed.runs.push(run);
				continue;
			}
			typed.chars++;
			const keys = way.codes.map(key);
			run.push(...keys);
			for (const k of keys) bump(typed.presses, k);
			const last = keys[keys.length - 1];
			// The other hand's pinky holds Shift; a thumb's key takes the left one.
			const leftFinger = board.hand[last] === 0 && board.order[last] !== THUMB_ORDER;
			if (way.shift) bump(typed.presses, key(leftFinger ? 'ShiftRight' : 'ShiftLeft'));
			if (way.altgr) bump(typed.presses, key('AltRight'));
			if (way.shift || way.altgr) bump(typed.counts, 'modifiers');
			if (way.altgr) bump(typed.counts, 'altgr');
			if (way.dead) bump(typed.counts, 'dead');
		}
	}
	return typed;
}

// =======================
// ======= 3/ Events =====
// =======================

/** Whether a key is a thumb's. */
const isThumb = (board, k) => board.order[k] === THUMB_ORDER;

/** The distance between two keys' centres in mm, times their finger's factor. */
function weighedTravel(board, model, a, b) {
	const units = Math.hypot(board.x[a] - board.x[b], board.y[a] - board.y[b]);
	return units * model.key_unit_mm * model.same_finger_factor[model.fingers[board.finger[a]]];
}

/** Counts one same-finger pair, by the rows it crosses, with its travel. */
function countSfb(seen, board, model, a, b) {
	const rows = Math.abs(board.row[a] - board.row[b]);
	seen.event('sfb', [a, b]);
	seen.event(`sfb:${['same_row', 'one_row', 'two_rows'][Math.min(rows, 2)]}`, [a, b]);
	seen.counts.sfbTravel += weighedTravel(board, model, a, b);
}

/** The events of two fingers of one hand: rows, scissors, stretch, pinky and ring. */
function countReach(seen, board, a, b) {
	const { order, row, lateral } = board;
	const rows = Math.abs(row[a] - row[b]);
	const gap = Math.abs(order[a] - order[b]);
	if (rows > 0) {
		seen.event('row_jump', [a, b]);
		seen.event(`row_jump:${GAP_NAME[gap]}_${rows === 1 ? 'one_row' : 'two_rows'}`, [a, b]);
	}
	if ([order[a], order[b]].sort().join() === `${PINKY},${RING}`) seen.event('pinky_ring', [a, b]);
	if (gap !== 1) return;
	const [longer, shorter] = REACH_RANK[order[a]] > REACH_RANK[order[b]] ? [a, b] : [b, a];
	const below = row[longer] - row[shorter];
	if (below === 1) seen.event('half_scissors', [a, b]);
	if (below >= 2) seen.event('scissors', [a, b]);
	if (lateral[a] || lateral[b]) seen.event('lsb', [a, b]);
}

/** Counts two consecutive presses. */
function countPair(seen, board, model, a, b) {
	const { finger, order, hand } = board;
	if (seen.out.has(a) || seen.out.has(b)) {
		// Two keys of one thumb are an SFB, the space's too.
		if (!isThumb(board, a) || finger[a] !== finger[b] || a === b) return;
		seen.counts.bigrams++;
		countSfb(seen, board, model, a, b);
		return;
	}
	seen.counts.bigrams++;
	if (a === b) seen.event('repeat', [a, b]);
	else if (finger[a] === finger[b]) countSfb(seen, board, model, a, b);
	else if (hand[a] !== hand[b]) seen.event('hand_change', [a, b]);
	else {
		seen.event(order[b] > order[a] ? 'roll_in' : 'roll_out', [a, b]);
		if (!isThumb(board, a) && !isThumb(board, b)) countReach(seen, board, a, b);
	}
}

/** Counts three consecutive presses. */
function countTriple(seen, board, model, keys) {
	const { finger, order, hand } = board;
	const [a, b, c] = keys;
	if (keys.some((k) => seen.out.has(k))) return;
	seen.counts.trigrams++;
	if (finger[a] === finger[c] && a !== c) {
		seen.event('sfs', [a, c]);
		seen.counts.sfsTravel += weighedTravel(board, model, a, c);
	}
	const changes = (hand[a] !== hand[b]) + (hand[b] !== hand[c]);
	const first = Math.sign(order[b] - order[a]);
	const second = Math.sign(order[c] - order[b]);
	if (finger[a] === finger[b] || finger[b] === finger[c]) seen.event('same_finger', keys);
	else if (changes === 2) seen.event('alternation', keys);
	else if (changes === 1) seen.event('roll_mixed', keys);
	else if (first === second) seen.event(first > 0 ? 'roll3_in' : 'roll3_out', keys);
	else {
		seen.event('redirect', keys);
		if (!keys.some((k) => order[k] === INDEX)) seen.event('redirect_bad', keys);
	}
}

/**
 * The links of the same-hand runs: fingers of one hand, ended by the space and
 * the thumbs. start: how often a triple that does not begin inside a run ends
 * inside one; carry: how often one that does carries on.
 */
function runLinks(runs, board) {
	const continues = (a, b) =>
		!isThumb(board, a) && !isThumb(board, b) && board.hand[a] === board.hand[b];
	const links = { pairs: 0, opened: 0, started: 0, going: 0, carried: 0 };
	for (const run of runs) {
		links.pairs += Math.max(0, run.length - 1);
		for (let i = 2; i < run.length; i++) {
			const inside = continues(run[i - 2], run[i - 1]);
			const goesOn = continues(run[i - 1], run[i]);
			bump(links, inside ? 'going' : 'opened');
			if (goesOn) bump(links, inside ? 'carried' : 'started');
		}
	}
	return {
		start: links.started / links.opened,
		carry: links.carried / links.going,
		keystrokes: links.pairs + 1
	};
}

/**
 * Counts every event of the metric table over the typed presses.
 * @param {object} typed - From typeText().
 * @param {object} board - From keyboard().
 * @param {object} model - The analysis model (distances, finger factors).
 * @param {string[]} outCodes - The keys no pair counts: the space's and AltGr.
 * @returns {object} counts (by event), perKey (event → key → how many events
 *   it is in), groups (event → sorted keys → count), links (runLinks).
 */
function countEvents(typed, board, model, outCodes) {
	const seen = {
		out: new Set(outCodes.map((code) => board.index.get(code))),
		counts: { bigrams: 0, trigrams: 0, sfbTravel: 0, sfsTravel: 0 },
		perKey: {},
		groups: {},
		event(name, keys) {
			bump(seen.counts, name);
			seen.perKey[name] = seen.perKey[name] || {};
			for (const k of keys) bump(seen.perKey[name], k);
			seen.groups[name] = seen.groups[name] || {};
			bump(seen.groups[name], [...keys].sort((x, y) => x - y).join());
		}
	};
	for (const run of typed.runs) {
		for (let i = 1; i < run.length; i++) countPair(seen, board, model, run[i - 1], run[i]);
		for (let i = 2; i < run.length; i++) countTriple(seen, board, model, run.slice(i - 2, i + 1));
	}
	return { ...seen, links: runLinks(typed.runs, board) };
}

// =========================
// ======= 4/ Measures =====
// =========================

/**
 * hand_run as its definition reads: the mean over the keystrokes of the
 * multiplier of the run each is in, less one, in %, run length by run length.
 */
function handRun({ start, carry }, scale) {
	const longest = scale[`length_${LAST_GRADED_RUN}`];
	let keystrokes = 1 - start;
	let weighted = (1 - start) * scale.length_1;
	let chance = start * (1 - carry);
	for (let length = 2; length <= LONGEST_RUN; length++) {
		const beyond = length - LAST_GRADED_RUN;
		const multiplier = beyond <= 0 ? scale[`length_${length}`] : longest + scale.growth * beyond;
		keystrokes += length * chance;
		weighted += length * chance * multiplier;
		chance *= carry;
	}
	return 100 * (weighted / keystrokes - 1);
}

const share = (part, whole) => (100 * (part || 0)) / whole;

/** The loads and rows: every measure read from the presses alone. */
function expectedPresses(typed, board, model) {
	const pressesOf = (keep) =>
		Object.entries(typed.presses).reduce((sum, [k, n]) => sum + (keep(Number(k)) ? n : 0), 0);
	const finger = (k) => !isThumb(board, k);
	const modifier = (k) => ['ShiftLeft', 'ShiftRight', 'AltRight'].includes(board.codes[k]);
	const typing = pressesOf((k) => finger(k) && !modifier(k));
	const onRow = (r) =>
		share(
			pressesOf((k) => finger(k) && !modifier(k) && board.relRow[k] === r),
			typing
		);
	const fingers = pressesOf(finger);
	const left = pressesOf((k) => finger(k) && board.hand[k] === 0);
	const byFinger = (value) => Object.fromEntries(model.fingers.map((id, f) => [id, value(f)]));
	const pressed = byFinger((f) => pressesOf((k) => board.finger[k] === f));
	const fingerDistance = byFinger(
		(f) =>
			Object.entries(typed.presses).reduce(
				(sum, [k, n]) => sum + (board.finger[k] === f ? n * board.reach[k] : 0),
				0
			) / typed.chars
	);
	const ideal = model.ideal_finger_load;
	const fingerShares = Object.fromEntries(
		Object.keys(ideal).map((id) => [id, share(pressed[id], fingers)])
	);
	const typeTravel = Object.fromEntries(FINGER_TYPE.map((type) => [type, 0]));
	model.fingers.forEach((id, f) => {
		typeTravel[FINGER_TYPE[Math.min(f, model.fingers.length - 1 - f)]] += fingerDistance[id];
	});
	const gaps = Object.entries(ideal).map(([id, load]) => Math.abs(fingerShares[id] - load));
	const outer = pressesOf((k) => finger(k) && board.outer[k]);
	return {
		metrics: {
			home_row: onRow(0),
			top_row: onRow(-1),
			bottom_row: onRow(1),
			number_row: onRow(-2),
			distance: total(fingerDistance),
			finger_imbalance: total(gaps) / 2,
			hand_imbalance: share(Math.abs(2 * left - fingers), fingers),
			pinky_load: share(pressed.lp + pressed.rp, fingers),
			outer_column: share(outer, fingers)
		},
		travel: typeTravel,
		shares: {
			fingers: byFinger((f) => share(pressed[model.fingers[f]], total(typed.presses))),
			fingerShares,
			idealLoad: ideal,
			fingerDistance,
			hands: { left: share(left, fingers), right: share(fingers - left, fingers) },
			rows: { number: onRow(-2), top: onRow(-1), home: onRow(0), bottom: onRow(1) }
		}
	};
}

const PAIR_METRICS = [
	'sfb',
	'repeat',
	'lsb',
	'scissors',
	'half_scissors',
	'pinky_ring',
	'row_jump',
	'roll_in',
	'roll_out',
	'hand_change'
];
const TRIPLE_METRICS = ['sfs', 'roll3_in', 'roll3_out', 'alternation', 'redirect', 'redirect_bad'];
const TRIPLE_CLASSES = [
	'roll3_in',
	'roll3_out',
	'alternation',
	'redirect',
	'roll_mixed',
	'same_finger'
];

/**
 * Every value the engine should give for typed presses and their events.
 * @param {object} typed - From typeText().
 * @param {object} events - From countEvents().
 * @param {object} board - From keyboard().
 * @param {object} data - The analysis data (model and grades).
 * @returns {{metrics: object, parts: object, shares: object}} Metric → value,
 *   the graded parts, and the other parts of the result by name.
 */
function expectedMeasures(typed, events, board, data) {
	const { counts, links } = events;
	const byName = (names, whole, prefix = '') =>
		Object.fromEntries(names.map((name) => [name, share(counts[prefix + name], whole)]));
	const presses = expectedPresses(typed, board, data.model);
	const untyped = total(typed.unsupported);
	const jumps = Object.values(GAP_NAME).flatMap((gap) => [`${gap}_one_row`, `${gap}_two_rows`]);
	return {
		metrics: {
			...byName(PAIR_METRICS, counts.bigrams),
			...byName(TRIPLE_METRICS, counts.trigrams),
			...presses.metrics,
			sfb_distance:
				share(counts.sfbTravel, counts.bigrams) +
				SKIPGRAM_SHARE * share(counts.sfsTravel, counts.trigrams),
			hand_run: handRun(links, data.grades.hand_run),
			modifier_usage: share(typed.counts.modifiers, typed.chars),
			altgr_usage: share(typed.counts.altgr, typed.chars),
			dead_key_usage: share(typed.counts.dead, typed.chars),
			context_key_usage: 0,
			unsupported: share(untyped, typed.chars + untyped)
		},
		parts: {
			sfb: byName(['same_row', 'one_row', 'two_rows'], counts.bigrams, 'sfb:'),
			row_jump: byName(jumps, counts.bigrams, 'row_jump:'),
			hand_run: links,
			distance: presses.travel
		},
		shares: { ...presses.shares, trigramClasses: byName(TRIPLE_CLASSES, counts.trigrams) }
	};
}

module.exports = {
	assertNear,
	createRandom,
	layoutOf,
	decodeGrams,
	bump,
	total,
	typeText,
	countEvents,
	handRun,
	expectedMeasures
};
