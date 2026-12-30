// tools/test/mutation/tools/modules/menu-llm-producer-owners.test.js

/**
 * ==============================================================================
 * MODULE: Artificial Intelligence Menu Producers Tests
 * DESCRIPTION:
 * The checks that menu-native-llm-parent-binding.cjs ({tools.lib}/menu) makes on
 * the two Linux functions that build the artificial intelligence submenus: each
 * one alone, on the body of the committed function, edited one statement at a time.
 *
 * ROOT CAUSE ENCODED:
 * The reader as a whole answers one same no to every source. A check that no
 * longer refuses anything stays unseen behind another one that still does.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import {
	after,
	before,
	driverFile,
	internals,
	linuxMenu,
	refusesEach
} from '../lib/driver-owners.js';

const owners = internals('menu-native-llm-parent-binding.cjs', [
	'closedCapturedNativeOwners',
	'closedChangedOwner',
	'closedCompletedChildFlow',
	'closedLlmContext',
	'closedLlmReadOnlyToggle',
	'closedNativeContextRegistration',
	'closedNativeReads',
	'closedProducerCalls',
	'luaPublicationParser'
]);
const { lex, body } = owners.luaPublicationParser();
const AGENT = body(
	lex(driverFile('ergoptia.linux', 'ai/ui/menu/agent_rows.lua')),
	'function M.build(ctx, dialogs)'
).text;
const LLM = body(lex(linuxMenu()), 'local function _build_llm(ctx)').text;

/** The answer of one check for the text of a function. */
const check =
	(name, ...options) =>
	(source) =>
		owners[name](lex(source), ...options);

const PROVIDERS = 'local providers = {}\n\t-- The three rows are';
const END = 'return NativeParent.finish(parent, children)';
const CHILDREN =
	'local children = ManifestMenu.build("agent_menu", "Agent", nil, nil, menu_ctx, providers)';
const LLM_END = 'return NativeParent.finish(parent, items)';
const LLM_ENGINE = 'local llm = ctx.llm\n\tif not llm then';
const CONTEXT = 'local llm_ctx = {}';

test('no check accepts a function that was not found, nor another kind of menu', () => {
	for (const name of Object.keys(owners).filter((key) => key !== 'luaPublicationParser'))
		if (name !== 'closedLlmContext') assert.equal(owners[name](null, 'agent'), false, name);
	for (const name of [
		'closedProducerCalls',
		'closedCapturedNativeOwners',
		'closedCompletedChildFlow'
	]) {
		assert.equal(check(name, 'other')(AGENT), false, name);
		assert.equal(check(name, 'agent')(`${AGENT}\na = = 1`), false, `${name}: not Lua`);
	}
	assert.equal(check('closedNativeContextRegistration')(`${AGENT}\na = = 1`), false);
});

test('the refresh of the menu is one function that is only called or handed over', () => {
	refusesEach(check('closedChangedOwner'), AGENT, [
		before('declared twice', PROVIDERS, 'local function changed() end'),
		before('replaced', PROVIDERS, 'changed = other'),
		before('kept under another name', PROVIDERS, 'local a = changed')
	]);
});

test('a function that builds a submenu calls only what builds it', () => {
	const add = (why, statement) => before(why, PROVIDERS, statement);
	refusesEach(check('closedProducerCalls', 'agent'), AGENT, [
		add('an unknown function', 'other()'),
		add('a known function once more', 'ipairs(a)'),
		add('a method', 'ctx:other()'),
		add('the function another one returns', 'other()()'),
		add('a function written in place', '(function() end)()'),
		add('a block', 'do local a = 1 end'),
		add('a loop with no list', 'while a do a = 1 end'),
		add('a jump', 'goto done ::done::'),
		add('a raw write kept for later', 'local function late() rawset(ctx, "a", 1) end'),
		add('a source loaded later', 'local function late() load("a") end')
	]);
	const allowed = AGENT.replace('local providers = {}', '$& local function late() a.load("a") end');
	assert.equal(check('closedProducerCalls', 'agent')(allowed), true, 'a field of that name');
	refusesEach(check('closedProducerCalls', 'llm'), LLM, [
		before('an unknown function', CONTEXT, 'other()'),
		before('a known function once more', CONTEXT, 'pairs(ctx)')
	]);
});

