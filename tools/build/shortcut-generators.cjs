// tools/build/shortcut-generators.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Generators
 * DESCRIPTION:
 * The generators that project the shared shortcut tables to the drivers and the
 * pages, in the order gen-all.cjs runs them. generators.cjs lists them among
 * the others and describes the format.
 * ==============================================================================
 */

'use strict';

/** @type {{script: string, outputs: string[]}[]} */
const SHORTCUT_GENERATORS = [
	{
		script: 'codegen/actions/codegen-slot-roles.cjs',
		outputs: [
			'{shortcuts}/_generated/common/slot_roles_data.lua',
			'{ergoptia.windows}/_generated/slot_roles.ahk'
		]
	},
	{
		script: 'codegen/actions/codegen-shortcut-sequences.cjs',
		outputs: [
			'{shortcuts}/_generated/common/sequences/sequences_data.lua',
			'{ergoptia.windows}/_generated/shortcut_sequences.ahk',
			'{ergoptia.shared}/ui/_generated/shortcut_sequences_data.js'
		]
	},
	{
		script: 'codegen/actions/codegen-terminal-chords.cjs',
		outputs: [
			'{ergoptia.linux}/_generated/terminal_chords.lua',
			'{ergoptia.windows}/_generated/terminal_chords.ahk'
		]
	},
	{
		script: 'codegen/actions/codegen-game-keys.cjs',
		outputs: [
			'{layouts}/_generated/common/engine/emulation/game_keys_data.lua',
			'{ergoptia.windows}/_generated/game_keys_names.ahk'
		]
	}
];

module.exports = { SHORTCUT_GENERATORS };
