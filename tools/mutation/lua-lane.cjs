// tools/mutation/lua-lane.cjs

/**
 * ==============================================================================
 * MODULE: Lua Mutation Lane
 * DESCRIPTION:
 * Runs the unit tests of the macOS or Linux Lua driver against one mutant.
 *
 * FEATURES & RATIONALE:
 * 1. Each test file runs once under a line hook first; a mutant then runs only
 *    the files that reach its line, the quickest first.
 * 2. The coverage of a test file is kept while that file and every file that is
 *    not a test stay the same, so writing a test measures that test alone.
 * 3. Only tests/unit counts: a meta test reads the source text, so it would
 *    kill a mutant without ever running the code.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../lib/git-bash.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');

const DRIVERS = {
	linux: { interpreter: 'luajit', root: rel('ergoptia.linux') },
	macos: { interpreter: 'lua', root: rel('ergoptia.macos') }
};
const FIRST_FILES = 12;
const COVERAGE_TIMEOUT_MS = 600000;
const MIN_TIMEOUT_MS = 15000;
const TIMEOUT_FACTOR = 12;
const MEMORY_KB = 4 * 1024 * 1024;
// A line inside a multi-line statement is executed at the statement's first line.
const STATEMENT_LINES = 40;

const digest = (value) => createHash('sha256').update(value).digest('hex');

/** Runs one command in its own process group and ends the whole group on timeout. */
function run(command, args, options) {
	return new Promise((resolve, reject) => {
		const child = spawn(
			bashExecutable(),
			['-c', `ulimit -v ${MEMORY_KB}; exec "$@"`, 'limited', command, ...args],
			{ ...options, detached: true, stdio: ['ignore', 'pipe', 'pipe'] }
		);
		let output = '';
		for (const stream of [child.stdout, child.stderr])
			stream.on('data', (text) => {
				if (output.length < 200000) output += text;
			});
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
			stop();
		}, options.timeoutMs);
		child.on('error', reject);
		child.on('exit', (status) => {
			clearTimeout(timer);
			// A child the test left behind would hold the output pipes open.
			stop();
			resolve({ status, timedOut, output });
		});
	});
}

/** Whether a file is a test the runner discovers. */
const isTest = (file) => /\/tests\/(?:unit|meta)\/(?:.*\/)?test_[^/]+\.lua$/.test(file);

/** The digest of everything but the tests: any change there can move a covered line. */
function sourcesDigest(files) {
	const contents = createHash('sha256');
	for (const file of files)
		if (/\.(?:lua|json|toml|tsv)$/.test(file) && !isTest(file))
			contents.update(file).update(fs.readFileSync(path.join(REPO_ROOT, file)));
	return contents.digest('hex');
}

/** Reads the coverage hook's output: executed lines by repository path. */
function readCoverage(out, sandbox, root) {
	const lines = {};
	if (!fs.existsSync(out)) return lines;
	for (const row of fs.readFileSync(out, 'utf8').split('\n').filter(Boolean)) {
		const [source, numbers] = row.split('\t');
		const file = path.relative(sandbox, path.resolve(path.join(sandbox, root), source));
		if (file.startsWith('..') || file.includes('/tests/')) continue;
		// A Lua process the test started writes its own rows for the same file.
		lines[file] = [...new Set([...(lines[file] || []), ...numbers.split(',').map(Number)])];
	}
	return lines;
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
	if (result.status !== 0) throw new Error(`the load check failed: ${result.stderr}`);
	return result.stdout
		.trim()
		.split('\n')
		.map((answer) => answer === '1');
}

/** One driver's unit suite, in the sandboxes. */
class LuaLane {
	constructor({ driver, files, roots, cache }) {
		Object.assign(this, DRIVERS[driver], { driver, roots, cache });
		this.base = path.dirname(roots[0]);
		this.sources = sourcesDigest(files);
		this.hashes = new Map();
		this.coverage = new Map();
	}

	hashOf(file) {
		if (!this.hashes.has(file))
			this.hashes.set(file, digest(fs.readFileSync(path.join(REPO_ROOT, file))).slice(0, 16));
		return this.hashes.get(file);
	}

	/** Runs some test files in one worker's sandbox. */
	launch(worker, testFiles, extra, timeoutMs) {
		const list = path.join(this.base, `list-${this.driver}-${worker}`);
		const names = testFiles.map((file) => file.slice(this.root.length + 1));
		fs.writeFileSync(list, `${names.join('\n')}\n`);
		return run(this.interpreter, ['tests/run.lua', `--files=${list}`], {
			cwd: path.join(this.roots[worker], this.root),
			env: { ...process.env, ...extra },
			timeoutMs
		});
	}

	/** Measures the lines one test file executes, unless an earlier run did. */
	async measure(file, worker) {
		const key = `coverage:${this.driver}:${digest(this.sources + file + this.hashOf(file))}`;
		let entry = this.cache.get(key);
		if (!entry) {
			const out = path.join(this.base, `coverage-${worker}`);
			fs.rmSync(out, { force: true });
			const hook = `@${path.join(__dirname, 'coverage.lua')}`;
			const started = Date.now();
			const { status } = await this.launch(
				worker,
				[file],
				{ ERGOPTI_MUTATION_COVERAGE: out, LUA_INIT: hook },
				COVERAGE_TIMEOUT_MS
			);
			if (status !== 0) {
				// It may come from this host's load, so it is measured again next time.
				console.log(`  red without any mutant, left out: ${file}`);
				return;
			}
			const lines = readCoverage(out, this.roots[worker], this.root);
			entry = { ms: Date.now() - started, lines };
			this.cache.set(key, entry);
		}
		const sets = Object.entries(entry.lines).map(([source, lines]) => [source, new Set(lines)]);
		this.coverage.set(file, { ms: entry.ms, sets: Object.fromEntries(sets) });
	}

	/** The test files executing one of these lines, quickest first. */
	executing(paths, lines) {
		return [...this.coverage]
			.filter(([, { sets }]) => paths.some((file) => lines.some((line) => sets[file]?.has(line))))
			.sort((left, right) => left[1].ms - right[1].ms)
			.map(([file]) => file);
	}

	/** The test files reaching a mutant. */
	select(paths, { line, endLine }) {
		let found = this.executing(paths, [line, endLine]);
		for (let back = 1; back <= STATEMENT_LINES && found.length === 0; back += 1)
			found = this.executing(paths, [line - back]);
		return found;
	}

	loads(texts) {
		return loadable(this.interpreter, this.base, texts);
	}

	/** Runs a mutant already written to the worker's sandbox. */
	async judge(worker, testFiles) {
		const chunks = [testFiles.slice(0, FIRST_FILES), testFiles.slice(FIRST_FILES)];
		for (const chunk of chunks.filter((part) => part.length > 0)) {
			const usual = chunk.reduce((sum, file) => sum + this.coverage.get(file).ms, 0);
			const timeoutMs = Math.max(MIN_TIMEOUT_MS, usual * TIMEOUT_FACTOR);
			const result = await this.launch(worker, chunk, {}, timeoutMs);
			if (result.timedOut) return { state: 'timeout', tests: chunk };
			if (result.status !== 0) return { state: 'killed', tests: chunk };
		}
		return { state: 'survived', tests: testFiles };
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
		(file) => file.startsWith(unit) && isTest(file) && options.tests(file)
	);
	if (chosen.length === 0) throw new Error(`the ${options.driver} lane selects no unit test file`);
	await options.each(chosen, (file, worker) => lane.measure(file, worker));
	return lane;
}

module.exports = { openLuaLane, run };
