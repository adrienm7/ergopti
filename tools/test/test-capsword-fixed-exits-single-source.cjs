// tools/test/test-capsword-fixed-exits-single-source.cjs

/**
 * ==============================================================================
 * MODULE: CapsWord Key Lists Single Source
 * DESCRIPTION:
 * A key ends CapsWord by its kind (maintainer decision of 2026-12-23, which
 * replaced the fixed exits of 2026-11-06). The shared policy
 * (_shared/keyboard/engine/caps_word_auto_off.lua) lists which keys delete,
 * navigate or only wait. This test pins the AutoHotkey port's lists to it, and
 * the names the Windows and Linux key maps report to those lists: a name spelled
 * another way would silently fall in the "other key" kind.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { appPath } = require('../lib/paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');

/**
 * Reads one tracked source file as text.
 * @param {string} rel Path under apps/ergoptia.
 * @returns {string}
 */
function read(rel) {
	return fs.readFileSync(appPath(rel), 'utf8').replace(/^﻿/, '');
}

/**
 * The names of the Windows virtual-key map.
 * @returns {string[]}
 */
function windowsKeys() {
	const source = read('windows/shortcuts/engine/capsword_auto_off.ahk');
	const match = source.match(/CAPSWORD_KEY_NAMES := Map\(([^)]*)\)/);
	if (!match) throw new Error('CAPSWORD_KEY_NAMES is missing from the Windows CapsWord auto-off');
	return [...match[1].matchAll(/0x[0-9A-Fa-f]+, "([a-z0-9_]+)"/g)].map((m) => m[1]);
}

/**
 * The shared names the Linux hook can produce, through the manager's spelling map.
 * @returns {string[]}
 */
function linuxKeys() {
	const codes = read('linux/platform/input/evdev_codes.lua');
	const table = codes.match(/M\.CONTROL_NAME_OF = \{([\s\S]*?)\n\}/);
	if (!table) throw new Error('CONTROL_NAME_OF is missing from the Linux evdev codes');
	const names = [...table[1].matchAll(/= "([a-z0-9_]+)"/g)].map((m) => m[1]);
	const manager = read('linux/shortcuts/engine/manager.lua');
	const spelling = manager.match(/CAPS_WORD_HOOK_KEY_NAMES = \{([^}]*)\}/);
	if (!spelling)
		throw new Error('CAPS_WORD_HOOK_KEY_NAMES is missing from the Linux shortcuts manager');
	const rename = Object.fromEntries(
		[...spelling[1].matchAll(/(\w+) = "(\w+)"/g)].map((m) => [m[1], m[2]])
	);
	return [...new Set(names.map((name) => rename[name] || name))];
}

const failures = [];

// The AHK port spells the Lua policy's lists of keys and actions, which the
// corpus only samples.
const lua = read('_shared/keyboard/engine/caps_word_auto_off.lua');
const ahk = read('_shared/settings/data/features/caps_word_auto_off_policy.ahk');
const names = (text) => [...text.matchAll(/"(\w+)"/g)].map((m) => m[1]);
const LISTS = [
	'KEY_KINDS',
	'DELETION_KEYS',
	'NAVIGATION_KEYS',
	'WAITING_KEYS',
	'CONTINUING_ACTIONS',
	'DELETION_ACTIONS',
	'NAVIGATION_ACTIONS',
	'OTHER_KEY_ACTIONS'
];
for (const list of LISTS) {
	const luaList = lua.match(new RegExp(`M\\.${list} = \\{([^}]*)\\}`));
	const ahkList = ahk.match(new RegExp(`"${list}", \\[([^\\]]*)\\]`));
	if (!luaList || !ahkList) {
		failures.push(`${list} is missing from the Lua policy or its AHK port`);
		continue;
	}
	const [luaNames, ahkNames] = [names(luaList[1]), names(ahkList[1])];
	if (luaNames.length === 0 || JSON.stringify(luaNames) !== JSON.stringify(ahkNames)) {
		failures.push(`${list}: Lua has ${luaNames.join(' ')}, the AHK port ${ahkNames.join(' ')}`);
	}
}

// Both key maps report every listed key under the list's own spelling.
const listed = ['DELETION_KEYS', 'NAVIGATION_KEYS'].flatMap((list) =>
	names(lua.match(new RegExp(`M\\.${list} = \\{([^}]*)\\}`))[1])
);
for (const [driver, keys] of [
	['Windows CAPSWORD_KEY_NAMES', windowsKeys()],
	['the Linux hook', linuxKeys()]
]) {
	const reported = new Set(keys);
	for (const key of listed)
		if (!reported.has(key)) failures.push(`${driver} never reports '${key}'`);
}

if (failures.length > 0) {
	for (const failure of failures) console.error(`[FAIL] ${failure}`);
	process.exit(1);
}
console.log(`[OK] CapsWord key lists: ${LISTS.length} lists, one source for the drivers.`);
