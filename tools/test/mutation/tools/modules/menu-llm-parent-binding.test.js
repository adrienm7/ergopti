// tools/test/mutation/tools/modules/menu-llm-parent-binding.test.js

/**
 * ==============================================================================
 * MODULE: Artificial Intelligence Parent Reader Tests
 * DESCRIPTION:
 * The refusals of the exports of menu-native-llm-parent-binding.cjs
 * ({tools.lib}/menu) that the owner routes check leaves out: the macOS tray and
 * its layout row, the Linux tray root, its header, its row for a missing engine,
 * and the two artificial intelligence submenus.
 *
 * ROOT CAUSE ENCODED:
 * A row the manifest declares is credited to a driver when its source carries it
 * to the tray. Reading half of that way credits a row that nobody sees.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import Parent from '../../../../lib/menu/menu-native-llm-parent-binding.cjs';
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

const MAC_TRAY = driverFile('ergoptia.macos', 'menu/ui/builder/builder.lua');
const MAC_LLM = driverFile('ergoptia.macos', 'ai/ui/menu/init.lua');
const MAC_LAYOUT = driverFile('ergoptia.macos', 'layouts/ui/menu/keyboard_layout.lua');
const LINUX_TRAY = linuxMenu();
const LINUX = {
	parent: 'linux/ai/ui/menu/parent.lua',
	agent: 'linux/ai/ui/menu/agent_rows.lua',
	tray: 'linux/menu/ui/builder/builder.lua'
};
const LINUX_SOURCES = {
	[LINUX.parent]: driverFile('ergoptia.linux', 'ai/ui/menu/parent.lua'),
	[LINUX.agent]: driverFile('ergoptia.linux', 'ai/ui/menu/agent_rows.lua'),
	[LINUX.tray]: LINUX_TRAY
};
const topRow = (menu, id) => menu.top_level.find((row) => row.id === id);

const GENERATE = 'function M.generate(ctx, menu_mods, actions)';
const IMPORT = 'local ManifestMenu = require("menu.engine.manifest_menu")';

test('the macOS submenu is the one its handler gives to the tray', () => {
	const publishes = (llm, tray, rows = MENU.llm_native_parent, top = MENU.top_level, os = 'hs') =>
		Parent.nativeLlmParentPublication(llm, tray, rows, top, os);
	assert.equal(publishes(MAC_LLM, MAC_TRAY, undefined, undefined, 'linux'), false);
	assert.equal(publishes(MAC_LLM, MAC_TRAY, []), false);
	assert.equal(publishes(MAC_LLM, MAC_TRAY, undefined, null), false);
	assert.equal(publishes(MAC_LLM, MAC_TRAY, undefined, []), false);
	assert.equal(publishes(MAC_LLM, `${MAC_TRAY}\nend`), false, 'an end too many');
	const onlyFor = (platform) => [{ id: 'llm', platforms: [platform] }];
	assert.equal(publishes(MAC_LLM, MAC_TRAY, undefined, onlyFor('hs')), true);
	assert.equal(publishes(MAC_LLM, MAC_TRAY, undefined, onlyFor('linux')), false);
	const CREATE = 'local function create_menu(deps)';
	refusesEach((source) => publishes(source, MAC_TRAY), MAC_LLM, [
		before('the way to import is replaced', CREATE, 'require = other'),
		['nothing creates the submenu', CREATE, 'local function create_other(deps)'],
		['the submenu is not built', 'local function build_item()', 'local function build_other()'],
		['the switch does something else', 'llm_toggle = toggle_action,', 'llm_toggle = other,'],
		after('the submenu has another renderer', CREATE, 'local ManifestMenu = other'),
		after('a statement after the result', 'return parent_row', 'other()')
	]);
	refusesEach((source) => publishes(MAC_LLM, source), MAC_TRAY, [
		['another manifest', 'return ManifestMenu.get_root()', 'return ManifestMenu.other()'],
		before('the manifest is read otherwise', GENERATE, 'load_manifest = other'),
		after('the tray has another renderer', GENERATE, 'local ManifestMenu = other'),
		[
			'the row has another builder',
			'["llm"]             = function()',
			'["llm"] = other, ["other"] = function()'
		],
		['the row is dropped', 'return llm_item and { llm_item } or {}', 'return {}']
	]);
});

test('the macOS tray draws the rows of the manifest with its imported renderer', () => {
	refusesEach(Parent.declaredMacTopLevelPublication, MAC_TRAY, [
		before('the way to import is replaced', IMPORT, 'local require = other'),
		before('the rows are read otherwise', GENERATE, 'load_top_level = other'),
		after('the children are replaced', 'local children = builders[id]() or {}', 'children = {}')
	]);
	refusesEach(Parent.declaredNativeFacadeCustody, MAC_TRAY, [
		before('a kept function has two values', GENERATE, 'local a = { separator_root = 1 }'),
		before('the record goes elsewhere', GENERATE, 'other(SEPARATOR_FACADE)')
	]);
	for (const reader of [Parent.declaredMacTopLevelPublication, Parent.declaredNativeFacadeCustody])
		for (const source of [undefined, `${MAC_TRAY}\nend`]) assert.equal(reader(source), false);
});

test('the shared module that keeps the renderer makes every check it says', () => {
	const module = fs.readFileSync(Parent.FACADE_CAPTURE_PATH, 'utf8');
	assert.equal(Parent.facadeCaptureModuleSound(`${module}\nend`), false);
	refusesEach(Parent.facadeCaptureModuleSound, module, [
		before('a function of Lua is replaced', 'return M', 'rawget = other'),
		after('a function of Lua is hidden', 'local M = {}', 'local type = other'),
		['no check', 'function M.current(', 'function M.other('],
		[
			'a check says yes too soon',
			'local module = captured.module',
			'local module = captured.module return true'
		],
		before('the check is replaced', 'return M', 'M.current = other'),
		before('any function is replaced', 'return M', 'M[a] = other'),
		before('the module gets another behavior', 'return M', 'setmetatable(M, a)'),
		['another module', 'return M', 'return {}']
	]);
});

test('the layout row of macOS is one declared parent with its own submenu', () => {
	const publishes = (tray, menu = MENU) =>
		Parent.nativeMacLayoutTopLevelPublication(tray, MAC_LAYOUT, menu);
	for (const menu of [null, 'menu', { top_level: null }])
		assert.equal(publishes(MAC_TRAY, menu), false);
	for (const change of [
		(menu) => (topRow(menu, 'keyboard_layout').rows = [{}]),
		(menu) => (topRow(menu, 'keyboard_layout').id = 'other'),
		(menu) => menu.top_level.push(topRow(menu, 'keyboard_layout'))
	])
		assert.equal(publishes(MAC_TRAY, changedMenu(change)), false, String(change));
	const LOOP = 'for _, entry in ipairs(load_top_level()) do';
	refusesEach(publishes, MAC_TRAY, [
		before('a builder is replaced', LOOP, 'builders.other = 1'),
		before('the builders go elsewhere', LOOP, 'other(builders)'),
		before('the reader of the modules is replaced', LOOP, 'module_rows = other')
	]);
});

const BUILD = 'function M.build(ctx)';

test('the Linux tray may first keep a plain table of what it draws with', () => {
	const publishes = Parent.declaredLinuxTopLevelPublication;
	assert.equal(publishes(`${LINUX_TRAY}\nend`), false);
	const starting = (statement) =>
		publishes(LINUX_TRAY.replace(BUILD, () => `${BUILD}\n${statement}`));
	for (const statement of [
		'',
		'local kept = { ctx }',
		'local kept = { ctx };',
		'local kept = { separator_render, b = ManifestMenu; ctx }'
	])
		assert.equal(starting(statement), true, statement);
	for (const statement of [
		'local kept = {}',
		'local kept = { other }',
		'local kept = { 1 }',
		'local kept = { ctx ctx }',
		'local kept = { [ctx] = 1 }',
		'local kept = { end = ctx }',
		'local kept = { nil = ctx }',
		'local kept = { ctx() }',
		'local ctx = { ManifestMenu }',
		'local _ENV = { ctx }',
		'local rows = { ctx }',
		'kept = { ctx }'
	])
		assert.equal(starting(statement), false, statement);
});

test('the row of a missing engine is the one the manifest declares for Linux', () => {
	const publishes = (tray, menu = MENU) => Parent.nativeLinuxTapHoldAbsentPublication(tray, menu);
	for (const menu of [
		null,
		'menu',
		{ ...MENU, linux_tap_holds_absent_parent: [] },
		{ ...MENU, top_level: null },
		{ ...MENU, top_level: [] }
	])
		assert.equal(publishes(LINUX_TRAY, menu), false);
	for (const tray of [undefined, `${LINUX_TRAY}\nend`]) assert.equal(publishes(tray), false);
	const STAGE = 'local function _build_tap_holds(ctx)';
	refusesEach(publishes, LINUX_TRAY, [
		['no builder', STAGE, 'local function _build_other(ctx)'],
		before('the module runs a statement', BUILD, 'M.other = 1'),
		after('another statement comes first', STAGE, 'local a'),
		after('the builder says nothing', STAGE, 'end local function _other()')
	]);
	const replaced = LINUX_TRAY.replace(
		'function i18n_safe(key)',
		() => 'local function _late() _build_tap_holds = nil end\nfunction i18n_safe(key)'
	);
	assert.equal(publishes(replaced), false, 'the builder is replaced by another function');
});

const ACTIVE = 'linux_tray_active_header';
const header = (menu, tray = LINUX_TRAY, platform = 'linux') =>
	Parent.nativeLinuxHeaderPublication(tray, menu, platform);

test('the header of the Linux tray is read from plain data', () => {
	assert.equal(header(MENU), true);
	assert.equal(header(Object.assign(Object.create(null), MENU)), true, 'no prototype');
	assert.equal(header(MENU, undefined, 'hs'), false);
	assert.equal(header(MENU, null), false);
	assert.equal(
		header(
			MENU,
			LINUX_TRAY.replace(BUILD, () => `M.other = 1\n${BUILD}`)
		),
		false
	);
	const lying = (length) =>
		new Proxy([...MENU.top_level], {
			getOwnPropertyDescriptor: (target, key) => ({
				...Reflect.getOwnPropertyDescriptor(target, key),
				...(key === 'length' && { value: length })
			})
		});
	const holed = [...MENU.top_level];
	delete holed[1];
	const renamed = holed.slice();
	renamed.other = MENU.top_level[1];
	for (const [why, menu] of [
		['nothing', null],
		['a list', []],
		['an instance', Object.assign(new Map(), MENU)],
		[
			'a computed field',
			{
				...MENU,
				get other() {
					return 1;
				}
			}
		],
		['a symbol', { ...MENU, [Symbol('a')]: 1 }],
		['no row', { ...MENU, top_level: [] }],
		['rows that are not a list', { ...MENU, top_level: { ...MENU.top_level } }],
		[
			'a list of another kind',
			{ ...MENU, top_level: Object.setPrototypeOf([...MENU.top_level], null) }
		],
		['a length below zero', { ...MENU, top_level: lying(-1) }],
		['a length that is not whole', { ...MENU, top_level: lying(1.5) }],
		['a hole', { ...MENU, top_level: holed }],
		['a hole and a name', { ...MENU, top_level: renamed }],
		['the same row twice', { ...MENU, top_level: [...MENU.top_level, MENU.top_level[0]] }],
		['a row with no name', { ...MENU, top_level: [{}] }],
		['a row that is a text', { ...MENU, top_level: ['a'] }]
	])
		assert.equal(header(menu), false, why);
});

test('each header of the Linux tray is one row with a caption, for Linux only', () => {
	for (const section of [ACTIVE, 'linux_tray_paused_header']) {
		const [row] = MENU[section];
		for (const rows of [
			undefined,
			[],
			[row, { ...row }],
			['a'],
			[{ ...row, i18n: '' }],
			[{ ...row, i18n: 1 }],
			[{ ...row, platforms: undefined }],
			[{ ...row, platforms: ['linux', 'hs'] }],
			[{ ...row, platforms: ['hs'] }],
			[{ ...row, id: 'other' }],
			[{ ...row, other: 1 }]
		])
			assert.equal(header({ ...MENU, [section]: rows }), false, section);
	}
});

const both = (sources, menu = MENU, platform = 'linux') =>
	['llm', 'agent'].map((kind) =>
		Parent.nativeLinuxAiParentPublication(sources, menu, kind, platform)
	);
const NONE = [false, false];

test('the two Linux submenus are declared once each, for Linux', () => {
	assert.deepEqual(both(LINUX_SOURCES), [true, true]);
	assert.deepEqual(both(LINUX_SOURCES, MENU, 'hs'), NONE);
	assert.deepEqual(both(null), NONE);
	assert.deepEqual(both(LINUX_SOURCES, null), NONE);
	assert.deepEqual(both(LINUX_SOURCES, { ...MENU, top_level: null }), NONE);
	assert.equal(Parent.nativeLinuxAiParentPublication(LINUX_SOURCES, MENU, 'other', 'linux'), false);
	for (const [change, answer] of [
		[(menu) => (menu.llm_native_parent_linux = []), [false, true]],
		[(menu) => (menu.agent_native_parent = []), [true, false]],
		[(menu) => (menu.llm_menu = []), [false, true]],
		[(menu) => (menu.agent_menu = null), [true, false]],
		[(menu) => (topRow(menu, 'agent').id = 'other'), [true, false]],
		[(menu) => (topRow(menu, 'llm').platforms = ['hs']), [false, true]]
	])
		assert.deepEqual(both(LINUX_SOURCES, changedMenu(change)), answer, String(change));
});

test('the two Linux submenus come from the same three files, and both are refused together', () => {
	const refuses = (file, table) =>
		refusesEach(
			(source) => both({ ...LINUX_SOURCES, [file]: source }),
			LINUX_SOURCES[file],
			table,
			{
				accepted: [true, true],
				refusal: NONE
			}
		);
	refuses(LINUX.parent, [['another algorithm', 'return M', 'return {}']]);
	const START = 'local function _build_agent(ctx)';
	refuses(LINUX.tray, [
		before('a statement as the file loads', BUILD, 'other()'),
		before(
			'a kept function is named before it is kept',
			'local FacadeCapture = require("core.lifecycle.engine.facade_capture")',
			'local separator_factory, other = 1'
		),
		before('the way to import is hidden', START, 'local function f() local require end'),
		[
			'the rows of another driver',
			'if p == "linux" then return true end',
			'if p == "hs" then return true end'
		],
		before('a function of Lua is hidden', START, 'local function f() local rawget end'),
		before('a function of Lua is declared', START, 'local function rawget() end'),
		before('a function of Lua is replaced', START, 'local function f() rawget = other end'),
		[
			'the row of the agent is another one',
			'["agent"]           = _build_agent,',
			'["agent"] = _build_llm,'
		],
		after('the tray has a first way out', BUILD, 'if a then return {} end')
	]);
	refuses(LINUX.agent, [
		before('a statement as the file loads', 'local LOG = "ai.ui.menu.agent_rows"', 'other()'),
		[
			'other settings',
			'local AgentSettings = require("ai.engine.settings.agent_settings")',
			'local AgentSettings = other'
		],
		before('the refresh is replaced', 'local children = ManifestMenu.build(', 'changed = other'),
		[
			'the refresh is empty',
			'if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end',
			''
		],
		before(
			'the context is read again',
			'local children = ManifestMenu.build(',
			'local a = menu_ctx'
		),
		[
			'the rows are dropped',
			'return NativeParent.finish(parent, children)',
			'return NativeParent.finish(parent, {})'
		]
	]);
	for (const file of Object.values(LINUX))
		for (const source of ['', `${LINUX_SOURCES[file]}\nend`])
			assert.deepEqual(both({ ...LINUX_SOURCES, [file]: source }), NONE, file);
});

test('one Linux submenu may be refused alone', () => {
	const alone = (file, answer, table) =>
		refusesEach(
			(source) => both({ ...LINUX_SOURCES, [file]: source }),
			LINUX_SOURCES[file],
			table,
			{
				accepted: [true, true],
				refusal: answer
			}
		);
	alone(
		LINUX.tray,
		[true, false],
		[
			[
				'the agent gets another dialog',
				'require("ai.ui.menu.agent_rows").build(ctx, {',
				'require("ai.ui.menu.agent_rows").build(ctx, { other = 1,'
			]
		]
	);
	alone(
		LINUX.agent,
		[true, false],
		[
			before(
				'a late function draws before the parent is asked for',
				'local parent = NativeParent.begin(ManifestMenu, "agent", ctx, AgentSettings)',
				'local function late() return ManifestMenu.build("a") end'
			)
		]
	);
	const CONTEXT = 'local llm_ctx = {}';
	alone(
		LINUX.tray,
		[false, true],
		[before('a second list under the same name', CONTEXT, 'local a = { items = 1 }')]
	);
	const TICKET =
		'local parent = NativeParent.begin(ManifestMenu, "llm", ctx)\n\tif not parent then return nil end';
	const END = 'return NativeParent.finish(parent, items)';
	const late = LINUX_TRAY.replace(TICKET, '').replace(END, `${TICKET}\n\t${END}`);
	assert.equal(late.length, LINUX_TRAY.length + 2, 'the parent is only asked after its rows');
	assert.deepEqual(both({ ...LINUX_SOURCES, [LINUX.tray]: late }), [false, true]);
});

test('no row is built twice, and no function of Lua is hidden in a menu module', () => {
	const QUIT = '["quit"]            = _build_quit,';
	refusesEach(
		(source) => both({ ...LINUX_SOURCES, [LINUX.tray]: source }),
		LINUX_TRAY,
		[['the row that closes the driver is given twice', QUIT, `${QUIT} ${QUIT}`]],
		{ accepted: [true, true], refusal: NONE }
	);
	const LOG = 'local LOG = "ai.ui.menu.agent_rows"';
	refusesEach(
		(source) => both({ ...LINUX_SOURCES, [LINUX.agent]: source }),
		LINUX_SOURCES[LINUX.agent],
		[
			before('hidden', LOG, 'local function f() local rawget end'),
			before('declared again', LOG, 'local function f() function rawget() end end'),
			before('replaced', LOG, 'local function f() rawget = other end')
		],
		{ accepted: [true, true], refusal: NONE }
	);
	const field = LINUX_SOURCES[LINUX.agent].replace(
		LOG,
		() => `${LOG}\nlocal function f() return { a = 1, next = 2 }, next == 1 end`
	);
	assert.deepEqual(both({ ...LINUX_SOURCES, [LINUX.agent]: field }), [true, true], 'a field');
});

const TOGGLE = 'llm_ctx.commands["llm_toggle"] = function()';
const edits = (source, table) =>
	table.reduce((text, [from, into]) => edited(text, from, into), source);

/** The Linux tray whose switch did not read the settings yet. */
function earlierSwitch() {
	const owner = 'local Preferences = require("ai.engine.preferences")\n\t-- A pause';
	const [head, tail] = LINUX_TRAY.split(owner);
	const ready = tail.indexOf('\tlocal function toggle_ready()');
	const rest = tail.slice(tail.indexOf('\n\tend\n', ready) + 6);
	return edits(`${head}${rest}`, [
		[
			'return Preferences.admit() == true',
			'return require("ai.engine.preferences").admit() == true'
		],
		[`${TOGGLE}\n\t\tif not toggle_ready()`, `${TOGGLE}\n\t\tif type(llm.toggle) ~= "function"`],
		[
			'llm_ctx.state_getters["llm_toggle_ready"] = toggle_ready',
			'llm_ctx.state_getters["llm_toggle_ready"] = function() return type(llm.toggle) == "function" and ctx.paused ~= true end'
		]
	]);
}

