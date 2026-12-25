// packages/layout/generator/tests/common/unit/emit-c.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL C Emitter Tests
 * DESCRIPTION:
 * Pins what the C emitter writes for a tables model:
 * 1. the VK_TO_WCHARS rows and the ModNumber array, on hand-worked models;
 * 2. the complete C text of the smallest and of a richer model, each table
 *    justified against kbd.h in lib/emit-c-expected.cjs;
 * 3. each optional table alone (ligatures, dead keys, names), read back by an
 *    independent reader of C initializers.
 * The resource script and the module definition are in emit-c-resources.test.cjs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const Emit = require('../../../src/common/kbd-dll/emit-c.cjs');
const { baseKey } = require('./lib/model-fixtures.cjs');
const { FULL_C, MINIMAL_C } = require('./lib/emit-c-expected.cjs');
const {
	bannerFile,
	emptyModel,
	fullModel,
	readKbdTables,
	readTables
} = require('./lib/emit-c-fixtures.cjs');

// kbd.h's WCH_NONE.
const NONE = 0xf000;

/** The rows of a model's own keys, before the ten system keys. */
const ownRows = (model) => Emit.mainRows(model).slice(0, -10);
const tablesOf = (over) => readTables(Emit.emitC(emptyModel(over)));
const kbdTablesOf = (over) => readKbdTables(Emit.emitC(emptyModel(over)));

// ===============================
// ======= 1/ Main rows ==========
// ===============================

test('a plain key is one row: its characters, WCH_LGTR and WCH_NONE', () => {
	const key = baseKey({ attributes: 5, cells: [{ char: 0x61 }, { ligature: [0x66, 0x69] }, null] });
	assert.deepEqual(ownRows(emptyModel({ columns: [0, 1, 6], keys: [key] })), [
		{ vk: 0x41, attr: 5, wch: [0x61, 0xf002, NONE] }
	]);
});

test('a dead cell adds a 0xff row holding the dead characters only', () => {
	const keys = [
		baseKey({ cells: [{ char: 0x61 }, { dead: 0x5e }, null, { ligature: [0x66, 0x69] }] }),
		baseKey({ vk: 0x42, cells: [{ char: 0x62 }, { char: 0x42 }, null, null] })
	];
	assert.deepEqual(ownRows(emptyModel({ columns: [0, 1, 2, 6], keys })), [
		{ vk: 0x41, attr: 0, wch: [0x61, 0xf001, NONE, 0xf002] },
		{ vk: 0xff, attr: 0, wch: [NONE, 0x5e, NONE, NONE] },
		{ vk: 0x42, attr: 0, wch: [0x62, 0x42, NONE, NONE] }
	]);
});

test('a Caps Lock key adds a 0xff row holding its Caps Lock characters', () => {
	const key = baseKey({ vk: 0x32, attributes: 2, caps_cells: [{ char: 0xc9 }, null] });
	assert.deepEqual(ownRows(emptyModel({ keys: [key] })), [
		{ vk: 0x32, attr: 2, wch: [0x61, 0x41] },
		{ vk: 0xff, attr: 0, wch: [0xc9, NONE] }
	]);
});

test('the ten system keys follow, with Ctrl characters in the Ctrl column', () => {
	assert.deepEqual(Emit.mainRows(emptyModel({ columns: [0, 2, 1] })), [
		{ vk: 0x09, attr: 0, wch: [0x09, NONE, 0x09] },
		{ vk: 0x6b, attr: 0, wch: [0x2b, NONE, 0x2b] },
		{ vk: 0x6f, attr: 0, wch: [0x2f, NONE, 0x2f] },
		{ vk: 0x6a, attr: 0, wch: [0x2a, NONE, 0x2a] },
		{ vk: 0x6d, attr: 0, wch: [0x2d, NONE, 0x2d] },
		{ vk: 0x08, attr: 0, wch: [0x08, 0x7f, 0x08] },
		{ vk: 0x03, attr: 0, wch: [0x03, 0x03, 0x03] },
		{ vk: 0x1b, attr: 0, wch: [0x1b, 0x1b, 0x1b] },
		{ vk: 0x0d, attr: 0, wch: [0x0d, 0x0a, 0x0d] },
		{ vk: 0x20, attr: 0, wch: [0x20, 0x20, 0x20] }
	]);
});

