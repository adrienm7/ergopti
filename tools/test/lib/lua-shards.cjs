// tools/test/lib/lua-shards.cjs

/**
 * ==============================================================================
 * MODULE: Lua Suite Shards
 * DESCRIPTION:
 * Runs the listed test files of a Lua driver suite as several runner processes
 * and says which files are red.
 *
 * FEATURES & RATIONALE:
 * 1. One process per suite left cores idle and slowed down as it went: every
 *    file reloads the driver beside everything the earlier files left loaded.
 *    A runner starts in under half a second, so short shards cost nothing.
 * 2. Shards are contiguous pieces of the suite's own order, cut to even
 *    expected durations (unit-durations.json) and started longest first. Each
 *    runner process isolates its own scratch home.
 * 3. Every listed file must be accounted for: a shard passes only when its
 *    receipt (runner_red_file.lua) names as many modules as it was given. A
 *    red shard without a receipt has every one of its files red.
 * 4. When asked, a shard also says which files each test file opened, for a later
 *    commit to know what it depends on (opened_files.cjs).
 * 5. On Windows both suites run in WSL, which owns the POSIX layer they need.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync, spawn, spawnSync } = require('node:child_process');
const { findRuntime } = require('../run-linux-lua.cjs');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');
const { isolatedGitEnvironment } = require('../../optitest/src/git_environment.cjs');
const {
	library,
	observedEnvironment,
	readJournal
} = require('../../optitest/src/opened_files.cjs');
const { runPool } = require('./job-slots.cjs');
const { expectedSeconds } = require('./unit-durations.cjs');

// The Lua interpreter each driver's suite runs under: Linux CI runs LuaJIT,
// macOS CI runs Lua 5.4, which a POSIX host has as `lua` (host-toolchain.cjs).
const WSL_LUA = { macos: 'lua5.4', linux: 'luajit' };
// The suites probe commands with `command -v`; WSL appends every Windows PATH
// entry, and each probe then searches them through the slow Windows file
// bridge. The Linux system PATH alone is what a Linux host gives them.
const WSL_LINUX_PATH = '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin';
// A broken WSL startup must not hold the push for minutes.
const WSL_PROBE_TIMEOUT_MS = 60000;
// A shard this long repays its start-up many times over.
const SHARD_SECONDS = 10;
const RUNNER = 'tests/run.lua';
// A shard that hangs must end by itself: on 2026-12-25 one held a stress run, and the
// whole run of CI with it, for five hours, and its log named nothing.
const LIMIT_KILL_AFTER_SECONDS = 30;
// What `timeout` exits with when it ended the command.
const TIMED_OUT = 124;
// The machine-readable rows of a runner's output (runner_timing.lua).
const TIMING_PREFIX = '# lua_timing ';

/** The module name the runners print for a test file relative to the driver. */
function moduleOf(file) {
	return file.replace(/\.lua$/, '').replaceAll('/', '.');
}

/**
 * Checks that the suite's interpreter answers on this host.
 * @param {string} driver macos or linux.
 * @returns {{command: string, wsl: boolean}|{skipped: string}} The interpreter.
 */
function luaRuntime(driver) {
	if (process.platform !== 'win32')
		return { command: driver === 'macos' ? 'lua' : findRuntime() || 'luajit', wsl: false };
	const runtime = WSL_LUA[driver];
	const probe = spawnSync('wsl.exe', ['--exec', runtime, '-v'], {
		encoding: 'utf8',
		timeout: WSL_PROBE_TIMEOUT_MS,
		windowsHide: true
	});
	if (!probe.error && probe.status === 0) return { command: runtime, wsl: true };
	return {
		skipped: `WSL with ${runtime} is unavailable (${probe.error ? probe.error.message : (probe.stderr || `exit ${probe.status}`).trim()}); the ${driver} tests of this change run in CI only`
	};
}

/** Translates a Windows path for a program inside WSL. */
function wslPath(file) {
	const converted = spawnSync('wsl.exe', ['--exec', 'wslpath', '-u', file], {
		encoding: 'utf8',
		timeout: WSL_PROBE_TIMEOUT_MS,
		windowsHide: true
	});
	if (converted.error || converted.status !== 0)
		throw new Error(`wslpath could not translate ${file}`);
	return converted.stdout.trim();
}

