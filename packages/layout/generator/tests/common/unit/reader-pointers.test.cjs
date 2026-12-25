// packages/layout/generator/tests/common/unit/reader-pointers.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout DLL Reader Pointer Tests
 * DESCRIPTION:
 * Checks what the reader gives for hand-made images (lib/reader-fixtures.cjs)
 * and which pointers it follows:
 * 1. the complete result of one image for each architecture;
 * 2. each refusal of a pointer, by its relocation, its target or its alignment,
 *    beside the nearest image that is accepted.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { FLAGS, build, fullLayout, read, refused, small } = require('./lib/reader-fixtures.cjs');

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
	'pKeyNamesExt[0]',
	'pKeyNames[0]',
	'pKeyNames[1]',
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
		assert.deepEqual(checks, CHECKED);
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
