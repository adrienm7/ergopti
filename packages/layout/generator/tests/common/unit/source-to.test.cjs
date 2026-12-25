// packages/layout/generator/tests/common/unit/source-to.test.cjs

/**
 * ==============================================================================
 * MODULE: kbd Tables Model to Layout Source Tests
 * DESCRIPTION:
 * Checks toSource on hand-written models:
 * 1. the whole document of a minimal and of a full layout;
 * 2. the layer of every column, and the columns no source modifier names;
 * 3. the physical key each virtual key is placed on;
 * 4. attributes, key names, dead keys and the optional records;
 * 5. every refusal, with the nearest model it accepts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { toSource } = require('../../../src/common/kbd-dll/source.cjs');
const { model, physicalKeys, describe, assertRefused } = require('./lib/source-fixtures.cjs');

/** A key row typing one character in the base column only. */
const row = (vk, char, attributes = 0) => ({
	vk,
	attributes,
	cells: [{ char: char.charCodeAt(0) }, null]
});

// =====================================
// ======= 1/ Whole documents ==========
// =====================================

test('a layout without keys becomes its columns and its metadata, with no empty record', () => {
	assert.deepEqual(describe(), {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'test', name: 'Test layout' },
		physical: { base: 'iso' },
		layers: [
			{ id: 'base', required: [], optional: [], keys: {} },
			{ id: 'shift', required: ['shift'], optional: [], keys: {} }
		],
		exports: { windows: { locale: 'fr-FR', layout_id: '0000040c', dll_name: 'kbdtest' } }
	});
});

test('a full layout becomes layers, key fields, dead keys, Windows records and exports', () => {
	const full = {
		copyright: '(c) Someone',
		company: 'Some company',
		flags: ['altgr'],
		columns: [0, 1, 6],
		scancodes: [{ sc: 0x10, vk: 0x57 }],
		keys: [
			{ vk: 0x57, attributes: 1, cells: [{ char: 0x77 }, { char: 0x57 }, null] },
			{ vk: 0x41, attributes: 5, cells: [{ char: 0x61 }, { dead: 0x5e }, { char: 0xe6 }] },
			{ vk: 0x53, attributes: 0, cells: [null, { ligature: [0xd83d, 0xde00] }, null] }
		],
		dead_keys: [{ dead: 0x5e, name: 'CIRCUMFLEX', rules: [{ base: 0x61, result: 0xe2 }] }],
		key_names: [
			{ sc: 0x1e, name: 'Letter A' },
			{ sc: 0x01, name: 'Esc' }
		],
		key_names_ext: [
			{ sc: 0x1c, name: 'Num Enter' },
			{ sc: 0x05, name: 'Extra' }
		],
		descriptions: [{ lang: '040C', text: 'Disposition' }],
		language_names: [
			{ lang: '0409', text: 'French' },
			{ lang: '080A', text: 'Francés' }
		]
	};
	assert.deepEqual(describe(full), {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'test', name: 'Test layout' },
		physical: { base: 'iso' },
		layers: [
			{
				id: 'base',
				required: [],
				optional: [],
				keys: { KeyQ: { text: 'w' }, KeyA: { text: 'a' } }
			},
			{
				id: 'shift',
				required: ['shift'],
				optional: [],
				keys: { KeyQ: { text: 'W' }, KeyA: { dead_key: 'dead_005e' }, KeyS: { text: '😀' } }
			},
			{ id: 'altgr', required: ['alt_right'], optional: [], keys: { KeyA: { text: 'æ' } } }
		],
		keys: {
			KeyQ: { caps_lock: 'shift', virtual_key: 0x57 },
			KeyA: { caps_lock: 'shift', caps_altgr: true, name: 'Letter A' },
			NumpadEnter: { name: 'Num Enter' }
		},
		dead_keys: [
			{
				id: 'dead_005e',
				name: 'CIRCUMFLEX',
				terminator: '^',
				rules: [{ input: 'a', text: 'â' }]
			}
		],
		windows: { flags: ['altgr'], key_names: { sc_01: 'Esc', e0_05: 'Extra' } },
		exports: {
			windows: {
				locale: 'fr-FR',
				layout_id: '0000040c',
				dll_name: 'kbdtest',
				copyright: '(c) Someone',
				company: 'Some company',
				descriptions: { '040c': 'Disposition' },
				language_names: { '0409': 'French', '080a': 'Francés' }
			}
		}
	});
});

test('the name option replaces the layout text', () => {
	assert.deepEqual(describe({}, { id: 'other', name: 'Other name' }).layout, {
		id: 'other',
		name: 'Other name'
	});
});

