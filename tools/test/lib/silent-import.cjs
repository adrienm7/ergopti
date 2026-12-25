// tools/test/lib/silent-import.cjs

/**
 * ==============================================================================
 * MODULE: Silent Import Assertion
 * DESCRIPTION:
 * A command script that another module requires must run no command: these
 * tests of the commands all check it the same way.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');

/**
 * Requires the script in a fresh process, which must end at once and print nothing.
 * @param {string} script Absolute path of the script.
 */
function assertSilentImport(script) {
	const imported = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(script)})`], {
		encoding: 'utf8'
	});
	assert.deepEqual([imported.status, imported.stdout, imported.stderr], [0, '', ''], script);
}

module.exports = { assertSilentImport };
