// tools/test/mutation/tools/mutation/lane-options.test.js

/**
 * ==============================================================================
 * MODULE: What A Lane Remembers Between Two Runs
 * DESCRIPTION:
 * What the Swift compiler refuses and what a Node check executes cost long to learn:
 * the lane that asks for it gets its cache, and no other lane does.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { laneOptions } from '../../../../mutation/lane-options.cjs';

/** What a run over no file at all gives this lane. */
const given = (name) =>
	laneOptions(name, {
		config: { targets: [] },
		files: [],
		mutants: [],
		options: {},
		sandboxes: { roots: [] }
	});

test('each lane gets the cache of what it alone learns', () => {
	const remembered = (name) => {
		const { coverage, refusals } = given(name);
		return { coverage: typeof coverage?.get, refusals: typeof refusals?.get };
	};
	assert.deepEqual(remembered('swift'), { coverage: 'undefined', refusals: 'function' });
	assert.deepEqual(remembered('node'), { coverage: 'function', refusals: 'undefined' });
	assert.deepEqual(remembered('python'), { coverage: 'undefined', refusals: 'undefined' });
});
