// tools/test/tools-codegen/t-z/touch-loops-kept.test.cjs

/**
 * ==============================================================================
 * MODULE: Loops Of The Repository
 * DESCRIPTION:
 * The search of loops.cjs settles near ties by the last digits of its sums, so
 * another way to add them can move letters. The loops people learn (loops.json)
 * must stay those the search gives.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { CHARACTERS, LOOPS } = require('../../../codegen/touch-keyboard/board-designs.cjs');
const { trigrams } = require('../../../codegen/touch-keyboard/language-counts.cjs');
const { arrange } = require('../../../codegen/touch-keyboard/loops.cjs');

const kept = require(
	repoPaths.abs('packages', 'features', 'touch-keyboard', 'catalog', 'common', 'loops.json')
);

test('the letters of the loops are where the search puts them', () => {
	const characters = [...CHARACTERS, ...LOOPS.more];
	const { sides, most, texts } = arrange(
		trigrams(['fr', 'en'], new Set([...characters, ' '])),
		characters
	);
	assert.deepEqual([sides, most], [kept.sides, kept.most]);
	assert.deepEqual(texts, kept.letters);
});
