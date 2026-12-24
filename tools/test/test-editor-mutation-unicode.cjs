// tools/test/test-editor-mutation-unicode.cjs

/**
 * ==============================================================================
 * MODULE: Unicode Names Behaviour Tests
 * DESCRIPTION:
 * Runs the package's unicode_names.js in this realm over small tables encoded
 * here the way codegen-unicode-names.cjs encodes the real one, so each rule of
 * the decoder, the names, the search and the lazy loading is checked on data
 * whose expected answer is known.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { runScript, SRC } = require('./lib/layout-editor-package.cjs');

const DECODER = path.join(SRC, 'web', 'layout_editor', 'unicode_names.js');
const DIGITS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

const tests = [];
const test = (name, fn) => tests.push([name, fn]);

/** A number as the table holds it: 5 bits per digit, low first, 32..63 continue. */
function encodeNumber(value) {
	let out = '';
	let rest = value;
	while (rest >= 32) {
		out += DIGITS[32 + (rest % 32)];
		rest = Math.floor(rest / 32);
	}
	return out + DIGITS[rest];
}

/** A table of the codegen's shape from [[point, name]] in code point order. */
function tableOf({ names = [], rules = [], aliases = [], blocks = [], padding = 0 } = {}) {
	// Unused words first, so that word numbers need more than one digit.
	const words = Array.from({ length: padding }, (_, i) => `W${i}`);
	let encoded = '';
	let previous = -1;
	for (const [point, name] of names) {
		encoded += encodeNumber(point - previous - 1);
		for (const word of name.split(' ')) {
			if (!words.includes(word)) words.push(word);
			encoded += encodeNumber(words.indexOf(word) + 1);
		}
		encoded += encodeNumber(0);
		previous = point;
	}
	return { version: '9.9.9', words: words.join(' '), names: encoded, rules, aliases, blocks };
}

/** A fresh decoder over a table (none when data is undefined). */
function load(data) {
	if (data === undefined) delete globalThis.UNICODE_NAMES_DATA;
	else globalThis.UNICODE_NAMES_DATA = data;
	runScript(DECODER);
	return globalThis.UnicodeNames;
}

const found = (answer) => answer.results.map((r) => r.point);

// ==================================
// ==================================
// ======= 1/ Table and names =======
// ==================================
// ==================================

test('explicit names decode with gaps and word numbers of several digits', () => {
	const names = [
		[0, 'ZERO'],
		[1, 'ONE MORE'],
		[33, 'AFTER A GAP'],
		[1057, 'ONE AFTER'],
		[0x1f600, 'FAR AWAY']
	];
	const U = load(tableOf({ names, padding: 1100 }));
	for (const [point, name] of names) assert.equal(U.nameOf(point), name);
	assert.equal(U.nameOf(2), null);
	assert.equal(U.version(), '9.9.9');
});

test('a corrupt or truncated table is refused', () => {
	const data = tableOf({ names: [[65, 'A']] });
	for (const names of ['!', data.names.slice(0, -1)])
		assert.throws(() => load({ ...data, names }).nameOf(65), {
			message: 'unicode_names_corrupt'
		});
});

test('without a table, every answer is refused', () => {
	const U = load(undefined);
	assert.equal(U.available(), false);
	assert.throws(() => U.nameOf(65), { message: 'unicode_names_not_loaded' });
	assert.throws(() => U.version(), { message: 'unicode_names_not_loaded' });
	assert.throws(() => load(null).nameOf(65), { message: 'unicode_names_not_loaded' });
	assert.equal(load(tableOf()).available(), true);
});

test('the table is decoded once', () => {
	const U = load(tableOf({ names: [[65, 'A']] }));
	assert.equal(U.nameOf(65), 'A');
	globalThis.UNICODE_NAMES_DATA = tableOf({ names: [[65, 'B']] });
	assert.equal(U.nameOf(65), 'A');
});

// Jamo short names, Unicode Jamo.txt; an empty one is written "-".
const list = (text) => text.split(' ').map((s) => (s === '-' ? '' : s));
const LEAD = list('G GG N D DD R M B BB S SS - J JJ C K T P H');
const VOWEL = list('A AE YA YAE EO E YEO YE O WA WAE OE YO U WEO WE WI YU EU YI I');
const TRAIL = list('- G GG GS N NJ NH D L LG LM LB LS LT LP LH M B BS S SS NG J C K T P H');

test('Hangul syllables are composed from their three jamo', () => {
	assert.deepEqual([LEAD.length, VOWEL.length, TRAIL.length], [19, 21, 28]);
	const U = load(tableOf({ rules: [[0xac00, 0xd7a3, 'hangul']] }));
	const name = (l, v, tail) => U.nameOf(0xac00 + l * 588 + v * 28 + tail);
	LEAD.forEach((l, i) => assert.equal(name(i, 1, 1), `HANGUL SYLLABLE ${l}AEG`));
	VOWEL.forEach((v, i) => assert.equal(name(2, i, 4), `HANGUL SYLLABLE N${v}N`));
	TRAIL.forEach((tail, i) => assert.equal(name(18, 20, i), `HANGUL SYLLABLE HI${tail}`));
});

test('numbered runs: hexadecimal and decimal names, bounds included', () => {
	const U = load(
		tableOf({
			rules: [
				[0x41, 0x43, 'hex', 'IDEO-'],
				[0x100, 0x102, 'decimal', 'PART-', '009']
			]
		})
	);
	assert.equal(U.nameOf(0x40), null);
	assert.equal(U.nameOf(0x41), 'IDEO-0041');
	assert.equal(U.nameOf(0x43), 'IDEO-0043');
	assert.equal(U.nameOf(0x44), null);
	assert.equal(U.nameOf(0x100), 'PART-009');
	assert.equal(U.nameOf(0x102), 'PART-011');
});

