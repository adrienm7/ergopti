// tools/test/analyzer-formats/layout_formats.kla_reader.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Formats KLA Reader
 * DESCRIPTION:
 * What a Keyboard Layout Analyzer JSON types once read: its cells, the key each
 * index is, and where the thumb keys of a thumb-letter file go.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const F = load('layout_formats.js', 'LAYOUT_FORMATS');

/** A file: « index: [primary, shift, altGr, shiftAltGr, finger] ». */
const file = (type, keys, label) => ({
	keyboardType: type,
	label,
	keys: Object.entries(keys).map(([id, [primary, shift, altGr, shiftAltGr, finger]]) => ({
		id: Number(id),
		primary,
		shift,
		altGr,
		shiftAltGr,
		finger: finger === undefined ? 1 : finger
	}))
});
const read = (type, keys) => F.fromKla(file(type, keys));
const row = (a = null, b = null, c = null, d = null) => [a, b, c, d];
const thumb = (primary, finger, shift, altGr, shiftAltGr) => [
	primary,
	shift,
	altGr,
	shiftAltGr,
	finger
];
const L = (primary, shift, altGr, shiftAltGr) => thumb(primary, 5, shift, altGr, shiftAltGr);
const R = (primary, shift, altGr, shiftAltGr) => thumb(primary, 6, shift, altGr, shiftAltGr);
/** The code → cells of a read, and the unmapped details. */
const result = (type, keys) => {
	const out = read(type, keys);
	return {
		rows: out.layout.rows,
		lost: out.unmapped.map((entry) => {
			assert.equal(entry.what, 'key');
			return entry.detail;
		})
	};
};
const check = (name, type, keys, rows, lost = []) =>
	assert.deepStrictEqual(result(type, keys), { rows, lost }, name);

// ====================================
// ======= 1/ The file ================
// ====================================

/** The file. */
function theFile() {
	const named = F.fromKla({ keyboardType: 'standard', label: 'My Layout', keys: [] });
	assert.equal(named.format, 'kla');
	assert.equal(named.layout.name, 'My Layout');
	assert.equal(named.layout.id, 'my_layout');
	for (const label of [undefined, '', 5]) {
		const unnamed = F.fromKla({ keyboardType: 'standard', label, keys: [] });
		assert.equal(unnamed.layout.name, 'KLA layout', String(label));
		assert.equal(unnamed.layout.id, 'kla_layout');
	}
	for (const json of [null, undefined, {}, { keys: 'no' }])
		assert.throws(() => F.fromKla(json), { code: 'format_invalid', detail: 'keys' });
	assert.throws(() => F.fromKla({ keyboardType: 'dvorak', keys: [] }), {
		code: 'format_unsupported_board',
		detail: 'dvorak'
	});
	for (const bad of [null, 'a', 3])
		assert.throws(() => F.fromKla({ keyboardType: 'standard', keys: [{}, bad] }), {
			code: 'format_invalid',
			detail: 'keys[1]'
		});
	// A key sits at its id when it has one (the last one wins), else at its place.
	const placed = F.fromKla({
		keyboardType: 'standard',
		keys: [
			{ primary: 'a', id: -1, finger: 1 },
			{ primary: 'b', id: '4', finger: 1 },
			{ primary: 'c', id: 29 },
			{ primary: 'd', id: 29 },
			{ primary: 'e', id: 0 }
		]
	});
	assert.deepStrictEqual(placed.layout.rows, {
		Digit1: row('b'),
		KeyA: row('d'),
		Backquote: row('e')
	});
}

// ====================================
// ======= 2/ Cells ===================
// ====================================

/** Cells. */
function cells() {
	const cell = (value) => {
		const out = read('standard', { 29: [value, 'S'] });
		return out.layout.rows.KeyA[0];
	};
	for (const value of [undefined, null, -1, '', -2, 0, 31, 127, 140, 159, 0x110000, 65.5, true])
		assert.equal(cell(value), null, `cell ${value}`);
	assert.equal(cell(32), ' ');
	assert.equal(cell(126), '~');
	assert.equal(cell(160), '\u00a0');
	assert.equal(cell(0x10ffff), '\u{10ffff}');
	assert.equal(cell('65'), '65');
	check('four fields', 'standard', { 29: ['a', 'A', 'b', 'B'] }, { KeyA: row('a', 'A', 'b', 'B') });
	// A key with no cell at all is left out without a word.
	check('empty key', 'standard', { 99: [-1] }, {});
	// A key with no place names what it types.
	check('lost key', 'standard', { 99: ['a', null, 'b'] }, {}, ['99 (a b)']);
	// An index without a code is no space bar outside the ErgoDox thumbs.
	check('space without a place', 'standard', { 99: [' '] }, {}, ['99 ( )']);
}

