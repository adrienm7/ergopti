// tools/test/test-mutation-import-dates-locale.cjs

/**
 * ==============================================================================
 * MODULE: Locale Date Import Test
 * DESCRIPTION:
 * A date written with the locale specifiers %c, %x and %X, which is also what
 * an Espanso or AutoKey date without a format means, imports in the C locale
 * layout and is flagged as approximated. It was skipped as a refused template.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, skips, run } = require('./support/mutation-import-adapters-b.cjs');

/** Imports one Espanso date variable with the given parameters. */
function importDate(params) {
	const match = {
		trigger: ':d',
		replace: '{{v}}',
		vars: [{ name: 'v', type: 'date', params }]
	};
	const result = read('espanso', { 'match/base.yml': JSON.stringify({ matches: [match] }) });
	assert.deepEqual(skips(result), [], JSON.stringify(params));
	return result.items[0];
}

const EXPECTED = [
	['%c', '{date:ddd MMM DD HH:mm:ss YYYY}'],
	['%x', '{date:MM/DD/YY}'],
	['%X', '{date:HH:mm:ss}']
];

const cases = [
	[
		'each locale specifier imports in the C locale layout and says it is approximated',
		() => {
			for (const [format, output] of EXPECTED) {
				const item = importDate({ format });
				assert.equal(item.output.replaceAll('[', '').replaceAll(']', ''), output, format);
				assert.deepEqual(item.lookalikes, ['date_token_approximated'], format);
			}
		}
	],
	[
		'a date without a format imports like %c',
		() => assert.equal(importDate({}).output, importDate({ format: '%c' }).output)
	]
];

run('locale date import', cases);
