// tools/coverage/lua/record.cjs

/**
 * ==============================================================================
 * MODULE: Lua Coverage Recording
 * DESCRIPTION:
 * Runs the macOS and Linux Lua suites under the line hook and gathers which
 * lines and functions of the sources they ran.
 *
 * FEATURES & RATIONALE:
 * 1. The suites run as they do everywhere else, in shards: the hook comes from
 *    the environment, and the Lua processes a test starts write their own rows.
 * 2. The end-to-end corpora count too, and so do the JS checks that start the
 *    shipped Lua themselves: CI runs them on the same commit.
 * 3. A red file is reported, never hidden: what it did not reach stays unrun.
 * ==============================================================================
 */

'use strict';

const { spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { trackedUnder } = require('../../lib/drivers/driver-files.cjs');
const { runnerPath } = require('../../lib/drivers/driver-tests.cjs');
const { REPO_ROOT, rel } = require('../../lib/repo-paths.cjs');
const { DRIVERS } = require('./sources.cjs');
const { isRunnableTest } = require('../../test/lib/change-features.cjs');
const { hostJobs } = require('../../test/lib/job-slots.cjs');
const { loadInventory } = require('../../test/lib/js-feature-inventory.cjs');
const { luaRuntime, runLuaShards } = require('../../test/lib/lua-shards.cjs');

const HOOK = path.join(__dirname, 'line_hook.lua');
const HOOK_SOURCE = path.join(__dirname, 'line_hook.c');
const ROOTS = { macos: rel('ergoptia.macos'), linux: rel('ergoptia.linux') };
const END_TO_END = 'tests/e2e/run_e2e.lua';
// Not run here: it counts what LuaJIT compiles, and the hook turns the compiler off.
const ABOUT_THE_COMPILER = 'tests/unit/core/lifecycle/test_boot_trace_cache.lua';
// The checks that run Lua the driver suites do not, by the id of their suite entry.
const CHECKS = ['word-context', 'word-engine-host', 'js-0046'];
// A shard is ten seconds of tests; the hook slows them, a hang must still end.
const SHARD_LIMIT_SECONDS = 900;

/** Builds the native hook of each interpreter in a folder. */
function buildHooks(folder) {
	for (const [name, flags] of [
		['lua54', ['-DHOOK_LUA54']],
		['luajit', []]
	]) {
		// The library stays loaded: Lua 5.4 unloads its libraries while its last finalizers run.
		const args = ['-O2', '-shared', '-fPIC', '-Wl,-z,nodelete', ...flags];
		const built = spawnSync('cc', [...args, '-o', path.join(folder, `${name}.so`), HOOK_SOURCE], {
			encoding: 'utf8'
		});
		if (built.error) throw new Error(`the C compiler could not start: ${built.error.message}`);
		if (built.status !== 0) throw new Error(`the ${name} hook does not build: ${built.stderr}`);
	}
}

/** Every test file of a driver, named as its runner names it. */
function testFiles(driver) {
	const prefix = `${ROOTS[driver]}/`;
	return trackedUnder([prefix])
		.filter((file) => isRunnableTest(file, driver))
		.map((file) => runnerPath(file).slice(prefix.length))
		.filter((file) => file !== ABOUT_THE_COMPILER)
		.sort();
}

/**
 * Reads the rows the hook left in a folder.
 * @param {string} folder Where the processes wrote.
 * @param {string} [root] The tree whose files are kept.
 * @returns {Record<string, Map<string, {lines: Set<number>, functions: Set<number>}>>} By the
 *   driver whose interpreter ran, then by repository path.
 */
function readRows(folder, root = REPO_ROOT) {
	const ran = Object.fromEntries(DRIVERS.map((driver) => [driver, new Map()]));
	const add = (set, list) => {
		if (list) for (const value of list.split(',')) set.add(Number(value));
	};
	for (const name of fs.readdirSync(folder)) {
		const [head, ...rows] = fs.readFileSync(path.join(folder, name), 'utf8').split('\n');
		const [interpreter, startedIn] = head.split('\t');
		const files = ran[DRIVERS.find((driver) => luaRuntime(driver).command === interpreter)];
		for (const row of rows.filter(Boolean)) {
			const [source, lines, functions] = row.split('\t');
			const file = path.relative(root, path.resolve(startedIn, source));
			if (file.startsWith('..')) continue;
			if (!files.has(file)) files.set(file, { lines: new Set(), functions: new Set() });
			add(files.get(file).lines, lines);
			add(files.get(file).functions, functions);
		}
	}
	return ran;
}

/**
 * The environment that makes every Lua process write its rows.
 * @param {string} folder Where they write.
 * @param {string} build Where buildHooks() built.
 */
function hookEnvironment(folder, build) {
	return {
		...process.env,
		ERGOPTI_LUA_COVERAGE: folder,
		ERGOPTI_LUA_COVERAGE_BUILD: build,
		ERGOPTI_LUA_COVERAGE_HOOK: HOOK,
		LUA_INIT: `@${HOOK}`
	};
}

/** The suite entries of the JS checks that run shipped Lua (see CHECKS). */
function chosenChecks() {
	const entries = loadInventory(REPO_ROOT).checks.filter(({ id }) => CHECKS.includes(id));
	const missing = CHECKS.filter((id) => !entries.some((entry) => entry.id === id));
	if (missing.length > 0) throw new Error(`no suite holds the check ${missing.join(', ')}`);
	return entries.map(({ name, cmd, args }) => ({ name, cmd, args, cwd: REPO_ROOT }));
}

/** Runs one program to its end. @returns {Promise<{name: string, status: number, output: string}>} */
function runProgram({ name, cmd, args, cwd }, env) {
	return new Promise((resolve, reject) => {
		const child = spawn(cmd, args, { cwd, env, stdio: ['ignore', 'pipe', 'pipe'] });
		const output = [];
		for (const stream of [child.stdout, child.stderr])
			stream.on('data', (chunk) => output.push(chunk));
		child.on('error', reject);
		child.on('close', (status) =>
			resolve({ name, status, output: Buffer.concat(output).toString('utf8') })
		);
	});
}

/** Runs programs, a few at once. */
async function runPrograms(programs, env, jobs, onEnd) {
	const waiting = [...programs];
	const lane = async () => {
		while (waiting.length > 0) onEnd(await runProgram(waiting.shift(), env));
	};
	await Promise.all(Array.from({ length: jobs }, lane));
}

/**
 * Runs tests under the hook.
 * @param {object} [options]
 * @param {string} [options.driver] macos or linux; both when absent.
 * @param {string[]} [options.files] Test files relative to the driver; every test of the drivers,
 *   the end-to-end corpora and the JS checks when absent.
 * @param {number} [options.jobs] Processes at once.
 * @returns {Promise<{ran: ReturnType<typeof readRows>, red: string[], logs: string[]}>}
 */
async function record({ driver, files, jobs = hostJobs() } = {}) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lua-coverage-'));
	const build = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lua-hooks-'));
	const drivers = driver ? [driver] : DRIVERS;
	const rootOf = (name) => path.join(REPO_ROOT, ROOTS[name]);
	const red = [];
	const logs = [];
	try {
		buildHooks(build);
		const env = hookEnvironment(folder, build);
		for (const name of drivers) {
			const chosen = files || testFiles(name);
			let done = 0;
			await runLuaShards({
				driver: name,
				driverRoot: rootOf(name),
				files: chosen,
				jobs,
				host: { env, wrap: [], limitSeconds: SHARD_LIMIT_SECONDS },
				onShard(shard) {
					done += shard.files.length;
					red.push(...shard.red.map((file) => `${name} ${file}`));
					if (shard.red.length > 0) logs.push(shard.output);
					console.log(`[${name}] ${done}/${chosen.length} files, ${red.length} red`);
				}
			});
		}
		if (!files) {
			const corpora = drivers.map((name) => ({
				name: `${name} ${END_TO_END}`,
				cmd: luaRuntime(name).command,
				args: [END_TO_END],
				cwd: rootOf(name)
			}));
			await runPrograms([...corpora, ...chosenChecks()], env, jobs, ({ name, status, output }) => {
				console.log(`[${status === 0 ? 'ok' : 'red'}] ${name}`);
				if (status === 0) return;
				red.push(name);
				logs.push(output);
			});
		}
		return { ran: readRows(folder), red, logs };
	} finally {
		for (const made of [folder, build]) fs.rmSync(made, { recursive: true, force: true });
	}
}

module.exports = { buildHooks, hookEnvironment, readRows, record, testFiles };
