// tools/test/push_gates/change_baseline.test.cjs

/**
 * ==============================================================================
 * MODULE: Change Baseline Units
 * DESCRIPTION:
 * Holds what the base of a change may excuse: a red is known there only when the
 * base ran it and was red too. What the base lacks, could not run or did not finish
 * excuses nothing. The runners are doubles; the base is a folder of its own.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const childProcess = require('node:child_process');
const { test } = require('node:test');

const Lua = require('../lib/lua-shards.cjs');
const WineGate = require('../lib/wine-gate.cjs');
const Evidence = require('../lib/gate-evidence.cjs');
const Verdict = require('../lib/change-verdict.cjs');
// Before the module is loaded: it keeps the functions it starts the runners with.
const startProcess = childProcess.spawnSync;
let suite = null;
childProcess.spawnSync = (command, args, options) =>
	suite && command === process.execPath
		? suite(args, options)
		: startProcess(command, args, options);
let shards = null;
Lua.runLuaShards = (options) => shards(options);
const { baselineContext, baseLuaPaths, basePath, inDriver } = require('../lib/change-baseline.cjs');
const { manifest, ids, rel, resolveIds } = require('../../lib/repo-paths.cjs');
const { APP_ROOT } = require('../lib/change-features.cjs');

const LINUX = `${APP_ROOT}/linux`;
const SELECTOR = `${APP_ROOT}/common/tests/lua/core/runner_files.lua`;

test('a file keeps its place in the base below its longest known folder', () => {
	const now = {
		app: 'here/new',
		driver: 'here/new/linux',
		only: 'here/new/linux/fresh',
		at: 'a.md'
	};
	const then = { app: 'old', driver: 'old/lin', at: 'there/a.md' };
	const places = {
		'here/new/linux/tests/a.lua': 'old/lin/tests/a.lua',
		'here/new/macos/a.lua': 'old/macos/a.lua',
		'here/new/linux/fresh/a.lua': 'old/lin/fresh/a.lua',
		'here/newer/a.lua': 'here/newer/a.lua',
		'a.md': 'there/a.md'
	};
	for (const [file, place] of Object.entries(places)) {
		assert.equal(basePath(file, now, then), place);
		const reversed = Object.fromEntries(Object.entries(now).reverse());
		assert.equal(basePath(file, reversed, then), place, 'in any order of the manifest');
	}
});

test('of two ids of one folder, the first says where it was', () => {
	const now = { one: 'here', two: 'here' };
	assert.equal(basePath('here/a.lua', now, { one: 'first', two: 'other' }), 'first/a.lua');
});

test('a runner is given its files below the driver, a kept test under its runner path', () => {
	assert.deepEqual(
		inDriver('linux', [
			`${LINUX}/tests/unit/a/test_a.lua`,
			`${rel('packages')}/features/tap-hold/tests/linux/unit/test_b.lua`
		]),
		['tests/unit/a/test_a.lua', 'tests/unit/tap_hold/test_b.lua']
	);
	assert.deepEqual(
		baseLuaPaths((file) => `<${file}>`, 'macos'),
		{ selector: `<${SELECTOR}>`, driverRoot: `<${APP_ROOT}/macos>` }
	);
});

/** A base folder with these files, whose manifest is this checkout's own. */
function baseFolder(t, files = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-base-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const all = { 'manifest/paths.json': JSON.stringify(manifest), ...files };
	for (const [name, text] of Object.entries(all)) {
		fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true });
		fs.writeFileSync(path.join(root, name), text);
	}
	return root;
}