const COMMAND_KEY = '[COMMAND.AGENT_MODE] = function(id)';
const GETTER = '["llm.agent_mode"] = AgentSettings.get_mode,';

test('the agent submenu gets one command and two getters, each written once', () => {
	refusesEach(check('closedNativeContextRegistration'), AGENT, [
		['no context', 'local menu_ctx = {', 'local other = {'],
		['two contexts', CHILDREN, `local menu_ctx = {} ${CHILDREN}`],
		['a second name', 'local menu_ctx = {', 'local menu_ctx, a = {'],
		['a context that is not a table', 'local menu_ctx = {', 'local menu_ctx = other or {'],
		['another field', 'commands = {', 'other = {}, commands = {'],
		['a field of another name', 'state_getters = {', 'other = {'],
		['a command typed by hand', COMMAND_KEY, '["agent_mode"] = function(id)'],
		['another command', COMMAND_KEY, '[COMMAND.OTHER] = function(id)'],
		['a command of another table', COMMAND_KEY, '[OTHER.AGENT_MODE] = function(id)'],
		['a computed command', COMMAND_KEY, '[other()] = function(id)'],
		['a command with no key', COMMAND_KEY, 'function(id)'],
		['the getter twice', GETTER, `${GETTER} ${GETTER}`],
		['the getter twice, for the other one', 'agent_mode_ready =', '["llm.agent_mode"] ='],
		['another getter', GETTER, '["llm.agent_mode"] = AgentSettings.other,'],
		['a command that always says yes', 'return committed\n', 'return true\n'],
		[
			'a mode that is always ready',
			'return llm ~= nil and type(llm.set_agent_mode)',
			'return type(llm.set_agent_mode)'
		]
	]);
});

test('the renderer, the engine and the settings keep their one name in the agent', () => {
	refusesEach(check('closedCapturedNativeOwners', 'agent'), AGENT, [
		before('a name declared twice', PROVIDERS, 'local llm = other'),
		before('a function under a name already taken', PROVIDERS, 'local function llm() end'),
		before('a name written again', PROVIDERS, 'parent = other'),
		['another engine', 'local llm = ctx.llm', 'local llm = other.llm'],
		['the settings are not handed over', 'ctx, AgentSettings)', 'ctx)'],
		before('the engine is read a second time', PROVIDERS, 'local a = ctx.llm'),
		before('a second name of the engine', PROVIDERS, 'local a = llm'),
		before('a field of the engine is written', PROVIDERS, 'llm.mode = 1'),
		before('an entry of the context is written', PROVIDERS, 'ctx.a[1] = 2'),
		before('a method is added to the renderer', PROVIDERS, 'function ManifestMenu.other() end'),
		before('the context goes to another function', PROVIDERS, 'other(ctx)'),
		before('the ticket goes to another function', PROVIDERS, 'other(parent)'),
		before('the ticket is not the first argument', PROVIDERS, 'NativeParent.finish(1, parent)'),
		before('the settings go to another function', PROVIDERS, 'other(1, 2, 3, AgentSettings)'),
		before('the engine is compared with a value', PROVIDERS, 'local a = llm ~= 1'),
		before('the engine is compared from the right', PROVIDERS, 'local a = nil ~= llm'),
		before('the context is negated', PROVIDERS, 'local a = not ctx'),
		before('the engine is a function', PROVIDERS, 'local a = llm()'),
		before('the context goes to a computed function', PROVIDERS, 'other()(ctx)')
	]);
	const accepts = (statement) =>
		check(
			'closedCapturedNativeOwners',
			'agent'
		)(AGENT.replace('local providers = {}', (text) => `${text} ${statement}`));
	for (const statement of [
		'local a = llm ~= nil and not parent',
		'local a = ManifestMenu and ManifestMenu.a',
		'a.b = 1',
		'local a = b[1]',
		'a[1].b, c = 1, 2',
		'a().b = 1'
	])
		assert.equal(accepts(statement), true, statement);
});

