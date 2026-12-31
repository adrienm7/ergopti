// tools/mutation/c_lane.cjs

/**
 * ==============================================================================
 * MODULE: C Mutation Lane
 * DESCRIPTION:
 * Runs the C test programs (c_programs.cjs) against one mutant of a C source.
 *
 * FEATURES & RATIONALE:
 * 1. Each program is compiled once whole; a mutant compiles again only the
 *    sources that hold or include its file. One the compiler refuses is invalid.
 * 2. The compiler's own coverage says which lines each case runs, so a mutant
 *    meets only the cases reaching it, the quickest first. What stands outside
 *    a function belongs to every case of the programs compiling it.
 * 3. The Linux programs carry the address and undefined behavior sanitizers: a
 *    crash, a leak or a read past an end is a failure, so it kills.
 * 4. A Linux case runs in the namespaces of the shell lane: a mutated kill() or
 *    unlink() finds nothing of this machine. A Windows one runs in a disposable
 *    Wine desktop, one per worker.
 * 5. Every case must pass alone first, and a kill must happen twice, alone.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { argumentsOf, casesOf, compilation } = require('../test/lib/c_compilation.cjs');
const { PROGRAMS } = require('../test/lib/c_programs.cjs');
const { openSession, wineServer } = require('../test/lib/wine-host.cjs');
const { temporaryFolder } = require('./sandbox.cjs');
const { guarded, requireGuard } = require('./shell-lane.cjs');

const BASELINE_MS = 60000;
const MIN_TIMEOUT_MS = 10000;
const TIMEOUT_FACTOR = 10;
const MOST_OUTPUT = 4000;
// Endless allocation in several workers at once must not exhaust the machine.
const SANITIZERS = {
	ASAN_OPTIONS: 'hard_rss_limit_mb=1024:allocator_may_return_null=1:abort_on_error=0',
	UBSAN_OPTIONS: 'print_stacktrace=0'
};

// Runs the named cases of one program in turn; its status is the place of the first red one.
const IN_TURN = `binary=$1
shift
place=0
for name in "$@"; do
	place=$((place + 1))
	"$binary" "$name" || exit "$place"
done`;
// A shell's status counts no further.
const MOST_IN_TURN = 120;

/** Removes a folder: a test may leave one deeper than the longest path, which Node cannot name. */
function erase(folder) {
	const result = spawnSync('rm', ['-rf', '--', folder], { encoding: 'utf8' });
	if (result.status !== 0) throw new Error(`${folder} stays: ${result.error || result.stderr}`);
}

/** Runs a compiler; returns what it refused, or null. */
function compile(command, args, cwd) {
	return new Promise((resolve, reject) => {
		const child = spawn(command, args, { cwd, stdio: ['ignore', 'ignore', 'pipe'] });
		let said = '';
		child.stderr.on('data', (text) => (said += text));
		child.on('error', reject);
		child.on('close', (status) => resolve(status === 0 ? null : said));
	});
}

/** Runs one program to its end or its time limit; the namespaces of a stopped one end with it. */
function run(command, args, { cwd, env, timeoutMs }) {
	const started = Date.now();
	const limits = { timeout: timeoutMs, killSignal: 'SIGKILL' };
	const child = spawn(command, args, { cwd, env, ...limits, stdio: ['ignore', 'pipe', 'pipe'] });
	let output = '';
	const keep = (text) => (output = (output + text).slice(-MOST_OUTPUT));
	child.stdout.on('data', keep);
	child.stderr.on('data', keep);
	return new Promise((resolve, reject) => {
		child.on('error', reject);
		// Not « close »: Wine's server keeps the pipes of the program that started it.
		child.on('exit', (status) => {
			const ms = Date.now() - started;
			resolve({ status, timedOut: status === null && ms >= timeoutMs, output, ms });
		});
	});
}

/** The lines and functions of each file one run of a program executed. */
function readCoverage(gcov, folder) {
	const notes = fs.readdirSync(folder).filter((name) => name.endsWith('.gcda'));
	if (notes.length === 0) return new Map();
	const result = spawnSync(gcov, ['--json-format', '--stdout', ...notes], {
		cwd: folder,
		encoding: 'utf8',
		maxBuffer: Infinity
	});
	if (result.status !== 0) throw new Error(`gcov failed: ${result.stderr}`);
	const covered = new Map();
	for (const text of result.stdout.split('\n').filter(Boolean))
		for (const { file, lines, functions } of JSON.parse(text).files) {
			const entry = covered.get(file) || { lines: new Map(), functions: [] };
			for (const { line_number: line, count } of lines)
				entry.lines.set(line, (entry.lines.get(line) || 0) + count);
			for (const { start_line: from, end_line: to, execution_count: count } of functions)
				if (count > 0) entry.functions.push([from, to]);
			covered.set(file, entry);
		}
	return covered;
}

