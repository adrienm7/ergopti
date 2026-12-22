// tools/test/test-lab-strings.cjs

/**
 * ==============================================================================
 * TEST: Lab Strings
 * DESCRIPTION:
 * The Lab's pages fill their strings through one function, t() of
 * layout_analysis/info_popover.js, which parses each string once.
 *
 * ROOT CAUSE:
 * A ranking of the library fills four strings per percentile, tens of
 * thousands in all, and each one split its text again at every placeholder:
 * the first cost of a tab change (2026-12-22). A value was also filled in
 * turn when it held the braces of a later placeholder.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

const strings = {
	'_meta.locale': 'en',
	twice: '{name} beats {name} by {count}, {left} and {}',
	plain: 'No value here'
};
const window = { _i18n_strings: strings };
window.window = window;
vm.createContext(window);
vm.runInContext(
	fs.readFileSync(shared('ui', 'layout_analysis', 'info_popover.js'), 'utf8'),
	window
);
const { t } = vm.runInContext('LAYOUT_ANALYSIS_INFO', window);

// A placeholder is filled everywhere it stands, a value is text (its own
// braces are no placeholder) and one with no value stays visible.
for (const pass of ['parsed', 'kept'])
	assert.equal(
		t('twice', { name: 'A {count}', count: 1234 }),
		'A {count} beats A {count} by 1,234, {left} and {}',
		pass
	);
assert.equal(t('plain', { count: 2 }), strings.plain);
assert.equal(t('plain'), strings.plain);
assert.equal(t('missing.key'), 'missing.key', 'an unknown key shows itself');
// A fraction whose decimals nobody chose is refused, even when the string drops it.
assert.throws(() => t('plain', { count: 0.5 }), /plain \{count\} is 0\.5/);
// The strings land after the page: a key's new text is followed.
strings.plain = 'Now {count}';
assert.equal(t('plain', { count: 2 }), 'Now 2');
console.log('test-lab-strings: placeholders filled from strings parsed once.');
