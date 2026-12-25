// packages/layout/generator/tests/common/unit/model.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout Tables Model Tests
 * DESCRIPTION:
 * Pins what `check` accepts and refuses (stable code and path, both sides of
 * every bound) and the tables the model derives for the emitter.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const Model = require('../../../src/common/kbd-dll/model.cjs');
const C = require('../../../src/common/kbd-dll/constants.cjs');
const { baseModel, baseKey } = require('./lib/model-fixtures.cjs');

/** Asserts `check` refuses the model with exactly this code and path. */
function refuses(model, code, path) {
	assert.throws(
		() => Model.check(model),
		(error) => {
			assert.ok(error instanceof Model.ModelError, String(error));
			assert.equal(error.code, code);
			assert.equal(error.path, path);
			return true;
		}
	);
}

/** Asserts `check` accepts the model and hands back the very same object. */
function accepts(model) {
	assert.equal(Model.check(model), model);
}

const withKey = (key, over = {}) => baseModel({ keys: [baseKey(key)], ...over });
const withCell = (cell, over = {}) => withKey({ cells: [null, cell] }, over);
const dead = (unit, rules = [{ base: 0x65, result: 0xea }], over = {}) => ({
	dead: unit,
	rules,
	...over
});
const withDead = (...deadKeys) => baseModel({ dead_keys: deadKeys });
const units = (count) => Array.from({ length: count }, (_, i) => 0x61 + i);

test('the published format constants', () => {
	assert.equal(Model.FORMAT, 'ergopti-kbd-tables');
	assert.equal(Model.VERSION, 1);
	assert.equal(Model.MAX_COLUMNS, 15);
	assert.equal(Model.MAX_LIGATURE_UNITS, 15);
});

test('a refusal carries its name, code, path and message', () => {
	const error = new Model.ModelError('kbd_vk', 'keys[0].vk');
	assert.equal(error.name, 'ModelError');
	assert.equal(error.message, 'kbd_vk: keys[0].vk');
	assert.equal(error.code, 'kbd_vk');
	assert.equal(error.path, 'keys[0].vk');
});

test('a model without any optional section is accepted', () => {
	accepts(baseModel());
});

test('a model lists its keys and its dead keys, even when it has none', () => {
	// The emitter, the writer and the comparison read both lists.
	for (const field of ['keys', 'dead_keys'])
		for (const value of [undefined, null, {}])
			refuses(baseModel({ [field]: value }), 'kbd_list_missing', field);
});

test('a model with every optional section empty is accepted', () => {
	accepts(
		baseModel({
			flags: [],
			keys: [],
			dead_keys: [],
			scancodes: [],
			scancodes_e0: [],
			key_names: [],
			key_names_ext: [],
			modifier_vks: {}
		})
	);
});

test('only this format and version are read', () => {
	for (const model of [null, undefined, baseModel({ format: 'other' })])
		refuses(model, 'kbd_format', 'format');
	for (const version of [2, '1', undefined])
		refuses(baseModel({ version }), 'kbd_version', 'version');
});

test('dll_name is 1 to 8 lowercase letters or digits, a letter first', () => {
	for (const name of ['a', 'a1', 'abcdefgh']) accepts(baseModel({ dll_name: name }));
	for (const name of ['', 'abcdefghi', '1abc', 'Abc', 'a_b', 'abc-', ['abc'], undefined])
		refuses(baseModel({ dll_name: name }), 'kbd_dll_name', 'dll_name');
});

test('layout_text and locale_name are non-empty text without controls or quotes', () => {
	for (const field of ['layout_text', 'locale_name']) {
		accepts(baseModel({ [field]: ' ' }));
		for (const value of ['', 'a\u0000', 'a\u001fb', 'a"b', 5, undefined])
			refuses(baseModel({ [field]: value }), 'kbd_text_invalid', field);
	}
});

test('lcid is four lowercase hex digits other than 0000', () => {
	for (const lcid of ['0001', '040c', 'ffff']) accepts(baseModel({ lcid }));
	for (const lcid of ['0000', '040C', '40c', '0040c', '040c0', '040g', ['040c'], undefined])
		refuses(baseModel({ lcid }), 'kbd_lcid', 'lcid');
});

