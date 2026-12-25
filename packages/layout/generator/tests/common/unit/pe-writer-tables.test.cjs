// packages/layout/generator/tests/common/unit/pe-writer-tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard DLL PE Writer Table Tests
 * DESCRIPTION:
 * Follows the pointers of each written image from KbdLayerDescriptor to every kbd.h
 * table (lib/pe-writer-tables.cjs) and compares each row with values stated by hand,
 * for a model without any optional part and for one with all of them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { ARCHES, minimalModel, read, richModel } = require('./lib/pe-writer-fixtures.cjs');

const NONE = 0xf000;
const DEAD = 0xf001;
const LGTR = 0xf002;

// The type-4 table of kbd.h (T00 to T7F), extended 0x100, multi-VK 0x200,
// special 0x400 and numpad 0x800 flags included.
const SCAN = [
	[0xff, 0x1b, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30, 0xbd, 0xbb, 0x08, 0x09],
	[0x51, 0x57, 0x45, 0x52, 0x54, 0x59, 0x55, 0x49, 0x4f, 0x50, 0xdb, 0xdd, 0x0d, 0xa2, 0x41, 0x53],
	[0x44, 0x46, 0x47, 0x48, 0x4a, 0x4b, 0x4c, 0xba, 0xde, 0xc0, 0xa0, 0xdc, 0x5a, 0x58, 0x43, 0x56],
	[
		0x42, 0x4e, 0x4d, 0xbc, 0xbe, 0xbf, 0x1a1, 0x26a, 0xa4, 0x20, 0x14, 0x70, 0x71, 0x72, 0x73, 0x74
	],
	[
		0x75, 0x76, 0x77, 0x78, 0x79, 0x390, 0x291, 0xc24, 0xc26, 0xc21, 0x6d, 0xc25, 0xc0c, 0xc27, 0x6b
	],
	[0xc23, 0xc28, 0xc22, 0xc2d, 0xc2e, 0x2c, 0xff, 0xe2, 0x7a, 0x7b, 0x0c, 0xee, 0xf1, 0xea, 0xf9],
	[0xf5, 0xf3, 0xff, 0xff, 0xfb, 0x2f, 0x7c, 0x7d, 0x7e, 0x7f, 0x80, 0x81, 0x82, 0x83, 0x84, 0x85],
	[0x86, 0xed, 0xff, 0xe9, 0xff, 0xc1, 0xff, 0xff, 0x87, 0xff, 0xff, 0xff, 0xff, 0xeb, 0x09, 0xff],
	[0xc2, 0xec]
].flat();
// The scan codes behind E0, all extended keys, and Pause behind E1.
const E0 = [
	[0x10, 0x1b1],
	[0x19, 0x1b0],
	[0x1c, 0x10d],
	[0x1d, 0x1a3],
	[0x20, 0x1ad],
	[0x21, 0x1b7],
	[0x22, 0x1b3],
	[0x24, 0x1b2],
	[0x2e, 0x1ae],
	[0x30, 0x1af],
	[0x32, 0x1ac],
	[0x35, 0x16f],
	[0x37, 0x12c],
	[0x38, 0x1a5],
	[0x46, 0x103],
	[0x47, 0x124],
	[0x48, 0x126],
	[0x49, 0x121],
	[0x4b, 0x125],
	[0x4d, 0x127],
	[0x4f, 0x123],
	[0x50, 0x128],
	[0x51, 0x122],
	[0x52, 0x12d],
	[0x53, 0x12e],
	[0x5b, 0x15b],
	[0x5c, 0x15c],
	[0x5d, 0x15d],
	[0x5f, 0x15f],
	[0x65, 0x1aa],
	[0x66, 0x1ab],
	[0x67, 0x1a8],
	[0x68, 0x1a9],
	[0x69, 0x1a7],
	[0x6a, 0x1a6],
	[0x6b, 0x1b6],
	[0x6c, 0x1b4],
	[0x6d, 0x1b5]
];
// VK_NUMPAD0 to VK_NUMPAD9 type their digit.
const NUMPAD = {
	columns: 1,
	size: 4,
	rows: [
		[0x60, 0, 0x30],
		[0x61, 0, 0x31],
		[0x62, 0, 0x32],
		[0x63, 0, 0x33],
		[0x64, 0, 0x34],
		[0x65, 0, 0x35],
		[0x66, 0, 0x36],
		[0x67, 0, 0x37],
		[0x68, 0, 0x38],
		[0x69, 0, 0x39]
	]
};