/** Whether a run went through a mutant; a line without a count answers by its function. */
function reaches(entry, { line, global }) {
	if (!entry) return false;
	if (global) return true;
	const count = entry.lines.get(line);
	if (count !== undefined) return count > 0;
	return entry.functions.some(([from, to]) => from <= line && line <= to);
}

/** The C test programs of a module, compiled from the sandboxes. */
class CLane {
	constructor({
		files,
		tests,
		roots,
		tree = REPO_ROOT,
		programs = PROGRAMS,
		minTimeoutMs = MIN_TIMEOUT_MS
	}) {
		Object.assign(this, { tree, roots, minTimeoutMs, cases: new Map(), session: null });
		const known = new Set(files);
		this.programs = programs.filter(({ test }) => known.has(test) && tests(test));
		// A run that is interrupted ends without closing its lanes, and Wine's servers would stay.
		this.end = () => {
			this.session?.dispose();
			erase(this.base);
		};
		process.once('exit', this.end);
		this.base = fs.mkdtempSync(path.join(roots ? path.dirname(roots[0]) : os.tmpdir(), 'c-'));
	}

	/** Names the files of the tree each source of a program is made of. */
	async read(program) {
		const { compiler, args, sources } = compilation(program, this.tree);
		const folder = path.join(this.base, program.name);
		fs.mkdirSync(folder);
		const state = createHash('sha256');
		program.units = sources.map((source, index) => ({
			source,
			object: `${index}.o`,
			needs: new Set()
		}));
		for (const unit of program.units) {
			if (!unit.source.startsWith(`${this.tree}/`)) continue;
			const said = await compile(compiler, [...args, '-MM', unit.source, '-MF', 'needs.d'], folder);
			if (said) throw new Error(`${program.name} does not compile:\n${said}`);
			const rule = fs.readFileSync(path.join(folder, 'needs.d'), 'utf8').replace(/^[^:]*:/, '');
			for (const file of rule.split(/[\s\\]+/).filter((name) => name.startsWith(`${this.tree}/`))) {
				unit.needs.add(file);
				state.update(file).update(fs.readFileSync(file));
			}
		}
		program.hash = state.digest('hex').slice(0, 16);
	}

	/**
	 * Compiles a program whole: to judge, to tell what each case runs, and for a
	 * native one without the sanitizers, which make each mutant twice as long.
	 */
	async build(program) {
		const { compiler, args, link, sanitizers } = compilation(program, this.tree);
		const started = performance.now();
		for (const kind of ['judged', 'covered', ...(sanitizers.length > 0 ? ['plain'] : [])]) {
			const folder = path.join(this.base, program.name, kind);
			fs.mkdirSync(folder, { recursive: true });
			const extra = { judged: sanitizers, covered: ['--coverage'], plain: [] }[kind];
			for (const { source, object } of program.units) {
				// The pinned third-party code is not ours to judge: no coverage, no checks.
				const own = source.startsWith(`${this.tree}/`) ? extra : [];
				const said = await compile(compiler, [...args, ...own, '-c', source, '-o', object], folder);
				if (said) throw new Error(`${program.name} does not compile:\n${said}`);
			}
			const objects = program.units.map(({ object }) => object);
			const said = await compile(
				compiler,
				[...extra, ...objects, '-o', 'program.exe', ...link],
				folder
			);
			if (said) throw new Error(`${program.name} does not link:\n${said}`);
		}
		program.buildMs = performance.now() - started;
	}

	/** Opens one Wine desktop per worker; its server stays, or each case would wait for a new one. */
	openDesktops() {
		this.session = openSession(this.roots.length);
		for (const desktop of this.session.desktops) {
			// Wine's debugger would hold a crashed program for ten seconds.
			desktop.env.WINEDLLOVERRIDES += ';winedbg.exe=';
			this.serve(desktop);
		}
	}

	serve({ env }) {
		spawnSync(wineServer(), ['--persistent'], { env, stdio: 'ignore' });
	}

