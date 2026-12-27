// tools/test/lib/mutation-kbd-dll-image-models.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Image Test Models
 * DESCRIPTION:
 * The small kbd tables models the DLL image tests write and read back: one with
 * every kind of table (Kana column, Caps row, dead keys and their chain,
 * ligatures, key names, version strings, JIS type), one with none of the optional
 * ones, and one large enough to spread its tables over several pages.
 * ==============================================================================
 */

'use strict';

const { kbdDll } = require('../../lib/layouts/generator.cjs');

const Model = kbdDll('model.cjs');

const SHIFT = 1;
const CTRL = 2;
const ALT = 4;
const KANA = 8;

const char = (text) => ({ char: text.charCodeAt(0) });
const base = () => ({
	format: Model.FORMAT,
	version: Model.VERSION,
	locale_name: 'fr-FR',
	lcid: '040c'
});

/** Every table and resource field a layout can carry. */
function richModel() {
	return {
		...base(),
		dll_name: 'kbdmutr',
		layout_text: 'Mutation rich',
		company: 'Example Layouts',
		copyright: '(c) Example',
		version_string: '2.3.4.5',
		keyboard_type: 'jis',
		flags: ['altgr', 'lrm_rlm'],
		columns: [0, SHIFT, CTRL, CTRL | ALT, KANA],
		modifier_vks: { kana: 0xdf },
		scancodes: [{ sc: 0x10, vk: 0x41 }],
		scancodes_e0: [{ sc: 0x10, vk: 0x5d }],
		keys: [
			{
				vk: 0x41,
				attributes: 0x0d,
				cells: [char('a'), char('A'), null, { dead: 0xb4 }, char('ぁ')]
			},
			{
				vk: 0x42,
				attributes: 0x01,
				cells: [
					char('b'),
					{ ligature: [0x61, 0x62, 0x63, 0x64] },
					null,
					{ ligature: [0xd83d, 0xde00] },
					{ dead: 0x2d9 }
				]
			},
			{
				vk: 0x43,
				attributes: 0x02,
				cells: [char('c'), char('C'), null, null, null],
				caps_cells: [char('ç'), char('Ç'), null, null, null]
			}
		],
		dead_keys: [
			{
				dead: 0xb4,
				name: 'ACUTE',
				rules: [
					{ base: 0x61, result: 0xe1 },
					{ base: 0x62, result: 0x2d9, dead: true }
				]
			},
			{ dead: 0x2d9, rules: [{ base: 0x41, result: 0x226 }] }
		],
		key_names: [
			{ sc: 0x01, name: 'Echap' },
			{ sc: 0x1c, name: 'Entrée' }
		],
		key_names_ext: [{ sc: 0x1d, name: 'Ctrl droit' }]
	};
}

/** None of the optional tables: no dead key, ligature, key name, version or company. */
function plainModel() {
	return {
		...base(),
		dll_name: 'kbdmutp',
		layout_text: 'Plain',
		columns: [0, SHIFT],
		keys: [{ vk: 0x41, attributes: 1, cells: [char('a'), char('A')] }],
		dead_keys: []
	};
}

/**
 * Enough dead-key rules to put the tables several pages after the code, so
 * KbdTables, the relocation blocks and the arm64 page distance are not zero.
 * @param {number} rules - The number of rules of the one dead key.
 */
function largeModel(rules) {
	const model = plainModel();
	model.dll_name = 'kbdmutl';
	model.key_names = [{ sc: 0x01, name: 'Echap' }];
	model.keys[0].cells[1] = { dead: 0xb4 };
	model.dead_keys = [
		{
			dead: 0xb4,
			rules: Array.from({ length: rules }, (_, i) => ({ base: 0x100 + i, result: 0x2000 + i }))
		}
	];
	return model;
}

module.exports = { richModel, plainModel, largeModel };
