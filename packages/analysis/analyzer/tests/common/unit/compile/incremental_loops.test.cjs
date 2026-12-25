// packages/analysis/analyzer/tests/common/unit/compile/incremental_loops.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Compile, Loops And Order Of Offers
 * DESCRIPTION:
 * A whole compile follows the dead-key rules in the order they are listed, a
 * pass at a time, four passes at most, and keeps of two equal sequences on the
 * same keys the one it meets first. A score session's trial reads the lists it
 * does not compile again as they end, so it must work out when a whole compile
 * would have met each sequence. These layouts, whose states come back to
 * themselves, are where the two orders part: each trial is held, list for
 * list, to a whole compile.
 *
 * WHAT IS CHECKED:
 * 1. Loops worked by hand: each sequence and where its last key is pressed, how
 *    many four passes give, and those no change reaches.
 * 2. Loops that make a trial meet its sequences in another order; one that
 *    would keep a sequence a whole compile has no pass left for compiles whole.
 * 3. A long chain listed in the order it is typed, whose states are all
 *    changed in the other order, still compiled in part.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { dead, layoutOf, waysOf, trialRunner } = require('../lib/analysis_compile_layouts.cjs');

const check = createChecks('compile: incremental_loops');
const { engine } = loadAnalysis({
	change(data) {
		data.model.substitutions = {};
	}
});
const A = engine.keyboard('iso').index.get('KeyA');
const tried = trialRunner(engine, engine.ngramsFromText('sad fee add safe deaf'));

// =========================
// ======= 1/ By hand =======
// =========================

check('a dead key that composes with itself is listed as a whole compile meets it', () => {
	const table = { p: { 'dead:p': 'x', x: dead('p') } };
	const compiled = tried(layoutOf({ KeyA: [] }), layoutOf({ KeyA: [dead('p')] }, table));
	// p twice types x, and p then x enters p again: p is entered by 1, 3, 5…
	// presses and x typed by 2, 4, 6…
	const presses = (n) => `${new Array(n).fill(A).join('+')} ${new Array(n).fill(0).join('+')}`;
	assert.deepEqual(waysOf(compiled, 'x'), [presses(2), presses(4), presses(6), presses(8)]);
	// The level names the state of each prefix down to the last key. First pass:
	// x2 = p1+p1, p3 = p1+x2. Second: x4 = p1+p3 and x6 = p3+p3 (p5 is not
	// entered yet), p5 = p1+x4, p7 = p1+x6. Third: x8 = p1+p7.
	assert.deepEqual(
		compiled.ways.get('x').map((way) => way.level),
		['p/base', 'p/p/p/base', 'p/p/p/base', 'p/p/p/p/p/base']
	);
});

check('a pass presses a looping key once more, so four passes give three ways', () => {
	const loop = { 'dead:s': dead('q'), c: 'c', 'dead:q': 'c' };
	const rows = { KeyA: [dead('s')] };
	const compiled = tried(
		layoutOf(rows, { s: loop }),
		layoutOf(rows, { q: { c: 'a' }, s: loop }),
		'whole'
	);
	const presses = (char) => compiled.ways.get(char).map((way) => way.keys.length);
	// q is s twice. First pass: c3 = s+q. Second: a5 = q+c3 and c4 = s+c3. Third:
	// a6, c5. Fourth and last: a7, c6.
	assert.deepEqual(presses('c'), [3, 4, 5, 6]);
	assert.deepEqual(presses('a'), [5, 6, 7]);
});

check('a sequence met two ways counts from the first pass a whole compile meets it', () => {
	// p, then m any number of times, then q, then k: the presses of m keep p, or
	// lead to q, one more at each pass. So x with three of them is met in the
	// second pass, two after p and one before q, though it is also all three
	// before q, in the fourth: too late for u, whose rule is listed first.
	const table = {
		y: { x: 'u' },
		q: { k: 't' },
		p: { 'dead:m': dead('p'), t: 'x' },
		m: { 'dead:q': dead('q') }
	};
	const rows = {
		KeyA: [dead('p')],
		KeyS: [dead('m')],
		KeyD: [dead('q')],
		KeyF: [dead('y')],
		KeyG: ['k']
	};
	const compiled = tried(layoutOf({ ...rows, KeyH: ['x'] }, table), layoutOf(rows, table));
	const presses = (char) => compiled.ways.get(char).map((way) => way.keys.length);
	assert.deepEqual(presses('x'), [3, 4, 5, 6]);
	assert.deepEqual(presses('u'), [4, 5, 6, 7]);
});