test('the earlier switch of the predictions is still known, with its own command', () => {
	refusesEach(
		(source) => both({ ...LINUX_SOURCES, [LINUX.tray]: source }),
		earlierSwitch(),
		[after('the command may do nothing', TOGGLE, 'if a then return false end')],
		{ accepted: [true, true], refusal: [false, true] }
	);
});

/** The macOS tray that read the manifest itself, before the renderer gave it the rows. */
const EARLIER_ROWS = [
	[
		`if not separator_facade_current() then return {} end
	if _top_level_cache then
		if type(_top_level_separator_receiver) ~= "function" or not _top_level_separator_receiver("current") then return {} end
		return _top_level_cache
	end
	_top_level_separator_receiver = nil
	local receive, declared = separator_factory()
	if not separator_facade_current() then return {} end
	if not receive or type(declared) ~= "table" then`,
		`if _top_level_cache then return _top_level_cache end
	local data = load_manifest()
	if not data or type(data.top_level) ~= "table" then`
	],
	['ipairs(declared)', 'ipairs(data.top_level)'],
	['== true, declared_entry = entry }', '== true }'],
	['if not separator_facade_current() or not receive("current") then return {} end', ''],
	['_top_level_cache, _top_level_separator_receiver = result, receive', '_top_level_cache = result']
];

test('a macOS tray that reads the manifest itself is still known', () => {
	const tray = edits(MAC_TRAY, EARLIER_ROWS);
	const { llm_native_parent: rows, top_level: top } = MENU;
	refusesEach(
		(source) => Parent.nativeLlmParentPublication(MAC_LLM, source, rows, top, 'hs'),
		tray,
		[
			['another list', 'ipairs(data.top_level)', 'ipairs(data.other)'],
			['two lists', 'local data = load_manifest()', 'local data = load_manifest() data = other']
		]
	);
	assert.equal(Parent.declaredMacTopLevelPublication(tray), false, 'not the declared rows');
});
