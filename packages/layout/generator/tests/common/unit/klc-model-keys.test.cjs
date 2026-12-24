// packages/layout/generator/tests/common/unit/klc-model-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Windows Keyboard Layout Key Model Tests
 * DESCRIPTION:
 * Checks the key rows of the model windows-keyboard-layout.cjs builds:
 * 1. the character columns, the standard six and the extra modifier bits';
 * 2. the physical keys (convention, scan code, extra keys, empty keys);
 * 3. the Caps Lock attribute and the Caps Lock layouts a DLL cannot express;
 * 4. characters and ligatures of each cell.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	COLUMNS,
	buildModel,
	columnsWith
} = require('../../../src/common/windows-keyboard-layout.cjs');
const {
	ALTGR_SELECTS,
	CAPS_SELECTS,
	keycodeTable,
	layoutFixture,
	select
} = require('./lib/klc-model-fixtures.cjs');

// The shift states kbd.h numbers: 1 Shift, 2 Ctrl, 4 Alt (AltGr is Ctrl + Alt).
const STANDARD_COLUMNS = [
	{ name: 'base', klc: '0', mac: [] },
	{ name: 'shift', klc: '1', mac: ['shift'] },
	{ name: 'ctrl', klc: '2', mac: null },
	{ name: 'shift_ctrl', klc: '3', mac: null },
	{ name: 'altgr', klc: '6', mac: ['option'] },
	{ name: 'shift_altgr', klc: '7', mac: ['option', 'shift'] }
];

const KANA_COLUMNS = [
	{ name: 'kana', klc: '8', mac: ['kana'] },
	{ name: 'shift_kana', klc: '9', mac: ['kana', 'shift'] }
];

/** The model of a fixture, ISO convention. */
function modelOf(rows, options, columns, shortcutKeys) {
	const { canonical, keycodes } = layoutFixture(rows, options);
	return buildModel(canonical, keycodes, 'iso', columns, shortcutKeys);
}

test('the standard columns read the base, Shift, AltGr and Shift + AltGr keyMaps', () => {
	assert.deepEqual(COLUMNS, STANDARD_COLUMNS);
});

test('each extra modifier bit adds its column and its Shift column', () => {
	assert.deepEqual(columnsWith([]), STANDARD_COLUMNS);
	assert.deepEqual(
		columnsWith([
			{ bit: 'kana', shift_state: 8 },
			{ bit: 'roya', shift_state: 16 }
		]),
		[
			...STANDARD_COLUMNS,
			...KANA_COLUMNS,
			{ name: 'roya', klc: '16', mac: ['roya'] },
			{ name: 'shift_roya', klc: '17', mac: ['roya', 'shift'] }
		]
	);
	// The shared constant is copied, never extended.
	assert.deepEqual(COLUMNS, STANDARD_COLUMNS);
});

test('a key row holds what each layer types, and the Ctrl columns stay empty', () => {
	const model = modelOf({ KeyA: { base: 'a', shift: 'A', altgr: 'æ', shift_altgr: 'Æ' } });
	assert.deepEqual(model, {
		columns: STANDARD_COLUMNS,
		keys: [
			{
				code: 'KeyA',
				scanCode: 0x1e,
				vk: 'A',
				attribute: 0,
				cells: {
					base: { kind: 'text', text: 'a', char: 0x61 },
					shift: { kind: 'text', text: 'A', char: 0x41 },
					ctrl: { kind: 'none' },
					shift_ctrl: { kind: 'none' },
					altgr: { kind: 'text', text: 'æ', char: 0xe6 },
					shift_altgr: { kind: 'text', text: 'Æ', char: 0xc6 }
				}
			}
		],
		deadKeys: [],
		ligatures: [],
		omitted: [],
		shortcutKeys: { carried: [], displaced: [], refused: [] }
	});
});

test('a key with no character has no row; one character on one layer is enough', () => {
	const model = modelOf({ KeyQ: {}, KeyA: { shift_altgr: 'Æ' }, KeyS: { base: '\u0008' } });
	assert.deepEqual(
		model.keys.map((key) => key.code),
		['KeyA']
	);
});

