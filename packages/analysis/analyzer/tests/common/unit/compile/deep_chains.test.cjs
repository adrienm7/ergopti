// packages/analysis/analyzer/tests/common/unit/compile/deep_chains.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Compile, Chains Deeper Than The Last Pass
 * DESCRIPTION:
 * A whole compile follows dead keys for four passes. A trial that meets a longer
 * chain cannot tell what a whole compile would keep, so it compiles whole; but a
 * chain that would better no way changes nothing, and the trial stays partial.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { dead, layoutOf, readable, trialRunner } = require('../lib/analysis_compile_layouts.cjs');

const check = createChecks('compile: deep_chains');
const { engine } = loadAnalysis({
	change(data) {
		data.model.substitutions = {};
	}
});
// The runner holds each trial to a whole compile, and to « incremental ».
const tried = trialRunner(engine, engine.ngramsFromText('sad fee add'));

check('a dead key that comes back to itself fills its list before the last pass', () => {
	const table = {
		r: { 'dead:q': dead('q'), 'dead:r': dead('q') },
		q: { x: 'c' }
	};
	const compiled = tried(layoutOf({ KeyA: [] }, table), layoutOf({ KeyA: [dead('r')] }, table));
	assert.equal(compiled.ways.get('c'), undefined);
});

check('a long chain of the keys a shorter one presses is left out', () => {
	// S types « s » with Shift, and enters t1 without: c1 to c5 by « s », then
	// « x », presses the keys of c1 then the state t5, one Shift more.
	const table = {
		t4: { s: dead('t5') },
		t3: { s: dead('t4') },
		t2: { s: dead('t3') },
		t1: { s: dead('t2') },
		c5: { s: 'x' },
		c4: { s: dead('c5') },
		c3: { s: dead('c4') },
		c2: { s: dead('c3') },
		c1: { s: dead('c2'), 'dead:t5': 'x' }
	};
	const S = [dead('t1'), 's'];
	const compiled = tried(
		layoutOf({ KeyA: [], KeyS: S }, table),
		layoutOf({ KeyA: [dead('c1')], KeyS: S }, table)
	);
	const [only, ...others] = compiled.ways.get('x');
	assert.deepEqual([only.keys.length, only.shift, others.length], [6, 4, 0]);
});

check('a trial after a whole compile keeps the ways a whole compile keeps', () => {
	// « s » leads from c1 to c6, a chain too deep for a partial compile.
	const table = {
		c6: { s: 'b' },
		c5: { s: dead('c6'), c: 'b' },
		c4: { s: dead('c5') },
		c3: { s: dead('c4') },
		c2: { s: dead('c3') },
		c1: { s: dead('c2') },
		r: { c: 'b' }
	};
	const before = layoutOf({ KeyS: ['s', null], KeyD: ['b', null], KeyA: [null, null] }, table);
	const chained = layoutOf(
		{ KeyS: ['s', null], KeyD: ['b', null], KeyA: [dead('c1'), null] },
		table
	);
	const next = layoutOf({ KeyS: ['s', null], KeyD: ['c', null], KeyA: [dead('c1'), null] }, table);
	const session = engine.scoreSession(before, engine.ngramsFromText('sad fee add cab'));
	const whole = session.trial(chained);
	assert.equal(whole.compile, 'whole');
	whole.commit();
	const { compiled } = session.trial(next);
	const alone = engine.compileWays(engine.layoutFromRows(next), engine.keyboard('iso'), null);
	assert.deepEqual(readable(compiled), readable(alone));
});