/** The base runners over this folder, with what they kept and checked out. */
function baseline(t, root, options = {}) {
	const kept = new Map();
	const seen = { checkouts: 0, disposed: 0, opened: [], records: [], log: [] };
	t.mock.method(console, 'log', (line) => seen.log.push(line));
	t.mock.method(console, 'error', (line) => seen.log.push(line));
	t.mock.method(Verdict, 'watchTrackedFiles', (of) => () => [`changed in ${of}`]);
	t.mock.method(Verdict, 'createBaseWorktree', (repoRoot, baseRef) => {
		assert.deepEqual([repoRoot, baseRef], ['change', 'base']);
		seen.checkouts += 1;
		if (root === null) throw new Error('no room');
		return { root, dispose: () => (seen.disposed += 1) };
	});
	t.mock.method(Evidence, 'openBaseResults', (of) => {
		seen.opened.push(of);
		return {
			get: (gate, unit) => kept.get(`${gate}|${unit}`) ?? null,
			record: (gate, results) => {
				seen.records.push([gate, results]);
				for (const [unit, value] of Object.entries(results)) kept.set(`${gate}|${unit}`, value);
			}
		};
	});
	const context = baselineContext({
		root: 'change',
		baseRef: 'base',
		ids,
		driverOfGate: { linux: 'linux' },
		npmScriptOf: (gate) => (gate === 'ahk-suite' ? undefined : `test:${gate}`),
		runGateIn: () => assert.fail('no gate runs'),
		...options
	});
	return { context, seen, kept };
}

test('nothing is checked out until a red asks, once, and it goes with the run', (t) => {
	const { context, seen } = baseline(t, baseFolder(t));
	assert.deepEqual(context.changedFiles(), ['changed in change']);
	context.dispose();
	assert.deepEqual([seen.checkouts, seen.disposed, seen.opened.length], [0, 0, 0]);
	t.mock.method(WineGate, 'baseReport', (...args) => args);
	const root = context.wine('ahk-suite', 'suite', ['a.ahk'])[3];
	assert.deepEqual(context.wine('ahk-suite', 'suite', ['a.ahk']), [
		'ahk-suite',
		'suite',
		['a.ahk'],
		root,
		path.join(root, APP_ROOT, 'windows', 'tests')
	]);
	assert.equal(seen.checkouts, 1);
	assert.match(seen.log[0], /^verify-change: checking base out to re-run the red results/);
	context.dispose();
	context.dispose();
	assert.equal(seen.disposed, 1);
});

test('a base that cannot be checked out excuses nothing and is asked once', async (t) => {
	const { context, seen } = baseline(t, null);
	assert.equal(context.wine('ahk-suite', 'suite', []), null);
	assert.deepEqual(context.js(['a']), {});
	assert.deepEqual(context.gate('format', {}, ['a.js']), []);
	assert.deepEqual(await context.lua('linux', [{ files: ['a'], names: ['one'] }]), [
		{ red: [], unknown: true }
	]);
	assert.equal(seen.checkouts, 1);
	assert.ok(
		seen.log.includes('verify-change: the base cannot be checked out (no room); its reds block.')
	);
	assert.deepEqual(seen.records, [], 'nothing is known of it');
	assert.deepEqual(seen.opened, [{ root: 'change', base: 'base' }]);
	context.dispose();
	assert.equal(seen.disposed, 0);
});

const TOOLS = rel('tools.test');
const INVENTORY = `module.exports = { loadInventory: (root) => ({
	checks: require('node:path').resolve(root) === require('node:path').resolve(__dirname, ${JSON.stringify('../'.repeat(TOOLS.split('/').length + 1))})
		? ['red', 'silent', 'green'].map((id) => ({ id })) : []
}) };`;

/** What the suite of the base leaves: `red` and `silent` are red, `red` says why. */
function suiteOfBase(asked) {
	return (args, options) => {
		asked.push([args, options]);
		const run = path.join(options.env.RUNNER_TEMP, 'run');
		const capture = path.join(run, 'failures', 'red');
		fs.mkdirSync(capture, { recursive: true });
		const row = (id, status) => JSON.stringify({ type: 'result', check_id: id, status });
		fs.writeFileSync(
			path.join(run, 'timings.ndjson'),
			[row('red', 'FAIL'), row('silent', 'FAIL'), row('green', 'PASS')].join('\n')
		);
		fs.writeFileSync(path.join(capture, 'stdout.txt'), `in ${options.cwd}/a.cjs`);
		fs.writeFileSync(path.join(capture, 'stderr.txt'), '');
		const receipt = { check_id: 'red', exit_code: 1, signal: null, error_code: null };
		fs.writeFileSync(path.join(capture, 'receipt.json'), JSON.stringify(receipt));
		return { status: 1 };
	};
}

