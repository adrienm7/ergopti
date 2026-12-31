// tools/mutation/lua-lane.cjs

/**
 * ==============================================================================
 * MODULE: Lua Mutation Lane
 * DESCRIPTION:
 * Runs the unit tests of the macOS or Linux Lua driver against one mutant.
 *
 * FEATURES & RATIONALE:
 * 1. Each test file runs once under a line hook first; a mutant then runs only
 *    the files that reach its line, the likeliest to kill it first
 *    (kill-order.cjs), in short runs that grow: most mutants never meet the
 *    others. A long run keeps the end of what it printed, so the test that
 *    ended it is learned all the same.
 *    An interpreter may build a whole table of constants in one instruction, at
 *    its opening brace, so a line of a table without coverage of its own is
 *    reached where its table opens, or else by every file that loads the source.
 * 2. The coverage of a test file is kept while that file and every file that is
 *    not a test stay the same, so writing a test measures that test alone.
 * 3. A test the line hook breaks is measured by the files it loads instead, and
 *    then counts for every line of them: it runs more often than it must, but
 *    it judges.
 * 4. Only tests/unit counts: a meta test reads the source text, so it would
 *    kill a mutant without ever running the code.
 * 5. The file a run stopped in kills only once confirmed, run alone
 *    (confirm.cjs). Otherwise the files after it judge, or each one alone when
 *    nothing told where the run stopped.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { runnerPath } = require('../lib/drivers/driver-tests.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const { Confirmations, outcomeOf } = require('./confirm.cjs');
const { fixturesNamedBy, withFixtures } = require('./fixtures.cjs');
const { isolated } = require('./isolate.cjs');
const { KillOrder } = require('./kill-order.cjs');
const { applyMutant } = require('./mutants.cjs');
const { stopTree } = require('./process-tree.cjs');
const { withTemporary } = require('./sandbox.cjs');
const { tokenize } = require('./tokens.cjs');

const DRIVERS = {
	linux: { interpreter: 'luajit', root: rel('ergoptia.linux') },
	macos: { interpreter: 'lua', root: rel('ergoptia.macos') }
};
// The files of the first runs of a mutant, and of each run after them.
const RUN_FILES = [1, 2, 4, 8];
const LATER_RUN_FILES = 10;
const COVERAGE_TIMEOUT_MS = 600000;
// Counted up when what a measure notes changes: 2, the files of a child behind a link;
// 3, a run with temporary files of its own, where another set of tests may be green.
const COVERAGE_FORMAT = 3;
const MIN_TIMEOUT_MS = 15000;
const TIMEOUT_FACTOR = 12;
// Endless allocation in several workers at once must not exhaust a 16 GB machine.
const MEMORY_KB = 1536 * 1024;
// A line inside a multi-line statement is executed at the statement's first line.
const STATEMENT_LINES = 40;

const MOST_OUTPUT = 200000;
// What an ended command printed is read at once, unless a process it left holds its output open.
const DRAIN_MS = 1000;
const LOADING = />>> Loading (\S+)/g;
const LOADING_LINE = />>> Loading \S+\n/g;

// Stands for every line of a file.
const WHOLE = '*';

const digest = (value) => createHash('sha256').update(value).digest('hex');

/** The end of what a run printed, after the last module it named before that end. */
function outputTail() {
	let tail = '';
	let named = '';
	return {
		add(text) {
			tail += text;
			const cut = tail.length - MOST_OUTPUT;
			if (cut <= 0) return;
			for (const found of tail.matchAll(LOADING_LINE)) {
				if (found.index >= cut) break;
				named = found[0];
			}
			tail = tail.slice(cut);
		},
		text: () => named + tail
	};
}

/**
 * Runs one command in its own process group and ends all it started on timeout. It
 * can signal what it started, and never every process of the user (isolate.cjs).
 * @param {{timeoutMs: number, memoryKb?: number}} options Those of spawn too; memoryKb
 *   bounds the addresses each process may reserve.
 */
function run(command, args, options) {
	return new Promise((resolve, reject) => {
		const { memoryKb = MEMORY_KB } = options;
		const limited = [bashExecutable(), '-c', `ulimit -v ${memoryKb}; exec "$@"`, 'limited'];
		const [program, ...rest] = isolated([...limited, command, ...args]);
		const child = spawn(program, rest, {
			...options,
			detached: true,
			stdio: ['ignore', 'pipe', 'pipe']
		});
		const output = outputTail();
		for (const stream of [child.stdout, child.stderr]) stream.on('data', output.add);
		let timedOut = false;
		const stop = () => {
			try {
				process.kill(-child.pid, 'SIGKILL');
			} catch (error) {
				if (error.code !== 'ESRCH') throw error;
			}
		};
		const timer = setTimeout(() => {
			timedOut = true;
			stopTree(child.pid);
		}, options.timeoutMs);
		// Nothing started: the time limit must not fire on a process that never was.
		child.on('error', (error) => {
			clearTimeout(timer);
			reject(error);
		});
		let status = null;
		let drain = null;
		child.on('exit', (code) => {
			clearTimeout(timer);
			status = code;
			// A child the test left behind would hold the output pipes open.
			stop();
			drain = setTimeout(() => {
				child.stdout.destroy();
				child.stderr.destroy();
			}, DRAIN_MS);
		});
		// The command can end before its last words are read: the run ends with its output.
		child.on('close', () => {
			clearTimeout(drain);
			resolve({ status, timedOut, output: output.text() });
		});
	});
}