test('a macOS code follows the keycode convention', () => {
	const { canonical, keycodes } = layoutFixture({
		Backquote: { base: '$', shift: '€' },
		IntlBackslash: { base: '<', shift: '>' }
	});
	const bases = (convention) =>
		buildModel(canonical, keycodes, convention).keys.map((key) => [
			key.code,
			key.scanCode,
			key.cells.base.text
		]);
	assert.deepEqual(bases('iso'), [
		['Backquote', 0x29, '$'],
		['IntlBackslash', 0x56, '<']
	]);
	assert.deepEqual(bases('ansi'), [
		['Backquote', 0x29, '<'],
		['IntlBackslash', 0x56, '$']
	]);
	assert.throws(() => bases('jis'), { message: "unknown keycode convention 'jis'" });
});

test('the extra keys follow the standard ones when the table has them', () => {
	const { canonical, keycodes } = layoutFixture({
		IntlYen: { base: '¥', shift: '|' },
		KeyA: { base: 'a', shift: 'A' },
		IntlRo: {}
	});
	const [yen, keyA, ro] = keycodes.keys;
	const codes = (table) => buildModel(canonical, table, 'iso').keys.map((key) => key.code);
	const conventions = keycodes.conventions;
	assert.deepEqual(codes({ conventions, keys: [keyA] }), ['KeyA']);
	assert.deepEqual(codes({ conventions, keys: [keyA], extra_keys: [] }), ['KeyA']);
	assert.deepEqual(codes({ conventions, keys: [keyA], extra_keys: [yen, ro] }), [
		'KeyA',
		'IntlYen'
	]);
});

test('a scan code is SC and three upper-case hex digits', () => {
	const { canonical } = layoutFixture({ KeyA: { base: 'a', shift: 'A' } });
	const scanCodeOf = (ahk) =>
		buildModel(canonical, { conventions: ['iso'], keys: [{ code: 'KeyA', ahk, mac: 0 }] }, 'iso')
			.keys[0].scanCode;
	for (const ahk of ['SC01', 'SC01E0', 'xSC01E', 'SC01e', 'SC01G', 'VK01E', ''])
		assert.throws(() => scanCodeOf(ahk), { message: `key KeyA has no scan code (ahk '${ahk}')` });
	assert.throws(() => scanCodeOf(undefined), {
		message: "key KeyA has no scan code (ahk 'undefined')"
	});
	assert.equal(scanCodeOf('SC01E'), 0x01e);
	assert.equal(scanCodeOf('SC9AF'), 0x9af);
});

test('Caps Lock that changes nothing gives attribute 0, Caps Lock as Shift gives CAPLOK', () => {
	const rows = { KeyA: { base: 'a', shift: 'A' }, Space: { base: ' ', shift: ' ' } };
	const attributes = (caps) => modelOf(rows, { caps }).keys.map((key) => key.attribute);
	assert.deepEqual(attributes('ignored'), [0, 0]);
	// A key whose two characters are the same is not changed by Caps Lock.
	assert.deepEqual(attributes('shift'), ['CAPLOK', 0]);
});

// What Caps Lock and Caps Lock + Shift type on a key that types a and A.
const CAPS_CASES = [
	['a', 'A', 0],
	['A', 'a', 'CAPLOK'],
	['a', 'a', null],
	['A', 'A', null],
	['x', 'A', null],
	['x', 'a', null],
	['a', 'x', null],
	['A', 'x', null]
];

for (const [caps, capsShift, attribute] of CAPS_CASES)
	test(`Caps Lock typing ${caps} and ${capsShift} is ${attribute ?? 'refused'}`, () => {
		const rows = { KeyA: { base: 'a', shift: 'A', caps, caps_shift: capsShift } };
		const build = () => modelOf(rows, { caps: 'own' }).keys[0].attribute;
		if (attribute !== null) assert.equal(build(), attribute);
		else
			assert.throws(build, {
				message:
					'KeyA: Caps Lock types neither the base nor the Shift characters (SGCAP is not generated)'
			});
	});