test('a JIS model names its keyboard', () => {
	assert.deepEqual(describe({ keyboard_type: 'jis' }).physical, { base: 'iso', keyboard: 'jis' });
});

test('the source holds its own copy of the flags', () => {
	const input = model({ flags: ['altgr'] });
	const output = toSource(input, { id: 'test', physicalKeys: physicalKeys() });
	output.windows.flags.push('shiftlock');
	assert.deepEqual(input.flags, ['altgr']);
});

// =====================================
// ======= 2/ Columns ==================
// =====================================

test('each column of an AltGr layout becomes the layer of its modifiers', () => {
	const expected = [
		[0, 'base', []],
		[1, 'shift', ['shift']],
		[2, 'control', ['control']],
		[3, 'shift_control', ['control', 'shift']],
		[6, 'altgr', ['alt_right']],
		[7, 'shift_altgr', ['alt_right', 'shift']],
		[8, 'kana', ['kana']],
		[9, 'shift_kana', ['shift', 'kana']],
		[10, 'control_kana', ['control', 'kana']],
		[14, 'altgr_kana', ['alt_right', 'kana']],
		[15, 'shift_altgr_kana', ['alt_right', 'shift', 'kana']]
	];
	const { layers } = describe({ flags: ['altgr'], columns: expected.map(([mask]) => mask) });
	assert.deepEqual(
		layers.map(({ id, required }) => [id, required]),
		expected.map(([, id, required]) => [id, required])
	);
});

test('a column with a modifier no source layer names is refused', () => {
	const cases = [
		['Ctrl+Alt without the AltGr flag', [], 6],
		['Alt alone without the AltGr flag', [], 4],
		['Alt alone with the AltGr flag', ['altgr'], 4],
		['Roya', ['altgr'], 0x10],
		['Loya with Shift', ['altgr'], 0x21]
	];
	for (const [name, flags, mask] of cases)
		assertRefused(
			() => describe({ flags, columns: [0, mask] }),
			'source_column_unmapped',
			'columns[1]',
			name
		);
	assert.equal(describe({ flags: ['altgr'], columns: [0, 6] }).layers.length, 2);
});

// =====================================
// ======= 3/ Physical keys ============
// =====================================

test('the physical-key registry is required, with its keys', () => {
	for (const registry of [undefined, {}, { keys: 'KeyA' }])
		assert.throws(
			() => describe({}, { physicalKeys: registry }),
			/^Error: pass the physical-key registry as physicalKeys$/
		);
	assert.equal(describe({}, { physicalKeys: { keys: {} } }).layers.length, 2);
});

test('each keypad key holds the virtual key Num Lock gives it', () => {
	const expected = {
		Numpad0: 0x60,
		Numpad1: 0x61,
		Numpad2: 0x62,
		Numpad3: 0x63,
		Numpad4: 0x64,
		Numpad5: 0x65,
		Numpad6: 0x66,
		Numpad7: 0x67,
		Numpad8: 0x68,
		Numpad9: 0x69,
		NumpadDecimal: 0x6e
	};
	const { layers, keys } = describe({
		keys: Object.values(expected).map((vk, i) => row(vk, String.fromCharCode(0x61 + i)))
	});
	assert.deepEqual(
		layers[0].keys,
		Object.fromEntries(
			Object.keys(expected).map((code, i) => [code, { text: String.fromCharCode(0x61 + i) }])
		)
	);
	assert.equal(keys, undefined);
});

test('a virtual key two scan codes send is placed on the first', () => {
	const { layers } = describe({ keys: [row(0x09, '\t')] });
	assert.deepEqual(layers[0].keys, { Tab: { text: '\t' } });
});

test('a virtual key the layout moves is placed on the moved scan code', () => {
	// VK_A stays the standard key of 0x1E too, before (0x2C) or after (0x10) the move.
	for (const [sc, code] of [
		[0x2c, 'KeyZ'],
		[0x10, 'KeyQ']
	]) {
		const { layers, keys } = describe({
			scancodes: [
				{ sc, vk: 0x41 },
				{ sc: 0x55, vk: 0xe1 }
			],
			keys: [row(0x41, 'a'), row(0x09, '\t'), row(0xe1, 'x')]
		});
		assert.deepEqual(layers[0].keys, {
			[code]: { text: 'a' },
			Tab: { text: '\t' },
			NoVirtualKey: { text: 'x' }
		});
		assert.deepEqual(keys, { [code]: { virtual_key: 0x41 }, NoVirtualKey: { virtual_key: 0xe1 } });
	}
});

