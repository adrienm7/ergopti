// tools/test/mutation/tools/modules/menu-hotstring-language-binding.test.js

/**
 * ==============================================================================
 * MODULE: Hotstrings Language Reader Tests
 * DESCRIPTION:
 * The refusals of hotstringLanguagePublication, of
 * menu-hotstring-language-binding.cjs ({tools.lib}/menu), that the owner check of
 * the language rows leaves out: one table of edits per driver file.
 *
 * ROOT CAUSE ENCODED:
 * The rows of a language pass through five hands before the tray shows them. One
 * of them replaced on the way empties the submenu with no error.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import Hotstrings from '../../../../lib/menu/menu-hotstring-language-binding.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { MENU, after, before, edited } from '../lib/driver-owners.js';

const DRIVERS = path.dirname(repoPaths.abs('ergoptia.linux'));
const TARGET = {
	ahk: 'hotstring_language_parent_windows',
	hs: 'hotstring_language_parent_lua',
	linux: 'hotstring_language_parent_lua'
};
const SOURCES = Object.fromEntries(
	Object.keys(TARGET).map((platform) => [platform, Hotstrings.readOwnerSources(DRIVERS, platform)])
);
const publishes = (platform, sources = SOURCES[platform], target = TARGET[platform]) =>
	Hotstrings.hotstringLanguagePublication(sources, MENU, platform, target);
const squeezed = (text) => text.replace(/\s+/gu, ' ');

/** The answer for a driver, one of its files edited: the only one that holds the text. */
function answers(platform, from, into, candidates = Object.keys(SOURCES[platform])) {
	const sources = SOURCES[platform];
	const holders = candidates.filter((file) => squeezed(sources[file]).includes(squeezed(from)));
	assert.equal(holders.length, 1, from);
	const [file] = holders;
	return publishes(platform, { ...sources, [file]: edited(sources[file], from, into) });
}

/** Refuses each edit of a table: why, the text, its replacement. */
function refuses(platform, table, candidates) {
	assert.equal(publishes(platform), true, 'the committed sources');
	for (const [why, from, into] of table)
		assert.equal(answers(platform, from, into, candidates), false, why);
}

test('a driver has only its own declarations', () => {
	for (const platform of Object.keys(TARGET)) {
		assert.equal(publishes(platform), true, platform);
		for (const target of ['other', 'toString'])
			assert.equal(publishes(platform, undefined, target), false, target);
	}
	assert.equal(publishes('ahk', undefined, TARGET.hs), false);
	assert.equal(publishes('hs', undefined, TARGET.ahk), false);
	assert.equal(publishes('linux', undefined, TARGET.ahk), false);
	assert.equal(publishes('other', SOURCES.hs, TARGET.hs), false);
	assert.equal(publishes('linux', {}), false, 'the tray root cannot be put together');
});

const PROVIDER = '["hotstring_languages"] = function() return language_rows end,';
const REGISTERED = '["hotstrings"] = function() return build_hotstrings_rows(ctx, menu_mods) end,';
const RECEIVE = 'local receive = ManifestMenu.group_receiver("top_level", "hotstrings")';
const CHOICES = 'local Custom        = require("hotstrings.ui.menu.custom")';
const SHARED_ROW = 'Custom.all_sections_row(ctx, group_names, function(enable)';

