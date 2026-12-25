// packages/analysis/analyzer/tests/common/unit/lib/analysis_planner_reference.cjs

/**
 * ==============================================================================
 * MODULE: Reference Planner For The Analysis Tests
 * DESCRIPTION:
 * A second implementation of the choice between the ways a layout types a
 * character, written from the « Ways of typing » section of the layout
 * analysis document, with the small builders the planner's tests share. It
 * reads the board's published geometry and the ways typingPlan() lists; the
 * prices, the choice and the split of the n-grams are its own.
 *
 * FEATURES & RATIONALE:
 * 1. Plain on purpose: Maps of strings, one key pair and one key triple priced
 *    at a time, every way tried. It shares no shortcut with the engine.
 * 2. Weights a test chooses: engineOf() sets every weight to 0 but the given
 *    ones, so a cost is one number a test works out by hand.
 * ==============================================================================
 */

'use strict';

const { loadAnalysis } = require('./layout_analysis_modules.cjs');

const SEPARATOR = '|';
// The part of a same-finger travel a skipgram counts for.
const SKIPGRAM_TRAVEL = 0.5;
// The lateral keys the metrics table names (« lsb »).
const LATERAL = new Set(
	(
		'Digit5 KeyT KeyG KeyB Digit6 KeyY KeyH KeyN Backquote IntlBackslash Minus Equal ' +
		'BracketLeft BracketRight Quote Backslash'
	).split(' ')
);
const OUTER = new Set(['Equal', 'BracketRight', 'Backslash']);
// Finger length from the longest: middle, ring, index, pinky.
const LENGTH_RANK = { middle: 3, ring: 2, index: 1, pinky: 0 };
const TYPE_BY_ORDER = ['pinky', 'ring', 'middle', 'index', 'thumb'];
const SFB_ROWS = ['same_row', 'one_row', 'two_rows'];
const JUMP_FINGERS = [null, 'adjacent', 'one_apart', 'index_pinky'];
const JUMP_ROWS = [null, 'one_row', 'two_rows'];

const sum = (values) => Array.from(values).reduce((total, value) => total + value, 0);
const last = (list) => list[list.length - 1];

// ==========================
// ======= 1/ Builders ======
// ==========================

/**
 * An engine whose every weight is 0 but the given ones.
 * @param {object} weights - Metric → weight.
 * @param {function(object): void} [change] - Edits the data further.
 * @returns {object} The engine.
 */
function engineOf(weights, change) {
	return loadAnalysis({
		change(data) {
			for (const id of Object.keys(data.weights)) data.weights[id] = 0;
			Object.assign(data.weights, weights);
			if (change) change(data);
		}
	}).engine;
}

/** Makes every finger's travel weigh the same (an engineOf() change). */
function plainTravel(data) {
	for (const id of Object.keys(data.grades.distance)) data.grades.distance[id] = 1;
}

/** The four cells of a key with one filled (0 base, 1 Shift, 2 AltGr, 3 both). */
const at = (level, cell) => [0, 1, 2, 3].map((i) => (i === level ? cell : null));

/**
 * A layout from its keys.
 * @param {object} keys - Code → the base level's cell, or the key's cells.
 * @param {object} [more] - The layout's other fields (dead, context, magic).
 * @returns {object} The layout.
 */
function layoutOf(keys, more) {
	const rows = {};
	for (const [code, cell] of Object.entries(keys))
		rows[code] = Array.isArray(cell) ? cell : at(0, cell);
	return { id: 'planned', name: 'planned', rows, ...more };
}

// ============================
// ======= 2/ Reference =======
// ============================

/** The counts of a text's runs of `size` characters, by their characters. */
function countRuns(text, size) {
	const counts = new Map();
	for (const line of text.split('\n')) {
		const chars = Array.from(line);
		for (let i = 0; i + size <= chars.length; i++) {
			const run = chars.slice(i, i + size).join('');
			counts.set(run, (counts.get(run) || 0) + 1);
		}
	}
	return counts;
}