test('only the three locale flags are known', () => {
	accepts(baseModel({ flags: ['altgr', 'shiftlock', 'lrm_rlm'] }));
	for (const flags of [['kana'], ['altgr', 'kana'], ['toString'], 'altgr'])
		refuses(baseModel({ flags }), 'kbd_flag_unknown', 'flags');
});

test('a version is one to four decimal parts of 16 bits, completed with zeros', () => {
	const parts = (version_string) => {
		const model = baseModel({ version_string });
		accepts(model);
		return Model.versionParts(model);
	};
	assert.deepEqual(parts(undefined), [1, 0, 0, 0]);
	assert.deepEqual(parts(''), [1, 0, 0, 0]);
	assert.deepEqual(parts('3'), [3, 0, 0, 0]);
	assert.deepEqual(parts('12.34'), [12, 34, 0, 0]);
	assert.deepEqual(parts('2.05.65535.7'), [2, 5, 65535, 7]);
	const refused = [
		'1.2.3.4.5',
		'1..2',
		'1.',
		'.1',
		'0x10',
		' 1',
		'1e3',
		'-1',
		'1.65536',
		'x1',
		'1x'
	];
	for (const version of [...refused, 1, ['1.0']])
		refuses(baseModel({ version_string: version }), 'kbd_version_string', 'version_string');
});

test('keyboard_type is absent or jis', () => {
	accepts(baseModel({ keyboard_type: 'jis' }));
	for (const type of ['generic', 'abnt', '', null])
		refuses(baseModel({ keyboard_type: type }), 'kbd_keyboard_type', 'keyboard_type');
});

test('columns are a list of one to 15 entries', () => {
	const first = (count) => Array.from({ length: count }, (_, i) => i);
	accepts(baseModel({ columns: [0] }));
	accepts(baseModel({ columns: first(15) }));
	// kbd.h's ModNumber says « no column » with 15: a sixteenth column could never type.
	for (const columns of [[], undefined, { length: 1, 0: 0 }, first(16)])
		refuses(baseModel({ columns }), 'kbd_columns', 'columns');
});

test('the first column is the unmodified one', () => {
	refuses(baseModel({ columns: [1, 0] }), 'kbd_columns_base', 'columns[0]');
});

test('a column is a combination of the six modifier bits', () => {
	accepts(baseModel({ columns: [0, 1, 2, 4, 8, 16, 32, 63] }));
	// Neither 2 ** 32 nor its opposite has a bit inside the 32 a mask test sees.
	for (const bits of [64, 2 ** 32, -1, -(2 ** 32), 1.5, '1'])
		refuses(baseModel({ columns: [0, bits] }), 'kbd_column_bits', 'columns[1]');
});

test('no column is listed twice', () => {
	refuses(baseModel({ columns: [0, 1, 1] }), 'kbd_column_duplicate', 'columns');
});

test('a stored character is a non-reserved UTF-16 code unit', () => {
	for (const char of [1, 0xefff, 0xf003, 0xffff]) accepts(withCell({ char }));
	const at = 'keys[0].cells[1].char';
	for (const char of [0, 0x10000, -1, 65.5, '65'])
		refuses(withCell({ char }), 'kbd_unit_invalid', at);
	for (const char of [0xf000, 0xf001, 0xf002]) refuses(withCell({ char }), 'kbd_unit_reserved', at);
});

test('a cell is null or holds exactly one of char, dead or ligature', () => {
	accepts(withCell(null));
	const callable = Object.assign(() => {}, { char: 0x61 });
	for (const cell of [
		undefined,
		0x61,
		'a',
		callable,
		{},
		{ other: 1 },
		{ char: 0x61, extra: 1 },
		{ char: 0x61, dead: 0x61 },
		Object.create({ char: 0x61 })
	])
		refuses(withCell(cell), 'kbd_cell_invalid', 'keys[0].cells[1]');
});

test('a dead cell names a declared dead key', () => {
	const over = { dead_keys: [dead(0xb4)] };
	accepts(withCell({ dead: 0xb4 }, over));
	refuses(withCell({ dead: 0x60 }, over), 'kbd_dead_undeclared', 'keys[0].cells[1].dead');
	refuses(withCell({ dead: 0xb4 }), 'kbd_dead_undeclared', 'keys[0].cells[1].dead');
	refuses(withCell({ dead: 0 }, over), 'kbd_unit_invalid', 'keys[0].cells[1].dead');
});

