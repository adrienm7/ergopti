// tools/test/analyzer-formats/layout_formats.other_readers.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Formats KLC, Rows And Other Readers
 * DESCRIPTION:
 * What the KLC, rows, cyanophage and Kawalyzer readers make of a file, and
 * the words a layout's levels take.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const TAB = 'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight';
const HOME = 'KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote Backslash';
const BOTTOM = 'KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash';

const F = load('layout_formats.js', 'LAYOUT_FORMATS');
const row = (a = null, b = null, c = null, d = null) => [a, b, c, d];
const invalid = (detail) => ({ code: 'format_invalid', detail });

// ====================================
// ======= 1/ KLC =====================
// ====================================

/** Klc. */
function klc() {
	const scancodes = { '1e': 'KeyA', '1f': 'KeyS' };
	const klc = [
		'KBD\ttest  "My KLC"',
		'SHIFTSTATE',
		'0 //Column 4',
		'1',
		'2',
		'6',
		'7',
		'LAYOUT',
		'1E A 0 a 0041 ctl 00e9 %% // comment',
		'1f S 0 005e@ ^@ x -1 -1',
		'99 Z 0 z',
		'DEADKEY 005e',
		'0061 00e2',
		'0065 0060@ // chained',
		'single',
		'LIGATURE',
		'1E 6 0066 0066',
		'ENDKBD'
	].join('\r\n');
	const windows = F.fromKlc(klc, scancodes);
	assert.equal(windows.format, 'klc');
	assert.equal(windows.layout.name, 'My KLC');
	assert.equal(windows.layout.id, 'my_klc');
	assert.deepStrictEqual(windows.layout.rows, {
		KeyA: row('a', 'A', 'é'),
		KeyS: row({ dead: 'dead_005e' }, { dead: 'dead_005e' }, null)
	});
	assert.deepStrictEqual(windows.layout.dead, {
		dead_005e: { a: 'â', e: { dead: 'dead_0060' } }
	});
	assert.deepStrictEqual(windows.unmapped, [{ what: 'ligature', detail: '1E' }]);
	assert.equal(F.fromKlc('SHIFTSTATE\n0', {}).layout.name, 'KLC layout');
	for (const [line, detail] of [
		['DEADKEY', 'DEADKEY undefined'],
		['DEADKEY 5e', 'DEADKEY 5e'],
		['DEADKEY 005ex', 'DEADKEY 005ex'],
		['DEADKEY x005e', 'DEADKEY x005e'],
		['DEADKEY 005e\n006 00e2', 'DEADKEY 006 00e2'],
		['DEADKEY 005e\n0061 e2', 'DEADKEY 0061 e2']
	])
		assert.throws(() => F.fromKlc(`SHIFTSTATE\n0\n${line}`, {}), invalid(detail), line);
}

// ====================================
// ======= 2/ Rows of characters ======
// ====================================

/** Rows of characters. */
function rowsOfCharacters() {
	const tab = TAB.split(' ');
	const home = HOME.split(' ');
	const bottom = BOTTOM.split(' ');
	const lines = F.fromRows("qwertyuiop[]\nasdfghjkl;'\\\nzxcvbnm,./");
	[
		[tab, 'qwertyuiop[]'],
		[home, "asdfghjkl;'\\"],
		[bottom, 'zxcvbnm,./']
	].forEach(([codes, text]) =>
		codes.forEach((code, i) => assert.equal(lines.layout.rows[code][0], text[i], code))
	);
	assert.equal(lines.layout.name, 'Layout');
	// One line of exactly 30 characters is three rows of 10.
	const thirty = F.fromRows('qwertyuiopasdfghjkl;zxcvbnm,./');
	assert.equal(thirty.layout.rows.KeyA[0], 'a');
	assert.equal(thirty.layout.rows.KeyZ[0], 'z');
	assert.equal(F.fromRows('abcdefghij').layout.rows.KeyQ[0], 'a');
}

// ====================================
// ======= 3/ Cyanophage ==============
// ====================================

