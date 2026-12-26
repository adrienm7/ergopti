// tools/test/tools-codegen/h-l/loading-runs-nothing.test.cjs

/**
 * ==============================================================================
 * MODULE: Loading A Generator Runs Nothing
 * DESCRIPTION:
 * Each of these scripts is required for its functions: loaded that way, it
 * writes no file and prints nothing. Held in memory, so a script that does run
 * its command cannot touch the tree.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

for (const script of [
	'app/codegen-adapter-errors.cjs',
	'network/codegen-bootstrap-retry.cjs',
	'hotstrings/codegen-insertion-policy.cjs',
	'metrics/codegen-keystats-roi-policy.cjs',
	'network/codegen-managed-python-release.cjs',
	'network/codegen-native-http-failure-stages.cjs',
	'layouts/codegen-reference-keylayouts.cjs',
	'actions/codegen-tap-dance-schema.cjs',
	'actions/codegen-terminal-chords.cjs',
	'repository/gen-architecture-svg.cjs'
]) {
	test(`requiring ${script} writes and prints nothing`, () => {
		const { writes, logs, errors, exit } = load(script);
		assert.deepEqual([[...writes.keys()], logs, errors, exit], [[], [], [], null]);
	});
}
