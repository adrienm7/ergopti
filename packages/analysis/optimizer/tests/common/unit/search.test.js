// packages/analysis/optimizer/tests/common/unit/search.test.js

/**
 * ==============================================================================
 * MODULE: Optimizer Search Tests
 * DESCRIPTION:
 * What a problem and a search promise beyond the runs the layout optimizer's
 * search gate pins, on the real engine: the places
 * and pins of unusual layouts, what each method may not do from one trial to
 * the next, and the clock and restarts of a split run.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { openPage, plain } = require('../../web/unit/support/optimizer_page.js');

const { E, O } = openPage({ mount: false });

/** A layout of a few keys: code → its base character (Shift gives its capital). */
const layout = (keys) => ({
	id: 'small',
	rows: Object.fromEntries(
		Object.entries(keys).map(([code, char]) => [code, [char, char.toUpperCase(), null, null]])
	)
});
const TWO = layout({ KeyF: 'a', KeyJ: 'b' });
const THREE = layout({ KeyF: 'a', KeyJ: 'b', KeyK: 'c' });

/** The refusal of a problem: its code, values and message. */
function refusal(start, options) {
	try {
		O.problem(E, start, options);
	} catch ({ code, values, message }) {
		return { code, values: plain(values), message };
	}
	return null;
}

/** The base characters of a layout, key by key. */
const typed = ({ rows }) =>
	Object.fromEntries(Object.entries(rows).map(([code, row]) => [code, row[0]]));

/**
 * An objective that scores a layout by its base characters in key order, and
 * notes each layout the search stands on.
 */
function objective(score) {
	const stood = [];
	const read = (scored) => Object.values(typed(scored)).join('');
	return Object.assign((scored) => score(read(scored)), {
		stood,
		accept: (scored) => stood.push(read(scored))
	});
}

// ============================
// ======= 1/ Problem =========
// ============================

test('a mod-tap thumb key takes part only when the start types on it', () => {
	const [code] = E.modTapThumbKeys();
	const places = (start) => {
		const p = O.problem(E, start, { thumbKeys: 'ergodox' });
		return p.movable.map((unit) => p.slots[p.start.indexOf(unit)].code);
	};
	assert.ok(!places(TWO).includes(code));
	const empty = { id: 'small', rows: { ...TWO.rows, [code]: [null, null, null, null] } };
	assert.ok(!places(empty).includes(code), 'a key that types nothing');
	assert.ok(places(layout({ KeyF: 'a', KeyJ: 'b', [code]: 'c' })).includes(code));
});

test('a letter the layout or QWERTY lacks cannot be pinned, and the refusal names it', () => {
	const start = layout({ KeyQ: 'é', KeyF: 'a' });
	const refused = (letter) => ({
		code: 'pin_missing',
		values: { letter },
		message: `layout_optimizer: ${letter} cannot be pinned`
	});
	assert.deepEqual(refusal(start, { qwertyPins: ['q'] }), refused('q'), 'not on the layout');
	assert.deepEqual(refusal(start, { qwertyPins: ['é'] }), refused('é'), 'not on QWERTY');
});

test('a zone may name keys the layout lacks: the first it can use is taken', () => {
	const p = O.problem(E, THREE, { zones: { a: ['KeyZ', 'KeyK'] } });
	assert.deepEqual(typed(O.layoutOf(p, p.start)), { KeyF: 'c', KeyJ: 'b', KeyK: 'a' });
	assert.equal(refusal(THREE, { zones: { a: ['KeyZ'] } }).code, 'zone_unreachable');
});

test('a zone passes over a key whose character is fixed', () => {
	const p = O.problem(E, THREE, { pinnedCodes: ['KeyJ'], zones: { a: ['KeyJ', 'KeyK'] } });
	assert.deepEqual(typed(O.layoutOf(p, p.start)), { KeyF: 'c', KeyJ: 'b', KeyK: 'a' });
});

// ============================
// ======= 2/ Methods =========
// ============================

test('a search with no change weight and no limit follows no change', () => {
	const never = () => {
		throw new Error('the change was followed');
	};
	const search = O.createSearch(O.problem(E, THREE), {
		objective: objective(() => 0),
		iterations: 5,
		changeCost: { moved: never, tracker: never, share: never }
	});
	assert.equal(search.step(100).done, true);
});

test('the genetic method takes each arrangement in once, its start included', () => {
	for (let seed = 1; seed <= 5; seed++) {
		const scored = objective(() => 0);
		O.run(O.problem(E, TWO), { objective: scored, method: 'genetic', seed, iterations: 30 });
		assert.deepEqual(scored.stood, ['ab', 'ba']);
	}
});

