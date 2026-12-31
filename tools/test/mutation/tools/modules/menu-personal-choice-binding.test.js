// tools/test/mutation/tools/modules/menu-personal-choice-binding.test.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstrings Choice Readers Tests
 * DESCRIPTION:
 * The refusals of the readers of the personal hotstrings rows, in
 * menu-hotstring-language-binding.cjs ({tools.lib}/menu): the choice of a default
 * section, and the checkbox of each personal section on macOS.
 *
 * ROOT CAUSE ENCODED:
 * A personal section is typed by the user, so no declared list can be compared
 * with what the menu shows. Only the statements that carry a row from its section
 * to the tray can say that none is lost, doubled or drawn under another name.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import Hotstrings from '../../../../lib/menu/menu-hotstring-language-binding.cjs';
import {
	MENU,
	after,
	before,
	changedMenu,
	driverFile,
	edited,
	linuxMenu,
	refusesEach
} from '../lib/driver-owners.js';

const MAC = driverFile('ergoptia.macos', 'hotstrings/ui/menu/custom.lua');
const LINUX = linuxMenu();
const { personalDefaultChoicePublication, personalSectionChoicePublication } = Hotstrings;

const section = (source) => personalSectionChoicePublication(source, 'hs', MENU);
const FACTORY = 'local function toggleSectionFn(ctx, group_name, sec_name, sec_label, admission)';
const APPEND =
	'local function append_section_rows(target, group_name, secs, group_enabled, admission)';
const BUILD = 'function M.build_custom(ctx, counts)';

test('the checkbox of a section is only the one macOS declares', () => {
	const declared = (platform, menu) => personalSectionChoicePublication(MAC, platform, menu);
	assert.equal(declared('linux', MENU), false);
	const CONTENT = 'hotstring_personal_content_frame';
	const list = (menu) => menu[CONTENT].find((row) => row.id === 'personal_main_sections');
	for (const change of [
		(menu) => (menu.hotstring_personal_section_choice = []),
		(menu) => (menu[CONTENT] = null),
		(menu) => menu[CONTENT].push(list(menu)),
		(menu) => (list(menu).type = 'check')
	])
		assert.equal(declared('hs', changedMenu(change)), false, String(change));
	assert.equal(declared('hs', undefined), false);
});

test('the modules a section row comes from are imported once and never changed', () => {
	refusesEach(section, MAC, [
		['another module of labels', 'require("menu.engine.labels")', 'require("other")'],
		before('the renderer gets a field', FACTORY, 'ManifestMenu.x = 1'),
		before(
			'the renderer gets a field by a second name',
			FACTORY,
			'local a = ManifestMenu a["x"] = 1'
		),
		before('a parameter hides the labels', FACTORY, 'local function z(Labels) return Labels.x end'),
		before('a function of Lua is replaced', FACTORY, 'type = other'),
		before('the whole environment is replaced', FACTORY, 'local _ENV = other'),
		before('an unknown export is replaced', BUILD, 'M[a] = 1'),
		before('the export is replaced', BUILD, 'M["build_custom"] = 1'),
		[
			'the counts are written otherwise',
			'local fmt_count = Labels.fmt_count',
			'local fmt_count = Labels.other'
		],
		[
			'a click switches the other way',
			'local will_enable = not (ctx.keymap',
			'local will_enable = (ctx.keymap'
		]
	]);
	assert.equal(section(edited(MAC, BUILD, `M["b"] = 1\n${BUILD}`)), true, 'another export');
	assert.equal(section(`local _ENV\n${MAC}`), false, 'an environment declared on the first line');
});

const ACTION = 'local action = toggleSectionFn(ctx, group_name, sec.name, lbl, admission)';
const MARK = 'RowEntries.mark(row, sec.name)';
const CAPTION = 'personal_section_label = function() return caption end,';
const READY = 'local ready = group_enabled';

