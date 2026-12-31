// tools/test/mutation/tools/modules/menu-personal-info-binding.test.js

/**
 * ==============================================================================
 * MODULE: Personal Information Row Reader Tests
 * DESCRIPTION:
 * The refusals of menu-native-personal-info-binding.cjs ({tools.lib}/menu): each
 * way a driver file can replace a name the row relies on, on the committed macOS
 * file and on the whole Linux menu.
 *
 * ROOT CAUSE ENCODED:
 * Lua assigns a name in many spellings: a list of targets, a group, an index, a
 * call result. The reader has to see each of them, and must leave alone the
 * statements that only read a protected name.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import Personal from '../../../../lib/menu/menu-native-personal-info-binding.cjs';
import { driverFile, linuxMenu, refusesEach } from '../lib/driver-owners.js';

const MACOS = driverFile('ergoptia.macos', 'hotstrings/ui/menu/hotstrings.lua');
const owned = Personal.retainedPersonalInfoProjection;

const REPLACING = [
	'ManifestMenu.template_rows = nil',
	'ManifestMenu["template_rows"] = nil',
	'other, ManifestMenu.template_rows = nil, nil',
	'ManifestMenu.list().first = nil',
	'ManifestMenu.list{}.first = nil',
	'ManifestMenu.list"name".first = nil',
	'ManifestMenu:list().first = nil',
	'ManifestMenu:list{}.first = nil',
	'ManifestMenu:list"name".first = nil',
	'(ManifestMenu).template_rows = nil',
	'((ManifestMenu)).template_rows = nil',
	'(other or ManifestMenu).template_rows = nil',
	'(next).first = nil',
	'_G.pcall = nil',
	'local function type() end',
	'function next() end',
	'local function other(first, ipairs) end',
	'for pairs in other do end',
	'local other, require = 1, 2',
	'setfenv(1, {})',
	'rawset(package, "loaded", {})',
	'rawset((package), "loaded", {})',
	'rawset(other[ManifestMenu], "name", 1)',
	'setmetatable(ManifestMenu, {})',
	'setmetatable(function() return _G end, {})',
	'setmetatable(other',
	'setmetatable(other[1), {})',
	'setmetatable(other.function, {})'
];

const HARMLESS = [
	'local other = { package = 1, ManifestMenu = other }',
	'other.package = 1',
	'other(ManifestMenu)',
	'other(next).name = 1',
	'other(ManifestMenu).name = 1',
	'other[1](ManifestMenu).name = 1',
	'other()(ManifestMenu).name = 1',
	'(other).name = ManifestMenu',
	'local same = ManifestMenu == other',
	'local same = ManifestMenu.name, other == 1',
	'rawset(other, "name", 1)',
	'rawset(other.list[1], "name", package)',
	'setmetatable(function() return 1 end, {})'
];

/** Text that no Lua compiler takes: it assigns nothing, so it replaces nothing. */
const BROKEN = [
	'ManifestMenu(1] = nil',
	'ManifestMenu[1) = nil',
	'ManifestMenu.end = nil',
	'ManifestMenu:end() = nil',
	'ManifestMenu:name = nil',
	'ManifestMenu:name(1] = nil',
	'ManifestMenu, 1 = nil'
];

test('every spelling that replaces a protected name is refused', () => {
	assert.equal(owned(MACOS), true);
	for (const statement of REPLACING)
		assert.equal(owned(`${statement}\n${MACOS}`), false, statement);
});

test('a statement that only reads a protected name is left alone', () => {
	for (const statement of HARMLESS) assert.equal(owned(`${statement}\n${MACOS}`), true, statement);
	for (const statement of BROKEN) assert.equal(owned(`${statement}\n${MACOS}`), true, statement);
});

test('the shared module that admits the row is read with the same care', () => {
	const shared = Personal.sharedSource();
	const read = (source) => Personal.withSharedSource(source, () => owned(MACOS));
	assert.equal(read(shared), true);
	for (const statement of ['end', 'package.loaded = nil', 'local M = {}'])
		assert.equal(read(`${statement}\n${shared}`), false, statement);
});

test('the macOS row must be received where the menu is built', () => {
	for (const name of ['personal_info_editor_source', 'buildPersonalInfoItems'])
		assert.equal(owned(`other(${name})\n${MACOS}`), false, `${name} handed to someone else`);
	assert.equal(owned(null), false, 'no source');
	const port = MACOS.match(/^local function personal_info_editor_source\(\)\n[^]*?^end\n/mu)[0];
	const NEXT = 'local function buildPersonalInfoItems(ctx, description)';
	const late = MACOS.replace(port, '').replace(/^function M\.build_groups/mu, `${port}$&`);
	assert.ok(late.indexOf(port) > late.indexOf(NEXT));
	assert.equal(owned(late), false, 'the source is declared after the rows that call it');
	refusesEach(owned, MACOS, [
		[
			'a block closed twice',
			'local function personal_info_editor_source()',
			'end\nlocal function personal_info_editor_source()'
		],
		['the rows are added elsewhere', 'sec_menu[#sec_menu + 1] = pi', 'other[#other + 1] = pi']
	]);
});

test('the Linux row must be received by the menu that is shown', () => {
	refusesEach(owned, linuxMenu(), [
		[
			'the renderer keeps a broken module',
			'if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end',
			''
		],
		[
			'the rows never reach the menu',
			'return receive(items, { hotstrings_enabled',
			'return other(items, { hotstrings_enabled'
		],
		[
			'the sandbox of an extension is another table',
			'if setfenv then setfenv(chunk, sandbox) end',
			'if setfenv then setfenv(chunk, other) end'
		],
		[
			'the rows of the category are other ones',
			'local current, template = personal_info_editor_source()',
			'local current, template = other()'
		]
	]);
});