for (const arch of ARCHES) {
	test(`the tables of a model without any optional part, ${arch}`, () => {
		assert.deepEqual(read(minimalModel(), arch).tables, {
			scanCount: 128,
			localeFlags: 0x00010000,
			ligatureUnits: 0,
			ligatureSize: 0,
			type: 4,
			subtype: 0,
			// Shift, Ctrl and Alt make 7 the highest combination; only the bare one has a column.
			modNumbers: [0, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f],
			modifiers: [
				[0x10, 1],
				[0x11, 2],
				[0x12, 4]
			],
			characters: [
				{
					columns: 1,
					size: 4,
					rows: [
						[0x09, 0, 0x09],
						[0x6b, 0, 0x2b],
						[0x6f, 0, 0x2f],
						[0x6a, 0, 0x2a],
						[0x6d, 0, 0x2d],
						[0x08, 0, 0x08],
						[0x03, 0, 0x03],
						[0x1b, 0, 0x1b],
						[0x0d, 0, 0x0d],
						[0x20, 0, 0x20]
					]
				},
				NUMPAD
			],
			deadKeys: null,
			keyNames: [],
			keyNamesExt: [],
			deadNames: null,
			scan: SCAN,
			e0: E0,
			e1: [[0x1d, 0x13]],
			ligatures: null
		});
	});

	test(`the tables of a model with every optional part, ${arch}`, () => {
		assert.deepEqual(read(richModel(), arch).tables, {
			scanCount: 128,
			// KBD_VERSION 1 above KLLF_ALTGR (1) and KLLF_LRM_RLM (4).
			localeFlags: 0x00010005,
			// The longest ligature has 3 units: 2 bytes of key, 2 of column, 6 of text.
			ligatureUnits: 3,
			ligatureSize: 10,
			type: 4,
			subtype: 0,
			modNumbers: [0, 1, 2, 15, 15, 15, 3, 15, 4, 15, 15, 15, 15, 15, 15, 15],
			modifiers: [
				[0x10, 1],
				[0x11, 2],
				[0x12, 4],
				[0x15, 8]
			],
			characters: [
				{
					columns: 5,
					size: 12,
					rows: [
						[0x41, 1, 0x61, 0x41, NONE, LGTR, NONE],
						[0xdd, 0, DEAD, DEAD, NONE, 0x20ac, DEAD],
						[0xff, 0, 0x5e, 0xff40, NONE, NONE, 0x2c7],
						[0x32, 2, 0xe9, 0x32, NONE, NONE, LGTR],
						[0xff, 0, 0xc9, 0x32, NONE, NONE, NONE],
						[0x20, 8, 0x20, 0x202f, NONE, NONE, NONE],
						[0x09, 0, 0x09, 0x09, NONE, NONE, NONE],
						[0x6b, 0, 0x2b, 0x2b, NONE, NONE, NONE],
						[0x6f, 0, 0x2f, 0x2f, NONE, NONE, NONE],
						[0x6a, 0, 0x2a, 0x2a, NONE, NONE, NONE],
						[0x6d, 0, 0x2d, 0x2d, NONE, NONE, NONE],
						[0x08, 0, 0x08, 0x08, 0x7f, NONE, NONE],
						[0x03, 0, 0x03, 0x03, 0x03, NONE, NONE],
						[0x1b, 0, 0x1b, 0x1b, 0x1b, NONE, NONE],
						[0x0d, 0, 0x0d, 0x0d, 0x0a, NONE, NONE]
					]
				},
				NUMPAD
			],
			deadKeys: [
				[0x5e, 0x65, 0xea, 0],
				// DKF_DEAD (1): the result is itself a dead key.
				[0x5e, 0x5e, 0x2c7, 1],
				[0xff40, 0x61, 0xe0, 0],
				[0x2c7, 0x3b1, 0x1fb6, 0]
			],
			keyNames: [
				[0x01, 'ÉCHAP'],
				[0x0e, '漢']
			],
			keyNamesExt: [[0xb8, 'ALT DROITE']],
			// The dead character, then its name; the dead key without a name has no entry.
			deadNames: ['^CIRCONFLEXE', 'ˇHÁČEK 漢'],
			scan: SCAN,
			e0: E0,
			e1: [[0x1d, 0x13]],
			// WCH_NONE fills the end of the shorter ligature.
			ligatures: [
				[0x41, 3, [0x66, 0x66, 0x69]],
				[0x32, 4, [0xd83c, 0xdfb9, NONE]]
			]
		});
	});
}

