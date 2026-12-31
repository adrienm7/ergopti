// packages/features/dictionary/tests/common/integration/next_as_typed.test.js

/**
 * ==============================================================================
 * MODULE: Words That Follow, As People Type
 * DESCRIPTION:
 * The words offered next do not depend on how the words before were typed: with
 * the capital of a sentence, or with the straight apostrophe of a keyboard.
 *
 * ROOT CAUSE ENCODED:
 * The context files write their keys in lower case, with the typographic
 * apostrophe. « Je », the first word of a sentence, found nothing at all.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { openDictionary } = require('../../../src/node/index.js');

test('a capital changes nothing to what follows', () => {
	const french = openDictionary('fr');
	const expected = french.next(['je']);
	assert.ok(expected.includes('suis'));
	assert.deepEqual(french.next(['Je']), expected);
	assert.deepEqual(french.next(['JE', 'Ne']), french.next(['je', 'ne']));
});

test('a straight apostrophe reads as the one of the lists', () => {
	const english = openDictionary('en');
	const expected = english.next(['i', 'don’t']);
	assert.ok(expected.includes('know'));
	assert.deepEqual(english.next(['I', "don't"]), expected);
});
