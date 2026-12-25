// packages/layout/generator/tests/common/unit/source-round-trip.test.cjs

/**
 * ==============================================================================
 * MODULE: kbd Tables Model Round Trip Tests
 * DESCRIPTION:
 * Checks that fromSource(toSource(m)) gives a hand-written model back table for
 * table with nothing omitted: characters, ligatures, dead keys and chains, Caps
 * Lock attributes, moved virtual keys, the keypad, key names, version texts,
 * the Kana level and a JIS keyboard.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { fromSource, toSource } = require('../../../src/common/kbd-dll/source.cjs');
const { model, physicalKeys } = require('./lib/source-fixtures.cjs');

const MODELS = {
	'an AltGr layout with every record': model({
		copyright: '(c) Someone',
		company: 'Some company',
		flags: ['altgr'],
		columns: [0, 1, 2, 6, 7],
		// KeyQ and KeyA exchange their virtual keys; 0x55 gets one.
		scancodes: [
			{ sc: 0x10, vk: 0x41 },
			{ sc: 0x1e, vk: 0x51 },
			{ sc: 0x55, vk: 0xe3 }
		],
		keys: [
			{
				vk: 0x41,
				attributes: 5,
				cells: [{ char: 0x61 }, { char: 0x41 }, { char: 0x01 }, { char: 0xe6 }, { char: 0xc6 }]
			},
			{ vk: 0x51, attributes: 1, cells: [{ dead: 0x5e }, { dead: 0xa8 }, null, null, null] },
			{
				vk: 0x53,
				attributes: 0,
				cells: [{ ligature: [0x73, 0x73] }, null, null, { ligature: [0xd83d, 0xde00] }, null]
			},
			{ vk: 0x67, attributes: 0, cells: [{ char: 0x37 }, null, null, null, null] },
			{ vk: 0xe3, attributes: 4, cells: [null, null, null, { char: 0x3c }, { char: 0x3e }] }
		],
		dead_keys: [
			{
				dead: 0x5e,
				name: 'CIRCUMFLEX',
				rules: [
					{ base: 0x20, result: 0x5e },
					{ base: 0x5e, result: 0x2c6 },
					{ base: 0xa8, result: 0xa8, dead: true }
				]
			},
			{
				dead: 0xa8,
				rules: [
					{ base: 0x65, result: 0xeb },
					{ base: 0x5e, result: 0x40 }
				]
			}
		],
		key_names: [
			{ sc: 0x01, name: 'Esc' },
			{ sc: 0x1e, name: 'Letter A' }
		],
		key_names_ext: [
			{ sc: 0x1c, name: 'Num Enter' },
			{ sc: 0x54, name: 'Break' }
		],
		descriptions: [{ lang: '040c', text: 'Disposition' }],
		language_names: [{ lang: '0409', text: 'French' }]
	}),
	'a layout with a Kana level on Right Alt': model({
		columns: [0, 1, 8, 9],
		keys: [
			{
				vk: 0x41,
				attributes: 1,
				cells: [{ char: 0x61 }, { char: 0x41 }, { char: 0xe0 }, { char: 0xc0 }]
			}
		],
		modifier_vks: { kana: 0xdf },
		scancodes_e0: [{ sc: 0x38, vk: 0xdf }]
	}),
	'a JIS layout': model({
		keyboard_type: 'jis',
		scancodes: [
			{ sc: 0x7d, vk: 0xe1 },
			{ sc: 0x70, vk: 0xf2 },
			{ sc: 0x79, vk: 0x1c },
			{ sc: 0x7b, vk: 0x1d }
		],
		keys: [
			{ vk: 0xc1, attributes: 0, cells: [{ char: 0x5c }, { char: 0x5f }] },
			{ vk: 0xe1, attributes: 0, cells: [{ char: 0xa5 }, { char: 0x7c }] }
		]
	})
};

for (const [name, tables] of Object.entries(MODELS))
	test(`${name} comes back table for table`, () => {
		const options = { physicalKeys: physicalKeys() };
		const document = toSource(structuredClone(tables), { id: 'test', ...options });
		assert.deepEqual(fromSource(document, options), { model: tables, omitted: [] });
	});
