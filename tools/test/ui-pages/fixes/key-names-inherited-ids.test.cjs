// tools/test/ui-pages/fixes/key-names-inherited-ids.test.cjs

/**
 * ==============================================================================
 * MODULE: Key Names Inherited Identifier Test
 * DESCRIPTION:
 * keyNameLabel() must refuse an id the table does not declare, also when every
 * object inherits a property of that name.
 *
 * FEATURES & RATIONALE:
 * 1. Root cause: the id was looked up by truthiness, so "constructor" found
 *    Object.prototype.constructor and the call answered undefined.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const window = {};
const context = vm.createContext(
	withMutant({
		window,
		KEY_NAMES_DATA: {
			platforms: ['linux'],
			keys: { enter: { linux: 'key.enter' } },
			aliases: { return: 'enter' }
		}
	})
);
vm.runInContext(fs.readFileSync(shared('ui/key_names.js'), 'utf8'), context);

for (const spelling of ['constructor', 'toString', 'hasOwnProperty', '__proto__']) {
	assert.throws(() => window.keyNameLabel(spelling, 'linux'), {
		message: `key names: no key ${spelling}`
	});
}
assert.equal(window.keyNameLabel('return', 'linux'), 'key.enter');

console.log('[OK] key_names: an inherited property name is no key.');
