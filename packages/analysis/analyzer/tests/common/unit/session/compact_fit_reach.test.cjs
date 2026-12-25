// packages/analysis/analyzer/tests/common/unit/session/compact_fit_reach.test.cjs

/**
 * ==============================================================================
 * MODULE: Compact Fit Of A Session's Trials
 * DESCRIPTION:
 * A session measures a compact form again when a trial changes what the form
 * types. Moving a character between two keys of the form is such a change when
 * only one of them can hold the level's modifier.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('session: compact_fit_reach');
const { engine } = loadAnalysis();

const held = (hold, more = {}) => ({ hold: [hold], ...more });
const LEVELS = Object.entries({
	base: {},
	shift: { shift: true },
	mod3: held('mod3'),
	shift_mod3: held('mod3', { shift: true }),
	mod4: held('mod4')
}).map(([id, keys]) => ({ id, ...keys }));
// ISO has no KanaMode key: the right hand has nothing to hold Mod4 with.
const MODIFIERS = {
	mod3: { label: 'Mod3', for_left_hand: ['CapsLock'], for_right_hand: ['CapsLock'] },
	mod4: { label: 'Mod4', for_left_hand: ['AltRight'], for_right_hand: ['KanaMode'] }
};
const layoutWith = (code) => ({
	id: 't',
	levels: LEVELS,
	modifiers: MODIFIERS,
	rows: { KeyA: ['e', null, null, null, null], [code]: [null, null, null, null, 'x'] },
	dead: {}
});
// The compact fit alone weighs, a point per percent.
const WEIGHTS = Object.fromEntries(
	Object.keys(engine.defaultWeights()).map((id) => [id, id === 'compact_fit' ? 1 : 0])
);
// Two letters out of three are « e ».
const TWO_THIRDS = 200 / 3;
const near = (actual, expected) =>
	assert.ok(Math.abs(actual - expected) < 1e-9, `${actual}, expected ${expected}`);

const session = (code) =>
	engine.scoreSession(layoutWith(code), engine.ngramsFromText('exe'), { weights: WEIGHTS });

check('a character moved to a hand that cannot reach its level is lost', () => {
	const from = session('KeyF');
	near(from.total, 100);
	near(from.trial(layoutWith('KeyJ')).total, TWO_THIRDS);
});

check('a character moved to a hand that reaches it is found again', () => {
	const from = session('KeyJ');
	near(from.total, TWO_THIRDS);
	near(from.trial(layoutWith('KeyF')).total, 100);
});

check('a move between two keys that both reach it changes nothing', () => {
	near(session('KeyF').trial(layoutWith('KeyD')).total, 100);
});
