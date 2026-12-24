// packages/layout/generator/tests/common/unit/reader-tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout DLL Reader Table Tests
 * DESCRIPTION:
 * Checks how the reader reads kbd.h's tables from hand-made images
 * (lib/reader-fixtures.cjs):
 * 1. the complete result of one image for each architecture;
 * 2. each refusal of a pointer, a count, a size, a row, a dead key, a ligature
 *    or a string, beside the nearest image that is accepted.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	DEAD,
	FLAGS,
	LIG,
	NONE,
	build,
	fullLayout,
	read,
	refused,
	smallLayout
} = require('./lib/reader-fixtures.cjs');

const FOLLOW = 0xff;
const small = (changes, options, arch = 'x64') =>
	build(arch, { ...smallLayout(), ...changes }, options);
const layoutOf = (changes) => read(small(changes)).layout;
const oneTable = (columns, ...rows) => [{ columns, rows }];

// ===================================
// ===== 1/ The complete result
// ===================================

const FULL = {
	keyboard_type: { type: 4, subtype: 0 },
	columns: [0, 1, 6],
	modifiers: [
		{ vk: 0x10, bit: 1 },
		{ vk: 0x11, bit: 2 },
		{ vk: 0x12, bit: 4 }
	],
	flags: 1,
	keys: [
		{ vk: 0x41, attributes: 1, cells: [{ char: 0x61 }, { char: 0x41 }, null] },
		{ vk: 0xdd, attributes: 0, cells: [{ dead: 0x5e }, { dead: 0xa8 }, { char: 0x5b }] },
		{
			vk: 0x32,
			attributes: 2,
			cells: [{ char: 0xe9 }, { char: 0x32 }, { char: 0x7e }],
			caps_cells: [{ char: 0xc9 }, { char: 0x32 }, null]
		},
		{
			vk: 0x4f,
			attributes: 0,
			cells: [{ char: 0x6f }, { char: 0x4f }, { ligature: [0x6f, 0x65] }]
		}
	],
	extra_tables: [[{ vk: 0x60, attributes: 0, wch: [0x30] }]],
	extra_keys: [{ vk: 0x60, attributes: 0, cells: [{ char: 0x30 }] }],
	dead_keys: [
		{
			dead: 0x5e,
			rules: [
				{ base: 0x61, result: 0xe2 },
				{ base: 0x5e, result: 0xa8, dead: true }
			],
			name: 'CIRCUMFLEX'
		},
		{ dead: 0xa8, rules: [{ base: 0x65, result: 0xeb }], name: 'UMLAUT' }
	],
	key_names: [
		{ sc: 0x01, name: 'Esc' },
		{ sc: 0x1d, name: 'Ctrl' }
	],
	key_names_ext: [{ sc: 0x1c, name: 'Num Enter' }],
	scancodes: [0, 0x1b, 0x31],
	e0: [{ sc: 0x1d, vk: 0x01a3 }],
	e1: [{ sc: 0x1d, vk: 0x0013 }]
};

const CHECKED = [
	'pCharModifiers',
	'pDeadKey',
	'pKeyNames',
	'pKeyNamesDead',
	'pKeyNamesDead[0]',
	'pKeyNamesDead[1]',
	'pKeyNamesExt',
	'pLigature',
	'pVSCtoVK_E0',
	'pVSCtoVK_E1',
	'pVkToBit',
	'pVkToWcharTable',
	'pVkToWchars@0',
	'pVkToWchars@1',
	'pusVSCtoVK'
];