test('a ligature holds 2 to 15 code units', () => {
	for (const count of [2, 15]) accepts(withCell({ ligature: units(count) }));
	for (const ligature of [units(0), units(1), units(16), 'ab', { length: 3 }])
		refuses(withCell({ ligature }), 'kbd_ligature_length', 'keys[0].cells[1].ligature');
	refuses(
		withCell({ ligature: [0x61, 0xf002] }),
		'kbd_unit_reserved',
		'keys[0].cells[1].ligature[1]'
	);
});

test('a dead character is a valid unit declared once', () => {
	accepts(withDead(dead(0xb4), dead(0x60)));
	refuses(withDead(dead(0xf001)), 'kbd_unit_reserved', 'dead_keys[0].dead');
	refuses(withDead(dead(0xb4), dead(0xb4)), 'kbd_dead_duplicate', 'dead_keys[1]');
});

test('a dead key has at least one rule', () => {
	for (const rules of [[], undefined, { length: 1 }])
		refuses(withDead({ dead: 0xb4, rules }), 'kbd_dead_empty', 'dead_keys[0]');
});

test('a dead rule holds two valid units', () => {
	const rules = (rule) => withDead(dead(0xb4, [{ base: 0x61, result: 0xe1 }, rule]));
	refuses(rules({ base: 0, result: 0xe9 }), 'kbd_unit_invalid', 'dead_keys[0].rules[1].base');
	refuses(
		rules({ base: 0x65, result: 0xf000 }),
		'kbd_unit_reserved',
		'dead_keys[0].rules[1].result'
	);
});

test('a base is used once per dead key', () => {
	const rules = [
		{ base: 0x65, result: 0xe9 },
		{ base: 0x65, result: 0xe8 }
	];
	refuses(withDead(dead(0xb4, rules)), 'kbd_dead_rule_duplicate', 'dead_keys[0].rules[1]');
	accepts(withDead(dead(0xb4), dead(0x60)));
});

test('a chained result is a declared dead key, a plain one is free', () => {
	const chain = (result, flag) => dead(0xb4, [{ base: 0x65, result, dead: flag }]);
	accepts(withDead(chain(0x60, true), dead(0x60)));
	accepts(withDead(chain(0xb4, true)));
	accepts(withDead(chain(0x60, false)));
	refuses(withDead(chain(0x60, true)), 'kbd_dead_chain_undeclared', 'dead_keys[0].rules[0]');
});

test('a dead key name is optional but never empty', () => {
	accepts(withDead(dead(0xb4, undefined, { name: 'ACUTE' })));
	for (const name of ['', 5, null])
		refuses(withDead(dead(0xb4, undefined, { name })), 'kbd_text_invalid', 'dead_keys[0].name');
});

test('modifier_vks is an object', () => {
	for (const value of [null, [], 5, 'x'])
		refuses(baseModel({ modifier_vks: value }), 'kbd_modifier_vks', 'modifier_vks');
});

test('only Kana, Roya and Loya can move, to a virtual key 1 to 0xfe', () => {
	for (const name of ['kana', 'roya', 'loya']) {
		for (const vk of [1, 0xfe]) accepts(baseModel({ modifier_vks: { [name]: vk } }));
		for (const vk of [0, 0xff, 1.5, '5'])
			refuses(baseModel({ modifier_vks: { [name]: vk } }), 'kbd_vk', `modifier_vks.${name}`);
	}
	for (const name of ['shift', 'ctrl', 'alt'])
		refuses(
			baseModel({ modifier_vks: { [name]: 0xdf } }),
			'kbd_modifier_vks',
			`modifier_vks.${name}`
		);
});

test('E0 moves are a list of one-time scan codes 1 to 0x7f and virtual keys', () => {
	const e0 = (...entries) => baseModel({ scancodes_e0: entries });
	accepts(e0({ sc: 1, vk: 1 }, { sc: 0x7f, vk: 0xfe }));
	refuses(baseModel({ scancodes_e0: {} }), 'kbd_scancode', 'scancodes_e0');
	for (const sc of [0, 0x80, 1.5, '5'])
		refuses(e0({ sc, vk: 1 }), 'kbd_scancode', 'scancodes_e0[0].sc');
	refuses(e0({ sc: 0x38, vk: 1 }, { sc: 0x38, vk: 2 }), 'kbd_scancode', 'scancodes_e0[1].sc');
	for (const vk of [0, 0xff, 1.5, '5'])
		refuses(e0({ sc: 0x38, vk }), 'kbd_vk', 'scancodes_e0[0].vk');
});