test('a check red on the base is known with what it says there; one it lacks is not', (t) => {
	const root = baseFolder(t, { [`${TOOLS}/lib/js-feature-inventory.cjs`]: INVENTORY });
	const { context, seen } = baseline(t, root);
	const asked = [];
	suite = suiteOfBase(asked);
	t.after(() => (suite = null));
	const saved = process.env.GIT_DIR;
	process.env.GIT_DIR = 'elsewhere';
	try {
		assert.deepEqual(context.js(['red', 'new', 'silent', 'green']), {
			red: ['exit code 1', 'in <checkout>/a.cjs'],
			silent: ['no output']
		});
	} finally {
		if (saved === undefined) delete process.env.GIT_DIR;
		else process.env.GIT_DIR = saved;
	}
	const [[args, options]] = asked;
	assert.deepEqual(args, [path.join(root, TOOLS, 'run-js-suite.cjs'), '--checks=red,silent,green']);
	assert.deepEqual([options.cwd, options.stdio], [root, 'inherit']);
	assert.equal(Object.hasOwn(options.env, 'GIT_DIR'), false);
	assert.match(path.basename(options.env.RUNNER_TEMP), /^verify-change-base-js-/);
	assert.equal(options.env.PATH ?? options.env.Path, process.env.PATH ?? process.env.Path);
	fs.rmSync(options.env.RUNNER_TEMP, { recursive: true });
	assert.deepEqual(seen.records, [
		['js-output', { red: ['exit code 1', 'in <checkout>/a.cjs'], silent: ['no output'], green: [] }]
	]);
	assert.deepEqual(Object.keys(context.js(['red', 'green'])), ['red']);
	assert.equal(asked.length, 1, 'what is kept is not run again');
	assert.deepEqual(context.js(['new']), {});
	assert.equal(asked.length, 1, 'a check the base lacks starts nothing');
});

test('one red alone is asked, and what is kept needs no base', async (t) => {
	const root = baseFolder(t, { [`${TOOLS}/lib/js-feature-inventory.cjs`]: INVENTORY });
	const { context, seen } = baseline(t, root);
	const asked = [];
	suite = suiteOfBase(asked);
	t.after(() => (suite = null));
	assert.deepEqual(context.js(['silent']), { silent: ['no output'] });
	assert.deepEqual(asked[0][0].slice(1), ['--checks=silent']);
	fs.rmSync(asked[0][1].env.RUNNER_TEMP, { recursive: true });
	t.mock.restoreAll();
	const again = baseline(t, root);
	again.kept.set('js-output|silent', ['no output']);
	again.kept.set('linux|a.lua\none', 'red');
	assert.deepEqual(again.context.js(['silent']), { silent: ['no output'] });
	assert.deepEqual(await again.context.lua('linux', [{ files: ['a.lua'], names: ['one'] }]), [
		{ red: ['one'], unknown: false }
	]);
	assert.deepEqual([seen.checkouts, again.seen.checkouts], [1, 0]);
});

/** The Lua suite of the base: each list answers with this status and output. */
function luaOfBase(answers, asked) {
	return async (options) => {
		asked.push(options);
		return {
			shards: options.lists.map((files, index) => ({ files, output: '', ...answers[index] }))
		};
	};
}
const test_ = (name) => `${LINUX}/tests/unit/x/test_${name}.lua`;
const luaBase = (t, ...names) =>
	baseFolder(t, Object.fromEntries([SELECTOR, ...names.map(test_)].map((file) => [file, ''])));

