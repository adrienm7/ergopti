// tools/test/mutation/tools/modules/menu-llm-module-owners.test.js

/**
 * ==============================================================================
 * MODULE: Linux Menu Modules Tests
 * DESCRIPTION:
 * The checks that menu-native-llm-parent-binding.cjs ({tools.lib}/menu) makes on
 * the whole files of the Linux tray menu: what a module may contain, who may name
 * the renderer, which table names the builders, and the loop that calls them.
 *
 * ROOT CAUSE ENCODED:
 * A menu module that runs a statement as it loads, or hands the renderer to
 * another function, can change every row after the reader has read them.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import {
	MENU,
	after,
	before,
	driverFile,
	internals,
	linuxMenu,
	refusesEach
} from '../lib/driver-owners.js';

const owners = internals('menu-native-llm-parent-binding.cjs', [
	'closedHelperReferences',
	'closedModuleExport',
	'closedNativeControl',
	'closedNativeDispatch',
	'closedOwnerReferences',
	'closedPublicationCalls',
	'closedSiblingRendererBindings',
	'declaredLinuxHeaderOwner',
	'declaredLinuxNativeTray',
	'declaredLinuxTopLevelPublication',
	'declaredLinuxUninstallCaptionOwner',
	'fixedNativeParentBindingEvents',
	'luaPublicationParser',
	'nativeLinuxDisabledTopLevelBranch',
	'nativeLinuxHeaderPublication',
	'nativeTopLevelProjection'
]);
const { lex, body, rootPositions } = owners.luaPublicationParser();
const ROWS = driverFile('ergoptia.linux', 'ai/ui/menu/agent_rows.lua');
const MENU_ROOT = linuxMenu();
const TRAY = body(lex(MENU_ROOT), 'function M.build(ctx)').text;
const check =
	(name, ...options) =>
	(source) =>
		owners[name](lex(source), ...options);

test('no check accepts a file that could not be read', () => {
	for (const name of [
		'closedModuleExport',
		'closedHelperReferences',
		'closedOwnerReferences',
		'closedNativeControl',
		'declaredLinuxHeaderOwner',
		'declaredLinuxNativeTray',
		'declaredLinuxUninstallCaptionOwner'
	])
		assert.equal(owners[name](null, [], 'tray'), false, name);
	assert.equal(owners.nativeLinuxDisabledTopLevelBranch(null, null), null);
	assert.equal(owners.nativeTopLevelProjection(null, lex), false);
});

const LOGGER = 'local Logger = require("core.logger.engine.shim")';
const LOG = 'local LOG = "ai.ui.menu.agent_rows"';
const BUILD = 'function M.build(ctx, dialogs)';

test('a menu module only names what it imports and declares its functions', () => {
	const module = check('closedModuleExport', lex, rootPositions);
	refusesEach(module, ROWS, [
		before('a call as it loads', LOG, 'other()'),
		before('another condition', LOG, 'if a then b() end'),
		before('another export', LOG, 'M.other = 1'),
		before('another global function', LOG, 'function other() end'),
		before('the same function twice', LOG, 'local function tr() end'),
		before('a second builder', BUILD, 'function M.build() end'),
		before('a name with no value', LOG, 'local a'),
		before('a value that is computed', LOG, 'local a = b'),
		before('a name declared twice', LOG, 'local LOG = "a"'),
		['a module under another name', LOGGER, 'local Other = require("core.logger.engine.shim")'],
		['another module', LOGGER, 'local Logger = require("other")'],
		['a module with no brackets', LOGGER, 'local Logger = require "core.logger.engine.shim"'],
		['a module in a table', LOGGER, 'local Logger = require{"core.logger.engine.shim"}'],
		['a module and more', LOGGER, 'local Logger = require(("core.logger.engine.shim"))'],
		[
			'the keys of another table',
			'local COMMAND = require("settings._generated.keys").COMMAND',
			'local COMMAND = other'
		],
		['a text under a name that is not a constant', LOG, `${LOG} local a = "b"`],
		['a table that is not empty', 'local M = {}', 'local M = { 1 }'],
		['no builder', BUILD, 'local function build(ctx, dialogs)'],
		['nothing is exported', 'return M', ''],
		['another table is exported', 'return M', 'return other'],
		['a second value is exported', 'return M', 'return M, 1'],
		after('the exports go to another function', BUILD, 'other(M)'),
		after('an export is written later', BUILD, 'M.other = 1'),
		before('the caption of another module', LOG, 'local separator_modules = package.loaded'),
		before('the caption of another command', LOG, 'local uninstall_caption_factory = other'),
		before('the header of another module', LOG, 'local header_template = other'),
		before('the custody of another module', LOG, 'local facade_current = other')
	]);
	for (const statement of ['local MS_PER_SEC = 1000', 'local PERSONAL_CATEGORY = "a"'])
		assert.equal(module(ROWS.replace(LOG, `${LOG}\n${statement}`)), true, statement);
});

test('the renderer and the settings are read, never handed over or replaced', () => {
	const names = ['ManifestMenu', 'AgentSettings', 'AppIdentity'];
	const start = 'local providers = {}\n\t-- The three rows are';
	refusesEach(check('closedOwnerReferences', names), ROWS, [
		before('replaced', start, 'AgentSettings = other'),
		before('a field is replaced', start, 'AgentSettings.get_mode = other'),
		before('an entry is read by a key', start, 'local a = AgentSettings.modes[1]'),
		before('a method is called', start, 'AgentSettings.modes:clear()'),
		before('handed over', start, 'other(AgentSettings)'),
		before('handed over with others', start, 'other(1, AgentSettings)'),
		before('kept under another name', start, 'local a = ManifestMenu'),
		before('hidden by a parameter', start, 'local function f(AppIdentity) end')
	]);
	const guarded = check('closedOwnerReferences', ['ManifestMenu'], true);
	const GUARD = `local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end`;
	assert.equal(guarded(GUARD), true);
	assert.equal(guarded(`${GUARD}\nlocal a = ManifestMenu and ManifestMenu.a`), true);
	assert.equal(guarded(`${GUARD}\nif not ManifestMenu then return end`), true);
	assert.equal(guarded(`${GUARD}\nManifestMenu = nil`), false);
	assert.equal(guarded('local a'), false, 'a guard is expected');
	assert.equal(check('closedOwnerReferences', ['ManifestMenu'])(GUARD), false, 'none is expected');
});

test('the tray menu hands its renderer to its own functions only', () => {
	const START = 'function i18n_safe(key)';
	refusesEach(check('closedSiblingRendererBindings'), MENU_ROOT, [
		[
			'another policy for the number row',
			'local NumberRowPolicy = require("layouts.engine.layout.number_row_policy")',
			'local NumberRowPolicy = require("other")'
		],
		before(
			'a function that receives it is declared twice',
			START,
			'local function debug_source() end'
		),
		before('a field of the renderer is written', START, 'ManifestMenu.build = other'),
		before(
			'a field is written before anything',
			'local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")',
			'ManifestMenu.build = other'
		),
		before(
			'it is imported twice',
			'local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")',
			'local ManifestMenu = require("menu.engine.manifest_menu")'
		),
		before('a kept function has two values', START, 'local a = { separator_root = 1 }'),
		before('it is replaced', START, 'ManifestMenu = nil'),
		before('it goes to another function', START, 'other(ManifestMenu)'),
		before('it goes to another module', START, 'Other.native_rows(ManifestMenu)'),
		before('it goes to a list', START, 'local a = { ManifestMenu }'),
		[
			'the failed import is kept',
			'if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end',
			''
		]
	]);
	for (const statement of [
		'local a = ManifestMenu.a == 1',
		'NativeParent.begin(ManifestMenu)',
		'debug_source(ManifestMenu)'
	])
		assert.equal(
			check('closedSiblingRendererBindings')(MENU_ROOT.replace(START, `${statement}\n${START}`)),
			true,
			statement
		);
});

test('a builder of the tray is only called, or named under its own row', () => {
	const helper = (statement, name = '_build_agent') =>
		check('closedHelperReferences', [name])(`local function ${name}(ctx) end\n${statement}`);
	for (const statement of [
		`_build_agent(ctx)`,
		'local a = { ["agent"] = _build_agent, }',
		'local a = b._other'
	])
		assert.equal(helper(statement), true, statement);
	for (const statement of [
		'local function _build_agent() end',
		'local a = _build_agent',
		'local a = { ["other"] = _build_agent, }',
		'local a = { ["agent"] = _build_agent }',
		'local function f() local function _build_agent() end end'
	])
		assert.equal(helper(statement), false, statement);
	assert.equal(helper('local a = { ["other"] = _other, }', '_other'), false);
});

test('each row of the tray has one builder, declared once', () => {
	const AGENT_ROW = '["agent"]           = _build_agent,';
	refusesEach((source) => owners.closedNativeDispatch(lex(MENU_ROOT), lex(source)), TRAY, [
		['no table of builders', 'local builders = {', 'local others = {'],
		['a row twice', AGENT_ROW, `${AGENT_ROW} ${AGENT_ROW}`],
		['a builder that does not exist', AGENT_ROW, '["agent"] = _build_other,'],
		['the builder of another row', AGENT_ROW, '["agent"] = _build_llm,'],
		['a builder written in place', AGENT_ROW, '["agent"] = function() end,'],
		['a name with no quotes', AGENT_ROW, 'agent = _build_agent,'],
		['a computed name', AGENT_ROW, '[agent] = _build_agent,'],
		['the row is built elsewhere', 'rows[#rows + 1] = build(ctx)', 'rows[#rows + 1] = other(ctx)']
	]);
});

test('the tray menu declares what it keeps of its renderer once, in order', () => {
	const START = 'function i18n_safe(key)';
	refusesEach(check('closedModuleExport', lex, rootPositions), MENU_ROOT, [
		[
			'another import of the renderer',
			'local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")',
			'local ok_mm, ManifestMenu = pcall(require, "other")'
		],
		['another export', 'M._about_update_rows = _about_update_rows', 'M._about_update_rows = other'],
		before(
			'the exported row is replaced later',
			START,
			'local function f() M._about_update_rows = nil end'
		),
		[
			'another custody',
			'local facade_current = FacadeCapture.current',
			'local facade_current = other'
		],
		[
			'another table of modules',
			'local separator_modules = package.loaded',
			'local separator_modules = other'
		]
	]);
	refusesEach(check('declaredLinuxUninstallCaptionOwner'), MENU_ROOT, [
		[
			'another table of modules',
			'local separator_modules = package.loaded',
			'local separator_modules = other'
		],
		[
			'the row of the menu About is another one',
			'["uninstall"] = _uninstall_command(ctx),',
			'["uninstall"] = other,'
		],
		before(
			'the command is used elsewhere',
			START,
			'local function f() return _uninstall_command(ctx) end'
		),
		before(
			'a second command of that row',
			START,
			'local a = { ["uninstall"] = _uninstall_command(ctx), }'
		),
		before('a second menu About', START, 'local function _build_about(ctx) end'),
		before('a second opener of the notes', START, 'local function _open_release_notes(ctx) end')
	]);
	const NOTES = 'local function _open_release_notes(ctx)';
	const [, notes] = MENU_ROOT.split(NOTES);
	const opener = `${NOTES}${notes.slice(0, notes.indexOf('\nend\n') + 5)}`;
	const late = MENU_ROOT.replace(opener, '').replace(START, () => `${opener}${START}`);
	assert.equal(late.length, MENU_ROOT.length, 'the opener of the notes only moved');
	assert.equal(check('declaredLinuxUninstallCaptionOwner')(late), false);
	refusesEach(check('declaredLinuxHeaderOwner'), MENU_ROOT, [
		before(
			'the version is written twice',
			START,
			'local function _version_text(version) return 1 end'
		),
		[
			'the header is not built',
			'local header, header_current = _build_header(ctx)',
			'local header, header_current = other(ctx)'
		],
		before('the header is replaced', START, '_build_header = other'),
		before('the header is built elsewhere', START, 'local function f() return _build_header(1) end')
	]);
});

const drawn = (source, root = MENU_ROOT) => owners.declaredLinuxNativeTray(lex(source), lex(root));
const controlled = (source) => owners.closedNativeControl(lex(source), 'tray', lex(MENU_ROOT));

test('the tray is drawn by the one loop that was declared', () => {
	for (const read of [drawn, controlled])
		refusesEach(read, TRAY, [
			before('a first way out', 'local quit_row = nil', 'if a then return {} end'),
			['a list that is not the declared one', 'ipairs(declared)', 'ipairs(other)'],
			['the header is not built', '_build_header(ctx)', 'other(ctx)'],
			['a second loop', 'local quit_row = nil', 'local quit_row = nil while a do end'],
			['the context is written', 'local quit_row = nil', 'local quit_row = nil ctx.a = 1']
		]);
	const caption = 'function i18n_safe(key)';
	for (const [from, into] of [
		[caption, `local i18n_safe\n${caption}`],
		[caption, `${caption} return key end\nfunction other(key)`],
		[caption, `i18n_safe = other\n${caption}`],
		['local function _version_text(version)', 'local function _version_text(other)']
	])
		assert.equal(drawn(TRAY, MENU_ROOT.replace(from, into)), false, into);
	assert.equal(owners.declaredLinuxNativeTray(lex(TRAY), null), false);
});

const DISABLED = `elseif row.disabled == true then
				rows[#rows + 1] = { label = i18n_safe(row.i18n), disabled = true,
					disabled_reason_key = row.reason_key }`;
/** The tray as it was before the declared boundaries, with or without its grayed row. */
const earlierTray = (disabled) => `
	local ctx = type(ctx) == "table" and ctx or {}
	local rows = {}
	rows[#rows + 1] = _build_header(ctx)
	local builders = { ["agent"] = _build_agent, }
	local declared = ManifestMenu and ManifestMenu.get_array("top_level") or {}
	if #declared == 0 then Logger.error(LOG, "No row.") return {} end
	local quit_row = nil
	for _, row in ipairs(declared) do
		if type(row) == "table" then
			local id = row.id
			if id == "---" then
				rows[#rows + 1] = { label = "-" }
			elseif _row_is_for_linux(row) then
				local build = builders[id]
				if not build then
					Logger.error(LOG, "No builder for top-level row '%s' — the entry is missing.", tostring(id))
				${disabled}
				elseif id == "quit" then
					quit_row = build(ctx)
				else
					rows[#rows + 1] = build(ctx)
				end
			end
		end
	end
	if quit_row then rows[#rows + 1] = quit_row else Logger.error(LOG, "No quit row.") end
	if not (ManifestMenu and type(ManifestMenu.render_rows) == "function") then
		Logger.error(LOG, "No renderer.")
		return {}
	end
	return ManifestMenu.render_rows(rows, "top_level")`;

