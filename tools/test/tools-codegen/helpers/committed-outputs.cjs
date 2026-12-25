// tools/test/tools-codegen/helpers/committed-outputs.cjs

/**
 * ==============================================================================
 * MODULE: Committed Outputs
 * DESCRIPTION:
 * Runs a generator in memory on the sources of the repository and compares each
 * file it writes, byte for byte, with the committed one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const test = require('node:test');
const { load } = require('./memory-sandbox.cjs');

/**
 * Declares one test per generator.
 * @param {Object<string, number>} generators Number of files each one writes, or
 * reports unchanged when it only writes what differs.
 */
function testCommittedOutputs(generators) {
	for (const [script, count] of Object.entries(generators)) {
		test(`${script} writes its committed outputs`, () => {
			const run = load(script, { main: true });
			assert.equal(run.exit, null, run.errors.join('\n'));
			const unchanged = run.logs.filter((line) => line.startsWith('unchanged ')).length;
			assert.equal(run.writes.size + unchanged, count);
			for (const [file, content] of run.writes) {
				assert.ok(content === fs.readFileSync(file, 'utf8'), `${script} drifts from ${file}`);
			}
		});
	}
}

module.exports = { testCommittedOutputs };
