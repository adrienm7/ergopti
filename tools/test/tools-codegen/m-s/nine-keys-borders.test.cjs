// tools/test/tools-codegen/m-s/nine-keys-borders.test.cjs

/**
 * ==============================================================================
 * MODULE: Letters On A Few Keys
 * DESCRIPTION:
 * Shares the alphabet between three keys for languages of four words, where the
 * best borders can be counted by hand.
 *
 * ROOT CAUSE ENCODED:
 * The search moves the borders between keys. A border that passes another one, or a
 * key left without a letter, gives a keyboard on which a letter cannot be typed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');

const nine = require(require('#paths').abs('tools.codegen', 'touch-keyboard', 'nine-keys.cjs'));

const ALPHABET = 'abcdefghijklmnopqrstuvwxyz';

test('the borders move until the likeliest words have keys of their own', () => {
	// The even share is a-i, j-q, r-z: « i » hides behind « h ».
	const words = [
		['h', 0.5],
		['i', 0.3],
		['p', 0.1],
		['r', 0.1]
	];
	const groups = nine.alphabetical(3, [words]);
	assert.equal(groups.join(''), ALPHABET);
	assert.deepEqual(groups, ['abcdefgh', 'ijklmnopq', 'rstuvwxyz']);
	assert.ok(Math.abs(nine.found(groups, words, 1) - 0.9) < 1e-12);
	assert.ok(Math.abs(nine.found(groups, words, 2) - 1) < 1e-12);
});

test('two borders move together when neither helps alone', () => {
	// « r » must join « q » to leave « s », but « qr » then hides behind « pk » unless « k » leaves « p ».
	const words = [
		['pk', 0.4],
		['qs', 0.2],
		['qr', 0.3]
	];
	const groups = nine.alphabetical(3, [words]);
	assert.deepEqual(groups, ['abcdefghijk', 'lmnopqr', 'stuvwxyz']);
	assert.ok(Math.abs(nine.found(groups, words, 1) - 0.9) < 1e-12);
});

test('no key is ever left empty', () => {
	// With twenty-five keys only one key may hold two letters, whatever the words ask for.
	const groups = nine.alphabetical(25, [
		[
			['a', 0.5],
			['z', 0.5]
		]
	]);
	assert.equal(groups.join(''), ALPHABET);
	assert.deepEqual(groups.map(({ length }) => length).toSorted(), [...Array(24).fill(1), 2]);
});

test('a gain in one language is worth a smaller loss in the other', () => {
	// The even share is a-m, n-z: moving « m » costs the second language a tenth and gives the first four.
	const groups = nine.alphabetical(2, [
		[
			['m', 0.6],
			['l', 0.4]
		],
		[
			['m', 0.9],
			['n', 0.1]
		]
	]);
	assert.deepEqual(groups, ['abcdefghijkl', 'mnopqrstuvwxyz']);
});

test('words spelled alike without accents count as one', () => {
	assert.deepEqual(
		nine.spellings([
			['Été', 2],
			['ete', 1],
			['l’œuf', 1],
			['a-b', 9]
		]),
		[
			['ete', 0.75],
			['loeuf', 0.25]
		]
	);
});