test('the scan codes, modifier keys and keyboard type a model moves', () => {
	const model = minimalModel({
		columns: [0, 0x38],
		keyboard_type: 'jis',
		modifier_vks: { kana: 0xdf },
		scancodes: [{ sc: 0x7f, vk: 0x42 }],
		scancodes_e0: [
			{ sc: 0x01, vk: 0x43 },
			{ sc: 0x6d, vk: 0x44 }
		]
	});
	for (const arch of ARCHES) {
		const { tables } = read(model, arch);
		assert.deepEqual([tables.type, tables.subtype], [7, 2]);
		assert.deepEqual(tables.modifiers.slice(3), [
			[0xdf, 0x08],
			[0x96, 0x10],
			[0x95, 0x20]
		]);
		assert.equal(tables.modNumbers.length, 64);
		assert.equal(tables.modNumbers[0x38], 1);
		assert.deepEqual(tables.scan, [...SCAN.slice(0, 127), 0x42]);
		assert.deepEqual(tables.e0, [[0x01, 0x143], ...E0.slice(0, -1), [0x6d, 0x144]]);
	}
});

test('dead keys without a name and names without a dead key stand alone', () => {
	const dead = (name) => [{ dead: 0x60, rules: [{ base: 0x61, result: 0xe0 }], ...name }];
	for (const arch of ARCHES) {
		const unnamed = read(minimalModel({ dead_keys: dead({}) }), arch).tables;
		assert.deepEqual([unnamed.deadKeys, unnamed.deadNames], [[[0x60, 0x61, 0xe0, 0]], null]);
		const named = read(minimalModel({ dead_keys: dead({ name: 'GRAVE' }) }), arch).tables;
		assert.deepEqual(named.deadNames, ['`GRAVE']);
		const extended = read(minimalModel({ key_names_ext: [{ sc: 0x1c, name: 'ENTRÉE' }] }), arch);
		assert.deepEqual(
			[extended.tables.keyNames, extended.tables.keyNamesExt],
			[[], [[0x1c, 'ENTRÉE']]]
		);
	}
});

test('the widest table: 15 columns and a 15-unit ligature', () => {
	const columns = Array.from({ length: 15 }, (_, i) => i);
	const text = Array.from({ length: 15 }, (_, i) => 0x100 + i);
	const cells = columns.map((c) => (c === 14 ? { ligature: text } : { char: 0x4e00 + c }));
	const model = minimalModel({ columns, keys: [{ vk: 0xfe, attributes: 0, cells }] });
	for (const arch of ARCHES) {
		const { tables } = read(model, arch);
		assert.deepEqual([tables.characters[0].columns, tables.characters[0].size], [15, 32]);
		assert.deepEqual(tables.characters[0].rows[0], [
			0xfe,
			0,
			...columns.slice(0, 14).map((c) => 0x4e00 + c),
			LGTR
		]);
		assert.deepEqual([tables.ligatureUnits, tables.ligatureSize], [15, 34]);
		assert.deepEqual(tables.ligatures, [[0xfe, 14, text]]);
		// Shift, Ctrl, Alt and Kana held together select no column.
		assert.deepEqual(tables.modNumbers, [...columns, 0x0f]);
	}
});