/** Whether a file is a test the runner discovers. */
const isTest = (file) => /\/tests\/(?:unit|meta)\/(?:.*\/)?test_[^/]+\.lua$/.test(runnerPath(file));

const DATA = /\.(?:json|toml|tsv)$/;

/** The digest of the data files: the coverage hook sees the code a test runs, not what it reads. */
function dataDigest(files, repo) {
	const contents = createHash('sha256');
	for (const file of files)
		if (DATA.test(file)) contents.update(file).update(fs.readFileSync(path.join(repo, file)));
	return contents.digest('hex');
}

/**
 * Reads the coverage hook's output.
 * @returns {{lines: Record<string, number[]>, used: string[]}} The executed lines of the sources, and
 *   every file executed, test helpers and shared contracts included.
 */
function readCoverage(out, sandbox, root) {
	const lines = {};
	const used = new Set();
	if (!fs.existsSync(out)) return { lines, used: [] };
	for (const row of fs.readFileSync(out, 'utf8').split('\n').filter(Boolean)) {
		const [source, numbers] = row.split('\t');
		const file = path.relative(sandbox, path.resolve(path.join(sandbox, root), source));
		if (file.startsWith('..')) continue;
		used.add(file);
		if (file.includes('/tests/')) continue;
		// A Lua process the test started writes its own rows for the same file.
		const own = numbers === WHOLE ? [WHOLE] : numbers.split(',').map(Number);
		lines[file] = [...new Set([...(lines[file] || []), ...own])];
	}
	return { lines, used: [...used].sort() };
}

/** Which of these texts the interpreter loads. */
function loadable(interpreter, folder, texts) {
	const base = fs.mkdtempSync(path.join(folder, 'loads-'));
	const names = texts.map((text, index) => {
		const file = path.join(base, `${index}.lua`);
		fs.writeFileSync(file, text);
		return file;
	});
	const list = path.join(base, 'list');
	fs.writeFileSync(list, names.join('\n'));
	const result = spawnSync(interpreter, [path.join(__dirname, 'loads.lua'), list], {
		encoding: 'utf8',
		maxBuffer: 64 * 1024 * 1024
	});
	fs.rmSync(base, { recursive: true, force: true });
	// A child that exits as Node cuts its answers still reads as status 0.
	if (result.error) throw new Error(`the load check failed: ${result.error.message}`);
	if (result.status !== 0) throw new Error(`the load check failed: ${result.stderr}`);
	return result.stdout
		.trim()
		.split('\n')
		.map((answer) => answer === '1');
}

/** Splits the files of a mutant, in their order, into its runs. */
function runsOf(testFiles) {
	const runs = [];
	for (let from = 0; from < testFiles.length; ) {
		const size = RUN_FILES[runs.length] || LATER_RUN_FILES;
		runs.push(testFiles.slice(from, from + size));
		from += size;
	}
	return runs;
}

/**
 * The test file a run stopped in, or null when it named none of them last.
 * @param {string} output What tests/run.lua printed: it names each module it loads.
 * @param {string[]} testFiles The files of the run.
 */
function stoppedIn(output, testFiles) {
	const last = [...output.matchAll(LOADING)].pop();
	const end = last && `/${last[1].replaceAll('.', '/')}.lua`;
	return testFiles.find((file) => end && runnerPath(file).endsWith(end)) || null;
}

/**
 * The lines opening the table constructors around an offset, the innermost first.
 * @param {{text: string, start: number, line: number}[]} tokens Those of the file.
 * @param {number} offset Where the mutant starts.
 */
function constructorsAround(tokens, offset) {
	const open = [];
	for (const { text, start, line } of tokens) {
		if (start >= offset) break;
		if (text === '{') open.push(line);
		else if (text === '}') open.pop();
	}
	return open.reverse();
}

/** One driver's unit suite, in the sandboxes. */
class LuaLane {
	// Several test files share a run: see « --rejudge-survivors ».
	inRuns = true;