test('a key has a virtual key 1 to 0xfe, used once', () => {
	for (const vk of [1, 0xfe]) accepts(withKey({ vk }));
	for (const vk of [0, 0xff, 1.5, '65']) refuses(withKey({ vk }), 'kbd_vk', 'keys[0].vk');
	const keys = [baseKey(), baseKey({ vk: 0x42 }), baseKey()];
	refuses(baseModel({ keys }), 'kbd_key_duplicate', 'keys[2]');
});

test('attributes are a mask of the four known ones', () => {
	for (const attributes of [0, 1, 4, 8, 13]) accepts(withKey({ attributes }));
	const sgcaps = { attributes: 15, caps_cells: [null, null] };
	accepts(withKey(sgcaps));
	for (const attributes of [16, 2 ** 32, -1, -(2 ** 32), 1.5, '1', undefined])
		refuses(withKey({ attributes }), 'kbd_attributes', 'keys[0].attributes');
});

test('a key has exactly one cell per column', () => {
	for (const cells of [[null], [null, null, null], undefined, { length: 2 }])
		refuses(withKey({ cells }), 'kbd_cells_count', 'keys[0].cells');
});

test('caps_cells goes with the sgcaps attribute and only with it', () => {
	refuses(withKey({ attributes: 2 }), 'kbd_sgcaps_row', 'keys[0].caps_cells');
	refuses(withKey({ caps_cells: [null, null] }), 'kbd_sgcaps_row', 'keys[0].caps_cells');
});

test('a Caps Lock row holds one character or nothing per column', () => {
	const sg = (caps_cells, cells = [null, { char: 0x61 }]) =>
		withKey({ attributes: 2, cells, caps_cells }, { dead_keys: [dead(0xb4)] });
	accepts(sg([null, { char: 0x41 }]));
	accepts(sg([null, null], [null, { ligature: [0x61, 0x62] }]));
	for (const row of [[null], [null, null, null]])
		refuses(sg(row), 'kbd_cells_count', 'keys[0].caps_cells');
	refuses(sg([null, { char: 0 }]), 'kbd_unit_invalid', 'keys[0].caps_cells[1].char');
	for (const cell of [{ dead: 0xb4 }, { ligature: [0x61, 0x62] }])
		refuses(sg([null, cell]), 'kbd_sgcaps_cell', 'keys[0].caps_cells[1]');
});

test('a Caps Lock row key cannot also hold a dead character', () => {
	const model = withKey(
		{ attributes: 2, cells: [{ char: 0x61 }, { dead: 0xb4 }], caps_cells: [null, null] },
		{ dead_keys: [dead(0xb4)] }
	);
	refuses(model, 'kbd_sgcaps_dead', 'keys[0]');
});

test('character key moves are scan codes 1 to 0x7f and virtual keys 1 to 0xfe', () => {
	const moves = (entry) => baseModel({ scancodes: [entry] });
	accepts(moves({ sc: 1, vk: 1 }));
	accepts(moves({ sc: 0x7f, vk: 0xfe }));
	for (const sc of [0, 0x80, 1.5, '5'])
		refuses(moves({ sc, vk: 1 }), 'kbd_scancode', 'scancodes[0].sc');
	for (const vk of [0, 0xff, 1.5, '5']) refuses(moves({ sc: 1, vk }), 'kbd_vk', 'scancodes[0].vk');
});

test('a key name has a scan code 1 to 0xff and a text', () => {
	for (const field of ['key_names', 'key_names_ext']) {
		const named = (entry) => baseModel({ [field]: [entry] });
		for (const sc of [1, 0xff]) accepts(named({ sc, name: 'Esc' }));
		for (const sc of [0, 0x100, 1.5, '5'])
			refuses(named({ sc, name: 'Esc' }), 'kbd_scancode', `${field}[0].sc`);
		for (const name of ['', 5, undefined])
			refuses(named({ sc: 1, name }), 'kbd_text_invalid', `${field}[0].name`);
	}
});

