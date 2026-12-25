// packages/layout/generator/tests/common/unit/compare.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Golden Comparison Tests
 * DESCRIPTION:
 * A hand-written model and the layout a faithful DLL of it reads back as give
 * no difference; each single change on the DLL side is reported once, at its
 * path, with both values.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { compareLayout } = require('../../../src/common/kbd-dll/compare.cjs');
const C = require('../../../src/common/kbd-dll/constants.cjs');
const { baseModel } = require('./lib/model-fixtures.cjs');

// The standard E0 table in scan-code order, with Right Alt moved to VK_OEM_8.
const E0 = [
	[0x10, 0xb1],
	[0x19, 0xb0],
	[0x1c, 0x0d],
	[0x1d, 0xa3],
	[0x20, 0xad],
	[0x21, 0xb7],
	[0x22, 0xb3],
	[0x24, 0xb2],
	[0x2e, 0xae],
	[0x30, 0xaf],
	[0x32, 0xac],
	[0x35, 0x6f],
	[0x37, 0x2c],
	[0x38, 0xdf],
	[0x46, 0x03],
	[0x47, 0x24],
	[0x48, 0x26],
	[0x49, 0x21],
	[0x4b, 0x25],
	[0x4d, 0x27],
	[0x4f, 0x23],
	[0x50, 0x28],
	[0x51, 0x22],
	[0x52, 0x2d],
	[0x53, 0x2e],
	[0x5b, 0x5b],
	[0x5c, 0x5c],
	[0x5d, 0x5d],
	[0x5f, 0x5f],
	[0x65, 0xaa],
	[0x66, 0xab],
	[0x67, 0xa8],
	[0x68, 0xa9],
	[0x69, 0xa7],
	[0x6a, 0xa6],
	[0x6b, 0xb6],
	[0x6c, 0xb4],
	[0x6d, 0xb5]
];
const NUMPAD = Array.from({ length: 10 }, (_, i) => [0x60 + i, 0x30 + i]);
const RULES = [
	{ base: 0x61, result: 0xe1 },
	{ base: 0x65, result: 0xe9 },
	{ base: 0x69, result: 0xed }
];

/** The model; its rules are listed out of order, as a model may. */
function model() {
	return baseModel({
		flags: ['altgr'],
		columns: [0, 1, 6],
		keys: [
			{
				vk: 0x41,
				attributes: 1,
				cells: [{ char: 0x61 }, { char: 0x41 }, { dead: 0xb4 }]
			},
			{
				vk: 0x42,
				attributes: 2,
				cells: [{ char: 0x62 }, { char: 0x42 }, null],
				caps_cells: [{ char: 0x42 }, { char: 0x62 }, null]
			}
		],
		dead_keys: [{ dead: 0xb4, name: 'ACUTE', rules: [RULES[2], RULES[0], RULES[1]] }],
		key_names: [{ sc: 1, name: 'Esc' }],
		key_names_ext: [{ sc: 0x1c, name: 'Enter' }],
		scancodes: [{ sc: 0x10, vk: 0x41 }],
		scancodes_e0: [{ sc: 0x38, vk: 0xdf }]
	});
}

function scanCodes() {
	const table = [...C.DEFAULT_SCANCODES];
	table[0x10] = 0x41;
	return table;
}

/** What a faithful DLL of `model()` reads back as. */
function layout() {
	return {
		columns: [0, 1, 6],
		modifiers: [
			{ vk: 0x10, bit: 1 },
			{ vk: 0x11, bit: 2 },
			{ vk: 0x12, bit: 4 }
		],
		flags: 1,
		keys: [
			...structuredClone(model().keys),
			// Every control and keypad-operator key the emitter adds on its own.
			...[0x09, 0x6b, 0x6f, 0x6a, 0x6d, 0x08, 0x03, 0x1b, 0x0d, 0x20].map((vk) => ({
				vk,
				attributes: 0,
				cells: [null, null, null]
			}))
		],
		dead_keys: [
			{ dead: 0xb4, name: 'ACUTE', rules: structuredClone([RULES[1], RULES[2], RULES[0]]) }
		],
		key_names: [{ sc: 1, name: 'Esc' }],
		key_names_ext: [{ sc: 0x1c, name: 'Enter' }],
		scancodes: scanCodes(),
		keyboard_type: { type: 4, subtype: 0 },
		// The DLL keeps the extended flag in the high byte.
		e0: E0.map(([sc, vk]) => ({ sc, vk: vk | 0x100 })),
		extra_keys: NUMPAD.map(([vk, char]) => ({ vk, attributes: 0, cells: [{ char }] }))
	};
}

const json = JSON.stringify;

/** The one difference a change of the DLL side makes. */
function diffAfter(change, source = model()) {
	const read = layout();
	change(read);
	return compareLayout(source, read);
}

test('a faithful DLL has no difference, whatever the order of its dead rules', () => {
	assert.deepEqual(compareLayout(model(), layout()), []);
});

test('comparing leaves the order of the model and layout rules alone', () => {
	const source = model();
	const read = layout();
	compareLayout(source, read);
	assert.deepEqual(source, model());
	assert.deepEqual(read, layout());
});

