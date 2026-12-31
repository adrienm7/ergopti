// packages/analysis/optimizer/tests/common/unit/rules.test.js

/**
 * ==============================================================================
 * MODULE: Optimizer Rules Tests
 * DESCRIPTION:
 * Where a unit may go, which shortcuts can stay on their QWERTY key, what the
 * layouts and scores handed out share, and what a search tells an incremental
 * objective, on layouts of a few keys and the real engine.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
	E,
	O,
	clock,
	layout,
	traded,
	typed,
	unitOf
} = require('../../web/unit/support/small_problem.js');

const THREE = layout({ KeyF: 'a', KeyJ: 'b', KeyK: 'c' });
const slotOf = (p, wanted) =>
	p.slots.findIndex((slot) => Object.entries(wanted).every(([key, value]) => slot[key] === value));

// ============================
// ======= 1/ Places ==========
// ============================

test('a shortcut stays only on a key the layout has', () => {
	const start = layout({ KeyF: 'q', KeyJ: 'b', KeyZ: 'é' });
	for (const letter of ['q', 'é'])
		assert.throws(() => O.problem(E, start, { qwertyShortcuts: [letter] }), {
			code: 'shortcut_missing'
		});
	assert.deepEqual(
		{
			...O.problem(E, layout({ KeyZ: 'a', KeyF: 'z' }), { qwertyShortcuts: ['z'] }).layout.command
		},
		{ KeyZ: 'z' }
	);
});

test('a letter whose Shift is a dead key never goes behind a dead key', () => {
	const start = layout({ KeyF: 'a', KeyJ: 'b' }, { dead: { circumflex: { a: 'â', b: 'ĉ' } } });
	start.rows.KeyK = ['c', { dead: 'circumflex' }, null, null];
	const p = O.problem(E, start, { deadKeyLayer: true });
	const behind = slotOf(p, { kind: 'dead' });
	assert.ok(behind >= 0);
	assert.equal(O.allowed(p, unitOf(p, 'c'), behind), false);
	assert.equal(O.allowed(p, unitOf(p, 'c'), slotOf(p, { code: 'KeyF' })), true);
});

test('the dead key with most rules opens the layer, one without any never before it', () => {
	const rules = { circumflex: { a: 'â', b: 'ĉ' } };
	// « bare » is first by name, and the start gives it no rule.
	for (const [KeyK, KeyL] of [
		['bare', 'circumflex'],
		['circumflex', 'bare']
	]) {
		const start = layout({ KeyF: 'a', KeyJ: 'b' }, { dead: rules });
		start.rows.KeyK = [{ dead: KeyK }, null, null, null];
		start.rows.KeyL = [{ dead: KeyL }, null, null, null];
		const { slots } = O.problem(E, start, { deadKeyLayer: true });
		const states = slots.filter(({ kind }) => kind === 'dead').map(({ state }) => state);
		assert.deepEqual([...new Set(states)], ['circumflex']);
	}
});

test('a zone holds its character off a dead place', () => {
	const start = layout({ KeyF: 'a', KeyJ: 'b' }, { dead: { circumflex: { a: 'â', b: 'ĉ' } } });
	start.rows.KeyK = [{ dead: 'circumflex' }, null, 'x', null];
	const p = O.problem(E, start, { deadKeyLayer: true, altgr: true, zones: { x: ['KeyK'] } });
	const x = unitOf(p, 'x');
	const own = p.slots.findIndex((slot) => slot.kind === 'altgr' && slot.code === 'KeyK');
	assert.equal(O.allowed(p, x, own), true);
	assert.equal(O.allowed(p, x, slotOf(p, { kind: 'dead' })), false);
});

test('a zone of a key that types « null » holds no hole', () => {
	const start = layout({ KeyF: 'null', KeyJ: 'b' });
	start.rows.KeyK = [null, null, null, null];
	const p = O.problem(E, start, { zones: { null: ['KeyF'] } });
	const hole = p.units.findIndex((unit) => unit.kind === 'empty');
	assert.equal(O.allowed(p, hole, slotOf(p, { code: 'KeyJ' })), true);
	assert.equal(O.allowed(p, unitOf(p, 'null'), slotOf(p, { code: 'KeyJ' })), false);
});

test('a crossover takes a cycle from each parent one time in two', () => {
	const [a, b] = [
		[0, 1, 2],
		[1, 0, 2]
	];
	assert.deepEqual([...O.cycleCrossover(a, b, () => 0.499)], a);
	assert.deepEqual([...O.cycleCrossover(a, b, () => 0.5)], b);
});

// ============================
// ======= 2/ Layouts =========
// ============================

test('a layout given is its own: the next one changes neither it nor the start', () => {
	const p = O.problem(E, THREE);
	const first = O.layoutOf(p, p.start);
	O.layoutOf(p, traded(p, p.start, 'a', 'b'));
	assert.deepEqual(typed(first), { KeyF: 'a', KeyJ: 'b', KeyK: 'c' });
	assert.deepEqual(typed(p.layout), { KeyF: 'a', KeyJ: 'b', KeyK: 'c' });
	first.rows.KeyF[0] = 'z';
	assert.equal(p.layout.rows.KeyF[0], 'a');
});

test('the layout kept is the one the next are scored against, scored last or not', () => {
	const kept = [];
	const engine = Object.assign(Object.create(E), {
		scoreSession(first, ...rest) {
			const session = E.scoreSession(first, ...rest);
			return {
				total: session.total,
				trial(next) {
					const { total, commit } = session.trial(next);
					return { total, commit: () => kept.push(typed(next).KeyF) && commit() };
				}
			};
		}
	});
	const p = O.problem(E, THREE);
	const objective = O.incrementalObjective(engine, E.ngramsFromText('abc cab bac'), {});
	const [start, second, third] = [
		p.start,
		traded(p, p.start, 'a', 'b'),
		traded(p, p.start, 'a', 'c')
	].map((assignment) => O.layoutOf(p, assignment));
	objective(start);
	objective(second);
	objective(third);
	objective.accept(second);
	assert.deepEqual(kept, ['b'], 'not the last one scored');
	objective(third);
	objective.accept(third);
	assert.deepEqual(kept, ['b', 'c']);
});

// ============================
// ======= 3/ Search ==========
// ============================

/** A search of THREE's six arrangements, noting what it scores and stands on. */
function watched(method, seed) {
	const score = (scored) => (Object.values(typed(scored)).join('').codePointAt(1) * 7) % 13;
	const seen = { scored: null, stood: null };
	const objective = Object.assign(
		(scored) => {
			seen.scored = scored;
			return score(scored);
		},
		{
			accept(scored) {
				seen.stood = scored;
			}
		}
	);
	const search = O.createSearch(O.problem(E, THREE), { objective, method, seed, iterations: 40 });
	return { search, seen, score };
}

