// tools/test/tools-codegen/m-s/site-data-keys-ranking.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Data Letter Ranking
 * DESCRIPTION:
 * The letters a page quotes are ranked by occurrences, both cases counted
 * together, and two letters as frequent are ordered by code point.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

const { rankedLetters } = load('site/codegen-site-data-keys.cjs', {
	expose: ['rankedLetters']
}).internals;

test('cases add up and ties are ordered by code point, whatever the input order', () => {
	assert.deepEqual(rankedLetters({ z: 2, b: 2, a: 1, A: 1, é: 5, 1: 9 }), ['é', 'a', 'b', 'z']);
	assert.deepEqual(rankedLetters({ a: 1, c: 1, b: 1 }), ['a', 'b', 'c']);
	assert.deepEqual(rankedLetters({ c: 1, b: 1, a: 1 }), ['a', 'b', 'c']);
});
