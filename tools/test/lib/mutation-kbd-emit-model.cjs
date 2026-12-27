// tools/test/lib/mutation-kbd-emit-model.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard DLL Emitter Test Models
 * DESCRIPTION:
 * Two small kbd tables models for the emitter, installer and build tests. The
 * full one holds one of everything a DLL can: AltGr and Kana columns, a chained
 * dead key above U+7FFF, ligatures, an SGCAPS key, a redefined system key, key
 * names, moved scan codes and locale flags, and names that need escaping. The
 * minimal one holds a single key and none of those.
 * ==============================================================================
 */

'use strict';

const char = (text) => ({ char: text.charCodeAt(0) });

/** @returns {object} A fresh model using every table. */
function fullModel() {
	return {
		format: 'ergopti-kbd-tables',
		version: 1,
		dll_name: 'small1',
		layout_text: 'Sm $x \\ é😀',
		locale_name: 'fr-FR',
		lcid: '040c',
		company: 'C "q" $HOME €',
		copyright: '© "me"',
		version_string: '2.3.4',
		flags: ['altgr', 'lrm_rlm'],
		columns: [0, 1, 6, 8],
		modifier_vks: { kana: 0xdf },
		keys: [
			{ vk: 0x41, attributes: 1, cells: [char('a'), char('A'), { dead: 0x5e }, null] },
			{
				vk: 0x42,
				attributes: 2,
				cells: [char('b'), char('B'), null, { ligature: [0x74, 0x68, 0x65] }],
				caps_cells: [char('ß'), null, null, char('k')]
			},
			{
				vk: 0x43,
				attributes: 0,
				cells: [{ ligature: [0xd83d, 0xde00] }, { dead: 0xa788 }, null, null]
			},
			{ vk: 0x20, attributes: 0, cells: [char(' '), char(' '), null, null] }
		],
		dead_keys: [
			{
				dead: 0x5e,
				name: 'CIRC',
				rules: [
					{ base: 0x61, result: 0xe2 },
					{ base: 0xa788, result: 0xa788, dead: true }
				]
			},
			{ dead: 0xa788, rules: [{ base: 0x20, result: 0xa788 }] }
		],
		key_names: [
			{ sc: 0x01, name: 'Esc' },
			{ sc: 0x3a, name: 'Verr é' }
		],
		key_names_ext: [{ sc: 0x1c, name: 'Entrée' }],
		scancodes: [{ sc: 0x10, vk: 0x41 }],
		scancodes_e0: [{ sc: 0x1c, vk: 0x6a }]
	};
}

/** @returns {object} A fresh model with one key and no optional table. */
function minimalModel() {
	return {
		format: 'ergopti-kbd-tables',
		version: 1,
		dll_name: 'mini',
		layout_text: 'Mini',
		locale_name: 'fr-FR',
		lcid: '040c',
		columns: [0],
		keys: [{ vk: 0x41, attributes: 0, cells: [char('a')] }],
		dead_keys: []
	};
}

module.exports = { fullModel, minimalModel };