test('a JIS key names its virtual key only when it is not the one its character takes', () => {
	const jis = describe({
		scancodes: [
			{ sc: 0x7d, vk: 0xe1 },
			{ sc: 0x7b, vk: 0x1d }
		],
		keys: [row(0xe1, '¥'), row(0x1d, 'm')]
	});
	assert.deepEqual(jis.layers[0].keys, { IntlYen: { text: '¥' }, NonConvert: { text: 'm' } });
	assert.equal(jis.keys, undefined);
	// Without a move 0x7B sends VK_OEM_PA1.
	assert.deepEqual(describe({ keys: [row(0xeb, 'm')] }).keys, {
		NonConvert: { virtual_key: 0xeb }
	});
});

test('a key without a place in the registry is refused', () => {
	const unplaced = [
		['no scan code sends VK_PROCESSKEY', 0xe5],
		['the registry has no key for the scan code of VK_W', 0x57]
	];
	for (const [name, vk] of unplaced)
		assertRefused(
			() => describe({ keys: [row(0x41, 'a'), row(vk, 'b')] }),
			'source_key_unplaced',
			'keys[1]',
			name
		);
});

test('Caps Lock rows and the Kana lock attribute are refused, the other attributes kept', () => {
	const refused = [
		['source_sgcaps_unsupported', { ...row(0x53, 's', 2), caps_cells: [{ char: 0x53 }, null] }],
		['source_kanalok_unsupported', row(0x53, 's', 8)]
	];
	for (const [code, key] of refused)
		assertRefused(() => describe({ keys: [row(0x41, 'a'), key] }), code, 'keys[1]');
	const { keys } = describe({ keys: [row(0x41, 'a', 1), row(0x53, 's', 4), row(0x44, 'd')] });
	assert.deepEqual(keys, { KeyA: { caps_lock: 'shift' }, KeyS: { caps_altgr: true } });
});

// =====================================
// ======= 4/ Records ==================
// =====================================

test('key names the registry places nowhere are the only Windows record of a plain layout', () => {
	const { windows, keys } = describe({
		key_names: [{ sc: 0x54, name: 'Sys Req' }],
		key_names_ext: [{ sc: 0x54, name: 'Break' }]
	});
	assert.deepEqual(windows, { key_names: { sc_54: 'Sys Req', e0_54: 'Break' } });
	assert.equal(keys, undefined);
});

test('a dead key writes its chains, and its rules on another dead key twice', () => {
	const { dead_keys: deadKeys } = describe({
		dead_keys: [
			{
				dead: 0x5e,
				rules: [
					{ base: 0x20, result: 0x5e },
					{ base: 0x5e, result: 0x2c6 },
					{ base: 0xa8, result: 0xa8, dead: true },
					{ base: 0x60, result: 0x1ec1 }
				]
			},
			{ dead: 0xa8, name: 'DIAERESIS', rules: [{ base: 0x65, result: 0x65, dead: false }] },
			{ dead: 0x60, rules: [{ base: 0x20, result: 0x60 }] }
		]
	});
	assert.deepEqual(deadKeys, [
		{
			id: 'dead_005e',
			terminator: '^',
			rules: [
				{ input: ' ', text: '^' },
				{ input: '^', text: 'ˆ' },
				{ input: '¨', next: 'dead_00a8' },
				{ input_dead_key: 'dead_00a8', next: 'dead_00a8' },
				{ input: '`', text: '\u1ec1' },
				{ input_dead_key: 'dead_0060', text: '\u1ec1' }
			]
		},
		{
			id: 'dead_00a8',
			name: 'DIAERESIS',
			terminator: '¨',
			rules: [{ input: 'e', text: 'e' }]
		},
		{ id: 'dead_0060', terminator: '`', rules: [{ input: ' ', text: '`' }] }
	]);
});

test('an invalid model is refused before it is converted', () => {
	assert.throws(() => describe({ columns: [1] }), { code: 'kbd_columns_base', path: 'columns[0]' });
});

test('two scan codes moved to one virtual key are refused: a source key has one place', () => {
	const moves = (...pairs) => ({ scancodes: pairs.map(([sc, vk]) => ({ sc, vk })) });
	const keys = [{ vk: 0x41, attributes: 0, cells: [{ char: 0x61 }, null] }];
	assertRefused(
		() => describe({ keys, ...moves([0x10, 0x41], [0x1e, 0x51], [0x2c, 0x41]) }),
		'source_scancode_shared',
		'scancodes[2]'
	);
	assert.deepEqual(Object.keys(describe({ keys, ...moves([0x10, 0x41]) }).layers[0].keys), [
		'KeyQ'
	]);
});
