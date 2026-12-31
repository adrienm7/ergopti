// tools/mutation/go-lane.cjs

/**
 * ==============================================================================
 * MODULE: Go Mutation Lane
 * DESCRIPTION:
 * Runs the Go tests of a module against one mutant.
 *
 * FEATURES & RATIONALE:
 * 1. The lister (the go folder beside this file) weaves every mutant the types
 *    allow into one copy of the sources, behind a switch read from the
 *    environment: one compiled test binary answers for thousands of mutants.
 *    A constant or a field tag needs a build of its own.
 * 2. The woven code tells which expressions each test reaches, so a mutant runs
 *    only those tests, the quickest first. Every test must pass alone first.
 * 3. A kill must happen twice: several tests use real sockets and clocks, and a
 *    loaded host would otherwise count as a test.
 * 4. A file built for another system is listed, and its mutants are « not judged on
 *    this system »: they neither count in the score nor fail the run, which names them.
 *    Those of Windows are judged where Wine is: see go-wine.cjs.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT, expand, rel } = require('../lib/repo-paths.cjs');
const { windowsPath } = require('../test/lib/wine-host.cjs');
const { Confirmations, outcomeOf } = require('./confirm.cjs');
const { GoWine, wineHere } = require('./go-wine.cjs');
const { run } = require('./lua-lane.cjs');
const { removeOrTell, withTemporary } = require('./sandbox.cjs');
const { OTHER_SYSTEM } = require('./verdicts.cjs');

const LISTER = path.join(__dirname, 'go');
const MODULE_FILE = 'go.mod';
const TEST_TIMEOUT_MS = 120000;
const MIN_TIMEOUT_MS = 10000;
// The runtime of Go reserves far more addresses than it uses: a test calling C fails
// to start under the limit of the Lua lane.
const MEMORY_KB = 4 * 1024 * 1024;
const TIMEOUT_FACTOR = 10;
// The first run of a mutant holds the tests that end within this time together.
const FIRST_RUN_MS = 500;
const HOST = { linux: 'linux', darwin: 'darwin', win32: 'windows' }[process.platform];
const WINDOWS = 'windows';
const SYSTEMS = [HOST, ...['linux', 'darwin', 'windows'].filter((name) => name !== HOST)];
/** A module extracted from a larger one, with the go.mod that names what it imports. */
const MODULE_FILES = {
	[expand('{ergoptia.shared}/core/network/native/go/native_http')]: rel(
		'tools.test',
		'fixtures/native-http-receiving',
		MODULE_FILE
	)
};

const digest = (value) => createHash('sha256').update(value).digest('hex');
const answers = new Map();

/** Runs a Go command and returns its output, or fails with what it said. */
function go(args, options) {
	const result = spawnSync('go', args, {
		encoding: 'utf8',
		// The list of a large module is longer than what Node keeps by itself.
		maxBuffer: Infinity,
		...options,
		env: { ...process.env, ...options.env }
	});
	if (result.error) throw new Error(`the Go toolchain could not run: ${result.error.message}`);
	if (result.status !== 0) throw new Error(`go ${args[0]} failed:\n${result.stderr}`);
	return result.stdout;
}

/** The folder of the module holding a file, relative to a root. */
function moduleOf(file, root) {
	let folder = path.posix.dirname(file);
	while (!fs.existsSync(path.join(root, folder, MODULE_FILE))) {
		if (folder === '.') throw new Error(`${file} belongs to no Go module`);
		folder = path.posix.dirname(folder);
	}
	return folder;
}

/** What makes Go build for a system; another one's C code cannot be compiled here. */
const targetOf = (system) => (system === HOST ? {} : { GOOS: system, CGO_ENABLED: '0' });

/** The lister's answer for one module as one system builds it, asked for once. */
function listModule(folder, system, root) {
	const key = `${system}:${path.join(root, folder)}`;
	if (!answers.has(key)) {
		const absolute = path.join(root, folder);
		const own = root === REPO_ROOT && MODULE_FILES[folder];
		const modfile = own ? [path.join(REPO_ROOT, own)] : [];
		const env = listerEnv(targetOf(system));
		const output = go(['run', '.', absolute, ...modfile], { cwd: LISTER, env });
		const wine = system === WINDOWS && system !== HOST ? wineHere() : null;
		answers.set(key, { ...JSON.parse(output), absolute, modfile, system, wine });
	}
	return answers.get(key);
}

/** The lister runs here whatever system it lists for. */
function listerEnv(env) {
	return { ERGOPTI_MUTATION_SYSTEM: env.GOOS || '', ERGOPTI_MUTATION_CGO: env.CGO_ENABLED || '' };
}

/**
 * Lists the mutants of one Go file.
 * @param {string} file Repository-relative path.
 * @param {string} [root] The tree holding it.
 * @returns {object[]} The mutants; those never to run are settled with their state.
 */