check('a loop that no change reaches keeps the ways it had', () => {
	const rows = { KeyA: [null, dead('s'), dead('r')], KeyD: [dead('z')], KeyF: ['f'] };
	const table = (output) => ({
		r: { 'dead:r': dead('r'), 'dead:s': dead('s') },
		s: { 'dead:s': 'b' },
		z: { f: output }
	});
	const from = layoutOf(rows, table('1'));
	const before = engine.compileWays(engine.layoutFromRows(from), engine.keyboard('iso'), null);
	const compiled = tried(from, layoutOf(rows, table('2')));
	assert.equal(compiled.ways.get('b').length, 4);
	assert.deepEqual(waysOf(compiled, 'b'), waysOf(before, 'b'));
	assert.equal(compiled.ways.has('1'), false);
	assert.equal(compiled.best.get('2').level, 'z/base');
});

// =======================
// ======= 2/ Loops =======
// =======================

const LOOPS = [
	{
		name: 'a new loop behind a state the trial does not compile again',
		how: 'whole',
		from: [{ KeyA: [dead('s')], KeyS: [null, dead('p')] }, { s: { 'dead:p': dead('q') } }],
		to: [
			{ KeyA: [dead('s')], KeyS: ['a', dead('p')] },
			{ q: { a: dead('r') }, r: { 'dead:q': 'a' }, s: { 'dead:p': dead('q') } }
		]
	},
	{
		name: 'a loop entered through a state a late pass finds',
		how: 'whole',
		from: [
			{ KeyA: [dead('r')] },
			{ r: { 'dead:s': dead('q'), 'dead:p': 'x', 'dead:r': dead('s') } }
		],
		to: [
			{ KeyA: [dead('r')] },
			{
				r: { 'dead:s': dead('q'), 'dead:p': 'x', 'dead:r': dead('s') },
				q: { 'dead:q': dead('p') },
				p: { x: dead('p') }
			}
		]
	},
	{
		name: 'the same presses with Shift on another of them',
		from: [
			{ KeyA: [dead('s')] },
			{ p: { 'dead:s': dead('p') }, s: { c: dead('p'), 'dead:s': dead('s') } }
		],
		to: [
			{ KeyA: [dead('s'), 'c'] },
			{ p: { c: 'b', 'dead:s': dead('p') }, s: { c: dead('p'), 'dead:s': dead('s') } }
		]
	},
	...[
		['a character on a second key', { KeyA: [dead('r')], KeyD: ['a'] }, {}],
		['its other dead key', { KeyA: [dead('r'), null, dead('p')] }, {}],
		[
			'its other dead key and a reader',
			{ KeyA: [dead('r'), dead('q'), dead('p')] },
			{ q: { a: 'c' } }
		]
	].map(([what, rows, more]) => {
		const table = { r: { 'dead:r': dead('r'), 'dead:p': 'a', a: dead('p') } };
		return {
			name: `a state that enters itself, given ${what}`,
			from: [{ KeyA: [dead('r')] }, table],
			to: [rows, { ...table, ...more }]
		};
	})
];

for (const { name, from, to, how } of LOOPS)
	check(name, () => {
		const compiled = tried(layoutOf(...from), layoutOf(...to), how);
		// Every loop types something: the comparison is not of empty lists.
		assert.ok([...compiled.ways.values()].some((list) => list[list.length - 1].keys.length > 1));
	});

// ============================
// ======= 3/ Long chain =======
// ============================

check('a long chain changed from its last state to its first is compiled in part', () => {
	const LINKS = 20;
	// State i is left by « typed » for state i + 1; the last state types x.
	const chain = (typed) =>
		Array.from({ length: LINKS }, (_, i) => [
			`s${i}`,
			{ [typed]: i + 1 < LINKS ? dead(`s${i + 1}`) : 'x' }
		]);
	const rows = { KeyA: [dead('s0')], KeyS: ['s'], KeyD: ['d'] };
	const compiled = tried(
		layoutOf(rows, Object.fromEntries(chain('d').reverse())),
		layoutOf(rows, Object.fromEntries(chain('s')))
	);
	const [way] = compiled.ways.get('x');
	assert.equal(way.keys.length, LINKS + 1);
	assert.equal(way.level, `s${LINKS - 1}/base`);
});