	/** Where one worker puts its own objects and temporary files. */
	place(worker, name) {
		const folder = path.join(this.base, `w${worker}-${name}`);
		fs.mkdirSync(folder, { recursive: true });
		return folder;
	}

	/** A new empty folder for one run. */
	scratch(worker) {
		const folder = path.join(this.place(worker, 'scratch'), 'run');
		erase(folder);
		fs.mkdirSync(folder);
		return folder;
	}

	/** Runs a command kept off this machine. */
	guard(command, { cwd, scratch, root, timeoutMs, extra }) {
		const [program, args] = guarded(command, [this.base, root]);
		const own = { PATH: process.env.PATH, HOME: scratch, ...temporaryFolder(scratch) };
		return run(program, args, { cwd, env: { ...own, ...SANITIZERS, ...extra }, timeoutMs });
	}

	/** Runs one case of a compiled program. */
	async launch(id, binary, worker, root, timeoutMs, extra = {}) {
		const { program, name } = this.cases.get(id);
		const scratch = this.scratch(worker);
		const args = argumentsOf(program, name, { root, scratch });
		const cwd = path.dirname(binary);
		if (program.host === 'native')
			return this.guard([binary, ...args], { cwd, scratch, root, timeoutMs, extra });
		const desktop = this.session.desktops[worker];
		const env = { ...desktop.env, ...extra };
		const result = await run('wine', [binary, ...args], { cwd, env, timeoutMs });
		// The program itself is a child of Wine's server, not of this group.
		if (result.timedOut) {
			this.session.stop(desktop);
			this.serve(desktop);
		}
		return result;
	}

	/** Runs one case without any mutant: it must pass, and tells its time and its lines. */
	async measure(id, worker) {
		const test = this.cases.get(id);
		const { program } = test;
		const plain = path.join(this.base, program.name, 'judged', 'program.exe');
		const result = await this.launch(id, plain, worker, this.tree, BASELINE_MS);
		if (result.status !== 0) throw new Error(`red without any mutant: ${id}\n${result.output}`);
		test.ms = result.ms;
		// Each case counts in a copy of its own: the counters of two would add up.
		const counted = this.place(worker, 'covered');
		fs.rmSync(counted, { recursive: true, force: true });
		fs.cpSync(path.join(this.base, program.name, 'covered'), counted, { recursive: true });
		const strip = path.join(this.base, program.name, 'covered').split('/').length - 1;
		const counting = { GCOV_PREFIX: counted, GCOV_PREFIX_STRIP: String(strip) };
		const binary = path.join(counted, 'program.exe');
		const again = await this.launch(id, binary, worker, this.tree, BASELINE_MS, counting);
		if (again.status !== 0) throw new Error(`red under coverage: ${id}\n${again.output}`);
		test.covered = readCoverage(compilation(program, this.tree).gcov, counted);
	}

	hashOf(id) {
		return this.cases.get(id)?.program.hash;
	}

	/** The cases reaching a mutant, quickest first. */
	select(_paths, mutant) {
		const file = path.join(this.tree, mutant.file);
		return [...this.cases]
			.filter(([, { program, covered }]) =>
				mutant.global
					? program.units.some(({ needs }) => needs.has(file))
					: reaches(covered.get(file), mutant)
			)
			.sort((left, right) => left[1].ms - right[1].ms)
			.map(([id]) => id);
	}

	loads(texts) {
		return texts.map(() => true);
	}

	/** Compiles a program with the mutant written in a worker's sandbox; null when refused. */
	async rebuild(program, worker, mutant, kind) {
		const root = this.roots[worker];
		const { compiler, args, link, sources, ...how } = compilation(program, root);
		const sanitizers = kind === 'plain' ? [] : how.sanitizers;
		const folder = this.place(worker, `${program.name}-${kind}`);
		const file = path.join(this.tree, mutant.file);
		const objects = [];
		for (const [index, { needs, object }] of program.units.entries()) {
			if (!needs.has(file)) {
				objects.push(path.join(this.base, program.name, kind, object));
				continue;
			}
			objects.push(object);
			if (
				await compile(
					compiler,
					[...args, ...sanitizers, '-c', sources[index], '-o', object],
					folder
				)
			)
				return null;
		}
		const said = await compile(
			compiler,
			[...sanitizers, ...objects, '-o', 'program.exe', ...link],
			folder
		);
		return said ? null : path.join(folder, 'program.exe');
	}

