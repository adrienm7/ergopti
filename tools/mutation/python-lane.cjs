// tools/mutation/python-lane.cjs

/**
 * ==============================================================================
 * MODULE: Python Mutation Lane
 * DESCRIPTION:
 * Runs the Python tests a module names against one mutant: unittest files,
 * plain Python scripts, and the Node or Bash checks that drive Python code.
 *
 * FEATURES & RATIONALE:
 * 1. python_server.py runs each test in a fork of its loaded file, so a mutant
 *    runs only the test cases that reach its statement, the quickest first.
 * 2. Lines are measured in a virtual environment whose .pth file loads
 *    python_coverage.py, so the interpreters a test starts are measured too.
 *    Mutants are judged by the ordinary interpreter.
 * 3. A test that kills must first pass on the same source with only a comment
 *    added. One that reads the text instead of running it is thus left out, as
 *    the meta tests are in the Lua lane.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const readline = require('node:readline');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { Confirmations, FAILED_ONCE } = require('./confirm.cjs');
const { fixturesNamedBy, withFixtures } = require('./fixtures.cjs');
const { isolated } = require('./isolate.cjs');
const { applyMutant } = require('./mutants.cjs');
const { removeTree } = require('./sandbox.cjs');

const TEST_NAME = /^(?:test[_-].*|.*_test)\.(?:py|cjs|sh)$/;
// What a test can execute or load: a change there can move a covered line.
const SOURCE_NAME = /\.(?:py|sh|json|toml)$/;
const MIN_LIMIT_S = 10;
const LIMIT_FACTOR = 12;
const SLOW_MS = 1000;
const RANKS = [0, 1, 2];
const CONTROL = '\n# The same program: only a test reading this text can see it.\n';
const REQUIREMENT = 'import os, sys; os.fork; sys.monitoring';

const sha256 = (content) => createHash('sha256').update(content).digest('hex');
const isTest = (file) => TEST_NAME.test(path.posix.basename(file));
/** The seconds a test may take, from the milliseconds it took. */
const limitOf = (ms) => Math.max(MIN_LIMIT_S, (ms * LIMIT_FACTOR) / 1000);

/** The digest of every source by path, tests left out. */
function sourceDigests(files, tree) {
	const chosen = files.filter((file) => SOURCE_NAME.test(file) && !isTest(file));
	return new Map(chosen.map((file) => [file, sha256(fs.readFileSync(path.join(tree, file)))]));
}

/**
 * Creates the interpreter that records the lines it runs.
 * @param {string} python The ordinary interpreter.
 * @param {string} folder Where to create it.
 * @param {Iterable<string>} digests The sources to record.
 * @returns {string} Its folder of executables.
 */
function recordingPython(python, folder, digests) {
	const args = ['-m', 'venv', '--without-pip', '--system-site-packages', folder];
	const made = spawnSync(python, args, { encoding: 'utf8' });
	if (made.status !== 0) throw new Error(`no environment to measure with: ${made.stderr}`);
	const [version] = fs.readdirSync(path.join(folder, 'lib'));
	const site = path.join(folder, 'lib', version, 'site-packages');
	fs.writeFileSync(path.join(site, 'coverage-index'), [...new Set(digests)].join('\n'));
	fs.copyFileSync(
		path.join(__dirname, 'python_coverage.py'),
		path.join(site, 'python_coverage.py')
	);
	fs.writeFileSync(path.join(site, 'python_coverage.pth'), 'import python_coverage\n');
	return path.join(folder, 'bin');
}

/**
 * One python_server.py, answering one request at a time. The tests it runs can signal what
 * they started, and never every process of the user (isolate.cjs).
 */
class Server {
	constructor(python, cwd, env) {
		const [program, ...rest] = isolated([python, path.join(__dirname, 'python_server.py')]);
		this.child = spawn(program, rest, {
			cwd,
			env: { ...process.env, ...env },
			stdio: ['pipe', 'pipe', 'inherit']
		});
		readline
			.createInterface({ input: this.child.stdout })
			.on('line', (line) => this.waiting.resolve(JSON.parse(line)));
		this.ended = null;
		const fail = (reason) => {
			this.ended = new Error(`the Python server ended: ${reason}`);
			this.waiting?.reject(this.ended);
		};
		this.child.on('error', fail);
		this.child.on('exit', (code, signal) => fail(signal || code));
		// Writing to a server that just ended must not stop the run: its exit says why.
		this.child.stdin.on('error', () => {});
	}

	request(content) {
		return new Promise((resolve, reject) => {
			if (this.ended) return reject(this.ended);
			this.waiting = { resolve, reject };
			this.child.stdin.write(`${JSON.stringify(content)}\n`);
		});
	}
}