/**
 * Lists the modules of the Linux manifest, in its order: its own and those of
 * each list it joins.
 * @param {string} driverRoot Driver folder of the checkout under test.
 * @param {string} module The manifest or one of its lists.
 * @returns {string[]}
 */
function linuxManifest(driverRoot, module = 'tests.test_manifest') {
	const file = path.join(driverRoot, `${module.replaceAll('.', '/')}.lua`);
	const source = fs.readFileSync(file, 'utf8');
	const own = [...source.matchAll(/^\s*"(tests\.[^"]+)"/gm)].map((match) => match[1]);
	const joined = /\bipairs\(\{([^}]*)\}\)/.exec(source);
	if (!joined) return own;
	return [...joined[1].matchAll(/\brequire\("(tests\.[^"]+)"\)|\bMODULES\b/g)].flatMap((part) =>
		part[1] ? linuxManifest(driverRoot, part[1]) : own
	);
}

/**
 * Puts files in the order their runner executes them: the Linux runner follows
 * its manifest, the macOS runner the sorted paths.
 * @param {string} driver macos or linux.
 * @param {string} driverRoot Driver folder of the checkout under test.
 * @param {string[]} files Test files relative to the driver.
 * @returns {string[]}
 */
function suiteOrder(driver, driverRoot, files) {
	const sorted = [...files].sort();
	if (driver !== 'linux') return sorted;
	const place = new Map(linuxManifest(driverRoot).map((name, index) => [name, index]));
	// The runner refuses a file its manifest lacks; it goes last until then.
	const placeOf = (file) => place.get(moduleOf(file)) ?? place.size;
	return sorted.sort((a, b) => placeOf(a) - placeOf(b));
}

/**
 * Cuts a suite's files into contiguous shards of even expected duration.
 * @param {string} driver macos or linux.
 * @param {string[]} files Test files relative to the driver, in suite order.
 * @returns {{files: string[], seconds: number}[]}
 */
function planShards(driver, files) {
	const shards = [];
	let open = null;
	for (const file of files) {
		const seconds = expectedSeconds(driver, moduleOf(file));
		if (!open || open.seconds + seconds > SHARD_SECONDS)
			shards.push((open = { files: [], seconds: 0 }));
		open.files.push(file);
		open.seconds += seconds;
	}
	return shards;
}

/**
 * Reads the files a finished shard found red.
 * @param {string[]} files The shard's files.
 * @param {number|null} status Its exit status.
 * @param {string|null} receipt Its red-module receipt.
 * @returns {string[]} Red files; all of them when the receipt cannot tell.
 */
function redFiles(files, status, receipt) {
	const lines = (receipt || '').split('\n');
	if (lines.at(-1) !== '' || lines.at(-2) !== 'complete' || lines[0] !== `modules ${files.length}`)
		return [...files];
	const named = new Set(
		lines.filter((line) => line.startsWith('red ')).map((line) => line.slice('red '.length))
	);
	const red = files.filter((file) => named.has(moduleOf(file)));
	// A red run that names no module of its own list failed outside any of them.
	if (red.length !== named.size || (status === 0) !== (red.length === 0)) return [...files];
	return red;
}

// The name of a red its runner could not attribute to a test: a process that
// died, or an exit status no line of the log explains.
const UNNAMED = '(no test named)';

/**
 * Reads the failures a runner's output names. Every base prints them, one older
 * than the red-module receipt included.
 * @param {string} output Runner output.
 * @returns {Map<string, string[]>} Failed cases, loads and end-of-module checks per module.
 */
function failuresOfLog(output) {
	const failures = new Map();
	const add = (module, name) => {
		const names = failures.get(module) || [];
		if (!names.includes(name)) names.push(name);
		failures.set(module, names);
	};
	for (const line of output.split('\n')) {
		if (line.startsWith(TIMING_PREFIX)) {
			const row = JSON.parse(line.slice(TIMING_PREFIX.length));
			if (row.status !== 'pass') add(row.kind === 'module' ? row.name : row.module, row.name);
		} else {
			const failed = /^ {2}FAIL (tests\.\S+) — (.*)$/.exec(line);
			// A table prints another address in each process.
			if (failed) add(failed[1], failed[2].replace(/0x[0-9a-f]+/gi, '0x'));
		}
	}
	return failures;
}