test('a section row is the one of its section, with its own action and label', () => {
	refusesEach(section, MAC, [
		['another parameter', APPEND, APPEND.replace('admission', 'other')],
		after('a parameter is replaced', APPEND, 'target = other'),
		after(
			'the label is replaced',
			'lbl = ctx.applyTriggerChar(lbl)\n\t\t\t\tlocal ready',
			'= 1 lbl = 1'
		),
		after('a second name of the section', ACTION, 'local function z() local sec end'),
		after('the action is replaced', ACTION, 'action = other'),
		['the action of another section', ACTION, ACTION.replace('sec.name', 'sec.other')],
		['another action', 'personal_section_toggle = action,', 'personal_section_toggle = other,'],
		['another label', CAPTION, CAPTION.replace('caption', 'other')],
		['a getter that is not declared', CAPTION, `${CAPTION} other = 1,`],
		after('the action is always removed', MARK, 'row.action = nil'),
		after('the tick is replaced', MARK, 'row.checked = 1'),
		after('the row is dropped', MARK, 'row = nil'),
		[
			'the tick is removed for the action',
			'if not ready then row.action = nil',
			'if not ready then row.checked = nil'
		],
		[
			'the list with sections is left out',
			'if not has_real then return true end',
			'if has_real then return true end'
		],
		after('the row is marked before it exists', READY, MARK),
		after('the row is marked again', MARK, `if a then ${MARK} end`)
	]);
});

test('a section row goes to its list and nowhere else', () => {
	refusesEach(section, MAC, [
		after('its type is read twice', MARK, 'local z = type(row)'),
		after('another function gets it', MARK, 'local z = other(row)'),
		after('it gets a second name', MARK, 'local z = row'),
		after('another table keeps it', MARK, 'other.x = row'),
		after('it gets a method', MARK, 'function row.x() end'),
		after('its list gets a second name', MARK, 'local z = target'),
		[
			'a row is added after the boundary',
			'for _, row in ipairs(boundary) do target[#target + 1] = row end',
			'for _, row in ipairs(boundary) do target[#target + 1] = row end target[#target + 1] = 1'
		]
	]);
});

const APPENDED =
	'if append_section_rows(g_rows, gname, g_secs, g_enabled, admission) ~= true then return nil end';
const SCOPE = 'local function scope_menu(names, file_rows, section_rows)';
const FILE_MENU = 'local function file_menu_for_group(gname, rows, check, readonly)';
const FILE_ROWS = 'local file_menu = file_menu_for_group(gname, g_rows, admission, readonly)';
const HANDOFF = 'submenu = scope_menu(scope_names, {}, menu_items),';

test('the list of a personal file is the one of its group', () => {
	refusesEach(section, MAC, [
		before('the list is dropped', APPENDED, 'g_rows = nil'),
		after('the list is filled twice', APPENDED, 'append_section_rows(g_rows)'),
		['nothing says who may change it', APPENDED, APPENDED.replace(', admission', '')],
		[
			'the sections of elsewhere',
			'local g_secs    = all_personal_secs_by_group[gname]',
			'local g_secs = other[gname]'
		],
		[
			'the state of another group',
			'local g_enabled = groupEnabled(ctx, gname)',
			'local g_enabled = groupEnabled(ctx, other)'
		],
		after('a row that no section has', APPENDED, 'main_sections[#main_sections + 1] = 1'),
		[
			'the file menu may be replaced',
			FILE_MENU,
			FILE_MENU.replace(/function (\w+)/u, '$1 = function')
		],
		after('the file menu gives its rows away', FILE_MENU, 'local z = rows'),
		['the file menu gets another list', FILE_ROWS, FILE_ROWS.replace('g_rows', 'other')],
		['the file menu is another one', FILE_ROWS, `local file_menu_for_group = other ${FILE_ROWS}`],
		[
			'the file menu is not rendered',
			'local rendered = ManifestMenu.build(',
			'local rendered = ManifestMenu.other('
		],
		[
			'the file menu draws another list',
			'["hotstring_category_sections"] = function() return rows end,',
			'["hotstring_category_sections"] = function() return other end,'
		]
	]);
});

test('the personal submenu draws the list, and it is what the tray receives', () => {
	const MAIN = '["personal_main_sections"] = function() return main_sections end,';
	refusesEach(section, MAC, [
		['another list', MAIN, MAIN.replace('return main_sections', 'return other')],
		after('the names are dropped', 'local scope_names = {}', 'scope_names = nil'),
		['a file is used before the first', 'local used_sources = {}', 'local used_sources = {1}'],
		after('the submenu changes the list', SCOPE, 'section_rows[1] = 2'),
		after('the submenu has another renderer', SCOPE, 'local ManifestMenu = other'),
		[
			'all on switches all off',
			'M.category_scope_fn(ctx, names, true)',
			'M.category_scope_fn(ctx, names, false)'
		],
		['a second submenu', HANDOFF, `${HANDOFF} submenu = 1,`],
		['a second result', `${HANDOFF}\n\t}`, `${HANDOFF}\n\t}, 1`],
		['a statement after the result', `${HANDOFF}\n\t}`, `${HANDOFF}\n\t} other()`],
		[
			'a statement after the result of the submenu',
			'["hotstring_category_sections"] = function() return section_rows end,\n\t\t\t})',
			'["hotstring_category_sections"] = function() return section_rows end,\n\t\t\t}) other()'
		]
	]);
});

