// tools/test/test-editor-mutation-unicode-search.cjs

/**
 * ==============================================================================
 * MODULE: Unicode Names Search Tests
 * DESCRIPTION:
 * Runs the package's unicode_names.js in this realm over small tables whose
 * expected answers are known, and checks
 * the search over names, aliases and code points.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { tableOf, load, found } = require('./lib/editor-mutation-unicode.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('Unicode names search tests', () => delete globalThis.document);

// =========================
// =========================
// ======= 1/ Search =======
// =========================
// =========================

test('words all match, in any case, anywhere in a name', () => {
	const U = load(
		tableOf({
			names: [
				[0x100, 'LATIN SMALL E'],
				[0x101, 'GREEK SMALL ETA'],
				[0x102, 'LATIN BIG E']
			]
		})
	);
	assert.deepEqual(found(U.search('small latin')), [0x100]);
	assert.deepEqual(found(U.search('  mal  ')), [0x100, 0x101]);
	assert.deepEqual(U.search('eta'), {
		results: [{ point: 0x101, char: '\u0101', code: 'U+0101', name: 'GREEK SMALL ETA' }],
		truncated: false
	});
	assert.deepEqual(U.search('nothing'), { results: [], truncated: false });
});

test('a blank query finds nothing', () => {
	const U = load(
		tableOf({
			names: [
				[65, 'A'],
				[66, 'UNDEFINED B'],
				[67, 'STRYKER WAS HERE!']
			]
		})
	);
	for (const query of ['', '   ', undefined, null])
		assert.deepEqual(U.search(query), { results: [], truncated: false });
});

test('a wildcard term covers whole words, * any run and ? one character', () => {
	const U = load(
		tableOf({
			names: [
				[0x100, 'BETA'],
				[0x101, 'ZETA SIGN'],
				[0x102, 'SIGN THETA'],
				[0x103, 'BETAX'],
				[0x104, 'XBETA'],
				[0x105, 'HYPHEN-ETA-MARK'],
				[0x106, 'ETA']
			]
		})
	);
	assert.deepEqual(found(U.search('?eta')), [0x100, 0x101]);
	assert.deepEqual(found(U.search('eta?')), []);
	assert.deepEqual(found(U.search('bet?')), [0x100]);
	assert.deepEqual(found(U.search('*eta')), [0x100, 0x101, 0x102, 0x104, 0x105, 0x106]);
	assert.deepEqual(found(U.search('x*')), [0x104]);
	assert.deepEqual(found(U.search('s*n th*a')), [0x102]);
	// A lone star is every name, the end of the table included.
	assert.deepEqual(found(U.search('*')), [0x100, 0x101, 0x102, 0x103, 0x104, 0x105, 0x106]);
});

test('the characters a regular expression reads are literal in a query', () => {
	const specials = ['.', '+', '^', '$', '{', '}', '(', ')', '|', '[', ']', '\\'];
	const names = [[0x100, 'AAB AB']];
	specials.forEach((c, i) => names.push([0x200 + i, `A${c}B`]));
	const U = load(tableOf({ names }));
	specials.forEach((c, i) => {
		assert.deepEqual(found(U.search(`A${c}B`)), [0x200 + i], c);
	});
});

test('a code point or a glyph finds its character first', () => {
	const U = load(
		tableOf({
			names: [
				[0x2b, 'PLUS A+B'],
				[0x41, 'LATIN A'],
				[0xe9, 'E ACUTE'],
				[0x200, 'ALSO +'],
				[0x1f600, 'FACE']
			]
		})
	);
	for (const query of ['U+41', 'U+000041', '0x41', ' U+0041 '])
		assert.deepEqual(U.search(query), {
			results: [{ point: 0x41, char: 'A', code: 'U+0041', name: 'LATIN A' }],
			truncated: false
		});
	assert.deepEqual(found(U.search('0xe9')), [0xe9]);
	assert.deepEqual(found(U.search('é')), [0xe9]);
	assert.deepEqual(found(U.search('\u{1F600}')), [0x1f600]);
	// One ASCII letter, digit or wildcard is a word, not a glyph.
	assert.deepEqual(found(U.search('a')), [0x2b, 0x41, 0xe9, 0x200, 0x1f600]);
	assert.deepEqual(found(U.search('7')), []);
	// Two characters are words.
	assert.deepEqual(found(U.search('é!')), []);
	for (const query of ['xU+41', 'U+41x', 'U+0000041', '0x110000', 'U+'])
		assert.deepEqual(found(U.search(query)), [], query);
	// The glyph is listed once even when its own name matches it.
	assert.deepEqual(found(U.search('+')), [0x2b, 0x200]);
	assert.deepEqual(U.search('+', 2).truncated, false);
});

test('an unnamed code point is listed with no name, a surrogate not at all', () => {
	const U = load(tableOf());
	assert.deepEqual(U.search('U+10FFFF').results, [
		{ point: 0x10ffff, char: '\u{10FFFF}', code: 'U+10FFFF', name: '' }
	]);
	assert.deepEqual(found(U.search('U+D7FF')), [0xd7ff]);
	assert.deepEqual(found(U.search('U+D800')), []);
	assert.deepEqual(found(U.search('U+DBFF')), []);
	assert.deepEqual(found(U.search('U+DFFF')), []);
	assert.deepEqual(found(U.search('\uD800')), []);
	assert.deepEqual(found(U.search('U+E000')), [0xe000]);
});

test('numbered runs and explicit names are searched in code point order', () => {
	const U = load(
		tableOf({
			names: [
				[0x20, 'KIN ONE'],
				[0x50, 'KIN TWO']
			],
			rules: [
				[0x10, 0x11, 'hex', 'KIN-'],
				[0x30, 0x31, 'hex', 'KIN-'],
				[0x40, 0x40, 'hex', 'KIN-'],
				[0x60, 0x61, 'hex', 'KIN-']
			]
		})
	);
	assert.deepEqual(
		U.search('kin').results.map((r) => [r.point, r.name]),
		[
			[0x10, 'KIN-0010'],
			[0x11, 'KIN-0011'],
			[0x20, 'KIN ONE'],
			[0x30, 'KIN-0030'],
			[0x31, 'KIN-0031'],
			[0x40, 'KIN-0040'],
			[0x50, 'KIN TWO'],
			[0x60, 'KIN-0060'],
			[0x61, 'KIN-0061']
		]
	);
});

test('aliases are searched, of named and of unnamed code points', () => {
	const U = load(
		tableOf({
			names: [[0xa0, 'NO-BREAK SPACE']],
			aliases: [
				[0xa0, 'NBSP', 'abbreviation'],
				[0x85, 'NEL', 'abbreviation'],
				[0x85, 'NEXT LINE', 'control'],
				[0x07, 'BEL', 'abbreviation']
			]
		})
	);
	assert.deepEqual(U.search('nbsp').results, [
		{ point: 0xa0, char: '\u00a0', code: 'U+00A0', name: 'NO-BREAK SPACE' }
	]);
	// A control reads by its control alias, another by the alias that matched.
	assert.deepEqual(
		U.search('nel').results.map((r) => [r.point, r.name]),
		[[0x85, 'NEXT LINE']]
	);
	assert.deepEqual(
		U.search('el').results.map((r) => [r.point, r.name]),
		[
			[0x07, 'BEL'],
			[0x85, 'NEXT LINE']
		]
	);
	assert.deepEqual(U.search('el', 2).truncated, false);
	const one = U.search('el', 1);
	assert.deepEqual(found(one), [0x07]);
	assert.equal(one.truncated, true);
});

test('the result cap: 1000 by default, between 1 and 20000', () => {
	const U = load(tableOf({ rules: [[0x1000, 0x1000 + 20004, 'hex', 'KIN-']] }));
	assert.equal(U.DEFAULT_LIMIT, 1000);
	assert.equal(U.MAX_LIMIT, 20000);
	const count = (limit) => U.search('kin', limit).results.length;
	for (const limit of [undefined, 0, NaN, 'x']) assert.equal(count(limit), 1000, String(limit));
	assert.equal(count(-5), 1);
	assert.equal(count(2.7), 2);
	assert.equal(count('3'), 3);
	assert.equal(count(1e9), 20000);
	assert.equal(U.search('kin', 3).truncated, true);
	assert.deepEqual(found(U.search('kin', 3)), [0x1000, 0x1001, 0x1002]);
});

test('a search that fills the cap exactly is not truncated', () => {
	const U = load(
		tableOf({
			names: [
				[1, 'KIN'],
				[2, 'KIN']
			]
		})
	);
	assert.equal(U.search('kin', 2).truncated, false);
	assert.equal(U.search('kin', 1).truncated, true);
});

// ===============================

run();
