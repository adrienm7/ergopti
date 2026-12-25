// tools/test/ui-pages/scripts/key-names.test.cjs

/**
 * ==============================================================================
 * MODULE: Web Page Key Names Behaviour Test
 * DESCRIPTION:
 * Runs the real key_names.js over a small table: ids, aliases, refusals and fallbacks.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const source = fs.readFileSync(shared('ui/key_names.js'), 'utf8');

const DATA = {
	platforms: ['windows', 'linux'],
	keys: {
		enter: { windows: 'key.enter.win', linux: 'key.enter.linux' },
		5: { windows: 'key.five', linux: 'key.five' },
		both: { windows: 'key.both', linux: 'key.both' }
	},
	aliases: { return: 'enter', both: 'enter', broken: 'ghost' }
};
const window = {};
const context = vm.createContext(withMutant({ window, KEY_NAMES_DATA: DATA }));
vm.runInContext(source, context);
const label = window.keyNameLabel;

assert.equal(label('enter', 'windows'), 'key.enter.win', 'no catalogue yet: the locale key');
window._i18n_strings = { 'key.enter.win': 'Entrée', 'key.enter.linux': 'Retour' };
assert.equal(label('enter', 'windows'), 'Entrée');
assert.equal(label('enter', 'linux'), 'Retour');
assert.equal(label('ENTER', 'linux'), 'Retour');
assert.equal(label('Return', 'windows'), 'Entrée');
assert.equal(label('both', 'windows'), 'key.both', 'an id wins over an alias');
assert.equal(label(5, 'windows'), 'key.five');

for (const value of ['', 42, null, undefined]) {
	window._i18n_strings = { 'key.five': value };
	assert.equal(label('5', 'linux'), 'key.five', `catalogue value ${value}`);
}

for (const platform of ['macos', 'Windows', '', undefined]) {
	assert.throws(() => label('enter', platform), {
		message: `key names: unknown platform ${platform}`
	});
}
for (const spelling of ['nope', 'Broken', '']) {
	assert.throws(() => label(spelling, 'linux'), { message: `key names: no key ${spelling}` });
}

console.log('[OK] key_names: ids, aliases, catalogue fallbacks and refusals.');