// ====================================
// ======= 3/ The space bar ===========
// ====================================

/** The space bar. */
function theSpaceBar() {
	check('space bar', 'matrix', { 56: ['x'] }, { Space: row('x') });
	check('ergodox space bar', 'ergodox', { 66: thumb(' ', 5) }, { Space: row(' ') });
	// The AltGr level of a space key makes no thumb letter.
	check(
		'space with AltGr',
		'ergodox',
		{ 66: thumb(' ', 5, -1, '0') },
		{ Space: row(' ', null, '0') }
	);
	// An ErgoDox space index that types no space is not the space bar.
	check('enter on 66', 'ergodox', { 66: ['\n'] }, {}, ['66 (\n)']);
}

// ====================================
// ======= 4/ ErgoDox keys ============
// ====================================

/** Ergodox keys. */
function ergodoxKeys() {
	check('thumb index', 'ergodox', { 64: ['x'] }, { LeftThumbUpperOuter: row('x') });
	check('action signs', 'ergodox', { 64: ['⌦', '⇞'] }, {}, ['64 (⌦ ⇞)']);
	check(
		'sign and letter',
		'ergodox',
		{ 64: ['⌦', 'a'] },
		{
			LeftThumbUpperOuter: row('⌦', 'a')
		}
	);
	check('space only', 'ergodox', { 64: [' '] }, { Space: row(' ') });
	check('AltGr key', 'ergodox', { 75: ['x'] }, {}, ['75 (x)']);
}

// ====================================
// ======= 5/ Thumb-letter files ======
// ====================================

/** Thumb letter files. */
function thumbLetterFiles() {
	check(
		'the space follows its thumb',
		'ergodox',
		{ 66: thumb(' ', 6), 67: L('e', 'E') },
		{ Convert: row(' '), NonConvert: row('e', 'E') }
	);
	// Only the base letter of a thumb makes the mode; a finger key is no thumb.
	check(
		'letter on AltGr only',
		'ergodox',
		{ 66: thumb(null, 5, null, 'x') },
		{ NonConvert: row(null, null, 'x') }
	);
	check(
		'finger key',
		'ergodox',
		{ 29: L('a'), 66: thumb(' ', 5) },
		{
			KeyA: row('a'),
			Space: row(' ')
		}
	);
	// Letters, marks, digits, punctuation and several of them type; signs do not.
	for (const typed of ['th', '\u0301', '7', '!', 'a b'])
		check(`thumb ${typed}`, 'ergodox', { 66: L(typed) }, { NonConvert: row(typed) });
	for (const typed of ['+', 'a⌦', '⌦a'])
		check(`no thumb ${typed}`, 'ergodox', { 66: L(typed) }, {}, [`66 (${typed})`]);
	// In the mode, the space bar's indexes are the thumbs'.
	check('spare space', 'ergodox', { 67: L('e'), 74: [' '] }, { NonConvert: row('e') }, ['74 ( )']);
	check('spare letter on matrix', 'matrix', { 70: L('e'), 56: ['y'] }, { NonConvert: row('e') }, [
		'56 (y)'
	]);
	// A thumb code already taken is no place for another key.
	check('code taken', 'ergodox', { 66: L('e'), 67: ['y'] }, { NonConvert: row('e') }, ['67 (y)']);
	check(
		'code free',
		'ergodox',
		{ 64: L('e'), 67: ['y'] },
		{
			LeftThumbUpperOuter: row('e'),
			NonConvert: row('y')
		}
	);
	check(
		'spare thumb letter',
		'ergodox',
		{ 64: L('e'), 68: ['y'] },
		{
			LeftThumbUpperOuter: row('e'),
			LeftThumbMiddle: row('y')
		}
	);
}

