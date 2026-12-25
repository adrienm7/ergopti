// packages/analysis/analyzer/tests/common/unit/compile/incremental_rules.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Compile, Changed Rules
 * DESCRIPTION:
 * What a score session's trial gives when dead-key rules change, or when the
 * ways behind them are compiled again: pinned by hand and held, list for list,
 * to a whole compile.
 *
 * WHAT IS CHECKED:
 * 1. Rules: a changed, added or removed dead-key rule or state, and every
 *    character behind it, through chains.
 * 2. Ties: of two sequences on the same keys at the same cost, the one a whole
 *    compile offers first stays, whatever is compiled again.
 * 3. Loops and chains, as deep as a whole compile follows them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { dead, layoutOf, waysOf, trialRunner } = require('../lib/analysis_compile_layouts.cjs');

const check = createChecks('compile: incremental_rules');
const { engine } = loadAnalysis({
	change(data) {
		data.model.substitutions = {};
	}
});
const ISO = engine.keyboard('iso');
const [A, S, D, F, G] = ['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyG'].map((code) => ISO.index.get(code));
const CORPUS = engine.ngramsFromText('sad fee add safe deaf');
const tried = trialRunner(engine, CORPUS);

// =========================
// ======= 1/ Rules =======
// =========================

const RULE_ROWS = { KeyA: [dead('one'), dead('two')], KeyS: ['s'], KeyD: ['d'], KeyF: ['e'] };

check('a changed output leaves its old character and gives the new one', () => {
	const from = { one: { s: 'x', d: 'y' }, two: { s: 'x' } };
	const to = { one: { s: 'z', d: 'y' }, two: { s: 'x' } };
	const compiled = tried(layoutOf(RULE_ROWS, from), layoutOf(RULE_ROWS, to));
	assert.deepEqual(waysOf(compiled, 'z'), [`${A}+${S} 0+0`]);
	// x is left to the dearer state on the same two keys.
	assert.deepEqual(waysOf(compiled, 'x'), [`${A}+${S} 1+0`]);
	assert.deepEqual(waysOf(compiled, 'y'), [`${A}+${D} 0+0`]);
	const back = tried(layoutOf(RULE_ROWS, to), layoutOf(RULE_ROWS, from));
	assert.equal(back.ways.has('z'), false);
	assert.deepEqual(waysOf(back, 'x'), [`${A}+${S} 0+0`]);
});

check('a rule added to or removed from a state', () => {
	const less = { one: { s: 'x' } };
	const more = { one: { s: 'x', d: 'y' } };
	assert.deepEqual(waysOf(tried(layoutOf(RULE_ROWS, less), layoutOf(RULE_ROWS, more)), 'y'), [
		`${A}+${D} 0+0`
	]);
	const removed = tried(layoutOf(RULE_ROWS, more), layoutOf(RULE_ROWS, less));
	assert.equal(removed.ways.has('y'), false);
	assert.deepEqual(waysOf(removed, 'x'), [`${A}+${S} 0+0`]);
});

check('a state whose table is added or removed', () => {
	const less = { one: { s: 'x' } };
	const more = { one: { s: 'x' }, two: { s: 'xy', d: 'y' } };
	const added = tried(layoutOf(RULE_ROWS, less), layoutOf(RULE_ROWS, more));
	assert.deepEqual(waysOf(added, 'y'), [`${A}+${D} 1+0`]);
	assert.deepEqual(waysOf(added, 'xy'), [`${A}+${S} 1+0`]);
	const removed = tried(layoutOf(RULE_ROWS, more), layoutOf(RULE_ROWS, less));
	assert.equal(removed.ways.has('y'), false);
	assert.equal(removed.texts.size, 0);
});

check('a rule that enters another state moves every character behind that state', () => {
	const chain = (next) => ({
		one: { s: dead(next) },
		three: { d: 'x', e: 'xy' },
		four: { d: 'y', e: dead('five') },
		five: { s: 'z' }
	});
	const compiled = tried(layoutOf(RULE_ROWS, chain('three')), layoutOf(RULE_ROWS, chain('four')));
	assert.equal(compiled.ways.has('x'), false);
	assert.equal(compiled.texts.has('xy'), false);
	assert.deepEqual(waysOf(compiled, 'y'), [`${A}+${S}+${D} 0+0+0`]);
	assert.deepEqual(waysOf(compiled, 'z'), [`${A}+${S}+${F}+${S} 0+0+0+0`]);
	const back = tried(layoutOf(RULE_ROWS, chain('four')), layoutOf(RULE_ROWS, chain('three')));
	assert.deepEqual(waysOf(back, 'x'), [`${A}+${S}+${D} 0+0+0`]);
	assert.deepEqual(waysOf(back, 'xy'), [`${A}+${S}+${F} 0+0+0`]);
	assert.equal(back.ways.has('z'), false);
});

