// tools/test/tools-codegen/m-s/nine-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Letters On Nine Keys Tests
 * DESCRIPTION:
 * How nine-keys.cjs reads the words, how often it finds the one meant, and how it
 * moves the borders between the keys of the alphabet.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { board, tool } = require('../helpers/touch-boards.cjs');

const { alphabetical, found, spellings } = tool('nine-keys.cjs');
const { words } = tool('language-counts.cjs');

const LETTERS = 'abcdefghijklmnopqrstuvwxyz';

test('the words lose their accents, their capitals, their apostrophes and their ligatures', () => {
	const read = (word) => spellings([[word, 1]]).map(([text]) => text);
	assert.deepEqual(read('Été'), ['ete']);
	assert.deepEqual(read("aujourd'hui"), ['aujourdhui']);
	assert.deepEqual(read('l’eau’s'), ['leaus']);
	assert.deepEqual(read('Œuvrœ'), ['oeuvroe']);
	assert.deepEqual(read('Ænææ'), ['aenaeae']);
	assert.deepEqual(read('garçons'), ['garcons']);
	for (const word of ['mp3', '3d', 'c-à-d', '']) assert.deepEqual(read(word), [], word);
});

test('the words spelled alike share one weight, and the weights are parts of a whole', () => {
	assert.deepEqual(
		spellings([
			['a', 3],
			['x2', 100],
			['b', 4],
			['à', 1]
		]),
		[
			['a', 0.5],
			['b', 0.5]
		]
	);
});

test('a word is found when it is among the likeliest of its keys', () => {
	const groups = ['abc', 'def'];
	const list = [
		['ad', 0.1],
		['be', 0.3],
		['cf', 0.2],
		['da', 0.4]
	];
	const share = (among) => Math.round(found(groups, list, among) * 1000) / 1000;
	assert.deepEqual([1, 2, 3].map(share), [0.7, 0.9, 1]);
});

const shared = (keys, ...languages) => alphabetical(keys, languages).join(' ');

test('without a word to tell apart, the keys have as many letters as each other', () => {
	assert.equal(shared(2, []), 'abcdefghijklm nopqrstuvwxyz');
	assert.equal(shared(3, []), 'abcdefghi jklmnopq rstuvwxyz');
	assert.equal(shared(4, []), 'abcdefg hijklm nopqrst uvwxyz');
});

test('a border moves one or two letters to tell two words apart, and again while it helps', () => {
	const pair = (a, b) => [
		[a, 0.6],
		[b, 0.4]
	];
	assert.equal(shared(2, pair('l', 'm')), 'abcdefghijkl mnopqrstuvwxyz');
	assert.equal(shared(2, pair('k', 'l')), 'abcdefghijk lmnopqrstuvwxyz');
	assert.equal(shared(2, pair('n', 'o')), 'abcdefghijklmn opqrstuvwxyz');
	assert.equal(shared(2, pair('o', 'p')), 'abcdefghijklmno pqrstuvwxyz');
	assert.equal(shared(2, pair('j', 'k')), 'abcdefghijklm nopqrstuvwxyz', 'three letters away');
	const twice = [
		['i', 0.35],
		['j', 0.35],
		['l', 0.3]
	];
	assert.equal(shared(2, twice), 'abcdefghi jklmnopqrstuvwxyz');
});

test('the first key may keep one letter only', () => {
	const [first] = alphabetical(13, [
		[
			['a', 0.6],
			['b', 0.4]
		]
	]);
	assert.equal(first, 'a');
});

test('two borders move together when neither helps alone', () => {
	// The second border has two places as good: the first one looked at stays.
	const list = [
		['h', 0.4],
		['i', 0.3],
		['q', 0.3]
	];
	assert.equal(shared(3, list), 'abcdefgh ijklmno pqrstuvwxyz');
});

test('of two moves as good, the one toward the start of the alphabet is kept', () => {
	const even = ['l', 'm', 'nn', 'oo'].map((text) => [text, 0.25]);
	assert.equal(shared(2, even), 'abcdefghijkl mnopqrstuvwxyz');
	// « hh » is told from « gg » and from « pp » by two moves, « i » from « h » by one, never both.
	const either = [
		['gg', 0.2],
		['hh', 0.15],
		['pp', 0.15],
		['h', 0.35],
		['i', 0.15]
	];
	assert.equal(shared(3, either), 'abcdefg hijklmno pqrstuvwxyz');
});

test('the languages count alike, and only the words most used are read', () => {
	const apart = (a, b, weight) => [
		[a, 1 - weight],
		[b, weight]
	];
	assert.equal(
		shared(2, apart('l', 'm', 0.2), apart('n', 'o', 0.3)),
		'abcdefghijklmn opqrstuvwxyz'
	);
	assert.equal(
		shared(2, apart('l', 'm', 0.3), apart('n', 'o', 0.2)),
		'abcdefghijkl mnopqrstuvwxyz'
	);
	const rare = Array.from({ length: 5998 }, () => ['a', 0]);
	const last = (extra) => shared(2, [...rare, ...extra, ['l', 0.6], ['m', 0.4]]);
	assert.equal(last([]), 'abcdefghijkl mnopqrstuvwxyz');
	assert.equal(last([['a', 0]]), 'abcdefghijklm nopqrstuvwxyz');
});

test('no key is left without a letter, even where a rounding makes it look better', () => {
	// Two letters on one key add these weights in another order, which gives a little more.
	const trap = (first, second, others) => [
		[first, 1e-30],
		[others[0], 0.1],
		[others[1], 0.4],
		[second, 0.2]
	];
	assert.ok(0.2 + 0.1 + 0.4 > 0.1 + 0.4 + 0.2);
	for (const list of [trap('a', 'b', 'mn'), trap('b', 'c', 'mn'), trap('y', 'z', 'mn')])
		assert.deepEqual(alphabetical(26, [list]), [...LETTERS]);
});

test('the nine keys of the phones are the best share of the words of both languages', () => {
	const groups = board('board-nine')
		.keys.filter(({ does }) => !does)
		.map(({ tap }) => tap);
	const languages = ['fr', 'en'].map((language) => spellings(words(language)).slice(0, 6000));
	const value = (list) => languages.reduce((sum, all) => sum + found(list, all, 1), 0);
	const kept = value(groups);
	for (let i = 1; i < groups.length; i++)
		for (const [from, to] of [
			[i - 1, i],
			[i, i - 1]
		]) {
			if (groups[from].length < 2) continue;
			const moved = [...groups];
			const letter = from < to ? groups[from].at(-1) : groups[from][0];
			moved[from] = groups[from].replace(letter, '');
			moved[to] = from < to ? letter + groups[to] : groups[to] + letter;
			assert.ok(value(moved) <= kept, `${letter} is better with ${groups[to]}`);
		}
});
