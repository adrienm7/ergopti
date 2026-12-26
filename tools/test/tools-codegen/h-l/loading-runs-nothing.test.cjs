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
	'codegen-adapter-errors.cjs',
	'codegen-bootstrap-retry.cjs',
	'codegen-insertion-policy.cjs',
	'codegen-keystats-roi-policy.cjs',
	'codegen-managed-python-release.cjs',
	'codegen-native-http-failure-stages.cjs',
	'codegen-reference-keylayouts.cjs',
	'codegen-tap-dance-schema.cjs',
	'codegen-terminal-chords.cjs',
	'gen-architecture-svg.cjs'
]) {
	test(`requiring ${script} writes and prints nothing`, () => {
		const { writes, logs, errors, exit } = load(script);
		assert.deepEqual([[...writes.keys()], logs, errors, exit], [[], [], [], null]);
	});
}