test('the renderer, the engine and the settings keep their one name in the predictions', () => {
	refusesEach(check('closedCapturedNativeOwners', 'llm'), LLM, [
		before('a second name of the engine', CONTEXT, 'local a = llm'),
		before('the engine goes to another function', CONTEXT, 'other(llm)'),
		before('the engine goes to the agent', CONTEXT, 'disabled_app_rows(llm)'),
		before('the context draws another submenu', CONTEXT, 'ManifestMenu.build("a", 1, 2, 3, ctx)'),
		before('the context draws a computed submenu', CONTEXT, 'ManifestMenu.build(a, 1, 2, 3, ctx)'),
		before('the context goes to a list', CONTEXT, 'local a = { ctx }')
	]);
});

test('the rows of a submenu go from the renderer to its parent, and nowhere else', () => {
	refusesEach(check('closedCompletedChildFlow', 'agent'), AGENT, [
		['the rows of another submenu', CHILDREN, CHILDREN.replace('agent_menu', 'other')],
		['the rows are drawn twice', CHILDREN, `${CHILDREN} ${CHILDREN}`],
		['the parent gets other rows', END, END.replace('children', 'other')],
		before('the rows are replaced', END, 'children = {}'),
		before('a row is replaced', END, 'children[1] = other'),
		before('the rows go elsewhere', END, 'other(children)')
	]);
	refusesEach(check('closedCompletedChildFlow', 'llm'), LLM, [
		before('a row more', LLM_END, 'items[1] = other'),
		before('the drawn rows go elsewhere', LLM_END, 'other(rendered)'),
		['nothing says that the rows are absent', 'if not status_rows then return {} end', '']
	]);
});

test('the engine and its context are only read', () => {
	const reads = (source, ...options) => check('closedNativeReads', ...options)(source);
	for (const source of [
		'local llm = 1',
		'local parent = 1',
		'local a = ctx.a',
		'if ctx.a == 1 then end',
		'if ctx["a"] == 1 then end',
		'a = llm.b'
	])
		assert.equal(reads(source), true, source);
	for (const source of [
		'ctx = 1',
		'ctx.a = 1',
		'ctx["a"] = 1',
		'ctx.a["b"] = 1',
		'llm.a = 1',
		'local ctx = 1',
		'local function f() local llm = 1 end',
		'ctx["a"'
	])
		assert.equal(reads(source), false, source);
	assert.equal(reads('local ctx = 1', true), true, 'the tray may check its context');
	assert.equal(reads('local llm = 1', true), true);
	assert.equal(reads('ctx = 1', true), false);
});

const PREFERENCES = 'local Preferences = require("ai.engine.preferences")\n\t-- A pause';
const READY = 'local function toggle_ready()';
const READY_GETTER = 'llm_ctx.state_getters["llm_toggle_ready"] = toggle_ready';

test('the switch of the predictions is refused while the settings cannot be written', () => {
	refusesEach(check('closedLlmReadOnlyToggle'), LLM, [
		['no switch', READY_GETTER, ''],
		['the switch is always ready', READY_GETTER, READY_GETTER.replace('= toggle_ready', '= other')],
		before('the answer is replaced', READY_GETTER, 'toggle_ready = other'),
		before('the settings are replaced', READY_GETTER, 'Preferences = other'),
		before('the settings go elsewhere', READY_GETTER, 'other(Preferences)'),
		['the getter comes first', READY, `${READY_GETTER} ${READY}`],
		after('the answer has a first way out', READY, 'if a then return true end')
	]);
});

test('the switch of the predictions is built in its order', () => {
	const late = LLM.replace(READY_GETTER, '').replace(READY, `${READY_GETTER}\n${READY}`);
	assert.equal(check('closedLlmReadOnlyToggle')(LLM), true);
	assert.equal(check('closedLlmReadOnlyToggle')(late), false);
});

test('the context of the predictions gets each command and getter once', () => {
	refusesEach(check('closedLlmContext'), LLM, [
		['no context', CONTEXT, 'local other = {}'],
		after('a second context', CONTEXT, CONTEXT),
		before('another getter', READY_GETTER, 'llm_ctx.state_getters["other"] = other'),
		before('another command', READY_GETTER, 'llm_ctx.commands[other] = other'),
		before('the context goes elsewhere', READY_GETTER, 'other(llm_ctx)'),
		[
			'the switch is always ready',
			READY_GETTER,
			'llm_ctx.state_getters["llm_toggle_ready"] = other'
		]
	]);
});