test('a Lua test is asked after the files before it, and known red by its name', async (t) => {
	const root = luaBase(t, 'a', 'b');
	const { context, seen } = baseline(t, root);
	const asked = [];
	shards = luaOfBase([{ status: 1 }, { status: 0 }], asked);
	const questions = [
		{ files: [test_('b')], names: [Lua.UNNAMED, 'other'] },
		{ files: [test_('a'), test_('b')], names: [Lua.UNNAMED] },
		{ files: [test_('new')], names: ['one'] },
		{ files: [test_('new'), test_('a')], names: ['one'] }
	];
	assert.deepEqual(await context.lua('linux', questions), [
		{ red: [Lua.UNNAMED], unknown: false },
		{ red: [], unknown: false },
		{ red: [], unknown: true },
		{ red: [], unknown: true }
	]);
	const { jobs, ...run } = asked[0];
	assert.ok(jobs >= 1);
	assert.deepEqual(run, {
		driver: 'linux',
		driverRoot: path.join(root, LINUX),
		lists: [['tests/unit/x/test_b.lua'], ['tests/unit/x/test_a.lua', 'tests/unit/x/test_b.lua']],
		receipt: false
	});
	const unit = (...parts) => parts.join('\n');
	assert.deepEqual(seen.records, [
		['linux', { [unit(test_('b'), Lua.UNNAMED)]: 'red', [unit(test_('b'), 'other')]: 'green' }],
		['linux', { [unit(test_('a'), test_('b'), Lua.UNNAMED)]: 'green' }]
	]);
	await context.lua('linux', questions.slice(0, 2));
	assert.equal(asked.length, 1, 'what is kept is not run again');
});

test('a Lua run that died, or a shard red without naming the file, excuses nothing', async (t) => {
	const { context } = baseline(t, luaBase(t, 'a', 'b'));
	const named = '  FAIL tests.unit.x.test_a — one\n  FAIL tests.unit.x.test_a — two';
	shards = luaOfBase([{ status: null }, { status: 1 }, { status: 1, output: named }], []);
	assert.deepEqual(
		await context.lua('linux', [
			{ files: [test_('a')], names: ['one'] },
			{ files: [test_('a'), test_('b')], names: ['one', Lua.UNNAMED] },
			{ files: [test_('b'), test_('a')], names: ['three', 'one'] }
		]),
		[
			{ red: [], unknown: true },
			{ red: [], unknown: false },
			{ red: ['one'], unknown: false }
		]
	);
});

test('a base without a file selector or an interpreter says nothing', async (t) => {
	const old = baseline(t, baseFolder(t, { [test_('a')]: '' }));
	shards = () => assert.fail('nothing runs');
	const question = [{ files: [test_('a')], names: ['one'] }];
	assert.deepEqual(await old.context.lua('linux', question), [{ red: [], unknown: true }]);
	t.mock.restoreAll();
	const { context, seen } = baseline(t, luaBase(t, 'a'));
	shards = async () => ({ skipped: 'no LuaJIT' });
	assert.deepEqual(await context.lua('linux', question), [{ red: [], unknown: true }]);
	assert.deepEqual(seen.records, []);
});

const FRAMEWORK = `${APP_ROOT}/windows/tests/test_framework.ahk`;
const PACKAGE = JSON.stringify({ scripts: { 'test:format': 'x' } });

test('a failure of a whole gate is known when the base names it too', (t) => {
	const runs = [];
	const { context, seen } = baseline(t, baseFolder(t, { 'package.json': PACKAGE }), {
		runGateIn: (...args) => {
			runs.push(args);
			return { names: ['a.js', 'old.js'], hidden: null };
		}
	});
	const info = { changedOnly: true };
	assert.deepEqual(context.gate('format', info, ['a.js', 'b.js']), ['a.js']);
	assert.deepEqual(runs[0].slice(1), ['format', info]);
	const { WHOLE } = Evidence;
	assert.deepEqual(seen.records, [
		['format', { [`${WHOLE}\na.js`]: 'red', [`${WHOLE}\nb.js`]: 'green' }]
	]);
	assert.deepEqual(context.gate('format', info, ['b.js', 'a.js']), ['a.js']);
	assert.equal(runs.length, 1);
});

