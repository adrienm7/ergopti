// tools/test/test-menu-toggle-registered.cjs

/**
 * ==============================================================================
 * MODULE: Every Category Switch Is Registered By Every Driver That Shows It
 * DESCRIPTION:
 * Each feature submenu opens with its category switch, the manifest's `toggle`
 * row. The row is drawn only when the driver registers a command under its id,
 * so a driver that shows the row and registers nothing leaves the category with
 * no way to be switched on from its submenu.
 *
 * WHY IT EXISTS: macOS registered no command for the Gestures, Shortcuts,
 * Metrics and Hotstrings switches, on the premise that "an hs.menubar parent can
 * be clicked". It cannot — AppKit never sends the action of an item that opens
 * a submenu — so those four features could not be turned on from the menu bar.
 * The coverage gate exempted `toggle` rows on that same premise, and the shared
 * renderer skipped the row with a DEBUG line. This asserts the registration in
 * each driver's source, and that every feature menu declares its switch first.
 *
 * A source scan is the right tool at this boundary: whether the command reaches
 * the rendered row is tested behaviourally in each driver's suite (macOS
 * test_every_category_toggle_reachable, Linux test_menu_toggle_row_is_check,
 * Windows test_category_toggle_checkbox). This gate is the one place that sees
 * all three drivers against the one declaration, so a new toggle row cannot be
 * shown on a driver that forgot it.
 * ==============================================================================
 */

'use strict';

require('../lib/drivers/config-key-source-view.cjs').install(); // driver Lua may name a generated config-key constant

const fs = require('fs');
const path = require('path');
const assert = require('node:assert/strict');
const { stripComments, scriptTokens } = require('../lib/drivers/script-source.cjs');
const { delegatedMenuSources } = require('../lib/menu/menu-shared-delegation.cjs');
const { commandConstantId } = require('../lib/menu/menu-command-constant.cjs');
const { appPath } = require('../lib/paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const manifest = JSON.parse(
	fs.readFileSync(appPath('common', 'menu', '_generated', 'menu_manifest.json'), 'utf8')
);

// The feature submenus whose first row must be the category switch.
const FEATURE_MENUS = [
	'layout_menu',
	'hotstrings_menu',
	'llm_menu',
	'metrics_menu',
	'shortcuts_menu',
	'tap_holds_menu',
	'gestures_menu'
];

const DRIVERS = [
	{ platform: 'ahk', dir: 'windows', ext: '.ahk' },
	{ platform: 'hs', dir: 'macos', ext: '.lua' },
	{ platform: 'linux', dir: 'linux', ext: '.lua' }
];

/**
 * The production source of one driver, comments removed.
 * @param {{dir: string, ext: string}} driver
 * @returns {string}
 */
function driverSource(driver) {
	const parts = [],
		natives = [];
	(function walk(dir) {
		for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
			const full = path.join(dir, entry.name);
			if (entry.isDirectory()) {
				if (!['tests', 'vendor', 'node_modules', '_generated'].includes(entry.name)) walk(full);
			} else if (full.endsWith(driver.ext)) {
				const src = fs.readFileSync(full, 'utf8');
				parts.push(stripComments(src, driver.ext));
				natives.push({ rel: full, src });
			}
		}
	})(appPath(driver.dir));
	return { text: parts.join('\n'), natives };
}

/**
 * The command ids a driver registers through a shared builder it calls, such as
 * the metrics submenu's: the ids are wired in common, not in the driver folder.
 * @param {{rel: string, src: string}[]} natives The driver's production files.
 * @returns {Set<string>}
 */
function delegatedRegistrations(natives) {
	return new Set(
		delegatedMenuSources(natives, appPath('common')).flatMap((source) => [...source.handlers])
	);
}

/**
 * Recognizes Lua table keys and AHK Map constructor/indexed assignments.
 * String literals, comments and a matching Map value cannot count as keys.
 * @param {string|object[]} source Source text or previously scanned tokens.
 * @param {string} ext
 * @param {string} id
 * @returns {boolean}
 */
function registers(source, ext, id) {
	const tokens = Array.isArray(source) ? source : scriptTokens(source, ext);
	const calls = [];
	for (let i = 0; i < tokens.length; i += 1) {
		const token = tokens[i],
			value = token.value;
		if (token.kind === 'symbol') {
			if (['(', '[', '{'].includes(value))
				calls.push({ open: value, name: tokens[i - 1]?.value, commas: 0 });
			if ([')', ']', '}'].includes(value)) calls.pop();
			if (value === ',' && calls.at(-1)?.open === '(') calls.at(-1).commas += 1;
		}
		// An AutoHotkey key may name the id through its generated constant.
		const constantId =
			ext === '.ahk' && token.kind === 'identifier' && tokens[i + 1]?.value === '.'
				? commandConstantId(ext, value, tokens[i + 2]?.value)
				: undefined;
		const namesKey = token.kind === 'string' || constantId !== undefined;
		if (value !== id && constantId !== id) continue;
		const before = tokens[i - 1]?.value;
		const afterKey = constantId === id ? i + 3 : i + 1;
		if (
			namesKey &&
			before === '[' &&
			tokens[afterKey]?.value === ']' &&
			tokens[afterKey + 1]?.value === (ext === '.ahk' ? ':=' : '=')
		)
			return true;
		if (
			ext === '.ahk' &&
			namesKey &&
			calls.at(-1)?.name === 'Map' &&
			calls.at(-1).commas % 2 === 0 &&
			['(', ','].includes(before) &&
			tokens[afterKey]?.value === ','
		)
			return true;
		if (
			ext !== '.ahk' &&
			token.kind === 'identifier' &&
			['{', ','].includes(before) &&
			tokens[i + 1]?.value === '='
		)
			return true;
	}
	return false;
}

