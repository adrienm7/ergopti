// packages/layout/generator/tests/common/unit/source-from.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source to kbd Tables Model Tests
 * DESCRIPTION:
 * Checks fromSource on hand-written sources:
 * 1. the whole model of a minimal and of a full source, metadata included;
 * 2. the column of every layer selector, and the selectors Windows has none for;
 * 3. the characters of each key, in the registry's row order;
 * 4. key names, the key holding Kana and the JIS input-method keys.
 * Virtual keys, Caps Lock layers and dead keys have their own files.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { fromSource } = require('../../../src/common/kbd-dll/source.cjs');
const {
	IGNORED_KEYS,
	physicalKeys,
	model,
	layer,
	texts,
	source,
	convert,
	assertRefused
} = require('./lib/source-fixtures.cjs');

// =====================================
// ======= 1/ Whole models =============
// =====================================

test('an empty source becomes a model of one column, with empty optional texts', () => {
	assert.deepEqual(convert(), { model: model({ columns: [0] }), omitted: [] });
});

test('a full source becomes its tables', () => {
	const { model: tables, omitted } = convert({
		layers: [
			layer('base', [], { ...texts({ KeyS: 's', KeyA: 'a' }), KeyQ: { dead_key: 'circumflex' } }),
			layer('shift', ['shift'], texts({ KeyA: 'A', KeyS: '😀' })),
			layer('altgr', ['alt_right'], texts({ KeyA: 'æ' }))
		],
		keys: { KeyA: { caps_lock: 'shift', name: 'Letter A' }, KeyS: { virtual_key: 0x54 } },
		dead_keys: [
			{
				id: 'circumflex',
				name: 'CIRCUMFLEX',
				terminator: '^',
				rules: [{ input: 'a', text: 'â' }]
			}
		],
		exports: {
			windows: {
				locale: 'de-DE',
				layout_id: '0000040A',
				dll_name: 'kbdfull',
				copyright: '(c) Someone',
				company: 'Some company',
				descriptions: { '040c': 'Disposition', '0409': 'Layout' },
				language_names: { '0409': 'French' }
			}
		}
	});
	assert.deepEqual(omitted, []);
	assert.deepEqual(tables, {
		format: 'ergopti-kbd-tables',
		version: 1,
		dll_name: 'kbdfull',
		layout_text: 'Test layout',
		locale_name: 'de-DE',
		lcid: '040a',
		version_string: '1.0',
		copyright: '(c) Someone',
		company: 'Some company',
		flags: ['altgr'],
		columns: [0, 1, 6],
		scancodes: [{ sc: 0x1f, vk: 0x54 }],
		keys: [
			{ vk: 0x51, attributes: 0, cells: [{ dead: 0x5e }, null, null] },
			{ vk: 0x41, attributes: 1, cells: [{ char: 0x61 }, { char: 0x41 }, { char: 0xe6 }] },
			{ vk: 0x54, attributes: 0, cells: [{ char: 0x73 }, { ligature: [0xd83d, 0xde00] }, null] }
		],
		dead_keys: [{ dead: 0x5e, name: 'CIRCUMFLEX', rules: [{ base: 0x61, result: 0xe2 }] }],
		key_names: [{ sc: 0x1e, name: 'Letter A' }],
		key_names_ext: [],
		descriptions: [
			{ lang: '040c', text: 'Disposition' },
			{ lang: '0409', text: 'Layout' }
		],
		language_names: [{ lang: '0409', text: 'French' }]
	});
});

test('a source without Windows metadata is refused', () => {
	for (const exports of [undefined, {}, { macos: {} }])
		assertRefused(() => convert({ exports }), 'source_windows_metadata', 'exports.windows');
});

test('the physical-key registry is required', () => {
	assert.throws(
		() => fromSource(source(), { physicalKeys: undefined }),
		/^Error: pass the physical-key registry as physicalKeys$/
	);
});

// =====================================
// ======= 2/ Columns ==================
// =====================================

test('each selector Windows can hold becomes its column', () => {
	const cases = [
		[[], 0],
		[['shift'], 1],
		[['control'], 2],
		[['control', 'shift'], 3],
		[['alt_right'], 6],
		[['alt', 'shift'], 7],
		[['kana'], 8],
		[['shift', 'kana'], 9],
		[['alt_right', 'kana'], 14]
	];
	const { model: tables, omitted } = convert({
		layers: cases.map(([required], i) => layer(`layer_${i}`, required))
	});
	assert.deepEqual(
		tables.columns,
		cases.map(([, mask]) => mask)
	);
	assert.deepEqual(omitted, []);
});