/**
 * Names what is red in one file of a finished run.
 * @param {string} file Test file relative to the driver.
 * @param {Map<string, string[]>} failures failuresOfLog().
 * @returns {string[]} Never empty.
 */
function redNames(file, failures) {
	return failures.get(moduleOf(file)) || [UNNAMED];
}

/** What notes the files opened below a checkout and in its history; null where nothing can. */
function observerOf(root) {
	const file = library();
	if (!file) return null;
	const history = execFileSync('git', ['rev-parse', '--path-format=absolute', '--git-common-dir'], {
		cwd: root,
		env: isolatedGitEnvironment(),
		encoding: 'utf8',
		windowsHide: true
	}).trim();
	return { file, roots: [fs.realpathSync(root), fs.realpathSync(history)] };
}

/**
 * What each test file of an observed shard opened.
 * @param {string} journal Text of the journal.
 * @param {string[]} files The shard's files.
 * @param {string} root Real path of the checkout.
 * @returns {Record<string, string[]>} Paths of the checkout by file. A file is left out when
 *   its run cannot tell: it read the history, or started a program nothing follows.
 */
function openedByFile(journal, files, root) {
	const { shared, parts } = readJournal(journal);
	const opened = {};
	for (const file of files) {
		const part = parts.get(moduleOf(file));
		if (!part?.isWhole) continue;
		const inside = [...new Set([...shared, ...part.files])];
		const names = inside.map((name) => path.relative(root, name));
		// Below the Git folder, or in the one a worktree shares.
		if (names.some((name) => /^\.\.?(?:\/|$)|^\.git(?:\/|$)/.test(name) && name !== '')) continue;
		opened[file] = names;
	}
	return opened;
}

const LIST_FILE = 'files.txt';
const RED_FILE = 'red.txt';

/**
 * The command that runs the files listed in a shard's folder.
 * @param {{command: string, wsl: boolean}} runtime luaRuntime().
 * @param {string} driverRoot Driver folder of the checkout under test.
 * @param {string} folder The shard's own folder.
 * @param {object} options receipt, shuffle and host of runShard.
 * @returns {string[]} The program, then its arguments.
 */
function commandOf(runtime, driverRoot, folder, { receipt, shuffle, host }) {
	const seen = runtime.wsl ? wslPath(folder) : folder;
	const inside = (name) => (runtime.wsl ? `${seen}/${name}` : path.join(seen, name));
	const args = [RUNNER, `--files=${inside(LIST_FILE)}`];
	if (receipt) args.push(`--red-file=${inside(RED_FILE)}`);
	if (shuffle !== null) args.push(`--shuffle=${shuffle}`);
	return runtime.wsl
		? [
				'wsl.exe',
				...['--cd', driverRoot, '--exec', 'env', `PATH=${WSL_LINUX_PATH}`, runtime.command],
				...args
			]
		: [
				...(host?.wrap || []),
				// Inside the prefix, so that it may end what sudo started.
				...(host?.limitSeconds
					? ['timeout', `--kill-after=${LIMIT_KILL_AFTER_SECONDS}`, String(host.limitSeconds)]
					: []),
				runtime.command,
				...args
			];
}

/**
 * Runs one shard.
 * @param {object} options
 * @param {{command: string, wsl: boolean}} options.runtime luaRuntime().
 * @param {string} options.driverRoot Driver folder of the checkout under test.
 * @param {string[]} options.files Files relative to the driver.
 * @param {boolean} [options.receipt] Ask for the red-module receipt; a base
 *   older than the receipt answers with its exit status alone.
 * @param {number|null} [options.shuffle] Seed of the module order; null keeps the suite's.
 * @param {{env: object, wrap: string[], limitSeconds?: number}|null} [options.host]
 *   Conditions of a stress run, and how long a shard may take there (Linux only).
 * @param {{file: string, roots: string[]}|null} [options.observer] The library that notes
 *   what is opened, and the folders that count.
 * @returns {Promise<{files: string[], red: string[], opened: Record<string, string[]>, names: Record<string, string[]>, status: number|null, signal: string|null, output: string, seconds: number}>}
 *   names holds what is red in each red file.
 */