test('absent key names in the model match an empty list in the DLL', () => {
	const source = model();
	delete source.key_names;
	delete source.key_names_ext;
	const read = layout();
	read.key_names = [];
	read.key_names_ext = [];
	assert.deepEqual(compareLayout(source, read), []);
});

const SINGLE = [
	{
		name: 'columns',
		change: (read) => (read.columns = [0, 1, 7]),
		diff: { path: 'columns', model: '[0,1,6]', dll: '[0,1,7]' }
	},
	{
		name: 'the virtual key of a modifier',
		change: (read) => (read.modifiers[2].vk = 0xdf),
		diff: {
			path: 'modifiers',
			model: '[{"vk":16,"bit":1},{"vk":17,"bit":2},{"vk":18,"bit":4}]',
			dll: '[{"vk":16,"bit":1},{"vk":17,"bit":2},{"vk":223,"bit":4}]'
		}
	},
	{
		name: 'the locale flags',
		change: (read) => (read.flags = 3),
		diff: { path: 'flags', model: '1', dll: '3' }
	},
	{
		name: 'key attributes',
		change: (read) => (read.keys[0].attributes = 5),
		diff: { path: 'keys[vk=0x41].attributes', model: '1', dll: '5' }
	},
	{
		name: 'a cell, named by its modifier bits',
		change: (read) => (read.keys[0].cells[2] = null),
		diff: { path: 'keys[vk=0x41].cells[6]', model: '{"dead":180}', dll: 'null' }
	},
	{
		name: 'a Caps Lock row',
		change: (read) => delete read.keys[1].caps_cells,
		diff: {
			path: 'keys[vk=0x42].caps_cells',
			model: '[{"char":66},{"char":98},null]',
			dll: 'null'
		}
	},
	{
		name: 'a model key the DLL lacks',
		change: (read) => read.keys.splice(0, 1),
		diff: { path: 'keys[vk=0x41]', model: 'key', dll: 'absent' }
	},
	{
		name: 'a DLL key neither the model nor the system keys declare',
		change: (read) => read.keys.push({ vk: 0x5a, attributes: 0, cells: [null, null, null] }),
		diff: { path: 'keys[vk=0x5a]', model: 'absent', dll: 'key' }
	},
	{
		name: 'a dead key name',
		change: (read) => delete read.dead_keys[0].name,
		diff: { path: 'dead_keys[0xb4].name', model: '"ACUTE"', dll: 'null' }
	},
	{
		name: 'a dead rule, both lists in base order',
		change: (read) => (read.dead_keys[0].rules[0].result = 0xe8),
		diff: {
			path: 'dead_keys[0xb4].rules',
			model: json(RULES),
			dll: json([RULES[0], { base: 0x65, result: 0xe8 }, RULES[2]])
		}
	},
	{
		name: 'a model dead key the DLL lacks',
		change: (read) => (read.dead_keys = []),
		diff: { path: 'dead_keys[0xb4]', model: 'dead key', dll: 'absent' }
	},
	{
		name: 'a DLL dead key the model lacks',
		change: (read) => read.dead_keys.push({ dead: 0x60, rules: [] }),
		diff: { path: 'dead_keys[0x60]', model: 'absent', dll: 'dead key' }
	},
	{
		name: 'key names',
		change: (read) => (read.key_names[0].name = 'Escape'),
		diff: {
			path: 'key_names',
			model: '[{"sc":1,"name":"Esc"}]',
			dll: '[{"sc":1,"name":"Escape"}]'
		}
	},
	{
		name: 'extended key names',
		change: (read) => (read.key_names_ext = []),
		diff: { path: 'key_names_ext', model: '[{"sc":28,"name":"Enter"}]', dll: '[]' }
	},
	{
		name: 'the scan-code table',
		change: (read) => (read.scancodes[0x10] = 0x51),
		diff: {
			path: 'scancodes',
			model: json(scanCodes()),
			dll: json(Object.assign(scanCodes(), { 0x10: 0x51 }))
		}
	},
	{
		name: 'the keyboard type',
		change: (read) => (read.keyboard_type = { type: 7, subtype: 2 }),
		diff: {
			path: 'keyboard_type',
			model: '{"type":4,"subtype":0}',
			dll: '{"type":7,"subtype":2}'
		}
	},
	{
		name: 'an E0 virtual key',
		change: (read) => (read.e0[13].vk = 0x1a5),
		diff: {
			path: 'e0',
			model: json(E0),
			dll: json(E0.map(([sc, vk]) => [sc, sc === 0x38 ? 0xa5 : vk]))
		}
	},
	{
		name: 'a keypad digit',
		change: (read) => (read.extra_keys[9].cells[0].char = 0x38),
		diff: {
			path: 'numpad',
			model: json(NUMPAD),
			dll: json([...NUMPAD.slice(0, 9), [0x69, 0x38]])
		}
	},
	{
		name: 'a missing keypad table',
		change: (read) => delete read.extra_keys,
		diff: { path: 'numpad', model: json(NUMPAD), dll: '[]' }
	}
];

for (const { name, change, diff } of SINGLE)
	test(`reports ${name}`, () => {
		assert.deepEqual(diffAfter(change), [diff]);
	});