test('the AltGr flag comes from the Windows flags, an Option layer or an AltGr layer alone', () => {
	const flagsOf = (overrides) => convert(overrides).model.flags;
	const base = layer('base', []);
	assert.deepEqual(flagsOf({ windows: { flags: ['altgr'] } }), ['altgr']);
	assert.deepEqual(flagsOf({ layers: [base, layer('option', ['alt'])] }), ['altgr']);
	assert.deepEqual(flagsOf({ layers: [base, layer('altgr', ['alt_right'])] }), ['altgr']);
	assert.deepEqual(flagsOf({ layers: [base, layer('shift', ['shift'])], windows: {} }), []);
	assert.deepEqual(flagsOf({ windows: { flags: [] } }), []);
});

test('an optional modifier makes no column of its own', () => {
	const { model: tables, omitted } = convert({
		layers: [layer('base', [], {}, { optional: ['caps_lock', 'meta', 'shift'] })]
	});
	assert.deepEqual(tables.columns, [0]);
	assert.deepEqual(omitted, []);
});

test('a layer Windows has no column for is omitted, whatever its other modifiers', () => {
	const { model: tables, omitted } = convert({
		layers: [
			layer('base', [], texts({ KeyA: 'a' })),
			layer('command', ['meta'], texts({ KeyA: 'x', NumpadEqual: '=' })),
			layer('shift_command', ['shift', 'meta']),
			layer('caps_command', ['caps_lock', 'meta'], texts({ KeyS: 'x' })),
			layer('shift', ['shift'], texts({ KeyA: 'A' }))
		]
	});
	assert.deepEqual(omitted, [
		{ path: 'layers.command', reason: 'no_windows_column' },
		{ path: 'layers.shift_command', reason: 'no_windows_column' },
		{ path: 'layers.caps_command', reason: 'no_windows_column' }
	]);
	assert.deepEqual(tables.columns, [0, 1]);
	assert.deepEqual(tables.keys, [
		{ vk: 0x41, attributes: 0, cells: [{ char: 0x61 }, { char: 0x41 }] }
	]);
});

test('an alternative selector is omitted unless it is the same column', () => {
	const alternatives = [
		{ required: ['alt'], optional: [] },
		{ required: ['kana'], optional: [] },
		{ required: ['meta'], optional: [] }
	];
	const { omitted } = convert({
		layers: [layer('base', []), layer('altgr', ['alt_right'], {}, { alternatives })]
	});
	assert.deepEqual(omitted, [
		{ path: 'layers.altgr.alternatives[1]', reason: 'alternative_selector_not_on_windows' },
		{ path: 'layers.altgr.alternatives[2]', reason: 'alternative_selector_not_on_windows' }
	]);
});

test('a layout without AltGr has no column for an Option alternative either', () => {
	const alternatives = [{ required: ['alt'], optional: [] }];
	assert.deepEqual(
		convert({ layers: [layer('base', []), layer('command', ['meta'], {}, { alternatives })] })
			.omitted,
		[{ path: 'layers.command', reason: 'no_windows_column' }]
	);
});

test('two layers of one column are refused', () => {
	const layers = [layer('base', []), layer('altgr', ['alt_right']), layer('option', ['alt'])];
	assertRefused(() => convert({ layers }), 'source_column_duplicate', 'layers.option');
	assert.deepEqual(convert({ layers: layers.slice(0, 2) }).model.columns, [0, 6]);
});

test('the first column must be the base', () => {
	const base = layer('base', []);
	const shift = layer('shift', ['shift']);
	assertRefused(() => convert({ layers: [shift, base] }), 'source_base_column', 'layers');
	assertRefused(() => convert({ layers: [] }), 'source_base_column', 'layers');
	assert.deepEqual(convert({ layers: [base, shift] }).model.columns, [0, 1]);
});

// =====================================
// ======= 3/ Characters ===============
// =====================================

test('rows follow the registry order, one cell per column', () => {
	const { model: tables, omitted } = convert({
		layers: [
			layer('base', [], { ...texts({ KeyZ: 'z', KeyA: 'a' }), KeyS: { disabled: true } }),
			layer('shift', ['shift'], texts({ KeyQ: 'Q', KeyZ: 'ab' }))
		]
	});
	assert.deepEqual(omitted, []);
	assert.deepEqual(tables.keys, [
		{ vk: 0x51, attributes: 0, cells: [null, { char: 0x51 }] },
		{ vk: 0x41, attributes: 0, cells: [{ char: 0x61 }, null] },
		{ vk: 0x53, attributes: 0, cells: [null, null] },
		{ vk: 0x5a, attributes: 0, cells: [{ char: 0x7a }, { ligature: [0x61, 0x62] }] }
	]);
});