// Literal/comment decoys cannot replace a registration; syntax-equivalent
// constructor, indexed assignment and Lua named-field forms must all work.
for (const [ext, source] of [
	['.ahk', 'Commands := Map("switch", Handler)'],
	['.ahk', 'Commands["switch"] := Handler'],
	['.lua', 'commands = { ["switch"] = handler }'],
	['.lua', 'commands = { switch = handler }'],
	['.ahk', '; menu/*.ahk are hoisted\nCommands := Map("switch", Handler)\n/** later prose */']
])
	assert.equal(registers(source, ext, 'switch'), true, source);
for (const [ext, source] of [
	['.ahk', '; Commands := Map("switch", Handler)'],
	['.ahk', '/* Commands["switch"] := Handler */'],
	['.ahk', 'description := \'Commands["switch"] := Handler\''],
	['.ahk', 'Run("switch", Handler)'],
	['.ahk', 'Map("label", "switch", "other", Handler)'],
	['.lua', '-- commands = { switch = handler }'],
	['.lua', '--[=[ commands = { switch = handler } ]=]'],
	['.lua', 'description = [[commands = { switch = handler }]]'],
	['.lua', 'local switch = handler'],
	['.lua', 'commands = { switch_other = handler }']
])
	assert.equal(registers(source, ext, 'switch'), false, source);
// The generated constant counts as the id's own spelling, only where the id would.
for (const source of [
	'Commands := Map(MenuCommand.GESTURES_TOGGLE, Handler)',
	'Commands[MenuCommand.GESTURES_TOGGLE] := Handler'
])
	assert.equal(registers(source, '.ahk', 'gestures_toggle'), true, source);
for (const source of [
	'; Commands := Map(MenuCommand.GESTURES_TOGGLE, Handler)',
	'Run(MenuCommand.GESTURES_TOGGLE, Handler)',
	'Map("label", MenuCommand.GESTURES_TOGGLE, "other", Handler)',
	'Commands := Map(Other.GESTURES_TOGGLE, Handler)',
	'Commands := Map(MenuCommand.SCOPE_CLEAR, Handler)'
])
	assert.equal(registers(source, '.ahk', 'gestures_toggle'), false, source);

const visible = (row, platform) =>
	!Array.isArray(row.platforms) || row.platforms.includes(platform);
const errors = [];

for (const key of FEATURE_MENUS) {
	const rows = manifest[key];
	if (!Array.isArray(rows) || rows.length === 0) {
		errors.push(`${key}: the feature menu is not declared`);
		continue;
	}
	if (rows[0].type !== 'toggle') {
		errors.push(`${key}: its first row is a "${rows[0].type}", not the category switch`);
	}
}

let registrations = 0;
for (const driver of DRIVERS) {
	const { text: source, natives } = driverSource(driver);
	const tokens = scriptTokens(source, driver.ext);
	const delegated = delegatedRegistrations(natives);
	if (source.length < 100000) {
		errors.push(`${driver.dir}: production source unreadable (${source.length} bytes)`);
		continue;
	}
	for (const [key, rows] of Object.entries(manifest)) {
		if (!Array.isArray(rows)) continue;
		for (const row of rows) {
			if (!row || row.type !== 'toggle' || !visible(row, driver.platform)) continue;
			const command = row.command || row.id;
			if (registers(tokens, driver.ext, command) || delegated.has(command)) {
				registrations += 1;
			} else {
				errors.push(
					`${driver.dir} shows ${key}.${row.id} and registers no "${command}" command — the ` +
						'category has no switch in its submenu, and no tray can switch it from the parent row'
				);
			}
		}
	}
}

// Seven switches on Windows, six on macOS (no layout emulation), five on Linux
// (no layout emulation, tap-holds under kanata). A scan that matched nothing
// would pass by finding nothing to check.
const FLOOR = 18;
if (registrations < FLOOR && errors.length === 0) {
	errors.push(`only ${registrations} switch registration(s) found, expected at least ${FLOOR}`);
}

if (errors.length > 0) {
	console.error('[31m[FAIL] a category switch is unreachable:[0m');
	for (const e of errors) console.error(`    - ${e}`);
	process.exit(1);
}
console.log(
	`[32m[OK] ${FEATURE_MENUS.length} feature menus open with their switch; ${registrations} ` +
		'switch registration(s) found across the three drivers.[0m'
);
