// tools/test/test-lua-shards.cjs

/**
 * ==============================================================================
 * MODULE: Lua Shards Self-Test
 * DESCRIPTION:
 * Proves that cutting a Lua suite into runner processes loses no file and no
 * red: every listed file runs once, each planted red is named, and a shard that
 * dies, runs fewer files or fails outside any file has all of its files red.
 *
 * ROOT CAUSE ENCODED:
 * A driver suite ran as one process, which used one core for up to an hour and
 * slowed down as it went; one red then re-ran every file, on both sides.
 *
 * ISOLATION:
 * The runner processes execute a small stand-in driver from a temporary folder,
 * with the real file selection and red-module receipt of the shared Lua tree.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');
const {
	UNNAMED,
	failuresOfLog,
	luaRuntime,
	openedByFile,
	planShards,
	redFiles,
	redNames,
	runLuaShards,
	suiteOrder,
	linuxManifest
} = require('./lib/lua-shards.cjs');
const { MARK, library } = require('../optitest/src/opened_files.cjs');
const { expectedSeconds } = require('./lib/unit-durations.cjs');
const { APP_ROOT } = require('./lib/change-features.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');

const SHARED = path.join(REPO_ROOT, APP_ROOT, 'common').replaceAll('\\', '/');

// ==================================================
// ==================================================
// ======= 1/ Planning and receipts =================
// ==================================================
// ==================================================

const files = Array.from({ length: 500 }, (_, index) => `tests/unit/test_${index}.lua`);
for (const driver of ['macos', 'linux']) {
	const shards = planShards(driver, files);
	assert.deepEqual(
		shards.flatMap((shard) => shard.files),
		files,
		`the ${driver} shards hold every file once, in suite order`
	);
	assert.ok(shards.length > 1, 'a long suite is cut');
	assert.ok(shards.every((shard) => shard.files.length > 0));
	assert.ok(expectedSeconds(driver, 'tests.unit.unlisted') > 0);
}

// The Linux runner follows its manifest whatever the list says: a shard replayed
// on the base must name the same earlier files.
const LINUX = path.join(REPO_ROOT, APP_ROOT, 'linux');
const manifest = linuxManifest(LINUX).map((name) => `${name.replaceAll('.', '/')}.lua`);
assert.ok(
	manifest.some((file) => file.startsWith('tests/meta/')) && manifest[0].startsWith('tests/unit/')
);
assert.ok(manifest.length > 1000, 'the Linux manifest lists the suite');
assert.notDeepEqual(manifest, [...manifest].sort(), 'its order is its own');
assert.deepEqual(suiteOrder('linux', LINUX, [...manifest].sort()), manifest);
assert.deepEqual(suiteOrder('macos', '/unread', ['b', 'a', 'c']), ['a', 'b', 'c']);

const pair = ['tests/a.lua', 'tests/b.lua'];
assert.deepEqual(redFiles(pair, 0, 'modules 2\ncomplete\n'), []);
assert.deepEqual(redFiles(pair, 1, 'modules 2\nred tests.b\ncomplete\n'), ['tests/b.lua']);
for (const [why, status, receipt] of [
	['no receipt', 0, null],
	['a receipt cut short', 1, 'modules 2\nred tests.b\n'],
	['fewer modules than listed', 0, 'modules 1\ncomplete\n'],
	['a red status that names no file', 1, 'modules 2\ncomplete\n'],
	['a green status that names a red file', 0, 'modules 2\nred tests.b\ncomplete\n'],
	['a red module outside the shard', 1, 'modules 2\nred tests.b\nred tests.c\ncomplete\n']
])
	assert.deepEqual(redFiles(pair, status, receipt), pair, `${why} leaves the whole shard red`);

const failures = failuresOfLog(
	[
		'# lua_timing {"kind":"case","module":"tests.a","name":"fine","status":"pass"}',
		'# lua_timing {"kind":"case","module":"tests.b","name":"first","status":"fail"}',
		'# lua_timing {"kind":"case","module":"tests.b","name":"second","status":"fail"}',
		'# lua_timing {"kind":"case","module":"tests.b","name":"first","status":"fail"}',
		'# lua_timing {"kind":"module","module":"","name":"tests.d","status":"fail"}',
		'  FAIL tests.c — left table: 0x55d0c8 behind',
		'  FAIL a case name — its text'
	].join('\n')
);
assert.deepEqual(
	Object.fromEntries(failures),
	{
		'tests.b': ['first', 'second'],
		'tests.d': ['tests.d'],
		'tests.c': ['left table: 0x behind']
	},
	'a log names each failed case, load and end-of-module check of its red modules'
);
assert.deepEqual(redNames('tests/b.lua', failures), ['first', 'second']);
assert.deepEqual(redNames('tests/e.lua', failures), [UNNAMED], 'a death still has a name');

const journal = (...lines) => openedByFile(lines.join('\n'), pair, '/repo');
assert.deepEqual(
	journal('R 1 /repo/run.lua', 'M 1 tests.a', 'R 1 /repo/x/one', 'M 1 tests.b', 'R 1 /repo'),
	{ 'tests/a.lua': ['run.lua', 'x/one'], 'tests/b.lua': ['run.lua', ''] },
	'a file has what its runner opened before the first, and its own'
);
for (const [why, line] of [
	['reads the history', 'R 1 /repo/.git/HEAD'],
	['reads the history a worktree shares', 'R 1 /elsewhere/.git/refs/heads/dev'],
	['starts a program nothing follows', '? 1 static /bin/busybox']
])
	assert.deepEqual(
		journal('M 1 tests.a', line, 'M 1 tests.b', 'R 1 /repo/.gitignore'),
		{ 'tests/b.lua': ['.gitignore'] },
		`what a file opened is not known when it ${why}`
	);
assert.deepEqual(journal('R 1 /repo/run.lua', 'M 1 tests.a'), { 'tests/a.lua': ['run.lua'] });

assert.ok(
	fs
		.readFileSync(path.join(SHARED, 'tests/lua/core/runner_files.lua'), 'utf8')
		.includes(`local MARK = "${MARK}"`),
	'the runners and the library name one mark'
);

// ==================================================
// ==================================================
// ======= 2/ Real runner processes =================
// ==================================================
// ==================================================

const READ_BY_ONE = 'core/text/engine/table_util.lua';
// The stand-in suite: a file's name says how it ends.
const STAND_IN = `
package.path = "${SHARED}/?.lua;" .. package.path
local Files, RedFile = require("tests.lua.core.runner_files"), require("tests.lua.core.runner_red_file")
local list, red_file
for _, argument in ipairs(arg) do
	list = argument:match("^%-%-files=(.+)$") or list
	red_file = argument:match("^%-%-red%-file=(.+)$") or red_file
end
local inventory = {}
for line in io.lines("inventory.txt") do inventory[#inventory + 1] = line end
local results, unowned = { failed = 0, failures = {} }, false
local selected = Files.select(inventory, list)
for _, name in ipairs(selected) do
	Files.begin(name)
	if name:find("reads") then io.open("${SHARED}/${READ_BY_ONE}"):close() end
	local log = assert(io.open("ran.log", "a"))
	log:write(name .. "\\n")
	log:close()
	print("TEMPORARY=" .. tostring(os.getenv("TMPDIR")))
	if name:find("dies") then os.exit(9) end
	if name:find("hangs") then os.execute("sleep 60") end
	if name:find("escapes") then unowned = true end
	if name:find("red") then
		results.failed = results.failed + 1
		results.failures[#results.failures + 1] = { name = "a case", err = "planted", module = name }
	end
end
RedFile.publish(red_file, #selected, results, unowned)
os.exit((results.failed > 0 or unowned) and 1 or 0)
`;

/** Runs lists of the stand-in suite; returns the red files, those that ran and the logs. */
async function standIn(work, lists, { host = null, isObserved = false } = {}) {
	const log = path.join(work, 'ran.log');
	fs.rmSync(log, { force: true });
	fs.writeFileSync(
		path.join(work, 'inventory.txt'),
		lists
			.flat()
			.map((file) => `${file.replace(/\.lua$/, '').replaceAll('/', '.')}\n`)
			.join('')
	);
	const { shards } = await runLuaShards({
		driver: 'macos',
		driverRoot: work,
		lists,
		jobs: 3,
		host,
		isObserved
	});
	return {
		opened: Object.assign({}, ...shards.map((shard) => shard.opened)),
		output: shards.map((shard) => shard.output).join(''),
		red: shards.flatMap((shard) => shard.red).sort(),
		ran: fs.readFileSync(log, 'utf8').trim().split('\n').sort()
	};
}

