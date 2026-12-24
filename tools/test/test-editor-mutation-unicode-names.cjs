// tools/test/test-editor-mutation-unicode-names.cjs

/**
 * ==============================================================================
 * MODULE: Unicode Names Table Tests
 * DESCRIPTION:
 * Runs the package's unicode_names.js in this realm over small tables whose
 * expected answers are known, and checks
 * the decoder, the names and the lazy loading of the table.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { tableOf, load } = require('./lib/editor-mutation-unicode.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('Unicode names table tests', () => delete globalThis.document);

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

// ===============================
// ===============================
// ======= 2/ Lazy loading =======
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

run();