for (const [arch, machine, pointer, wow64, bits] of [
	['x86', 'x86', 4, false, 32],
	['wow64', 'x86', 8, true, 64],
	['x64', 'x64', 8, false, 64],
	['arm64', 'arm64', 8, false, 64]
])
	test(`a complete ${arch} image gives its whole layout`, () => {
		const { checks, ...result } = read(build(arch, fullLayout()));
		assert.deepEqual(result, {
			machine,
			pointer,
			wow64,
			descriptor_bits: bits,
			keyboard_type: 4,
			subsystem: 1,
			ordinal: 6,
			layout: FULL
		});
		// The pointers to the texts of key names are not part of this expectation.
		assert.deepEqual(
			checks.filter((name) => !/^pKeyNames(Ext)?\[/.test(name)),
			CHECKED
		);
	});

test('a layout without any optional table gives empty lists', () => {
	for (const arch of ['x86', 'wow64', 'x64', 'arm64'])
		assert.deepEqual(read(small({}, {}, arch)).layout, {
			keyboard_type: { type: 4, subtype: 0 },
			columns: [0],
			modifiers: [{ vk: 0x10, bit: 1 }],
			flags: 0,
			keys: [{ vk: 0x41, attributes: 0, cells: [{ char: 0x61 }] }],
			extra_tables: [],
			extra_keys: [],
			dead_keys: [],
			key_names: [],
			key_names_ext: [],
			scancodes: [0],
			e0: [],
			e1: []
		});
});

// ===================================
// ===== 2/ The pointers
// ===================================

const POINTERS = [
	'pCharModifiers',
	'pVkToWcharTable',
	'pDeadKey',
	'pKeyNames',
	'pKeyNamesExt',
	'pKeyNamesDead',
	'pusVSCtoVK',
	'pVSCtoVK_E0',
	'pVSCtoVK_E1',
	'pLigature',
	'pVkToBit',
	'pVkToWchars@0',
	'pVkToWchars@1',
	'pKeyNames[0]',
	'pKeyNames[1]',
	'pKeyNamesExt[0]',
	'pKeyNamesDead[0]',
	'pKeyNamesDead[1]'
];

test('every pointer carries the relocation of its width', () => {
	const fault = 'pointer without its base relocation';
	for (const [arch, right, wrong] of [
		['x86', 3, 10],
		['wow64', 3, 10],
		['x64', 10, 3],
		['arm64', 10, 3]
	])
		for (const name of POINTERS) {
			const image = (type) => build(arch, fullLayout(), { relocs: { [`slot:${name}`]: type } });
			refused(image(null), fault, name);
			refused(image(wrong), fault, name);
			assert.deepEqual(read(image(right)).layout, FULL);
		}
});

test('a null pointer carries no relocation', () => {
	for (const [arch, type] of [
		['x86', 3],
		['x64', 10]
	])
		for (const name of ['pDeadKey', 'pLigature', 'pVkToWchars@1'])
			refused(
				small({}, { relocs: { [`slot:${name}`]: type } }, arch),
				'relocation on a null pointer',
				name
			);
});

test('every pointer lands inside a section', () => {
	for (const arch of ['x86', 'wow64', 'x64', 'arm64'])
		for (const name of POINTERS) {
			const image = build(arch, fullLayout());
			// The image's own headers belong to no section.
			const low = arch === 'x86' || arch === 'wow64' ? 0x10000000 : 0x80000000;
			image.poke(`slot:${name}`, 0, 4, low + 0x100);
			refused(image, 'pointer outside the image', name);
		}
});

test('a SysWOW64 pointer is zero above its 32 bits', () => {
	// The first pointer's high word is what tells a SysWOW64 image from an x86 one.
	refused(
		build('wow64', fullLayout()).poke('slot:pCharModifiers', 4, 4, 1),
		'a 32-bit KbdLayerDescriptor returns 64 bits'
	);
	for (const name of POINTERS.slice(1))
		refused(
			build('wow64', fullLayout()).poke(`slot:${name}`, 4, 4, 1),
			'high word of a wow64 pointer is not zero',
			name
		);
});

test('a pointer lands in read-only initialized data', () => {
	const e1 = (home, flags) =>
		small(
			{ e1: [[0x1d, 0x13]] },
			{
				place: { pVSCtoVK_E1: home },
				sections: { '.reloc': { flags } },
				extra: [
					{ name: '.empty', flags: FLAGS.uninitialized, rva: 0x50000 },
					{ name: '.other', flags: FLAGS.readOnlyData, rva: 0x60000 }
				]
			}
		);
	const kept = [{ sc: 0x1d, vk: 0x13 }];
	assert.deepEqual(read(e1('.other', FLAGS.reloc)).layout.e1, kept);
	assert.deepEqual(read(e1('.reloc', FLAGS.reloc)).layout.e1, kept);
	const fault = 'pointer into a code or writable section';
	refused(e1('.reloc', 0xc2000040), fault, 'pVSCtoVK_E1');
	refused(e1('.text', FLAGS.reloc), fault, 'pVSCtoVK_E1');
	refused(e1('.empty', FLAGS.reloc), 'pointer into uninitialized data', 'pVSCtoVK_E1');
});

test('every table is aligned for what it holds', () => {
	const tables = { x86: 4, wow64: 8, x64: 8, arm64: 8 };
	for (const [arch, width] of Object.entries(tables))
		for (const [name, align] of [
			['pCharModifiers', width],
			['pVkToWcharTable', width],
			['pKeyNames', width],
			['pKeyNamesExt', width],
			['pKeyNamesDead', width],
			['pDeadKey', 4],
			['pusVSCtoVK', 2],
			['pVSCtoVK_E0', 2],
			['pVSCtoVK_E1', 2],
			['pLigature', 2]
		]) {
			const shifted = (by) => build(arch, fullLayout(), { shift: { [name]: by } });
			refused(shifted(align / 2), 'misaligned table', name);
			assert.deepEqual(read(shifted(align)).layout, FULL);
		}
	const rows = (by) => build('x64', fullLayout(), { shift: { 'rows@1': by } });
	refused(rows(1), 'misaligned table', 'pVkToWchars@1');
	assert.deepEqual(read(rows(2)).layout, FULL);
	// A list of bytes starts anywhere.
	assert.deepEqual(read(build('x64', fullLayout(), { shift: { pVkToBit: 1 } })).layout, FULL);
});

test('a text starts on a 16-bit boundary', () => {
	for (const name of ['pKeyNames[1]', 'pKeyNamesExt[0]', 'pKeyNamesDead[0]'])
		refused(build('x64', fullLayout()).move(name, 1), 'misaligned table', name);
	const later = build('x64', fullLayout()).move('pKeyNames[1]', 2);
	assert.equal(read(later).layout.key_names[1].name, 'trl');
});

test('KBDTABLES is aligned on its pointers', () => {
	for (const [arch, width] of [
		['x86', 4],
		['wow64', 8],
		['x64', 8],
		['arm64', 8]
	]) {
		const shifted = (by) => build(arch, fullLayout(), { shift: { KBDTABLES: by } });
		refused(shifted(width / 2), 'misaligned KBDTABLES');
		assert.deepEqual(read(shifted(width)).layout, FULL);
	}
});

// ===================================
// ===== 3/ KBDTABLES' own values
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
// ===== 4/ Modifiers and columns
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
// ===== 5/ The character tables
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

// ===================================
// ===== 6/ Dead keys
// ===================================

const RULES = [[0x5e, 0x61, 0xe2, 0]];

test('a dead cell takes its dead key from the next row', () => {
	const fault = 'dead cell without its dead row';
	const key = [0xdd, 0, DEAD];
	refused(small({ dead: RULES, tables: oneTable(1, key) }), fault, 'vk 0xdd');
	refused(small({ dead: RULES, tables: oneTable(1, key, [0x41, 0, 0x5e]) }), fault, 'vk 0xdd');
	const { keys } = layoutOf({
		dead: RULES,
		tables: oneTable(1, key, [FOLLOW, 0, 0x5e], [0x41, 0, 0x61])
	});
	assert.deepEqual(keys, [
		{ vk: 0xdd, attributes: 0, cells: [{ dead: 0x5e }] },
		{ vk: 0x41, attributes: 0, cells: [{ char: 0x61 }] }
	]);
});

test('a dead row is empty under a live cell', () => {
	const pair = (under) => ({
		modNumber: [0, 1],
		dead: RULES,
		tables: oneTable(2, [0xdd, 0, 0x5b, DEAD], [FOLLOW, 0, under, 0x5e])
	});
	refused(small(pair(0x5b)), 'dead row holds a character under a live cell');
	assert.deepEqual(layoutOf(pair(NONE)).keys[0].cells, [{ char: 0x5b }, { dead: 0x5e }]);
});

test('a dead SGCAPS key has its dead row, then its Caps row', () => {
	const rows = [
		[0xdd, 2, DEAD],
		[FOLLOW, 0, 0x5e],
		[FOLLOW, 0, 0x7e]
	];
	assert.deepEqual(layoutOf({ dead: RULES, tables: oneTable(1, ...rows) }).keys, [
		{ vk: 0xdd, attributes: 2, cells: [{ dead: 0x5e }], caps_cells: [{ char: 0x7e }] }
	]);
	refused(
		small({ dead: RULES, tables: oneTable(1, ...rows.slice(0, 2)) }),
		'SGCAPS key without its Caps row'
	);
});

test('a Caps row holds no dead cell', () => {
	const fault = 'dead cell in a Caps row';
	const rows = (caps) => [
		[0x32, 2, 0x32],
		[FOLLOW, 0, caps]
	];
	const second = (caps) => [...smallLayout().tables, { columns: 1, rows: rows(caps) }];
	refused(small({ dead: RULES, tables: oneTable(1, ...rows(DEAD)) }), fault, 'vk 0x32');
	refused(small({ dead: RULES, tables: second(DEAD) }), fault, 'vk 0x32');
	// The accent itself, as a plain character, is accepted.
	const { keys } = layoutOf({ dead: RULES, tables: oneTable(1, ...rows(0x5e)) });
	assert.deepEqual(keys[0].caps_cells, [{ char: 0x5e }]);
});

test('a dead cell names a dead key that has rules', () => {
	const tables = (dead) => oneTable(1, [0xdd, 0, DEAD], [FOLLOW, 0, dead]);
	refused(small({ dead: RULES, tables: tables(0xa8) }), 'dead cell without rules');
	refused(small({ dead: null, tables: tables(0x5e) }), 'dead cell without rules');
	assert.deepEqual(layoutOf({ dead: RULES, tables: tables(0x5e) }).dead_keys, [
		{ dead: 0x5e, rules: [{ base: 0x61, result: 0xe2 }] }
	]);
});

test('a dead cell of an extra table names a dead key that has rules', () => {
	const tables = (dead) => [
		...smallLayout().tables,
		{
			columns: 1,
			rows: [
				[0x60, 0, DEAD],
				[FOLLOW, 0, dead]
			]
		}
	];
	refused(small({ dead: RULES, tables: tables(0xa8) }), 'dead cell without rules');
	assert.deepEqual(layoutOf({ dead: RULES, tables: tables(0x5e) }).extra_keys, [
		{ vk: 0x60, attributes: 0, cells: [{ dead: 0x5e }] }
	]);
});

test('dead rules are grouped by accent, whatever its value', () => {
	const dead = [
		[0xe000, 0x61, 0xe2, 0],
		[0x5e, 0x62, 0x1e03, 0],
		[0xe000, 0xfffe, 0x65, 0]
	];
	assert.deepEqual(layoutOf({ dead }).dead_keys, [
		{
			dead: 0xe000,
			rules: [
				{ base: 0x61, result: 0xe2 },
				{ base: 0xfffe, result: 0x65 }
			]
		},
		{ dead: 0x5e, rules: [{ base: 0x62, result: 0x1e03 }] }
	]);
	assert.deepEqual(layoutOf({ dead: [] }).dead_keys, []);
});

test('the only dead-key flag is the chain to another dead key', () => {
	const flags = (value) => ({ dead: [[0x5e, 0x61, 0x5e, value]] });
	for (const value of [2, 3, 0x8000, 0x8001])
		refused(small(flags(value)), 'unknown dead-key flags');
	assert.deepEqual(layoutOf(flags(1)).dead_keys[0].rules, [
		{ base: 0x61, result: 0x5e, dead: true }
	]);
	assert.deepEqual(layoutOf(flags(0)).dead_keys[0].rules, [{ base: 0x61, result: 0x5e }]);
});

test('a chain leads to a dead key that has rules', () => {
	const to = (result, flags) => ({ dead: [...RULES, [0x5e, 0x5e, result, flags]] });
	refused(small(to(0xa8, 1)), 'a dead chain to no dead key');
	assert.equal(layoutOf(to(0xa8, 0)).dead_keys[0].rules[1].result, 0xa8);
	assert.equal(layoutOf(to(0x5e, 1)).dead_keys[0].rules[1].dead, true);
});

test('a dead name belongs to a dead key', () => {
	const fault = 'a dead name without its dead key';
	refused(small({ dead: RULES, namesDead: ['^HAT', '\u00a8UMLAUT'] }), fault);
	refused(small({ namesDead: ['^HAT'] }), fault);
	assert.deepEqual(layoutOf({ dead: RULES, namesDead: ['^HAT'] }).dead_keys, [
		{ dead: 0x5e, rules: [{ base: 0x61, result: 0xe2 }], name: 'HAT' }
	]);
	// A name is optional: a dead key without one has no name at all.
	assert.deepEqual(layoutOf({ dead: RULES, namesDead: [] }).dead_keys, [
		{ dead: 0x5e, rules: [{ base: 0x61, result: 0xe2 }] }
	]);
});

// ===================================
// ===== 7/ Ligatures
// ===================================

const ligated = (entries, max = 2, unit = LIG) => ({
	modNumber: [0, 1],
	tables: oneTable(2, [0x4f, 0, 0x6f, unit]),
	ligatures: { max, entries }
});

test('a ligature cell takes the entry of its key and column', () => {
	const found = layoutOf(
		ligated(
			[
				[0x4f, 0, 1, 2, 3],
				[0x50, 1, 4, 5, 6],
				[0x4f, 1, 0x6f, 0x65, NONE]
			],
			3
		)
	);
	assert.deepEqual(found.keys[0].cells, [{ char: 0x6f }, { ligature: [0x6f, 0x65] }]);
});

test('a ligature cell needs an entry for both its key and its column', () => {
	const fault = 'ligature cell without its entry';
	refused(small(ligated([[0x50, 1, 1, 2]])), fault, 'vk 0x4f');
	refused(small(ligated([[0x4f, 0, 1, 2]])), fault, 'vk 0x4f');
	refused(small(ligated([])), fault, 'vk 0x4f');
	refused(small({ ...ligated([]), ligatures: null }), fault, 'vk 0x4f');
	// The same table is accepted when no cell asks for the missing entry.
	assert.deepEqual(layoutOf(ligated([], 2, 0x4f)).keys[0].cells[1], { char: 0x4f });
});

test('a ligature may also sit in a Caps row', () => {
	const { keys } = layoutOf({
		modNumber: [0, 1],
		tables: oneTable(2, [0x4f, 2, 0x6f, 0x4f], [FOLLOW, 0, 0x4f, LIG]),
		ligatures: { max: 2, entries: [[0x4f, 1, 0x4f, 0x45]] }
	});
	assert.deepEqual(keys[0].caps_cells, [{ char: 0x4f }, { ligature: [0x4f, 0x45] }]);
});

test('cbLgEntry is four bytes and nLgMax units', () => {
	const fault = 'cbLgEntry does not match nLgMax';
	const image = () => small(ligated([[0x4f, 1, 1, 2]]));
	for (const size of [0, 6, 7, 9, 10]) refused(image().poke('nLgMax', 1, 1, size), fault);
	refused(image().poke('nLgMax', 0, 1, 3), fault);
	assert.deepEqual(read(image()).layout.keys[0].cells[1], { ligature: [1, 2] });
});

test('ligature sizes come with a ligature table', () => {
	const fault = 'ligature sizes without a ligature table';
	refused(small().poke('nLgMax', 0, 1, 2), fault);
	refused(small().poke('nLgMax', 1, 1, 8), fault);
});

// ===================================
// ===== 8/ Names
// ===================================

test('a key name list ends on a zero scan code without text', () => {
	const names = [
		[0, 'None'],
		[0x1d, 'Ctrl']
	];
	for (const [name, key] of [
		['names', 'key_names'],
		['namesExt', 'key_names_ext']
	])
		for (const arch of ['x86', 'x64'])
			assert.deepEqual(read(small({ [name]: names }, {}, arch)).layout[key], [
				{ sc: 0, name: 'None' },
				{ sc: 0x1d, name: 'Ctrl' }
			]);
});

test('a key name has its text', () => {
	const fault = 'key name without text';
	refused(small({ names: [] }).poke('pKeyNames[0]', 0, 1, 0x1d), fault, 'pKeyNames');
	refused(small({ namesExt: [] }).poke('pKeyNamesExt[0]', 0, 1, 1), fault, 'pKeyNamesExt');
	assert.deepEqual(layoutOf({ names: [] }).key_names, []);
});

test('a text has at most 4096 characters', () => {
	const longest = 'x'.repeat(4096);
	const fault = 'unterminated string';
	assert.equal(layoutOf({ names: [[1, longest]] }).key_names[0].name, longest);
	refused(small({ names: [[1, `${longest}x`]] }), fault, 'pKeyNames');
	refused(small({ namesExt: [[1, `${longest}x`]] }), fault, 'pKeyNamesExt');
	refused(small({ dead: RULES, namesDead: [`^${longest}`] }), fault, 'pKeyNamesDead');
	assert.deepEqual(layoutOf({ names: [[1, '']] }).key_names, [{ sc: 1, name: '' }]);
});
