// packages/analysis/analyzer/tests/common/unit/scoring/compact_fit_levels.test.cjs

/**
 * ==============================================================================
 * MODULE: Compact Fit On A Layout's Own Levels
 * DESCRIPTION:
 * A compact form keeps the characters the layout still types there: a cell on a
 * level its key cannot reach is no character kept, on any form.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('scoring: compact_fit_levels');
const { engine } = loadAnalysis();

const same = (label, code) => ({ label, for_left_hand: [code], for_right_hand: [code] });
const LEVELS = [
	{ id: 'base' },
	{ id: 'shift', shift: true },
	{ id: 'altgr', hold: ['altgr'] },
	{ id: 'shift_altgr', shift: true, hold: ['altgr'] },
	{ id: 'mod4', hold: ['mod4'] }
];
// F types on a tap and holds Mod4 when held.
const TAP_HOLD = {
	altgr: same('AltGr', 'AltRight'),
	mod4: { ...same('Mod4', 'KeyF'), tap_keys: ['KeyF'] }
};

const fitOf = (rows, text) =>
	engine.measure(
		{ id: 't', rows, levels: LEVELS, modifiers: TAP_HOLD },
		engine.ngramsFromText(text),
		{}
	).metrics;

check('a key that would hold its own modifier types nothing on that level', () => {
	const metrics = fitOf({ KeyF: ['f', null, null, null, 'm'] }, 'm');
	assert.equal(metrics.unsupported, 100);
	assert.equal(metrics.compact_fit, 0);
});

check('another key on that level is typed, and kept', () => {
	const metrics = fitOf(
		{ KeyF: ['f', null, null, null, null], KeyJ: [null, null, null, null, 'm'] },
		'm'
	);
	assert.equal(metrics.unsupported, 0);
	assert.equal(metrics.compact_fit, 100);
});