test('the earlier loop of the tray is known with and without its grayed row', () => {
	const branch = (source, root = MENU_ROOT) =>
		owners.nativeLinuxDisabledTopLevelBranch(lex(source), lex(root));
	assert.equal(branch(earlierTray('')), 0);
	assert.equal(branch(earlierTray(DISABLED)), 1);
	const answers = { accepted: 1, refusal: null };
	refusesEach(
		branch,
		earlierTray(DISABLED),
		[
			['another grayed row', 'label = i18n_safe(row.i18n)', 'label = other(row.i18n)'],
			['another list', 'ipairs(declared)', 'ipairs(other)'],
			['a second name of the row', 'local id = row.id', 'local id = row.id local a = row'],
			['the row gets another name', 'local id = row.id', 'local id = row.id id = "quit"'],
			['a second caption', 'local quit_row = nil', 'local quit_row = i18n_safe("a")']
		],
		answers
	);
	const caption = 'function i18n_safe(key)';
	for (const added of ['local i18n_safe', 'i18n_safe = other'])
		assert.equal(
			branch(earlierTray(DISABLED), MENU_ROOT.replace(caption, `${added}\n${caption}`)),
			null,
			added
		);
});

test('the earlier loop of the tray calls only what it needs, and is not enough to draw it', () => {
	const calls = (source) => owners.closedPublicationCalls(lex(source), 'tray', lex(MENU_ROOT));
	for (const disabled of ['', DISABLED]) {
		assert.equal(calls(earlierTray(disabled)), true);
		assert.equal(controlled(earlierTray(disabled)), false);
	}
	refusesEach(calls, earlierTray(''), [
		['another way to log', 'Logger.error(LOG, "No row.")', 'Other.error(LOG, "No row.")'],
		['another list', 'ManifestMenu.get_array(', 'Other.get_array('],
		['another renderer', 'ManifestMenu.render_rows(rows', 'Other.render_rows(rows'],
		['one call more', 'local quit_row = nil', 'local quit_row = other()'],
		['an unknown loop', 'local id = row.id', 'local a = row.id']
	]);
	assert.equal(owners.closedPublicationCalls(lex(TRAY), 'other', lex(MENU_ROOT)), false);
	assert.equal(owners.closedPublicationCalls(null, 'agentCaller'), false);
});

