// tools/test/test-lib-figures.cjs

/**
 * ==============================================================================
 * MODULE: Figures of a Text Test
 * DESCRIPTION:
 * Reads the numbers of English and French sentences: the same figures give the
 * same list, whatever the thousands and decimal signs.
 *
 * ROOT CAUSE ENCODED:
 * The translation gates compare these lists. A number read in halves on both
 * sides would let a wrong figure pass.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { figuresOf } = require('../lib/text/figures.cjs');

for (const [text, language, expected] of [
	['no figure', 'en', []],
	['2,500 words at 4.99 on 3 systems', 'en', ['2500', '3', '4.99']],
	['2 500 mots à 4,99 sur 3 systèmes', 'fr', ['2500', '3', '4.99']],
	['2\u202f500 et 2\u00a0500', 'fr', ['2500']],
	['1,234,567', 'en', ['1234567']],
	['1 234 567', 'fr', ['1234567']],
	['1,2345 and 1,23', 'en', ['1.23', '1.2345']],
	['1 2345', 'fr', ['1', '2345']],
	['2 500', 'en', ['2', '500']],
	['2,500', 'fr', ['2.500']],
	['v1.2.3, then 10.', 'en', ['1.2.3', '10']],
	['a,500 b 500', 'en', ['500']],
	['un 500', 'fr', ['500']],
	['9 8 9 10', 'en', ['10', '8', '9']]
])
	assert.deepEqual(figuresOf(text, language), expected, `${language}: ${text}`);
assert.deepEqual(figuresOf('2,500'), ['2500'], 'English when no language is given');
console.log('[OK] figures: one number reads the same in both languages.');
