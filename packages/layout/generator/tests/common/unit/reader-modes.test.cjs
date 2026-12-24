// packages/layout/generator/tests/common/unit/reader-modes.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout DLL Reader Mode Tests
 * DESCRIPTION:
 * Checks the two options of readDll on hand-made images
 * (lib/reader-fixtures.cjs):
 * 1. foreign, which allows an image another toolchain built a few liberties:
 *    each is refused without the option, and every other check stays;
 * 2. trace, which returns every value in reading order, each pointer as the
 *    order in which its target was first named.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	FLAGS,
	build,
	fullLayout,
	read,
	refused,
	smallLayout
} = require('./lib/reader-fixtures.cjs');

const ENTRY_POINT = 0x80 + 24 + 16;
const FOREIGN = { foreign: true };
const small = (changes, options, arch = 'x64') =>
	build(arch, { ...smallLayout(), ...changes }, options);

// ===================================
// ===== 1/ Foreign images
// ===================================

const NO_ENTRY = 'a layout DLL has no entry point';
const LIBERTIES = [
	{
		name: 'an entry point',
		image: () => small().put(ENTRY_POINT, 4, 0x1010),
		refusal: [NO_ENTRY]
	},
	{
		name: 'tables in a writable section',
		image: () => small({}, { sections: { '.rdata': { flags: FLAGS.writableData } } }),
		refusal: ['writable section', '.rdata']
	},
	{
		name: 'tables in a code section',
		image: () => small({}, { sections: { '.rdata': { flags: FLAGS.code } } }),
		refusal: ['pointer into a code or writable section', 'pCharModifiers']
	},
	{
		name: 'a zero KBD_VERSION',
		image: () => small({ flags: 0 }),
		refusal: ['KBD_VERSION is not 1']
	},
	{
		name: 'a zero keyboard type',
		image: () => small({ type: 0 }),
		refusal: ['keyboard type is neither 4 nor 7 (106-key)']
	},
	{
		name: 'an unknown keyboard sub-type',
		image: () => small({ type: 8, subType: 9 }),
		refusal: ['keyboard type is neither 4 nor 7 (106-key)']
	}
];

for (const { name, image, refusal } of LIBERTIES)
	test(`only a foreign image may have ${name}`, () => {
		const [reason, where] = refusal;
		refused(image(), reason, where);
		refused(image(), reason, where, { foreign: false });
		assert.deepEqual(read(image(), FOREIGN).layout.keys, [
			{ vk: 0x41, attributes: 0, cells: [{ char: 0x61 }] }
		]);
	});

test('a foreign image keeps the marker of a dead cell in its Caps row', () => {
	const rows = [
		[0x32, 2, 0x32],
		[0xff, 0, 0xf001]
	];
	const { keys } = read(small({ tables: [{ columns: 1, rows }] }), FOREIGN).layout;
	assert.deepEqual(keys[0].caps_cells, [{ char: 0xf001 }]);
});

test('foreign is the boolean true, no other value', () => {
	const image = small().put(ENTRY_POINT, 4, 0x1010);
	for (const foreign of [1, 'true', {}]) refused(image, NO_ENTRY, undefined, { foreign });
});

test('a foreign image keeps the type it declares', () => {
	const { keyboard_type: type, layout } = read(small({ type: 8, subType: 9 }), FOREIGN);
	assert.equal(type, 8);
	assert.deepEqual(layout.keyboard_type, { type: 8, subtype: 9 });
});

test('a foreign image keeps every other check', () => {
	const wrong = (image, ...refusal) => refused(image, ...refusal, FOREIGN);
	wrong(small({ flags: 0x00020000 }), 'KBD_VERSION is not 1', undefined);
	wrong(
		small({}, { sections: { '.rdata': { flags: FLAGS.uninitialized } } }),
		'pointer into uninitialized data',
		'pCharModifiers'
	);
	wrong(
		small({}, { relocs: { 'slot:pusVSCtoVK': null } }),
		'pointer without its base relocation',
		'pusVSCtoVK'
	);
	wrong(small({}, { shift: { pusVSCtoVK: 1 } }), 'misaligned table', 'pusVSCtoVK');
	wrong(small({ scan: null }), 'a mandatory table is missing', undefined);
	wrong(
		small({}, {}, 'wow64').poke('descriptor', 5, 2, 0x90c3),
		'the wow64 KbdLayerDescriptor returns 32 bits, not the 64-bit KBD_LONG_POINTER',
		undefined
	);
});

