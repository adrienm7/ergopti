// packages/analysis/analyzer/tests/common/unit/session/repeated_groups.test.cjs

/**
 * ==============================================================================
 * MODULE: Groups That Hold A Key Twice
 * DESCRIPTION:
 * A trigram may press one key twice. Each key lists its heaviest groups once
 * each, whatever the order the groups were counted in.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('session: repeated_groups');
const { engine } = loadAnalysis();
// QWERTY's left hand: « sfd » and « ses » both turn back on one hand.
const LAYOUT = {
	id: 't',
	rows: Object.fromEntries(
		['s', 'd', 'e', 'f'].map((char) => [`Key${char.toUpperCase()}`, [char, null, null, null]])
	)
};

/** The redirects a key takes part in, heaviest first. */
const redirectsOf = (text, code) =>
	engine.measure(LAYOUT, engine.ngramsFromText(text), { keyGroups: true }).keys[code].worst
		.redirect;

check('a heavier group counted after a lighter one is listed once', () => {
	// One « sfd », then « ses » twice: two thirds of the trigrams, then one third.
	const [first, second, ...rest] = redirectsOf('sfd\nses\nses', 'KeyS');
	assert.deepEqual(rest, []);
	assert.deepEqual(first[0], ['KeyE']);
	assert.deepEqual(second[0], ['KeyD', 'KeyF']);
	assert.ok(Math.abs(first[1] - 200 / 3) < 1e-9 && Math.abs(second[1] - 100 / 3) < 1e-9);
});

check('the order the groups come in changes nothing', () => {
	assert.deepEqual(redirectsOf('sfd\nses\nses', 'KeyS'), redirectsOf('ses\nses\nsfd', 'KeyS'));
});