test('a mapping that types nothing Windows holds is omitted, layer by layer', () => {
	const { model: tables, omitted } = convert({
		layers: [
			layer('base', [], { KeyA: { action: 'Copy' }, KeyS: { text: 's' } }),
			layer('shift', ['shift'], { KeyA: { action: 'Paste' } })
		]
	});
	assert.deepEqual(omitted, [
		{ path: 'layers.base.keys.KeyA', reason: 'not_a_character' },
		{ path: 'layers.shift.keys.KeyA', reason: 'not_a_character' }
	]);
	assert.deepEqual(tables.keys[0], { vk: 0x41, attributes: 0, cells: [null, null] });
	assert.deepEqual(tables.keys[1], { vk: 0x53, attributes: 0, cells: [{ char: 0x73 }, null] });
});

test('a key without a Windows scan code is omitted once, a Caps Lock layer included', () => {
	const ignored = Object.keys(IGNORED_KEYS);
	const all = texts(Object.fromEntries(ignored.map((code) => [code, '='])));
	const { model: tables, omitted } = convert({
		layers: [
			layer('base', [], { ...all, ...texts({ KeyA: 'a' }) }),
			layer('shift', ['shift'], { ...all, ...texts({ KeyA: 'a' }) }),
			layer('caps', ['caps_lock'], texts({ KeyA: 'a', Fn: 'f' }))
		]
	});
	assert.deepEqual(
		omitted,
		[...ignored, 'Fn'].map((code) => ({ path: `keys.${code}`, reason: 'no_windows_scan_code' }))
	);
	assert.deepEqual(tables.keys, [
		{ vk: 0x41, attributes: 0, cells: [{ char: 0x61 }, { char: 0x61 }] }
	]);
});

// =====================================
// ======= 4/ Names, Kana and JIS ======
// =====================================

test('key names join the registry keys and the unplaced codes, sorted by scan code', () => {
	const { model: tables, omitted } = convert({
		keys: {
			KeyS: { name: 'Letter S' },
			KeyA: { name: 'Letter A' },
			KeyQ: { caps_altgr: true },
			AltRight: { name: 'Right Alt' },
			NumpadEnter: { name: 'Num Enter' }
		},
		windows: { key_names: { sc_54: 'Sys Req', sc_0a: 'Nine', e0_46: 'Break', e0_1d: 'Right Ctrl' } }
	});
	assert.deepEqual(tables.key_names, [
		{ sc: 0x0a, name: 'Nine' },
		{ sc: 0x1e, name: 'Letter A' },
		{ sc: 0x1f, name: 'Letter S' },
		{ sc: 0x54, name: 'Sys Req' }
	]);
	assert.deepEqual(tables.key_names_ext, [
		{ sc: 0x1c, name: 'Num Enter' },
		{ sc: 0x1d, name: 'Right Ctrl' },
		{ sc: 0x38, name: 'Right Alt' },
		{ sc: 0x46, name: 'Break' }
	]);
	assert.deepEqual(omitted, []);
});

test('a name on a key without a scan code is refused, its other fields are not', () => {
	assertRefused(
		() => convert({ keys: { NumpadEqual: { name: 'Num =' } } }),
		'source_key_name_unplaced',
		'keys.NumpadEqual'
	);
	assert.deepEqual(convert({ keys: { NumpadEqual: { caps_altgr: true } } }).model.key_names, []);
});

test('the lowest E0 code is an extended code, for a name and for the Kana key', () => {
	// Its low byte is 0, which no table row can hold: the model names the table it was put in.
	assert.throws(() => convert({ keys: { LowestE0: { name: 'Lowest' } } }), {
		code: 'kbd_scancode',
		path: 'key_names_ext[0].sc'
	});
	const layers = [layer('base', []), layer('kana', ['kana'])];
	assert.throws(() => convert({ layers, windows: { kana_key: 'LowestE0' } }), {
		code: 'kbd_scancode',
		path: 'scancodes_e0[0].sc'
	});
});

test('a Kana column is held by Right Alt through VK_OEM_8, or by the key the source names', () => {
	const layers = [layer('base', []), layer('shift', ['shift']), layer('kana', ['shift', 'kana'])];
	const byDefault = model({
		columns: [0, 1, 9],
		modifier_vks: { kana: 0xdf },
		scancodes_e0: [{ sc: 0x38, vk: 0xdf }]
	});
	assert.deepEqual(convert({ layers }).model, byDefault);
	assert.deepEqual(convert({ layers, windows: {} }).model, byDefault);
	assert.deepEqual(
		convert({ layers, windows: { kana_key: 'CapsLock' } }).model,
		model({
			columns: [0, 1, 9],
			modifier_vks: { kana: 0xdf },
			scancodes: [{ sc: 0x3a, vk: 0xdf }]
		})
	);
});

