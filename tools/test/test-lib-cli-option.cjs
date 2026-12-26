// tools/test/test-lib-cli-option.cjs

/**
 * ==============================================================================
 * MODULE: Command Line Option Test
 * DESCRIPTION:
 * Reads options of planted command lines: the last value given wins, only an
 * exact name counts, and an absent option gives the default.
 *
 * ROOT CAUSE ENCODED:
 * Every script of the repository reads its options here, and no check covered
 * it: an option read under a longer name would change a run in silence.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { cliOption } = require('../lib/host/cli-option.cjs');

const argv = process.argv;
try {
	for (const [given, expected] of [
		[[], 'default'],
		[['--jobs=4'], '4'],
		[['--jobs=4', '--other=9', '--jobs=6'], '6'],
		[['--jobs='], ''],
		[['--jobs=a=b'], 'a=b'],
		[['--jobs'], 'default'],
		[['jobs=4'], 'default'],
		[['--jobs-max=4'], 'default'],
		[['x--jobs=4'], 'default']
	]) {
		process.argv = ['node', '--jobs=script', ...given];
		assert.equal(cliOption('jobs', 'default'), expected, given.join(' '));
	}
} finally {
	process.argv = argv;
}
console.log('[OK] command line options: the last exact name wins, else the default.');
