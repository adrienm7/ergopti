// tools/test/analyzer-formats/best_swaps.ranking.test.cjs

/**
 * ==============================================================================
 * MODULE: Best Swaps Ranking Tests
 * DESCRIPTION:
 * What board/best_swaps.js promises before anything is drawn: which swaps and
 * three-key cycles of a layout it ranks, in what order and with what gain, and
 * the layout a move gives.
 *
 * FEATURES & RATIONALE:
 * 1. A fake optimiser with the real one's shape sets every gain by hand, so
 *    bounds, ties and orientations are exact.
 * 2. One run over the real engine and optimiser holds the moves it asks for.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const swapsModule = () => load('board/best_swaps.js', 'LAYOUT_ANALYSIS_SWAPS', {});

/**
 * A fake LAYOUT_OPTIMIZER over one key per character, unit i being chars[i] on
 * the slot slotOfUnit(i). gainOf receives the move as « a>b,b>a » (a now on b's
 * key), characters in the alphabet's order.
 */
function fakeOptimizer({ chars, gainOf, movable, allowed, kinds = {}, slotKinds = {} }) {
	const n = chars.length;
	// Reversed on purpose: a slot index is not its unit's index.
	const slotOfUnit = (u) => n - 1 - u;
	const slots = [];
	const start = [];
	for (let u = 0; u < n; u++) {
		const s = slotOfUnit(u);
		slots[s] = { kind: slotKinds[u] || 'key', code: `Key${String(u).padStart(2, '0')}` };
		start[s] = u;
	}
	const units = chars.map((c, u) => ({
		cells: [c, c === null ? '!' : c.toUpperCase()],
		kind: kinds[u] || 'letter'
	}));
	const log = { problems: [], scored: [], accepted: [] };
	const rowsOf = () => {
		const rows = {};
		for (let u = 0; u < n; u++)
			rows[slots[slotOfUnit(u)].code] = [...units[u].cells, `altgr${u}`, `shiftaltgr${u}`];
		return rows;
	};
	const before = rowsOf();
	const optimizer = {
		problem(engine, layout, options) {
			log.problems.push({ engine, layout, options: { ...options } });
			return { units, slots, start, movable: movable || units.map((_, u) => u) };
		},
		layoutOf: (p, assignment, identity) => ({ ...identity, rows: rowsOf() }),
		incrementalObjective(engine, tables, analysis) {
			log.objective = { engine, tables, analysis };
			const objective = (layout) => {
				log.scored.push(layout);
				const moves = Object.keys(before)
					.filter((code) => layout.rows[code][0] !== before[code][0])
					.map((code) => {
						const onto = before[code][0];
						return `${layout.rows[code][0]}>${onto}`;
					})
					.sort();
				return 100 + (moves.length ? gainOf(moves.join(',')) : 0);
			};
			objective.accept = (layout) => log.accepted.push(layout);
			return objective;
		},
		allowed: (p, u, s) => (allowed ? allowed(u, s, slotOfUnit) : true)
	};
	return { optimizer, log };
}

const codeOf = (u) => `Key${String(u).padStart(2, '0')}`;
const letters = (count) => Array.from('abcdefghijklmnopqrstuvwxyz').slice(0, count);
const rank = (spec, layout = { id: 'mine', name: 'Mine' }) => {
	const fake = fakeOptimizer(spec);
	const ranking = swapsModule().createRanking(
		fake.optimizer,
		'engine',
		layout,
		'tables',
		'options'
	);
	return { ...fake, ranking };
};
const drain = (phase) => {
	while (phase.step(3));
	return phase;
};
const shown = (moves) => moves.map((m) => m.chars.join(''));