function runShard({
	runtime,
	driverRoot,
	files,
	receipt = true,
	shuffle = null,
	host = null,
	observer = null
}) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lua-shard-'));
	const redFile = path.join(folder, RED_FILE);
	fs.writeFileSync(path.join(folder, LIST_FILE), `${files.join('\n')}\n`, 'utf8');
	// The distribution containers of CI and every Mac name a temporary folder of
	// their own, most local hosts none: a test that looked in /tmp was red in CI alone.
	const temporary = path.join(folder, 'tmp');
	fs.mkdirSync(temporary);
	const [command, ...argv] = commandOf(runtime, driverRoot, folder, { receipt, shuffle, host });
	const journal = path.join(folder, 'opened');
	const environment = host?.env || { ...process.env, TMPDIR: temporary };
	const started = Date.now();
	return new Promise((resolve) => {
		const child = spawn(command, argv, {
			cwd: driverRoot,
			env: observer
				? observedEnvironment(observer.file, journal, observer.roots, environment)
				: environment,
			stdio: ['ignore', 'pipe', 'pipe'],
			windowsHide: true
		});
		const chunks = [];
		child.stdout.on('data', (chunk) => chunks.push(chunk));
		child.stderr.on('data', (chunk) => chunks.push(chunk));
		let failure = null;
		child.on('error', (error) => {
			failure = error;
		});
		child.on('close', (status, signal) => {
			const text = fs.existsSync(redFile) ? fs.readFileSync(redFile, 'utf8') : null;
			const opened = fs.existsSync(journal)
				? openedByFile(fs.readFileSync(journal, 'utf8'), files, observer.roots[0])
				: {};
			fs.rmSync(folder, { recursive: true, force: true });
			const code = failure ? null : status;
			const red = receipt ? redFiles(files, code, text) : code === 0 ? [] : [...files];
			const output =
				Buffer.concat(chunks).toString('utf8') +
				(host?.limitSeconds && code === TIMED_OUT
					? `\nThe shard hung: stopped after ${host.limitSeconds} s.\n`
					: '');
			const failures = failuresOfLog(output);
			resolve({
				files,
				red,
				opened,
				names: Object.fromEntries(red.map((file) => [file, redNames(file, failures)])),
				status: code,
				signal,
				output: output + (failure ? `\n${failure.stack}\n` : ''),
				seconds: (Date.now() - started) / 1000
			});
		});
	});
}

/**
 * Runs files as shards, each reported as it ends.
 * @param {object} options
 * @param {string} options.driver macos or linux.
 * @param {string} options.driverRoot Driver folder of the checkout under test.
 * @param {string[][]|null} [options.lists] Explicit shards; null plans them.
 * @param {string[]} [options.files] Files to plan shards of.
 * @param {number} options.jobs Shards at once.
 * @param {boolean} [options.receipt] See runShard.
 * @param {number|null} [options.shuffle] See runShard.
 * @param {{env: object, wrap: string[]}|null} [options.host] See runShard.
 * @param {boolean} [options.isObserved] Tell what each file opened, where the host can.
 * @param {(shard: object) => void} [options.onShard] Called with each finished shard.
 * @returns {Promise<{skipped: string}|{shards: object[]}>}
 */
async function runLuaShards({
	driver,
	driverRoot,
	lists = null,
	files = [],
	jobs,
	receipt = true,
	shuffle = null,
	host = null,
	isObserved = false,
	onShard = () => {}
}) {
	const runtime = luaRuntime(driver);
	if (runtime.skipped) return runtime;
	const observer = isObserved && !runtime.wsl ? observerOf(REPO_ROOT) : null;
	const planned = lists
		? lists.map((list) => ({
				files: list,
				seconds: list.reduce((sum, file) => sum + expectedSeconds(driver, moduleOf(file)), 0)
			}))
		: planShards(driver, suiteOrder(driver, driverRoot, files));
	if (planned.length === 0) throw new Error(`No ${driver} test file to run.`);
	const shards = await runPool(
		planned.map((shard) => ({
			seconds: shard.seconds,
			run: async () => {
				const result = await runShard({
					runtime,
					driverRoot,
					files: shard.files,
					receipt,
					shuffle,
					host,
					observer
				});
				onShard(result);
				return result;
			}
		})),
		jobs
	);
	return { shards };
}

module.exports = {
	TIMING_PREFIX,
	linuxManifest,
	luaRuntime,
	moduleOf,
	openedByFile,
	planShards,
	redFiles,
	UNNAMED,
	failuresOfLog,
	redNames,
	runLuaShards,
	suiteOrder
};