/** Thumb codes. */
function thumbCodes() {
	// Matrix and ergolinear: the thumb's codes in index order, none beyond them.
	check(
		'matrix thumbs',
		'matrix',
		{ 90: R('c'), 80: R('b'), 70: R('a'), 71: L('d'), 72: L('e') },
		{ Convert: row('a'), KanaMode: row('b'), NonConvert: row('d') },
		['72 (e)', '90 (c)']
	);
	check('ergolinear thumb', 'ergolinear', { 41: L('t') }, { NonConvert: row('t') });

	// ErgoDox: a key keeps its own thumb code, or a board-only one.
	check(
		'own codes',
		'ergodox',
		{ 67: L('a'), 68: L('b'), 73: R('c'), 74: R('d'), 71: R('e') },
		{
			NonConvert: row('a'),
			LeftThumbMiddle: row('b'),
			KanaMode: row('c'),
			Convert: row('d'),
			RightThumbUpperOuter: row('e')
		}
	);
	// Another hand's key, the space key or AltGr's take the codes left free.
	check('wrong hand', 'ergodox', { 74: L('a') }, { NonConvert: row('a') });
	check('space key letter', 'ergodox', { 66: L('a') }, { NonConvert: row('a') });
	check('AltGr key letter', 'ergodox', { 75: R('a') }, { Convert: row('a') });
	check(
		'Convert free',
		'ergodox',
		{ 73: R('a'), 66: R('b') },
		{
			KanaMode: row('a'),
			Convert: row('b')
		}
	);
	check(
		'KanaMode free',
		'ergodox',
		{ 74: R('a'), 66: R('b') },
		{
			Convert: row('a'),
			KanaMode: row('b')
		}
	);
	// A big key is served before a small one.
	// The small one left without a code keeps its own.
	check(
		'big first',
		'ergodox',
		{ 73: L('a'), 74: L('b') },
		{
			NonConvert: row('b'),
			KanaMode: row('a')
		}
	);
	// No code left: the space key keeps Space, AltGr's its mod-tap, others none.
	check(
		'left over space',
		'ergodox',
		{ 66: L('u'), 67: L('a') },
		{
			NonConvert: row('a'),
			Space: row('u')
		}
	);
	check(
		'mod-tap',
		'ergodox',
		{ 73: R('a'), 74: R('b'), 75: R('d'), 80: R('e') },
		{ KanaMode: row('a'), Convert: row('b'), RightThumbOuter: row('d') },
		['80 (e)']
	);
}

// ====================================
// ======= 6/ Capitals keys ===========
// ====================================

/** Capitals keys. */
function capitalsKeys() {
	const merged = { NonConvert: row('n', 'N', 'ñ', 'Ñ') };
	check('capitals', 'ergodox', { 67: L('n', null, 'ñ'), 68: L('N', null, 'Ñ') }, merged);
	check('capitals first', 'ergodox', { 68: L('N', null, 'Ñ'), 67: L('n', null, 'ñ') }, merged);
	check(
		'capital without AltGr',
		'ergodox',
		{ 67: L('n', null, 'ñ'), 68: L('N') },
		{
			NonConvert: row('n', 'N', 'ñ')
		}
	);
	check(
		'AltGr the capital alone has',
		'ergodox',
		{ 67: L('n'), 68: L('N', null, 'Ñ') },
		{
			NonConvert: row('n'),
			LeftThumbMiddle: row('N', null, 'Ñ')
		}
	);
	check(
		'AltGr not its capital',
		'ergodox',
		{ 67: L('n', null, 'ñ'), 68: L('N', null, 'x') },
		{
			NonConvert: row('n', null, 'ñ'),
			LeftThumbMiddle: row('N', null, 'x')
		}
	);
	// Only a key of capitals alone becomes a Shift, of a key with an empty Shift.
	for (const [name, lower, capital] of [
		['capital with Shift', L('n'), L('N', 'x')],
		['capital with Shift+AltGr', L('n'), L('N', null, null, 'x')],
		['lower with Shift', L('n', 'x'), L('N')],
		['lower with Shift+AltGr', L('n', null, null, 'x'), L('N')],
		['the same character', L('1'), L('1')]
	]) {
		const out = result('ergodox', { 67: lower, 68: capital });
		assert.ok(out.rows.LeftThumbMiddle, name);
		assert.equal(out.rows.LeftThumbMiddle[0], capital[0], name);
		assert.deepStrictEqual(
			out.rows.NonConvert.slice(),
			[lower[0], lower[1] ?? null, null, lower[3] ?? null],
			name
		);
	}
	// Another hand's letter takes no capital.
	check(
		'other hand',
		'ergodox',
		{ 67: L('n'), 71: R('N') },
		{
			NonConvert: row('n'),
			RightThumbUpperOuter: row('N')
		}
	);
	// Two keys of the same letter: the big one takes the Shift.
	for (const [hand, small, big, code] of [
		[L, 65, 66, 'NonConvert'],
		[L, 65, 67, 'NonConvert'],
		[R, 70, 74, 'Convert'],
		[R, 70, 75, 'Convert']
	]) {
		const out = result('ergodox', {
			[small]: hand('n'),
			[big]: hand('n'),
			[hand === L ? 68 : 71]: hand('N')
		});
		assert.deepStrictEqual(out.rows[code], row('n', 'N'), `big key ${big}`);
		const smallCode = small === 65 ? 'LeftThumbUpperInner' : 'RightThumbUpperInner';
		assert.deepStrictEqual(out.rows[smallCode], row('n'), `small key ${small}`);
	}
}

module.exports = async () => {
	theFile();
	cells();
	theSpaceBar();
	ergodoxKeys();
	thumbLetterFiles();
	thumbCodes();
	capitalsKeys();
};