/** The list limits, and the layout a move gives. */
function assertConstantsAndMove(swaps) {
	assert.equal(swaps.LIMIT, 10);
	assert.equal(swaps.CYCLE_KEYS, 15);
	assert.equal(swaps.CYCLE_LIMIT, 10);
	assert.equal(swaps.MIN_GAIN, 0.005);

	// ==================================
	// ======= 1/ A move's layout =======
	// ==================================

	const layout = {
		id: 'l',
		rows: {
			KeyA: ['a', 'A', 'a3', 'a4'],
			KeyB: ['b', 'B', 'b3'],
			KeyC: ['c', 'C'],
			KeyD: ['d', 'D']
		}
	};
	const copy = JSON.parse(JSON.stringify(layout));
	// Base and Shift go to the next key, the last to the first; other levels stay.
	assert.deepStrictEqual(swaps.applyMove(layout, ['KeyA', 'KeyB', 'KeyC']), {
		id: 'l',
		rows: {
			KeyA: ['c', 'C', 'a3', 'a4'],
			KeyB: ['a', 'A', 'b3'],
			KeyC: ['b', 'B'],
			KeyD: ['d', 'D']
		}
	});
	assert.deepStrictEqual(swaps.applyMove(layout, ['KeyA', 'KeyB']).rows.KeyA, [
		'b',
		'B',
		'a3',
		'a4'
	]);
	assert.deepStrictEqual(layout, copy, 'the layout given is left alone');
}

/** Swaps scored in slices and ranked by gain. */
function assertSwapRanking() {
	// ==========================
	// ======= 2/ Swaps =========
	// ==========================

	const gains = {
		'a>b,b>a': 0.006,
		'a>c,c>a': 0.0049,
		'a>d,d>a': -1,
		'b>c,c>b': 2,
		'b>d,d>b': 3,
		'c>d,d>c': 2
	};
	const four = rank({ chars: letters(4), gainOf: (move) => gains[move] });
	assert.deepStrictEqual(four.log.problems, [
		{ engine: 'engine', layout: { id: 'mine', name: 'Mine' }, options: { movePunctuation: true } }
	]);
	assert.deepStrictEqual(four.log.objective, {
		engine: 'engine',
		tables: 'tables',
		analysis: 'options'
	});
	// The incremental scoring starts from the edited layout, under its identity.
	assert.equal(four.log.accepted.length, 1);
	assert.equal(four.log.accepted[0], four.log.scored[0]);
	assert.equal(four.log.scored[0].id, 'mine');
	assert.equal(four.log.scored[0].name, 'Mine');
	assert.equal(four.ranking.score, 100);
	assert.equal(four.ranking.total, 6);
	assert.equal(four.ranking.done(), 0);
	assert.deepStrictEqual(four.ranking.best(), []);
	assert.throws(() => four.ranking.cycles(), /layout_analysis: .*not all scored/);
	// Slices: count swaps at a time, saying whether any is left.
	assert.equal(four.ranking.step(4), true);
	assert.equal(four.ranking.done(), 4);
	assert.equal(four.log.scored.length, 5);
	assert.throws(() => four.ranking.cycles(), /not all scored/);
	assert.equal(four.ranking.step(4), false);
	assert.equal(four.ranking.done(), 6);
	assert.equal(four.ranking.step(4), false);
	assert.equal(four.log.scored.length, 7);
	// Only gains of at least MIN_GAIN, best first, equal gains by their keys.
	const best = four.ranking.best();
	assert.deepStrictEqual(shown(best), ['bd', 'bc', 'cd', 'ab']);
	assert.deepStrictEqual(best[0].codes, [codeOf(1), codeOf(3)]);
	assert.ok(Math.abs(best[0].gain - 3) < 1e-9);
	assert.deepStrictEqual(shown(four.ranking.best(2)), ['bd', 'bc']);
	four.ranking.cycles();
}