test('a code point without a name takes its first control alias', () => {
	const U = load(
		tableOf({
			names: [[65, 'A']],
			aliases: [
				[10, 'LF', 'abbreviation'],
				[10, 'LINE FEED', 'control'],
				[10, 'NEW LINE', 'control'],
				[11, 'VT', 'abbreviation'],
				[65, 'CTRL A', 'control']
			]
		})
	);
	assert.equal(U.nameOf(10), 'LINE FEED');
	assert.equal(U.nameOf(11), null);
	assert.equal(U.nameOf(12), null);
	assert.equal(U.nameOf(65), 'A');
	assert.deepEqual(U.aliasesOf(11), [{ alias: 'VT', type: 'abbreviation' }]);
	assert.deepEqual(
		U.aliasesOf(10).map((a) => a.alias),
		['LF', 'LINE FEED', 'NEW LINE']
	);
	assert.deepEqual(U.aliasesOf(12), []);
	// The caller gets a copy.
	U.aliasesOf(11).push('x');
	assert.equal(U.aliasesOf(11).length, 1);
});

test('blocks, and what the magnifier shows of a text', () => {
	const U = load(
		tableOf({
			names: [[65, 'A']],
			blocks: [
				[0, 127, 'Basic'],
				[0x1f600, 0x1f64f, 'Faces']
			]
		})
	);
	assert.equal(U.blockOf(0), 'Basic');
	assert.equal(U.blockOf(127), 'Basic');
	assert.equal(U.blockOf(128), null);
	assert.equal(U.blockOf(0x1f600), 'Faces');
	assert.deepEqual(U.blocks(), [
		{ from: 0, to: 127, name: 'Basic' },
		{ from: 0x1f600, to: 0x1f64f, name: 'Faces' }
	]);
	assert.deepEqual(U.describe('A\u{1F600}'), [
		{ char: 'A', point: 65, code: 'U+0041', name: 'A', block: 'Basic' },
		{ char: '\u{1F600}', point: 0x1f600, code: 'U+1F600', name: null, block: 'Faces' }
	]);
	assert.deepEqual(U.describe(''), []);
	assert.deepEqual(U.describe(undefined), []);
	assert.equal(U.codeLabel(0xa), 'U+000A');
	assert.equal(U.codeLabel(0x10abc), 'U+10ABC');
});

// =========================
// =========================
// ======= 2/ Search =======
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
// ===============================
// ======= 3/ Lazy loading =======
// ===============================
// ===============================

const NOT_LOADED = { message: 'unicode_names_not_loaded' };
const SCRIPT_URL = 'https://host.example/ui/layout_editor/unicode_names.js';

/** A page: the decoder's own script element and a head that records appends. */
function page(currentScript) {
	const appended = [];
	globalThis.document = {
		currentScript,
		createElement: (tag) => ({ tagName: tag.toUpperCase() }),
		head: { append: (node) => appended.push(node) }
	};
	return appended;
}

test('with the table in the page, there is nothing to load', async () => {
	const appended = page({ src: SCRIPT_URL });
	await load(tableOf()).ensure();
	assert.equal(appended.length, 0);
});

test('without a page or its script address, loading is refused', async () => {
	delete globalThis.document;
	await assert.rejects(load(undefined).ensure(), NOT_LOADED);
	for (const current of [null, {}, { src: '' }]) {
		const appended = page(current);
		await assert.rejects(load(undefined).ensure(), NOT_LOADED);
		assert.equal(appended.length, 0);
	}
	page({ src: SCRIPT_URL });
	const U = load(undefined);
	delete globalThis.document;
	await assert.rejects(U.ensure(), NOT_LOADED);
});

test('the table is loaded once, from beside the decoder', async () => {
	const appended = page({ src: SCRIPT_URL });
	const U = load(undefined);
	const first = U.ensure();
	assert.equal(U.ensure(), first);
	assert.equal(appended.length, 1);
	const [script] = appended;
	assert.equal(script.tagName, 'SCRIPT');
	assert.equal(script.src, 'https://host.example/ui/layout_editor/_generated/unicode_names.js');
	globalThis.UNICODE_NAMES_DATA = tableOf();
	script.onload();
	await first;
});

test('a script that brings no table is a failure', async () => {
	const appended = page({ src: SCRIPT_URL });
	const loading = load(undefined).ensure();
	appended[0].onload();
	await assert.rejects(loading, NOT_LOADED);
});

test('a failed download is tried again', async () => {
	const appended = page({ src: SCRIPT_URL });
	const U = load(undefined);
	const first = U.ensure();
	appended[0].onerror();
	await assert.rejects(first, NOT_LOADED);
	const second = U.ensure();
	assert.equal(appended.length, 2);
	globalThis.UNICODE_NAMES_DATA = tableOf();
	appended[1].onload();
	await second;
});

// =========================
// =========================
// ======= 4/ Runner =======
// =========================
// =========================

// A promise that never settles ends node quietly: the run passes only at its end.
process.exitCode = 1;
(async () => {
	for (const [name, fn] of tests) {
		delete globalThis.document;
		try {
			await fn();
		} catch (error) {
			console.error(`not ok - ${name}`);
			throw error;
		}
	}
	console.log(`ok - ${tests.length} Unicode names behaviour tests`);
	process.exitCode = 0;
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
