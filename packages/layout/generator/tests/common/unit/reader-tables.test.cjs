// packages/layout/generator/tests/common/unit/reader-tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout DLL Reader Table Tests
 * DESCRIPTION:
 * Checks how the reader reads kbd.h's tables from hand-made images
 * (lib/reader-fixtures.cjs): KBDTABLES' own values, the modifiers and their
 * columns, then the character tables. Each refusal of a count, a size or a row
 * stands beside the nearest image that is accepted.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	FOLLOW,
	layoutOf,
	oneTable,
	read,
	refused,
	small,
	smallLayout
} = require('./lib/reader-fixtures.cjs');

// ===================================
// ===== 1/ KBDTABLES' own values
// ===================================

test('KBD_VERSION is 1 above the locale flags', () => {
	const fault = 'KBD_VERSION is not 1';
	assert.equal(layoutOf({ flags: 0x0001ffff }).flags, 0xffff);
	for (const flags of [0x00000001, 0x00020000, 0x80010000, 0xffff0000])
		refused(small({ flags }), fault);
});

test('the modifiers, the characters and the scan codes are mandatory', () => {
	const fault = 'a mandatory table is missing';
	refused(small({ modNumber: null }), fault);
	refused(small({ tables: null }), fault);
	refused(small({ scan: null }), fault);
	// The modifiers' own list is one pointer further; an empty list is still a list.
	const image = small({}, { relocs: { 'slot:pVkToBit': null } });
	refused(image.poke('slot:pVkToBit', 0, 4, 0).poke('slot:pVkToBit', 4, 4, 0), fault, 'pVkToBit');
	assert.deepEqual(layoutOf({ bits: [] }).modifiers, []);
});

test('the keyboard type is 4, or 7 with the 106-key sub-type', () => {
	const fault = 'keyboard type is neither 4 nor 7 (106-key)';
	for (const [type, subType] of [
		[4, 2],
		[4, 1],
		[7, 0],
		[7, 1],
		[7, 3],
		[0, 0],
		[5, 0],
		[8, 2]
	])
		refused(small({ type, subType }), fault);
	const jis = read(small({ type: 7, subType: 2 }));
	assert.equal(jis.keyboard_type, 7);
	assert.deepEqual(jis.layout.keyboard_type, { type: 7, subtype: 2 });
});

test('the scan code list has bMaxVSCtoVK entries', () => {
	const scan = [0, 0x1b, 0x0131];
	assert.deepEqual(layoutOf({ scan }).scancodes, scan);
	assert.deepEqual(read(small({ scan }).poke('bMaxVSCtoVK', 0, 1, 2)).layout.scancodes, [0, 0x1b]);
	assert.deepEqual(read(small({ scan }).poke('bMaxVSCtoVK', 0, 1, 0)).layout.scancodes, []);
});

test('an extended scan code list ends on a wholly zero entry', () => {
	for (const name of ['e0', 'e1']) {
		const list = layoutOf({
			[name]: [
				[0x1d, 0],
				[0, 0x13],
				[0x35, 0x016f]
			]
		})[name];
		assert.deepEqual(list, [
			{ sc: 0x1d, vk: 0 },
			{ sc: 0, vk: 0x13 },
			{ sc: 0x35, vk: 0x016f }
		]);
	}
});

// ===================================
// ===== 2/ Modifiers and columns
// ===================================

test('the modifier list ends on a wholly zero entry', () => {
	const bits = [
		[0x10, 0],
		[0, 4],
		[0x12, 1]
	];
	assert.deepEqual(layoutOf({ bits }).modifiers, [
		{ vk: 0x10, bit: 0 },
		{ vk: 0, bit: 4 },
		{ vk: 0x12, bit: 1 }
	]);
	assert.deepEqual(layoutOf({ bits: [] }).modifiers, []);
});

test('each column belongs to one modifier combination', () => {
	assert.deepEqual(layoutOf({ modNumber: [1, 0x0f, 0] }).columns, [2, 0]);
	refused(small({ modNumber: [0, 1, 1] }), 'two modifier combinations share a column');
	refused(small({ modNumber: [0, 0] }), 'two modifier combinations share a column');
	// Combinations without a column, 0x0f, may repeat.
	assert.deepEqual(layoutOf({ modNumber: [0, 0x0f, 0x0f] }).columns, [0]);
});

test('every column has a modifier combination that selects it', () => {
	const fault = 'a column no combination selects';
	for (const modNumber of [[0, 2], [1], [0, 0x0f, 3, 1]]) refused(small({ modNumber }), fault);
	assert.deepEqual(layoutOf({ modNumber: [0, 2, 1] }).columns, [0, 2, 1]);
});