/** The smallest gain, ties, the cut and the keys never swapped. */
function assertSwapBounds(swaps) {
	// A gain of exactly the smallest one worth listing is listed.
	const fake = fakeOptimizer({ chars: letters(2), gainOf: () => 0 });
	fake.optimizer.incrementalObjective = () => {
		const objective = (candidate) => (candidate.rows[codeOf(0)][0] === 'a' ? 0 : 0.005);
		objective.accept = () => {};
		return objective;
	};
	const bound = swaps.createRanking(fake.optimizer, 'engine', {}, 'tables', {});
	bound.step(1);
	assert.deepStrictEqual(shown(bound.best()), ['ab']);

	// Ties in every generation order come out by their keys.
	const tied = drain(rank({ chars: letters(4), gainOf: () => 1 }).ranking);
	assert.deepStrictEqual(shown(tied.best()), ['ab', 'ac', 'ad', 'bc', 'bd', 'cd']);
	const backwards = drain(
		rank({ chars: letters(4), gainOf: () => 1, movable: [3, 2, 1, 0] }).ranking
	);
	assert.deepStrictEqual(
		backwards.best().map((m) => m.codes.join()),
		[
			[1, 0],
			[2, 0],
			[2, 1],
			[3, 0],
			[3, 1],
			[3, 2]
		].map((pair) => pair.map(codeOf).join())
	);

	// The list is cut at ten.
	const many = drain(rank({ chars: letters(6), gainOf: () => 1 }).ranking);
	assert.equal(many.total, 15);
	assert.equal(many.best().length, 10);

	// Empty keys, places other than a key and forbidden trades are never swapped;
	// a trade is checked both ways.
	const limited = rank({
		chars: letters(6),
		gainOf: () => 1,
		kinds: { 4: 'empty' },
		slotKinds: { 5: 'altgr' },
		// a may not go to b's key, c may not receive anything on d's side.
		allowed: (u, s, slotOfUnit) =>
			!(u === 0 && s === slotOfUnit(1)) && !(u === 3 && s === slotOfUnit(2))
	});
	assert.equal(limited.ranking.total, 4);
	drain(limited.ranking);
	assert.deepStrictEqual(shown(limited.ranking.best()).sort(), ['ac', 'ad', 'bc', 'bd']);
}

/** Cycles of three keys, both ways round, and the forbidden ones. */
function assertCycleRanking() {
	// ===========================
	// ======= 3/ Cycles =========
	// ===========================

	const cycleGains = {
		'a>b,b>c,c>a': 0.006,
		'a>c,b>a,c>b': 4,
		'a>b,b>d,d>a': 0.0049,
		'a>d,b>a,d>b': 4,
		'a>c,c>d,d>a': -2,
		'a>d,c>a,d>c': 1,
		'b>c,c>d,d>b': 7,
		'b>d,c>b,d>c': 0.004
	};
	const loop = drain(
		rank({
			chars: letters(4),
			gainOf: (move) => cycleGains[move] ?? -1
		}).ranking
	).cycles();
	assert.equal(loop.total, 8);
	assert.equal(loop.done(), 0);
	assert.deepStrictEqual(loop.best(), []);
	assert.equal(loop.step(5), true);
	assert.equal(loop.done(), 5);
	assert.equal(loop.step(5), false);
	assert.equal(loop.done(), 8);
	assert.equal(loop.step(5), false);
	// codes[0]'s characters go to codes[1]: both ways round each trio, gains only.
	assert.deepStrictEqual(shown(loop.best()), ['bcd', 'acb', 'adb', 'adc', 'abc']);
	assert.deepStrictEqual(loop.best()[1].codes, [codeOf(0), codeOf(2), codeOf(1)]);
	assert.deepStrictEqual(shown(loop.best(1)), ['bcd']);

	// A cycle every key of which may not reach the next one's key is not tried.
	const barred = drain(
		rank({
			chars: letters(3),
			gainOf: () => 1,
			// c may not go to a's key: only the way round that avoids it remains.
			allowed: (u, s, slotOfUnit) => !(u === 2 && s === slotOfUnit(0))
		}).ranking
	).cycles();
	assert.equal(barred.total, 1);
	drain(barred);
	assert.deepStrictEqual(shown(barred.best()), ['acb']);
}

/** The cut and the smallest gain of the cycle list. */
function assertCycleBounds(swaps) {
	// Cut at ten, gains of exactly MIN_GAIN kept.
	const wide = drain(rank({ chars: letters(5), gainOf: () => 1 }).ranking).cycles();
	assert.equal(wide.total, 20);
	assert.equal(drain(wide).best().length, 10);
	const exact = fakeOptimizer({ chars: letters(3), gainOf: () => 0 });
	exact.optimizer.incrementalObjective = () => {
		let first = true;
		const objective = () => {
			const value = first ? 0 : 0.005;
			first = false;
			return value;
		};
		objective.accept = () => {};
		return objective;
	};
	const edge = drain(swaps.createRanking(exact.optimizer, 'engine', {}, 'tables', {})).cycles();
	drain(edge);
	assert.equal(edge.best().length, 2);
}