/** A text's n-grams, what stands around each pair, and N / B and N / T. */
function tablesOf(text) {
	const [one, two, three] = [1, 2, 3].map((size) => countRuns(text, size));
	const triples = Array.from(three, ([run, n]) => [...Array.from(run), n]);
	const before = new Map();
	const after = new Map();
	const note = (map, pair, char, n) => map.set(pair, (map.get(pair) || []).concat([[char, n]]));
	for (const [x, y, z, n] of triples) {
		note(before, y + z, x, n);
		note(after, x + y, z, n);
	}
	const per = (counts) => (counts.size > 0 ? sum(one.values()) / sum(counts.values()) : 0);
	return { one, two, triples, before, after, perPair: per(two), perTriple: per(three) };
}

/** What the prices read of a key. */
const describeKeys = (board, spaceCodes) =>
	board.codes.map((code, k) => ({
		k,
		code,
		finger: board.finger[k],
		hand: board.hand[k],
		order: board.order[k],
		type: TYPE_BY_ORDER[board.order[k]],
		row: board.row[k],
		thumb: TYPE_BY_ORDER[board.order[k]] === 'thumb',
		space: spaceCodes.has(code)
	}));

/** The points of two keys of one hand on two fingers, neither the space. */
function sameHandPoints(a, b, { weights: w, grades }) {
	const points = b.order > a.order ? -w.roll_in : -w.roll_out;
	if (a.thumb || b.thumb) return points;
	let cost = points;
	const types = [a.type, b.type];
	if (types.includes('pinky') && types.includes('ring')) cost += w.pinky_ring;
	const apart = Math.abs(a.order - b.order);
	const rows = Math.min(Math.abs(a.row - b.row), 2);
	if (rows > 0)
		cost += w.row_jump * grades.row_jump[JUMP_FINGERS[apart]] * grades.row_jump[JUMP_ROWS[rows]];
	if (apart !== 1) return cost;
	const [longer, shorter] = LENGTH_RANK[a.type] > LENGTH_RANK[b.type] ? [a, b] : [b, a];
	// Rows count downward from the number row.
	if (longer.row - shorter.row === 1) cost += w.half_scissors;
	if (longer.row - shorter.row >= 2) cost += w.scissors;
	if (LATERAL.has(a.code) || LATERAL.has(b.code)) cost += w.lsb;
	return cost;
}

/**
 * The documented price of a press, a key pair and a key triple.
 * @param {object} board - From typingPlan().
 * @param {object} data - The data the engine reads: weights, grades, model.
 * @param {Set<string>} spaceCodes - The codes that type the space.
 * @returns {{press: function, pair: function, triple: function, keys: object[]}}
 */
function keyPrices(board, data, spaceCodes) {
	const { weights: w, grades, model } = data;
	const keys = describeKeys(board, spaceCodes);
	const travel = (a, b) =>
		Math.hypot(board.x[a.k] - board.x[b.k], board.y[a.k] - board.y[b.k]) *
		model.key_unit_mm *
		model.same_finger_factor[model.fingers[a.finger]];
	const press = (k, held) => {
		const p = keys[k];
		let points = w.distance * grades.distance[p.type] * board.reach[k];
		if (p.thumb) return points;
		if (p.type === 'pinky') points += 100 * w.pinky_load;
		if (OUTER.has(p.code)) points += 100 * w.outer_column;
		if (!held && board.relRow[k] === 0) points -= 100 * w.home_row;
		return points;
	};
	const pair = (k1, k2) => {
		const [a, b] = [keys[k1], keys[k2]];
		if (k1 === k2) return 0;
		if (a.finger === b.finger && (a.thumb || !(a.space || b.space))) {
			const rows = SFB_ROWS[Math.min(Math.abs(a.row - b.row), 2)];
			return w.sfb * grades.sfb[rows] + w.sfb_distance * travel(a, b);
		}
		return a.space || b.space || a.hand !== b.hand ? 0 : sameHandPoints(a, b, data);
	};
	// Three fingers, neighbours all different: an alternation, a roll or a redirect.
	const threeFingers = (a, b, c) => {
		if (a.hand !== b.hand && b.hand !== c.hand)
			return grades.alternation.rewarded ? -w.alternation : 0;
		if (a.hand !== b.hand || b.hand !== c.hand) return 0;
		if (a.order < b.order && b.order < c.order) return -w.roll3_in;
		if (a.order > b.order && b.order > c.order) return -w.roll3_out;
		const index = [a, b, c].some((p) => p.type === 'index');
		return w.redirect + (index ? 0 : w.redirect_bad);
	};
	const triple = (k1, k2, k3) => {
		const [a, b, c] = [keys[k1], keys[k2], keys[k3]];
		if (a.space || b.space || c.space) return 0;
		let points = 0;
		if (a.finger === c.finger && k1 !== k3)
			points += w.sfs + SKIPGRAM_TRAVEL * w.sfb_distance * travel(a, c);
		if (a.finger === b.finger || b.finger === c.finger) return points;
		return points + threeFingers(a, b, c);
	};
	return { press, pair, triple, keys };
}

