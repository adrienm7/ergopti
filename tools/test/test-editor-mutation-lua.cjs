// tools/test/test-editor-mutation-lua.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Lua Runner Behaviour Tests
 * DESCRIPTION:
 * Runs the package's lua_runner.js in this realm on the vendored fengari VM:
 * with the shared Lua modules for a real read of a layout, and with small
 * stand-in adapters to check what crosses the bridge and how each failure is
 * reported.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { shared } = require('../lib/paths.cjs');
const { runScript, SRC } = require('./lib/layout-editor-package.cjs');

// Run as a page script: its UMD wrapper then assigns `window.fengari`.
globalThis.window = globalThis;
runScript(shared('ui', 'vendor', 'fengari-web.js'));
delete globalThis.window;
const { fengari } = globalThis;

runScript(path.join(SRC, 'common', 'layout_editor', 'lua_runner.js'));
const Runner = globalThis.LayoutLuaRunner;

const tests = [];
const test = (name, fn) => tests.push([name, fn]);

const sharedSources = () =>
	Object.fromEntries(
		Runner.MODULES.map((name) => [name, fs.readFileSync(shared(Runner.modulePath(name)), 'utf8')])
	);

const ADAPTER = 'layouts.engine.composer.source_export';

/** Empty stand-ins for every module, the real JSON one and the given adapter. */
function standIns(adapter) {
	const sources = Object.fromEntries(Runner.MODULES.map((name) => [name, 'return {}']));
	sources['core.text.engine.json'] = sharedSources()['core.text.engine.json'];
	// The JSON module's own dependencies are the real ones too.
	for (const name of ['core.lifecycle.engine.compat.utf8', 'core.text.engine.table_util'])
		sources[name] = sharedSources()[name];
	sources[ADAPTER] = adapter;
	return sources;
}

const ECHO = `
local M = {}
function M.read(input) return { step = "read", got = input } end
function M.xkb(input) return { step = "xkb", got = input } end
return M`;

// ==========================
// ==========================
// ======= 1/ Modules =======
// ==========================
// ==========================

test('a module path is its dotted name as folders', () => {
	assert.equal(Runner.modulePath('a.b.c'), 'a/b/c.lua');
	assert.equal(Runner.modulePath('alone'), 'alone.lua');
});

test('the listed modules are all the shared adapter needs', () => {
	const runner = Runner.create(fengari, sharedSources());
	const answer = runner.call('read', { xml: 'not a keylayout' });
	assert.equal(answer.ok, false);
	assert.equal(typeof answer.reason, 'string');
	const xml = fs.readFileSync(
		path.join(__dirname, '..', '..', 'packages', 'layout', 'layouts', 'catalog', 'common') +
			'/ergopti/ergopti.keylayout',
		'utf8'
	);
	const read = runner.call('read', { xml });
	assert.equal(read.ok, true, read.reason);
	assert.ok(read.canonical.key_map_sets.length > 0);
});

test('every module source is needed, as text', () => {
	for (const name of Runner.MODULES) {
		for (const source of [undefined, 3]) {
			const sources = standIns(ECHO);
			sources[name] = source;
			assert.throws(() => Runner.create(fengari, sources), {
				message: `lua module missing: ${name}`
			});
		}
	}
});

// =========================
// =========================
// ======= 2/ Bridge =======
// =========================
// =========================

test('the input crosses as data and the result comes back, call after call', () => {
	const runner = Runner.create(fengari, standIns(ECHO));
	const input = { xml: 'é "quoted" \\ \n\u{1F600}', n: 3, list: ['a', 'b'] };
	assert.deepEqual(runner.call('read', input), { step: 'read', got: input });
	assert.deepEqual(runner.call('xkb', { x: true }), { step: 'xkb', got: { x: true } });
	assert.deepEqual(runner.call('read', input), { step: 'read', got: input });
});

test('only the two export steps can be called', () => {
	const runner = Runner.create(fengari, standIns(ECHO));
	for (const step of ['write', '', 'READ'])
		assert.throws(() => runner.call(step, {}), { message: `lua step unknown: ${step}` });
});

test('a Lua error in a step throws its message and leaves the runner usable', () => {
	const runner = Runner.create(
		fengari,
		standIns(`
local M = {}
function M.read(input) error("boom " .. input.n) end
function M.xkb(input) return { ok = true } end
return M`)
	);
	for (const n of [1, 2])
		assert.throws(() => runner.call('read', { n }), {
			message: `lua read: ${ADAPTER}:3: boom ${n}`
		});
	assert.deepEqual(runner.call('xkb', {}), { ok: true });
});

test('a module that does not compile throws the Lua message with its name', () => {
	const sources = standIns(ECHO);
	sources['layouts.engine.composer.keylayout'] = 'return +';
	assert.throws(
		() => Runner.create(fengari, sources),
		(error) => {
			const where = 'layouts.engine.composer.keylayout';
			assert.ok(error.message.startsWith(`lua ${where}: ${where}:1: `), error.message);
			return true;
		}
	);
});

test('a VM that cannot compile the entry chunk is reported', () => {
	// The VM is the runner's parameter: give it one whose string loader fails.
	const { lauxlib, to_luastring } = fengari;
	const broken = {
		...fengari,
		lauxlib: {
			...lauxlib,
			luaL_loadstring: (L) => lauxlib.luaL_loadstring(L, to_luastring('return +'))
		}
	};
	const runner = Runner.create(broken, standIns(ECHO));
	assert.throws(() => runner.call('read', {}), /^Error: lua entry: .*unexpected symbol/);
});

// =====================================
// =====================================
// ======= 3/ The page's globals =======
// =====================================
// =====================================

const unavailable = {
	message: 'lua vm not loaded: vendor/fengari-web.js',
	code: 'lua_vm_unavailable'
};

test('the VM is the CommonJS export of the page, else its window global', () => {
	const exported = { lua: 1 };
	const global = { lua: 2 };
	assert.equal(Runner.loadedVm({ exports: { fengari: exported }, fengari: global }), exported);
	assert.equal(Runner.loadedVm({ exports: {}, fengari: global }), global);
	assert.equal(Runner.loadedVm({ fengari: global }), global);
	for (const scope of [{}, { exports: {} }, { fengari: {} }, { exports: { fengari: {} } }])
		assert.throws(() => Runner.loadedVm(scope), unavailable);
});

test('the export assets hold a runner over the sources and the converter data', () => {
	const data = { sources: standIns(ECHO), keysyms: { a: 1 }, template: 'tpl', types: 'typ' };
	const generator = {};
	const assets = Runner.assets({ fengari }, data, generator);
	assert.equal(assets.keysyms, data.keysyms);
	assert.equal(assets.template, 'tpl');
	assert.equal(assets.types, 'typ');
	assert.equal(assets.generator, generator);
	assert.deepEqual(assets.lua.call('read', { a: 1 }), { step: 'read', got: { a: 1 } });
	assert.throws(() => Runner.assets({ fengari }, data, undefined), {
		message: 'klc generator not loaded: _generated/klc_generator.js'
	});
	assert.throws(() => Runner.assets({}, data, generator), unavailable);
});

// =========================
// =========================
// ======= 4/ Runner =======
// =========================
// =========================

for (const [name, fn] of tests) {
	try {
		fn();
	} catch (error) {
		console.error(`not ok - ${name}`);
		throw error;
	}
}
console.log(`ok - ${tests.length} layout editor Lua runner behaviour tests`);