test('Caps Lock may not change the AltGr columns', () => {
	const rows = { KeyA: { base: 'a', shift: 'A', altgr: 'æ', shift_altgr: 'Æ' } };
	const build = (altgrSelects) =>
		modelOf(rows, { selects: [...CAPS_SELECTS.shift, ...altgrSelects] });
	const [altgr, shiftAltgr] = ALTGR_SELECTS;
	const refusal = {
		message: 'Caps Lock changes the AltGr columns (CAPLOKALTGR is not generated)'
	};
	const altgrChanged = [select(2, ['option']), select(3, ['option', 'caps']), shiftAltgr];
	const shiftAltgrChanged = [
		altgr,
		select(3, ['option', 'shift']),
		select(2, ['option', 'shift', 'caps'])
	];
	assert.throws(() => build(altgrChanged), refusal);
	assert.throws(() => build(shiftAltgrChanged), refusal);
	assert.equal(build([altgr, shiftAltgr]).keys[0].attribute, 'CAPLOK');
});

test('Caps Lock may not change an extra column', () => {
	const rows = { KeyA: { base: 'a', shift: 'A', kana: 'ち', shift_kana: 'qu' } };
	const columns = columnsWith([{ bit: 'kana', shift_state: 8 }]);
	const build = (kanaSelects) =>
		modelOf(
			rows,
			{
				layers: { kana: 6, shift_kana: 7 },
				selects: [...CAPS_SELECTS.shift, ...ALTGR_SELECTS, ...kanaSelects]
			},
			columns
		);
	const kana = select(6, ['kana'], ['caps']);
	const shiftKana = select(7, ['kana', 'shift'], ['caps']);
	assert.throws(() => build([select(6, ['kana']), shiftKana]), {
		message: 'Caps Lock changes the kana column (a KLC has no Caps Lock attribute for it)'
	});
	assert.throws(() => build([kana, select(7, ['kana', 'shift'])]), {
		message: 'Caps Lock changes the shift_kana column (a KLC has no Caps Lock attribute for it)'
	});
	const model = build([kana, shiftKana]);
	assert.deepEqual(model.columns, [...STANDARD_COLUMNS, ...KANA_COLUMNS]);
	assert.deepEqual(model.keys[0].cells.kana, { kind: 'text', text: 'ち', char: 0x3061 });
	// A ligature names its column by position: the extra ones follow the six standard.
	assert.deepEqual(model.ligatures, [{ vk: 'A', column: 7, units: [0x71, 0x75] }]);
});

test('a cell of two to four UTF-16 units is a ligature', () => {
	const model = modelOf({
		KeyA: { base: 'a', shift: 'A', altgr: 'abcd' },
		KeyS: { base: 'ss', shift: 'S', shift_altgr: '\u{1f600}' }
	});
	assert.deepEqual(model.ligatures, [
		{ vk: 'A', column: 4, units: [0x61, 0x62, 0x63, 0x64] },
		{ vk: 'S', column: 0, units: [0x73, 0x73] },
		{ vk: 'S', column: 5, units: [0xd83d, 0xde00] }
	]);
	assert.equal(model.keys[0].cells.altgr.kind, 'ligature');
	assert.deepEqual(model.keys[0].cells.altgr.units, [0x61, 0x62, 0x63, 0x64]);
	assert.equal(model.keys[0].cells.base.kind, 'text');
});

test('a cell of five UTF-16 units is refused with its key and column', () => {
	assert.throws(() => modelOf({ KeyA: { base: 'a', shift: 'A', altgr: 'abcde' } }), {
		message: 'KeyA altgr types 5 UTF-16 units (at most 4)'
	});
	assert.equal(modelOf({ KeyA: { base: 'abcd' } }).ligatures.length, 1);
});

test('the keycode table order is the row order', () => {
	const { canonical } = layoutFixture({
		KeyA: { base: 'a', shift: 'A' },
		KeyS: { base: 's', shift: 'S' }
	});
	const model = buildModel(canonical, keycodeTable(['KeyS', 'KeyA']), 'iso');
	assert.deepEqual(
		model.keys.map((key) => key.code),
		['KeyS', 'KeyA']
	);
});