test('the rows of macOS reach the tray through the hands that were declared', () => {
	refuses('hs', [
		after('the receiver is replaced', RECEIVE, 'receive = other'),
		[
			'the receiver is not one of the renderer',
			RECEIVE,
			'local receive = ManifestMenu.other("top_level", "hotstrings")'
		],
		['the receiver is one of another menu', RECEIVE, RECEIVE.replace('top_level', 'other')],
		['the shared switch comes from another module', CHOICES, 'local Custom = require("other")'],
		after('the shared switch is replaced', CHOICES, 'Custom = other'),
		['the import is not the one that was declared', CHOICES, CHOICES.replace(/"/gu, "'")],
		['the shared switch is asked twice', SHARED_ROW, `Custom.all_sections_row(), ${SHARED_ROW}`],
		['a field has the name of the shared switch', SHARED_ROW, `{ Custom = 1 }, ${SHARED_ROW}`],
		after(
			'the switch has another renderer',
			'function M.all_sections_row(ctx, group_names, set_fn)',
			'local ManifestMenu = other'
		),
		after(
			'the rows have another renderer',
			'local personal_total    = counts.personal',
			'local ManifestMenu = other'
		),
		after(
			'a second list is emptied',
			'local hotstrings_menu = {}',
			'local parents = {} parents = nil'
		),
		after('the languages get a field', 'local language_rows = {}', 'language_rows.name = 1')
	]);
});

test('the rows of macOS are the ones the provider and the parent give', () => {
	refuses(
		'hs',
		[
			['the provider is not a function', PROVIDER, '["hotstring_languages"] = language_rows,'],
			['the provider is given twice', PROVIDER, `${PROVIDER} ${PROVIDER}`],
			['the provider gives another list', PROVIDER, PROVIDER.replace('language_rows', 'other')],
			['the provider does more', PROVIDER, PROVIDER.replace('return', 'other() return')],
			after('the menu is emptied', 'nil, group_builders, hs_ctx, providers)', 'rendered = nil'),
			[
				'the menu has no provider',
				'nil, group_builders, hs_ctx, providers)',
				'nil, group_builders, hs_ctx, {})'
			],
			after('the parent is emptied', 'local hotstrings_menu = {}', 'hotstrings_menu = {}'),
			after(
				'the parent gets another row',
				'local hotstrings_menu = {}',
				'table.insert(hotstrings_menu, row)'
			),
			['the submenu is built twice', REGISTERED, `${REGISTERED} ${REGISTERED}`],
			['the submenu is not a function', REGISTERED, '["hotstrings"] = build_hotstrings_rows,'],
			[
				'the submenu has another builder',
				REGISTERED,
				'["hotstrings"] = function() return other(ctx, menu_mods) end,'
			],
			after('the tray gets a field', 'local items = {}\n', 'items.name = 1'),
			[
				'a row is added twice',
				'table.insert(items, row)',
				'table.insert(items, row) table.insert(items, row)'
			],
			before(
				'the builder is replaced',
				'function M.generate(ctx, menu_mods, actions)',
				'build_hotstrings_rows = other'
			)
		],
		[Hotstrings.files.hs[0]]
	);
});
const LANGUAGES = '["hotstring_languages"] = language_rows,';
const REFUSAL = 'if not personal_choices_admitted then return nil end';
const RENDERED = 'nil, group_builders, hs_ctx, providers)';
const ITEMS = 'local items = _manifest_hotstring_rows(ctx, config)';
const PARENT =
	'return receive(items, { hotstrings_enabled = function() return _hotstrings_on(ctx) end';
const LINUX_RECEIVE =
	'local receive = ManifestMenu and ManifestMenu.group_receiver("top_level", "hotstrings")';

test('the rows of Linux reach their submenu through the hands that were declared', () => {
	refuses('linux', [
		after(
			'the switch is dropped',
			'local switch, categories = all_sections_row(ids), {}',
			'switch = nil'
		),
		after('another renderer', 'local function language_rows()', 'local ManifestMenu = other'),
		['the provider is given twice', LANGUAGES, `${LANGUAGES} ${LANGUAGES}`],
		['another provider', LANGUAGES, '["hotstring_languages"] = other,'],
		before('the providers are dropped', REFUSAL, 'providers = nil'),
		before('the providers change', REFUSAL, 'providers.name = nil'),
		before('the languages are replaced', REFUSAL, 'language_rows = nil'),
		before('the rows are dropped', REFUSAL, 'rows = nil'),
		before('the menu is built twice', REFUSAL, 'ManifestMenu.build("hotstrings_menu")'),
		[
			'the menu has no provider',
			`${RENDERED}\n${REFUSAL}`,
			`nil, group_builders, hs_ctx, {}) ${REFUSAL}`
		],
		after('the submenu is dropped', ITEMS, 'items = nil'),
		['the submenu comes from elsewhere', ITEMS, 'local items = other(ctx, config)'],
		before('the parent has another renderer', ITEMS, 'local ManifestMenu = other'),
		['another function receives the submenu', PARENT, PARENT.replace('receive', 'other')],
		after('the receiver is replaced', LINUX_RECEIVE, 'receive = other'),
		['a receiver of another menu', LINUX_RECEIVE, LINUX_RECEIVE.replace('top_level', 'other')],
		['a receiver of another guard', LINUX_RECEIVE, LINUX_RECEIVE.replace('ManifestMenu', 'other')]
	]);
});

const BUILD = 'local build = builders[id]';
const REGISTRATION = '["hotstrings"]      = _build_hotstrings,';

test('the Linux tray builds the submenu once, with its registered builder', () => {
	refuses('linux', [
		['another builder', REGISTRATION, '["hotstrings"] = other,'],
		['the builder is given twice', REGISTRATION, `${REGISTRATION} ${REGISTRATION}`],
		after('the builder is replaced', BUILD, 'build = other'),
		['the builder comes from another table', BUILD, 'local build = other[id]'],
		after('the builders are dropped', BUILD, 'builders = nil'),
		after('the tray gets a field', BUILD, 'rows.name = 1'),
		after('the row is built twice', BUILD, 'rows[#rows + 1] = build(ctx)'),
		after('the declared rows are dropped', BUILD, 'declared = nil'),
		after('the tray is drawn twice', BUILD, 'separator_render(rows, "top_level")'),
		after(
			'a second drawing is kept for later',
			BUILD,
			'local a = ManifestMenu.render_rows(rows, "top_level")'
		)
	]);
});

test('a parent written by hand is accepted only with the submenu that was built', () => {
	const MAC_END =
		'_hotstrings_status_watch.watch(signature, read_signature, ctx.updateMenu) end\n\treturn parent and { parent } or {}';
	const mac = (value) =>
		answers('hs', MAC_END, MAC_END.replace('parent and { parent } or {}', value));
	assert.equal(mac('{ { submenu = hotstrings_menu } }'), true);
	for (const value of ['{ { submenu = other } }', '{ { items = hotstrings_menu } }', '{}'])
		assert.equal(mac(value), false, value);
	const linux = (value) => answers('linux', PARENT, `if a then return ${value} end ${PARENT}`);
	assert.equal(linux('{ submenu = items }'), true);
});

test('the names the Linux tray keeps from its renderer are declared once', () => {
	refuses('linux', [
		before('in a field', BUILD, 'local a = { SEPARATOR_FACADE = 1 }'),
		before('in a list of names', BUILD, 'local a, separator_root')
	]);
});

test('the Windows submenu may still be added to the tray by the stage itself', () => {
	const [, , stage] = Hotstrings.files.ahk;
	const receiver = `_MI_StageDeclaredFeature(Receiver, HotstringsMenu, Map("hotstrings_enabled", () => HotstringsAllEnabled,
		"hotstrings_parent_total", () => HotstringsTotal, "hotstrings_parent_count_present", () => true), true)`;
	const DIRECT = 'TrayMenuStage_Add(HotstringsMenuTitle, HotstringsMenu)';
	const staged = (statement) =>
		publishes('ahk', {
			...SOURCES.ahk,
			[stage]: edited(SOURCES.ahk[stage], receiver, statement)
		});
	assert.equal(staged(DIRECT), true);
	for (const statement of [
		'TrayMenuStage_Add(HotstringsMenuTitle, Other)',
		`HotstringsMenu := Other\n${DIRECT}`,
		`return\n${DIRECT}`,
		`${receiver}\n${receiver}`
	])
		assert.equal(staged(statement), false, statement);
});

test('the switch of all the sections is drawn by the imported renderer', () => {
	const scopes = (platform, source, asked = platform) =>
		Hotstrings.hotstringScopePublication(source, asked, MENU);
	const [, scope] = Hotstrings.files.hs;
	const source = SOURCES.hs[scope];
	assert.equal(scopes('hs', source), true);
	assert.equal(scopes('hs', source, 'other'), false);
	const undeclared = { ...MENU, hotstring_scope_checkbox: [] };
	assert.equal(Hotstrings.hotstringScopePublication(source, 'hs', undeclared), false);
	assert.equal(
		scopes('hs', source.replaceAll('require("menu.engine.manifest_menu")', 'require("other")')),
		false
	);
});
