// packages/layout/generator/tests/common/unit/klc.test.cjs

/**
 * ==============================================================================
 * MODULE: KLC Reader Tests
 * DESCRIPTION:
 * Reads hand-written KLC texts: every section, the encodings and comments a
 * file may use, and every refusal with its reason and its line. The LAYOUT and
 * LIGATURE sections are in klc-layout.test.cjs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { fromKlc, decode, KlcError } = require('../../../src/common/kbd-dll/klc.cjs');
const {
	klcLines,
	keysOf,
	modelRefuses,
	read,
	refused,
	text,
	utf16,
	utf8
} = require('./lib/klc-fixtures.cjs');

// ===================================
// ======= 1/ A whole file ===========
// ===================================

const FULL = [
	'// A comment at the start of the file',
	'',
	'KBD\tfull\t"Full test layout"',
	'',
	'COPYRIGHT\t"(c) 2026 Somebody"',
	'COMPANY\t"Some Company"',
	'LOCALENAME\t"fr-FR"',
	'LOCALEID\t"0000040C"',
	'VERSION\t2.5',
	'',
	'SHIFTSTATE',
	'',
	'0\t//Column 4',
	'1\t//Column 5 : Shft',
	'2\t//Column 6 :       Ctrl',
	'6\t//Column 7 :       Ctrl Alt',
	'16\t// Roya',
	'',
	'LAYOUT\t\t;an extra field on a header is not read',
	'',
	'//SC\tVK_\t\tCap\t0\t1\t2\t6',
	'10\tA\t\t1\ta\tA\t-1\t%%\t-1\t// moved, with a ligature',
	'1f\tS\t\t5\ts\t0053\t-1\t00df',
	'28\tOEM_7\tSGCap\t0060\t007e\t-1\t-1\t-1',
	'-1\t-1',
	'1b\tOEM_6\t0\t005e@\t00a8@\t-1\t@\t/',
	'53\tDECIMAL\t0\t.\t.',
	'',
	'LIGATURE',
	'',
	'A\t\t3\t0066\t0066\t0069',
	'',
	'DEADKEY\t005e',
	'',
	'0061\t00e2\t// â',
	'0020\t00a8@',
	'',
	'DEADKEY\t00A8',
	'0061\t00E4',
	'',
	'KEYNAME',
	'',
	'01\tEsc',
	'0e\tBack Space',
	'',
	'KEYNAME_EXT',
	'',
	'1c\t"Num Enter"',
	'',
	'KEYNAME_DEAD',
	'',
	'00a8\t"DIAERESIS"',
	'005E\tCIRCUMFLEX ACCENT',
	'',
	'DESCRIPTIONS',
	'',
	'040C\tFull test layout',
	'',
	'LANGUAGENAMES',
	'',
	'040C\t"French (France)"',
	'',
	'ENDKBD',
	'anything after the end is not read',
	'DEADKEY\tzz'
];

const FULL_MODEL = {
	format: 'ergopti-kbd-tables',
	version: 1,
	dll_name: 'full',
	layout_text: 'Full test layout',
	locale_name: 'fr-FR',
	lcid: '040c',
	version_string: '2.5',
	copyright: '(c) 2026 Somebody',
	company: 'Some Company',
	flags: ['altgr'],
	columns: [0, 1, 2, 6, 16],
	scancodes: [{ sc: 0x10, vk: 0x41 }],
	keys: [
		{
			vk: 0x41,
			attributes: 1,
			cells: [{ char: 97 }, { char: 65 }, null, { ligature: [0x66, 0x66, 0x69] }, null]
		},
		{
			vk: 0x53,
			attributes: 5,
			cells: [{ char: 115 }, { char: 0x53 }, null, { char: 0xdf }, null]
		},
		{
			vk: 0xde,
			attributes: 2,
			cells: [{ char: 0x60 }, { char: 0x7e }, null, null, null],
			caps_cells: [null, null, null, null, null]
		},
		{
			vk: 0xdd,
			attributes: 0,
			cells: [{ dead: 0x5e }, { dead: 0xa8 }, null, { char: 64 }, { char: 47 }]
		},
		{ vk: 0x6e, attributes: 0, cells: [{ char: 46 }, { char: 46 }, null, null, null] }
	],
	dead_keys: [
		{
			dead: 0x5e,
			name: 'CIRCUMFLEX ACCENT',
			rules: [
				{ base: 0x61, result: 0xe2 },
				{ base: 0x20, result: 0xa8, dead: true }
			]
		},
		{ dead: 0xa8, name: 'DIAERESIS', rules: [{ base: 0x61, result: 0xe4 }] }
	],
	key_names: [
		{ sc: 0x01, name: 'Esc' },
		{ sc: 0x0e, name: 'Back Space' }
	],
	key_names_ext: [{ sc: 0x1c, name: 'Num Enter' }],
	descriptions: [{ lang: '040c', text: 'Full test layout' }],
	language_names: [{ lang: '040c', text: 'French (France)' }]
};

test('every section of a file reaches the model', () => {
	assert.deepEqual(fromKlc(text(FULL)), FULL_MODEL);
});

test('CRLF and LF files read the same', () => {
	assert.deepEqual(fromKlc(FULL.join('\r\n')), FULL_MODEL);
});

test('a file with only the required sections gets the documented defaults', () => {
	assert.deepEqual(read(), {
		format: 'ergopti-kbd-tables',
		version: 1,
		dll_name: 'test',
		layout_text: 'Test layout',
		locale_name: 'fr-FR',
		lcid: '040c',
		version_string: '1.0',
		copyright: '',
		company: '',
		flags: [],
		columns: [0, 1],
		scancodes: [],
		keys: [],
		dead_keys: [],
		key_names: [],
		key_names_ext: [],
		descriptions: [],
		language_names: []
	});
});

test('a header without its value keeps the default', () => {
	const model = read({ extra: ['COPYRIGHT', 'COMPANY', 'VERSION'] });
	assert.equal(model.copyright, '');
	assert.equal(model.company, '');
	assert.equal(model.version_string, '1.0');
});

test('an empty quoted value is an empty field, not a missing one', () => {
	const model = read({ extra: ['DESCRIPTIONS', '040c\t""\tx'] });
	assert.deepEqual(model.descriptions, [{ lang: '040c', text: ' x' }]);
});

test('the dll_name option overrides the KBD name', () => {
	assert.equal(fromKlc(text(klcLines()), { dll_name: 'other' }).dll_name, 'other');
});

test('a missing name, text or locale refuses the model', () => {
	const without = (head) => klcLines().filter((line) => !line.startsWith(head));
	modelRefuses(without('KBD'), 'kbd_dll_name', 'dll_name');
	modelRefuses(without('KBD'), 'kbd_text_invalid', 'layout_text', { dll_name: 'test' });
	modelRefuses(['KBD\ttest', ...without('KBD')], 'kbd_text_invalid', 'layout_text');
	modelRefuses(without('LOCALENAME'), 'kbd_text_invalid', 'locale_name');
	modelRefuses(['LOCALENAME', ...without('LOCALENAME')], 'kbd_text_invalid', 'locale_name');
	modelRefuses(without('LOCALEID'), 'kbd_lcid', 'lcid');
});

// ===================================
// ======= 2/ Encodings ==============
// ===================================

test('bytes and strings decode to the same model', () => {
	const source = text(FULL);
	const buffer = (bytes) => bytes.slice().buffer;
	const inputs = {
		'string with a BOM': `\ufeff${source}`,
		'UTF-8': utf8(source),
		'UTF-8 with a BOM': utf8(`\ufeff${source}`),
		'UTF-8 ArrayBuffer': buffer(utf8(source)),
		'UTF-16LE Uint8Array': utf16(source),
		'UTF-16LE ArrayBuffer': buffer(utf16(source)),
		'UTF-16LE Buffer': Buffer.from(utf16(source))
	};
	for (const [name, input] of Object.entries(inputs))
		assert.deepEqual(fromKlc(input), FULL_MODEL, name);
});

test('only a byte order mark at the start is dropped', () => {
	const inside = 'é\ufeffA';
	assert.equal(decode(inside), inside);
	assert.equal(decode(utf8(inside)), inside);
	assert.equal(decode(utf16(inside)), inside);
	assert.equal(decode('\ufeffA'), 'A');
	assert.equal(decode(utf8('\ufeffA')), 'A');
	assert.equal(decode(utf16('A')), 'A');
});

test('a doubled byte order mark is dropped whole', () => {
	assert.equal(decode(utf8('\ufeff\ufeffA')), 'A');
	assert.equal(decode(utf16('\ufeffA')), 'A');
});

test('bytes that are neither encoding are refused', () => {
	const invalid = {
		'a stray 0xFF': [0xff, 0x41],
		'a stray 0xFE': [0x41, 0xfe],
		'a truncated UTF-8 sequence': [0x41, 0xc3],
		'an odd UTF-16LE length': [0xff, 0xfe, 0x41],
		'a lone UTF-16 surrogate': [0xff, 0xfe, 0x00, 0xd8]
	};
	for (const [name, bytes] of Object.entries(invalid))
		assert.throws(
			() => decode(new Uint8Array(bytes)),
			{ name: 'TypeError', code: 'ERR_ENCODING_INVALID_ENCODED_DATA' },
			name
		);
});

// ===================================
// ======= 3/ Comments and fields ====
// ===================================

test('two slashes start a comment only at the start of a field', () => {
	const model = read({
		extra: ['  // indented comment', 'COMPANY\t"http://example.test" // trailing']
	});
	assert.equal(model.company, 'http://example.test');
});

test('a line of spaces and tabs is blank', () => {
	assert.equal(read({ extra: ['  \t', '\t', ' '] }).dll_name, 'test');
});

test('two slashes inside a quoted value are part of it', () => {
	const model = read({
		extra: ['COMPANY\t"A // B"', 'COPYRIGHT\t"(c) A // B"\t// "trailing"', 'VERSION\t2.0 // "x" y']
	});
	assert.equal(model.company, 'A // B');
	assert.equal(model.copyright, '(c) A // B');
	assert.equal(model.version_string, '2.0');
});

test('a lone quote cell does not hide the comment after it', () => {
	assert.deepEqual(keysOf(['28\tOEM_7\t0\t\'\t"\t// a quote'])[0].cells, [
		{ char: 39 },
		{ char: 34 }
	]);
});

test('a slash cell is a character', () => {
	assert.deepEqual(keysOf(['35\tOEM_2\t0\t/\t? // cell'])[0].cells, [{ char: 47 }, { char: 63 }]);
});

// ===================================
// ======= 4/ Headers and flags ======
// ===================================

test('LOCALEID accepts 0000 and four hex digits only', () => {
	const withId = (id) => klcLines().map((l) => (l.startsWith('LOCALEID') ? id : l));
	assert.equal(fromKlc(text(withId('LOCALEID\t"0000ABCD"'))).lcid, 'abcd');
	for (const id of ['040c', '10000040c', '0000040c0', '0001040c', '0000040g', '""']) {
		const line = `LOCALEID\t${id}`;
		refused(withId(line), line, 'LOCALEID is not 0000xxxx');
	}
	refused(withId('LOCALEID'), 'LOCALEID', 'LOCALEID is not 0000xxxx');
});

test('KLLF_ALTGR follows the Ctrl+Alt column unless ATTRIBUTES states the flags', () => {
	const flags = (columns, extra) => read({ columns, extra }).flags;
	assert.deepEqual(flags(['0', '1']), []);
	assert.deepEqual(flags(['0', '6']), ['altgr']);
	assert.deepEqual(flags(['0', '6'], ['ATTRIBUTES']), []);
	assert.deepEqual(flags(['0', '6'], ['ATTRIBUTES', 'SHIFTLOCK']), ['shiftlock']);
	assert.deepEqual(flags(['0'], ['ATTRIBUTES', 'ALTGR', 'ShiftLock', 'LRM_RLM']), [
		'altgr',
		'shiftlock',
		'lrm_rlm'
	]);
});

test('an unknown attribute or shift state is refused', () => {
	for (const flag of ['CAPSLOCK', 'toString'])
		refused(klcLines({ extra: ['ATTRIBUTES', flag] }), flag, `unknown attribute ${flag}`);
	for (const state of ['x6', '6x', '-1'])
		refused(klcLines({ columns: ['0', state] }), state, `shift state ${state}`);
});

// ===================================
// ======= 5/ Dead keys and names ====
// ===================================

test('a dead key and its rules take four hex digits', () => {
	for (const unit of ['5e', '1005e', '005e0', 'x05e', '005x']) {
		const head = `DEADKEY\t${unit}`;
		refused(klcLines({ extra: [head] }), head, `not a code unit: ${unit}`);
	}
	refused(klcLines({ extra: ['DEADKEY'] }), 'DEADKEY', 'not a code unit: undefined');
	for (const [row, unit] of [
		['a\t00e2', 'a'],
		['0061\te2', 'e2'],
		['0061\te2@', 'e2'],
		['0061', 'undefined']
	])
		refused(klcLines({ extra: ['DEADKEY\t005e', row] }), row, `not a code unit: ${unit}`);
});

test('a key name starts with a scan code of one or two hex digits', () => {
	for (const section of ['KEYNAME', 'KEYNAME_EXT'])
		for (const sc of ['1czz', 'zz1c', '01c', 'Enter']) {
			const row = `${sc}\tEnter`;
			refused(klcLines({ extra: [section, row] }), row, `scan code ${sc}`);
		}
	assert.deepEqual(read({ extra: ['KEYNAME', 'e\tBack'] }).key_names, [{ sc: 0x0e, name: 'Back' }]);
});

test('KEYNAME_DEAD names a declared dead key', () => {
	const row = '00a8\t"DIAERESIS"';
	const extra = ['DEADKEY\t005e', '0061\t00e2', 'KEYNAME_DEAD', row];
	refused(klcLines({ extra }), row, 'name of an undeclared dead key 00a8');
	const short = 'a8\tx';
	refused(klcLines({ extra: ['KEYNAME_DEAD', short] }), short, 'not a code unit: a8');
});

// ===================================
// ======= 6/ Stray lines and end ====
// ===================================

test('a line no section reads is refused', () => {
	const stray = 'stray\tline';
	refused([stray, ...klcLines()], stray, 'line outside a known section: stray');
	for (const head of ['KBD\ttest\tx', 'COPYRIGHT', 'COMPANY', 'VERSION'])
		refused(klcLines({ extra: [head, stray] }), stray, 'line outside a known section: stray');
});

test('a file without ENDKBD is refused at its last line', () => {
	assert.throws(() => fromKlc('KBD\ttest\tx\n// cut'), {
		name: 'KlcError',
		reason: 'no ENDKBD',
		line: 2
	});
});

test('a refusal counts blank, comment and CRLF lines', () => {
	assert.throws(() => fromKlc('// one\r\n\r\nSHIFTSTATE\r\n\r\nx'), {
		reason: 'shift state x',
		line: 5
	});
});