	constructor({ driver, files, roots, cache, repo = REPO_ROOT }) {
		Object.assign(this, DRIVERS[driver], { driver, roots, cache, repo });
		this.base = path.dirname(roots[0]);
		this.data = dataDigest(files, repo);
		this.hashes = new Map();
		// The data ones count for every test already.
		this.fixturesOf = fixturesNamedBy(
			repo,
			files.filter((file) => !DATA.test(file))
		);
		this.coverage = new Map();
		this.tokens = new Map();
		this.order = new KillOrder();
		// Read by run.cjs too: a kept kill of an earlier tool was not confirmed.
		this.confirmations = new Confirmations();
	}

	/** The digest of some files; one that is gone differs from any content. */
	stateOf(files) {
		const one = (file) => {
			if (!this.hashes.has(file)) {
				const full = path.join(this.repo, file);
				this.hashes.set(file, fs.existsSync(full) ? digest(fs.readFileSync(full)) : 'gone');
			}
			return this.hashes.get(file);
		};
		const own = digest(this.data + files.map((file) => file + one(file)).join('\n')).slice(0, 16);
		return withFixtures(own, this.fixturesOf(files));
	}

	/**
	 * What a verdict of this test depends on: all the code it ran. A shared contract holds the
	 * cases of a wrapper that never changes, so the wrapper's own text proves nothing.
	 */
	hashOf(file) {
		return this.coverage.get(file)?.state || 'not measured';
	}

	/** Runs some test files in one worker's sandbox. */
	launch(worker, testFiles, extra, timeoutMs) {
		const list = path.join(this.base, `list-${this.driver}-${worker}`);
		const names = testFiles.map((file) => runnerPath(file).slice(this.root.length + 1));
		fs.writeFileSync(list, `${names.join('\n')}\n`);
		return withTemporary(this.base, (temporary) =>
			run(this.interpreter, ['tests/run.lua', `--files=${list}`], {
				cwd: path.join(this.roots[worker], this.root),
				env: { ...process.env, ...temporary, ...extra },
				timeoutMs
			})
		);
	}

	/**
	 * Runs one test file under the coverage hook.
	 * @param {boolean} whole Whether to note the files it loads instead of its lines.
	 * @returns {Promise<{ms: number, lines: object, used: string[]}|null>} Null when it is red.
	 */
	async cover(file, worker, whole) {
		const out = path.join(this.base, `coverage-${worker}`);
		fs.rmSync(out, { force: true });
		const started = Date.now();
		// A test that asks for a real path would otherwise name files of no sandbox.
		const sandbox = fs.realpathSync(this.roots[worker]);
		const { status } = await this.launch(
			worker,
			[file],
			{
				ERGOPTI_MUTATION_SANDBOX: sandbox,
				ERGOPTI_MUTATION_HOME: path.join(sandbox, this.root),
				ERGOPTI_MUTATION_COVERAGE: out,
				ERGOPTI_MUTATION_COVERAGE_WHOLE: whole ? '1' : '0',
				LUA_INIT: `@${path.join(__dirname, 'coverage.lua')}`
			},
			COVERAGE_TIMEOUT_MS
		);
		if (status !== 0) return null;
		const ms = Date.now() - started;
		return { ms, ...readCoverage(out, sandbox, this.root) };
	}

	/** Measures the lines one test file executes, unless an earlier run did. */
	async measure(file, worker) {
		const key = `coverage:${COVERAGE_FORMAT}:${this.driver}:${file}`;
		let entry = this.cache.get(key);
		if (!entry || entry.state !== this.stateOf([file, ...entry.used])) {
			const run = (await this.cover(file, worker, false)) || (await this.cover(file, worker, true));
			if (!run) {
				// It may come from this host's load, so it is measured again next time.
				console.log(`  red without any mutant, left out: ${file}`);
				return;
			}
			entry = { ...run, state: this.stateOf([file, ...run.used]) };
			this.cache.set(key, entry);
		}
		const sets = Object.entries(entry.lines).map(([source, lines]) => [source, new Set(lines)]);
		this.coverage.set(file, {
			ms: entry.ms,
			state: entry.state,
			sets: Object.fromEntries(sets)
		});
	}

	/** The test files executing one of these lines, quickest first. */
	executing(paths, lines) {
		return [...this.coverage]
			.filter(([, { sets }]) => paths.some((file) => lines.some((line) => sets[file]?.has(line))))
			.sort((left, right) => left[1].ms - right[1].ms)
			.map(([file]) => file);
	}

	/** The test files executing any line of one of these files, quickest first. */
	loading(paths) {
		return [...this.coverage]
			.filter(([, { sets }]) => paths.some((file) => sets[file]?.size > 0))
			.sort((left, right) => left[1].ms - right[1].ms)
			.map(([file]) => file);
	}