test('a gain no larger than the rounding error is no gain to a climb', () => {
	// « acb » is 1e-9 better than the start; the climb must be kicked, not take it.
	const next = new Set();
	for (let seed = 1; seed <= 12; seed++) {
		const scored = objective((text) => ({ abc: 0, acb: 1e-9 })[text] ?? -1);
		const p = O.problem(E, THREE);
		O.run(p, { objective: scored, method: 'hill_climbing', seed, iterations: 3 });
		assert.equal(scored.stood.length, 2);
		next.add(scored.stood[1]);
	}
	assert.ok(next.size > 1, `the kicks lead to ${[...next]}`);
});

test('a tabu move holds its two characters for a quarter of the movable ones', () => {
	const codes = E.libraryLayouts().find(({ id }) => id === 'qwerty').rows;
	const letters = Array.from('abcdefghijklmnopqrstuvwx');
	const keys = Object.keys(codes).filter((code) => /^Key/.test(code));
	const start = layout(Object.fromEntries(letters.map((char, i) => [keys[i], char])));
	// 24 letters: held for 6 moves. Every arrangement is worse than the start and
	// no two score alike, so no move is allowed for beating the best.
	const scored = objective((text) => {
		let hash = 7;
		for (const char of text) hash = (hash * 31 + char.codePointAt(0)) % 1_000_003;
		return text === letters.join('') ? 1 : -hash;
	});
	const p = O.problem(E, start);
	assert.equal(p.movable.length, 24);
	const search = O.createSearch(p, {
		objective: scored,
		method: 'tabu',
		seed: 5,
		iterations: 2400
	});
	const lastMove = new Map();
	const rests = [];
	let before = letters.join('');
	// A move is drawn from 24 trials; one whose candidates were all held moves nothing.
	for (let move = 1; move <= 100; move++) {
		search.step(24);
		const now = scored.stood.at(-1);
		for (const char of letters)
			if (before.indexOf(char) !== now.indexOf(char)) {
				if (lastMove.has(char)) rests.push(move - lastMove.get(char));
				lastMove.set(char, move);
			}
		before = now;
	}
	assert.equal(Math.min(...rests), 7, 'free again on the seventh move, not before');
});

/** How many trades of two characters lead from one text to another. */
function tradesBetween(from, to) {
	const seen = new Set();
	let cycles = 0;
	for (const start of from) {
		if (!seen.has(start)) cycles += 1;
		for (let char = start; !seen.has(char); char = to[from.indexOf(char)]) seen.add(char);
	}
	return from.length - cycles;
}

test('a climb that ends is kicked from the best optimum so far, not from the last', () => {
	const letters = 'abcdefghijkl';
	const keys = Object.keys(E.libraryLayouts().find(({ id }) => id === 'qwerty').rows)
		.filter((code) => /^Key/.test(code))
		.slice(0, letters.length);
	const score = (text) =>
		Array.from(text).reduce(
			(sum, char, i) => sum + ((char.codePointAt(0) * (i + 3) * 37) % 101),
			0
		);
	const scored = objective(score);
	const start = layout(Object.fromEntries(keys.map((code, i) => [code, letters[i]])));
	O.run(O.problem(E, start), {
		objective: scored,
		method: 'hill_climbing',
		seed: 2,
		iterations: 6000
	});
	let best = null;
	let fromAnEarlierOne = 0;
	for (let i = 1; i < scored.stood.length; i++) {
		const [before, now] = [scored.stood[i - 1], scored.stood[i]];
		// A climb makes one trade and gains by it; anything else is a kick.
		if (score(now) > score(before) && tradesBetween(before, now) === 1) continue;
		if (best === null || score(before) > score(best)) best = before;
		else if (score(before) < score(best)) fromAnEarlierOne += 1;
		assert.ok(tradesBetween(best, now) <= 3, `kick ${i} leaves ${best} for ${now}`);
	}
	assert.notEqual(best, letters);
	assert.ok(fromAnEarlierOne > 0, 'some climb ended lower than the best');
});

// ============================
// ======= 3/ Clock ===========
// ============================

test('a run ends when its whole time is spent, even between two restarts', () => {
	let now = 1000;
	const search = O.createSearch(O.problem(E, THREE), {
		objective: objective(() => 0),
		restarts: 2,
		iterations: 100,
		timeBudgetMs: 10,
		now: () => now
	});
	assert.equal(search.step(1).done, false);
	now = 1010;
	const { done, restart, iteration } = search.step(5);
	assert.deepEqual({ done, restart, iteration }, { done: true, restart: 0, iteration: 1 });
});

test('a share of the restarts reports the number of its last one', () => {
	const search = O.createSearch(O.problem(E, THREE), {
		objective: objective(() => 0),
		firstRestart: 3,
		restarts: 2,
		iterations: 2
	});
	assert.equal(search.progress().restart, 3);
	const { done, restart } = search.step(100);
	assert.deepEqual({ done, restart }, { done: true, restart: 4 });
});