test('Shift, Ctrl and Alt are declared even with a single base column', () => {
	const model = baseModel({ columns: [0] });
	assert.deepEqual(Model.modifierNames(model), ['shift', 'ctrl', 'alt']);
	assert.deepEqual(Model.modifierKeys(model), [
		{ name: 'shift', vk: 0x10, bit: 1 },
		{ name: 'ctrl', vk: 0x11, bit: 2 },
		{ name: 'alt', vk: 0x12, bit: 4 }
	]);
});

test('Kana, Roya and Loya are declared when a column uses them, in bit order', () => {
	const names = (columns) => Model.modifierNames(baseModel({ columns }));
	assert.deepEqual(names([0, 32]), ['shift', 'ctrl', 'alt', 'loya']);
	assert.deepEqual(names([0, 9]), ['shift', 'ctrl', 'alt', 'kana']);
	assert.deepEqual(Model.modifierKeys(baseModel({ columns: [0, 32, 16, 8] })).slice(3), [
		{ name: 'kana', vk: 0x15, bit: 8 },
		{ name: 'roya', vk: 0x96, bit: 16 },
		{ name: 'loya', vk: 0x95, bit: 32 }
	]);
});

test('a modifier_vks override moves only the modifier it names', () => {
	const model = baseModel({ columns: [0, 8, 16], modifier_vks: { kana: 0xdf } });
	assert.deepEqual(
		Model.modifierKeys(model).map((key) => key.vk),
		[0x10, 0x11, 0x12, 0xdf, 0x96]
	);
	assert.equal(C.MOD_VK.kana, 0x15);
});

test('the E0 table is the standard one in scan-code order', () => {
	const table = Model.e0Table(baseModel());
	assert.equal(table.length, 38);
	assert.deepEqual(table[0], [0x10, 0xb1]);
	assert.deepEqual(table[37], [0x6d, 0xb5]);
	const codes = table.map(([sc]) => sc);
	assert.deepEqual(
		codes,
		[...codes].sort((a, b) => a - b)
	);
	assert.deepEqual(
		table.find(([sc]) => sc === 0x1c),
		[0x1c, 0x0d]
	);
});

test('scancodes_e0 replaces and adds entries without touching the shared table', () => {
	const moved = Model.e0Table(
		baseModel({
			scancodes_e0: [
				{ sc: 0x38, vk: 0xdf },
				{ sc: 0x11, vk: 0x41 }
			]
		})
	);
	assert.equal(moved.length, 39);
	assert.deepEqual(moved.slice(0, 2), [
		[0x10, 0xb1],
		[0x11, 0x41]
	]);
	assert.deepEqual(
		moved.find(([sc]) => sc === 0x38),
		[0x38, 0xdf]
	);
	const after = Model.e0Table(baseModel());
	assert.equal(after.length, 38);
	assert.deepEqual(
		after.find(([sc]) => sc === 0x38),
		[0x38, 0xa5]
	);
});

test('the scan-code table is a moved copy of the standard 128 entries', () => {
	const moved = Model.scanTable(baseModel({ scancodes: [{ sc: 0x10, vk: 0x41 }] }));
	assert.equal(moved[0x10], 0x41);
	assert.equal(moved[0x11], 0x57);
	const standard = Model.scanTable(baseModel());
	assert.equal(Object.keys(standard).length, 128);
	assert.equal(standard[0x10], 0x51);
	assert.equal(C.DEFAULT_SCANCODES[0x10], 0x51);
});

test('the keyboard type is the 101/102-key one unless the model says jis', () => {
	assert.deepEqual(Model.keyboardType(baseModel()), { type: 4, subtype: 0 });
	assert.deepEqual(Model.keyboardType(baseModel({ keyboard_type: 'jis' })), {
		type: 7,
		subtype: 2
	});
});

test('the locale flags word holds the KLLF bits low and version 1 high', () => {
	const word = (flags) => Model.localeFlags(baseModel({ flags }));
	assert.equal(word(undefined), 0x10000);
	assert.equal(word(['altgr']), 0x10001);
	assert.equal(word(['shiftlock']), 0x10002);
	assert.equal(word(['lrm_rlm']), 0x10004);
	assert.equal(word(['altgr', 'shiftlock', 'lrm_rlm']), 0x10007);
});