	/** The lines opening the table constructors around a mutant. */
	constructorsOf({ source, start }) {
		// A caller that asks about a line alone names no place inside a table.
		if (source === undefined) return [];
		if (!this.tokens.has(source)) this.tokens.set(source, tokenize(source, 'lua'));
		return constructorsAround(this.tokens.get(source), start);
	}

	/** The test files executing a mutant's line, or what stands for it. */
	reaching(paths, mutant) {
		const { line, endLine } = mutant;
		let found = this.executing(paths, [line, endLine]);
		if (found.length > 0) return found;
		const openings = this.constructorsOf(mutant);
		for (const opening of openings) {
			found = this.executing(paths, [opening]);
			if (found.length > 0) return found;
		}
		// An earlier line of a function may run for fewer files than the table is built for.
		if (openings.length > 0) return this.loading(paths);
		for (let back = 1; back <= STATEMENT_LINES && found.length === 0; back += 1)
			found = this.executing(paths, [line - back]);
		return found;
	}

	/** The test files reaching a mutant. */
	select(paths, mutant) {
		const whole = this.executing(paths, [WHOLE]);
		return [...new Set([...this.reaching(paths, mutant), ...whole])];
	}

	loads(texts) {
		return loadable(this.interpreter, this.base, texts);
	}

	/** Runs some files as a mutant's run does: to the first red, for so many times their usual. */
	async outcome(worker, chunk) {
		const usual = chunk.reduce((sum, file) => sum + this.coverage.get(file).ms, 0);
		const timeoutMs = Math.max(MIN_TIMEOUT_MS, usual * TIMEOUT_FACTOR);
		const hook = { LUA_INIT: `@${path.join(__dirname, 'failfast.lua')}` };
		const result = await this.launch(worker, chunk, hook, timeoutMs);
		return { state: outcomeOf(result), output: result.output };
	}

	/** Runs something on the unchanged source, then puts the mutant back. */
	async without(worker, { paths, source, ...mutant }, work) {
		const write = (text) => {
			for (const file of paths) fs.writeFileSync(path.join(this.roots[worker], file), text);
		};
		write(source);
		try {
			return await work();
		} finally {
			write(applyMutant(source, mutant));
		}
	}

	/** Whether these files alone, red once, kill the mutant; its state, or null. */
	confirm(worker, suspects, mutant) {
		const state = async () => (await this.outcome(worker, suspects)).state;
		return this.confirmations.confirm(suspects.join(', '), state, () =>
			this.without(worker, mutant, async () => (await state()) === 'survived')
		);
	}

	/** The files of a run whose end proved nothing that have not judged yet, in runs of their own. */
	left(chunk, killer) {
		const after = killer ? chunk.slice(chunk.indexOf(killer) + 1) : [];
		if (after.length > 0) return [after];
		// Nobody knows where it stops, with a mutant or without: each file is asked alone.
		const isBlind = !killer && chunk.length > 1 && this.confirmations.refused(chunk.join(', '));
		return isBlind ? chunk.map((file) => [file]) : [];
	}

	/**
	 * Runs a mutant already written to the worker's sandbox. It survives only
	 * when no file killed it, whatever their order.
	 */
	async judge(worker, testFiles, _expected, mutant) {
		const { file: source, line } = mutant;
		const describe = (file) => ({ file, ms: this.coverage.get(file).ms });
		const runs = runsOf(this.order.sort(source, testFiles, describe, line));
		while (runs.length > 0) {
			const chunk = runs.shift();
			const { state, output } = await this.outcome(worker, chunk);
			if (state === 'survived') continue;
			const killer = stoppedIn(output, chunk);
			const suspects = killer ? [killer] : chunk;
			const confirmed = await this.confirm(worker, suspects, mutant);
			if (confirmed) {
				if (killer) this.order.record(source, killer, line);
				return { state: confirmed, tests: suspects };
			}
			runs.unshift(...this.left(chunk, killer));
		}
		return this.confirmations.survivor(mutant, testFiles, (file) => this.hashOf(file));
	}

	dispose() {}
}

/**
 * Prepares the lane: measures what each unit test file covers.
 * @param {{driver: string, tests: (file: string) => boolean, files: string[], roots: string[], cache: object, each: Function}} options
 * @returns {Promise<LuaLane>}
 */
async function openLuaLane(options) {
	const lane = new LuaLane(options);
	const unit = `${lane.root}/tests/unit/`;
	const chosen = options.files.filter(
		(file) => runnerPath(file).startsWith(unit) && isTest(file) && options.tests(file)
	);
	if (chosen.length === 0) throw new Error(`the ${options.driver} lane selects no unit test file`);
	await options.each(chosen, (file, worker) => lane.measure(file, worker));
	return lane;
}

module.exports = { LuaLane, openLuaLane, run };