/** The key held for Shift when key k is typed: the other hand's. */
const shiftKey = (board, { keys }, k) =>
	keys[k].hand === 0 && !keys[k].thumb
		? board.modifiers.shiftForLeft
		: board.modifiers.shiftForRight;

/** The key triples over the boundary of two ways. */
function boundaryTriples(a, b) {
	const keys = a.keys.slice(-2).concat(b.keys.slice(0, 2));
	const border = Math.min(2, a.keys.length);
	const out = [];
	for (let i = 0; i + 2 < keys.length; i++)
		if (i < border && i + 2 >= border) out.push(keys.slice(i, i + 3));
	return out;
}

/** The cost of a way by itself, of two in a row and over a single key. */
function wayPrices(board, prices, { perPair, perTriple }) {
	const { press } = prices;
	const pair = (...keys) => 100 * perPair * prices.pair(...keys);
	const triple = (...keys) => 100 * perTriple * prices.triple(...keys);
	return {
		own(way, access) {
			let cost = sum(way.keys.map((k) => press(k, false)));
			if (way.shift > 0) cost += way.shift * press(shiftKey(board, prices, last(way.keys)), true);
			cost += way.altgr * press(board.modifiers.altgr, true);
			if (way.shift + way.altgr > 0) cost += 100 * access.modifier_usage;
			if (way.altgr > 0) cost += 100 * access.altgr_usage;
			if (way.dead) cost += 100 * access.dead_key_usage;
			for (let i = 1; i < way.keys.length; i++) cost += pair(way.keys[i - 1], way.keys[i]);
			for (let i = 2; i < way.keys.length; i++) cost += triple(...way.keys.slice(i - 2, i + 1));
			return cost;
		},
		across: (a, b) =>
			pair(last(a.keys), b.keys[0]) + sum(boundaryTriples(a, b).map((keys) => triple(...keys))),
		over: (a, b, c) => (b.keys.length === 1 ? triple(last(a.keys), b.keys[0], c.keys[0]) : 0)
	};
}

/** The cost of each way of a character between two others, and the least. */
function choicesOf(ways, { own, across, over }, { two, before, after }) {
	const cheapest = (char) => (char !== null && ways.has(char) ? ways.get(char)[0] : null);
	const costs = (a, b, c, access) => {
		const [wa, wc] = [cheapest(a), cheapest(c)];
		return ways.get(b).map((way) => {
			let cost = own(way, access);
			if (wa) cost += across(wa, way);
			if (wc) cost += across(way, wc);
			if (wa && wc) cost += over(wa, way, wc);
			for (const [x, n] of (wa && before.get(a + b)) || [])
				if (cheapest(x)) cost += (n / two.get(a + b)) * over(cheapest(x), wa, way);
			for (const [z, n] of (wc && after.get(b + c)) || [])
				if (cheapest(z)) cost += (n / two.get(b + c)) * over(way, wc, cheapest(z));
			return cost;
		});
	};
	const choose = (a, b, c, access) => {
		const list = costs(a, b, c, access);
		return list.indexOf(Math.min(...list));
	};
	return { costs, choose };
}

/** How often each way types a character: in a pair, and over the whole text. */
function usesOf(ways, tables, choose) {
	const { one, two, triples, before, after } = tables;
	const memo = new Map();
	const chosen = (a, b, c) => {
		const id = JSON.stringify([a, b, c]);
		if (!memo.has(id)) memo.set(id, choose(a, b, c));
		return memo.get(id);
	};
	const zeros = (char) => ways.get(char).map(() => 0);
	/** Of the second (or first) character of a pair; edge: its way at a line's end. */
	const inPair = (run, second) => {
		const [a, b] = Array.from(run);
		const counts = zeros(second ? b : a);
		let rest = two.get(run);
		for (const [other, n] of (second ? after : before).get(run) || []) {
			counts[second ? chosen(a, b, other) : chosen(other, a, b)] += n;
			rest -= n;
		}
		const edge = second ? chosen(a, b, null) : chosen(null, a, b);
		if (rest > 0) counts[edge] += rest;
		return { counts, edge, rest: Math.max(0, rest) };
	};
	const overall = (char) => {
		const counts = zeros(char);
		let rest = one.get(char);
		const use = (way, n) => {
			counts[way] += n;
			rest -= n;
		};
		for (const [x, y, z, n] of triples) if (y === char) use(chosen(x, y, z), n);
		for (const run of two.keys())
			[false, true].forEach((second) => {
				if (Array.from(run)[second ? 1 : 0] !== char) return;
				const found = inPair(run, second);
				use(found.edge, found.rest);
			});
		if (rest > 0) counts[chosen(null, char, null)] += rest;
		return counts;
	};
	return { chosen, inPair, overall };
}

