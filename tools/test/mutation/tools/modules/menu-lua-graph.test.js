// tools/test/mutation/tools/modules/menu-lua-graph.test.js

/**
 * ==============================================================================
 * MODULE: Lua Graph Of The Hotstrings Reader Tests
 * DESCRIPTION:
 * The facts menu-hotstring-language-binding.cjs ({tools.lib}/menu) draws from a
 * Lua tree: which statement can run, what a condition is worth, which name holds
 * the renderer, which function a module really exports, and which list stays its
 * own.
 *
 * ROOT CAUSE ENCODED:
 * A menu row built after a return is never shown. The reader must know that a
 * branch cannot run, and must not guess it for a condition it cannot compute.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { internals } from '../lib/driver-owners.js';

const graph = internals('menu-hotstring-language-binding.cjs', [
	'luaGraph',
	'luaCanonical',
	'luaFunctionBinding',
	'luaLocal',
	'luaOwnerGraph',
	'luaPhysicalFunction',
	'luaRendererGraph',
	'luaRetained',
	'personalSectionLocal',
	'personalSectionParameters'
]);

/** Whether the statement `mark()` of a source can run. */
const runs = (source) =>
	graph
		.luaGraph(source)
		.nodes.find((n) => n.type === 'call-statement' && n.call.callee.name === 'mark').live;

const ENDING = [
	'goto done mark()',
	'do return end mark()',
	'if a then return else return end mark()',
	'if true then return end mark()',
	'if a then b() elseif true then return end mark()',
	'while true do b() end mark()',
	'while true do for i = 1, 2 do break end end mark()',
	'repeat return until a mark()',
	'repeat b() until false mark()',
	'repeat b() until nil mark()',
	'if false then mark() end',
	'if true then else mark() end',
	'while false do mark() end'
];

const GOING_ON = [
	'do b() end mark()',
	'if a then return end mark()',
	'if a then return elseif b then b() else return end mark()',
	'if false then return end mark()',
	'while a do return end mark()',
	'while true do break end mark()',
	'while true do if a then break end end mark()',
	'while true do do break end end mark()',
	'repeat break until false mark()',
	'repeat b() until a mark()',
	'for i = 1, 2 do return end mark()',
	'if a then else mark() end',
	'repeat mark() until true',
	'local function f() return end mark()'
];

test('a statement after an end of the flow is dead, and no other one is', () => {
	for (const source of ENDING) assert.equal(runs(source), false, source);
	for (const source of GOING_ON) assert.equal(runs(source), true, source);
});

test('a condition is computed only from what is written in it', () => {
	for (const condition of [
		'not 1',
		'not "text"',
		'1 == 2',
		'1 ~= 1',
		'true and false',
		'nil and a',
		'false or nil',
		'type(true) == "table"'
	])
		assert.equal(runs(`if ${condition} then mark() end`), false, condition);
	for (const condition of [
		'not nil',
		'1 == 1',
		'"a" ~= "b"',
		'1 and 2',
		'nil or 1',
		'1 or false',
		'type(false) == "boolean"',
		'a',
		'not a',
		'a and false',
		'a or false',
		'a == 1',
		'1 < 1',
		'-1',
		'type() == "string"',
		'type(1) == "string"',
		'type(a) == "string"'
	])
		assert.equal(runs(`if ${condition} then mark() end`), true, condition);
});

const IMPORT = 'local ManifestMenu = require("menu.engine.manifest_menu")';
const GUARDED = 'local ok, ManifestMenu = pcall(require, "menu.engine.manifest_menu")';
const RESET = 'if not ok or type(ManifestMenu) ~= "table" then ManifestMenu = nil end';
const holdsRenderer = (source) => {
	const read = graph.luaGraph(source);
	return graph.luaCanonical(graph.luaLocal(read, 'ManifestMenu'));
};

test('the renderer is the imported module, forgotten only when the import failed', () => {
	for (const source of [IMPORT, GUARDED, `${GUARDED} ${RESET}`])
		assert.equal(holdsRenderer(source), true, source);
	for (const source of [
		'local ManifestMenu = require("other")',
		'local ManifestMenu = other("menu.engine.manifest_menu")',
		'local ManifestMenu = require(name)',
		'local ManifestMenu, ok = pcall(require, "menu.engine.manifest_menu")',
		'local ok, ManifestMenu = pcall(other, "menu.engine.manifest_menu")',
		'local ok, ManifestMenu = pcall(require, "other")',
		`require = other ${IMPORT}`,
		`local require = other ${IMPORT}`,
		`pcall = other ${GUARDED}`,
		`${IMPORT} ManifestMenu = nil`,
		`${IMPORT} ManifestMenu = other`,
		`${GUARDED} if ok then ManifestMenu = nil end`,
		`${GUARDED} if not ok then ManifestMenu = other end`,
		`${GUARDED} if not ok then ManifestMenu, ok = nil end`,
		`${GUARDED} if a then ManifestMenu = nil end`
	])
		assert.equal(holdsRenderer(source), false, source);
	const every = (source) => graph.luaRendererGraph(graph.luaGraph(source));
	assert.equal(every(`${IMPORT} ManifestMenu.build()`), true);
	assert.equal(every(`${IMPORT} local function f(ManifestMenu) ManifestMenu.build() end`), false);
});