check('a rule whose text or state changes for another of its kind', () => {
	const from = { one: { s: 'xy' }, two: { s: 'uv' } };
	const to = { one: { s: 'uv' }, two: { s: 'uv' } };
	const compiled = tried(layoutOf(RULE_ROWS, from), layoutOf(RULE_ROWS, to));
	assert.deepEqual(waysOf(compiled, 'uv'), [`${A}+${S} 0+0`]);
	assert.equal(compiled.texts.has('xy'), false);
});

// ========================
// ======= 2/ Ties =======
// ========================

check('a tie on the same keys goes to the rule listed first, though compiled again last', () => {
	// « x » is A then S either way: Shift on A (state high) or on S (state flat).
	const rows = (extra) => ({ KeyA: [dead('flat'), dead('high')], KeyS: ['e', 'E'], ...extra });
	const flatFirst = { flat: { E: 'x' }, high: { e: 'x' } };
	const highFirst = { high: { e: 'x' }, flat: { E: 'x' } };
	for (const [table, layers] of [
		[flatFirst, '0+1'],
		[highFirst, '1+0']
	]) {
		// The dead key of the first, of the second, then the typed key change.
		for (const extra of [
			{ KeyD: [dead('flat')] },
			{ KeyD: [dead('high')] },
			{ KeyD: ['e'] },
			{ KeyD: ['E'] }
		]) {
			const compiled = tried(layoutOf(rows({}), table), layoutOf(rows(extra), table));
			// The other key may give a cheaper way: only the one on A then S ties.
			const tied = waysOf(compiled, 'x').filter((way) => way.startsWith(`${A}+${S} `));
			assert.deepEqual(tied, [`${A}+${S} ${layers}`]);
			const back = tried(layoutOf(rows(extra), table), layoutOf(rows({}), table));
			assert.deepEqual(waysOf(back, 'x'), [`${A}+${S} ${layers}`]);
		}
	}
});

check('five ways of one character compiled again keep the four best', () => {
	const table = { one: { s: 'x', d: 'x', e: 'x' } };
	const rows = { KeyA: [dead('one')], KeyS: ['s'], KeyD: ['d'], KeyF: ['e'], KeyG: ['x'] };
	const compiled = tried(
		layoutOf({ ...rows, KeyQ: ['a'] }, table),
		layoutOf({ ...rows, KeyQ: [null, null, null, 'x'] }, table)
	);
	// g, then a+s, a+d, a+f (2 without AltGr); AltGr+Shift+q costs 2 with AltGr.
	assert.deepEqual(waysOf(compiled, 'x'), [
		`${G} 0`,
		`${A}+${S} 0+0`,
		`${A}+${D} 0+0`,
		`${A}+${F} 0+0`
	]);
});

// =========================
// ======= 3/ Loops =======
// =========================

check('a state that enters itself is followed until its four best ways are found', () => {
	// Each pass over the rules presses the dead key once more, for a dearer way.
	const loop = { one: { 'dead:one': dead('one'), s: 'x' } };
	const from = layoutOf({ KeyA: [dead('one')], KeyS: ['s'], KeyD: ['d'] }, loop);
	const to = layoutOf({ KeyA: [dead('one')], KeyD: ['s'], KeyS: ['d'] }, loop);
	const compiled = tried(from, to);
	assert.deepEqual(waysOf(compiled, 'x'), [
		`${A}+${D} 0+0`,
		`${A}+${A}+${D} 0+0+0`,
		`${A}+${A}+${A}+${D} 0+0+0+0`,
		`${A}+${A}+${A}+${A}+${D} 0+0+0+0+0`
	]);
});

check('a chain listed against its order is followed four links, as nothing kept past them', () => {
	// The state after the last one is entered at the fifth pass, which no compile makes.
	const table = {
		five: { d: 'y' },
		four: { d: 'x', s: dead('five') },
		three: { s: dead('four') },
		two: { s: dead('three') },
		one: { s: dead('two') }
	};
	const from = layoutOf({ KeyA: ['a'], KeyS: ['s'], KeyD: ['d'] }, table);
	const to = layoutOf({ KeyA: [dead('one')], KeyS: ['s'], KeyD: ['d'] }, table);
	// Its fifth link would be kept: the trial compiles whole to leave it out.
	const compiled = tried(from, to, 'whole');
	assert.deepEqual(waysOf(compiled, 'x'), [`${A}+${S}+${S}+${S}+${D} 0+0+0+0+0`]);
	assert.equal(compiled.ways.has('y'), false);
	assert.equal(tried(to, from).ways.has('x'), false);
});