	/** The first of a program's cases that is red, all run in one guarded process, or null. */
	async firstRed(binary, ids, worker) {
		const [{ program }] = ids.map((id) => this.cases.get(id));
		if (program.host === 'wine' || ids.length === 1 || program.args) return undefined;
		for (let from = 0; from < ids.length; from += MOST_IN_TURN) {
			const part = ids.slice(from, from + MOST_IN_TURN);
			const names = part.map((id) => this.cases.get(id).name);
			const result = await this.guard(['bash', '-c', IN_TURN, 'cases', binary, ...names], {
				cwd: path.dirname(binary),
				scratch: this.scratch(worker),
				root: this.roots[worker],
				timeoutMs: this.limit(part)
			});
			// A case that hangs is found by running each alone.
			if (result.timedOut) return undefined;
			if (result.status !== 0) return part[result.status - 1];
		}
		return null;
	}

	/** The time some cases may take together. */
	limit(ids) {
		const usual = ids.reduce((sum, id) => sum + this.cases.get(id).ms, 0);
		return Math.max(this.minTimeoutMs, usual * TIMEOUT_FACTOR);
	}

	/**
	 * The programs reaching a mutant and how each is compiled, the quickest to compile
	 * first. What no program notices is asked again of those with sanitizers.
	 */
	turns(tests) {
		const programs = [...Map.groupBy(tests, (id) => this.cases.get(id).program)].sort(
			([left], [right]) => left.buildMs - right.buildMs
		);
		const isPlain = ([program]) => program.host === 'native';
		return [
			...programs.filter(isPlain).map((turn) => [...turn, 'plain']),
			...programs.filter((turn) => !isPlain(turn)).map((turn) => [...turn, 'judged']),
			...programs.filter(isPlain).map((turn) => [...turn, 'judged'])
		];
	}

	/** Runs the cases reaching a mutant, already written in the sandbox, until one notices it twice. */
	async judge(worker, tests, _expected, mutant) {
		for (const [program, ids, kind] of this.turns(tests)) {
			const binary = await this.rebuild(program, worker, mutant, kind);
			if (!binary) return { state: 'invalid', tests: [ids[0]] };
			const red = await this.firstRed(binary, ids, worker);
			if (red === null) continue;
			// A case red among others must be red alone; if it is not, each is asked alone.
			const alone = red ? [red, ...ids.filter((id) => id !== red)] : ids;
			for (const id of alone) {
				const verdict = await this.judgeAlone(id, binary, worker);
				if (verdict) return verdict;
			}
		}
		return { state: 'survived', tests };
	}

	/** Runs one case alone, twice when it is red; answers only when it kills. */
	async judgeAlone(id, binary, worker) {
		const { program, name } = this.cases.get(id);
		const verdict = { tests: [id], killer: { file: program.test, test: name || program.name } };
		for (let run = 0; run < 2; run += 1) {
			const result = await this.launch(id, binary, worker, this.roots[worker], this.limit([id]));
			if (result.timedOut) return { state: 'timeout', ...verdict };
			if (result.status === 0) return null;
		}
		return { state: 'killed', ...verdict };
	}

	dispose() {
		process.off('exit', this.end);
		this.end();
	}
}

/**
 * Prepares the lane: compiles the programs holding a mutated file and runs each
 * of their cases alone, without any mutant.
 * @param {{tests: (file: string) => boolean, files: string[], mutated: string[], roots: string[], each: Function, tree?: string, programs?: object[], minTimeoutMs?: number}} options
 * @returns {Promise<CLane>}
 */
async function openCLane(options) {
	requireGuard();
	const lane = new CLane(options);
	try {
		await options.each(lane.programs, (program) => lane.read(program));
		const mutated = options.mutated.map((file) => path.join(lane.tree, file));
		lane.programs = lane.programs.filter(({ units }) =>
			units.some(({ needs }) => mutated.some((file) => needs.has(file)))
		);
		if (lane.programs.length === 0)
			throw new Error('no program of the c lane compiles a mutated file');
		await options.each(lane.programs, (program) => lane.build(program));
		if (lane.programs.some(({ host }) => host === 'wine')) lane.openDesktops();
		for (const program of lane.programs)
			for (const name of casesOf(program, lane.tree))
				lane.cases.set(`${program.test}#${program.name}#${name}`, { program, name });
		await options.each([...lane.cases.keys()], (id, worker) => lane.measure(id, worker));
	} catch (error) {
		lane.dispose();
		throw error;
	}
	return lane;
}

module.exports = { openCLane };