async function realProcesses() {
	const runtime = luaRuntime('macos');
	if (runtime.skipped) {
		reportNotExecuted('sharded runner processes', runtime.skipped);
		return;
	}
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lua-shards-'));
	try {
		fs.mkdirSync(path.join(work, 'tests'));
		fs.writeFileSync(path.join(work, 'tests', 'run.lua'), STAND_IN);
		const unit = (name) => `tests/unit/test_${name}.lua`;
		const mixed = await standIn(work, [
			[unit('a'), unit('red_b'), unit('c')],
			[unit('d'), unit('dies_e'), unit('f')],
			[unit('g'), unit('red_h'), unit('escapes_i')],
			[unit('j'), unit('k')]
		]);
		assert.deepEqual(
			mixed.red,
			[
				unit('red_b'),
				...['d', 'dies_e', 'f'].map(unit),
				...['g', 'red_h', 'escapes_i'].map(unit)
			].sort(),
			'the red file, every file of the dead shard and of the shard red outside a file'
		);
		assert.deepEqual(
			mixed.ran,
			['a', 'c', 'd', 'dies_e', 'escapes_i', 'g', 'j', 'k', 'red_b', 'red_h']
				.map((name) => `tests.unit.test_${name}`)
				.sort(),
			'every listed file runs once, except those after a death'
		);
		const green = await standIn(work, [[unit('a')], [unit('b'), unit('c')]]);
		assert.deepEqual(green.red, [], 'a green suite has no red file');
		// The window switch tests looked in /tmp and were red in the containers of CI alone.
		const temporary = [...green.output.matchAll(/TEMPORARY=(.+)/g)].map((match) => match[1]);
		assert.equal(new Set(temporary).size, 2, `each shard has its own folder: ${temporary}`);
		for (const folder of temporary) {
			assert.notEqual(path.resolve(folder), os.tmpdir());
			assert.equal(fs.existsSync(folder), false, 'and it goes with the shard');
		}
		assert.deepEqual(green.opened, {}, 'nothing is observed unless asked');
		const seen = await standIn(work, [[unit('a'), unit('reads_b')]], { isObserved: true });
		const shared = (file) => `${APP_ROOT}/common/${file}`;
		const runner = ['files', 'red_file'].map((name) => shared(`tests/lua/core/runner_${name}.lua`));
		assert.deepEqual(
			seen.opened,
			library() === null
				? {}
				: { [unit('a')]: runner, [unit('reads_b')]: [...runner, shared(READ_BY_ONE)] },
			'a file has what it opened, where the host can tell'
		);
		// A stress run, on Linux alone, gives each shard a limit: one hung there for five
		// hours (2026-12-25), and the run of CI it belongs to with it.
		if (process.platform === 'linux') {
			const host = { env: process.env, wrap: [], limitSeconds: 1 };
			const hung = await standIn(work, [[unit('a')], [unit('b'), unit('hangs_c')]], { host });
			assert.deepEqual(hung.red, [unit('b'), unit('hangs_c')], 'the shard that hangs is red');
			assert.match(hung.output, /The shard hung: stopped after 1 s\./, 'and says why');
		}
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
	await assert.rejects(
		runLuaShards({ driver: 'macos', driverRoot: os.tmpdir(), files: [], jobs: 1 }),
		/No macos test file/,
		'an empty suite is refused, never green'
	);
}

realProcesses().then(
	() => console.log('[OK] Lua shards: every file runs once and every red is named.'),
	(error) => {
		console.error(error);
		process.exitCode = 1;
	}
);
