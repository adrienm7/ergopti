// tools/lib/menu/menu-command-constant.cjs

/**
 * ==============================================================================
 * MODULE: Menu Command Constant Reference
 * DESCRIPTION:
 * Tells whether driver source names a menu command id through its generated
 * constant (COMMAND.X in Lua, MenuCommand.X in AutoHotkey). The menu coverage
 * gates first looked for the id spelled as text, while test-config-key-literals.cjs
 * asks new code for the constant, so every row that migration touched read as
 * unhandled. A constant reference names the id as surely as its spelling does.
 * ==============================================================================
 */

'use strict';

const ConfigKeysCodegen = require('../../codegen/settings/codegen-config-keys.cjs');

const COMMAND_CONSTANTS = new Map(
	ConfigKeysCodegen.collect().COMMAND.map(([name, id]) => [id, name])
);
const COMMAND_IDS = new Map(ConfigKeysCodegen.collect().COMMAND);
const SETTING_KEYS = new Map(ConfigKeysCodegen.collect().KEY);
const COMMAND_TABLE = { '.lua': 'COMMAND', '.ahk': 'MenuCommand' };

/**
 * True when the source names the menu command id through its generated constant.
 * @param {string} source Driver source.
 * @param {string} id Menu row id.
 * @param {string} extension Driver source extension (".lua" or ".ahk").
 * @returns {boolean}
 */
function namesCommandConstant(source, id, extension) {
	const name = COMMAND_CONSTANTS.get(id);
	if (!name || !COMMAND_TABLE[extension]) return false;
	return new RegExp(`\\b${COMMAND_TABLE[extension]}\\.${name}\\b`).test(source);
}

/**
 * Menu command id behind a `COMMAND.X` / `MenuCommand.X` reference, or undefined.
 * @param {string} extension Driver source extension (".lua" or ".ahk").
 * @param {string} table Identifier written before the dot.
 * @param {string} name Constant name written after the dot.
 * @returns {string|undefined}
 */
function commandConstantId(extension, table, name) {
	if (COMMAND_TABLE[extension] !== table) return undefined;
	return COMMAND_IDS.get(name);
}

/**
 * Lua source with each `KEY.X` replaced by the setting it names, as a string.
 * An unknown name is left as it is, so it names nothing.
 * @param {string} source Lua source.
 * @returns {string}
 */
function spelledSettingKeys(source) {
	return source.replace(/\bKEY\.([A-Z0-9_]+)\b/g, (whole, name) =>
		SETTING_KEYS.has(name) ? JSON.stringify(SETTING_KEYS.get(name)) : whole
	);
}

module.exports = { namesCommandConstant, commandConstantId, spelledSettingKeys };