/** Cyanophage. */
function cyanophage() {
	const alphabet = Array.from('abcdefghijklmnopqrstuvwxyz0123456789');
	const cyan = (length) => F.fromCyanophage(alphabet.slice(0, length).join(''));
	const rows30 = cyan(30).layout.rows;
	assert.equal(rows30.KeyQ[0], 'a');
	assert.equal(rows30.KeyA[0], 'k');
	assert.equal(rows30.KeyZ[0], 'u');
	assert.equal(rows30.BracketLeft, undefined);
	const out35 = cyan(35);
	assert.equal(out35.layout.rows.BracketLeft[0], 'k');
	assert.equal(out35.layout.rows.KeyA[0], 'l');
	assert.equal(out35.layout.rows.Quote[0], 'v');
	assert.equal(out35.layout.rows.KeyZ[0], 'w');
	assert.equal(out35.layout.rows.IntlBackslash[0], '6');
	assert.deepStrictEqual(out35.layout.rows.NonConvert, row('7'));
	assert.deepStrictEqual(out35.unmapped, [{ what: 'key', detail: '35 (8)' }]);
	assert.equal(cyan(33).layout.rows.NonConvert, undefined);
	assert.equal(cyan(34).layout.rows.NonConvert[0], '7');
	for (const length of [29, 31, 32, 36])
		assert.throws(() => cyan(length), {
			code: 'format_length',
			values: { count: length, expected: '30, 33, 34, 35' }
		});
	const marks = F.fromCyanophage(`^$${alphabet.slice(0, 28).join('')}`);
	assert.equal(marks.layout.rows.KeyQ, undefined);
	assert.deepStrictEqual(marks.layout.rows.KeyW, row('='));
	// A link's layout= parameter, after ?, &, # or at the start.
	const string = alphabet.slice(0, 30).join('');
	for (const link of [
		`layout=${string}`,
		`https://x.io/?layout=${string}&mode=1`,
		`https://x.io/?a=1&layout=${string}#top`,
		`https://x.io/#layout=${string} trailing`
	])
		assert.equal(F.fromCyanophage(link).layout.rows.KeyQ[0], 'a', link);
	assert.throws(() => F.fromCyanophage(`xlayout=${string}`), { code: 'format_length' });
}

// ====================================
// ======= 4/ Kawalyzer ===============
// ====================================

/** Kawalyzer. */
function kawalyzer() {
	const rule = (text, keys, extra) => Object.assign({ text, keys }, extra);
	const long = 'x'.repeat(256);
	const read = F.fromKawalyzerRules({
		essentialCorrections: [rule('ion', 'i#'), rule('abz', 'ab#'), rule(`q${long}`, 'q#')],
		optionalCorrections: [
			rule(`w${long}y`, 'w#'),
			rule('abcd', 'abc#'),
			rule('a$z', 'a$#'),
			rule('a#z', 'a##'),
			rule('a*z', 'a*#'),
			rule('the', '#')
		]
	});
	assert.deepStrictEqual(read.rules, [
		{ after: 'i', types: 'on' },
		{ after: 'ab', types: 'z' },
		{ after: 'q', types: long }
	]);
	assert.equal(read.fallback, 'the');
	assert.deepStrictEqual(
		read.unmapped.map((entry) => entry.reason),
		[
			'kawalyzer_long_output',
			'kawalyzer_long_context',
			'kawalyzer_not_magic',
			'kawalyzer_not_magic',
			'kawalyzer_not_magic'
		]
	);
}

// ====================================
// ======= 5/ Levels and sources ======
// ====================================

/** Levels and sources. */
function levelsAndSources() {
	assert.deepStrictEqual(F.levelLabels({}), ['', 'Shift', 'AltGr', 'Shift+AltGr']);
	assert.deepStrictEqual(
		F.levelLabels({
			levels: [{ id: 'b' }, { id: 's', shift: true, hold: ['m'] }],
			modifiers: { m: { label: 'Mod3' } }
		}),
		['', 'Shift+Mod3']
	);
	const holds = F.sourceHoldSets({
		modifiers: [{ id: 'mod3', mode: 'held' }],
		layers: [
			{ id: 'x', required: ['alt_right'], optional: [], keys: {} },
			{ id: 'y', required: ['mod3'], optional: [], keys: { KeyA: { text: 'a' } } }
		]
	});
	assert.deepStrictEqual(holds.sets, [['altgr'], ['mod3']]);
}

module.exports = async () => {
	klc();
	rowsOfCharacters();
	cyanophage();
	kawalyzer();
	levelsAndSources();
};
