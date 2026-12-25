// packages/analysis/analyzer/tests/common/unit/compile/incremental_order.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Compile, Order Of A Rule's Own Offers
 * DESCRIPTION:
 * A trial compiles in part and must keep the ways a whole compile keeps. Two
 * layouts whose dead keys come back to themselves broke that: a rule that adds
 * to the list it reads read its own additions at once in a whole compile, and
 * a sequence made from a way replaced since was missing in a partial one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { dead, layoutOf, waysOf, trialRunner } = require('../lib/analysis_compile_layouts.cjs');

const check = createChecks('compile: incremental_order');
const { engine } = loadAnalysis({
	change(data) {
		data.model.substitutions = {};
	}
});
const A = engine.keyboard('iso').index.get('KeyA');
// The runner holds each trial, list for list, to a whole compile.
const tried = trialRunner(engine, engine.ngramsFromText('sad fee add'));

check('a rule reads what it adds to its own list on the next pass', () => {
	const table = { r: { 'dead:r': dead('r'), 'dead:s': dead('s') }, s: { 'dead:s': 'b' } };
	const compiled = tried(
		layoutOf({ KeyA: [] }, table),
		layoutOf({ KeyA: [null, dead('s'), dead('r')] }, table)
	);
	// r keeps r then s, so s is entered by s, rs, rrs…; b is s then s. The way
	// with two r reads its first s behind both: s = r + (r + s), met in the pass
	// after the one that added r + s.
	const presses = (layers) => `${layers.map(() => A).join('+')} ${layers.join('+')}`;
	assert.deepEqual(waysOf(compiled, 'b').slice(0, 2), [presses([1, 1]), presses([1, 2, 1])]);
	assert.equal(compiled.ways.get('b').length, 4);
});

check('a sequence made from a way replaced since is kept as a whole compile keeps it', () => {
	const rules = { 'dead:s': dead('q'), 'dead:p': 'x', 'dead:r': dead('s') };
	const compiled = tried(
		layoutOf({ KeyA: [null, dead('r')] }, { r: rules }),
		layoutOf(
			{ KeyA: [null, dead('r'), dead('p')] },
			{ s: { x: 'c' }, r: rules, q: { c: 'x', 'dead:q': dead('p') } }
		),
		'whole'
	);
	assert.equal(compiled.ways.get('x').length, 4);
});