/** The Python tests of a module, in the sandboxes. */
class PythonLane {
	constructor({ files, roots, cache, tree }) {
		Object.assign(this, { roots, cache, tree });
		this.python = pythonExecutable();
		const able = spawnSync(this.python, ['-c', REQUIREMENT], { encoding: 'utf8' });
		if (able.status !== 0) throw new Error('the python lane needs CPython 3.12+ on a POSIX host');
		this.base = path.dirname(roots[0]);
		this.digests = sourceDigests(files, tree);
		this.sources = sha256(JSON.stringify([...this.digests]));
		this.contents = new Map();
		this.fixturesOf = fixturesNamedBy(tree, files);
		this.coverage = new Map();
		this.servers = new Map();
		this.controls = new Map();
		this.readers = new Set();
		// Read by run.cjs too: a kept kill of an earlier tool was not confirmed.
		this.confirmations = new Confirmations();
		// Named after nothing: the code under test looks for its own name in paths.
		this.temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'py-'));
		this.end = () => this.dispose();
		process.once('exit', this.end);
	}

	hashOf(file) {
		const known = this.contents.get(file);
		if (known) return known;
		const own = sha256(fs.readFileSync(path.join(this.tree, file))).slice(0, 16);
		const hash = withFixtures(own, this.fixturesOf([file]));
		this.contents.set(file, hash);
		return hash;
	}

	/** The server of a worker for one use, started when first asked for. */
	server(worker, use) {
		const name = `${use}-${worker}`;
		if (!this.servers.has(name)) {
			const env = { TMPDIR: path.join(this.temporary, name) };
			fs.mkdirSync(env.TMPDIR);
			let { python } = this;
			if (use === 'measure') {
				const folder = path.join(this.base, `python-${worker}`);
				const bin = recordingPython(python, folder, this.digests.values());
				python = path.join(bin, 'python3');
				// A check looks for its interpreter in either one.
				Object.assign(env, { PYTHON: python, PATH: `${bin}${path.delimiter}${process.env.PATH}` });
			}
			this.servers.set(name, new Server(python, this.roots[worker], env));
		}
		return this.servers.get(name);
	}

	/** Measures what each test of a file executes, unless an earlier run did. */
	async measure(file, worker) {
		const key = `coverage:python:${sha256(this.sources + file + this.hashOf(file))}`;
		let entry = this.cache.get(key);
		if (!entry) {
			const folder = path.join(this.base, `lines-${worker}`);
			fs.rmSync(folder, { recursive: true, force: true });
			fs.mkdirSync(folder);
			entry = await this.server(worker, 'measure').request({ measure: file, folder });
			const red = entry.red ? [{ name: 'the file', why: entry.red }] : entry.units;
			for (const { name, green, why } of red)
				if (!green) console.log(`  red without any mutant, left out: ${file}: ${name}: ${why}`);
			// A red may come from this host's load, so it is measured again next time.
			if (entry.red) return;
			if (entry.units.every(({ green }) => green)) this.cache.set(key, entry);
		}
		this.keep(file, entry);
	}

	/** Keeps the green tests of a measured file, with sets to search. */
	keep(file, { units, lines, ms, library }) {
		const sets = (found) =>
			Object.fromEntries(Object.entries(found).map(([digest, list]) => [digest, new Set(list)]));
		const green = units
			.filter((unit) => unit.green && !unit.skipped)
			.map((unit) => ({ name: unit.name, ms: unit.ms, lines: sets(unit.lines) }))
			.sort((left, right) => left.ms - right.ms);
		if (green.length > 0) this.coverage.set(file, { green, ms, library, loading: sets(lines) });
	}

	/**
	 * The tests that reach a mutant, by file: first those reading the name its
	 * statement defines, and the slow ones only after all the others.
	 */
	reaching(paths, { span: [first, last], uses }) {
		const digests = paths.map((file) => this.digests.get(file));
		const statement = Array.from({ length: last - first + 1 }, (_, index) => first + index);
		const runs = (chosen) => (lines) =>
			digests.some((digest) => chosen.some((line) => lines[digest]?.has(line)));
		const [hit, reads] = [runs(statement), runs(uses)];
		const rankOf = ({ ms, lines }) => (ms > SLOW_MS ? 2 : reads(lines) ? 0 : 1);
		const plans = [];
		for (const [file, { green, ms, library, loading }] of this.coverage) {
			// What loading the file executes can change any of its tests.
			const units = (hit(loading) ? green : green.filter(({ lines }) => hit(lines))).filter(
				({ name }) => !this.readers.has(JSON.stringify([paths[0], file, name]))
			);
			for (const rank of RANKS) {
				const part = units.filter((unit) => rankOf(unit) === rank);
				if (part.length === 0) continue;
				const total = part.reduce((sum, unit) => sum + unit.ms, ms);
				const limits = part.map((unit) => [unit.name, limitOf(unit.ms)]);
				plans.push({ file, library, units: limits, limit: limitOf(ms), rank, total });
			}
		}
		return plans.sort((left, right) => left.rank - right.rank || left.total - right.total);
	}

	/** The test files reaching a mutant. */
	select(paths, mutant) {
		return [...new Set(this.reaching(paths, mutant).map(({ file }) => file))];
	}

	/** The server answers « invalid » for a mutant that does not compile. */
	loads(texts) {
		return texts.map(() => true);
	}

	write(worker, paths, text) {
		for (const file of paths) fs.writeFileSync(path.join(this.roots[worker], file), text);
	}

	/** The tests of the plans of one file. */
	unitsOf(plans, file) {
		return plans.filter((plan) => plan.file === file).flatMap(({ units }) => units);
	}

	/** The plan of one failed test, or of no test for a file that did not load. */
	alone(plans, { file, unit }) {
		const plan = plans.find((candidate) => candidate.file === file);
		return { ...plan, units: this.unitsOf(plans, file).filter(([name]) => name === unit) };
	}

	/** Whether the test that killed a mutant passes when only a comment changes. */
	async trusts(worker, { paths, source }, plans, { file, unit }) {
		const key = JSON.stringify([paths[0], file, unit]);
		if (!this.controls.has(key)) {
			this.write(worker, paths, source + CONTROL);
			const request = { paths, files: [this.alone(plans, { file, unit })] };
			const { state } = await this.server(worker, 'judge').request(request);
			this.controls.set(key, state === 'survived');
			if (state !== 'survived')
				console.log(
					`  red when only a comment changes, left out for ${paths[0]}: ${file}: ${unit}`
				);
		}
		return this.controls.get(key);
	}

	/** Runs a mutant already written to the worker's sandbox. */
	async judge(worker, testFiles, _expected, mutant) {
		const { paths, source } = mutant;
		// The tests that failed once with this mutant and then passed with it.
		const passed = new Set();
		for (;;) {
			const plans = this.reaching(paths, mutant)
				.map((plan) => ({
					...plan,
					units: plan.units.filter(([name]) => !passed.has(JSON.stringify([plan.file, name])))
				}))
				.filter(({ units }) => units.length > 0);
			const request = { paths, files: plans };
			const verdict = await this.server(worker, 'judge').request(request);
			if (!verdict.file) return { state: verdict.state, tests: testFiles };
			const { file, unit } = verdict;
			const alone = { paths, files: [this.alone(plans, verdict)] };
			const again = await this.server(worker, 'judge').request(alone);
			if (!again.file) {
				this.confirmations.tell(`${file}: ${unit ?? 'the file'}`, FAILED_ONCE);
				// A file that loads after all is asked for its tests again, once.
				const key = JSON.stringify([file, unit]);
				if (unit === null && passed.has(key))
					for (const [name] of this.unitsOf(plans, file)) passed.add(JSON.stringify([file, name]));
				passed.add(key);
				continue;
			}
			if (await this.trusts(worker, mutant, plans, verdict))
				return { state: again.state, tests: [file] };
			this.leaveOut(paths[0], plans, verdict);
			this.write(worker, paths, applyMutant(source, mutant));
		}
	}

	/** Stops using a test for a source it reads; a file that does not load loses them all. */
	leaveOut(source, plans, { file, unit }) {
		for (const [name] of this.unitsOf(plans, file))
			if (unit === null || name === unit) this.readers.add(JSON.stringify([source, file, name]));
	}

	/** Ends the servers with the tests they run; also called when the process exits early. */
	dispose() {
		process.off('exit', this.end);
		for (const { child } of this.servers.values()) {
			// Python defers a signal landing just before it blocks on its input, so the
			// input is closed too.
			child.stdin.end();
			child.kill('SIGTERM');
		}
		removeTree(this.temporary);
	}
}

/**
 * Prepares the lane: measures what each test executes.
 * @param {{tests: (file: string) => boolean, files: string[], roots: string[], cache: object, each: Function, tree?: string}} options `tree` is the checkout the sandboxes copy.
 * @returns {Promise<PythonLane>}
 */
async function openPythonLane(options) {
	const lane = new PythonLane({ tree: REPO_ROOT, ...options });
	const chosen = options.files.filter((file) => isTest(file) && options.tests(file));
	if (chosen.length === 0) throw new Error('the python lane selects no test file');
	try {
		await options.each(chosen, (file, worker) => lane.measure(file, worker));
		if (lane.coverage.size === 0) throw new Error('no test of the python lane is green');
	} catch (error) {
		lane.dispose();
		throw error;
	}
	return lane;
}

module.exports = { openPythonLane };
