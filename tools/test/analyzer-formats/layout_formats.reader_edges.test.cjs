// tools/test/analyzer-formats/layout_formats.reader_edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Formats Reader Edges
 * DESCRIPTION:
 * The rarer shapes of a file: thumbs that type only a space, keys that share a
 * code, several characters on a key, short Kalamine blocks, and KLC sections
 * that are not layout rows.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const F = load('layout_formats.js', 'LAYOUT_FORMATS');
const row = (a = null, b = null, c = null, d = null) => [a, b, c, d];
const key = (id, finger, primary, shift, altGr, shiftAltGr) => ({
	id,
	finger,
	primary,
	shift,
	altGr,
	shiftAltGr
});
const kla = (keyboardType, keys) => F.fromKla({ keyboardType, keys });
const rowsOf = (keyboardType, keys) => kla(keyboardType, keys).layout.rows;

// ====================================
// ======= 1/ KLA thumbs ==============
// ====================================

/** Kla thumbs. */
function klaThumbs() {
	// A space on AltGr alone makes no thumb letter.
	assert.deepStrictEqual(rowsOf('ergodox', [key(66, 5, null, null, ' ')]), {
		Space: row(null, null, ' ')
	});
	// Two thumb letters on a board without big keys, in index order whatever the file's.
	const reversed = kla('matrix', [key(90, 6, 'c'), key(80, 6, 'b'), key(70, 6, 'a')]);
	assert.deepStrictEqual(reversed.layout.rows, { Convert: row('a'), KanaMode: row('b') });
	assert.deepStrictEqual(reversed.unmapped, [{ what: 'key', detail: '90 (c)' }]);
	assert.deepStrictEqual(rowsOf('ergolinear', [key(41, 5, 't'), key(42, 6, 'u')]), {
		NonConvert: row('t'),
		Convert: row('u')
	});
	assert.deepStrictEqual(rowsOf('ergolinear', [key(70, 6, 'b'), key(60, 6, 'a')]), {
		Convert: row('a'),
		KanaMode: row('b')
	});
	// An ErgoDox index with no key of its own takes a free thumb code.
	assert.deepStrictEqual(rowsOf('ergodox', [key(80, 6, 'a')]), { Convert: row('a') });
	// A key with only an AltGr character is no capitals key.
	assert.deepStrictEqual(
		rowsOf('ergodox', [key(67, 5, 'n', null, 'ñ'), key(68, 5, null, null, 'Ñ')]),
		{ NonConvert: row('n', null, 'ñ'), LeftThumbMiddle: row(null, null, 'Ñ') }
	);
	// A key typing a space and a character is not the space bar.
	assert.deepStrictEqual(rowsOf('ergodox', [key(64, 1, 'x', ' ')]), {
		LeftThumbUpperOuter: row('x', ' ')
	});
}

// ====================================
// ======= 2/ KLA places ==============
// ====================================

/** Kla places. */
function klaPlaces() {
	// A negative id is no id: the key stays at its place in the list.
	assert.deepStrictEqual(rowsOf('standard', [{}, key(-5, 1, 'a')]), { Digit1: row('a') });
	// Without ErgoDox thumbs the space index is the space bar, whatever it types.
	assert.deepStrictEqual(rowsOf('standard', [key(56, 1, 'x')]), { Space: row('x') });
	// Two keys on one code add their levels, an empty one erasing nothing.
	assert.deepStrictEqual(rowsOf('ergodox', [key(66, 5, ' ', null, '0'), key(74, 6, ' ', 'S')]), {
		Space: row(' ', 'S', '0')
	});
}

// ====================================
// ======= 3/ Kalamine ================
// ====================================

