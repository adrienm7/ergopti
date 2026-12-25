// tools/test/mutation/tools/fixes/kalamine-empty-states.test.js

/**
 * ==============================================================================
 * MODULE: Kalamine Empty Dead-Key Tables
 * DESCRIPTION:
 * A state whose only rule enters a state without rules has none either: no
 * empty table stays, and no rule enters it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import world from '../build/lib/kalamine-world.cjs';

test('a table emptied by a dropped rule goes, with the rules entering it', () => {
	const rows = { KeyA: [{ dead: 'one' }] };
	const dead = { one: { a: { dead: 'two' }, b: '1' }, two: { a: { dead: 'none' } } };
	const F = {
		fromKalamineJson: () => ({ layout: { rows, dead }, unmapped: [] }),
		composeAccent: () => ({})
	};
	const spec = { id: 'one' };
	const entry = world.load().exports.entryFrom({}, spec, F, ['KeyA']);
	assert.deepEqual(entry.dead_rules, { one: { b: '1' } });
});
