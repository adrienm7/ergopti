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
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');

const DRIVERS = {
	linux: { interpreter: 'luajit', root: rel('ergoptia.linux') },
	macos: { interpreter: 'lua', root: rel('ergoptia.macos') }
};
const FIRST_FILES = 12;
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
			'bash',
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

/**
 * Prepares the lane: measures what each unit test file covers.
 * @param {{driver: string, tests: (file: string) => boolean, files: string[], roots: string[], cache: object, each: Function}} options
 */
async function openLuaLane({ driver, tests, files, roots, cache, each }) {
	const { interpreter, root } = DRIVERS[driver];
	const unit = `${root}/tests/unit/`;
	const isTest = (file) => /\/tests\/(?:unit|meta)\/(?:.*\/)?test_[^/]+\.lua$/.test(file);
	const chosen = files.filter((file) => file.startsWith(unit) && isTest(file) && tests(file));
	if (chosen.length === 0) throw new Error(`the ${driver} lane selects no unit test file`);
	const contents = createHash('sha256');
	for (const file of files)
		if (/\.(?:lua|json|toml|tsv)$/.test(file) && !isTest(file))
			contents.update(file).update(fs.readFileSync(path.join(REPO_ROOT, file)));
	const sources = contents.digest('hex');
	const hashes = new Map();
	const hashOf = (file) => {
		if (!hashes.has(file))
			hashes.set(file, digest(fs.readFileSync(path.join(REPO_ROOT, file))).slice(0, 16));
		return hashes.get(file);
	};

	const launch = (worker, testFiles, extra, timeoutMs) => {
		const list = path.join(roots[worker], '..', `list-${driver}-${worker}`);
		fs.writeFileSync(list, testFiles.map((file) => file.slice(root.length + 1)).join('\n') + '\n');
		return run(interpreter, ['tests/run.lua', `--files=${list}`], {
			cwd: path.join(roots[worker], root),
			env: { ...process.env, ...extra },
			timeoutMs
		});
	};

	const coverage = new Map();
	const red = [];
	await each(chosen, async (file, worker) => {
		const key = `coverage:${driver}:${digest(sources + file + hashOf(file))}`;
		let entry = cache.get(key);
		if (!entry) {
			const out = path.join(roots[worker], '..', `coverage-${worker}`);
			fs.rmSync(out, { force: true });
			const started = Date.now();
			const result = await launch(
				worker,
				[file],
				{
					ERGOPTI_MUTATION_COVERAGE: out,
					LUA_INIT: `@${path.join(__dirname, 'coverage.lua')}`
				},
				10 * 60 * 1000
			);
			const lines = {};
			if (fs.existsSync(out))
				for (const row of fs.readFileSync(out, 'utf8').split('\n').filter(Boolean)) {
					const [source, numbers] = row.split('\t');
					const absolute = path.resolve(path.join(roots[worker], root), source);
					const relative = path.relative(roots[worker], absolute);
					if (relative.startsWith('..') || /\/tests\//.test(relative)) continue;
					lines[relative] = [
						...new Set([...(lines[relative] || []), ...numbers.split(',').map(Number)])
					];
				}
			entry = { ms: Date.now() - started, green: result.status === 0, lines };
			// A red may come from this host's load: it is measured again next time.
			if (entry.green) cache.set(key, entry);
			else console.log(`  red without any mutant, left out: ${file}`);
		}
		if (!entry.green) red.push(file);
		else coverage.set(file, entry);
	});

	/** The test files reaching a mutant, quickest first. */
	const reaching = (paths, mutant) => {
		for (let back = 0; back <= STATEMENT_LINES; back += 1) {
			const wanted = back === 0 ? [mutant.line, mutant.endLine] : [mutant.line - back];
			const found = [...coverage].filter(([, entry]) =>
				paths.some((file) => wanted.some((line) => entry.sets?.[file]?.has(line)))
			);
			if (found.length > 0)
				return found.sort((left, right) => left[1].ms - right[1].ms).map(([file]) => file);
		}
		return [];
	};
	for (const entry of coverage.values())
		entry.sets = Object.fromEntries(
			Object.entries(entry.lines).map(([file, lines]) => [file, new Set(lines)])
		);

	return {
		red,
		hashOf,
		select: reaching,
		/** Which of these texts the interpreter loads. */
		loads(texts) {
			const base = fs.mkdtempSync(path.join(roots[0], '..', 'loads-'));
			const names = texts.map((text, index) => {
				const file = path.join(base, `${index}.lua`);
				fs.writeFileSync(file, text);
				return file;
			});
			fs.writeFileSync(path.join(base, 'list'), names.join('\n'));
			const result = spawnSync(
				interpreter,
				[path.join(__dirname, 'loads.lua'), path.join(base, 'list')],
				{ encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 }
			);
			fs.rmSync(base, { recursive: true, force: true });
			if (result.status !== 0) throw new Error(`the load check failed: ${result.stderr}`);
			return result.stdout
				.trim()
				.split('\n')
				.map((answer) => answer === '1');
		},
		/** Runs a mutant already written to the worker's sandbox. */
		async judge(worker, testFiles) {
			const chunks = [testFiles.slice(0, FIRST_FILES), testFiles.slice(FIRST_FILES)];
			for (const chunk of chunks.filter((part) => part.length > 0)) {
				const usual = chunk.reduce((sum, file) => sum + coverage.get(file).ms, 0);
				const timeoutMs = Math.max(MIN_TIMEOUT_MS, usual * TIMEOUT_FACTOR);
				const result = await launch(worker, chunk, {}, timeoutMs);
				if (result.timedOut) return { state: 'timeout', tests: chunk };
				if (result.status !== 0) return { state: 'killed', tests: chunk };
			}
			return { state: 'survived', tests: testFiles };
		},
		dispose() {}
	};
}

module.exports = { openLuaLane, DRIVERS };