const CHOICE_ROW = 'table.insert(cat_choices, choice)';

test('the default section of macOS is one of the sections, each shown once', () => {
	const choice = (source) => personalDefaultChoicePublication(source, 'hs', MENU);
	assert.equal(personalDefaultChoicePublication(MAC, 'other', MENU), false);
	for (const change of [
		(menu) => (menu.hotstring_personal_default_choice = []),
		(menu) => (menu.hotstring_personal_default_frame = []),
		(menu) => (menu.hotstring_personal_default_frame = null)
	])
		assert.equal(personalDefaultChoicePublication(MAC, 'hs', changedMenu(change)), false);
	refusesEach(choice, MAC, [
		after('the choices are dropped', 'local cat_choices = {}', 'cat_choices = nil'),
		before('the renderer changes', FACTORY, 'ManifestMenu.x = 1'),
		before('the renderer changes by a second name', FACTORY, 'local a = ManifestMenu a.x = 1'),
		before('the renderer gets a method', FACTORY, 'function ManifestMenu.x() end'),
		['a choice is shown twice', CHOICE_ROW, `${CHOICE_ROW} ${CHOICE_ROW}`],
		after('the menu is never built', BUILD, 'do return end')
	]);
	assert.equal(
		choice(edited(MAC, FACTORY, `local a = b local b = a a.x = 1\n${FACTORY}`)),
		true,
		'two names that never reach the renderer'
	);
});

const ADMITTED = 'local personal_choices_admitted = true';
const WITHDRAWN = 'personal_choices_admitted = false';
const SHADOW = 'local personal_choices_admitted = true';
const REFUSED = `if type(choice) ~= "table" then\n${WITHDRAWN}`;
const FINAL = 'if not personal_choices_admitted then return nil end';

test('one choice that Linux cannot draw withdraws the whole submenu', () => {
	const choice = (source) => personalDefaultChoicePublication(source, 'linux', MENU);
	const PERSONAL = '["hotstring_personal"] = function()';
	refusesEach(choice, LINUX, [
		['the provider is given twice', PERSONAL, `["hotstring_personal"] = other, ${PERSONAL}`],
		['no provider', PERSONAL, '["other"] = function()'],
		['the refusal says yes', WITHDRAWN, 'personal_choices_admitted = true'],
		['the refusal says nothing', WITHDRAWN, 'other = false'],
		[
			'the refusal does more',
			`${WITHDRAWN}\n\t\t\t\t\t\treturn {}`,
			`${WITHDRAWN} other() return {}`
		],
		[
			'the refusal writes two names',
			REFUSED,
			'if type(choice) ~= "table" then personal_choices_admitted, a = false, 1'
		],
		// Under a second name of the block, the written refusal no longer reaches the submenu.
		before('the choice is refused before it is known', REFUSED, `${WITHDRAWN} ${SHADOW}`),
		before('one refusal goes on', REFUSED, `if a then ${WITHDRAWN} other() end ${SHADOW}`),
		before(
			'one refusal does more',
			REFUSED,
			`if a then ${WITHDRAWN} other() return {} end ${SHADOW}`
		),
		before('the refusal is never reached', REFUSED, 'do return {} end'),
		['the submenu starts refused', ADMITTED, ADMITTED.replace('true', 'false')],
		['the submenu starts with a number', ADMITTED, ADMITTED.replace('true', '1')],
		after('the refusal is written elsewhere', ADMITTED, WITHDRAWN),
		before('the refusal is read twice', FINAL, FINAL),
		before('the refusal is read twice, once in a block', FINAL, `do ${FINAL} end`),
		before('the refusal is read too late', FINAL, 'do return rows end'),
		before('the rows are dropped', FINAL, 'rows = nil'),
		after(
			'the submenu is dropped',
			'local items = _manifest_hotstring_rows(ctx, config)',
			'items = nil'
		),
		[
			'the choice is not saved',
			'local saved = Editor.set_pref(key, value)',
			'local saved = Editor.other(key, value)'
		]
	]);
});