test('a base run that hid something proves no failure absent, one that failed to run nothing', (t) => {
	const runs = [{ names: ['a.js'], hidden: 'cut short' }, null, { names: ['b.js'], hidden: null }];
	const { context, seen } = baseline(t, baseFolder(t, { 'package.json': PACKAGE }), {
		runGateIn: () => runs.shift()
	});
	assert.deepEqual(context.gate('format', {}, ['a.js', 'b.js']), ['a.js']);
	assert.equal(seen.records.length, 1);
	assert.deepEqual(Object.values(seen.records[0][1]), ['red'], 'b.js stays unknown');
	assert.deepEqual(context.gate('format', {}, ['b.js']), []);
	assert.deepEqual(context.gate('format', {}, ['b.js']), ['b.js']);
});

test('a hidden base run that shares no failure keeps nothing', (t) => {
	const { context, seen } = baseline(t, baseFolder(t, { 'package.json': PACKAGE }), {
		runGateIn: () => ({ names: ['other.js'], hidden: 'cut short' })
	});
	assert.deepEqual(context.gate('format', {}, ['a.js']), []);
	assert.deepEqual(seen.records, []);
});

test('a gate the base does not have is not run there', (t) => {
	for (const text of ['{}', '{"scripts":{"other":"x"}}']) {
		const { context } = baseline(t, baseFolder(t, { 'package.json': text }));
		assert.deepEqual(context.gate('format', {}, ['a']), []);
		t.mock.restoreAll();
	}
	const listed = { files: [`${APP_ROOT}/windows/tests/unit/test_a.ahk`] };
	const complete = { [listed.files[0]]: '', [FRAMEWORK]: 'x _AHK_FILES_LIST x' };
	for (const absent of [
		{ [FRAMEWORK]: complete[FRAMEWORK] },
		{ [listed.files[0]]: '' },
		{ ...complete, [FRAMEWORK]: 'an older runner' }
	]) {
		const { context } = baseline(t, baseFolder(t, absent));
		assert.deepEqual(context.gate('ahk-suite', listed, ['a']), []);
		t.mock.restoreAll();
	}
	const run = { runGateIn: () => ({ names: ['a'], hidden: null }) };
	const whole = baseline(t, baseFolder(t, complete), run);
	assert.deepEqual(whole.context.gate('ahk-suite', listed, ['a']), ['a']);
	assert.deepEqual(Object.keys(whole.seen.records[0][1]), [`${listed.files[0]}\na`]);
});

test('the base is read through its own manifest', (t) => {
	const moved = structuredClone(manifest);
	const [id] = Object.entries(resolveIds(manifest)).find(([, at]) => at === LINUX) ?? [];
	assert.ok(id, 'the Linux driver has a path id');
	(Object.hasOwn(moved.anchors, id) ? moved.anchors : moved.roots)[id] = 'old_linux';
	const root = baseFolder(t, {
		'manifest/paths.json': JSON.stringify(moved),
		[SELECTOR]: '',
		'old_linux/tests/unit/x/test_a.lua': ''
	});
	const { context } = baseline(t, root);
	const asked = [];
	shards = luaOfBase([{ status: 1 }], asked);
	return context.lua('linux', [{ files: [test_('a')], names: [Lua.UNNAMED] }]).then(([answer]) => {
		assert.deepEqual(answer, { red: [Lua.UNNAMED], unknown: false });
		assert.equal(asked[0].driverRoot, path.join(root, 'old_linux'));
	});
});