function listGoMutants(file, root = REPO_ROOT) {
	const folder = moduleOf(file, root);
	const absolute = path.join(root, file);
	for (const system of SYSTEMS) {
		const { mutants, files, wine } = listModule(folder, system, root);
		if (!files.includes(absolute)) continue;
		return mutants
			.filter((mutant) => mutant.path === absolute)
			.map((mutant) => {
				if (mutant.form === 'invalid') return { ...mutant, state: 'invalid', settled: true };
				if (system === HOST) return mutant;
				if (wine) return { ...mutant, system };
				// Capped: its listed equivalents are not stale for all that.
				return { ...mutant, state: OTHER_SYSTEM, settled: true, capped: true };
			});
	}
	throw new Error(`${file} is built for none of ${SYSTEMS.join(', ')}`);
}

/** The file declaring each test of a package. */
function declaringFiles(folder) {
	const found = new Map();
	for (const name of fs.readdirSync(folder).filter((entry) => entry.endsWith('_test.go')))
		for (const [, test] of fs
			.readFileSync(path.join(folder, name), 'utf8')
			.matchAll(/^func (Test\w*)\(/gm))
			found.set(test, path.join(folder, name));
	return found;
}

/** The ending of a program: Windows starts none without it. */
const endingOf = ({ system }) => (system === WINDOWS ? '.exe' : '');

/** The digest of what a module's tests run besides themselves. */
function sourcesDigest(folder) {
	const contents = [];
	for (const name of fs.readdirSync(folder, { recursive: true }).sort()) {
		const file = path.join(folder, name);
		if (!name.endsWith('_test.go') && fs.statSync(file).isFile())
			contents.push(name, digest(fs.readFileSync(file)));
	}
	return digest(contents.join());
}

/** The tests of one Go module, in compiled binaries. */
class GoLane {
	// Several tests share a run: see « --rejudge-survivors ».
	inRuns = true;

	constructor({ tests, root = REPO_ROOT }) {
		this.base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-go-mutation-'));
		Object.assign(this, { root, accepts: tests, tests: new Map(), packages: new Map() });
		// Read by run.cjs too: a kept kill of an earlier tool was not confirmed.
		// Read by run.cjs too: a kept kill of an earlier tool was not confirmed.
		this.confirmations = new Confirmations();
		this.end = () => {
			this.wine?.close();
			// A folder that resists must not hide why the lane closes.
			removeOrTell(this.base, 'The files of the Go lane');
		};
		// A run that is interrupted ends without closing its lanes.
		process.once('exit', this.end);
	}

	/** Compiles the woven test binaries of one module and names their tests. */
	open(module) {
		const { system, wine } = module;
		if (wine) this.wine ??= new GoWine(this.base);
		// One package has a binary for each system, and one test a verdict on each.
		const place = wine ? `@${system}` : '';
		const sources = digest([sourcesDigest(module.absolute), wine].join());
		const overlay = this.overlay(`woven${place}`, module.overlay);
		for (const { package: written, folder, uses } of module.binaries) {
			const name = `${written}${place}`;
			const binary = path.join(this.base, `woven-${this.packages.size}${endingOf(module)}`);
			this.compile(module, written, overlay, binary);
			this.packages.set(name, { module, written, folder, uses, binary });
			const files = declaringFiles(folder);
			for (const test of this.listed(module, binary, folder).match(/Test\w*/g) || []) {
				const file = path.relative(this.root, files.get(test)).split(path.sep).join('/');
				const hash = digest(sources + fs.readFileSync(files.get(test))).slice(0, 16);
				if (this.accepts(file))
					this.tests.set(`${file}#${test}${place}`, { test, name, hash, system });
			}
		}
	}

	/** What a test binary says of its tests. */
	listed({ wine }, binary, folder) {
		if (wine) return this.wine.must('wine', [binary, '-test.list', '.'], { cwd: folder });
		return go(['tool', 'test2json', binary, '-test.list', '.'], { cwd: folder });
	}

	/** Writes an overlay: the files the compiler reads in place of the real ones. */
	overlay(label, contents) {
		const folder = path.join(this.base, label);
		fs.mkdirSync(folder, { recursive: true });
		const replaced = {};
		Object.entries(contents).forEach(([file, text], index) => {
			replaced[file] = path.join(folder, `${index}.go`);
			fs.writeFileSync(replaced[file], text);
		});
		const list = path.join(folder, 'overlay.json');
		fs.writeFileSync(list, JSON.stringify({ Replace: replaced }));
		return list;
	}

	compile(module, name, overlay, output) {
		const modfile = module.modfile.map((file) => `-modfile=${file}`);
		const args = ['test', '-c', '-vet=off', `-overlay=${overlay}`, ...modfile, '-o', output, name];
		go(args, { cwd: module.absolute, env: targetOf(module.system) });
	}

	hashOf(id) {
		return this.tests.get(id)?.hash;
	}

	/** Runs some tests of one package's binary. */
	launch(name, binary, tests, env, timeoutMs) {
		const pattern = `^(?:${tests.map((id) => this.tests.get(id).test).join('|')})$`;
		const { module, folder } = this.packages.get(name);
		const args = [`-test.run=${pattern}`, '-test.failfast', '-test.count=1'];
		const options = { cwd: folder, memoryKb: MEMORY_KB, timeoutMs };
		if (module.wine)
			return run('wine', [binary, ...args], { ...options, env: { ...this.wine.env, ...env } });
		return withTemporary(this.base, (temporary) =>
			run(binary, args, { ...options, env: { ...process.env, ...temporary, ...env } })
		);
	}

	/** Runs one test without any mutant, and keeps what it reaches. */
	async measure(id, worker) {
		const test = this.tests.get(id);
		const reached = path.join(this.base, `reached-${worker}`);
		const { binary, module } = this.packages.get(test.name);
		const env = { ERGOPTI_MUTATION_REACHED: module.wine ? windowsPath(reached) : reached };
		let result = null;
		for (let attempt = 0; attempt < 2 && result?.status !== 0; attempt += 1) {
			fs.rmSync(reached, { force: true });
			const started = Date.now();
			result = await this.launch(test.name, binary, [id], env, TEST_TIMEOUT_MS);
			test.ms = Date.now() - started;
		}
		if (result.status !== 0) throw new Error(`red without any mutant: ${id}\n${result.output}`);
		const sites = fs.existsSync(reached) ? fs.readFileSync(reached, 'utf8') : '';
		test.sites = new Set(sites.split('\n').filter(Boolean).map(Number));
	}

	/** The tests reaching a mutant, quickest first. */
	select(_paths, mutant) {
		const { system = HOST } = mutant;
		const reaches = (test) =>
			test.system === system &&
			this.packages.get(test.name).uses.includes(mutant.package) &&
			(mutant.form !== 'switch' || test.sites.has(mutant.site));
		return [...this.tests]
			.filter(([, test]) => reaches(test))
			.sort((left, right) => left[1].ms - right[1].ms)
			.map(([id]) => id);
	}

	loads(texts) {
		return texts.map(() => true);
	}

	/** Splits a selection into runs: one package each, the quick tests first. */
	chunks(tests) {
		const quick = [];
		let total = 0;
		for (const id of tests) {
			total += this.tests.get(id).ms;
			if (quick.length > 0 && total > FIRST_RUN_MS) break;
			quick.push(id);
		}
		return [quick, tests.slice(quick.length)].flatMap((part) =>
			[...Map.groupBy(part, (id) => this.tests.get(id).name)].map(([name, ids]) => ({ name, ids }))
		);
	}

	/** Runs the tests reaching a mutant until some notice it: red twice with it, green without. */
	async judgeMutant(worker, mutant, tests) {
		const env = { ERGOPTI_MUTATION_ACTIVE: String(mutant.id) };
		const runs = this.chunks(tests);
		while (runs.length > 0) {
			const { name, ids } = runs.shift();
			const { binary, module } = this.packages.get(name);
			const used = mutant.form === 'switch' ? binary : this.build(worker, mutant, module, name);
			const usual = ids.reduce((sum, id) => sum + this.tests.get(id).ms, 0);
			const timeoutMs = Math.max(MIN_TIMEOUT_MS, usual * TIMEOUT_FACTOR);
			const attack = async () => outcomeOf(await this.launch(name, used, ids, env, timeoutMs));
			if ((await attack()) === 'survived') continue;
			// The woven binary without an active mutant is the unchanged code.
			const passes = async () =>
				outcomeOf(await this.launch(name, binary, ids, {}, timeoutMs)) === 'survived';
			const state = await this.confirmations.confirm(ids.join(', '), attack, passes);
			if (state) return { state, tests: ids };
			// A run red by itself stops there, before some of its tests: each one is asked alone.
			if (ids.length > 1 && this.confirmations.refused(ids.join(', ')))
				runs.unshift(...ids.map((id) => ({ name, ids: [id] })));
		}
		return { state: 'survived', tests };
	}

	/** Compiles one package's tests with a mutant written in its place. */
	build(worker, mutant, module, name) {
		const source = fs.readFileSync(mutant.path, 'utf8');
		const text = source.slice(0, mutant.start) + mutant.replacement + source.slice(mutant.end);
		const output = path.join(this.base, `built-${worker}${endingOf(module)}`);
		const overlay = this.overlay(`own-${worker}`, { [mutant.path]: text });
		this.compile(module, this.packages.get(name).written, overlay, output);
		return output;
	}

	dispose() {
		process.off('exit', this.end);
		this.end();
	}
}

/**
 * Prepares the lane: compiles the woven tests of every module listed so far and
 * runs each test alone, without any mutant.
 * @param {{tests: (file: string) => boolean, root?: string, each: Function}} options
 * @returns {Promise<GoLane>}
 */
async function openGoLane(options) {
	const lane = new GoLane(options);
	try {
		for (const module of answers.values())
			if (module.system === HOST || module.wine) lane.open(module);
		if (lane.tests.size === 0) throw new Error('the go lane selects no test');
		await options.each([...lane.tests.keys()], (id, worker) => lane.measure(id, worker));
	} catch (error) {
		lane.dispose();
		throw error;
	}
	return lane;
}

module.exports = { listGoMutants, openGoLane };