test('an incremental objective is told the arrangement the run stands on', () => {
	for (const method of ['annealing', 'late_acceptance', 'tabu', 'hill_climbing'])
		for (let seed = 1; seed <= 3; seed++) {
			const { search, seen, score } = watched(method, seed);
			for (let i = 0; i < 40; i++) {
				const { current, done } = search.step(1);
				if (!done) assert.equal(score(seen.stood), current, `${method}, trial ${i}`);
			}
		}
});

test('the layout scored last is handed over as it is, not made again', () => {
	const { search, seen } = watched('late_acceptance', 1);
	search.step(1);
	assert.ok(seen.stood);
	let same = 0;
	for (let i = 0; i < 20; i++) {
		seen.stood = null;
		seen.scored = null;
		search.step(1);
		if (seen.stood && seen.scored) {
			assert.equal(seen.stood, seen.scored);
			same += 1;
		}
	}
	assert.ok(same > 0);
});

test('a start with one movable character ends at once', () => {
	const p = O.problem(E, layout({ KeyF: 'a' }));
	const search = O.createSearch(p, { objective: () => 0, iterations: 1000 });
	const { done, evaluations } = search.step(1);
	assert.deepEqual({ done, evaluations }, { done: true, evaluations: 1 });
});

test('a time budget follows the page’s own clock when none is given', () => {
	const search = O.createSearch(O.problem(E, THREE), {
		objective: () => 0,
		iterations: 1000,
		timeBudgetMs: 10
	});
	assert.equal(search.step(1).done, false);
	clock.now += 10;
	assert.equal(search.step(1).done, true);
});

test('a cache that holds nothing is refused in words', () => {
	assert.throws(() => O.createSearch(O.problem(E, THREE), { objective: () => 0, cacheLimit: 0 }), {
		message: 'layout_optimizer: cacheLimit ≥ 1'
	});
});