test('the first table has at most one cell a column', () => {
	const cells = (columns) => oneTable(columns, [0x41, 0, ...[0x61, 0x62, 0x63].slice(0, columns)]);
	const modNumber = [0, 1];
	assert.deepEqual(layoutOf({ modNumber, tables: cells(2) }).keys[0].cells, [
		{ char: 0x61 },
		{ char: 0x62 }
	]);
	assert.deepEqual(layoutOf({ modNumber, tables: cells(1) }).keys[0].cells, [{ char: 0x61 }]);
	refused(small({ modNumber, tables: cells(3) }), 'more cells than columns');
	refused(small({ modNumber: [0x0f] }), 'more cells than columns');
});

test('a layout may have no character and no column', () => {
	const { keys, columns, extra_tables: extra } = layoutOf({ modNumber: [0x0f], tables: [] });
	assert.deepEqual([keys, columns, extra], [[], [], []]);
});

// ===================================
// ===== 3/ The character tables
// ===================================

test('cbSize is two bytes and one unit a column', () => {
	const fault = 'cbSize does not match nModifications';
	const row = [0x60, 0, 0x30];
	for (const [columns, size] of [
		[1, 2],
		[1, 6],
		[1, 0],
		[0, 2],
		[0, 4]
	]) {
		refused(small({ tables: [{ columns, size, rows: [row] }] }), fault, 'table 0');
		const second = [...smallLayout().tables, { columns, size, rows: [row] }];
		refused(small({ tables: second }), fault, 'table 1');
	}
	const { extra_tables: extra } = layoutOf({
		tables: [...smallLayout().tables, { columns: 1, size: 4, rows: [row] }]
	});
	assert.deepEqual(extra, [[{ vk: 0x60, attributes: 0, wch: [0x30] }]]);
});

test('the end of the tables carries no size', () => {
	const fault = 'table terminator carries a size';
	refused(small().poke('sizes@end', 0, 1, 1), fault);
	refused(small().poke('sizes@end', 1, 1, 4), fault);
});

test('each table after the first is an extra table', () => {
	const layout = layoutOf({
		tables: [
			...smallLayout().tables,
			{ columns: 1, rows: [[0x60, 1, 0x30]] },
			{
				columns: 1,
				rows: [
					[0x61, 2, 0x31],
					[FOLLOW, 0, 0x41]
				]
			}
		]
	});
	assert.deepEqual(layout.extra_tables, [
		[{ vk: 0x60, attributes: 1, wch: [0x30] }],
		[
			{ vk: 0x61, attributes: 2, wch: [0x31] },
			{ vk: FOLLOW, attributes: 0, wch: [0x41] }
		]
	]);
	assert.deepEqual(layout.extra_keys, [
		{ vk: 0x60, attributes: 1, cells: [{ char: 0x30 }] },
		{ vk: 0x61, attributes: 2, cells: [{ char: 0x31 }], caps_cells: [{ char: 0x41 }] }
	]);
	assert.deepEqual(layout.keys, [{ vk: 0x41, attributes: 0, cells: [{ char: 0x61 }] }]);
});

test('a follow row comes after the key it belongs to', () => {
	const follow = [FOLLOW, 0, 0x61];
	const fault = 'a follow row without its key';
	refused(small({ tables: oneTable(1, follow) }), fault, 'table 0');
	refused(small({ tables: oneTable(1, [0x41, 0, 0x61], follow) }), fault, 'table 0');
	refused(
		small({ tables: [...smallLayout().tables, { columns: 1, rows: [follow] }] }),
		fault,
		'table 1'
	);
});

test('only the SGCAPS attribute asks for a Caps row', () => {
	const fault = 'SGCAPS key without its Caps row';
	const key = [0x41, 2, 0x61];
	const next = [0x42, 0, 0x62];
	refused(small({ tables: oneTable(1, key) }), fault);
	refused(small({ tables: oneTable(1, key, next) }), fault);
	const { keys } = layoutOf({ tables: oneTable(1, key, [FOLLOW, 0, 0x51], next) });
	assert.deepEqual(keys, [
		{ vk: 0x41, attributes: 2, cells: [{ char: 0x61 }], caps_cells: [{ char: 0x51 }] },
		{ vk: 0x42, attributes: 0, cells: [{ char: 0x62 }] }
	]);
	// CAPLOK and KANALOK together: no second row, no Caps cells.
	assert.deepEqual(layoutOf({ tables: oneTable(1, [0x41, 9, 0x61]) }).keys, [
		{ vk: 0x41, attributes: 9, cells: [{ char: 0x61 }] }
	]);
});