test('the Kana key needs a scan code only when a layer uses Kana', () => {
	const layers = [layer('base', []), layer('kana', ['kana'])];
	const windows = { kana_key: 'NumpadEqual' };
	assertRefused(() => convert({ layers, windows }), 'source_kana_key_unplaced', 'windows.kana_key');
	assertRefused(
		() => convert({ layers }, physicalKeys(['AltRight'])),
		'source_kana_key_unplaced',
		'windows.kana_key'
	);
	assert.deepEqual(convert({ windows }).model, model({ columns: [0] }));
});

test('a JIS source sends the input-method keys it types nothing on', () => {
	const physical = { base: 'iso', keyboard: 'jis' };
	assert.deepEqual(
		convert({ physical }).model,
		model({
			columns: [0],
			keyboard_type: 'jis',
			scancodes: [
				{ sc: 0x70, vk: 0xf2 },
				{ sc: 0x79, vk: 0x1c },
				{ sc: 0x7b, vk: 0x1d }
			]
		})
	);
	const abnt = convert({ physical: { base: 'iso', keyboard: 'abnt' } }).model;
	assert.deepEqual(abnt, model({ columns: [0] }));
});

test('a JIS source moves an input-method key once, to the virtual key the layout gives it', () => {
	const { model: tables, omitted } = convert({
		physical: { base: 'iso', keyboard: 'jis' },
		layers: [
			layer('base', [], texts({ KeyA: 'a', Convert: 'c', NonConvert: 'n' })),
			layer('kana', ['kana'])
		],
		keys: { KeyA: { virtual_key: 0x51 }, NonConvert: { virtual_key: 0xe3 } },
		windows: { kana_key: 'KanaMode' }
	});
	assert.deepEqual(tables.scancodes, [
		{ sc: 0x1e, vk: 0x51 },
		{ sc: 0x79, vk: 0x1c },
		{ sc: 0x7b, vk: 0xe3 },
		{ sc: 0x70, vk: 0xdf }
	]);
	assert.deepEqual(omitted, []);
});

test('the mappings of Windows alone replace those of every system, key by key', () => {
	const { model, omitted } = convert({
		layers: [
			layer('base', [], texts({ KeyA: 'a', KeyS: 's', KeyD: 'd' }), {
				platform_keys: {
					windows: { ...texts({ KeyA: 'w', KeyQ: 'q' }), KeyD: { disabled: true } },
					macos: texts({ KeyS: 'm' })
				}
			}),
			layer('shift', ['shift'], texts({ KeyA: 'A' }), { platform_keys: {} })
		]
	});
	assert.deepEqual(omitted, []);
	assert.deepEqual(
		model.keys.map((key) => [key.vk, key.cells]),
		[
			[0x51, [{ char: 0x71 }, null]],
			[0x41, [{ char: 0x77 }, { char: 0x41 }]],
			[0x53, [{ char: 0x73 }, null]],
			[0x44, [null, null]]
		]
	);
});

test('every Windows flag of the source reaches the model, altgr once', () => {
	const flags = (windows, required = []) =>
		convert({
			windows,
			layers: [layer('base', []), layer('other', required)].slice(0, required.length + 1)
		}).model.flags;
	assert.deepEqual(flags({ flags: ['shiftlock', 'lrm_rlm'] }), ['shiftlock', 'lrm_rlm']);
	assert.deepEqual(flags({ flags: ['altgr', 'shiftlock'] }, ['alt_right']), ['altgr', 'shiftlock']);
	assert.deepEqual(flags({ flags: ['shiftlock'] }, ['alt_right']), ['shiftlock', 'altgr']);
	assert.deepEqual(flags(undefined), []);
});

test('the key that holds Kana types nothing: its characters are listed, its move replaced', () => {
	const { model, omitted } = convert({
		layers: [layer('base', [], texts({ KeyA: 'a', KeyS: 's' })), layer('kana', ['kana'])],
		keys: { KeyA: { virtual_key: 0xe3 } },
		windows: { kana_key: 'KeyA' }
	});
	assert.deepEqual(model.scancodes, [{ sc: 0x1e, vk: 0xdf }]);
	assert.deepEqual(omitted, [{ path: 'keys.KeyA', reason: 'key_holds_kana' }]);
});

test('the flags of the model are its own list', () => {
	const flags = ['shiftlock'];
	const { model } = convert({ windows: { flags } });
	model.flags.push('lrm_rlm');
	assert.deepEqual(flags, ['shiftlock']);
});