test('a system key character whose column is absent is left out', () => {
	// Without a Shift or a Ctrl column only the base characters remain.
	const expected = [
		[0x09, 0x09],
		[0x6b, 0x2b],
		[0x6f, 0x2f],
		[0x6a, 0x2a],
		[0x6d, 0x2d],
		[0x08, 0x08],
		[0x03, 0x03],
		[0x1b, 0x1b],
		[0x0d, 0x0d],
		[0x20, 0x20]
	].map(([vk, unit]) => ({ vk, attr: 0, wch: [unit, NONE] }));
	assert.deepEqual(Emit.mainRows(emptyModel({ columns: [0, 8] })), expected);
});

test('a system key the layout defines keeps the layout characters, once', () => {
	const key = baseKey({ vk: 0x20, cells: [{ char: 0x20 }, { char: 0xa0 }] });
	const rows = Emit.mainRows(emptyModel({ keys: [key] }));
	assert.equal(rows.length, 10);
	assert.deepEqual(
		rows.filter((row) => row.vk === 0x20),
		[{ vk: 0x20, attr: 0, wch: [0x20, 0xa0] }]
	);
	assert.deepEqual(
		rows.map((row) => row.vk),
		[0x20, 0x09, 0x6b, 0x6f, 0x6a, 0x6d, 0x08, 0x03, 0x1b, 0x0d]
	);
});

// =================================
// ======= 2/ Mod numbers ==========
// =================================

test('each modifier combination gives its column, or SHFT_INVALID', () => {
	const X = 0x0f;
	const cases = [
		// Shift, Ctrl and Alt always count, even in a layout with a base column only.
		[[0], [0, X, X, X, X, X, X, X]],
		[
			[0, 1],
			[0, 1, X, X, X, X, X, X]
		],
		// The column order is the model's, not the order of the bits.
		[
			[0, 7, 6, 1, 2],
			[0, 3, 4, X, X, X, 2, 1]
		],
		// Kana doubles the array, and its bit alone is a column.
		[
			[0, 8, 9],
			[0, X, X, X, X, X, X, X, 1, 2, X, X, X, X, X, X]
		]
	];
	for (const [columns, expected] of cases)
		assert.deepEqual(Emit.modNumbers(emptyModel({ columns })), expected, `columns ${columns}`);
});

test('Loya without Roya leaves the Roya combinations out', () => {
	// Shift, Ctrl, Alt and Loya are 0x27, hence 40 combinations; Loya is 0x20.
	const numbers = Emit.modNumbers(emptyModel({ columns: [0, 0x20] }));
	assert.equal(numbers.length, 40);
	assert.deepEqual(
		numbers.map((column, bits) => [bits, column]).filter(([, column]) => column !== 0x0f),
		[
			[0, 0],
			[0x20, 1]
		]
	);
});

// =====================================
// ======= 3/ Complete C texts =========
// =====================================

test('the smallest model gives the expected C text', () => {
	assert.equal(bannerFile(Emit.emitC(emptyModel())), MINIMAL_C);
});

test('a model using every table gives the expected C text', () => {
	assert.equal(bannerFile(Emit.emitC(fullModel())), FULL_C);
});

test('the emitter names the four images it writes for', () => {
	assert.deepEqual(Emit.ARCHES, ['x86', 'wow64', 'x64', 'arm64']);
});

test('an invalid model is refused before any text', () => {
	for (const emit of [Emit.emitC, Emit.emitRc, Emit.emitDef]) {
		assert.throws(() => emit(emptyModel({ dll_name: 'ninechars' })), {
			name: 'ModelError',
			code: 'kbd_dll_name',
			path: 'dll_name'
		});
		assert.match(emit(emptyModel({ dll_name: 'eightchr' })), /\beightchr\b/);
	}
});

// ===================================
// ======= 4/ Optional tables ========
// ===================================

test('no ligature: no table, no type, a null pointer and zero sizes', () => {
	const text = Emit.emitC(emptyModel({ keys: [baseKey()] }));
	const { nLgMax, cbLgEntry, pLigature } = readKbdTables(text);
	assert.deepEqual(
		{ nLgMax, cbLgEntry, pLigature },
		{ nLgMax: 0, cbLgEntry: 0, pLigature: { ref: null } }
	);
	assert.equal(readTables(text).aLigature, undefined);
	assert.doesNotMatch(text, /LIGATURE_N/);
});