/** Kalamine. */
function kalamine() {
	const long = F.fromKalamineJson({
		keymap: { KeyA: ['th', '*?', '*!'] },
		deadkeys: { '*^': { ab: 'cd' } }
	});
	assert.deepStrictEqual(long.layout.rows.KeyA, row('th', { dead: 'dead' }, { dead: 'dead_2' }));
	assert.equal(long.layout.dead.circumflex.ab, 'cd');
	// Custom dead keys whose names slug alike are each reported, under their name.
	assert.deepStrictEqual(
		long.unmapped.filter((entry) => entry.what === 'dead_key_rules'),
		[
			{ what: 'dead_key_rules', detail: 'dead_?' },
			{ what: 'dead_key_rules', detail: 'dead_!' }
		]
	);
	// A dead key of no standard accent whose table is empty is reported.
	const empty = F.fromKalamineJson({ keymap: { KeyA: ['*µ'] }, deadkeys: { '*µ': {} } });
	assert.deepStrictEqual(empty.unmapped, [{ what: 'dead_key_rules', detail: 'greek' }]);

	// A block of few short lines types only what it draws.
	const short = F.fromKalamineToml({ full: `\n\n\n\n\n\n${' '.repeat(11)}q` });
	assert.deepStrictEqual(short.layout.rows, { KeyQ: row('q'), Space: row(' ') });
	// A stated AltGr Shift level is kept.
	const stated = F.fromKalamineToml({
		full: `\n\n\n\n\n${' '.repeat(13)}b\n${' '.repeat(13)}a`
	});
	assert.deepStrictEqual(stated.layout.rows.KeyQ, row(null, null, 'a', 'b'));
	// The 1dk column makes its table even without a drawn 1dk key.
	const column = F.fromKalamineToml({ base: `\n\n\n\n\n\n${' '.repeat(11)}a à` });
	assert.deepStrictEqual(column.layout.dead, { odk: { a: 'à', ' ': "'" } });
}

// ====================================
// ======= 4/ XKB and accents =========
// ====================================

/** Xkb and accents. */
function xkbAndAccents() {
	const zero = F.fromXkb('xkb_symbols "a" {\n key <AC01> {[ U0000 ]};\n};');
	assert.deepStrictEqual(zero.layout.rows.KeyA, row('\u0000'));
	// Only a key typing one character is composed, not one already in two parts.
	const parts = { rows: { KeyA: ['a\u0302', ''] }, dead: {} };
	assert.deepStrictEqual(F.composeAccent(parts, 's', 'acute'), { ' ': '´' });
}

// ====================================
// ======= 5/ KLC =====================
// ====================================

/** Klc. */
function klc() {
	const scancodes = { '1e': 'KeyA', '1f': 'KeyS', 20: 'KeyD' };
	const header = 'DESCRIPTION xKBD a "not this"\nKBD   b  "Right name"\n';
	assert.equal(F.fromKlc(`${header}SHIFTSTATE\n0`, {}).layout.name, 'Right name');
	// Indented and blank lines.
	const indented = F.fromKlc(
		'  SHIFTSTATE\n   \n  0\n  1\n  LAYOUT\n  1e A 0 x0041 0041x\n  1f S 0 a 0041',
		scancodes
	);
	assert.deepStrictEqual(indented.layout.rows, {
		KeyA: row('x0041', '0041x'),
		KeyS: row('a', 'A')
	});
	// Lines under another section are no layout rows.
	for (const section of [
		'KEYNAME',
		'KEYNAME_EXT',
		'KEYNAME_DEAD',
		'DESCRIPTIONS',
		'LANGUAGENAMES',
		'ENDKBD'
	]) {
		const out = F.fromKlc(
			`SHIFTSTATE\n0\nLAYOUT\n1e A 0 a\n${section}\n20 D 0 d\n1e A 0 z`,
			scancodes
		);
		assert.deepStrictEqual(out.layout.rows, { KeyA: row('a') }, section);
	}
}

module.exports = async () => {
	klaThumbs();
	klaPlaces();
	kalamine();
	xkbAndAccents();
	klc();
};