/** The key stream of a text's n-grams, each split over the ways used. */
function streamOf(board, prices, ways, tables, choose) {
	const { chosen, inPair, overall } = usesOf(ways, tables, choose);
	const out = { presses: new Map(), bigrams: new Map(), trigrams: new Map() };
	const add = (map, keys, n) => {
		if (!(n > 0)) return;
		const id = keys.join(SEPARATOR);
		map.set(id, (map.get(id) || 0) + n);
	};
	const typed = (...chars) => chars.every((char) => ways.has(char));
	const shares = (char, run, second) => {
		if (ways.get(char).length === 1) return [1];
		const { counts } = inPair(run, second);
		return counts.map((n) => n / sum(counts));
	};
	for (const char of tables.one.keys()) {
		if (!typed(char)) continue;
		const counts = overall(char);
		ways.get(char).forEach((way, i) => {
			for (const k of way.keys) add(out.presses, [k], counts[i]);
			add(out.presses, [shiftKey(board, prices, last(way.keys))], way.shift * counts[i]);
			add(out.presses, [board.modifiers.altgr], way.altgr * counts[i]);
			for (let j = 1; j < way.keys.length; j++)
				add(out.bigrams, way.keys.slice(j - 1, j + 1), counts[i]);
			for (let j = 2; j < way.keys.length; j++)
				add(out.trigrams, way.keys.slice(j - 2, j + 1), counts[i]);
		});
	}
	for (const [run, n] of tables.two) {
		const [a, b] = Array.from(run);
		if (!typed(a, b)) continue;
		shares(a, run, false).forEach((sa, i) =>
			shares(b, run, true).forEach((sb, j) => {
				const [wa, wb] = [ways.get(a)[i], ways.get(b)[j]];
				add(out.bigrams, [last(wa.keys), wb.keys[0]], n * sa * sb);
				for (const keys of boundaryTriples(wa, wb)) add(out.trigrams, keys, n * sa * sb);
			})
		);
	}
	for (const [a, b, c, n] of tables.triples) {
		if (!typed(a, b, c)) continue;
		const middle = ways.get(b)[chosen(a, b, c)];
		if (middle.keys.length !== 1) continue;
		shares(a, a + b, false).forEach((sa, i) =>
			shares(c, b + c, true).forEach((sc, j) => {
				const keys = [last(ways.get(a)[i].keys), middle.keys[0], ways.get(c)[j].keys[0]];
				add(out.trigrams, keys, n * sa * sc);
			})
		);
	}
	return out;
}

/**
 * The documented model of one layout on one text.
 * @param {object} plan - typingPlan()'s: its board and the ways it lists.
 * @param {string} text - The text typed.
 * @param {Set<string>} spaceCodes - The codes that type the space.
 * @param {object} data - The data the engine reads.
 * @returns {{costs: function, choose: function, stream: function, several:
 *   string[]}} costs and choose take (before, char, after, access weights);
 *   stream takes the access weights; several: the characters with a choice.
 */
function referencePlan({ board, ways }, text, spaceCodes, data) {
	const tables = tablesOf(text);
	const prices = keyPrices(board, data, spaceCodes);
	const { costs, choose } = choicesOf(ways, wayPrices(board, prices, tables), tables);
	return {
		costs,
		choose,
		stream: (access) => streamOf(board, prices, ways, tables, (a, b, c) => choose(a, b, c, access)),
		several: Array.from(ways.keys()).filter((char) => ways.get(char).length > 1)
	};
}

module.exports = { SEPARATOR, engineOf, plainTravel, at, layoutOf, referencePlan };
