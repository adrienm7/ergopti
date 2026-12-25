// tools/test/editor-package/unicode-order.cjs

/**
 * ==============================================================================
 * MODULE: Unicode Names Search Order Tests
 * DESCRIPTION:
 * Checks that the characters found by an alias alone are listed in code point
 * order among the named ones, so a capped search keeps the lowest code points.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { tableOf, load, found } = require('../lib/editor-mutation-unicode.cjs');
const { createSuite } = require('../lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('Unicode names search order tests');

const table = () =>
	tableOf({
		names: [
			[0x20, 'KIN ONE'],
			[0x90, 'KIN TWO'],
			[0x91, 'OTHER']
		],
		rules: [[0x40, 0x41, 'hex', 'KIN-']],
		aliases: [
			[0x95, 'KIN LAST', 'control'],
			[0x91, 'KIN ALSO', 'abbreviation'],
			[0x0a, 'KIN FEED', 'control'],
			[0x85, 'KIN NEXT', 'control'],
			[0x20, 'KIN SPACE', 'abbreviation']
		]
	});
const ORDERED = [0x0a, 0x20, 0x40, 0x41, 0x85, 0x90, 0x91, 0x95];

test('names and aliases are one list in code point order (unicode-search-order)', () => {
	const U = load(table());
	assert.deepEqual(found(U.search('kin')), ORDERED);
	assert.equal(U.search('kin').results[0].name, 'KIN FEED');
	assert.equal(U.search('kin').truncated, false);
});

test('a capped search keeps the lowest code points', () => {
	const U = load(table());
	for (let cap = 1; cap <= ORDERED.length; cap++) {
		const answer = U.search('kin', cap);
		assert.deepEqual(found(answer), ORDERED.slice(0, cap), `cap ${cap}`);
		assert.equal(answer.truncated, cap < ORDERED.length, `cap ${cap}`);
	}
});

run();