test('a name must have one declaration in its function', () => {
	const local = (source) => graph.luaLocal(graph.luaGraph(source), 'rows').kind;
	assert.equal(local('local rows'), 'local');
	assert.equal(local('local rows local function f() local rows end'), 'local');
	for (const source of ['rows = 1', 'local rows local rows', 'local function f(rows) end'])
		assert.throws(() => local(source), { message: 'One actual Lua binding rows' }, source);
	const bound = (source) => graph.luaFunctionBinding(graph.luaGraph(source), 'f')?.name ?? null;
	assert.equal(bound('local function f() end'), 'f');
	for (const source of ['local f = 1', 'local function f() end f = 1'])
		assert.equal(bound(source), null, source);
	assert.equal(bound('do return end local function f() end'), null);
});

test('the function of a module is the one its export still holds', () => {
	const found = (source, name) =>
		graph.luaPhysicalFunction(graph.luaGraph(source), name).params.length;
	const MODULE = 'local M = {} function M.build(ctx) end return M';
	assert.equal(found(MODULE, 'M.build'), 1);
	const ONE = 'One actual published Lua method';
	const HELD = 'Actual published method retained through module export';
	for (const [source, message] of [
		['local M = {} return M', ONE],
		[MODULE.replace('return', 'function M.build() end return'), ONE],
		[MODULE.replace('function', 'do return end function'), ONE],
		[MODULE.replace('return', 'M.build = nil return'), HELD],
		[MODULE.replace('return', 'M = nil return'), HELD],
		[MODULE.replace('return M', 'return {}'), HELD],
		[MODULE.replace('return M', ''), HELD],
		[MODULE.replace('return M', 'return M, 1'), HELD]
	])
		assert.throws(() => found(source, 'M.build'), { message }, source);
	assert.equal(found('local function f(a, b) end', 'f'), 2);
	for (const source of [
		'local f = function() end',
		'local function f() end f = nil',
		'do return end local function f() end'
	])
		assert.throws(() => found(source, 'f'), { message: 'Actual Lua producer binding required' });
});

test('the graph of one function holds its own names only', () => {
	const inside = (source) => {
		const read = graph.luaGraph(source);
		const own = graph.luaOwnerGraph(read, graph.luaPhysicalFunction(read, 'f'));
		return [own.ownerDepth, own.records.map((r) => r.name)];
	};
	assert.deepEqual(inside('local a local function f(b) local c end local d'), [1, ['c']]);
	assert.deepEqual(inside('local function f() local c end'), [1, ['c']]);
	assert.deepEqual(inside('local function f(b) end'), [1, []]);
});

test('a list stays its own when nothing but an append touches it', () => {
	const kept = (statement, append, dispatch) => {
		const read = graph.luaGraph(`local rows = {} ${statement}`);
		return graph.luaRetained(read, graph.luaLocal(read, 'rows'), append, dispatch);
	};
	for (const statement of ['other(rows)', 'return rows', 'other[1] = rows', 'local a = rows[1]'])
		assert.equal(kept(statement), true, statement);
	const APPEND = 'rows[#rows + 1] = 1';
	assert.equal(kept(APPEND, true), true);
	assert.equal(kept(APPEND), false);
	for (const statement of [
		'rows = nil',
		'rows[1] = 1',
		'rows.name = 1',
		'rows[1][#rows + 1] = 1',
		'rows[#rows + 2] = 1',
		'rows[#rows - 1] = 1',
		'rows[#other + 1] = 1',
		'rows[-rows + 1] = 1',
		'rows[a + 1] = 1',
		'rows[#rows + "1"] = 1',
		'rows:clear()',
		'rows[1]()'
	])
		assert.equal(kept(statement, true), false, statement);
	assert.equal(kept('rows[1]()', false, true), true, 'a table of builders is called by key');
	assert.equal(kept('rows.name()', false, true), false);
});

test('the parameters of a function are the expected ones, and keep their values', () => {
	const read = (source) => {
		const value = graph.luaPhysicalFunction(graph.luaGraph(source), 'f');
		return Object.keys(graph.personalSectionParameters(value, ['a', 'b']));
	};
	assert.deepEqual(read('local function f(a, b) end'), ['a', 'b']);
	for (const parameters of ['b, a', 'a', 'a, b, c'])
		assert.throws(() => read(`local function f(${parameters}) end`), {
			message: 'Actual personal section parameters'
		});
	assert.throws(() => read('local function f(a, b) a = 1 end'), {
		message: 'Actual personal section parameter retained'
	});
});

test('a local of a section has one value, on a way that runs', () => {
	const read = (source) => {
		const module = graph.luaGraph(`local function f() ${source} end`);
		const own = graph.luaOwnerGraph(module, graph.luaPhysicalFunction(module, 'f'));
		return graph.personalSectionLocal(own, 'row').value.value;
	};
	assert.equal(read('local row = 1 local function g() local row = 2 end'), 1);
	for (const source of ['local row', 'local row = 1 local row = 2', 'return 1; local row = 1'])
		assert.throws(() => read(source), { message: 'One actual section local row' }, source);
});
