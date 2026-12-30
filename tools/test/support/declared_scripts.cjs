// tools/test/support/declared_scripts.cjs

/**
 * ==============================================================================
 * MODULE: Declared Scripts
 * DESCRIPTION:
 * Holds a page to the scripts its tests rely on.
 *
 * FEATURES & RATIONALE:
 * 1. A page helper runs what the page declares, so a script the page drops takes
 *    its cases away in silence: the helper names them, and says which is missing.
 * 2. The mutation tool links a test to a script by its name: a helper that reads
 *    its list from the page alone names none.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/**
 * Refuses a page that no longer declares a script.
 * @param {string[]} declared The scripts of the page, as it writes them.
 * @param {string[]} relied The ends of the ones its tests rely on.
 */
function requireScripts(declared, relied) {
	for (const name of relied)
		assert.ok(
			declared.some((script) => script === name || script.endsWith(`/${name}`)),
			`the page no longer declares ${name}, which its tests rely on`
		);
}

module.exports = { requireScripts };