// ===================================
// ===== 2/ The trace
// ===================================

const units = (text) => [...text].map((letter) => letter.charCodeAt(0));

// Written from the reading order kbd.h's structures give, table by table.
const FULL_TRACE = [
	// KBDTABLES: seven pointers, the scan code count, two pointers.
	...['@1', '@2', '@3', '@4', '@5', '@6', '@7', 3, '@8', '@9'],
	// The locale flags with their version, the ligature sizes and table, the type.
	...[0x00010001, 2, 8, '@10', 4, 0],
	// MODIFIERS: the VK_TO_BIT list, wMaxModBits, the ModNumber bytes.
	...['@11', 0x10, 1, 0x11, 2, 0x12, 4, 0, 0],
	...[6, 0, 1, 0x0f, 0x0f, 0x0f, 0x0f, 2],
	// The first VK_TO_WCHAR table: each row's key, cells, then attributes.
	...['@12', 3, 8],
	...[0x41, 0x61, 0x41, 0xf000, 1],
	...[0xdd, 0xf001, 0xf001, 0x5b, 0],
	...[0xff, 0x5e, 0xa8, 0xf000, 0],
	...[0x32, 0xe9, 0x32, 0x7e, 2],
	...[0xff, 0xc9, 0x32, 0xf000, 0],
	...[0x4f, 0x6f, 0x4f, 0xf002, 0],
	0,
	// The second table, then the end of the tables.
	...['@13', 1, 4, 0x60, 0x30, 0, 0],
	...['null', 0, 0],
	// The ligatures.
	...[0x4f, 2, 0x6f, 0x65, 0x50, 0, 0x70, 0xf000, 0],
	// DEADKEY: accent and letter in one value, result, flags.
	...[0x005e0061, 0xe2, 0, 0x005e005e, 0xa8, 1, 0x00a80065, 0xeb, 0, 0],
	// The dead keys' names.
	...['@14', ...units('^CIRCUMFLEX'), 0, '@15', ...units('\u00a8UMLAUT'), 0, 'null'],
	// The scan codes.
	...[0, 0x1b, 0x31],
	// The key names, then the extended ones.
	...[0x01, '@16', ...units('Esc'), 0, 0x1d, '@17', ...units('Ctrl'), 0, 0, 'null'],
	...[0x1c, '@18', ...units('Num Enter'), 0, 0, 'null'],
	// The E0 and E1 scan codes.
	...[0x1d, 0x01a3, 0, 0],
	...[0x1d, 0x0013, 0, 0]
];

test('the trace holds every value in reading order', () => {
	for (const arch of ['x86', 'wow64', 'x64', 'arm64'])
		assert.deepEqual(read(build(arch, fullLayout()), { trace: true }).trace, FULL_TRACE, arch);
});

test('the trace does not depend on addresses', () => {
	const moved = build('x64', fullLayout(), {
		base: 0x7ff000000000,
		sections: { '.rdata': { rva: 0x9000 } },
		shift: { pDeadKey: 64, 'rows@0': 32 },
		last: 'pVkToBit'
	});
	assert.deepEqual(read(moved, { trace: true }).trace, FULL_TRACE);
});

test('a target named twice keeps its first number', () => {
	const names = [
		[1, 'A'],
		[2, 'B'],
		[3, 'A']
	];
	const { trace } = read(small({ names, namesExt: [[4, 'C']] }), { trace: true });
	assert.deepEqual(trace, [
		...['@1', '@2', 'null', '@3', '@4', 'null', '@5', 1, 'null', 'null'],
		...[0x00010000, 0, 0, 'null', 4, 0],
		...['@6', 0x10, 1, 0, 0, 0, 0],
		...['@7', 1, 4, 0x41, 0x61, 0, 0, 'null', 0, 0],
		0,
		...[1, '@8', 0x41, 0, 2, '@9', 0x42, 0, 3, '@8', 0x41, 0, 0, 'null'],
		...[4, '@10', 0x43, 0, 0, 'null']
	]);
});

test('the result has a trace only when asked', () => {
	const image = small();
	assert.equal('trace' in read(image), false);
	assert.equal('trace' in read(image, { trace: false }), false);
	const { trace, ...result } = read(image, { trace: true });
	assert.ok(trace.length > 0);
	assert.deepEqual(result, read(image));
});