test('the agent is built by one call, after the renderer was found', () => {
	const caller = body(lex(MENU_ROOT), 'local function _build_agent(ctx)').text;
	const MODULE = 'require("ai.ui.menu.agent_rows")';
	refusesEach(check('closedNativeControl', 'agentCaller'), caller, [
		['another prompt', 'TextPrompt.ask_async', 'Other.ask_async'],
		before('a call more', `return ${MODULE}`, 'other()'),
		before('a condition more', `return ${MODULE}`, 'if a then b = 1 end'),
		before('a loop', `return ${MODULE}`, 'for _, a in ipairs(b) do end'),
		before('a loop with no list', `return ${MODULE}`, 'while a do end'),
		before('the context is written', `return ${MODULE}`, 'ctx.a = 1'),
		[`nothing is returned`, `return ${MODULE}`, `local a = ${MODULE}`]
	]);
	assert.equal(check('closedNativeControl', 'other')(caller), false);
});

test('each place that gives a name a new value is found, and no read of it', () => {
	const events = (source) =>
		[...owners.fixedNativeParentBindingEvents(lex(source), 'a').values()].map((kinds) =>
			[...kinds].join('+')
		);
	for (const [source, found] of [
		['a = 1', ['assignment']],
		['local a', ['local']],
		['local b, a = 1', ['assignment+local']],
		['local function a() end', ['function']],
		['function f(b, a) end', ['parameter']],
		['for a = 1, 2 do end', ['assignment+iterator']],
		['for b, a in pairs(c) do end', ['iterator']],
		['a, b = 1', ['assignment']],
		['a, b.c = 1', ['assignment']],
		['a, b[1] = 1', ['assignment']],
		['a, (b).c = 1', ['assignment']],
		['a, b(1).c = 1', ['assignment']],
		['a, b{1}.c = 1', ['assignment']],
		["a, b'x'.c = 1", ['assignment']],
		['a, b:c(1).d = 1', ['assignment']],
		["a, b:c'x'.d = 1", ['assignment']],
		['local t = { b = function() a = 1 end }', ['assignment']]
	])
		assert.deepEqual(events(source), found, source);
	for (const source of [
		'a == 1',
		'b = a',
		'b.a = 1',
		'b:a()',
		'f(a, b)',
		'f(a, b == c)',
		'f(a, b())',
		'a, b() = 1',
		'a, (b) = 1',
		'a, 1 = 1',
		'a, not b = 1',
		'a, b.end = 1',
		'a, b.1 = 1',
		'a, b:end = 1',
		'a, b:c = 1',
		'a, b:c() = 1',
		'a, b(1',
		'a, b[1',
		'a, (b',
		'a, b[(1] = 1',
		'a, b:c(1',
		'local t = { a = 1, b = a, a }'
	])
		assert.deepEqual(events(source), [], source);
});

test('the tray that had no declared header is known, and owns no header row', () => {
	const without = (source, start, end) => {
		const from = source.indexOf(start);
		return source.slice(0, from) + source.slice(source.indexOf(end, from) + end.length);
	};
	let tray = ['local header_template =', 'local header_command ='].reduce(
		(source, line) => without(source, line, '\n'),
		MENU_ROOT
	);
	tray = without(tray, 'local function header_facade_current()', '\nend\n');
	tray = without(tray, 'local function _build_header(ctx)', '\nend\n')
		.replace('local header, header_current = _build_header(ctx)', '')
		.replace(/if not header or type\(header_current\)[^\n]+/u, '')
		.replace('rows[#rows + 1] = header\n', 'rows[#rows + 1] = _build_header(ctx)\n')
		.replaceAll(' or not header_current() then', ' then')
		.replace('function i18n_safe(key)', (text) => `local function _build_header(ctx) end\n${text}`);
	assert.equal(owners.declaredLinuxTopLevelPublication(tray), true);
	assert.equal(owners.nativeLinuxHeaderPublication(tray, MENU, 'linux'), false);
	assert.equal(owners.nativeLinuxHeaderPublication(MENU_ROOT, MENU, 'linux'), true);
});