test('one ligature: a table as wide as it, and its terminator', () => {
	const keys = [baseKey({ cells: [{ char: 0x61 }, { ligature: [0x66, 0x69] }] })];
	assert.deepEqual(tablesOf({ keys }).aLigature, {
		type: 'LIGATURE_N',
		value: [
			[0x41, 1, [0x66, 0x69]],
			[0, 0, [0, 0]]
		]
	});
	const { nLgMax, cbLgEntry, pLigature } = kbdTablesOf({ keys });
	assert.equal(nLgMax, 2);
	assert.deepEqual(cbLgEntry, { sizeof: 'LIGATURE_N' });
	assert.deepEqual(pLigature, { ref: 'aLigature' });
});

test('ligatures of several lengths: the shorter ones end with WCH_NONE', () => {
	const keys = [
		baseKey({ cells: [{ ligature: [0x31, 0x32, 0x33, 0x34] }, { ligature: [0x35, 0x36] }] }),
		baseKey({ vk: 0x42, cells: [{ ligature: [0x37, 0x38, 0x39] }, null] })
	];
	assert.deepEqual(tablesOf({ keys }).aLigature.value, [
		[0x41, 0, [0x31, 0x32, 0x33, 0x34]],
		[0x41, 1, [0x35, 0x36, NONE, NONE]],
		[0x42, 0, [0x37, 0x38, 0x39, NONE]],
		[0, 0, [0, 0, 0, 0]]
	]);
	assert.equal(kbdTablesOf({ keys }).nLgMax, 4);
});

test('no dead key: no table and two null pointers', () => {
	const tables = tablesOf({});
	assert.equal(tables.aDeadKey, undefined);
	assert.equal(tables.aKeyNamesDead, undefined);
	const { pDeadKey, pKeyNamesDead } = kbdTablesOf({});
	assert.deepEqual([pDeadKey, pKeyNamesDead], [{ ref: null }, { ref: null }]);
});

test('unnamed dead keys: their transitions, and no name table', () => {
	// U+E000 has its high bit set: the packed DWORD must stay unsigned.
	const over = {
		dead_keys: [
			{ dead: 0xe000, rules: [{ base: 0x65, result: 0xe8, dead: false }] },
			{ dead: 0x60, rules: [{ base: 0x61, result: 0xe000, dead: true }] }
		]
	};
	const tables = tablesOf(over);
	assert.deepEqual(tables.aDeadKey, {
		type: 'DEADKEY',
		value: [
			[0xe0000065, 0xe8, 0],
			[0x00600061, 0xe000, 1],
			[0, 0, 0]
		]
	});
	assert.equal(tables.aKeyNamesDead, undefined);
	const { pDeadKey, pKeyNamesDead } = kbdTablesOf(over);
	assert.deepEqual([pDeadKey, pKeyNamesDead], [{ ref: 'aDeadKey' }, { ref: null }]);
});

test('a named dead key: its name follows its character, unnamed ones have no entry', () => {
	const rules = [{ base: 0x65, result: 0xe8 }];
	const over = {
		dead_keys: [
			{ dead: 0x5e, rules },
			{ dead: 0x60, name: 'é😀', rules }
		]
	};
	const tables = tablesOf(over);
	assert.deepEqual(tables.aDeadName_0, {
		type: 'WCHAR',
		value: [0x60, 0xe9, 0xd83d, 0xde00, 0]
	});
	assert.equal(tables.aDeadName_1, undefined);
	assert.deepEqual(tables.aKeyNamesDead.value, [[{ ref: 'aDeadName_0' }], [{ ref: null }]]);
	assert.deepEqual(kbdTablesOf(over).pKeyNamesDead, { ref: 'aKeyNamesDead' });
});

test('key names: each table names its own scan codes, and stays when empty', () => {
	const over = { key_names_ext: [{ sc: 0xff, name: 'Fn' }] };
	const tables = tablesOf(over);
	assert.deepEqual(tables.aKeyNames.value, [[0, { ref: null }]]);
	assert.deepEqual(tables.aKeyNamesExt.value, [
		[0xff, { ref: 'aKeyNamesExt_0' }],
		[0, { ref: null }]
	]);
	assert.deepEqual(tables.aKeyNamesExt_0.value, [0x46, 0x6e, 0]);
	const { pKeyNames, pKeyNamesExt } = kbdTablesOf(over);
	assert.deepEqual([pKeyNames, pKeyNamesExt], [{ ref: 'aKeyNames' }, { ref: 'aKeyNamesExt' }]);
});