/** Which keys the cycles are drawn from. */
function assertCycledKeys() {
	// The keys cycled: the fifteen whose best swap gains the most (gaining or
	// not), ties to the first ones, taken in the layout's order.
	const chars = letters(18);
	// Each letter's best swap: q and r the highest, then p; a to o tie below,
	// so o, the last of them, is left out along with two others.
	const worth = (c) => ({ r: 30, q: 20, p: 10 })[c] ?? (c === 'a' ? -0.5 : -1);
	const keyed = rank({
		chars,
		gainOf: (move) => {
			const moved = move.split(',').map((m) => m[0]);
			return Math.min(...moved.map(worth));
		},
		movable: chars.map((_, u) => (u + 5) % chars.length)
	});
	const cycles = drain(keyed.ranking).cycles();
	assert.equal(cycles.total, 2 * 455);
	keyed.log.scored.length = 0;
	/** The characters the cycles move, the keys they were drawn from. */
	const cycledKeys = (fake, phase, among) => {
		fake.log.scored.length = 0;
		drain(phase);
		const used = new Set();
		for (const candidate of fake.log.scored)
			among.forEach((c, u) => {
				if (candidate.rows[codeOf(u)][0] !== c) used.add(c);
			});
		return [...used].sort().join('');
	};
	assert.equal(cycledKeys(keyed, cycles, chars), 'abcdefghijklpqr');
	// The first trio tried holds the first three keys of the layout, in order.
	const first = keyed.log.scored[0];
	assert.deepStrictEqual(
		[0, 1, 2].map((u) => first.rows[codeOf(u)][0]),
		['c', 'a', 'b']
	);
	// A best swap counts even when a later, worse one is scored after it, both
	// for a key's first place in a swap and its second.
	for (const great of ['a>b,b>a', 'n>o,o>n']) {
		const sixteen = letters(16);
		const late = rank({
			chars: sixteen,
			gainOf: (move) => {
				if (move === great) return 50;
				return move.includes(great[0]) || move.includes(great[2]) ? -90 : -1;
			}
		});
		const kept = cycledKeys(late, drain(late.ranking).cycles(), sixteen);
		assert.equal(kept.length, 15);
		assert.ok(kept.includes(great[0]) && kept.includes(great[2]), `${great} is kept: ${kept}`);
	}
}

/** The moves asked of the real engine and optimiser. */
function assertRealOptimizer(swaps) {
	// =======================================
	// ======= 4/ The real optimiser =========
	// =======================================

	const data = load('_generated/analysis_data.js', 'LAYOUT_ANALYSIS_DATA', {});
	const engine = load('analysis_engine.js', 'LAYOUT_ANALYSIS', {
		LAYOUT_ANALYSIS_DATA: data
	});
	const optimizer = load('../layout_optimizer/optimizer_core.js', 'LAYOUT_OPTIMIZER', {});
	const real = swaps.createRanking(
		optimizer,
		engine,
		{
			id: 'toy',
			name: 'Toy',
			rows: {
				KeyF: ['a', 'A', null, null],
				KeyR: ['b', 'B', null, null],
				KeyJ: [',', ';', null, null],
				KeyU: ['1', '!', null, null],
				Space: [' ', ' ', null, null]
			}
		},
		engine.prepareNgrams(engine.ngramsFromText('ab,ab,ab')),
		{ format: 'tkl' }
	);
	// Two letters and the comma: punctuation moves, the digit and Space stay.
	assert.equal(real.total, 3);
}

module.exports = async () => {
	const swaps = swapsModule();
	assertConstantsAndMove(swaps);
	assertSwapRanking();
	assertSwapBounds(swaps);
	assertCycleRanking();
	assertCycleBounds(swaps);
	assertCycledKeys();
	assertRealOptimizer(swaps);
};
